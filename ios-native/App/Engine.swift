import SwiftUI
import WebKit
import LieguojiCore

/// The web game's own engine (src/native-bridge/engine.ts, bundled as Resources/Engine/engine.js),
/// hosted in an invisible WebKit context so it runs with the JavaScript JIT. Nothing of it is ever
/// shown: the app draws the map and every panel natively and only exchanges JSON with the engine.
@MainActor final class EngineHost: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    private(set) var web: WKWebView
    private var ready: CheckedContinuation<Void, Error>?
    private var loaded = false
    /// Calls on their way through the engine; a timeout, a reset or a dead engine answers them all.
    private var pending = [UUID: CheckedContinuation<String, Error>]()
    /// The stage the founding has reached, as the engine reports it (a stage name).
    var onProgress: ((String) -> Void)?

    private static func makeWeb() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.suppressesIncrementalRendering = true
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
        view.isUserInteractionEnabled = false
        view.alpha = 0.01
        return view
    }

    override init() {
        web = EngineHost.makeWeb()
        super.init()
        web.navigationDelegate = self
        web.configuration.userContentController.add(self, name: "progress")
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if let stage = message.body as? String { onProgress?(stage) }
    }

    /// Drops the engine, however busy it is (a page cannot be reloaded while its script runs, so a new
    /// one takes its place), and answers everything that was waiting on it.
    func reset(_ error: Error) {
        let old = web, holder = old.superview
        old.navigationDelegate = nil
        old.stopLoading()
        old.configuration.userContentController.removeScriptMessageHandler(forName: "progress")
        old.removeFromSuperview()
        web = Self.makeWeb()
        web.navigationDelegate = self
        web.configuration.userContentController.add(self, name: "progress")
        holder?.addSubview(web)
        loaded = false
        starting = nil
        failAll(error)
    }
    private func failAll(_ error: Error) {
        ready?.resume(throwing: error); ready = nil
        let waiting = pending; pending = [:]
        for call in waiting.values { call.resume(throwing: error) }
    }
    private func finish(_ id: UUID, _ result: Result<String, Error>) { pending.removeValue(forKey: id)?.resume(with: result) }

    /// One load at a time: a second caller (新世界 pressed while the delayed start runs) waits for it
    /// instead of loading again and leaving the first one waiting forever.
    private var starting: Task<Void, Error>?
    func start() async throws {
        if loaded { return }
        if let starting { return try await starting.value }
        let t = Task { try await self.load() }
        starting = t
        defer { starting = nil }
        try await t.value
    }
    private func load() async throws {
        if loaded { return }
        let html: URL
        if let local = HotPackManager.resourceURL(name: "engine", ext: "html", subdirectory: "Engine") {
            html = local
        } else {
            // 网页兼容引擎（仅导入旧版网页存档时使用）已移至云端，按需自动下载并永久缓存
            guard let h = await HotPackManager.fetchOnDemand(path: "Engine/engine.html"),
                  await HotPackManager.fetchOnDemand(path: "Engine/engine.js") != nil else {
                throw EngineError.message("请先联网或在「史官行宫 › 热更」下载兼容引擎模块后再导入旧版存档")
            }
            html = h
        }
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            ready = c
            web.loadFileURL(html, allowingReadAccessTo: html.deletingLastPathComponent())
        }
        loaded = true
    }
    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { Task { @MainActor in ready?.resume(); ready = nil } }
    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { Task { @MainActor in ready?.resume(throwing: error); ready = nil } }
    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { Task { @MainActor in ready?.resume(throwing: error); ready = nil } }
    /// WebKit restarts a terminated content process with an empty page; the next call reloads the game.
    /// The engine only founds worlds, so a running world is not touched: only what waits on it fails.
    nonisolated func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        Task { @MainActor in loaded = false; failAll(EngineError.message("建世引擎被系统中止（多半是内存不足），请关掉其他应用后再试一次。")) }
    }

    /// Calls `NativeGame.<body>` and returns its JSON string. Past `timeout` seconds the engine is
    /// replaced and the call fails, rather than waiting for ever.
    func call(_ body: String, _ arguments: [String: Any] = [:], timeout: Double? = nil) async throws -> String {
        try await start()
        let id = UUID(), page = web
        return try await withCheckedThrowingContinuation { (c: CheckedContinuation<String, Error>) in
            pending[id] = c
            Task { @MainActor [weak self] in
                do {
                    let value = try await page.callAsyncJavaScript("return await NativeGame.\(body)", arguments: arguments, in: nil, contentWorld: .page)
                    guard let text = value as? String else { throw EngineError.message("引擎没有返回结果") }
                    self?.finish(id, .success(text))
                } catch {
                    let e = error as NSError
                    let message = (e.userInfo["WKJavaScriptExceptionMessage"] as? String) ?? e.localizedDescription
                    self?.finish(id, .failure(EngineError.message(message.replacingOccurrences(of: "Error: ", with: ""))))
                }
            }
            if let timeout {
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                    guard let self, self.pending[id] != nil else { return }
                    self.reset(EngineError.message("推算超时：这方世界没有在限定时间内建成，引擎已重启，请再试一次。"))
                }
            }
        }
    }
}

