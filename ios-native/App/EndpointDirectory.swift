import Foundation

/// 统一网络端点配置中枢（v38.0.4 架构收口）：
/// 集中管理云端行宫平台地址、专属计算服直连线路、边缘中转网关与可选远程配图基址，
/// 支持运行时由云端配置热更新覆写与故障降级，彻底消除硬编码 IP 散落全工程各处。
enum EndpointDirectory {
    private static let lock = NSLock()
    private static var dynamicPlatformBase: String?
    private static var dynamicComputeHosts: [String] = []

    /// 默认云端行宫平台基址（玩家手动设置的自定义地址优先，其次云端热更覆写，最后内置默认地址）。
    static var defaultPlatformBase: String {
        if let saved = UserDefaults.standard.string(forKey: "platform.baseURL")?.trimmingCharacters(in: .whitespacesAndNewlines),
           !saved.isEmpty {
            return saved.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
        lock.lock()
        let dyn = dynamicPlatformBase
        lock.unlock()
        if let dyn, !dyn.isEmpty { return dyn.trimmingCharacters(in: CharacterSet(charactersIn: "/")) }
        return "http://111.230.153.235"
    }

    /// 默认主计算服地址（IP:Port 或 Domain:Port）。
    static var defaultComputeHost: String {
        directComputeHosts.first ?? "111.230.153.235:8765"
    }

    /// 全量可用直连计算服线路（按优先级排序：原生主线 → 容灾专线 → 443 穿透备用）。
    static var directComputeHosts: [String] {
        lock.lock()
        let dyn = dynamicComputeHosts
        lock.unlock()
        if !dyn.isEmpty { return dyn }
        return [
            "111.230.153.235:8765",
            "111.230.153.235:8443",
            "111.230.153.235:443",
        ]
    }

    /// 中转网关基址列表（优先国内可达节点）。
    static let relayGatewayBases: [String] = [
        "https://claude-native-map.lieguoji-web.pages.dev/api/relay",
        "https://lieguoji-web.pages.dev/api/relay",
    ]

    /// 平台源站主机名特征，用于区分源站与高速外镜。
    static var originHostToken: String {
        URL(string: defaultPlatformBase)?.host ?? "111.230.153.235"
    }

    /// 可选云端高清历史配图基址（仅在玩家允许联网增强画卷且离线包未命中时按需使用）。
    static var eventArtBaseURL: String {
        let base = defaultPlatformBase.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if base.contains(":8080") {
            return "\(base)/api/v1/event-art"
        }
        if let comp = URLComponents(string: base), comp.port == nil, let host = comp.host {
            let scheme = comp.scheme ?? "http"
            return "\(scheme)://\(host):8080/api/v1/event-art"
        }
        return "\(base)/api/v1/event-art"
    }

    /// 判断给定 URL 字符串是否指向低带宽源站。
    static func isOriginEndpoint(_ urlString: String) -> Bool {
        let lower = urlString.lowercased()
        let token = originHostToken.lowercased()
        return (!token.isEmpty && lower.contains(token))
            || lower.contains("/api/v1/hotpack/")
            || lower.contains("/downloads/lieguoji-latest.ipa")
    }

    /// 识别线路标准 ID（供 UI 展示与路由持久化）。
    static func routeIdentifier(for address: String) -> String? {
        let lower = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let token = originHostToken.lowercased()
        if lower == "\(token):443" { return "tencent-443" }
        if lower == "\(token):8765" { return "tencent-8765" }
        if lower == "\(token):8443" { return "tencent-8443" }
        return nil
    }

    /// 运行时应用云端下发的新端点，无需发版即可无感迁服或切域名/HTTPS。
    static func applyRemoteOverrides(platformBase: String?, computeHosts: [String]?) {
        lock.lock()
        if let p = platformBase?.trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty {
            dynamicPlatformBase = p
        }
        if let list = computeHosts?.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }).filter({ !$0.isEmpty }),
           !list.isEmpty {
            dynamicComputeHosts = list
        }
        lock.unlock()
    }
}
