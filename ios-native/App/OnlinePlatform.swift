import Foundation
import CryptoKit
import Network
import Security
import SwiftUI
import UIKit
import LieguojiCore

// MARK: - 数据模型（严格与列国纪云端行宫服务器 /api/v1 协议一致）

struct OnlineRankInfo: Codable, Equatable {
    let level: Int
    let title: String
    let grade: String
    let exp: Int
    let levelMinExp: Int
    let nextExp: Int
    let nextTitle: String

    var progress: Double {
        guard nextExp > levelMinExp else { return 1.0 }
        return min(1.0, max(0.0, Double(exp - levelMinExp) / Double(nextExp - levelMinExp)))
    }
}

struct OnlineUser: Codable, Identifiable, Equatable {
    let id: String
    let username: String
    let nickname: String
    let bio: String
    let sealChar: String
    let sealStyle: String
    let role: String?
    let isAdmin: Bool?
    let isGuest: Bool
    let exp: Int
    let rank: OnlineRankInfo
    let checkinStreak: Int
    let totalCheckins: Int
    let checkedInToday: Bool
    let cloudSaveCount: Int
    let cloudSaveQuota: Int
    let unreadMailCount: Int
    let createdAt: Double

    var isAdminAccount: Bool { isAdmin == true || role == "admin" }
}

struct MirrorProbeResult: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let url: String
    let latencyMs: Int?
    let speedMBs: Double?
    let ok: Bool
    let supportsRange: Bool
    let contentLength: Int64
    let strongETag: String?

    init(
        id: String,
        name: String,
        url: String,
        latencyMs: Int?,
        speedMBs: Double?,
        ok: Bool,
        supportsRange: Bool = false,
        contentLength: Int64 = 0,
        strongETag: String? = nil
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.latencyMs = latencyMs
        self.speedMBs = speedMBs
        self.ok = ok
        self.supportsRange = supportsRange
        self.contentLength = contentLength
        self.strongETag = strongETag
    }

    var label: String { name }
    var ttfbMs: Int { latencyMs ?? 0 }
    var speedMBps: Double { speedMBs ?? 0 }
    var speedText: String {
        guard ok else { return "暂不可达" }
        if let spd = speedMBs, spd >= 0.05 {
            return String(format: "%.1f MB/s", spd)
        }
        if let spd = speedMBs, spd > 0 {
            return "<0.1 MB/s"
        }
        return "连通正常"
    }
}

struct CloudChangelogEntry: Codable, Identifiable, Equatable, Sendable {
    var id: String { version }
    let version: String
    let build: Int?
    let date: String?
    let lines: [String]
}

struct AppUpdateInfo: Codable, Equatable, Sendable {
    let hasAppUpdate: Bool
    let forceUpdate: Bool
    let currentVersion: String
    let currentBuild: Int
    let latestVersion: String
    let latestBuild: Int
    let releaseDate: String
    let ipaSizeMB: Double
    let ipaSizeBytes: Int64?
    let downloadUrl: String
    let directIpaUrl: String
    let webDownloadUrl: String
    let releaseNotes: [String]
    let ipaMirrors: [String]?
    let ipaSha256: String?
    let ipaChunkSha256: [String]?

    var preferredExternalURL: URL? {
        if !webDownloadUrl.isEmpty, let u = URL(string: webDownloadUrl) { return u }
        if let first = ipaMirrors?.first(where: { !$0.isEmpty }), let u = URL(string: first) { return u }
        if !directIpaUrl.isEmpty, let u = URL(string: directIpaUrl) { return u }
        if !downloadUrl.isEmpty, let u = URL(string: downloadUrl) { return u }
        return nil
    }
}

/// 手动检查时同时核对项目的公开正式版。仅接受同仓库、同标签、同版本且有完整摘要的 IPA。
struct PublishedClient: Decodable, Sendable {
    struct Asset: Decodable, Sendable {
        let name: String
        let size: Int64
        let digest: String?
        let browser_download_url: String
    }
    let tag_name: String
    let draft: Bool
    let prerelease: Bool
    let published_at: String?
    let body: String?
    let assets: [Asset]

    func validated(current: String, build: Int) -> AppUpdateInfo? {
        guard !draft, !prerelease, tag_name.first == "v" else { return nil }
        let version = String(tag_name.dropFirst())
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.count <= 6 && $0.utf8.allSatisfy { (48...57).contains($0) } }),
              assets.count == 1, let asset = assets.first, asset.size > 1_000_000 else { return nil }
        let prefix = "lieguoji-\(version)-build", suffix = "-unsigned.ipa"
        guard asset.name.hasPrefix(prefix), asset.name.hasSuffix(suffix),
              let number = Int(asset.name.dropFirst(prefix.count).dropLast(suffix.count)),
              number > 0, asset.name == prefix + String(number) + suffix,
              let digest = asset.digest?.lowercased(), digest.hasPrefix("sha256:") else { return nil }
        let sha = String(digest.dropFirst(7))
        let base = "https://github.com/Ethanhui6/lieguoji-web/releases"
        let link = "\(base)/download/\(tag_name)/\(asset.name)"
        guard asset.browser_download_url == link, sha.utf8.count == 64,
              sha.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
        let notes = (body ?? "").split(separator: "\n").compactMap { line -> String? in
            let value = line.trimmingCharacters(in: .whitespacesAndNewlines)
            return value.hasPrefix("- ") ? String(value.dropFirst(2)) : nil
        }
        return AppUpdateInfo(hasAppUpdate: number > build, forceUpdate: false, currentVersion: current,
            currentBuild: build, latestVersion: version, latestBuild: number, releaseDate: String((published_at ?? "").prefix(10)),
            ipaSizeMB: Double(asset.size) / 1_048_576, ipaSizeBytes: asset.size, downloadUrl: "\(base)/tag/\(tag_name)",
            directIpaUrl: link, webDownloadUrl: link, releaseNotes: Array(notes.prefix(20)), ipaMirrors: [link],
            ipaSha256: sha, ipaChunkSha256: nil)
    }

    static func due(last: Date?, now: Date, interval: TimeInterval) -> Bool {
        guard let last else { return true }
        let elapsed = now.timeIntervalSince(last)
        return elapsed < 0 || elapsed >= interval
    }

    static func shouldPrompt(_ next: AppUpdateInfo, dismissed: Int, shown: Int?, manual: Bool) -> Bool {
        next.hasAppUpdate && (manual || next.forceUpdate || (dismissed < next.latestBuild && shown != next.latestBuild))
    }

    static func latest(current: String, build: Int) async -> AppUpdateInfo? {
        guard let url = URL(string: "https://api.github.com/repos/Ethanhui6/lieguoji-web/releases/latest") else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
        request.setValue("Lieguoji-iOS", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let release = try? JSONDecoder().decode(PublishedClient.self, from: data) else { return nil }
        return release.validated(current: current, build: build)
    }
}

struct ServerSnapshot: Codable, Equatable {
    let name: String
    let region: String
    let publicHost: String?
    let computeHost: String
    let computeOnline: Bool
    let computeGreeting: String?
    let onlineCount: Int
    let totalUsers: Int?
    let totalSaves: Int?
    let uptimeSeconds: Int?
    let maintenance: Bool?
    let maintenanceMessage: String?
    let serverTimeMs: Double

    var uptimeText: String {
        let secs = uptimeSeconds ?? 0
        let h = secs / 3600
        let d = h / 24
        if d > 0 { return "\(d) 天 \(h % 24) 时" }
        if h > 0 { return "\(h) 小时 \((secs % 3600) / 60) 分" }
        return "\(max(1, secs / 60)) 分钟"
    }
}

struct AdminOverview: Decodable {
    struct Compute: Decodable {
        let online: Bool
        let rttMs: Int?
        let playing: Bool
        let stepMs: Int
        let provinces: Int
        let clients: Int
    }
    struct Host: Decodable {
        let cpuLoad1m: Double
        let memUsedMB: Int
        let memTotalMB: Int
        let diskFreeGB: Double
        let diskTotalGB: Double
    }
    struct Security: Decodable {
        let blockedRequests: Int
        let scannerHits: Int
        let loginFailures: Int
        let activeBlockedIPs: Int
    }
    let name: String
    let region: String
    let onlineCount: Int
    let totalUsers: Int
    let totalSaves: Int
    let bannedUsers: Int
    let uptimeSeconds: Int
    let compute: Compute
    let host: Host
    let security: Security
    let maintenance: Bool
    let maintenanceMessage: String
    let hotpackVersion: Int
    let hotpackBytes: Int64
    let hotpackFiles: Int
    let notice: String
    let latestVersion: String
    let latestBuild: Int
    let forceUpdate: Bool
    let tuning: [String: Double]?
    let pace: [String: Int]?
}

