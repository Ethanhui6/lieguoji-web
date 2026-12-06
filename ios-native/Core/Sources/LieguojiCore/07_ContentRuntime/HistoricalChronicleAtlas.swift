import Foundation

/// v38.5.3（Phase 4.3）国家史册、六类半年走势图与「世界政权谱系树」（吸收并超越 FMS v2 2026.11.18）：
/// 1. 六类核心国力每半年自动采样（疆域 / 人口 / 陆军兵力 / 财政国库 / 工业产能 IC / 海空联合战力），
///    有界环形上限 400 样本 = **200 年长局每国仅占 `< 24 KB`**，零内存暴涨；
/// 2. 国家史册长卷（`ChronicleEntry`）与超轻量 RLE 疆域连环缩略图（`TerritoryStrip`）；
/// 3. 世界政权谱系树（`WorldGenealogyTree`）：建国 / 叛乱 / 内战 / 分封附庸 / 分裂 / 复国 / 合并 / 灭亡全脉络，
///    支持 `highlightLineage(of:)` 一键高亮整棵祖先+后裔血脉；
/// 4. 实体自定义史志描述与按文化/政体自定义元首尊号（`CustomLoreStore`）。
public enum HistoricalChronicleAtlas {

    public enum StatDimension: String, Codable, CaseIterable, Sendable, Identifiable {
        case territory  = "territory"   // 疆域州数
        case population = "population"  // 人口规模
        case troops     = "troops"      // 陆军兵力
        case treasury   = "treasury"    // 财政国库
        case industry   = "industry"    // 工业产能 IC
        case seaAir     = "sea_air"     // 海空战力

        public var id: String { rawValue }
        public var label: String {
            switch self {
            case .territory:  return "疆域"
            case .population: return "人口"
            case .troops:     return "兵力"
            case .treasury:   return "财政"
            case .industry:   return "工业"
            case .seaAir:     return "海空"
            }
        }
    }

    /// 单次半年国力采样点（仅 48 字节，200 年 × 400 点 ≈ 19.2 KB）。
    public struct SemiAnnualSample: Codable, Sendable, Equatable {
        public let day: Int32
        public let year: Int16
        public let halfYear: Int8   // 1 = 上半年, 2 = 下半年
        public let provinces: Int32
        public let population: Int64
        public let troops: Int32
        public let treasury: Double
        public let industryIC: Float
        public let seaAirPower: Float

        public init(day: Int, year: Int, month: Int, provinces: Int, population: Int, troops: Int, treasury: Double, industryIC: Float, seaAirPower: Float) {
            self.day = Int32(clamping: day)
            self.year = Int16(clamping: year)
            self.halfYear = month <= 6 ? 1 : 2
            self.provinces = Int32(clamping: provinces)
            self.population = Int64(population)
            self.troops = Int32(clamping: troops)
            self.treasury = treasury.isFinite ? treasury : 0
            self.industryIC = industryIC.isFinite ? industryIC : 0
            self.seaAirPower = seaAirPower.isFinite ? seaAirPower : 0
        }

        public func value(for dim: StatDimension) -> Double {
            switch dim {
            case .territory:  return Double(provinces)
            case .population: return Double(population)
            case .troops:     return Double(troops)
            case .treasury:   return treasury
            case .industry:   return Double(industryIC)
            case .seaAir:     return Double(seaAirPower)
            }
        }
    }

    /// 半年期采样间隔（180 模拟日）与单国历史上限（400 点 = 200 年）。
    public static let sampleIntervalDays: Int = 180
    public static let maxSamplesPerNation: Int = 400

    public struct NationSeriesBook: Codable, Sendable, Equatable {
        public var byNation: [String: [SemiAnnualSample]] = [:]
        public var lastSampledDay: Int = -180

        public init() {}

