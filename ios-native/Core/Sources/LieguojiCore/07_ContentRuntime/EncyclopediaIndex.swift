import Foundation

/// v22.0.0（Stage M3-02）零依赖多时代高速百科全典索引引擎（EncyclopediaIndex）：
/// 统一索引全球纯净中文城市志（内置 + 50K 热更包）、历代名将与历史人物谱（`figures_zh.json`）、
/// 全部官方与热更历史剧本、450+ 深度历史事件与 12 维国家精神词条，支持毫秒级前缀/子串检索与实效统计。
public final class EncyclopediaIndex: @unchecked Sendable {

    public enum EntryKind: String, Codable, CaseIterable, Sendable {
        case city
        case figure
        case event
        case spirit
        case scenario
    }

    public struct Entry: Codable, Equatable, Sendable, Identifiable {
        public let id: String
        public let kind: EntryKind
        public let title: String
        public let subtitle: String
        public let summary: String
        public let eraTag: String

        public init(id: String, kind: EntryKind, title: String, subtitle: String, summary: String, eraTag: String) {
            self.id = id
            self.kind = kind
            self.title = title
            self.subtitle = subtitle
            self.summary = summary
            self.eraTag = eraTag
        }
    }

    public struct IndexStats: Codable, Equatable, Sendable {
        public let totalEntries: Int
        public let cityCount: Int
        public let figureCount: Int
        public let eventCount: Int
        public let spiritCount: Int
        public let scenarioCount: Int
        public let externalHotPackLoaded: Bool
    }

    private struct RawFigure: Decodable {
        let id: String?
        let name: String?
        let n: String?
        let title: String?
        let era: String?
        let dynasty: String?
        let country: String?
        let bio: String?
        let summary: String?
    }

    public static let shared = EncyclopediaIndex()

    private let lock = NSLock()
    private var entries: [Entry] = []
    private var cachedStats = IndexStats(
        totalEntries: 0, cityCount: 0, figureCount: 0, eventCount: 0, spiritCount: 0, scenarioCount: 0, externalHotPackLoaded: false
    )

    public init() {}

    public var stats: IndexStats {
        lock.lock()
        defer { lock.unlock() }
        return cachedStats
    }