struct AdminUserRow: Decodable, Identifiable, Equatable {
    let id: String
    let username: String
    let nickname: String
    let sealChar: String
    let sealStyle: String
    let role: String
    let banned: Bool
    let isGuest: Bool
    let exp: Int
    let rankTitle: String
    let cloudSaveCount: Int
    let lastSeenAt: Double
}

private final class SafeDateFormatter: @unchecked Sendable {
    private let lock = NSLock()
    private let formatter: DateFormatter

    init(_ format: String) {
        let f = DateFormatter()
        f.dateFormat = format
        self.formatter = f
    }

    func string(from date: Date) -> String {
        lock.lock()
        defer { lock.unlock() }
        return formatter.string(from: date)
    }
}

struct AnnouncementItem: Codable, Identifiable, Equatable {
    private static let formatter = SafeDateFormatter("MM月dd日 HH:mm")

    let id: Int
    let badge: String
    let title: String
    let content: String
    let pinned: Bool
    let createdAt: Double

    var dateText: String {
        Self.formatter.string(from: Date(timeIntervalSince1970: createdAt / 1000.0))
    }
}

struct InboxMail: Codable, Identifiable, Equatable {
    private static let formatter = SafeDateFormatter("MM.dd HH:mm")

    let id: Int
    let sender: String
    let title: String
    let content: String
    var read: Bool
    let createdAt: Double

    var dateText: String {
        Self.formatter.string(from: Date(timeIntervalSince1970: createdAt / 1000.0))
    }
}

struct LeaderboardEntry: Codable, Identifiable, Equatable {
    var id: String { "\(rank)-\(userId)" }
    let rank: Int
    let userId: String
    let nickname: String
    let sealChar: String
    let sealStyle: String
    let rankTitle: String
    let exp: Int
    let worldTitle: String
    let topNation: String
    let provincesHeld: Int
    let yearsElapsed: Int
    let wondersCount: Int
}

struct WorkshopMapSummary: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let authorName: String
    let region: String
    let eraYear: Int
    let eraName: String
    let description: String
    let nationCount: Int
    let provinceCount: Int
    var downloads: Int
    var likes: Int
    let tags: [String]
    let createdAt: Int
}

// MARK: - 轻量安全令牌存储（iOS Keychain + UserDefaults 兜底）

private enum TokenVault {
    private static let service = "com.lieguoji.native.platform"
    private static let account = "session.token"
    private static let fallbackKey = "online.token.fallback.v1"

    static func load() -> String? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var ref: AnyObject?
        if SecItemCopyMatching(q as CFDictionary, &ref) == errSecSuccess,
           let data = ref as? Data,
           let s = String(data: data, encoding: .utf8), !s.isEmpty {
            return s
        }
        return UserDefaults.standard.string(forKey: fallbackKey)
    }

    static func save(_ token: String?) {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(q as CFDictionary)
        guard let token, !token.isEmpty, let data = token.data(using: .utf8) else {
            UserDefaults.standard.removeObject(forKey: fallbackKey)
            return
        }
        var item = q
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        if SecItemAdd(item as CFDictionary, nil) != errSecSuccess {
            UserDefaults.standard.set(token, forKey: fallbackKey)
        } else {
            UserDefaults.standard.removeObject(forKey: fallbackKey)
        }
    }
}

// MARK: - IPA 多源满速并发分块下载辅助（全 Sendable，严格并发与句柄安全）

private struct IPAMirrorCandidate: Sendable {
    let id: String
    let name: String
    let url: String
}

private final class SessionLifecycleBox: @unchecked Sendable {
    private let lock = NSLock()
    private var heartbeatTask: Task<Void, Never>?
    private var ipaDownloadTask: Task<Void, Never>?
    private var pathMonitor: NWPathMonitor?

    func startPathMonitor(onSatisfied: @escaping @Sendable () -> Void) {
        lock.lock()
        guard pathMonitor == nil else { lock.unlock(); return }
        let mon = NWPathMonitor()
        pathMonitor = mon
        lock.unlock()
        let q = DispatchQueue(label: "com.lieguoji.platform.netpath", qos: .utility)
        mon.pathUpdateHandler = { path in
            if path.status == .satisfied {
                onSatisfied()
            }
        }
        mon.start(queue: q)
    }

    func hasHeartbeat() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return heartbeatTask != nil
    }

    func setHeartbeat(_ task: Task<Void, Never>?) {
        lock.lock()
        let old = heartbeatTask
        heartbeatTask = task
        lock.unlock()
        old?.cancel()
    }

    func replaceIPATask(_ task: Task<Void, Never>?) {
        lock.lock()
        let old = ipaDownloadTask
        ipaDownloadTask = task
        lock.unlock()
        old?.cancel()
    }

    func invalidateAll() {
        lock.lock()
        let hb = heartbeatTask; heartbeatTask = nil
        let t1 = ipaDownloadTask; ipaDownloadTask = nil
        let mon = pathMonitor; pathMonitor = nil
        lock.unlock()
        hb?.cancel()
        t1?.cancel()
        mon?.cancel()
    }
}

private final class TokenBox: @unchecked Sendable {
    static let shared = TokenBox()
    private let lock = NSLock()
    private var value: String?
    func get() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
    func set(_ t: String?) {
        lock.lock()
        value = t
        lock.unlock()
    }
}

// MARK: - 列国纪云端行宫平台总控（登录 / 云更新 / 热更 / 签到 / 公告 / 邮件 / 排行榜）

@MainActor final class OnlinePlatform: ObservableObject {
    static let shared = OnlinePlatform()

    /// 默认专属腾讯云平台地址与计算节点（v38.0.4 统一收口至 EndpointDirectory）
    nonisolated static var defaultPlatformBase: String { EndpointDirectory.defaultPlatformBase }
    nonisolated static var defaultComputeHost: String { EndpointDirectory.defaultComputeHost }
    nonisolated static var defaultComputeEndpoints: [String] { EndpointDirectory.directComputeHosts }

    nonisolated static var apiBase: String {
        let custom = (UserDefaults.standard.string(forKey: "platform.baseURL") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? defaultPlatformBase : custom.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    /// 供后台云存档服务直接读取的当前登录令牌（非隔离线程安全访问）
    nonisolated static var currentToken: String? {
        TokenBox.shared.get()
    }
    private static func syncCachedToken(_ t: String?) {
        TokenBox.shared.set(t)
    }

    @Published private(set) var user: OnlineUser?
    @Published private(set) var archiveSession = UUID()
    @Published private(set) var server: ServerSnapshot?
    @Published private(set) var apiRTTMs: Int?
    @Published private(set) var updateInfo: AppUpdateInfo?
    @Published var showUpdateSheet = false
    @Published var showAuthSheet = false
    @Published var showHubSheet = false
    @Published var hubInitialTab = "profile"

    @Published private(set) var checkingUpdate = false
    @Published private(set) var hotpatchVersion = UserDefaults.standard.integer(forKey: "online.hotpatch.v")
    @Published private(set) var hotpatchSummary = UserDefaults.standard.string(forKey: "online.hotpatch.summary") ?? ""
    @Published private(set) var hotpatchSHA = UserDefaults.standard.string(forKey: "online.hotpatch.sha") ?? ""
    @Published private(set) var hotpatchBanner: String?
    @Published private(set) var hotpatchProgress: Double = 0
    @Published private(set) var lastCheckedAt: Date?

    @Published private(set) var announcements: [AnnouncementItem] = []
    @Published private(set) var inbox: [InboxMail] = []
    @Published private(set) var leaderboard: [LeaderboardEntry] = []
    @Published private(set) var leaderboardCategory = "provinces"

    // 创意工坊云端舆图库状态（Platform v6）
    @Published var workshopMaps: [WorkshopMapSummary] = []
    @Published var workshopLoading = false
    @Published var workshopError: String? = nil

    // IPA 站内 可续传分块下载与真实吞吐测速状态
    @Published private(set) var downloadingIPA = false
    @Published private(set) var downloadProgress: Double = 0
    @Published private(set) var downloadDetail: String = ""
    @Published var downloadedIPAURL: URL?
    @Published private(set) var mirrorResults: [MirrorProbeResult] = []
    @Published private(set) var probingMirrors = false
    @Published private(set) var activeDownloadNode: String = ""
    @Published private(set) var downloadSpeedMBs: Double = 0
    @Published var preferredMirrorIndex: Int? = nil
    @Published private(set) var cloudChangelog: [CloudChangelogEntry] = []

    var downloadRouteLabel: String { activeDownloadNode }
    var downloadSpeedMBps: Double { downloadSpeedMBs }

    private var token: String?
    private nonisolated let lifecycleBox = SessionLifecycleBox()
    @Published private(set) var ipaStatus = IPATransfer.Status()
    @Published private(set) var pausingIPA = false
    private var ipaID: UUID?
    private var ipaScanID: UUID?
    private var ipaProbeStamp: (manifest: String, cellular: Bool, time: TimeInterval)?
    private static let activeIPAKey = "updates.ipa.active.v1"
    var ipaSheetVisible = false

    private func transferID(_ info: AppUpdateInfo) -> String {
        let digest = info.ipaSha256?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let version = info.latestVersion.hasPrefix("v") ? String(info.latestVersion.dropFirst()) : info.latestVersion
        return Self.ipaDigest(Data("\(ipaChannel)|\(info.latestBuild)|\(version)|\(digest)".utf8))
    }
    private var bootstrappedOnce = false
    private var lastVersionAttempt: Date?
    private var lastPublicAttempt: Date?
    private var promptedBuild: Int?
    private var releaseLookupActive = false

    private nonisolated let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 25
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg)
    }()

