import Foundation
import LieguojiCore

/// 云更新配置引擎：优先从列国纪专属腾讯云平台服（/api/v1/bootstrap）实时热加载平衡数值、
/// 推演节拍、服务器节点与开服公告；离线或未连接时平滑回落至本地持久化缓存与 GitHub CDN。
@MainActor final class CloudConfig: ObservableObject {
    static let shared = CloudConfig()
    struct Payload: Decodable {
        var version: Int?
        var notice: String?
        var computeHost: String?
        var assetCDNBase: String?
        var pace: [String: Int]?
        var tuning: Tuning?
        var cityNameOverrides: [String: String]?
    }
    @Published private(set) var notice: String?
    @Published private(set) var version = 0
    @Published private(set) var computeHost: String?
    @Published private(set) var assetCDNBase: String?
    @Published private(set) var tuning: Tuning?
    nonisolated static let assetCDNStorageKey = "cloudConfig.assetCDNBase.v19"
    @Published private(set) var cityOverrideCount: Int = 0
    @Published private(set) var lastAppliedAt: Date? = nil
    /// Days per step by speed (1×, 2×, …), overriding the built-in table where given.
    private(set) var pace: [Int: Int] = [:]
    /// The Tuning as JSON, for the engine.
    private(set) var tuningData: Data?
    /// 热更城市名修正表（随时通过服务器 hotpatch 下发，无需重装 IPA 即可修正地图地名）。
    private(set) var cityNameOverrides: [String: String] = [:]
    static let urls = [
        "https://cdn.jsdelivr.net/gh/Ethanhui6/lieguoji-web@main/ios-native/Cloud/config.json",
        "https://cdn.gh-proxy.org/https://raw.githubusercontent.com/Ethanhui6/lieguoji-web/main/ios-native/Cloud/config.json",
        "https://edgeone.gh-proxy.com/https://raw.githubusercontent.com/Ethanhui6/lieguoji-web/main/ios-native/Cloud/config.json",
        "https://raw.githubusercontent.com/Ethanhui6/lieguoji-web/main/ios-native/Cloud/config.json"
    ]
    static let key = "cloudConfig.v1"

    private init() {
        if let d = UserDefaults.standard.data(forKey: Self.key) {
            _ = apply(d)
        }
    }

    private func apply(_ data: Data) -> Bool {
        guard let p = try? JSONDecoder().decode(Payload.self, from: data) else { return false }
        // v11.0.0 单调版本守卫：防止低版本 GitHub 静态配置回滚平台服已下发的高版本热调数值
        if let incoming = p.version, incoming > 0, incoming < version {
            return false
        }
        // v11.0.0 永久关闭跑马灯横幅
        notice = nil
        version = max(version, p.version ?? 0)
        if let host = p.computeHost, !host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            computeHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let cdn = p.assetCDNBase?.trimmingCharacters(in: .whitespacesAndNewlines), !cdn.isEmpty {
            let clean = cdn.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            assetCDNBase = clean
            UserDefaults.standard.set(clean, forKey: Self.assetCDNStorageKey)
        }
        pace = Dictionary((p.pace ?? [:]).compactMap { k, v in Int(k).map { ($0, max(1, min(60, v))) } }, uniquingKeysWith: { a, _ in a })
        tuning = p.tuning
        tuningData = p.tuning.flatMap { try? JSONEncoder().encode($0) }
        if let overrides = p.cityNameOverrides, !overrides.isEmpty {
            cityNameOverrides = overrides
            cityOverrideCount = overrides.count
            HistoricalBasemaps.applyCityNameOverrides(overrides)
        }
        lastAppliedAt = Date()
        return true
    }

    /// 接入专属平台服务器下发的热更配置包（只升不降，避免旧源站覆盖更新的 CDN 热更规则）。
    @discardableResult
    func applyServerHotpatch(_ configData: Data, patchVersion: Int) -> Bool {
        let decodedVer = (try? JSONDecoder().decode(Payload.self, from: configData).version) ?? 0
        let incomingVer = max(patchVersion, decodedVer)
        guard incomingVer >= version || version == 0 else { return false }
        let old = UserDefaults.standard.data(forKey: Self.key)
        guard apply(configData) else { return false }
        if incomingVer > version { version = incomingVer }
        UserDefaults.standard.set(configData, forKey: Self.key)
        return old != configData
    }

    /// 兜底/并行拉取仓库静态云配置（国内多路高速 CDN，只升不降，无需等待云主机重启即可生效最新规则）。
    @discardableResult
    func refresh() async -> Bool {
        for s in Self.urls {
            guard let url = URL(string: s) else { continue }
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { continue }
            let incomingVer = (try? JSONDecoder().decode(Payload.self, from: data).version) ?? 0
            if incomingVer > 0 && incomingVer < version { continue }
            let old = UserDefaults.standard.data(forKey: Self.key)
            guard apply(data) else { continue }
            UserDefaults.standard.set(data, forKey: Self.key)
            return old != data
        }
        return false
    }
}