        public mutating func recordIfDue(day: Int, year: Int, month: Int, snapshots: [(nationId: String, provinces: Int, population: Int, troops: Int, treasury: Double, ic: Float, seaAir: Float)], force: Bool = false) -> Bool {
            guard force || day - lastSampledDay >= sampleIntervalDays else { return false }
            lastSampledDay = day
            for s in snapshots {
                let pt = SemiAnnualSample(
                    day: day, year: year, month: month,
                    provinces: s.provinces, population: s.population, troops: s.troops,
                    treasury: s.treasury, industryIC: s.ic, seaAirPower: s.seaAir
                )
                var arr = byNation[s.nationId] ?? []
                arr.append(pt)
                if arr.count > maxSamplesPerNation {
                    arr.removeFirst(arr.count - maxSamplesPerNation)
                }
                byNation[s.nationId] = arr
            }
            return true
        }
    }

    /// 超轻量 RLE 疆域连环缩略图编码（仅记录 `[owner, runLen]` 对，百年 20 帧总占 `< 12 KB`）。
    public struct TerritoryStrip: Codable, Sendable, Equatable {
        public let day: Int
        public let year: Int
        public let caption: String
        public let rlePairs: [Int32] // [owner0, count0, owner1, count1, ...]

        public static func encode(day: Int, year: Int, caption: String, owners: [Int]) -> TerritoryStrip {
            var pairs = [Int32]()
            if !owners.isEmpty {
                var cur = Int32(clamping: owners[0])
                var cnt: Int32 = 1
                for i in 1..<owners.count {
                    let v = Int32(clamping: owners[i])
                    if v == cur && cnt < Int32.max {
                        cnt += 1
                    } else {
                        pairs.append(cur); pairs.append(cnt)
                        cur = v; cnt = 1
                    }
                }
                pairs.append(cur); pairs.append(cnt)
            }
            return TerritoryStrip(day: day, year: year, caption: caption, rlePairs: pairs)
        }

        public func decodeOwners() -> [Int] {
            var out = [Int]()
            var i = 0
            while i + 1 < rlePairs.count {
                let own = Int(rlePairs[i])
                let cnt = max(0, Int(rlePairs[i + 1]))
                if cnt > 0 { out.append(contentsOf: repeatElement(own, count: cnt)) }
                i += 2
            }
            return out
        }
    }

    // MARK: - World Regime Genealogy Tree

    public enum LineageEventKind: String, Codable, CaseIterable, Sendable {
        case founding    = "founding"     // 开国奠基
        case rebellion   = "rebellion"    // 揭竿叛乱
        case civilWar    = "civil_war"    // 内战分裂
        case vassalSplit = "vassal_split" // 分封/傀儡建国
        case secession   = "secession"    // 独立建国
        case restoration = "restoration"  // 复国中兴
        case union       = "union"        // 联统合并
        case annexed     = "annexed"      // 国破灭亡

        public var label: String {
            switch self {
            case .founding:    return "开国"
            case .rebellion:   return "叛乱"
            case .civilWar:    return "内战"
            case .vassalSplit: return "分封"
            case .secession:   return "独立"
            case .restoration: return "复国"
            case .union:       return "合并"
            case .annexed:     return "灭亡"
            }
        }
    }

    public struct RegimeNode: Codable, Sendable, Equatable, Identifiable {
        public let id: String          // nationId
        public var name: String
        public var colorHex: String
        public let parentId: String?   // 源政权（nil 表示开局原初政权）
        public let originKind: LineageEventKind
        public let foundedYear: Int
        public var endedYear: Int?     // nil 表示存续中
        public var conqueredById: String?
        public var peakProvinces: Int

        public init(id: String, name: String, colorHex: String, parentId: String? = nil, originKind: LineageEventKind = .founding, foundedYear: Int, endedYear: Int? = nil, conqueredById: String? = nil, peakProvinces: Int = 1) {
            self.id = id; self.name = name; self.colorHex = colorHex; self.parentId = parentId
            self.originKind = originKind; self.foundedYear = foundedYear; self.endedYear = endedYear
            self.conqueredById = conqueredById; self.peakProvinces = max(1, peakProvinces)
        }
    }

    public struct WorldGenealogyTree: Codable, Sendable, Equatable {
        public var nodes: [String: RegimeNode] = [:]

        public init() {}

        public mutating func register(_ node: RegimeNode) {
            nodes[node.id] = node
        }