    /// 从当前内存引擎目录 + 可选 HotPack 磁盘目录（`Encyclopedia/`）全量重建高速索引。
    @discardableResult
    public func rebuild(hotPackRoot: URL? = nil, extraFiguresData: Data? = nil) -> IndexStats {
        var built = [Entry]()
        built.reserveCapacity(12000)
        var cityCount = 0
        var figureCount = 0
        var eventCount = 0
        var spiritCount = 0
        var scenarioCount = 0
        var hotLoaded = false

        // 1. 历史剧本（含 12 核心 + 4 M3 资料片 + 热更扩展）
        for sc in HistoricalScenarios.allScenarios {
            let yrText = sc.year < 0 ? "公元前\(-sc.year)年" : "公元\(sc.year)年"
            built.append(Entry(
                id: "sc:\(sc.id)",
                kind: .scenario,
                title: sc.title,
                subtitle: "\(yrText) · \(sc.region.title) · \(sc.nations.count) 国",
                summary: sc.description,
                eraTag: sc.eraName
            ))
            scenarioCount += 1
        }

        // 2. 国家精神词典（12 维数值修正）
        for sp in NationalSpirits.allSpecs {
            built.append(Entry(
                id: "sp:\(sp.id)",
                kind: .spirit,
                title: sp.name,
                subtitle: "国家精神 · \(sp.category.rawValue)",
                summary: sp.description,
                eraTag: sp.isNegative ? "国情危机" : "国策加持"
            ))
            spiritCount += 1
        }

        // 3. 历史事件（核心库 + 资料片专属 + 外部热更）
        // Multiple openings and old save aliases may share the same article.
        // Leave the catalog intact and combine only identical visible text.
        var seenEvents = Set<[String]>()
        for ev in HistoricalEvents.allEvents {
            guard seenEvents.insert([ev.title, ev.dateLabel, ev.headline, ev.body]).inserted else { continue }
            built.append(Entry(
                id: "ev:\(ev.id)",
                kind: .event,
                title: ev.title,
                subtitle: "\(ev.dateLabel) · \(ev.headline)",
                summary: ev.body,
                eraTag: ev.dateLabel
            ))
            eventCount += 1
        }

        // 4. 全球纯净中文城市坐标志（自动接管内置 4,200+ 或热更 7,289+ 净化大典，并融合 v23 跨时代古今别名沿革）
        var seenCities = Set<String>()
        var coveredLineageModernNames = Set<String>()
        for c in HistoricalBasemaps.globalCities() {
            let clean = NamingCatalog.sanitizeMapCityName(c.n)
            guard !clean.isEmpty, seenCities.insert("\(clean)|\(c.iso)").inserted else { continue }
            let coord = String(format: "%.2f°E, %.2f°N", c.lon, c.lat)
            if let lineage = EraCityNameResolver.lineage(for: clean) {
                coveredLineageModernNames.insert(lineage.modernName)
                let aliasList = lineage.allDistinctNames.filter { $0 != clean }.joined(separator: " / ")
                let sub = aliasList.isEmpty
                    ? "\(c.iso.uppercased()) · \(coord)"
                    : "古今别名：\(aliasList) · \(coord)"
                let sum = "\(lineage.note) 沿革：\(lineage.evolutionText)"
                built.append(Entry(
                    id: "ct:\(c.iso):\(clean)",
                    kind: .city,
                    title: clean,
                    subtitle: sub,
                    summary: sum,
                    eraTag: aliasList.isEmpty ? c.iso.uppercased() : aliasList
                ))
            } else {
                built.append(Entry(
                    id: "ct:\(c.iso):\(clean)",
                    kind: .city,
                    title: clean,
                    subtitle: "\(c.iso.uppercased()) · \(coord)",
                    summary: c.cap > 0 ? "历史核心都城/战略枢纽（\(coord)）" : "历史州郡名城（\(coord)）",
                    eraTag: c.iso.uppercased()
                ))
            }
            cityCount += 1
        }
        for lineage in EraCityNameResolver.allLineages where !coveredLineageModernNames.contains(lineage.modernName) {
            let aliasList = lineage.allDistinctNames.filter { $0 != lineage.modernName }.joined(separator: " / ")
            built.append(Entry(
                id: "ct:ERA:\(lineage.modernName)",
                kind: .city,
                title: lineage.modernName,
                subtitle: aliasList.isEmpty ? "跨时代历史名城" : "古今别名：\(aliasList)",
                summary: "\(lineage.note) 沿革：\(lineage.evolutionText)",
                eraTag: aliasList.isEmpty ? "历史名城" : aliasList
            ))
            cityCount += 1
        }

        // 5. 历代名将与历史人物谱（优先读取 HotPack `Encyclopedia/figures_zh.json`）
        var figRaw: Data? = extraFiguresData
        if figRaw == nil, let root = hotPackRoot {
            let encDir = root.appendingPathComponent("Encyclopedia", isDirectory: true)
            let candidates = [
                encDir.appendingPathComponent("figures_zh.json"),
                encDir.appendingPathComponent("generals_zh.json"),
            ]
            for u in candidates where FileManager.default.fileExists(atPath: u.path) {
                if let d = try? Data(contentsOf: u), !d.isEmpty {
                    figRaw = d
                    hotLoaded = true
                    break
                }
            }
            if FileManager.default.fileExists(atPath: encDir.appendingPathComponent("cities_50k_zh.json").path) {
                hotLoaded = true
            }
        }
        if let figRaw, let figs = try? JSONDecoder().decode([RawFigure].self, from: figRaw) {
            var seenFig = Set<String>()
            for (idx, f) in figs.enumerated() {
                let name = (f.name ?? f.n ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty, seenFig.insert(name).inserted else { continue }
                let era = f.era ?? f.dynasty ?? f.country ?? "历代"
                let sub = [era, f.title].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                built.append(Entry(
                    id: "fg:\(f.id ?? String(idx))",
                    kind: .figure,
                    title: name,
                    subtitle: sub.isEmpty ? "历代名将/君主" : sub,
                    summary: f.bio ?? f.summary ?? "\(name)（\(era)）历史名臣将帅。",
                    eraTag: era
                ))
                figureCount += 1
            }
        }

        let st = IndexStats(
            totalEntries: built.count,
            cityCount: cityCount,
            figureCount: figureCount,
            eventCount: eventCount,
            spiritCount: spiritCount,
            scenarioCount: scenarioCount,
            externalHotPackLoaded: hotLoaded
        )
        lock.lock()
        entries = built
        cachedStats = st
        lock.unlock()
        return st
    }

    /// 毫秒级检索（精确标题 > 前缀命中 > 标题子串 > 简介命中）。
    public func search(query: String, kind: EntryKind? = nil, limit: Int = 30) -> [Entry] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let maxN = max(1, min(200, limit))
        lock.lock()
        let snapshot = entries
        lock.unlock()

        guard !q.isEmpty else {
            if let kind {
                return Array(snapshot.filter { $0.kind == kind }.prefix(maxN))
            }
            return Array(snapshot.prefix(maxN))
        }

        var scored = [(score: Int, entry: Entry)]()
        scored.reserveCapacity(min(256, maxN * 4))
        for e in snapshot {
            if let kind, e.kind != kind { continue }
            let tl = e.title.lowercased()
            if tl == q {
                scored.append((100, e))
            } else if tl.hasPrefix(q) {
                scored.append((80, e))
            } else if tl.contains(q) {
                scored.append((60, e))
            } else if e.subtitle.lowercased().contains(q) || e.eraTag.lowercased().contains(q) {
                scored.append((35, e))
            } else if e.summary.lowercased().contains(q) {
                scored.append((15, e))
            }
        }
        scored.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            return a.entry.title < b.entry.title
        }
        return scored.prefix(maxN).map(\.entry)
    }
}