enum EngineError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let m) = self { return m }; return nil }
}

/// Keeps the engine's web view inside the window (WebKit suspends detached views).
struct EngineView: UIViewRepresentable {
    let host: EngineHost
    func makeUIView(context: Context) -> UIView { let v = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1)); v.addSubview(host.web); v.isUserInteractionEnabled = false; return v }
    func updateUIView(_ view: UIView, context: Context) {}
}

// 推演状态 GameState 定义在引擎模块（LieguojiCore/GameState.swift），本机推演直接共享。

/// A province's region (区域).
struct RegionInfo: Decodable { let id: Int; let name: String; let center: Int; let provinces: [Int]; let population: Double }
/// One chronicle entry with its reason and the states it names.
/// 战神谱 / 名将谱: a commander on the roll, with legendary epithet & live combat aura.
struct GeneralEntry: Decodable, Identifiable {
    let id: Int; let name: String; let nation: Int; let merit: Double; let months: Int; let gained: Int; let rank: String; let fallen: Bool
    var epithet: String? = nil
    var buff: String? = nil
    var skill: String? = nil
    var skillNote: String? = nil
    var active: Bool? = nil
}

struct ChronicleEntry: Decodable, Identifiable {
    let day: Int; let text: String; let kind: String; let reason: String; let nations: [Int]
    var province: Int? = nil
    // A day can contain two identical reports. Index only duplicates, never the whole feed.
    var occurrence = 0
    var id: String { "\(day)|\(kind)|\(province ?? -1)|\(occurrence)|\(text)" }
    private enum CodingKeys: String, CodingKey { case day, text, kind, reason, nations, province }
    static func identified(_ entries: [Self]) -> [Self] {
        var rows = entries
        var seen = [String: Int](minimumCapacity: rows.count)
        for i in rows.indices.reversed() {
            rows[i].occurrence = 0
            let key = rows[i].id
            rows[i].occurrence = seen[key, default: 0]
            seen[key, default: 0] += 1
        }
        return rows
    }
}