        public mutating func markEnded(nationId: String, year: Int, conqueredBy: String?) {
            guard var n = nodes[nationId] else { return }
            n.endedYear = year
            n.conqueredById = conqueredBy
            nodes[nationId] = n
        }

        /// 点选任意政权，一键返回其整棵历史血脉（全部直系祖先 + 全部后裔分支，带环路保护）。
        public func highlightLineage(of nationId: String) -> Set<String> {
            guard nodes[nationId] != nil else { return [] }
            var result = Set<String>([nationId])
            // 向上追溯祖先
            var cur = nodes[nationId]?.parentId
            var guardSteps = 0
            while let pid = cur, guardSteps < 256, nodes[pid] != nil {
                if !result.insert(pid).inserted { break }
                cur = nodes[pid]?.parentId
                guardSteps += 1
            }
            // 构建 children 映射并向下 BFS 收集全部后裔分支
            var children = [String: [String]]()
            for (id, n) in nodes {
                if let p = n.parentId { children[p, default: []].append(id) }
            }
            var queue = [nationId]
            var head = 0
            while head < queue.count {
                let u = queue[head]; head += 1
                for ch in children[u] ?? [] where result.insert(ch).inserted {
                    queue.append(ch)
                }
            }
            return result
        }

        /// 按谱系深度与建国年份排序行列表（一国一行渲染世界谱系树）。
        public func orderedRows() -> [(node: RegimeNode, depth: Int)] {
            var depthMemo = [String: Int]()
            func depthOf(_ id: String) -> Int {
                if let d = depthMemo[id] { return d }
                var d = 0
                var cur = nodes[id]?.parentId
                var seen = Set<String>([id])
                while let p = cur, nodes[p] != nil, seen.insert(p).inserted {
                    d += 1
                    cur = nodes[p]?.parentId
                }
                depthMemo[id] = d
                return d
            }
            return nodes.values.map { ($0, depthOf($0.id)) }.sorted { a, b in
                if a.node.foundedYear != b.node.foundedYear { return a.node.foundedYear < b.node.foundedYear }
                if a.1 != b.1 { return a.1 < b.1 }
                return a.node.id < b.node.id
            }
        }
    }

    // MARK: - Custom Lore & Ruler Titles (FMS v2 Dossier Parity)

    public enum EntityKind: String, Codable, CaseIterable, Sendable {
        case nation, province, family, person, army, fleet, airWing, culture, religion

        public var label: String {
            switch self {
            case .nation:   return "国家"
            case .province: return "州郡"
            case .family:   return "家族"
            case .person:   return "人物"
            case .army:     return "军团"
            case .fleet:    return "舰队"
            case .airWing:  return "空军"
            case .culture:  return "文化"
            case .religion: return "宗教"
            }
        }
    }

    public struct CustomLoreStore: Codable, Sendable, Equatable {
        /// `"{kind}:{entityId}" -> 自定义史志描述`（单条封顶 600 字）。
        public var descriptions: [String: String] = [:]
        /// `"{cultureId}:{polityId}" -> 自定义元首尊号`（如「天可汗」「大总统」「执政官」「幕府将军」）。
        public var rulerTitles: [String: String] = [:]

        public init() {}

        public mutating func setDescription(kind: EntityKind, id: String, text: String) {
            let key = "\(kind.rawValue):\(id)"
            let trimmed = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(600))
            if trimmed.isEmpty { descriptions.removeValue(forKey: key) }
            else { descriptions[key] = trimmed }
        }

        public func description(kind: EntityKind, id: String) -> String? {
            descriptions["\(kind.rawValue):\(id)"]
        }

        public mutating func setRulerTitle(cultureId: String, polityId: String, title: String) {
            let key = "\(cultureId):\(polityId)"
            let trimmed = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24))
            if trimmed.isEmpty { rulerTitles.removeValue(forKey: key) }
            else { rulerTitles[key] = trimmed }
        }

        public func rulerTitle(cultureId: String, polityId: String, fallback: String) -> String {
            rulerTitles["\(cultureId):\(polityId)"] ?? fallback
        }
    }
}