    static var currentVersionString: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "11.0.0"
    }
    static var currentBuildNumber: Int {
        Int((Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "196") ?? 196
    }
    private static var deviceUUID: String {
        let k = "online.deviceId.v1"
        if let saved = UserDefaults.standard.string(forKey: k), !saved.isEmpty { return saved }
        let id = UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString
        UserDefaults.standard.set(id, forKey: k)
        return id
    }

    var isLoggedIn: Bool { user != nil && token != nil }
    var hasPendingBadge: Bool {
        if updateInfo?.hasAppUpdate == true { return true }
        if let u = user, (!u.checkedInToday || u.unreadMailCount > 0) { return true }
        return false
    }

    private init() {
        let savedToken = TokenVault.load()
        self.token = savedToken
        Self.syncCachedToken(savedToken)
        if let rawUser = UserDefaults.standard.data(forKey: "online.cachedUser.v1"),
           let decoded = try? JSONDecoder().decode(OnlineUser.self, from: rawUser) {
            self.user = decoded
        }
        observeIPA()
        // 离线冷启动恢复联网后自动触发一次云端引导与更新检测（仅在尚未成功引导时执行）
        lifecycleBox.startPathMonitor { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, !self.bootstrappedOnce, !self.checkingUpdate else { return }
                _ = await self.bootstrap(manual: false, autoPrompt: false)
            }
        }
    }

    deinit {
        lifecycleBox.invalidateAll()
        session.invalidateAndCancel()
    }

    private func persistSession(token: String?, user: OnlineUser?) {
        if self.token != token || self.user?.id != user?.id {
            archiveSession = UUID()
            inbox = []
        }
        self.token = token
        Self.syncCachedToken(token)
        TokenVault.save(token)
        self.user = user
        if let user, let data = try? JSONEncoder().encode(user) {
            UserDefaults.standard.set(data, forKey: "online.cachedUser.v1")
        } else {
            UserDefaults.standard.removeObject(forKey: "online.cachedUser.v1")
        }
    }

    private func makeRequest(_ path: String, method: String = "GET", jsonBody: [String: Any]? = nil, timeout: TimeInterval = 10) -> URLRequest? {
        guard let url = URL(string: Self.apiBase + path) else { return nil }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.httpMethod = method
        if let token, !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let jsonBody {
            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: jsonBody)
        }
        return req
    }

    // MARK: - 启动云检测（版本自动检测 + 热更新同步 + 会话续签 + 服务器态势）

    @discardableResult
    func bootstrap(manual: Bool = false, autoPrompt: Bool = false) async -> Bool {
        if !manual && bootstrappedOnce { return false }
        if checkingUpdate { return false }
        checkingUpdate = true
        lastVersionAttempt = Date()
        defer { checkingUpdate = false }

        let ver = Self.currentVersionString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "11.0.0"
        let build = Self.currentBuildNumber
        let library = archiveSession
        let path = "/api/v1/bootstrap?version=\(ver)&build=\(build)&patch=\(hotpatchVersion)"
        guard let req = makeRequest(path, method: "GET", timeout: 8) else { return false }

        let t0 = Date().timeIntervalSinceReferenceDate
        do {
            // v11.0.0 冷启动单次自动重试 + 仅在 HTTP 200 成功后锁定 bootstrappedOnce（离线冷启动稍后联网自动恢复）
            let data: Data
            let resp: URLResponse
            do {
                (data, resp) = try await session.data(for: req)
            } catch {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                (data, resp) = try await session.data(for: req)
            }
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { return false }
            let ms = max(1, Int(((Date().timeIntervalSinceReferenceDate - t0) * 1000).rounded()))
            apiRTTMs = ms

            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (root["ok"] as? Bool) == true else { return false }
            bootstrappedOnce = true

            let dec = JSONDecoder()

            if let srvObj = root["server"],
               let srvData = try? JSONSerialization.data(withJSONObject: srvObj),
               let snap = try? dec.decode(ServerSnapshot.self, from: srvData) {
                self.server = snap
            }

            if let annObj = root["announcements"],
               let annData = try? JSONSerialization.data(withJSONObject: annObj),
               let list = try? dec.decode([AnnouncementItem].self, from: annData) {
                self.announcements = list
            }

            if let clObj = root["changelog"],
               let clData = try? JSONSerialization.data(withJSONObject: clObj),
               let entries = try? dec.decode([CloudChangelogEntry].self, from: clData) {
                self.cloudChangelog = entries
            }

            if library == archiveSession, let userObj = root["user"], !(userObj is NSNull),
               let uData = try? JSONSerialization.data(withJSONObject: userObj),
               let u = try? dec.decode(OnlineUser.self, from: uData) {
                persistSession(token: self.token, user: u)
            } else if library == archiveSession && self.token != nil && (root["authExpired"] as? Bool) == true {
                // 仅当服务端明确返回 authExpired == true 时才清理过期令牌；游客账号自动静默续签
                let wasGuest = (self.user?.isGuest == true)
                persistSession(token: nil, user: nil)
                if wasGuest {
                    _ = await self.loginAsGuest()
                }
            }

            var hotpatchApplied = false
            if let hp = root["hotpatch"] as? [String: Any] {
                let pVer = (hp["patchVersion"] as? NSNumber)?.intValue ?? 0
                let summary = hp["summary"] as? String ?? ""
                let sha = hp["sha256"] as? String ?? ""
                let hasPatch = (hp["hasPatchUpdate"] as? Bool) == true
                if let cfgObj = hp["config"], !(cfgObj is NSNull),
                   let cfgData = try? JSONSerialization.data(withJSONObject: cfgObj) {
                    if hasPatch || pVer > hotpatchVersion {
                        hotpatchBanner = "正在同步云端热更 v\(pVer)…"
                        hotpatchProgress = 0.42
                        try? await Task.sleep(nanoseconds: 220_000_000)
                        hotpatchProgress = 0.88
                        _ = CloudConfig.shared.applyServerHotpatch(cfgData, patchVersion: pVer)
                        hotpatchVersion = pVer
                        hotpatchSummary = summary
                        hotpatchSHA = sha
                        UserDefaults.standard.set(pVer, forKey: "online.hotpatch.v")
                        UserDefaults.standard.set(summary, forKey: "online.hotpatch.summary")
                        UserDefaults.standard.set(sha, forKey: "online.hotpatch.sha")
                        hotpatchProgress = 1.0
                        hotpatchBanner = "云端热更 v\(pVer) 已自动生效"
                        hotpatchApplied = true
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 2_600_000_000)
                            if self.hotpatchProgress >= 1.0 {
                                withAnimation(Motion.fade) { self.hotpatchBanner = nil }
                            }
                        }
                    } else {
                        _ = CloudConfig.shared.applyServerHotpatch(cfgData, patchVersion: pVer)
                        if !summary.isEmpty { hotpatchSummary = summary }
                        if !sha.isEmpty { hotpatchSHA = sha }
                    }
                }
            }

            if let updObj = root["update"],
               let updData = try? JSONSerialization.data(withJSONObject: updObj),
               let upd = try? dec.decode(AppUpdateInfo.self, from: updData) {
                acceptUpdate(upd)
                if autoPrompt { presentAvailableUpdate(manual: manual) }
            }

            // v18.0.1：并行比对多路国内高速 CDN 的最新云端热更配置（只升不降），即便源站暂未重启也能立刻生效最新 v35+ 规则与城名修正！
            Task { @MainActor in
                _ = await CloudConfig.shared.refresh()
                if CloudConfig.shared.version > self.hotpatchVersion {
                    self.hotpatchVersion = CloudConfig.shared.version
                    UserDefaults.standard.set(CloudConfig.shared.version, forKey: "online.hotpatch.v")
                }
            }
            startHeartbeatLoop()
            return hotpatchApplied
        } catch {
            return false
        }
    }

    private func acceptUpdate(_ next: AppUpdateInfo) {
        lastCheckedAt = Date()
        // 正式包刚发布时，镜像的索引可能落后。保留本次会话已查到的较新版本。
        if let known = updateInfo, known.latestBuild > next.latestBuild, !next.forceUpdate { return }
        if updateInfo != next {
            if updateInfo.map({ transferID($0) }) != transferID(next) {
                mirrorResults = []
                preferredMirrorIndex = nil
            }
            updateInfo = next
            refreshIPAStorage()
        }
        if !ShotTour.on, !downloadingIPA, next.hasAppUpdate,
           UserDefaults.standard.string(forKey: Self.activeIPAKey) == transferID(next) {
            startIPADownload(reattaching: true)
        }
    }

    private func presentAvailableUpdate(manual: Bool) {
        guard let upd = updateInfo, upd.hasAppUpdate, !ShotTour.on, !showUpdateSheet,
              !downloadingIPA, downloadedIPAURL == nil, IPAStore.sharedURL == nil else { return }
        let dismissed = UserDefaults.standard.integer(forKey: "online.dismissedUpdateBuild")
        guard PublishedClient.shouldPrompt(upd, dismissed: dismissed, shown: promptedBuild, manual: manual) else { return }
        showUpdateSheet = true
    }

    // 系统实际呈现更新页才记一次，避免资源更新或标题抽屉占用展示位置时吞掉提示。
    func didShowUpdateSheet() {
        guard let info = updateInfo, info.hasAppUpdate else { return }
        promptedBuild = info.latestBuild
    }

    /// 返回标题或在标题停留时轻量复查。避免重新引导会话、热更和登录，也不在对局中弹窗。
    func refreshTitleVersion(returned: Bool) async {
        guard !ShotTour.on, !checkingUpdate, !releaseLookupActive, !downloadingIPA, downloadedIPAURL == nil,
              !showUpdateSheet, IPAStore.sharedURL == nil, !Task.isCancelled else { return }
        let now = Date()
        let endpoint = Self.apiBase
        let custom = UserDefaults.standard.string(forKey: "platform.baseURL")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let publicCheck = custom.isEmpty && updateInfo?.forceUpdate != true &&
            PublishedClient.due(last: lastPublicAttempt, now: now, interval: returned ? 60 : 300)
        let current = Self.currentVersionString, build = Self.currentBuildNumber
        async let publicResult: AppUpdateInfo? = publicCheck ? PublishedClient.latest(current: current, build: build) : nil
        if PublishedClient.due(last: lastVersionAttempt, now: now, interval: returned ? 60 : 300) {
            let ver = Self.currentVersionString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            guard let request = makeRequest("/api/v1/version?version=\(ver)&build=\(Self.currentBuildNumber)&patch=\(hotpatchVersion)", timeout: 6) else { return }
            lastVersionAttempt = Date()
            let previous = lastCheckedAt
            struct Reply: Decodable { let ok: Bool; let update: AppUpdateInfo }
            if let (data, response) = try? await session.data(for: request),
               (response as? HTTPURLResponse)?.statusCode == 200, !Task.isCancelled, previous == lastCheckedAt, !checkingUpdate,
               endpoint == Self.apiBase, let reply = try? JSONDecoder().decode(Reply.self, from: data), reply.ok {
                acceptUpdate(reply.update)
            }
        }
        let published = await publicResult
        guard !Task.isCancelled, endpoint == Self.apiBase, !checkingUpdate, !releaseLookupActive,
              !downloadingIPA, !HotPackManager.shared.showHotUpdateSheet else { return }
        if publicCheck {
            lastPublicAttempt = now
            if let published, published.hasAppUpdate, updateInfo?.forceUpdate != true,
               published.latestBuild > (updateInfo?.latestBuild ?? 0) {
                acceptUpdate(published)
            }
        }
        presentAvailableUpdate(manual: false)
    }

    /// 手动检查可跨过镜像同步窗口。公开源不携带会话信息，不覆盖强制更新或自定义平台。
    func checkClientRelease() async -> (applied: Bool, checked: Bool) {
        guard !checkingUpdate, !releaseLookupActive, !downloadingIPA else { return (false, false) }
        releaseLookupActive = true
        defer { releaseLookupActive = false }
        let stamp = lastCheckedAt
        let custom = UserDefaults.standard.string(forKey: "platform.baseURL")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let allowPublic = custom.isEmpty && !ShotTour.on
        let version = Self.currentVersionString, build = Self.currentBuildNumber
        async let official: AppUpdateInfo? = allowPublic ? PublishedClient.latest(current: version, build: build) : nil
        let applied = await bootstrap(manual: true, autoPrompt: false)
        if let release = await official, !Task.isCancelled, !downloadingIPA, updateInfo?.forceUpdate != true,
           release.latestBuild >= Self.currentBuildNumber,
           release.latestBuild > (updateInfo?.latestBuild ?? 0) || (stamp == lastCheckedAt && release.latestBuild == updateInfo?.latestBuild) {
            acceptUpdate(release)
        }
        return (applied, stamp != lastCheckedAt)
    }

    func dismissCurrentUpdatePrompt() {
        if let b = updateInfo?.latestBuild {
            UserDefaults.standard.set(b, forKey: "online.dismissedUpdateBuild")
        }
        showUpdateSheet = false
    }

    private func startHeartbeatLoop() {
        guard !lifecycleBox.hasHeartbeat() else { return }
        let task = Task { [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 90_000_000_000)
                await self.sendHeartbeat()
            }
        }
        lifecycleBox.setHeartbeat(task)
    }

    func sendHeartbeat() async {
        guard let req = makeRequest("/api/v1/heartbeat", method: "POST", jsonBody: [:], timeout: 6) else { return }
        let t0 = Date().timeIntervalSinceReferenceDate
        if let (data, resp) = try? await session.data(for: req),
           (resp as? HTTPURLResponse)?.statusCode == 200,
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let srvObj = root["server"],
           let srvData = try? JSONSerialization.data(withJSONObject: srvObj),
           let snap = try? JSONDecoder().decode(ServerSnapshot.self, from: srvData) {
            apiRTTMs = max(1, Int(((Date().timeIntervalSinceReferenceDate - t0) * 1000).rounded()))
            server = snap
        }
    }

    func pingServer() async -> Int? {
        guard let req = makeRequest("/api/v1/ping", method: "GET", timeout: 5) else { return nil }
        let t0 = Date().timeIntervalSinceReferenceDate
        guard let (_, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let ms = max(1, Int(((Date().timeIntervalSinceReferenceDate - t0) * 1000).rounded()))
        apiRTTMs = ms
        await sendHeartbeat()
        return ms
    }

    // MARK: - 账号认证（注册 / 登录 / 游客入世 / 转正绑定 / 编辑名帖 / 登出）

    private struct AuthResponse: Decodable {
        let ok: Bool
        let token: String?
        let user: OnlineUser?
        let error: String?
    }

    func register(username: String, password: String, nickname: String, sealChar: String, sealStyle: String) async -> String? {
        let body: [String: Any] = [
            "username": username.trimmingCharacters(in: .whitespacesAndNewlines),
            "password": password,
            "nickname": nickname.trimmingCharacters(in: .whitespacesAndNewlines),
            "sealChar": sealChar,
            "sealStyle": sealStyle,
            "deviceName": UIDevice.current.name,
            "appVersion": Self.currentVersionString
        ]
        guard let req = makeRequest("/api/v1/auth/register", method: "POST", jsonBody: body, timeout: 12) else { return "网络请求创建失败" }
        do {
            let (data, _) = try await session.data(for: req)
            let res = try JSONDecoder().decode(AuthResponse.self, from: data)
            if res.ok, let t = res.token, let u = res.user {
                persistSession(token: t, user: u)
                await refreshInbox()
                return nil
            }
            return res.error ?? "注册失败，请重试"
        } catch {
            return "连接云端服务器失败，请检查网络"
        }
    }

    func login(username: String, password: String) async -> String? {
        let body: [String: Any] = [
            "username": username.trimmingCharacters(in: .whitespacesAndNewlines),
            "password": password,
            "deviceName": UIDevice.current.name,
            "appVersion": Self.currentVersionString
        ]
        guard let req = makeRequest("/api/v1/auth/login", method: "POST", jsonBody: body, timeout: 12) else { return "网络请求创建失败" }
        do {
            let (data, _) = try await session.data(for: req)
            let res = try JSONDecoder().decode(AuthResponse.self, from: data)
            if res.ok, let t = res.token, let u = res.user {
                persistSession(token: t, user: u)
                await refreshInbox()
                return nil
            }
            return res.error ?? "账号或密令不正确"
        } catch {
            return "连接云端服务器失败，请检查网络"
        }
    }

    func loginAsGuest() async -> String? {
        let body: [String: Any] = [
            "deviceId": Self.deviceUUID,
            "deviceName": UIDevice.current.name,
            "appVersion": Self.currentVersionString
        ]
        guard let req = makeRequest("/api/v1/auth/guest", method: "POST", jsonBody: body, timeout: 12) else { return "网络请求创建失败" }
        do {
            let (data, _) = try await session.data(for: req)
            let res = try JSONDecoder().decode(AuthResponse.self, from: data)
            if res.ok, let t = res.token, let u = res.user {
                persistSession(token: t, user: u)
                await refreshInbox()
                return nil
            }
            return res.error ?? "游客入世失败"
        } catch {
            return "连接云端服务器失败，请检查网络"
        }
    }

    func bindGuest(username: String, password: String, nickname: String) async -> String? {
        let body: [String: Any] = [
            "username": username.trimmingCharacters(in: .whitespacesAndNewlines),
            "password": password,
            "nickname": nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        ]
        guard let req = makeRequest("/api/v1/auth/bind", method: "POST", jsonBody: body, timeout: 12) else { return "请先登录" }
        do {
            let (data, _) = try await session.data(for: req)
            let res = try JSONDecoder().decode(AuthResponse.self, from: data)
            if res.ok, let u = res.user {
                persistSession(token: self.token, user: u)
                return nil
            }
            return res.error ?? "绑定失败"
        } catch {
            return "连接服务器失败"
        }
    }

    func updateProfile(nickname: String, bio: String, sealChar: String, sealStyle: String) async -> String? {
        let body: [String: Any] = [
            "nickname": nickname.trimmingCharacters(in: .whitespacesAndNewlines),
            "bio": bio.trimmingCharacters(in: .whitespacesAndNewlines),
            "sealChar": sealChar,
            "sealStyle": sealStyle
        ]
        guard let req = makeRequest("/api/v1/auth/profile", method: "POST", jsonBody: body, timeout: 12) else { return "请先登录" }
        do {
            let (data, _) = try await session.data(for: req)
            let res = try JSONDecoder().decode(AuthResponse.self, from: data)
            if res.ok, let u = res.user {
                persistSession(token: self.token, user: u)
                return nil
            }
            return res.error ?? "保存名帖失败"
        } catch {
            return "连接服务器失败"
        }
    }

    func logout() async {
        if let req = makeRequest("/api/v1/auth/logout", method: "POST", jsonBody: [:], timeout: 6) {
            _ = try? await session.data(for: req)
        }
        persistSession(token: nil, user: nil)
        inbox = []
    }

    // MARK: - 每日临朝签到 / 信匣 / 天下史榜

    func dailyCheckin() async -> (ok: Bool, message: String) {
        struct CheckinResp: Decodable {
            let ok: Bool
            let already: Bool?
            let gainedExp: Int?
            let message: String?
            let error: String?
            let user: OnlineUser?
        }
        guard let req = makeRequest("/api/v1/checkin", method: "POST", jsonBody: [:], timeout: 10) else {
            return (false, "请先登临账号")
        }
        do {
            let (data, _) = try await session.data(for: req)
            let res = try JSONDecoder().decode(CheckinResp.self, from: data)
            if res.ok, let u = res.user {
                persistSession(token: self.token, user: u)
                return (true, res.message ?? "临朝签到成礼！")
            }
            return (false, res.error ?? "签到失败")
        } catch {
            return (false, "连接服务器失败")
        }
    }

    func refreshInbox() async {
        struct InboxResp: Decodable { let ok: Bool; let messages: [InboxMail]? }
        let library = archiveSession
        guard isLoggedIn, let req = makeRequest("/api/v1/inbox", method: "GET", timeout: 8) else { return }
        if let (data, resp) = try? await session.data(for: req),
           (resp as? HTTPURLResponse)?.statusCode == 200,
           let res = try? JSONDecoder().decode(InboxResp.self, from: data),
           let msgs = res.messages, library == archiveSession {
            self.inbox = msgs
        }
    }

    func markMailRead(_ mail: InboxMail) async {
        guard !mail.read, let req = makeRequest("/api/v1/inbox/\(mail.id)/read", method: "POST", jsonBody: [:], timeout: 8) else { return }
        if let idx = inbox.firstIndex(where: { $0.id == mail.id }) {
            inbox[idx].read = true
        }
        _ = try? await session.data(for: req)
        await refreshUserProfile()
    }

    func refreshUserProfile() async {
        let library = archiveSession
        guard isLoggedIn, let req = makeRequest("/api/v1/auth/me", method: "GET", timeout: 8) else { return }
        if let (data, resp) = try? await session.data(for: req),
           (resp as? HTTPURLResponse)?.statusCode == 200,
           let res = try? JSONDecoder().decode(AuthResponse.self, from: data),
           res.ok, let u = res.user, library == archiveSession, u.id == user?.id {
            persistSession(token: self.token, user: u)
        }
    }

    func refreshLeaderboard(category: String? = nil) async {
        struct LBResp: Decodable { let ok: Bool; let entries: [LeaderboardEntry]? }
        let cat = category ?? leaderboardCategory
        leaderboardCategory = cat
        guard let req = makeRequest("/api/v1/leaderboard?category=\(cat)", method: "GET", timeout: 10) else { return }
        if let (data, resp) = try? await session.data(for: req),
           (resp as? HTTPURLResponse)?.statusCode == 200,
           let res = try? JSONDecoder().decode(LBResp.self, from: data),
           let list = res.entries {
            self.leaderboard = list
        }
    }

    func reportWorldStats(worldTitle: String, topNation: String, provincesHeld: Int, totalDays: Int, nationsCount: Int, warsCount: Int, wondersCount: Int) async -> String? {
        guard isLoggedIn else { return "请先登临账号后再铭刻史册" }
        let body: [String: Any] = [
            "worldTitle": worldTitle,
            "topNation": topNation,
            "provincesHeld": provincesHeld,
            "totalDays": totalDays,
            "yearsElapsed": max(1, totalDays / 365),
            "nationsCount": nationsCount,
            "warsCount": warsCount,
            "wondersCount": wondersCount
        ]
        guard let req = makeRequest("/api/v1/stats/report", method: "POST", jsonBody: body, timeout: 12) else { return "请求构造失败" }
        do {
            let (data, _) = try await session.data(for: req)
            let res = try JSONDecoder().decode(AuthResponse.self, from: data)
            if res.ok {
                if let u = res.user { persistSession(token: self.token, user: u) }
                await refreshLeaderboard()
                return nil
            }
            return res.error ?? "铭刻史册失败"
        } catch {
            return "连接服务器失败"
        }
    }

    // MARK: - 256 KB 吞吐测速择优 + 多源并发与断点续传 IPA（下完即刻呼出安装/自签共享窗）

    nonisolated static func mirrorLabel(for urlString: String) -> String {
        let lower = urlString.lowercased()
        if lower.contains("cdn.gh-proxy.org") { return "国内高速主线 A" }
        if lower.contains("edgeone.gh-proxy.com") { return "腾讯云 EdgeOne 专线" }
        if lower.contains("gh-proxy.org") { return "国内高速主线 B" }
        if lower.contains("gh-proxy.com") { return "国内加速节点 C" }
        if lower.contains("ghfast.top") { return "极速镜像节点 D" }
        if lower.contains("lieguoji-edge.pages.dev") { return "Cloudflare 海外边缘" }
        if lower.contains("github.com") || lower.contains("githubusercontent.com") { return "GitHub 直连" }
        if EndpointDirectory.isOriginEndpoint(urlString) || lower.contains("/downloads/") { return "腾讯云源站兜底" }
        if let host = URL(string: urlString)?.host, !host.isEmpty { return host }
        return "加速节点"
    }

    nonisolated private static func mirrorDisplayName(for urlString: String) -> String {
        mirrorLabel(for: urlString)
    }

    nonisolated private static func isOriginFallbackURL(_ urlString: String) -> Bool {
        EndpointDirectory.isOriginEndpoint(urlString)
    }

    nonisolated private static func isBrokenMirrorURL(_ urlString: String) -> Bool {
        let lower = urlString.lowercased()
        return lower.contains("lieguoji-web.pages.dev") || lower.contains("lieguoji-edge.pages.dev")
    }

    nonisolated private static func buildMirrorCandidates(
        info: AppUpdateInfo?,
        preferredURL: String?,
        priorResults: [MirrorProbeResult],
        includeLatestFallback: Bool
    ) -> [IPAMirrorCandidate] {
        var out: [IPAMirrorCandidate] = []
        var deferredOrigins: [IPAMirrorCandidate] = []
        var seen = Set<String>()

        func appendUnique(id: String, name: String? = nil, url: String, allowOriginEarly: Bool = false) {
            let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  !isBrokenMirrorURL(trimmed),
                  URL(string: trimmed) != nil,
                  !seen.contains(trimmed) else { return }
            seen.insert(trimmed)
            let candidate = IPAMirrorCandidate(id: id, name: name ?? mirrorLabel(for: trimmed), url: trimmed)
            if isOriginFallbackURL(trimmed) && !allowOriginEarly {
                deferredOrigins.append(candidate)
            } else {
                out.append(candidate)
            }
        }

        if let preferredURL, !preferredURL.isEmpty {
            appendUnique(id: "preferred", url: preferredURL, allowOriginEarly: true)
        }

        for r in priorResults where r.ok && !isOriginFallbackURL(r.url) {
            appendUnique(id: r.id, name: mirrorLabel(for: r.url), url: r.url)
        }

        if let info, !info.latestVersion.isEmpty, info.latestBuild > 0 {
            let ver = info.latestVersion.hasPrefix("v") ? String(info.latestVersion.dropFirst()) : info.latestVersion
            let tag = "v\(ver)"
            let fname = "lieguoji-\(ver)-build\(info.latestBuild)-unsigned.ipa"
            let ghAsset = "https://github.com/Ethanhui6/lieguoji-web/releases/download/\(tag)/\(fname)"

            appendUnique(id: "cdn-gh-proxy-org", name: "国内高速主线 A", url: "https://cdn.gh-proxy.org/\(ghAsset)")
            appendUnique(id: "edgeone-gh-proxy", name: "腾讯云 EdgeOne 专线", url: "https://edgeone.gh-proxy.com/\(ghAsset)")
            appendUnique(id: "gh-proxy-com", name: "国内加速节点 C", url: "https://gh-proxy.com/\(ghAsset)")
            appendUnique(id: "gh-proxy-org", name: "国内高速主线 B", url: "https://gh-proxy.org/\(ghAsset)")
            appendUnique(id: "ghfast-top", name: "极速镜像节点 D", url: "https://ghfast.top/\(ghAsset)")
            if let extras = info.ipaMirrors {
                for (idx, raw) in extras.enumerated() {
                    appendUnique(id: "mirror-\(idx)", url: raw)
                }
            }
            appendUnique(id: "github-direct", name: "GitHub 直连", url: ghAsset)
            if !info.directIpaUrl.isEmpty {
                appendUnique(id: "direct-ipa", url: info.directIpaUrl)
            }
        } else {
            if let info {
                if let extras = info.ipaMirrors {
                    for (idx, raw) in extras.enumerated() {
                        appendUnique(id: "mirror-\(idx)", url: raw)
                    }
                }
                if !info.directIpaUrl.isEmpty {
                    appendUnique(id: "direct-ipa", url: info.directIpaUrl)
                }
            }
        }

        _ = includeLatestFallback

        let originBase = OnlinePlatform.apiBase
        appendUnique(id: "tencent-origin", name: "腾讯云源站兜底", url: "\(originBase)/downloads/lieguoji-latest.ipa")
        if originBase != OnlinePlatform.defaultPlatformBase {
            appendUnique(id: "tencent-origin-default", name: "腾讯云源站兜底", url: "\(OnlinePlatform.defaultPlatformBase)/downloads/lieguoji-latest.ipa")
        }

        out.append(contentsOf: deferredOrigins)
        return out
    }

    nonisolated private static func parseTotalBytes(fromContentRange header: String?) -> Int64? {
        guard let header, let slash = header.lastIndex(of: "/") else { return nil }
        let suffix = header[header.index(after: slash)...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard let total = Int64(suffix), total > 0 else { return nil }
        return total
    }

    nonisolated static func sha256OfFile(at url: URL) -> String? {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? fh.close() }
        var hasher = SHA256()
        while true {
            if Task.isCancelled { return nil }
            do {
                guard let chunk = try fh.read(upToCount: 262_144), !chunk.isEmpty else { break }
                hasher.update(data: chunk)
            } catch {
                return nil
            }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    // Compare the time for a two-MiB piece, including one round trip per request.
    // A 256-KiB burst on a distant mirror is often faster than its sustained rate.
    nonisolated private static func sortProbeResults(_ results: inout [MirrorProbeResult]) {
        func seconds(_ node: MirrorProbeResult) -> Double {
            Double(node.latencyMs ?? 60_000) / 1_000 + 2 / max(node.speedMBps, 0.001)
        }
        results.sort { a, b in
            if a.ok != b.ok { return a.ok }
            if a.ok {
                if a.supportsRange != b.supportsRange { return a.supportsRange }
                if seconds(a) != seconds(b) { return seconds(a) < seconds(b) }
            }
            return a.url < b.url
        }
    }

    nonisolated static func ipaDigest(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    nonisolated private static func probeSingleMirror256K(_ candidate: IPAMirrorCandidate, network: IPAHTTP) async -> MirrorProbeResult {
        let failed = MirrorProbeResult(id: candidate.id, name: candidate.name, url: candidate.url, latencyMs: nil, speedMBs: nil, ok: false)
        let piece = IPAPiece(index: 0, start: 0, end: 262_143)
        guard let url = URL(string: candidate.url),
              let reply = try? await network.read(url: url, piece: piece, probe: true),
              reply.data.starts(with: [0x50, 0x4b, 0x03, 0x04]) else { return failed }
        let http = reply.response
        let range = http.value(forHTTPHeaderField: "Content-Range")
        let length = http.value(forHTTPHeaderField: "Content-Length").flatMap(Int64.init)
        let supports = http.statusCode == 206
        guard let total = supports ? parseTotalBytes(fromContentRange: range) : length, total > 0 else { return failed }
        let actual = IPAPiece(index: 0, start: 0, end: min(total - 1, piece.end))
        guard reply.data.count == actual.length else { return failed }
        if supports && !IPARangeResponse.validate(status: http.statusCode, header: range, type: nil, encoding: nil,
                                                 piece: actual, total: total, length: length) { return failed }
        return MirrorProbeResult(id: candidate.id, name: candidate.name, url: candidate.url,
                                 latencyMs: max(1, Int(reply.latency * 1_000)),
                                 speedMBs: Double(reply.data.count) / 1_048_576 / reply.duration,
                                 ok: true, supportsRange: supports, contentLength: total, strongETag: reply.strongETag)
    }

    nonisolated private static func runConcurrent256KProbe(candidates: [IPAMirrorCandidate], cellular: Bool,
                                                          expected: Int64? = nil, preferred: String? = nil) async -> [MirrorProbeResult] {
        let network = IPAHTTP(cellular: cellular)
        defer { network.finish() }
        var results = [MirrorProbeResult]()
        await withTaskGroup(of: MirrorProbeResult.self) { group in
            for candidate in candidates.prefix(16) {
                guard !Task.isCancelled else { break }
                group.addTask { await probeSingleMirror256K(candidate, network: network) }
            }
            for await result in group {
                if group.isCancelled { break }
                results.append(result)
                // Manual diagnostics test the whole list. For a normal download,
                // don't leave the player waiting for a dead fourth or fifth host.
                if let expected, expected > 0,
                   results.filter({ $0.ok && $0.supportsRange && $0.contentLength == expected }).count >= 3,
                   preferred == nil || results.contains(where: { $0.url == preferred }) {
                    group.cancelAll()
                    break
                }
            }
        }
        sortProbeResults(&results)
        return results
    }

    var allowCellularIPA: Bool {
        get { UserDefaults.standard.object(forKey: "updates.ipa.cellular") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "updates.ipa.cellular") }
    }

    // Store the user's release channel, never a transient endpoint chosen by failover.
    private var ipaChannel: String {
        let custom = (UserDefaults.standard.string(forKey: "platform.baseURL") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return custom.isEmpty ? "lieguoji-public" : custom
    }

    func probeMirrors() async { await probeDownloadMirrors() }

    func probeDownloadMirrors() async {
        guard !probingMirrors, !downloadingIPA else { return }
        probingMirrors = true
        defer { probingMirrors = false }
        let current = updateInfo
        let candidates = Self.buildMirrorCandidates(info: current, preferredURL: nil, priorResults: [], includeLatestFallback: false)
        let cellular = allowCellularIPA
        let found = await Self.runConcurrent256KProbe(candidates: candidates, cellular: cellular)
        guard !Task.isCancelled, let current, current == updateInfo, !downloadingIPA else { return }
        ipaProbeStamp = (transferID(current), cellular, ProcessInfo.processInfo.systemUptime)
        mirrorResults = found
    }

    private func applyIPA(_ value: IPATransfer.Status) {
        ipaStatus = value
        downloadDetail = value.message
        downloadSpeedMBs = value.speed
        activeDownloadNode = value.source
        downloadProgress = value.total > 0 ? min(1, max(0, Double(max(value.committed, value.received)) / Double(value.total))) : 0
    }

    private func observeIPA() {
        for name in [Notification.Name.ipaStorageChanged, UIApplication.didBecomeActiveNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(ipaNotification(_:)), name: name, object: nil)
        }
        refreshIPAStorage()
    }

    @objc private func ipaNotification(_ notification: Notification) {
        refreshIPAStorage()
    }

    @objc func refreshIPAStorage() {
        guard !downloadingIPA else { return }
        let scan = UUID()
        ipaScanID = scan
        let info = updateInfo
        Task { [weak self] in
            let restored = await Task.detached(priority: .utility) {
                let entries = IPAStore.list().sorted { $0.modified > $1.modified }
                let selected = entries.first(where: { $0.build == info?.latestBuild && $0.version == info?.latestVersion })
                    ?? entries.first(where: { $0.partial }) ?? entries.first
                if let selected { return IPATransfer.restore(selected) }
                return IPATransfer.Status(total: info?.ipaSizeBytes ?? 0, available: IPATransfer.space(IPAStore.directory))
            }.value
            guard let self, self.ipaScanID == scan, !self.downloadingIPA else { return }
            self.applyIPA(restored)
        }
    }

    private func receiveIPA(_ stage: IPATransfer.Status, id: UUID) {
        guard ipaID == id, downloadingIPA, !pausingIPA, !ipaStatus.verifying || stage.verifying else { return }
        applyIPA(stage)
    }

    private func probeForTransfer(_ candidates: [IPAMirrorCandidate], pinnedURL: String?, plan: IPATransfer.Plan,
                                  manifest: String, id: UUID, saved: IPADownloadJournal.Index?) async throws -> [MirrorProbeResult] {
        try Task.checkCancellation()
        guard ipaID == id, !pausingIPA else { throw CancellationError() }
        // A journal alone does not mean its old endpoint is still reachable.
        // Preserve a live system transfer unless the player chose a different host.
        if let saved, saved.singleStream, pinnedURL == nil || pinnedURL == saved.source,
           let node = candidates.first(where: { $0.url == saved.source }), let url = URL(string: node.url) {
            let (request, key) = IPAHTTP.transferRequest(url: url, digest: plan.sha256, cellular: plan.cellular)
            if await BackgroundTransfer.shared.runningBytes(request, id: key) != nil {
                try Task.checkCancellation()
                return [MirrorProbeResult(id: node.id, name: node.name, url: node.url, latencyMs: nil, speedMBs: nil,
                                          ok: true, supportsRange: false, contentLength: saved.target.total,
                                          strongETag: saved.strongETag)]
            }
        }
        let preferred = pinnedURL ?? saved?.source
        let results: [MirrorProbeResult]
        if let stamp = ipaProbeStamp, stamp.manifest == manifest, stamp.cellular == plan.cellular,
           ProcessInfo.processInfo.systemUptime - stamp.time < 120,
           mirrorResults.contains(where: { $0.ok && (plan.size == nil || $0.contentLength == plan.size) }),
           preferred == nil || mirrorResults.contains(where: { $0.url == preferred && $0.ok }) {
            results = mirrorResults
        } else {
            results = await Self.runConcurrent256KProbe(candidates: candidates, cellular: plan.cellular,
                expected: saved != nil && plan.hashes == nil ? nil : plan.size, preferred: preferred)
            try Task.checkCancellation()
            guard ipaID == id, !pausingIPA else { throw CancellationError() }
            ipaProbeStamp = (manifest, plan.cellular, ProcessInfo.processInfo.systemUptime)
            mirrorResults = results
        }
        guard let pinnedURL, let pinned = results.first(where: { $0.url == pinnedURL && $0.ok }) else { return results }
        return [pinned] + results.filter { $0.url != pinnedURL }
    }

    func startIPADownload(preferredMirrorURL: String? = nil, reattaching: Bool = false) {
        guard !downloadingIPA, downloadedIPAURL == nil, IPAStore.sharedURL == nil else { return }
        guard let info = updateInfo, let digest = info.ipaSha256?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              IPAIdentity.validDigest(digest) else {
            downloadDetail = IPATransferError.noManifest.localizedDescription
            return
        }
        let version = info.latestVersion.hasPrefix("v") ? String(info.latestVersion.dropFirst()) : info.latestVersion
        let filename = "lieguoji-\(version)-b\(info.latestBuild).ipa"
        guard IPAStore.validName(filename) else {
            downloadDetail = "无效的发布版本，请重新检查更新。"
            return
        }
        let pinned = preferredMirrorURL ?? preferredMirrorIndex.flatMap { mirrorResults.indices.contains($0) ? mirrorResults[$0].url : nil }
        let manifest = transferID(info)
        let candidates = Self.buildMirrorCandidates(info: info, preferredURL: pinned, priorResults: [], includeLatestFallback: true)
        let plan = IPATransfer.Plan(channel: ipaChannel, version: version, build: info.latestBuild,
                                    size: info.ipaSizeBytes, sha256: digest, hashes: info.ipaChunkSha256?.map { $0.lowercased() },
                                    destination: IPAStore.directory.appendingPathComponent(filename), cellular: allowCellularIPA,
                                    publishedMiB: info.ipaSizeMB, pinned: pinned)
        let id = UUID()
        ipaID = id
        ipaScanID = nil
        pausingIPA = false
        downloadingIPA = true
        UserDefaults.standard.set(manifest, forKey: Self.activeIPAKey)
        applyIPA(IPATransfer.Status(total: plan.size ?? 0, available: ipaStatus.available))
        downloadDetail = "正在核对本地安装包和可用空间…"
        let task = Task { [weak self] in
            guard let self else { return }
            do {
                try Task.checkCancellation()
                await BackgroundTransfer.shared.activate(.ipa)
                try Task.checkCancellation()
                let url = try await IPATransfer.run(plan, probe: { [weak self] saved in
                    guard let self else { throw CancellationError() }
                    return try await self.probeForTransfer(candidates, pinnedURL: pinned, plan: plan, manifest: manifest, id: id, saved: saved)
                }, notify: { [weak self] stage in await self?.receiveIPA(stage, id: id) })
                guard self.ipaID == id else { return }
                let size = IPADownloadJournal.regularSize(url) ?? plan.size ?? 0
                var ready = IPATransfer.Status(file: url, total: size, committed: size, ready: true)
                ready.message = "已通过校验。请分享到签名工具完成安装，可随时再次分享。"
                self.applyIPA(ready)
                if self.updateInfo?.ipaSha256?.lowercased() == plan.sha256,
                   self.updateInfo?.latestBuild == plan.build, self.ipaChannel == plan.channel, !self.pausingIPA {
                    if !reattaching, self.ipaSheetVisible, UIApplication.shared.applicationState == .active {
                        self.downloadedIPAURL = url
                        GameFeel.shared.notify(.success)
                    }
                } else { self.downloadDetail = IPATransferError.changed.localizedDescription }
            } catch {
                guard self.ipaID == id else { return }
                // The user can pause during disk inspection or probing, before
                // the new process has attached listeners to the old OS tasks.
                // Failure also clears activeIPAKey below, so an orphan must
                // not continue spending data after the UI reports a stop.
                await BackgroundTransfer.shared.pause(.ipa) { request in
                    guard let address = request.url?.absoluteString else { return [] }
                    let id = "ipa|\(plan.sha256)|\(address)"
                    return [id, id + "|full"]
                }
                // No overlapping writer while the latest on-disk bitmap is being rechecked.
                let restored = await Task.detached(priority: .utility) {
                    let entries = IPAStore.list()
                    return entries.first(where: { $0.url == plan.destination.appendingPathExtension("part") || $0.url == plan.destination })
                        .map(IPATransfer.restore)
                }.value
                var status = restored ?? IPATransfer.Status(total: plan.size ?? 0, available: self.ipaStatus.available)
                if self.pausingIPA || Task.isCancelled {
                    if restored == nil { status.message = "已停止，尚无可保留的分片。" }
                } else if let transfer = error as? IPATransferError {
                    status.message = transfer.localizedDescription
                    if transfer == .corrupt || transfer == .incompatible { status.ready = false }
                } else if (error as NSError).domain == NSCocoaErrorDomain {
                    status.message = IPATransferError.disk.localizedDescription
                } else { status.message = IPATransferError.noSource.localizedDescription }
                self.ipaProbeStamp = nil
                self.applyIPA(status)
            }
            UserDefaults.standard.removeObject(forKey: Self.activeIPAKey)
            self.ipaID = nil
            self.pausingIPA = false
            self.downloadingIPA = false
        }
        lifecycleBox.replaceIPATask(task)
    }

    func pauseIPADownload() {
        guard downloadingIPA, !pausingIPA, !ipaStatus.verifying else { return }
        pausingIPA = true
        downloadSpeedMBs = 0
        UserDefaults.standard.removeObject(forKey: Self.activeIPAKey)
        downloadDetail = "正在暂停，等待分片写入完成…"
        lifecycleBox.replaceIPATask(nil)
    }

    func discardIPA(_ selected: IPAStore.Entry) {
        guard !downloadingIPA else { return }
        do {
            guard let item = IPAStore.list().first(where: { $0.id == selected.id }),
                  item.modified == selected.modified, item.bytes == selected.bytes else { throw IPATransferError.changed }
            try IPAStore.discard(item.url)
            applyIPA(IPATransfer.Status(message: "已删除本次下载，存档和作品均保留。"))
        } catch { downloadDetail = "文件已变化或正在分享，无法删除。请稍后再试。" }
    }


    // MARK: - 御前司礼监 · 管理员中枢接口（服务端严格校验 ethanhui 管理员令牌）

    private struct SimpleResp: Decodable {
        let ok: Bool
        let error: String?
    }

    func fetchAdminOverview() async -> AdminOverview? {
        struct Wrap: Decodable { let ok: Bool; let overview: AdminOverview? }
        guard let req = makeRequest("/api/v1/admin/overview", method: "GET", timeout: 10) else { return nil }
        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let wrap = try? JSONDecoder().decode(Wrap.self, from: data), wrap.ok else { return nil }
        return wrap.overview
    }

    func fetchAdminUsers(query: String = "") async -> [AdminUserRow] {
        struct Wrap: Decodable { let ok: Bool; let users: [AdminUserRow]? }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        guard let req = makeRequest("/api/v1/admin/users?q=\(q)", method: "GET", timeout: 10) else { return [] }
        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let wrap = try? JSONDecoder().decode(Wrap.self, from: data), wrap.ok else { return [] }
        return wrap.users ?? []
    }

    func adminPost(_ path: String, body: [String: Any]) async -> String? {
        guard let req = makeRequest(path, method: "POST", jsonBody: body, timeout: 12) else { return "网络请求失败" }
        do {
            let (data, _) = try await session.data(for: req)
            let res = try JSONDecoder().decode(SimpleResp.self, from: data)
            return res.ok ? nil : (res.error ?? "操作失败")
        } catch {
            return "连接服务器失败"
        }
    }

    func adminDeleteAnnouncement(id: Int) async -> String? {
        guard let req = makeRequest("/api/v1/admin/announcement/\(id)", method: "DELETE", timeout: 10) else { return "请求失败" }
        do {
            let (data, _) = try await session.data(for: req)
            let res = try JSONDecoder().decode(SimpleResp.self, from: data)
            if res.ok { _ = await bootstrap(manual: true, autoPrompt: false) }
            return res.ok ? nil : (res.error ?? "删除失败")
        } catch {
            return "连接服务器失败"
        }
    }

    // MARK: - 平台 v6 创意工坊云端舆图 API（浏览 / 下载 / 上传 / 点赞）

    private enum WorkshopError: LocalizedError {
        case message(String)
        var errorDescription: String? {
            if case .message(let m) = self { return m }
            return nil
        }
    }

    func fetchWorkshopMaps(region: String = "all", query: String = "") async -> [WorkshopMapSummary] {
        struct ListResp: Decodable {
            let ok: Bool
            let maps: [WorkshopMapSummary]?
            let error: String?
        }
        workshopLoading = true
        workshopError = nil
        defer { workshopLoading = false }

        var items: [URLQueryItem] = []
        let cleanRegion = region.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanRegion.isEmpty && cleanRegion.lowercased() != "all" {
            items.append(URLQueryItem(name: "region", value: cleanRegion))
        }
        let cleanQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanQuery.isEmpty {
            items.append(URLQueryItem(name: "q", value: cleanQuery))
        }
        var comps = URLComponents(string: Self.apiBase + "/api/v1/maps")
        if !items.isEmpty { comps?.queryItems = items }
        guard let url = comps?.url else {
            workshopError = "无效的工坊接口地址"
            return []
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        req.httpMethod = "GET"
        if let token, !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                workshopError = "获取工坊舆图列表失败"
                return []
            }
            let decoded = try JSONDecoder().decode(ListResp.self, from: data)
            if decoded.ok {
                let list = decoded.maps ?? []
                self.workshopMaps = list
                return list
            }
            workshopError = decoded.error ?? "获取工坊舆图列表失败"
            return []
        } catch {
            workshopError = "连接工坊服务器失败：\(error.localizedDescription)"
            return []
        }
    }

    func downloadWorkshopScenario(id: String) async throws -> HistoricalScenario {
        struct DetailResp: Decodable {
            let ok: Bool
            let map: WorkshopMapSummary?
            let scenario: HistoricalScenario?
            let error: String?
        }
        let encodedId = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        guard let req = makeRequest("/api/v1/maps/\(encodedId)", method: "GET", timeout: 20) else {
            throw WorkshopError.message("无效的舆图下载地址")
        }
        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let decoded = try JSONDecoder().decode(DetailResp.self, from: data)
        guard (200..<300).contains(status), decoded.ok, let scenario = decoded.scenario else {
            throw WorkshopError.message(decoded.error ?? "下载舆图失败（HTTP \(status)）")
        }
        if let updatedMap = decoded.map, let idx = workshopMaps.firstIndex(where: { $0.id == updatedMap.id }) {
            workshopMaps[idx] = updatedMap
        }
        return scenario
    }

    func uploadWorkshopScenario(_ scenario: HistoricalScenario, authorName: String? = nil) async throws -> WorkshopMapSummary {
        struct UploadBody: Encodable {
            let scenario: HistoricalScenario
            let authorName: String?
        }
        struct UploadResp: Decodable {
            let ok: Bool
            let id: String?
            let map: WorkshopMapSummary?
            let error: String?
        }
        guard let url = URL(string: Self.apiBase + "/api/v1/maps/upload") else {
            throw WorkshopError.message("无效的工坊上传地址")
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        if let token, !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let trimmedAuthor = authorName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let payload = UploadBody(scenario: scenario, authorName: (trimmedAuthor?.isEmpty == false) ? trimmedAuthor : nil)
        req.httpBody = try JSONEncoder().encode(payload)

        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let decoded = try JSONDecoder().decode(UploadResp.self, from: data)
        guard (200..<300).contains(status), decoded.ok, let summary = decoded.map else {
            throw WorkshopError.message(decoded.error ?? "上传舆图失败（HTTP \(status)）")
        }
        if let idx = workshopMaps.firstIndex(where: { $0.id == summary.id }) {
            workshopMaps[idx] = summary
        } else {
            workshopMaps.insert(summary, at: 0)
        }
        return summary
    }

    func likeWorkshopMap(id: String) async -> Int? {
        struct LikeResp: Decodable {
            let ok: Bool
            let likes: Int?
        }
        let encodedId = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        guard let req = makeRequest("/api/v1/maps/\(encodedId)/like", method: "POST", jsonBody: [:], timeout: 10) else {
            return nil
        }
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let decoded = try? JSONDecoder().decode(LikeResp.self, from: data),
              decoded.ok, let newLikes = decoded.likes else {
            return nil
        }
        if let idx = workshopMaps.firstIndex(where: { $0.id == id }) {
            workshopMaps[idx].likes = newLikes
        }
        return newLikes
    }
}