struct ProvinceInfo: Decodable {
    let population: Int; let grain: Double; let capacity: Int; let supply: Double; let controller: Int; let owner: Int
    let core: Bool?; let defense: Double?; let mountain: Bool?; let biomes: [Double]?; let income: Double?
    /// The main land (地形) and an army's march pace, tax, attrition and natural defense over it.
    var terrain: String? = nil; var pace: Double? = nil
    var terrainTax: Double? = nil; var terrainAttrition: String? = nil; var terrainDefense: Double? = nil; var terrainSummary: String? = nil
    var prosperity: Int? = nil; var prosperityLabel: String? = nil; var strategicRole: String? = nil
    var seasonName: String? = nil; var seasonNote: String? = nil
    /// 特产 and its index in the goods list.
    var specialty: String? = nil; var specialtyIndex: Int? = nil
    var specialtyTier: String? = nil; var specialtyEffect: String? = nil
    var isPort: Bool? = nil; var shipyardLevel: Int? = nil
    struct InfraRow: Decodable, Identifiable {
        let id: String; let label: String; let level: Int; let cost: Int; let effect: String; let available: Bool
    }
    var infra: [InfraRow]? = nil
    /// The province city's own culture.
    var cityCulture: String? = nil
    /// 地利: each original arm's attack and defence multiplier on this land.
    struct Arm: Decodable { let unit: String; let attack: Double; let defense: Double }
    var combat: [Arm]? = nil
    /// 围城: who besieges this province and the city defence left of its full.
    struct SiegeInfo: Decodable { let nation: Int; let resistance: Double; let maximum: Double }
    var sieges: [SiegeInfo]? = nil
    struct CampaignRecord: Decodable {
        struct Observation: Decodable {
            let day, tick, cell, province: Int
            let activity: String
        }
        struct Duel: Decodable {
            let id: String
            let name, nation: String?
            let losses, inflicted: Int
        }
        struct Participant: Decodable {
            let id: String
            let name: String?
            let strength: Int?
            let day: Int?
            let nationId: String?
            var nationAtEntry: String? = nil
            var contactsAtEntry: [String]? = nil
            var duels: [Duel]? = nil
            var duelsTrimmed: Bool? = nil
            var contactIncomplete: Bool? = nil
            var initialWarId: Int? = nil
            var initialWarRole: String? = nil
            var journey: [Observation]? = nil
            var journeyTrimmed: Bool? = nil
        }
        let title: String
        let start, end, peak, armies: Int
        let participants: [Participant]?
    }
    var recentCampaigns: [CampaignRecord]? = nil
    var activeBattle: ProvinceExchangeReport? = nil
    var reportDay: Int? = nil
    /// 常备城防守备军与新占巩固期剩余天数。
    var garrison: Int? = nil; var garrisonMax: Int? = nil; var consolidationDays: Int? = nil
    /// 总督 and how well he suits the post, the noble house holding it as a fief, and 民心: the chance it rises at a rebellion check.
    var governor: String? = nil; var governorFit: Double? = nil; var house: String? = nil; var unrest: Int? = nil
    /// 海上封锁: the state whose fleet holds this province's port.
    var blockade: Int? = nil
    /// 持续性天灾 here (plague, famine).
    var disaster: String? = nil
    /// 信仰: the province's own faith when it is not its holder's.
    var faith: String? = nil; var heresy: Bool? = nil
    /// v17.6.0 州郡多民族构成与治边政策
    struct DemographicsInfo: Decodable {
        struct ShareRow: Decodable, Identifiable {
            let culture: String; let label: String; let percent: Int; let isRuler: Bool
            var id: String { culture }
        }
        let policy: String; let policyLabel: String; let policySummary: String
        let rulerSharePct: Int; let taxPct: Int; let manpowerPct: Int; let unrestDelta: Int
        let shares: [ShareRow]
    }
    var demographics: DemographicsInfo? = nil
    /// v17.6.0 历史名城专属战略地标
    struct LandmarkInfo: Decodable {
        let title: String; let lore: String
        let defensePct: Int; let taxPct: Int; let supplyPct: Int
    }
    var landmark: LandmarkInfo? = nil
    /// The kinds of land this is, from what the engine weighs (core, fortress, granary, rich, mountain).
    var kinds: [(String, String)] {
        var out = [(String, String)]()
        if core == true { out.append(("核心", "近于国都，守军 +15%")) } else { out.append(("边地", "远离国都，无核心加成")) }
        if mountain == true { out.append(("山地", "易守难攻，行军减半")) }
        else if let t = terrain, let p = pace { out.append((t, p >= 1 ? "行军通畅" : "行军慢 \(Int(((1 - p) * 100).rounded()))%")) }
        if (defense ?? 1) >= 3 { out.append(("要塞", "城防 \(Int(defense ?? 1)) 级")) }
        if capacity > 0, Double(population) >= Double(capacity) * 0.8 { out.append(("富庶", "人口近于上限")) }
        if grain >= Double(max(1, population)) * 0.5 { out.append(("粮仓", "存粮充足")) }
        if let g = governor { out.append(("总督", g + "（" + ((governorFit ?? 0) >= 0.4 ? "称职" : (governorFit ?? 0) >= 0 ? "平庸" : "失职") + "）")) }
        if let h = house { out.append(("封地", h + "世代所据")) }
        if let u = unrest { out.append((u >= 40 ? "民变" : "民心", u > 0 ? "每次检定起事概率 \(u)%" : "安定")) }
        if let f = faith { out.append((heresy == true ? "异端" : "异教", f + (heresy == true ? "，信众易起事" : "，叛乱风险上升"))) }
        if disaster == "plague" { out.append(("瘟疫", "每月人口 −1.2%，向邻州蔓延")) }
        if disaster == "famine" { out.append(("饥荒", "每月人口 −0.5%，存粮锐减")) }
        if blockade != nil { out.append(("封锁", "港口被敌国舰队封锁，海贸与关税断绝")) }
        if let i = income, i > 1.02 { out.append(("善治", "地方官增收 \(Int(((i - 1) * 100).rounded()))%")) }
        return out
    }
}

struct LoadedWorld: Decodable {
    let bin: String
    let meta: WorldMeta
    let state: GameState
}

/// 编制: an army's echelon by its strength, named in its state's tradition (军/师/旅 in the east,
/// legions and cohorts for Rome, ten-thousands and thousands for the steppe), with an ordinal per state.
enum Echelon {
    static let thresholds = [40_000, 20_000, 10_000, 5_000, 2_000, 0]
    static func names(_ culture: String) -> [String] {
        switch culture {
        case "chinese": return ["大军", "军", "师", "旅", "团", "营"]
        case "roman", "greek": return ["方面军", "军团群", "双军团", "军团", "大队", "百人队"]
        case "mongol", "turkic": return ["大军", "双万户", "万户", "五千户", "千户", "百户"]
        case "japanese": return ["方面军", "军", "师团", "旅团", "联队", "大队"]
        case "arab", "persian", "egyptian": return ["大军", "军", "师", "旅", "团", "营"]
        default: return ["集团军", "军", "师", "旅", "团", "营"]
        }
    }
    static func level(_ troops: Int) -> Int { thresholds.firstIndex { troops >= $0 } ?? 5 }
    static func name(troops: Int, culture: String) -> String { names(culture)[level(troops)] }
    /// 第N师: the army's place among its state's armies of the same echelon (by strength).
    static func designation(_ state: GameState, _ map: WorldMap, army i: Int, culture current: String? = nil) -> String {
        guard state.armies.indices.contains(i) else { return "" }
        let a = state.armies[i]
        let culture = current ?? (map.meta.nations.indices.contains(a.nation) ? map.meta.nations[a.nation].culture : "")
        let lvl = level(a.troops)
        // 只需求这一军的名次，不为军牌重排所有友军。等兵力、等 ID 按原数组顺序。
        var n = 1
        for j in state.armies.indices where state.armies[j].nation == a.nation {
            let troops = state.armies[j].troops
            guard troops >= a.troops, level(troops) == lvl else { continue }
            if troops == a.troops {
                let id = state.armies[j].id
                guard id < a.id || (id == a.id && j < i) else { continue }
            }
            n += 1
            if n == 99 { break } // 军牌原有上限。
        }
        return "第" + ChineseNumeral.of(n) + names(culture)[lvl]
    }
}
