import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// 历史剧本中的地理锚点：用于在真实底图上将周边州郡归属到对应国家并赋予真实历史州郡名。
public struct HistoricalAnchor: Codable, Equatable, Sendable {
    public var lon: Double
    public var lat: Double
    public var provinceName: String
    public var weight: Double

    public init(lon: Double, lat: Double, provinceName: String, weight: Double = 1.0) {
        self.lon = lon
        self.lat = lat
        self.provinceName = provinceName
        self.weight = weight
    }
}

/// 历史剧本中的国家设定：含国名、色号、文化、信仰、基础政体、细分政体样式、都城坐标、地理锚点与开局真实领袖。
public struct HistoricalNationSpec: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var shortName: String
    public var color: String
    public var culture: String
    public var religion: String
    public var polity: String
    public var style: String
    public var capitalLon: Double
    public var capitalLat: Double
    public var capitalName: String
    public var anchors: [HistoricalAnchor]
    public var rulerName: String
    public var rulerTitle: String
    public var rulerMilitary: Int
    public var rulerAdmin: Int
    public var rulerDiplo: Int
    public var rulerCharisma: Int
    public var rulerTraits: [String]
    /// v38.7.8 可选政府首脑/实权摄政姓名与头衔（如君主立宪制首相、摄政王、委员长，向后兼容旧存档）。
    public var headOfGovernment: String?
    public var headOfGovernmentTitle: String?
    /// v38.7.8 可选史实人口/兵力校准倍率（`nil` 时完全沿用默认 GIS 密度与名录编制）。
    public var historicalPopScale: Double?
    public var historicalArmyScale: Double?

    public init(
        id: String,
        name: String,
        shortName: String,
        color: String,
        culture: String,
        religion: String,
        polity: String,
        style: String,
        capitalLon: Double,
        capitalLat: Double,
        capitalName: String,
        anchors: [HistoricalAnchor] = [],
        rulerName: String,
        rulerTitle: String,
        rulerMilitary: Int = 65,
        rulerAdmin: Int = 65,
        rulerDiplo: Int = 65,
        rulerCharisma: Int = 65,
        rulerTraits: [String] = [],
        headOfGovernment: String? = nil,
        headOfGovernmentTitle: String? = nil,
        historicalPopScale: Double? = nil,
        historicalArmyScale: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.shortName = shortName
        self.color = color
        self.culture = culture
        self.religion = religion
        self.polity = polity
        self.style = style
        self.capitalLon = capitalLon
        self.capitalLat = capitalLat
        self.capitalName = capitalName
        self.anchors = anchors
        self.rulerName = rulerName
        self.rulerTitle = rulerTitle
        self.rulerMilitary = rulerMilitary
        self.rulerAdmin = rulerAdmin
        self.rulerDiplo = rulerDiplo
        self.rulerCharisma = rulerCharisma
        self.rulerTraits = rulerTraits
        self.headOfGovernment = headOfGovernment
        self.headOfGovernmentTitle = headOfGovernmentTitle
        self.historicalPopScale = historicalPopScale
        self.historicalArmyScale = historicalArmyScale
    }
}

/// 历史剧本开局既定战事（攻守双方使用 `HistoricalNationSpec.id`）。
public struct HistoricalWarSpec: Codable, Equatable, Sendable {
    public var attackerId: String
    public var defenderId: String
    public var casusBelli: String

    public init(attackerId: String, defenderId: String, casusBelli: String) {
        self.attackerId = attackerId
        self.defenderId = defenderId
        self.casusBelli = casusBelli
    }
}

/// 历史剧本开局既定同盟（成员使用 `HistoricalNationSpec.id`）。
public struct HistoricalAllianceSpec: Codable, Equatable, Sendable {
    public var name: String
    public var memberIds: [String]

    public init(name: String, memberIds: [String]) {
        self.name = name
        self.memberIds = memberIds
    }
}

/// 历史剧本开局既定宗属/傀儡附庸关系（如 1941 大日本帝国 -> 伪满洲国）。
public struct HistoricalVassalSpec: Codable, Equatable, Sendable {
    public var overlordId: String
    public var vassalId: String
    public var tributeRate: Double

    public init(overlordId: String, vassalId: String, tributeRate: Double = 0.15) {
        self.overlordId = overlordId
        self.vassalId = vassalId
        self.tributeRate = tributeRate
    }
}

/// 完整历史剧本定义（官方内置与玩家自制上传共用同一份可序列化结构）。
public struct HistoricalScenario: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var subtitle: String
    public var region: HistoricalRegion
    public var year: Int
    /// v38.7.8 精确史实开局月份（1–12，缺省 nil 表示 1 月）与日期（1–31，缺省 nil 表示 1 日）。
    public var startMonth: Int?
    public var startDay: Int?
    public var eraName: String
    public var description: String
    public var author: String
    public var isOfficial: Bool
    public var provinceCount: Int
    public var customHeightsBase64: String?
    public var customProvinceCells: [Int]?
    /// v18.0.0 外部导入舆图（MapChart / PNG / GeoJSON / SVG）的高精度归属栅格，开局时真实投影到 Voronoi 网格并沿精确国界细分州郡。
    public var customOwnerGridW: Int?
    public var customOwnerGridH: Int?
    public var customOwnerGridBase64: String?
    public var customOverlayRealDEM: Bool?
    public var customOverlayRealRivers: Bool?
    public var nations: [HistoricalNationSpec]
    public var openingWars: [HistoricalWarSpec]
    public var openingAlliances: [HistoricalAllianceSpec]
    public var openingVassals: [HistoricalVassalSpec]?
    public var tags: [String]
    /// 叛乱模式：`"off"`（禁止叛乱）/ `"historical"`（史实克制，官方默认）/ `"classic"`（经典沙盒）。
    public var rebelMode: String?
    /// 显式锁定历史时代：`"antiquity"` / `"medieval"` / `"gunpowder"` / `"ww1"` / `"ww2"` / `"modern"`。
    public var eraOverride: String?
    /// v8.0.0 历史剧本推演路线：`"historical"`（严格史实事件+锁盟，默认）或 `"sandbox"`（多分支架空推演）。
    public var historicalRoute: String?
    /// v16.0.0 历史事件主导权：`"decide"`（亲手抉择全部历史分支）/ `"historical"`（史实自动推演）/ `"random"`（AI 自由演义）。
    public var eventControl: String?
    /// Opt-in only for worlds created from the new two-mode picker. Old saves keep legacy timing.
    public var chronologyVersion: Int? = nil
    /// v34.0.0 阶段 D2 州郡细分粒度：`"standard"`（标准）/ `"fine"`（精细，默认）/ `"ultraFine"`（极细州郡）。
    public var provinceGranularity: String?
    /// v39.2.0 剧本卷首长篇背景导读（供开局详览与自定义副本文字编辑使用）。
    public var longPreface: String?
    /// v39.2.0 副本战略脉络与核心看点摘要。
    public var strategicFocus: String?
    /// v39.2.0 本地烘焙的高清生成地图封面文件名（优先展示真实生成山河政区封面）。
    public var customCoverFilename: String?
    /// v39.2.0 各自定义国家/势力的专属传记与入局攻略（按 nation.id 或 nation.name 索引）。
    public var factionNotes: [String: String]?

    public init(
        id: String,
        title: String,
        subtitle: String,
        region: HistoricalRegion,
        year: Int,
        startMonth: Int? = nil,
        startDay: Int? = nil,
        eraName: String,
        description: String,
        author: String = "列国纪官方",
        isOfficial: Bool = false,
        provinceCount: Int = 120,
        customHeightsBase64: String? = nil,
        customProvinceCells: [Int]? = nil,
        customOwnerGridW: Int? = nil,
        customOwnerGridH: Int? = nil,
        customOwnerGridBase64: String? = nil,
        customOverlayRealDEM: Bool? = nil,
        customOverlayRealRivers: Bool? = nil,
        nations: [HistoricalNationSpec],
        openingWars: [HistoricalWarSpec] = [],
        openingAlliances: [HistoricalAllianceSpec] = [],
        openingVassals: [HistoricalVassalSpec]? = nil,
        tags: [String] = [],
        rebelMode: String? = nil,
        eraOverride: String? = nil,
        historicalRoute: String? = nil,
        eventControl: String? = nil,
        provinceGranularity: String? = nil,
        longPreface: String? = nil,
        strategicFocus: String? = nil,
        customCoverFilename: String? = nil,
        factionNotes: [String: String]? = nil
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.region = region
        self.year = year
        self.startMonth = startMonth
        self.startDay = startDay
        self.eraName = eraName
        self.description = description
        self.author = author
        self.isOfficial = isOfficial
        self.provinceCount = provinceCount
        self.customHeightsBase64 = customHeightsBase64
        self.customProvinceCells = customProvinceCells
        self.customOwnerGridW = customOwnerGridW
        self.customOwnerGridH = customOwnerGridH
        self.customOwnerGridBase64 = customOwnerGridBase64
        self.customOverlayRealDEM = customOverlayRealDEM
        self.customOverlayRealRivers = customOverlayRealRivers
        self.nations = nations
        self.openingWars = openingWars
        self.openingAlliances = openingAlliances
        self.openingVassals = openingVassals
        self.tags = tags
        self.rebelMode = rebelMode
        self.eraOverride = eraOverride
        self.historicalRoute = historicalRoute
        self.eventControl = eventControl
        self.provinceGranularity = provinceGranularity
        self.longPreface = longPreface
        self.strategicFocus = strategicFocus
        self.customCoverFilename = customCoverFilename
        self.factionNotes = factionNotes
    }

    public var yearDisplayText: String {
        year < 0 ? "公元前\(-year)年" : "公元\(year)年"
    }

    /// v18.0.0 跨平台 RLE + Base64 压缩外部导入归属栅格（LGO1 魔数 + 4 字节长度 + (runLen, int16Lo, int16Hi)）。
    public static func encodeOwnerGrid(_ grid: [Int16]) -> String {
        var bytes = [UInt8]()
        bytes.reserveCapacity(min(grid.count * 2, 16384) + 16)
        bytes.append(0x4C); bytes.append(0x47); bytes.append(0x4F); bytes.append(0x31) // "LGO1"
        let count = UInt32(clamping: grid.count).littleEndian
        withUnsafeBytes(of: count) { bytes.append(contentsOf: $0) }
        var i = 0
        let n = grid.count
        while i < n {
            let val = grid[i]
            var run = 1
            while i + run < n && run < 255 && grid[i + run] == val { run += 1 }
            let bits = UInt16(bitPattern: val)
            bytes.append(UInt8(run))
            bytes.append(UInt8(bits & 0xFF))
            bytes.append(UInt8((bits >> 8) & 0xFF))
            i += run
        }
        return Data(bytes).base64EncodedString()
    }

    public static func decodeOwnerGrid(_ base64: String, expectedCount: Int) -> [Int16]? {
        guard (1...16_777_216).contains(expectedCount),
              base64.utf8.count <= ((8 + expectedCount * 3 + 2) / 3) * 4,
              let data = Data(base64Encoded: base64),
              data.count >= 8 + ((expectedCount + 254) / 255) * 3,
              (data.count - 8).isMultiple(of: 3) else { return nil }
        let bytes = [UInt8](data)
        guard bytes[0] == 0x4C, bytes[1] == 0x47, bytes[2] == 0x4F, bytes[3] == 0x31 else { return nil }
        let declared = Int(bytes[4]) | (Int(bytes[5]) << 8) | (Int(bytes[6]) << 16) | (Int(bytes[7]) << 24)
        guard declared == expectedCount else { return nil }
        var out = [Int16]()
        out.reserveCapacity(expectedCount)
        var i = 8
        while i < bytes.count {
            let run = Int(bytes[i])
            guard run > 0, run <= expectedCount - out.count else { return nil }
            let bits = UInt16(bytes[i + 1]) | (UInt16(bytes[i + 2]) << 8)
            let val = Int16(bitPattern: bits)
            for _ in 0..<run { out.append(val) }
            i += 3
        }
        return out.count == expectedCount ? out : nil
    }

    /// 跨平台 RLE + Base64 压缩高程数组（LGH1 魔数 + 4 字节小端长度 + (runLen, value) 字节对）。
    public static func encodeHeights(_ heights: [UInt8]) -> String {
        var bytes = [UInt8]()
        bytes.reserveCapacity(min(heights.count, 16384) + 16)
        // Magic: "LGH1"
        bytes.append(0x4C)
        bytes.append(0x47)
        bytes.append(0x48)
        bytes.append(0x31)
        let count = UInt32(clamping: heights.count).littleEndian
        withUnsafeBytes(of: count) { bytes.append(contentsOf: $0) }
        var i = 0
        let n = heights.count
        while i < n {
            let val = min(100, heights[i])
            var run = 1
            while i + run < n && run < 255 && min(100, heights[i + run]) == val {
                run += 1
            }
            bytes.append(UInt8(run))
            bytes.append(val)
            i += run
        }
        return Data(bytes).base64EncodedString()
    }

    /// 解码 `encodeHeights` 生成的 Base64 RLE 高程串；长度不符或损坏时返回 nil。
    public static func decodeHeights(_ base64: String, expectedCount: Int) -> [UInt8]? {
        // A zero expected count is the workshop's inspection mode before selecting a mesh.
        guard (0...250_000).contains(expectedCount),
              base64.utf8.count <= ((8 + 250_000 * 2 + 2) / 3) * 4,
              let data = Data(base64Encoded: base64), data.count >= 10,
              (data.count - 8).isMultiple(of: 2) else { return nil }
        let bytes = [UInt8](data)
        guard bytes[0] == 0x4C, bytes[1] == 0x47, bytes[2] == 0x48, bytes[3] == 0x31 else { return nil }
        let storedCount = Int(UInt32(bytes[4])
            | (UInt32(bytes[5]) << 8)
            | (UInt32(bytes[6]) << 16)
            | (UInt32(bytes[7]) << 24))
        guard storedCount > 0, storedCount <= 250_000 else { return nil }
        if expectedCount > 0 && storedCount != expectedCount { return nil }
        var out = [UInt8]()
        out.reserveCapacity(storedCount)
        var idx = 8
        while idx < bytes.count {
            let run = Int(bytes[idx])
            let val = bytes[idx + 1]
            idx += 2
            guard val <= 100, run > 0, run <= storedCount - out.count else { return nil }
            for _ in 0..<run { out.append(val) }
        }
        guard out.count == storedCount else { return nil }
        return out
    }

    public struct CustomMap: Sendable {
        public let heights: [UInt8]
        public let ownerMask: [Int8]?
        public let popDensity: [UInt8]?
    }

    static func validateProvinceCells(_ cells: [Int]?, expectedCount: Int) throws {
        guard let cells else { return }
        guard cells.count == expectedCount else {
            throw NativeCreation.CreationError.message("手绘州界有 \(cells.count) 格，当前地图有 \(expectedCount) 格。请选择与原图一致的精度。")
        }
        // Province IDs can be sparse after erasing districts. -1 means unpainted.
        guard cells.allSatisfy({ (-1..<250_000).contains($0) }) else {
            throw NativeCreation.CreationError.message("手绘州界包含无效编号，请检查州界后再试。")
        }
    }

    /// Shared by the editor, preview and new games. Only an unmodified regional
    /// template may request the regular basemap by returning nil. Imported rasters
    /// are independent of the destination mesh and take priority over fixed heights.
    public func validatedCustomMap(document: TerrainDocument) throws -> CustomMap? {
        let count = document.points.count
        guard count > 0 else { throw NativeCreation.CreationError.message("当前地图网格为空。") }
        try Self.validateProvinceCells(customProvinceCells, expectedCount: count)
        if customOwnerGridW != nil || customOwnerGridH != nil || customOwnerGridBase64 != nil {
            // Match the workshop import budget. Check both bounds before multiplication.
            guard let w = customOwnerGridW, let h = customOwnerGridH,
                  (8...8192).contains(w), (8...8192).contains(h), w * h <= 16_777_216,
                  let encoded = customOwnerGridBase64,
                  let grid = Self.decodeOwnerGrid(encoded, expectedCount: w * h) else {
                throw NativeCreation.CreationError.message("剧本「\(title)」的归属栅格尺寸无效或数据不完整，请重新导出原图。")
            }
            guard (1...127).contains(nations.count),
                  grid.allSatisfy({ $0 >= -2 && Int($0) < nations.count }) else {
                throw NativeCreation.CreationError.message("剧本「\(title)」的舆图引用了不存在的国家，请检查归属色块。")
            }
            guard let projected = MapChartImporter.projectOwnerGridToDocument(
                grid: grid, gridWidth: w, gridHeight: h, document: document, region: region,
                nationCount: nations.count, overlayRealDEM: customOverlayRealDEM ?? true
            ), projected.ownerMask.contains(where: { $0 >= 0 }) else {
                throw NativeCreation.CreationError.message("当前地图精度下找不到有效的国家领地，请检查归属色块或提高地图精度。")
            }
            return CustomMap(heights: projected.heights.map(UInt8.init), ownerMask: projected.ownerMask,
                             popDensity: projected.popDensity)
        }
        if let encoded = customHeightsBase64 {
            guard let heights = Self.decodeHeights(encoded, expectedCount: count) else {
                throw NativeCreation.CreationError.message("剧本「\(title)」的自绘高程损坏或与当前地图的 \(count) 格不匹配，请检查原图和精度。")
            }
            return CustomMap(heights: heights, ownerMask: nil, popDensity: nil)
        }
        guard region != .custom else {
            throw NativeCreation.CreationError.message("剧本「\(title)」缺少自绘地形，请从原地图重新导出。")
        }
        return nil
    }
}

/// 官方 10 大真实历史剧本库、国界锁定布局、4,200 城零假名地理命名与整局历史状态覆写引擎。
public enum HistoricalScenarios {
    public static func encodeHeights(_ heights: [UInt8]) -> String {
        HistoricalScenario.encodeHeights(heights)
    }

    public static func decodeHeights(_ base64: String, expectedCount: Int) -> [UInt8]? {
        HistoricalScenario.decodeHeights(base64, expectedCount: expectedCount)
    }

    public static func scenario(id: String) -> HistoricalScenario? {
        allScenarios.first { $0.id == id }
    }

    public static func scenarios(for region: HistoricalRegion) -> [HistoricalScenario] {
        allScenarios.filter { $0.region == region }
    }

    /// v17.1.0 / v22.0.0：各历史剧本的史实永久中立国集合（瑞士在所有近现代欧洲剧本均永久武装中立；
    /// 史实路线下亦保障瑞典、爱尔兰、葡萄牙、西班牙、土耳其等历史中立国不被反霸包围网或随机外交拖入大战）。
    public static func permanentNeutralSpecs(for scenarioId: String) -> Set<String> {
        switch scenarioId {
        case "ww2_eve_1936", "ww2_europe_1939":
            return ["switzerland", "sweden", "ireland", "portugal", "spain", "turkey"]
        case "ww1_1914":
            return ["switzerland", "netherlands", "spain", "sweden", "norway", "denmark"]
        case "europe_1870":
            return ["switzerland_1870", "belgium_1870", "netherlands_1870", "sweden_1870", "denmark_1870"]
        case "china_1931":
            return ["tibet"]
        case "china_1937":
            return ["tibet", "portugal_macau"]
        case "barbarossa_1941":
            return ["switzerland_1941", "sweden_1941", "ireland_1941", "portugal_1941", "spain_1941", "turkey_1941"]
        case "europe_1944":
            return ["switzerland_1944", "sweden_1944", "spain_1944", "turkey_1944"]
        case "warlords_1920":
            return ["tibet_1920"]
        case "pacific_1941":
            return ["tibet_1941"]
        default:
            return []
        }
    }

    // MARK: - 1. 零假名历史地理地名词典（先秦/两汉/三国/隋唐/宋金 240+ 真实州郡 + 日本战国 125+ 令制国城下町 + 全球 4200 真实城市库）

    /// v17.1.1 近现代中国 170+ 座真实地市名库（用于九一八 1931 与二战亚太 1941 精确地名兜底，彻底杜绝出现涿郡、渔阳、邺城、建业、番禺、交趾、姑苏、会稽、临淄等古代穿越地名）
    static let modernChinaCities: [(name: String, lon: Double, lat: Double)] = [
        // 东北与热河察哈尔
        ("沈阳", 123.43, 41.80), ("长春", 125.32, 43.88), ("哈尔滨", 126.64, 45.75), ("齐齐哈尔", 123.95, 47.34),
        ("锦州", 121.13, 41.11), ("大连", 121.62, 38.91), ("营口", 122.24, 40.67), ("安东", 124.38, 40.13),
        ("抚顺", 123.95, 41.88), ("本溪", 123.77, 41.29), ("鞍山", 122.99, 41.11), ("辽阳", 123.17, 41.27),
        ("铁岭", 123.84, 42.29), ("四平", 124.35, 43.17), ("吉林", 126.55, 43.84), ("通化", 125.94, 41.73),
        ("延吉", 129.51, 42.89), ("牡丹江", 129.63, 44.55), ("佳木斯", 130.36, 46.80), ("黑河", 127.53, 50.25),
        ("海拉尔", 119.76, 49.21), ("满洲里", 117.45, 49.59), ("赤峰", 118.96, 42.26), ("通辽", 122.26, 43.62),
        ("承德", 117.93, 40.97), ("朝阳", 120.45, 41.57), ("阜新", 121.65, 42.02), ("山海关", 119.75, 40.00),
        ("绥化", 126.98, 46.64), ("白城", 122.84, 45.62), ("漠河", 122.54, 52.97), ("漠南", 115.66, 43.93),
        // 华北与晋绥
        ("北平", 116.40, 39.90), ("天津", 117.20, 39.12), ("保定", 115.46, 38.87), ("唐山", 118.18, 39.63),
        ("石家庄", 114.51, 38.04), ("张家口", 114.88, 40.82), ("邯郸", 114.49, 36.61), ("邢台", 114.50, 37.07),
        ("沧州", 116.84, 38.30), ("秦皇岛", 119.60, 39.94), ("太原", 112.55, 37.87), ("大同", 113.30, 40.08),
        ("临汾", 111.52, 36.09), ("运城", 111.01, 35.03), ("长治", 113.12, 36.20), ("阳泉", 113.58, 37.86),
        ("晋城", 112.85, 35.49), ("忻州", 112.73, 38.42), ("离石", 111.14, 37.52), ("归绥", 111.67, 40.84),
        ("包头", 109.84, 40.66), ("集宁", 113.11, 41.03), ("临河", 107.42, 40.76), ("东胜", 109.99, 39.82),
        // 华东与山东江浙皖赣闽台
        ("济南", 117.00, 36.67), ("青岛", 120.38, 36.07), ("烟台", 121.45, 37.46), ("威海", 122.12, 37.51),
        ("潍坊", 119.16, 36.71), ("济宁", 116.59, 35.41), ("泰安", 117.09, 36.20), ("临沂", 118.36, 35.10),
        ("德州", 116.36, 37.44), ("聊城", 115.99, 36.46), ("枣庄", 117.32, 34.81), ("南京", 118.80, 32.06),
        ("上海", 121.47, 31.23), ("苏州", 120.62, 31.30), ("无锡", 120.31, 31.49), ("常州", 119.97, 31.81),
        ("镇江", 119.43, 32.19), ("扬州", 119.41, 32.39), ("南通", 120.89, 31.98), ("徐州", 117.18, 34.26),
        ("连云港", 119.22, 34.60), ("淮阴", 119.02, 33.60), ("盐城", 120.16, 33.35), ("杭州", 120.15, 30.28),
        ("宁波", 121.55, 29.87), ("温州", 120.70, 27.99), ("嘉兴", 120.75, 30.75), ("湖州", 120.09, 30.89),
        ("绍兴", 120.58, 30.00), ("金华", 119.65, 29.08), ("衢州", 118.87, 28.94), ("台州", 121.42, 28.66),
        ("丽水", 119.92, 28.47), ("合肥", 117.28, 31.86), ("芜湖", 118.38, 31.33), ("安庆", 117.06, 30.54),
        ("蚌埠", 117.39, 32.92), ("阜阳", 115.81, 32.89), ("六安", 116.52, 31.74), ("黄山", 118.34, 29.71),
        ("南昌", 115.86, 28.68), ("九江", 115.99, 29.71), ("景德镇", 117.18, 29.29), ("上饶", 117.94, 28.45),
        ("萍乡", 113.85, 27.62), ("抚州", 116.36, 27.95), ("吉安", 114.99, 27.11), ("赣州", 114.93, 25.85),
        ("瑞金", 116.03, 25.88), ("福州", 119.30, 26.07), ("厦门", 118.09, 24.48), ("泉州", 118.68, 24.87),
        ("漳州", 117.65, 24.51), ("南平", 118.18, 26.64), ("龙岩", 117.02, 25.08), ("长汀", 116.36, 25.83),
        ("台北", 121.56, 25.03), ("台中", 120.68, 24.15), ("台南", 120.21, 22.99), ("高雄", 120.30, 22.63),
        ("花莲", 121.60, 23.99),
        // 华中与华南
        ("郑州", 113.65, 34.76), ("开封", 114.31, 34.80), ("洛阳", 112.45, 34.62), ("南阳", 112.53, 32.99),
        ("新乡", 113.93, 35.30), ("安阳", 114.39, 36.10), ("商丘", 115.65, 34.41), ("信阳", 114.09, 32.15),
        ("许昌", 113.85, 34.04), ("周口", 114.69, 33.63), ("驻马店", 114.02, 32.98), ("武汉", 114.30, 30.59),
        ("宜昌", 111.29, 30.69), ("襄樊", 112.12, 32.01), ("荆州", 112.24, 30.33), ("黄石", 115.04, 30.20),
        ("十堰", 110.79, 32.63), ("恩施", 109.49, 30.27), ("孝感", 113.92, 30.92), ("长沙", 112.94, 28.23),
        ("岳阳", 113.13, 29.36), ("衡阳", 112.57, 26.89), ("常德", 111.70, 29.03), ("邵阳", 111.47, 27.24),
        ("郴州", 113.01, 25.77), ("怀化", 110.00, 27.57), ("湘潭", 112.94, 27.83), ("永州", 111.61, 26.42),
        ("广州", 113.26, 23.13), ("汕头", 116.68, 23.35), ("湛江", 110.36, 21.27), ("韶关", 113.60, 24.81),
        ("梅州", 116.12, 24.29), ("惠州", 114.42, 23.11), ("江门", 113.08, 22.58), ("佛山", 113.12, 23.02),
        ("肇庆", 112.47, 23.05), ("茂名", 110.92, 21.66), ("香港", 114.17, 22.32), ("澳门", 113.54, 22.19), ("海口", 110.32, 20.04),
        ("三亚", 109.51, 18.25), ("南宁", 108.37, 22.82), ("桂林", 110.29, 25.27), ("柳州", 109.41, 24.33),
        ("梧州", 111.28, 23.48), ("北海", 109.12, 21.48), ("百色", 106.62, 23.90), ("玉林", 110.18, 22.65),
        // 西南与川滇黔藏
        ("成都", 104.07, 30.67), ("重庆", 106.55, 29.56), ("绵阳", 104.68, 31.47), ("宜宾", 104.64, 28.75),
        ("泸州", 105.44, 28.87), ("南充", 106.11, 30.84), ("乐山", 103.77, 29.55), ("自贡", 104.78, 29.34),
        ("万县", 108.41, 30.81), ("达州", 107.47, 31.21), ("雅安", 103.04, 29.98), ("西昌", 102.26, 27.89),
        ("康定", 101.96, 30.05), ("贵阳", 106.71, 26.57), ("遵义", 106.93, 27.73), ("安顺", 105.95, 26.25),
        ("毕节", 105.29, 27.30), ("铜仁", 109.19, 27.73), ("凯里", 107.98, 26.57), ("昆明", 102.71, 25.04),
        ("大理", 100.23, 25.60), ("保山", 99.16, 25.11), ("曲靖", 103.80, 25.49), ("昭通", 103.72, 27.34),
        ("丽江", 100.23, 26.87), ("蒙自", 103.38, 23.37), ("普洱", 100.97, 22.83), ("拉萨", 91.13, 29.65),
        ("日喀则", 88.88, 29.27), ("昌都", 97.17, 31.14), ("林芝", 94.36, 29.65), ("那曲", 92.05, 31.48),
        ("阿里", 80.10, 32.50),
        // 西北与陕甘宁青新
        ("西安", 108.94, 34.27), ("宝鸡", 107.24, 34.36), ("延安", 109.49, 36.59), ("榆林", 109.73, 38.29),
        ("汉中", 107.02, 33.07), ("渭南", 109.51, 34.50), ("安康", 109.03, 32.68), ("兰州", 103.83, 36.06),
        ("天水", 105.72, 34.58), ("酒泉", 98.49, 39.73), ("张掖", 100.45, 38.93), ("武威", 102.64, 37.93),
        ("平凉", 106.67, 35.54), ("庆阳", 107.64, 35.71), ("敦煌", 94.66, 40.14), ("银川", 106.27, 38.47),
        ("固原", 106.24, 36.02), ("中卫", 105.20, 37.50), ("西宁", 101.78, 36.62), ("格尔木", 94.90, 36.40),
        ("玉树", 97.01, 33.00), ("迪化", 87.62, 43.82), ("喀什", 75.99, 39.47), ("伊犁", 81.33, 43.92),
        ("哈密", 93.51, 42.82), ("阿克苏", 80.26, 41.17), ("库尔勒", 86.15, 41.76), ("吐鲁番", 89.19, 42.95),
        ("和田", 79.92, 37.11), ("塔城", 82.98, 46.75), ("阿勒泰", 88.14, 47.85), ("若羌", 88.17, 39.02),
        // v18.1.0 补全全国地级重镇、铁路枢纽与抗战名关要隘（+180 城，全纯正中文无区县后缀）
        // 东北铁路枢纽与北满边镇
        ("葫芦岛", 120.84, 40.71), ("锦西", 120.75, 40.76), ("盘锦", 122.07, 41.12), ("海城", 122.75, 40.88),
        ("开原", 124.04, 42.55), ("昌图", 124.11, 42.78), ("梅河口", 125.71, 42.54), ("辽源", 125.14, 42.90),
        ("白山", 126.42, 41.94), ("松原", 124.82, 45.14), ("敦化", 128.23, 43.37), ("图们", 129.84, 42.97),
        ("珲春", 130.37, 42.86), ("大庆", 125.10, 46.59), ("伊春", 128.90, 47.73), ("鹤岗", 130.28, 47.33),
        ("双鸭山", 131.16, 46.65), ("鸡西", 130.97, 45.30), ("七台河", 131.00, 45.77), ("绥芬河", 131.16, 44.39),
        ("东宁", 131.12, 44.07), ("扎兰屯", 122.74, 48.01), ("牙克石", 120.73, 49.29), ("乌兰浩特", 122.07, 46.08),
        ("锡林浩特", 116.05, 43.93), ("多伦", 116.48, 42.20), ("张北", 114.71, 41.16), ("凌源", 119.40, 41.24),
        ("平泉", 118.70, 41.01), ("古北口", 117.16, 40.69), ("喜峰口", 118.29, 40.42), ("冷口", 118.78, 40.23),
        // 华北与晋绥抗战关隘与名城
        ("宛平", 116.22, 39.85), ("通州", 116.66, 39.91), ("南口", 116.12, 40.24), ("居庸关", 116.07, 40.29),
        ("涿州", 115.97, 39.49), ("定州", 114.99, 38.51), ("正定", 114.57, 38.15), ("衡水", 115.67, 37.74),
        ("廊坊", 116.68, 39.54), ("霸州", 116.39, 39.12), ("任丘", 116.10, 38.71), ("宣化", 115.06, 40.61),
        ("平型关", 113.98, 39.38), ("娘子关", 113.86, 37.97), ("雁门关", 112.87, 39.19), ("忻口", 112.74, 38.61),
        ("朔州", 112.43, 39.33), ("五台", 113.26, 38.73), ("榆次", 112.74, 37.68), ("平遥", 112.18, 37.20),
        ("介休", 111.91, 37.03), ("侯马", 111.37, 35.62), ("风陵渡", 110.29, 34.62), ("汾阳", 111.79, 37.26),
        ("百灵庙", 110.44, 41.70), ("武川", 111.46, 41.09), ("丰镇", 113.16, 40.44), ("乌海", 106.79, 39.66),
        // 鲁苏浙皖赣闽台名城与铁路节点
        ("台儿庄", 117.73, 34.56), ("滕州", 117.16, 35.11), ("临清", 115.70, 36.84), ("曲阜", 116.99, 35.58),
        ("兖州", 116.83, 35.55), ("淄博", 118.05, 36.81), ("东营", 118.67, 37.43), ("日照", 119.53, 35.42),
        ("滨州", 118.02, 37.38), ("菏泽", 115.48, 35.23), ("莱州", 119.94, 37.18), ("蓬莱", 120.76, 37.81),
        ("昆山", 120.98, 31.38), ("太仓", 121.13, 31.46), ("吴江", 120.64, 31.14), ("松江", 121.23, 31.03),
        ("江阴", 120.28, 31.92), ("宜兴", 119.82, 31.34), ("丹阳", 119.61, 32.01), ("泰州", 119.92, 32.46),
        ("高邮", 119.46, 32.78), ("宿迁", 118.28, 33.96), ("邳州", 117.96, 34.31), ("余姚", 121.15, 30.04),
        ("舟山", 122.21, 29.99), ("诸暨", 120.25, 29.71), ("义乌", 120.08, 29.31), ("临海", 121.14, 28.86),
        ("瑞安", 120.66, 27.78), ("宣城", 118.76, 30.94), ("马鞍山", 118.51, 31.67), ("铜陵", 117.81, 30.94),
        ("池州", 117.49, 30.66), ("宿州", 116.96, 33.65), ("淮北", 116.80, 33.96), ("淮南", 117.00, 32.63),
        ("亳州", 115.78, 33.84), ("滁州", 118.33, 32.26), ("巢湖", 117.89, 31.62), ("桐城", 116.94, 31.04),
        ("鹰潭", 117.07, 28.26), ("新余", 114.92, 27.82), ("宜春", 114.42, 27.82), ("井冈山", 114.17, 26.57),
        ("宁都", 116.02, 26.47), ("于都", 115.41, 25.95), ("兴国", 115.36, 26.34), ("会昌", 115.79, 25.60),
        ("莆田", 119.01, 25.45), ("三明", 117.64, 26.26), ("宁德", 119.55, 26.67), ("永安", 117.36, 25.94),
        ("古田", 118.75, 26.58), ("上杭", 116.42, 25.05), ("基隆", 121.74, 25.13), ("新竹", 120.97, 24.81),
        ("嘉义", 120.45, 23.48), ("屏东", 120.49, 22.67), ("宜兰", 121.75, 24.76), ("台东", 121.14, 22.76),
        ("澎湖", 119.58, 23.57), ("金门", 118.32, 24.44),
        // 豫鄂湘粤桂琼重镇与抗战要塞
        ("焦作", 113.24, 35.22), ("鹤壁", 114.30, 35.75), ("濮阳", 115.03, 35.76), ("漯河", 114.02, 33.58),
        ("平顶山", 113.19, 33.77), ("三门峡", 111.20, 34.77), ("灵宝", 110.89, 34.52), ("邓州", 112.09, 32.68),
        ("随州", 113.38, 31.69), ("枣阳", 112.77, 32.13), ("老河口", 111.67, 32.39), ("沙市", 112.25, 30.31),
        ("仙桃", 113.45, 30.36), ("天门", 113.17, 30.66), ("麻城", 115.01, 31.17), ("黄冈", 114.87, 30.45),
        ("咸宁", 114.32, 29.84), ("赤壁", 113.90, 29.72), ("当阳", 111.79, 30.82), ("浏阳", 113.64, 28.16),
        ("平江", 113.58, 28.70), ("益阳", 112.36, 28.55), ("张家界", 110.48, 29.12), ("吉首", 109.70, 28.26),
        ("沅陵", 110.40, 28.46), ("芷江", 109.68, 27.44), ("雪峰山", 110.52, 27.32), ("武冈", 110.63, 26.73),
        ("娄底", 112.00, 27.70), ("耒阳", 112.86, 26.42), ("醴陵", 113.50, 27.65), ("深圳", 114.06, 22.54),
        ("珠海", 113.58, 22.27), ("东莞", 113.75, 23.02), ("中山", 113.39, 22.52), ("清远", 113.06, 23.68),
        ("河源", 114.70, 23.74), ("汕尾", 115.38, 22.79), ("潮州", 116.62, 23.66), ("揭阳", 116.37, 23.55),
        ("阳江", 111.98, 21.86), ("罗定", 111.57, 22.77), ("徐闻", 110.18, 20.33), ("澳门", 113.54, 22.20),
        ("儋州", 109.58, 19.52), ("文昌", 110.80, 19.54), ("琼海", 110.47, 19.26), ("昆仑关", 108.73, 22.97),
        ("贵港", 109.60, 23.11), ("桂平", 110.08, 23.40), ("贺州", 111.57, 24.40), ("河池", 108.09, 24.69),
        ("崇左", 107.36, 22.38), ("凭祥", 106.76, 22.11), ("龙州", 106.85, 22.34), ("全州", 111.07, 25.93),
        // 川渝滇黔藏与西北重镇关隘
        ("德阳", 104.40, 31.13), ("广元", 105.84, 32.44), ("剑阁", 105.53, 32.29), ("巴中", 106.74, 31.87),
        ("遂宁", 105.59, 30.53), ("内江", 105.06, 29.58), ("眉山", 103.85, 30.08), ("峨眉", 103.48, 29.60),
        ("泸定", 102.23, 29.91), ("会理", 102.24, 26.66), ("涪陵", 107.39, 29.70), ("合川", 106.28, 29.97),
        ("奉节", 109.46, 31.02), ("黔江", 108.77, 29.53), ("赤水", 105.70, 28.59), ("娄山关", 106.82, 27.99),
        ("镇远", 108.43, 27.05), ("黎平", 109.14, 26.23), ("独山", 107.54, 25.82), ("都匀", 107.52, 26.26),
        ("兴义", 104.90, 25.09), ("腾冲", 98.49, 25.02), ("松山", 98.89, 24.73), ("龙陵", 98.69, 24.59),
        ("瑞丽", 97.85, 24.01), ("畹町", 98.08, 24.09), ("楚雄", 101.53, 25.05), ("玉溪", 102.55, 24.35),
        ("个旧", 103.16, 23.36), ("文山", 104.22, 23.40), ("宣威", 104.10, 26.22), ("香格里拉", 99.70, 27.83),
        ("临沧", 100.09, 23.88), ("景洪", 100.80, 22.01), ("泽当", 91.77, 29.24), ("江孜", 89.60, 28.91),
        ("亚东", 88.91, 27.48), ("咸阳", 108.71, 34.33), ("铜川", 108.95, 34.90), ("商洛", 109.92, 33.87),
        ("潼关", 110.25, 34.55), ("韩城", 110.44, 35.48), ("瓦窑堡", 109.71, 37.18), ("吴起", 108.18, 36.93),
        ("绥德", 110.26, 37.51), ("神木", 110.50, 38.84), ("白银", 104.14, 36.54), ("嘉峪关", 98.29, 39.77),
        ("玉门", 97.04, 40.29), ("临夏", 103.21, 35.60), ("定西", 104.63, 35.58), ("会宁", 105.05, 35.69),
        ("腊子口", 103.90, 34.13), ("石嘴山", 106.38, 39.02), ("吴忠", 106.20, 37.99), ("海东", 102.10, 36.50),
        ("德令哈", 97.36, 37.37), ("昌吉", 87.31, 44.01), ("石河子", 86.04, 44.31), ("克拉玛依", 84.89, 45.58),
        ("博乐", 82.07, 44.90), ("库车", 82.96, 41.72), ("莎车", 77.25, 38.41), ("且末", 85.53, 38.14),
    ]

    /// 4. 判定时代与区域隔离（古代中国 / 近现代中国 / 日本战国 / 纯正中文全球城市库）
    static let ancientChinaCities: [(name: String, lon: Double, lat: Double)] = [
        // 关中・秦陇・河西・巴蜀・汉中
        ("咸阳", 108.71, 34.33), ("长安", 108.94, 34.27), ("雍城", 107.39, 34.52), ("栎阳", 109.25, 34.65),
        ("蓝田", 109.32, 34.15), ("陈仓", 107.14, 34.36), ("凤翔", 107.40, 34.52), ("同州", 109.94, 34.80),
        ("华州", 109.77, 34.51), ("潼关", 110.25, 34.55), ("邠州", 108.08, 35.03), ("泾州", 107.36, 35.33),
        ("延州", 109.49, 36.59), ("绥州", 110.26, 37.51), ("上郡", 109.73, 38.29), ("麟州", 110.49, 38.84),
        ("丰州", 107.98, 40.76), ("胜州", 111.22, 40.25), ("朔方", 108.95, 38.01), ("夏州", 108.88, 38.00),
        ("灵州", 106.34, 38.10), ("兴庆府", 106.27, 38.47), ("天水", 105.72, 34.58), ("秦州", 105.70, 34.59),
        ("陇西", 104.63, 35.00), ("金城", 103.83, 36.06), ("临洮", 103.86, 35.38), ("河州", 103.21, 35.60),
        ("湟中", 101.78, 36.62), ("临羌", 101.24, 36.69), ("凉州", 102.64, 37.93), ("武威", 102.63, 37.92),
        ("张掖", 100.45, 38.93), ("酒泉", 98.49, 39.73), ("玉门", 97.04, 40.29), ("敦煌", 94.66, 40.14),
        ("汉中", 107.03, 33.07), ("南郑", 106.94, 33.00), ("阳平", 106.15, 33.15), ("兴元", 107.02, 33.08),
        ("成州", 105.73, 33.74), ("利州", 105.84, 32.44), ("剑州", 105.52, 32.29), ("阆中", 105.97, 31.56),
        ("梓潼", 105.16, 31.63), ("绵竹", 104.22, 31.34), ("成都", 104.07, 30.67), ("益州", 104.06, 30.66),
        ("眉州", 103.85, 30.08), ("嘉州", 103.77, 29.56), ("雅州", 103.00, 29.98), ("邛州", 103.46, 30.41),
        ("梓州", 105.09, 31.10), ("遂州", 105.59, 30.53), ("果州", 106.11, 30.80), ("合州", 106.28, 29.97),
        ("江州", 106.55, 29.56), ("渝州", 106.56, 29.57), ("巴州", 106.76, 31.86), ("达州", 107.50, 31.21),
        ("忠州", 108.04, 30.30), ("万州", 108.41, 30.81), ("夔州", 109.47, 31.02), ("永安", 109.52, 31.04),
        ("泸州", 105.44, 28.87), ("戎州", 104.64, 28.75), ("邛都", 102.26, 27.90), ("松州", 103.60, 32.64),
        // 山西・河北・燕赵・塞北・辽东
        ("邯郸", 114.49, 36.61), ("邺城", 114.47, 36.26), ("相州", 114.35, 36.10), ("邢州", 114.50, 37.07),
        ("巨鹿", 115.03, 37.22), ("赵州", 114.78, 37.76), ("恒山", 114.57, 38.14), ("定州", 114.99, 38.52),
        ("中山", 115.00, 38.51), ("瀛州", 116.10, 38.44), ("沧州", 116.86, 38.30), ("冀州", 115.58, 37.54),
        ("贝州", 115.67, 37.07), ("魏州", 115.15, 36.29), ("博州", 115.98, 36.45), ("德州", 116.36, 37.44),
        ("晋阳", 112.50, 37.71), ("太原", 112.55, 37.87), ("上党", 113.12, 36.20), ("长平", 112.92, 35.80),
        ("平阳", 111.52, 36.09), ("安邑", 111.00, 35.14), ("河东", 110.45, 34.86), ("蒲州", 110.29, 34.85),
        ("绛州", 111.22, 35.62), ("汾州", 111.79, 37.26), ("石州", 111.14, 37.52), ("忻州", 112.73, 38.42),
        ("雁门", 112.96, 39.07), ("代郡", 114.57, 39.84), ("马邑", 112.43, 39.33), ("云中", 111.83, 40.38),
        ("大同", 113.30, 40.08), ("定襄", 111.85, 40.23), ("阴山", 110.05, 40.95), ("五原", 108.27, 41.10),
        ("蓟城", 116.39, 39.90), ("幽州", 116.40, 39.91), ("燕京", 116.38, 39.89), ("涿郡", 115.97, 39.48),
        ("易州", 115.50, 39.35), ("渔阳", 117.40, 40.05), ("檀州", 116.84, 40.38), ("平州", 118.88, 39.88),
        ("右北平", 118.70, 40.95), ("辽西", 120.45, 41.58), ("营州", 120.45, 41.57), ("锦州", 121.13, 41.11),
        ("襄平", 123.17, 41.27), ("辽东", 123.18, 41.28), ("沈阳", 123.43, 41.80), ("玄菟", 124.95, 41.90),
        ("安东", 124.35, 40.00), ("扶余", 124.82, 45.18), ("上京", 126.97, 45.54), ("会宁府", 126.98, 45.55),
        ("乐浪", 125.75, 39.02), ("平壤", 125.76, 39.03), ("开京", 126.56, 37.97), ("汉城", 126.98, 37.57),
        // 河南・中原・山东・淮海
        ("洛阳", 112.45, 34.62), ("大梁", 114.31, 34.80), ("汴京", 114.32, 34.79), ("陈留", 114.51, 34.74),
        ("许昌", 113.85, 34.04), ("新郑", 113.74, 34.40), ("阳翟", 113.47, 34.16), ("宜阳", 112.18, 34.52),
        ("郑州", 113.65, 34.76), ("荥阳", 113.38, 34.79), ("虎牢", 113.20, 34.82), ("朝歌", 114.20, 35.61),
        ("怀州", 112.94, 35.09), ("孟州", 112.79, 34.91), ("陕州", 111.20, 34.77), ("滑州", 114.52, 35.58),
        ("濮阳", 115.03, 35.76), ("宋州", 115.65, 34.41), ("睢阳", 115.66, 34.42), ("陈州", 114.88, 33.73),
        ("蔡州", 114.36, 33.01), ("颍州", 115.81, 32.89), ("亳州", 115.78, 33.85), ("宿州", 116.96, 33.65),
        ("宛城", 112.53, 33.00), ("南阳", 112.52, 32.99), ("邓州", 112.09, 32.69), ("唐州", 112.83, 32.69),
        ("汝州", 112.84, 34.17), ("申州", 114.07, 32.13), ("光州", 115.05, 32.13),
        ("临淄", 118.31, 36.82), ("青州", 118.48, 36.69), ("即墨", 120.45, 36.39), ("胶东", 120.02, 36.86),
        ("登州", 120.76, 37.81), ("莱州", 119.94, 37.18), ("东阿", 116.25, 36.34), ("济北", 116.45, 36.29),
        ("济南", 117.00, 36.67), ("博昌", 118.12, 37.15), ("棣州", 117.50, 37.49), ("郓州", 116.46, 35.93),
        ("兖州", 116.83, 35.55), ("曲阜", 116.99, 35.60), ("曹州", 115.48, 35.23), ("濮州", 115.45, 35.75),
        ("密州", 119.40, 35.99), ("琅琊", 118.35, 35.05), ("沂州", 118.36, 35.06), ("徐州", 117.18, 34.26),
        ("彭城", 117.19, 34.27), ("下邳", 117.95, 34.12), ("海州", 119.16, 34.57), ("泗州", 118.50, 33.00),
        ("楚州", 119.14, 33.50), ("濠州", 117.56, 32.87), ("寿春", 116.78, 32.58), ("滁州", 118.32, 32.30),
        ("和州", 118.35, 31.74), ("庐州", 117.28, 31.86), ("合淝", 117.29, 31.87), ("濡须", 117.96, 31.48),
        ("舒州", 116.57, 30.63), ("广陵", 119.42, 32.39), ("扬州", 119.41, 32.40), ("泰州", 119.92, 32.46),
        // 荆楚・湖湘・江西・吴越・闽广・交趾・滇黔・吐蕃・西域
        ("襄阳", 112.14, 32.04), ("樊城", 112.14, 32.06), ("随州", 113.38, 31.69), ("安州", 113.69, 31.26),
        ("郢都", 112.19, 30.42), ("江陵", 112.24, 30.33), ("荆州", 112.23, 30.34), ("夷陵", 111.29, 30.70),
        ("归州", 110.97, 30.83), ("峡州", 111.30, 30.71), ("复州", 113.17, 30.66), ("江夏", 114.31, 30.54),
        ("夏口", 114.29, 30.56), ("鄂州", 114.89, 30.40), ("黄州", 114.87, 30.45), ("蕲州", 115.44, 30.03),
        ("岳州", 113.13, 29.37), ("朗州", 111.69, 29.03), ("武陵", 111.68, 29.04), ("澧州", 111.76, 29.63),
        ("长沙", 112.94, 28.23), ("潭州", 112.95, 28.22), ("衡州", 112.61, 26.89), ("邵州", 111.47, 27.24),
        ("永州", 111.61, 26.42), ("零陵", 111.62, 26.22), ("道州", 111.59, 25.53), ("郴州", 113.03, 25.79),
        ("桂阳", 112.73, 25.75), ("辰州", 110.40, 28.45),
        ("建业", 118.79, 32.06), ("金陵", 118.78, 32.05), ("润州", 119.45, 32.20), ("常州", 119.97, 31.81),
        ("姑苏", 120.62, 31.30), ("吴郡", 120.61, 31.31), ("苏州", 120.63, 31.30), ("松江", 121.23, 31.03),
        ("湖州", 120.09, 30.89), ("宣州", 118.76, 30.94), ("歙州", 118.43, 29.87), ("临安", 120.15, 30.28),
        ("杭州", 120.16, 30.27), ("会稽", 120.58, 30.00), ("越州", 120.59, 30.01), ("明州", 121.55, 29.87),
        ("台州", 121.12, 28.85), ("婺州", 119.65, 29.08), ("衢州", 118.87, 28.94), ("处州", 119.92, 28.45),
        ("温州", 120.70, 28.00), ("柴桑", 115.99, 29.71), ("江州九江", 115.98, 29.70), ("豫章", 115.86, 28.68),
        ("洪州", 115.87, 28.69), ("饶州", 116.67, 29.00), ("抚州", 116.36, 27.95), ("吉州", 114.99, 27.11),
        ("袁州", 114.39, 27.80), ("虔州", 114.93, 25.85),
        ("建安", 118.32, 27.04), ("福州", 119.30, 26.07), ("东冶", 119.31, 26.08), ("泉州", 118.68, 24.87),
        ("漳州", 117.65, 24.51), ("汀州", 116.36, 25.83), ("夷洲", 120.97, 23.80), ("淡水", 121.44, 25.17),
        ("潮州", 116.62, 23.66), ("循州", 114.42, 23.11), ("韶州", 113.60, 24.81), ("番禺", 113.26, 23.13),
        ("广州", 113.27, 23.12), ("端州", 112.46, 23.05), ("封州", 111.50, 23.43), ("梧州", 111.28, 23.48),
        ("桂林", 110.29, 25.27), ("柳州", 109.41, 24.33), ("藤州", 110.91, 23.38), ("容州", 110.55, 22.86),
        ("邕州", 108.37, 22.82), ("象郡", 108.35, 22.81), ("廉州", 109.20, 21.66), ("合浦", 109.21, 21.67),
        ("雷州", 110.10, 20.91), ("琼州", 110.35, 20.02), ("崖州", 109.17, 18.36), ("交趾", 105.85, 21.03),
        ("升龙", 105.84, 21.02), ("九真", 105.78, 19.81), ("日南", 107.59, 16.46),
        ("滇池", 102.71, 25.04), ("拓东", 102.72, 25.05), ("建宁", 103.80, 25.50), ("大理", 100.23, 25.60),
        ("太和城", 100.22, 25.59), ("永昌", 99.16, 25.11), ("蒙舍", 100.31, 25.23), ("夜郎", 106.71, 26.57),
        ("牂牁", 107.52, 26.26), ("逻些", 91.13, 29.65), ("日喀则", 88.88, 29.27), ("昌都", 97.17, 31.14),
        ("阿里", 80.10, 32.50), ("那曲", 92.05, 31.48), ("玉树", 97.01, 33.00), ("甘孜", 99.99, 31.62),
        ("安西", 82.96, 41.72), ("龟兹", 82.95, 41.71), ("疏勒", 75.99, 39.47), ("于阗", 79.93, 37.11),
        ("高昌", 89.53, 42.85), ("庭州", 89.18, 44.00), ("伊州", 93.51, 42.82), ("碎叶", 75.20, 42.80),
        ("头曼城", 109.84, 41.20), ("弹汗山", 114.20, 42.40), ("鄂尔浑", 102.84, 47.20), ("和林", 102.83, 47.21),
        ("斡难河", 111.50, 49.00), ("库伦", 106.91, 47.92), ("居延", 101.07, 42.00), ("阴山城", 111.67, 40.84),
    ]

    static let sengokuJapanCities: [(name: String, lon: Double, lat: Double)] = [
        // 尾张・美浓・三河・远江・骏河・甲斐・信浓・越后・北陆
        ("清洲", 136.85, 35.21), ("那古野", 136.91, 35.18), ("犬山", 136.94, 35.38), ("津岛", 136.73, 35.18),
        ("稻叶山", 136.78, 35.43), ("岐阜", 136.76, 35.42), ("大垣", 136.61, 35.36), ("郡上八幡", 136.96, 35.75),
        ("高山", 137.25, 36.15), ("冈崎", 137.16, 34.95), ("吉田", 137.39, 34.77), ("滨松", 137.73, 34.71),
        ("挂川", 138.01, 34.77), ("曳马", 137.72, 34.72), ("骏府", 138.38, 34.98), ("沼津", 138.86, 35.10),
        ("韮山", 138.96, 35.05), ("踯躅崎馆", 138.58, 35.69), ("甲府", 138.57, 35.66), ("岩殿", 138.95, 35.62),
        ("诹访", 138.149006, 36.008835), ("高远", 138.06, 35.83), ("松本", 137.97, 36.24), ("上田", 138.25, 36.40),
        ("海津", 138.20, 36.56), ("小诸", 138.42, 36.33), ("饭田", 137.82, 35.51),
        ("春日山", 138.20, 37.14), ("直江津", 138.24, 37.17), ("新发田", 139.33, 37.95), ("长冈", 138.85, 37.45),
        ("村上", 139.48, 38.22), ("佐渡相川", 138.24, 38.04), ("富山", 137.21, 36.70), ("鱼津", 137.40, 36.82),
        ("七尾", 136.97, 37.04), ("金泽", 136.66, 36.56), ("小松", 136.45, 36.41), ("一乘谷", 136.30, 36.00),
        ("敦贺", 136.07, 35.65), ("小滨", 135.75, 35.50), ("北庄", 136.22, 36.06),
        // 关东・奥羽・虾夷
        ("小田原", 139.15, 35.25), ("镰仓", 139.55, 35.32), ("江户", 139.75, 35.69), ("川越", 139.49, 35.92),
        ("钵形", 139.20, 36.11), ("忍城", 139.45, 36.14), ("馆山", 139.87, 34.99), ("久留里", 140.08, 35.29),
        ("佐仓", 140.22, 35.72), ("古河", 139.70, 36.19), ("水户", 140.47, 36.37), ("太田", 140.53, 36.54),
        ("宇都宫", 139.88, 36.56), ("箕轮", 138.96, 36.40), ("厩桥", 139.06, 36.39), ("沼田", 139.04, 36.64),
        ("会津若松", 139.93, 37.49), ("白河", 140.21, 37.13), ("二本松", 140.43, 37.59), ("米泽", 140.11, 37.92),
        ("山形", 140.34, 38.25), ("庄内", 139.83, 38.73), ("酒田", 139.84, 38.91), ("仙台", 140.87, 38.27),
        ("岩出山", 140.87, 38.65), ("白石", 140.62, 38.00), ("石卷", 141.30, 38.43), ("盛冈", 141.15, 39.70),
        ("花卷", 141.12, 39.39), ("八户", 141.49, 40.51), ("弘前", 140.46, 40.60), ("浪冈", 140.59, 40.71),
        ("秋田", 140.10, 39.72), ("桧山", 140.08, 40.18), ("横手", 140.55, 39.31), ("松前", 140.11, 41.43),
        ("箱馆", 140.73, 41.77), ("札幌", 141.35, 43.06), ("旭川", 142.37, 43.77), ("钏路", 144.38, 42.98),
        // 畿内・近江・伊势・纪伊・丹波・播磨
        ("京都", 135.77, 35.01), ("二条", 135.75, 35.01), ("伏见", 135.77, 34.94), ("大坂", 135.53, 34.69),
        ("堺", 135.48, 34.57), ("岸和田", 135.37, 34.46), ("尼崎", 135.42, 34.72), ("伊丹", 135.41, 34.78),
        ("姬路", 134.69, 34.84), ("赤穗", 134.39, 34.75), ("三木", 134.99, 34.80), ("奈良", 135.83, 34.68),
        ("筒井", 135.78, 34.61), ("多闻山", 135.83, 34.69), ("高取", 135.83, 34.43), ("和歌山", 135.17, 34.23),
        ("杂贺", 135.15, 34.21), ("新宫", 135.99, 33.72), ("大津", 135.87, 35.00), ("观音寺", 136.16, 35.15),
        ("安土", 136.14, 35.16), ("小谷", 136.28, 35.46), ("长滨", 136.26, 35.38), ("津城", 136.51, 34.72),
        ("松坂", 136.53, 34.58), ("桑名", 136.69, 35.06), ("上野伊贺", 136.13, 34.77), ("龟山", 135.58, 35.01),
        ("福知山", 135.13, 35.30), ("宫津", 135.20, 35.53), ("竹田", 134.83, 35.30),
        // 中国地方・四国・九州
        ("鸟取", 134.24, 35.50), ("米子", 133.33, 35.43), ("月山富田", 133.19, 35.36), ("松江", 133.05, 35.47),
        ("津山", 134.00, 35.07), ("冈山", 133.93, 34.66), ("备中高松", 133.82, 34.69), ("福山", 133.36, 34.49),
        ("尾道", 133.20, 34.41), ("吉田郡山", 132.71, 34.67), ("广岛", 132.46, 34.39), ("严岛", 132.32, 34.30),
        ("岩国", 132.18, 34.17), ("山口", 131.47, 34.18), ("萩城", 131.38, 34.41), ("下关", 130.94, 33.96),
        ("德岛", 134.55, 34.07), ("胜瑞", 134.53, 34.13), ("高松", 134.05, 34.35), ("丸龟", 133.80, 34.29),
        ("松山", 132.77, 33.84), ("汤筑", 132.79, 33.85), ("宇和岛", 132.56, 33.22), ("今治", 133.00, 34.07),
        ("冈丰", 133.62, 33.60), ("高知", 133.53, 33.56), ("中村", 132.93, 32.99),
        ("博多", 130.40, 33.59), ("立花山", 130.47, 33.68), ("久留米", 130.51, 33.32), ("柳川", 130.40, 33.16),
        ("小仓", 130.88, 33.88), ("佐贺", 130.30, 33.26), ("平户", 129.55, 33.37), ("长崎", 129.87, 32.75),
        ("岛原", 130.37, 32.79), ("熊本", 130.71, 32.80), ("八代", 130.60, 32.51), ("人吉", 130.77, 32.21),
        ("府内", 131.61, 33.24), ("臼杵", 131.80, 33.12), ("中津", 131.19, 33.60), ("佐伯", 131.90, 32.96),
        ("延冈", 131.66, 32.58), ("佐土原", 131.47, 32.05), ("都城", 131.06, 31.72), ("鹿儿岛", 130.56, 31.60),
        ("内城", 130.57, 31.61), ("伊集院", 130.40, 31.63), ("对马", 129.29, 34.20), ("那霸", 127.68, 26.21),
        ("石垣", 124.16, 24.34), ("西表", 123.81, 24.34), ("宫古岛", 125.28, 24.81), ("与那国", 122.99, 24.47),
        // 补齐 60K/120K 令制国城下町与支城（杜绝战国日本高精网格耗尽日本真地名）
        ("小牧山", 136.91, 35.29), ("长筱", 137.56, 34.92), ("设乐原", 137.51, 34.90), ("墨俣", 136.68, 35.37),
        ("岩村", 137.44, 35.36), ("苗木", 137.49, 35.51), ("高天神", 138.03, 34.70), ("二俣", 137.81, 34.86),
        ("兴国寺", 138.80, 35.15), ("蒲原", 138.60, 35.12), ("深志", 137.97, 36.24), ("林城", 138.01, 36.22),
        ("砥石", 138.28, 36.44), ("盐尻", 137.95, 36.11), ("饭山", 138.37, 36.85), ("坂户", 138.89, 37.06),
        ("栃尾", 139.00, 37.47), ("柏崎", 138.55, 37.37), ("糸鱼川", 137.86, 37.04), ("松仓", 137.45, 36.79),
        ("增山", 137.02, 36.64), ("末森", 136.75, 36.84), ("大圣寺", 136.31, 36.30), ("丸冈", 136.27, 36.15),
        ("金崎", 136.07, 35.66), ("佐和山", 136.27, 35.28), ("朽木", 135.92, 35.36), ("水口", 136.17, 34.97),
        ("日野", 136.24, 35.01), ("雾山", 136.32, 34.51), ("大河内", 136.49, 34.54), ("鸟羽", 136.84, 34.48),
        ("长岛", 136.69, 35.09), ("田边", 135.38, 33.73), ("根来", 135.32, 34.28), ("粉河", 135.41, 34.28),
        ("高屋", 135.61, 34.56), ("饭盛山", 135.64, 34.72), ("芥川山", 135.60, 34.88), ("有冈", 135.42, 34.78),
        ("八上", 135.26, 35.07), ("黑井", 135.10, 35.16), ("置盐", 134.67, 34.94), ("御着", 134.74, 34.82),
        ("上月", 134.33, 34.97), ("天神山", 134.14, 34.83), ("沼城", 134.04, 34.73), ("高松城", 133.82, 34.69),
        ("松山城", 133.62, 34.81), ("神边", 133.38, 34.54), ("三原", 133.08, 34.40), ("镜山", 132.73, 34.43),
        ("樱尾", 132.33, 34.35), ("大内馆", 131.48, 34.19), ("且山", 131.02, 34.00), ("石见银山", 132.44, 35.11),
        ("益田", 131.84, 34.67), ("羽衣石", 133.90, 35.46), ("若樱鬼城", 134.40, 35.34), ("胜瑞城", 134.53, 34.13),
        ("白地", 133.80, 34.02), ("引田", 134.40, 34.22), ("十河", 134.11, 34.29), ("川之江", 133.57, 34.01),
        ("黑濑", 132.51, 33.36), ("大洲", 132.54, 33.51), ("本山", 133.59, 33.76), ("安艺城", 133.91, 33.50),
        ("岩屋", 130.52, 33.52), ("秋月", 130.69, 33.46), ("鹰取", 130.73, 33.77), ("唐津", 129.97, 33.45),
        ("日野江", 130.25, 32.66), ("大村", 129.96, 32.90), ("宇土", 130.66, 32.69), ("相良", 130.76, 32.21),
        ("冈城", 131.41, 32.97), ("角牟礼", 131.15, 33.29), ("高千穗", 131.31, 32.71), ("清武", 131.39, 31.85),
        ("饭野", 130.87, 32.04), ("加治木", 130.66, 31.74), ("知览", 130.44, 31.38), ("指宿", 130.64, 31.25),
        ("江户崎", 140.33, 35.95), ("土浦", 140.20, 36.07), ("笠间", 140.26, 36.38), ("结城", 139.88, 36.30),
        ("唐沢山", 139.60, 36.35), ("金山", 139.38, 36.31), ("松井田", 138.80, 36.32), ("岩柜", 138.80, 36.56),
        ("八王子", 139.25, 35.65), ("泷山", 139.33, 35.70), ("玉绳", 139.53, 35.35), ("三崎", 139.62, 35.14),
        ("大多喜", 140.24, 35.29), ("小金", 139.93, 35.84), ("岩城", 140.89, 37.05), ("三春", 140.49, 37.44),
        ("须贺川", 140.37, 37.29), ("桑折", 140.52, 37.85), ("黑川", 139.93, 37.49), ("寒河江", 140.28, 38.38),
        ("尾浦", 139.75, 38.76), ("新庄", 140.30, 38.76), ("涌谷", 141.13, 38.54), ("登米", 141.28, 38.65),
        ("一关", 141.13, 38.93), ("水泽", 141.14, 39.14), ("三户", 141.26, 40.38), ("九户", 141.30, 40.27),
        ("大馆", 140.56, 40.27), ("角馆", 140.56, 39.60), ("本庄", 140.05, 39.39), ("汤泽", 140.49, 39.16),
    ]

    /// 在严格国界锁定的 `owners` 数组中，为每个历史国家选出最接近其都城坐标的所属州郡作为首都 seed。
    public static func pickSeedsForLockedOwners(
        scenario: HistoricalScenario,
        regions: [Regions.Region],
        owners: inout [Int],
        width: Double,
        height: Double
    ) -> [Int] {
        guard !regions.isEmpty, !scenario.nations.isEmpty else { return [] }
        let nationCount = min(scenario.nations.count, regions.count)
        var seeds = [Int](repeating: 0, count: nationCount)
        var usedSeeds = Set<Int>()
        for ni in 0..<nationCount {
            let spec = scenario.nations[ni]
            let cap = HistoricalBasemaps.project(lon: spec.capitalLon, lat: spec.capitalLat, region: scenario.region, width: width, height: height)
            var bestIdx = -1
            var bestD2 = Double.infinity
            // 第一优先：只在本国实际拥有的州郡内选择距都城坐标最近者
            for (ri, reg) in regions.enumerated() where owners.indices.contains(ri) && owners[ri] == ni && !usedSeeds.contains(ri) {
                let dx = reg.center.0 - cap.x, dy = reg.center.1 - cap.y
                let d2 = dx * dx + dy * dy
                if d2 < bestD2 { bestD2 = d2; bestIdx = ri }
            }
            // 防御兜底：若极端情形下该国未分得任何州，取距其都城最近的非首府州并改归该国
            if bestIdx < 0 {
                for (ri, reg) in regions.enumerated() where !usedSeeds.contains(ri) {
                    let dx = reg.center.0 - cap.x, dy = reg.center.1 - cap.y
                    let d2 = dx * dx + dy * dy
                    if d2 < bestD2 { bestD2 = d2; bestIdx = ri }
                }
                if bestIdx >= 0 && owners.indices.contains(bestIdx) {
                    owners[bestIdx] = ni
                }
            }
            if bestIdx < 0 {
                bestIdx = regions.indices.first(where: { !usedSeeds.contains($0) }) ?? 0
            }
            seeds[ni] = bestIdx
            usedSeeds.insert(bestIdx)
        }
        return seeds
    }

    /// v38.4.4 地理 + 国籍双锁硬隔离真实地名引擎（100% 零假名、零跨国串名）：
    /// 1) 各国首府州郡锁定史实都城名；
    /// 2) 距剧本自定义地理锚点 ≤ 2.5° 且符合地理归属者优先匹配锚点真实地名；
    /// 3) 严格区分「中国领土 / 日本列岛 / 朝鲜半岛 / 东南亚 / 俄罗斯 / 欧洲 / 美洲」地理与 ISO 硬隔离域：
    ///    - 日本本土州 100% 只取日本真地名，绝不混入中国地名；
    ///    - 中国与东北州 100% 只取中国对应时代真地名，绝不混入墨西哥城/开罗等外国地名；
    /// 4) 彻底删除所有 `Double.infinity` 跨国盲抽与「东/西/南/北/左/右/阴/阳」机械方位拼接假名！
    public static func assignProvinceNames(
        scenario: HistoricalScenario,
        regions: [Regions.Region],
        owners: [Int],
        seeds: [Int],
        width: Double,
        height: Double,
        anchoredNames: [String?]? = nil,
        adminUnitIds: [UInt16]? = nil, adminNames: [String]? = nil, cellProvinces: [Int]? = nil
    ) -> [String] {
        guard !regions.isEmpty else { return [] }
        let nationCount = min(scenario.nations.count, seeds.count)
        let activeSpecs = Array(scenario.nations.prefix(nationCount))
        let globalCities = HistoricalBasemaps.globalCities()

        var usedNames = Set<String>()
        // 古今同名异称互斥表（如汉城/首尔、奉天/沈阳、北平/北京等），防止相邻两州同时出现同一城市的古今两个名字
        let cityAliasGroups: [[String]] = [
            ["汉城", "首尔", "京城"],
            ["奉天", "沈阳"],
            ["北平", "北京"],
            ["君士坦丁堡", "伊斯坦布尔"],
            ["列宁格勒", "圣彼得堡", "彼得格勒"],
            ["斯大林格勒", "伏尔加格勒", "察里津"],
            ["柯尼斯堡", "加里宁格勒"],
            ["但泽", "格但斯克"],
            ["西贡", "胡志明市"],
            ["仰光", "大光"],
        ]
        var aliasMap = [String: [String]]()
        for grp in cityAliasGroups {
            for nm in grp { aliasMap[nm] = grp }
        }
        @inline(__always)
        func claimName(_ raw: String) -> Bool {
            guard !raw.isEmpty, usedNames.insert(raw).inserted else { return false }
            if let aliases = aliasMap[raw] {
                for a in aliases { usedNames.insert(a) }
            }
            return true
        }
        var finalNames = [String](repeating: "", count: regions.count)
        var seedSet = Set<Int>()

        // 1. 反投影每个州郡中心到真实经纬度
        var provGeo = [(lon: Double, lat: Double)]()
        provGeo.reserveCapacity(regions.count)
        for reg in regions {
            provGeo.append(HistoricalBasemaps.unproject(x: reg.center.0, y: reg.center.1, region: scenario.region, width: width, height: height))
        }

        @inline(__always)
        func geoDist(_ lon1: Double, _ lat1: Double, _ lon2: Double, _ lat2: Double) -> Double {
            let midLat = (lat1 + lat2) * 0.5
            let cLat = max(0.25, cos(midLat * Double.pi / 180.0))
            let dx = (lon1 - lon2) * cLat
            let dy = lat1 - lat2
            return hypot(dx, dy)
        }

        // 2. 锁定全部各国都城原名
        for ni in 0..<nationCount {
            let s = seeds[ni]
            guard regions.indices.contains(s) else { continue }
            seedSet.insert(s)
            let cap = NamingCatalog.sanitizeMapCityName(activeSpecs[ni].capitalName)
            if claimName(cap) {
                finalNames[s] = cap
            }
        }

        // 2.5 v21.0.0（M2-01）真实行政拓扑直绑锚点城名（v39.0.6 接入时代地名映射，避免现代图集“北京”抢占 1937/1946 史实“北平”）
        if let anchoredNames, anchoredNames.count == regions.count {
            for ri in regions.indices where finalNames[ri].isEmpty {
                if let raw = anchoredNames[ri] {
                    let clean = NamingCatalog.sanitizeMapCityName(raw)
                    let eraResolved = EraCityNameResolver.resolve(clean, year: scenario.year)
                    if claimName(eraResolved) {
                        finalNames[ri] = eraResolved
                    }
                }
            }
        }

        // 3. 剧本自定义地理锚点匹配（距锚点 ≤ 2.5°，且优先同国归属，绝不跨海跨国错配）
        struct GeoAnchorEntry {
            let nationIndex: Int
            let lon: Double
            let lat: Double
            let name: String
        }
        var anchorEntries = [GeoAnchorEntry]()
        for (ni, spec) in activeSpecs.enumerated() {
            for a in spec.anchors {
                let nm = NamingCatalog.sanitizeMapCityName(a.provinceName)
                if !nm.isEmpty {
                    anchorEntries.append(GeoAnchorEntry(nationIndex: ni, lon: a.lon, lat: a.lat, name: nm))
                }
            }
        }

        var anchorCandidates = [(ri: Int, name: String, dist: Double)]()
        for ri in regions.indices where finalNames[ri].isEmpty {
            let g = provGeo[ri]
            let own = owners.indices.contains(ri) ? owners[ri] : -1
            var bestName = ""
            var bestDist = Double.infinity
            for a in anchorEntries {
                let d = geoDist(g.lon, g.lat, a.lon, a.lat)
                // v38.9.5：收紧跨国锚点借用半径（1.1° → 0.55°），防止跨海峡或邻近飞地（如香港/直布罗陀）抢占他国城名
                if a.nationIndex != own && d > 0.55 { continue }
                let adj = a.nationIndex == own ? d : (d + 0.45)
                if d <= 2.5 && adj < bestDist {
                    bestDist = adj
                    bestName = a.name
                }
            }
            if !bestName.isEmpty {
                anchorCandidates.append((ri, bestName, bestDist))
            }
        }
        anchorCandidates.sort { a, b in a.dist != b.dist ? a.dist < b.dist : a.ri < b.ri }
        for cand in anchorCandidates where finalNames[cand.ri].isEmpty {
            if claimName(cand.name) {
                finalNames[cand.ri] = cand.name
            }
        }
        // v39.0.4：锚点优先补救通道——真实政区轮廓对齐后若某重要枢纽（如北平/上海/香港）最近州心被相邻锚点先占，
        // 按锚点逐一为尚未落名的剧本锚点指派最近的同国（≤2.8°）或紧邻（≤0.6°）未命名州，确保核心名城 100% 保留。
        for a in anchorEntries where !usedNames.contains(a.name) {
            var bestRi = -1
            var bestDist = Double.infinity
            for ri in regions.indices where finalNames[ri].isEmpty {
                let own = owners.indices.contains(ri) ? owners[ri] : -1
                let g = provGeo[ri]
                let d = geoDist(g.lon, g.lat, a.lon, a.lat)
                if a.nationIndex != own && d > 0.60 { continue }
                let adj = a.nationIndex == own ? d : (d + 0.45)
                if d <= 2.8 && adj < bestDist {
                    bestDist = adj
                    bestRi = ri
                }
            }
            if bestRi >= 0 && claimName(a.name) {
                finalNames[bestRi] = a.name
            }
        }

        // 4. 判定时代与地理硬隔离域
        let isAncientChina = ["zhanguo_260bce", "sanguo_208", "tang_755", "song_jin_1142", "chunqiu_632bce", "hanwu_133bce", "wudai_936", "ming_qing_1644"].contains(scenario.id)
            || (scenario.year < 1800 && (scenario.region == .china || scenario.region == .huaxia))
        let isSengokuJapan = scenario.id == "sengoku_1560"
            || (scenario.year < 1850 && scenario.region == .japanDetail)
        let eraYear = scenario.year

        @inline(__always) func eraCity(_ raw: String) -> String {
            EraCityNameResolver.resolve(raw, year: eraYear)
        }

        /// 精确地理判定：坐标是否位于日本列岛（九州/四国/本州/北海道/琉球），严格排除朝鲜半岛与俄远东
        @inline(__always)
        func isGeoJapanArchipelago(_ lon: Double, _ lat: Double) -> Bool {
            // 琉球冲绳列岛
            if lon >= 123.5 && lon <= 130.5 && lat >= 24.0 && lat <= 30.2 { return true }
            // 九州 + 对马以东 + 四国 + 本州 + 北海道
            if lon >= 129.35 && lon <= 146.5 && lat >= 30.2 && lat <= 45.7 {
                // 排除朝鲜东岸与俄滨海边疆区（图们江/海参崴以北且在日本海西岸）
                if lon < 130.2 && lat > 34.8 { return false }
                if lon < 139.2 && lat > 39.2 { return false }
                if lon < 141.0 && lat > 43.8 { return false }
                return true
            }
            return false
        }

        /// 精确地理判定：坐标是否位于朝鲜半岛（含济州岛）
        @inline(__always)
        func isGeoKoreanPeninsula(_ lon: Double, _ lat: Double) -> Bool {
            lon >= 124.45 && lon <= 129.6 && lat >= 33.0 && lat <= 40.25 && !(lon < 125.0 && lat > 39.6)
        }

        /// 精确地理判定：坐标是否位于台湾岛
        @inline(__always)
        func isGeoTaiwan(_ lon: Double, _ lat: Double) -> Bool {
            lon >= 119.3 && lon <= 122.4 && lat >= 21.7 && lat <= 25.6
        }

        /// 精确地理判定：坐标是否位于中国地理版图内（含关内/东北/新疆/西藏/内蒙/台湾/海南）
        @inline(__always)
        func isGeoChinaDomain(_ lon: Double, _ lat: Double) -> Bool {
            if isGeoTaiwan(lon, lat) { return true }
            if isGeoJapanArchipelago(lon, lat) || isGeoKoreanPeninsula(lon, lat) { return false }
            // 东北四省（黑龙江/吉林/辽宁/热河/呼伦贝尔）
            if lon >= 115.5 && lon <= 134.9 && lat >= 38.6 && lat <= 53.6 {
                // 排除俄滨海边疆区（乌苏里江以东、42.5°N..48.5°N 且 lon > 131.3 东侧沿海）
                if lon > 131.3 && lat < 45.2 { return false }
                return true
            }
            // 中国主体大陆（排除印度/缅甸/中南半岛/蒙古国）
            if lon >= 73.5 && lon <= 123.5 && lat >= 18.0 && lat <= 44.5 {
                if lon < 97.5 && lat < 27.6 { return false } // 印度/缅甸北部
                if lon >= 97.5 && lon < 108.5 && lat < 21.3 { return false } // 中南半岛
                if lon >= 97.0 && lon <= 116.5 && lat > 42.5 { return false } // 蒙古高原
                return true
            }
            return false
        }

        // 按国家 ID 与地理坐标联合推导该州允许的严格 ISO 白名单（彻底阻断中外/中日跨国串名！）
        func nationISOs(forNationIndex ni: Int) -> Set<String> {
            guard activeSpecs.indices.contains(ni) else { return [] }
            let nid = activeSpecs[ni].id.lowercased()
            let idTokens = Set(nid.split(separator: "_").map(String.init))
            let cul = activeSpecs[ni].culture.lowercased()
            if nid.contains("germany") || nid.contains("prussia") || nid.contains("bavaria") || nid == "hre" { return ["DE", "AT", "CZ"] }
            if nid.contains("austria") { return ["AT", "HU", "CZ", "SK", "HR", "SI"] }
            if nid.contains("czech") { return ["CZ", "SK"] }
            if nid.contains("slovak") { return ["SK"] }
            if nid == "jerusalem" { return ["IL", "PS", "JO", "LB", "SY"] }
            if nid == "france_1894" { return ["VN", "LA", "KH", "FR"] }
            if nid == "france_crusade" { return ["FR", "SY", "LB", "IL", "PS", "JO", "CY"] }
            if nid.contains("france") { return ["FR", "DZ", "TN", "MA"] }
            if nid == "uk_1946" { return ["HK", "MO", "SG", "MY", "CN"] }
            if nid == "uk_1840" || nid == "uk_1894" { return ["HK", "IN", "PK", "BD", "MM", "MY", "SG", "BN"] }
            if nid == "uk_india" || nid == "uk_burma" { return ["IN", "PK", "BD", "MM", "NP", "BT", "HK"] }
            if nid == "uk_malaya" { return ["MY", "SG", "BN"] }
            if nid == "malaya_uk" { return ["MY", "SG", "BN", "HK"] }
            if nid == "india_uk" { return ["IN", "BD", "PK"] }
            if nid == "burma_uk" { return ["MM"] }
            if nid == "usa" && scenario.region == .eastAsiaJapan { return ["PH", "GU", "MP", "FM", "PW"] }
            if nid == "england_crusade" { return ["GB", "IE", "CY", "IL", "PS"] }
            if idTokens.contains("uk") || nid.contains("brit") || nid.contains("england") {
                return scenario.region == .world ? ["GB", "IE", "CY", "GI", "MT", "HK", "SG", "MY"] : ["GB", "IE", "CY", "GI", "MT"]
            }
            if nid.contains("ireland") { return ["IE"] }
            if nid.contains("poland") { return ["PL", "LT", "BY", "UA"] }
            if nid.contains("ussr") || nid.contains("russia") { return ["RU", "UA", "BY", "KZ", "GE", "AZ", "AM"] }
            if nid.contains("italy") || nid.contains("rome") || nid.contains("venice") { return ["IT", "LY", "AL"] }
            if nid.contains("spain") { return ["ES"] }
            if nid.contains("portugal") {
                return (scenario.region == .china || scenario.region == .eastAsiaJapan || scenario.region == .world) ? ["PT", "MO", "TL", "IN"] : ["PT"]
            }
            if nid.contains("netherland") { return ["NL"] }
            if nid == "dutch_ei" { return ["ID"] }
            if nid.contains("belgium") { return ["BE"] }
            if nid.contains("luxembourg") { return ["LU"] }
            if nid.contains("swiss") || nid.contains("switzer") { return ["CH"] }
            if nid.contains("sweden") { return ["SE"] }
            if nid.contains("norway") { return ["NO"] }
            if nid.contains("denmark") { return ["DK"] }
            if nid.contains("finland") { return ["FI"] }
            if nid.contains("romania") { return ["RO", "MD"] }
            if nid.contains("hungary") { return ["HU"] }
            if nid.contains("yugoslav") || nid.contains("serbia") { return ["RS", "HR", "BA", "SI", "ME", "MK"] }
            if nid.contains("greece") || nid.contains("macedon") { return ["GR", "MK", "AL"] }
            if nid.contains("bulgaria") { return ["BG"] }
            if nid.contains("lithuania") { return ["LT"] }
            if nid.contains("latvia") { return ["LV"] }
            if nid.contains("estonia") { return ["EE"] }
            if nid.contains("carthage") { return ["TN", "LY", "DZ", "ES", "MA"] }
            if nid.contains("numidia") { return ["DZ", "MA", "TN"] }
            if nid.contains("ptolemy") || nid.contains("ayyubid") { return ["EG", "LY", "PS", "IL", "JO", "SY", "LB", "CY"] }
            if nid.contains("seleucid") { return ["SY", "IQ", "IR", "TR", "LB", "JO", "IL"] }
            if nid.contains("pergamon") { return ["TR", "GR"] }
            if nid.contains("parthia") { return ["IR", "TM", "IQ"] }
            if nid.contains("gaul") { return ["FR", "BE", "CH"] }
            if nid.contains("iberia") { return ["ES", "PT"] }
            if nid.contains("dzungar") { return ["CN", "KZ", "MN"] }
            if nid.contains("turkey") || nid.contains("ottoman") || nid.contains("byzantium") || nid == "rum" { return ["TR", "SY", "IQ", "GR"] }
            if nid.contains("indochina") || nid.contains("vietnam") || nid.contains("daiviet") { return ["VN", "LA", "KH"] }
            if nid.contains("thailand") || nid.contains("siam") { return ["TH"] }
            if nid.contains("burma") { return ["MM"] }
            if nid.contains("philippines") { return ["PH"] }
            if nid == "usa_pacific" { return ["PG", "GU", "MP", "AU", "FM", "PW", "SB", "US"] }
            if idTokens.contains("usa") { return ["US"] }
            if nid.contains("australia") { return ["AU", "NZ", "PG"] }
            // v38.9.6：日占中国境内已由下方 isGeoChinaDomain 硬锁走 .modernChina，此处剔除 "CN" 防止日本本土/南洋/太平洋岛屿误借中国地名。
            if nid.contains("japan") || nid.contains("tokugawa") || isSengokuJapan || cul == "japanese" { return ["JP", "KR", "KP", "TW"] }
            if nid.contains("korea") || nid.contains("joseon") || nid.contains("silla") || nid.contains("goryeo") || cul == "korean" { return ["KR", "KP"] }
            if nid.contains("mongol") || nid.contains("uyghur") || nid.contains("xiongnu") || nid.contains("xianbei") { return ["MN", "CN"] }
            if nid.contains("india") { return ["IN", "PK", "BD", "LK"] }
            if nid.contains("prc") || nid.contains("roc") || nid.contains("china") || nid.contains("manchu")
                || nid.contains("northeast") || nid.contains("yanan") || nid.contains("cpc")
                || nid.contains("sichuan") || nid.contains("shanxi") || nid.contains("guangxi")
                || nid.contains("xinjiang") || nid.contains("yunnan") || nid.contains("tibet")
                || nid.contains("ma_clique") || nid.contains("qing") || nid.contains("ming")
                || nid.contains("dashun") || nid.contains("daxi") || nid.contains("zheng")
                || nid.contains("nra") || nid.contains("zhilu") || nid.contains("fengtian")
                || cul == "chinese" {
                return ["CN", "TW", "HK", "MO"]
            }
            return []
        }

        enum DomainBucket: Equatable {
            case ancientChina
            case modernChina
            case japanAncient
            case japanModern
            case korea
            case globalStrict(Set<String>)
        }

        func domainForProvince(ri: Int) -> DomainBucket {
            let g = provGeo[ri]
            let own = owners.indices.contains(ri) ? owners[ri] : -1
            let nISOs = nationISOs(forNationIndex: own)

            // 1. 地理日本列岛硬锁：任何落在日本列岛的州 100% 只取日本地名！
            if scenario.region == .japanDetail || isSengokuJapan || isGeoJapanArchipelago(g.lon, g.lat) {
                return (isSengokuJapan || scenario.year < 1868) ? .japanAncient : .japanModern
            }
            // 2. 地理朝鲜半岛硬锁：无论属日本帝国或朝鲜王朝，半岛内只取朝鲜/韩国真实地名
            if isGeoKoreanPeninsula(g.lon, g.lat) && (scenario.region == .china || scenario.region == .eastAsiaJapan || scenario.region == .huaxia) {
                return .korea
            }
            // 3. 台湾岛硬锁：只取中国台湾真地名
            if isGeoTaiwan(g.lon, g.lat) {
                return isAncientChina ? .ancientChina : .modernChina
            }
            // 4. 中国政权或中国本土疆域硬锁（含东北、满洲、热河、日占华北/江南/旅大等）
            let isChineseOwner = nISOs.contains("CN") && !nISOs.contains("JP") && !nISOs.contains("MN") && !nISOs.contains("RU")
            let isJapanOccupiedChina = nISOs.contains("JP") && isGeoChinaDomain(g.lon, g.lat)
            if isAncientChina && (isChineseOwner || isGeoChinaDomain(g.lon, g.lat)) {
                return .ancientChina
            }
            if isChineseOwner || isJapanOccupiedChina {
                return .modernChina
            }
            // 5. 其他国家按其严格 ISO 白名单约束
            return .globalStrict(nISOs)
        }

        let provDomains: [DomainBucket] = regions.indices.map { domainForProvince(ri: $0) }
        var localAdmin = [String](repeating: "", count: regions.count)
        if let adminUnitIds, let adminNames, let cellProvinces, adminUnitIds.count == cellProvinces.count {
            var votes = [[UInt16: Int]](repeating: [:], count: regions.count)
            for (cell, province) in cellProvinces.enumerated() where regions.indices.contains(province) {
                let unit = adminUnitIds[cell]
                if unit > 0 && Int(unit) <= adminNames.count { votes[province][unit, default: 0] += 1 }
            }
            var winners = [(province: Int, support: Int)]()
            for province in regions.indices where finalNames[province].isEmpty {
                let domain = provDomains[province]
                guard domain != .ancientChina, domain != .japanAncient, !isSengokuJapan,
                      let winner = votes[province].max(by: { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }) else { continue }
                let label = NamingCatalog.sanitizeMapCityName(eraCity(adminNames[Int(winner.key) - 1]))
                guard !label.isEmpty, !label.contains("地区"), !label.contains(where: { $0.isASCII && ($0.isLetter || $0.isNumber) }) else { continue }
                localAdmin[province] = label
                winners.append((province, winner.value))
            }
            winners.sort { $0.support == $1.support ? $0.province < $1.province : $0.support > $1.support }
            for (province, _) in winners where claimName(localAdmin[province]) { finalNames[province] = localAdmin[province] }
        }

        let maxGlobalDeg: Double = {
            switch scenario.region {
            case .japanDetail: return 1.85
            case .huaxia, .europe: return 3.4
            case .china, .eastAsiaJapan, .mediterranean: return 5.2
            case .world, .custom: return 8.0
            }
        }()

        // 预建按 ISO 分桶的洁净全球城市库，预解析时代城名/清洗名/得分加权，消除内层数千万次哈希/字符串清洗/log10/hypot！
        struct PreparedCity {
            let iso: String
            let sanitized: String
            let lon: Double
            let lat: Double
            let bonus: Double
        }

        var globalByISO = [String: [PreparedCity]]()
        var allCleanGlobal = [PreparedCity]()
        allCleanGlobal.reserveCapacity(globalCities.count)
        for c in globalCities {
            guard !c.n.isEmpty else { continue }
            let iso = c.iso.uppercased()
            if iso.isEmpty || iso == "XX" || iso == "-99" { continue }
            let popBoost = max(0.0, log10(max(1000.0, c.pop)) - 3.0) * 0.045
            let capBoost = c.cap > 0 ? 0.10 : 0.0
            let resolved = eraCity(c.n)
            let pc = PreparedCity(
                iso: iso,
                sanitized: NamingCatalog.sanitizeMapCityName(resolved),
                lon: c.lon,
                lat: c.lat,
                bonus: min(0.24, popBoost + capBoost)
            )
            guard !pc.sanitized.isEmpty else { continue }
            allCleanGlobal.append(pc)
            globalByISO[iso, default: []].append(pc)
        }

        // 5. 分域最近对匹配（严格按每个州自身的 DomainBucket 匹配，零跨国污染！）
        func assignClosestPairsCurated(
            _ list: [(name: String, lon: Double, lat: Double)],
            maxDeg: Double,
            predicate: (DomainBucket) -> Bool
        ) {
            let prepared = list.map { (resolved: eraCity($0.name), lon: $0.lon, lat: $0.lat) }
            for _ in 0..<2 {
                var pairs = [(ri: Int, name: String, dist: Double)]()
                for ri in regions.indices where finalNames[ri].isEmpty && predicate(provDomains[ri]) {
                    let g = provGeo[ri]
                    let invCos = 1.0 / max(0.25, cos(min(89.0, abs(g.lat) + maxDeg) * Double.pi / 180.0))
                    var bestName = ""
                    var bestDist = maxDeg
                    var maxLonDiff = bestDist * invCos + 0.5
                    for item in prepared {
                        let dLat = abs(g.lat - item.lat)
                        if dLat >= bestDist { continue }
                        if abs(g.lon - item.lon) >= maxLonDiff { continue }
                        guard !usedNames.contains(item.resolved) else { continue }
                        let d = geoDist(g.lon, g.lat, item.lon, item.lat)
                        if d < bestDist {
                            bestDist = d
                            bestName = item.resolved
                            maxLonDiff = bestDist * invCos + 0.5
                        }
                    }
                    if !bestName.isEmpty {
                        pairs.append((ri, bestName, bestDist))
                    }
                }
                if pairs.isEmpty { break }
                pairs.sort { a, b in a.dist != b.dist ? a.dist < b.dist : a.ri < b.ri }
                var assigned = 0
                for p in pairs where finalNames[p.ri].isEmpty {
                    if claimName(p.name) {
                        finalNames[p.ri] = p.name
                        assigned += 1
                    }
                }
                if assigned == 0 { break }
            }
        }

        func allowedISOsForBucket(_ bucket: DomainBucket) -> Set<String> {
            switch bucket {
            case .ancientChina, .modernChina: return ["CN", "TW", "HK", "MO"]
            case .japanAncient, .japanModern: return ["JP"]
            case .korea: return ["KR", "KP"]
            case .globalStrict(let set): return set
            }
        }

        func assignClosestPairsGlobalStrict(maxDeg: Double) {
            for _ in 0..<3 {
                var pairs = [(ri: Int, name: String, score: Double)]()
                for ri in regions.indices where finalNames[ri].isEmpty {
                    let bucket = provDomains[ri]
                    if bucket == .ancientChina || bucket == .japanAncient { continue }
                    let g = provGeo[ri]
                    let allowed = allowedISOsForBucket(bucket)
                    var bestName = ""
                    var bestScore = Double.infinity

                    func consider(_ candidates: [PreparedCity], radius: Double) {
                        let invCos = 1.0 / max(0.25, cos(min(89.0, abs(g.lat) + radius) * Double.pi / 180.0))
                        let lonBound = radius * invCos + 0.5
                        for c in candidates {
                            let dLat = abs(g.lat - c.lat)
                            if dLat > radius { continue }
                            if abs(g.lon - c.lon) > lonBound { continue }
                            if dLat - 0.24 >= bestScore { continue }
                            let d = geoDist(g.lon, g.lat, c.lon, c.lat)
                            guard d <= radius else { continue }
                            let score = d - c.bonus
                            guard score < bestScore else { continue }
                            guard !usedNames.contains(c.sanitized) else { continue }
                            bestScore = score
                            bestName = c.sanitized
                        }
                    }

                    if !allowed.isEmpty {
                        for iso in allowed.sorted() {
                            if let arr = globalByISO[iso] {
                                consider(arr, radius: maxDeg)
                            }
                        }
                    } else {
                        // 仅当未指定国家 ISO 时（如纯泛洲国家）允许严格地理半径内匹配，绝不跨洲盲抓
                        consider(allCleanGlobal, radius: min(maxDeg, 3.6))
                    }

                    if !bestName.isEmpty {
                        pairs.append((ri, bestName, bestScore))
                    }
                }
                if pairs.isEmpty { break }
                pairs.sort { a, b in a.score != b.score ? a.score < b.score : a.ri < b.ri }
                var assigned = 0
                for p in pairs where finalNames[p.ri].isEmpty {
                    if claimName(p.name) {
                        finalNames[p.ri] = p.name
                        assigned += 1
                    }
                }
                if assigned == 0 { break }
            }
        }

        // 第一轮：各专域精选名城最近对匹配
        var periodSites = ancientChinaCities
        if isAncientChina {
            for entry in modernChinaCities {
                guard let lineage = EraCityNameResolver.lineage(for: entry.name),
                      let era = lineage.spans.first(where: { $0.fromYear <= eraYear && eraYear <= $0.toYear }) else { continue }
                periodSites.append((era.name, entry.lon, entry.lat))
            }
        }
        assignClosestPairsCurated(periodSites, maxDeg: 3.8) { $0 == .ancientChina }
        assignClosestPairsCurated(modernChinaCities, maxDeg: 3.2) { $0 == .modernChina }
        assignClosestPairsCurated(sengokuJapanCities, maxDeg: 2.2) { $0 == .japanAncient }
        // 第二轮：严格 ISO 分桶的全球真实城市库匹配（日本只匹配 JP、中国只匹配 CN/TW/HK/MO、朝鲜只匹配 KR/KP）
        assignClosestPairsGlobalStrict(maxDeg: maxGlobalDeg)
        assignClosestPairsCurated(modernChinaCities, maxDeg: 3.5) { $0 == .modernChina }
        // 第三轮：扩半径二次精选与同 ISO 兜底（仍严格锁定域边界，零跨国！）
        assignClosestPairsCurated(periodSites, maxDeg: 5.0) { $0 == .ancientChina }
        assignClosestPairsCurated(sengokuJapanCities, maxDeg: 3.5) { $0 == .japanAncient }
        assignClosestPairsGlobalStrict(maxDeg: min(6, maxGlobalDeg * 1.3))

        for index in regions.indices where finalNames[index].isEmpty {
            let geo = provGeo[index]
            let domain = provDomains[index]
            let allowed = allowedISOsForBucket(domain)
            var nearby: [(name: String, distance: Double)] = []
            if domain == .ancientChina || domain == .japanAncient {
                let curated = domain == .ancientChina ? periodSites : sengokuJapanCities
                nearby = curated.map { (eraCity($0.name), geoDist(geo.lon, geo.lat, $0.lon, $0.lat)) }
            } else {
                let candidates = allowed.isEmpty ? allCleanGlobal : allowed.sorted().flatMap { globalByISO[$0] ?? [] }
                nearby = candidates.map { ($0.sanitized, geoDist(geo.lon, geo.lat, $0.lon, $0.lat)) }
            }
            let radius = min(6, maxGlobalDeg * 1.5)
            nearby.removeAll { $0.distance > radius || $0.name.isEmpty }
            if case .globalStrict = domain, nearby.isEmpty {
                for city in allCleanGlobal where abs(city.lat - geo.lat) <= 2.25 {
                    let distance = geoDist(geo.lon, geo.lat, city.lon, city.lat)
                    if distance <= 2.25 { nearby.append((city.sanitized, distance)) }
                }
            }
            nearby.sort { $0.distance != $1.distance ? $0.distance < $1.distance : $0.name < $1.name }
            if let hit = nearby.first(where: { claimName($0.name) }) {
                finalNames[index] = hit.name
                continue
            }
            var local = [localAdmin[index]] + nearby.prefix(8).map(\.name)
            if domain == .ancientChina && nearby.count < 8 {
                var watersheds = [(name: String, distance: Double)]()
                for river in HistoricalGeography.realRivers {
                    var closest = Double.infinity
                    for point in river.points where abs(point.lat - geo.lat) <= radius {
                        closest = min(closest, geoDist(geo.lon, geo.lat, point.lon, point.lat))
                    }
                    if closest <= radius { watersheds.append((river.name, closest)) }
                }
                watersheds.sort { $0.distance != $1.distance ? $0.distance < $1.distance : $0.name < $1.name }
                local.append(contentsOf: watersheds.map(\.name))
            }
            var neighbors = [(index: Int, distance: Double)]()
            for other in regions.indices where provDomains[other] == domain && !finalNames[other].isEmpty && !finalNames[other].contains("·") {
                let distance = geoDist(geo.lon, geo.lat, provGeo[other].lon, provGeo[other].lat)
                neighbors.append((other, distance))
            }
            neighbors.sort { $0.distance != $1.distance ? $0.distance < $1.distance : $0.index < $1.index }
            for neighbor in neighbors where neighbor.distance <= radius {
                local.append(finalNames[neighbor.index])
                if local.count >= 20 { break }
            }
            var seen = Set<String>()
            let distinct = local.filter { !$0.isEmpty && seen.insert($0).inserted }
            if let name = distinct.first(where: claimName) { finalNames[index] = name; continue }
            pairs: for district in distinct {
                for locality in distinct where locality != district {
                    let name = district + "·" + locality
                    if claimName(name) { finalNames[index] = name; break pairs }
                }
            }
            if finalNames[index].isEmpty {
                let base = distinct.first ?? neighbors.first.map { finalNames[$0.index] } ?? scenario.title
                for neighbor in neighbors where finalNames[neighbor.index] != base {
                    let label = base + "·" + finalNames[neighbor.index]
                    if claimName(label) { finalNames[index] = label; break }
                }
            }
        }

        return finalNames
    }

    /// 兼容回退布局（用于无 `scenarios_gis.bin` 的玩家自绘历史剧本或单测）：按加权锚点归属国家并调用零假名地名引擎。
    public static func buildLayout(
        scenario: HistoricalScenario,
        regions: [Regions.Region],
        width: Double,
        height: Double
    ) -> (seeds: [Int], owners: [Int], provinceNames: [String]) {
        guard !regions.isEmpty, !scenario.nations.isEmpty else { return ([], [], []) }
        let nationCount = min(scenario.nations.count, regions.count)
        let activeSpecs = Array(scenario.nations.prefix(nationCount))

        var seeds = [Int](repeating: 0, count: nationCount)
        var usedSeeds = Set<Int>()
        var capitalCoords = [(Double, Double)]()
        capitalCoords.reserveCapacity(nationCount)

        for (ni, spec) in activeSpecs.enumerated() {
            let projected = HistoricalBasemaps.project(lon: spec.capitalLon, lat: spec.capitalLat, region: scenario.region, width: width, height: height)
            capitalCoords.append(projected)
            var bestIdx = -1
            var bestDistSq = Double.infinity
            for (ri, reg) in regions.enumerated() where !usedSeeds.contains(ri) {
                let dx = reg.center.0 - projected.0
                let dy = reg.center.1 - projected.1
                let d2 = dx * dx + dy * dy
                if d2 < bestDistSq {
                    bestDistSq = d2
                    bestIdx = ri
                }
            }
            if bestIdx < 0 {
                bestIdx = regions.indices.first(where: { !usedSeeds.contains($0) }) ?? 0
            }
            seeds[ni] = bestIdx
            usedSeeds.insert(bestIdx)
        }

        struct ProjectedAnchor {
            let nationIndex: Int
            let x: Double
            let y: Double
            let invWeightSq: Double
        }
        var allAnchors = [ProjectedAnchor]()
        allAnchors.reserveCapacity(nationCount * 8)
        for (ni, spec) in activeSpecs.enumerated() {
            let cap = capitalCoords[ni]
            let capWeight = 1.25
            allAnchors.append(ProjectedAnchor(nationIndex: ni, x: cap.0, y: cap.1, invWeightSq: 1.0 / (capWeight * capWeight)))
            for a in spec.anchors {
                let pt = HistoricalBasemaps.project(lon: a.lon, lat: a.lat, region: scenario.region, width: width, height: height)
                let w = max(0.2, a.weight)
                allAnchors.append(ProjectedAnchor(nationIndex: ni, x: pt.0, y: pt.1, invWeightSq: 1.0 / (w * w)))
            }
        }

        var seedToNation = [Int: Int]()
        for (ni, s) in seeds.enumerated() { seedToNation[s] = ni }

        var owners = [Int](repeating: 0, count: regions.count)
        for (ri, reg) in regions.enumerated() {
            if let ni = seedToNation[ri] {
                owners[ri] = ni
                continue
            }
            var bestNation = 0
            var bestScore = Double.infinity
            for anchor in allAnchors {
                let dx = reg.center.0 - anchor.x
                let dy = reg.center.1 - anchor.y
                let score = (dx * dx + dy * dy) * anchor.invWeightSq
                if score < bestScore {
                    bestScore = score
                    bestNation = anchor.nationIndex
                }
            }
            owners[ri] = bestNation
        }
        for (ni, s) in seeds.enumerated() { owners[s] = ni }

        let finalNames = assignProvinceNames(scenario: scenario, regions: regions, owners: owners, seeds: seeds, width: width, height: height)
        return (seeds, owners, finalNames)
    }

    // MARK: - 2. 整局历史设定覆写（纯净纪年、真实人口工业密度、国名政体、历史名臣名将注入、开局同盟与战事）

    /// 将历史剧本的真实设定覆写到新建的 `run` 中：
    /// 不提前采样回放第 0 帧；调用 `HistoricalRoster.apply` 注入真实名将内阁世家与舰队；重写开篇史册消除任何通用旧名。
    public static func applyOverrides(
        run r: JS,
        scenario: HistoricalScenario,
        provinceNames: [String],
        popDensities: [UInt8]? = nil,
        engine: DeclarationEngine? = nil,
        travel: CreationGeography.Graph? = nil
    ) {
        // 初始化 regimes 容器而不提前触发 ReplayEngine.capture（彻底根治回放第 0 帧错国 bug！）
        if r.regimes.isNull {
            let o = JS.object()
            o.nations = JS.object()
            o.month = JS(-1)
            r.regimes = o
        }
        r.regimes.enabled = JS(true)
        r.regimes.replay = .null

        // 若尚未初始化 offices47 骨架，预先准备以便 HistoricalRoster.apply 写入真实内阁与元帅
        if r.offices47.isNull {
            let books = JS.object()
            for n in r.world.nations.asArray {
                let b = JS.object()
                b.assignments = .array()
                b.reviewYear = JS(-1)
                books[n.id.asString] = b
            }
            let off = JS.object()
            off.version = JS(1)
            off.rule = JS("original-government-office-v1")
            off.revision = JS(0)
            off.wars = JS(1)
            off.nations = books
            r.offices47 = off
        }

        // 1. 世界标题、纯净历史时间时钟（calendar.era 置空，绝不把地图名塞进左上角时钟）、历史时代与叛乱模式
        if !r.world.isNull && !r.world.custom.isNull {
            r.world.custom.name = JS(scenario.title)
        }
        let yearOffset = scenario.year - 1
        let cal = JS.object()
        cal.era = JS("")
        cal.offset = JS(yearOffset)
        if let sm = scenario.startMonth, (1...12).contains(sm) {
            cal.startMonth = JS(sm)
            r.regimes.startMonth = JS(sm)
            let rawDay = scenario.startDay ?? 1
            let maxD = DiplomacyCalendar.monthLength(max(1, scenario.year), sm)
            let sd = max(1, min(maxD, rawDay))
            cal.startDay = JS(sd)
            r.regimes.startDay = JS(sd)
            if !r.life.isNull {
                if !r.life.startDate.isNull {
                    r.life.startDate.month = JS(sm)
                    r.life.startDate.day = JS(sd)
                }
                if !r.life.currentDate.isNull {
                    r.life.currentDate.month = JS(sm)
                    r.life.currentDate.day = JS(sd)
                }
            }
            if !r.world.isNull && !r.world.date.isNull {
                r.world.date.month = JS(sm)
                r.world.date.day = JS(sd)
            }
        } else if let sd = scenario.startDay, (1...31).contains(sd) {
            cal.startDay = JS(sd)
            r.regimes.startDay = JS(sd)
        }
        r.regimes.calendar = cal
        r.regimes.era = JS("")
        r.regimes.yearOffset = JS(yearOffset)
        r.regimes.historicalScenarioId = JS(scenario.id)
        r.regimes.historicalEra = JS(scenario.eraOverride ?? HistoricalEra.from(year: scenario.year).rawValue)
        if r.regimes.world.isNull { r.regimes.world = JS.object() }
        let rebelMode = scenario.rebelMode ?? "historical"
        r.regimes.world.rebelMode = JS(rebelMode)
        if rebelMode == "off" {
            r.regimes.world.rebel = JS(0)
        }
        r.regimes.namesVaried = JS(true)
        r.regimes.distinctColors = JS(true)
        r.regimes.faithReady = JS(true)
        if r.regimes.faith.isNull { r.regimes.faith = JS.object() }
        if r.regimes.style.isNull { r.regimes.style = JS.object() }

        // 2. 覆写全部州郡与城池的真实历史地名 + 真实 GIS 人口/工业密度缩放
        let provinces = r.world.provinces.asArray
        let cities = r.world.cities.asArray
        var cityByProvince = [String: JS]()
        for c in cities {
            if let pid = c.provinceId.optionalString { cityByProvince[pid] = c }
        }
        var statecraftByPid = [String: JS]()
        if !r.world.statecraft.isNull && !r.world.statecraft.provinces.isNull {
            for sp in r.world.statecraft.provinces.asArray {
                if let pid = sp.provinceId.optionalString { statecraftByPid[pid] = sp }
            }
        }
        // v18.0.0 记录开局各州初始归属国家，供傀儡建国（如东北沦陷后建立伪满洲国）在原国已被完全吞并时仍能精准划地！
        let initProvOwners = JS.object()
        for p in provinces {
            if let pid = p.id.optionalString, let ctrl = p.controller.optionalString, !ctrl.isEmpty {
                initProvOwners[pid] = JS(ctrl)
            }
        }
        r.regimes.initialProvOwner = initProvOwners

        // v38.7.8 记录各国可选政府首脑与人口缩放倍率（nil 时完全保持原值）
        var popScaleByNid = [String: Double]()
        let hogBook = JS.object()
        for (ni, n) in r.world.nations.asArray.enumerated() where ni < scenario.nations.count {
            let nid = n.id.asString
            let spec = scenario.nations[ni]
            if let ps = spec.historicalPopScale, ps.isFinite {
                popScaleByNid[nid] = max(0.4, min(2.5, ps))
            }
            if let hog = spec.headOfGovernment, !hog.isEmpty {
                let row = JS.object()
                row.name = JS(hog)
                row.title = JS(spec.headOfGovernmentTitle ?? "政府首脑")
                hogBook[nid] = row
            }
        }
        if hogBook.objectCount > 0 { r.regimes.historicalHeadOfGov = hogBook }

        for (i, p) in provinces.enumerated() {
            let pid = p.id.asString
            if i < provinceNames.count {
                let pname = provinceNames[i]
                if !pname.isEmpty {
                    p.name = JS(pname)
                    let city: JS? = (i < cities.count && cities[i].provinceId.optionalString == p.id.optionalString)
                        ? cities[i]
                        : cityByProvince[pid]
                    if let city {
                        city.name = JS(pname)
                        let cid = city.id.asString
                        let civCity = r.civilization.cities[cid]
                        if !civCity.isNull {
                            civCity.name.value = JS(pname)
                            civCity.name.custom = JS(pname)
                        }
                    }
                }
            }
            if let densities = popDensities, i < densities.count {
                let d = Double(max(10, Int(densities[i])))
                let popScale = p.controller.optionalString.flatMap { popScaleByNid[$0] } ?? 1.0
                let factor = (0.22 + pow(d / 128.0, 1.35) * 1.15) * popScale
                var maxCap = 60_000.0
                if !r.finance.isNull && !r.finance.provinces.isNull && !r.finance.provinces[pid].isNull {
                    let oldMax = max(5000.0, r.finance.provinces[pid].maxPopulation.optionalNumber ?? 40_000.0)
                    maxCap = max(4000.0, (oldMax * factor).rounded())
                    r.finance.provinces[pid].maxPopulation = JS(maxCap)
                }
                if let sp = statecraftByPid[pid] {
                    let oldPop = max(3000.0, sp.population.optionalNumber ?? 25_000.0)
                    let scaledPop = min(maxCap, max(2500.0, (oldPop * factor).rounded()))
                    sp.population = JS(scaledPop)
                    sp.grain = JS((scaledPop * 20.0).rounded())
                    if !r.governmentOpening.isNull && !r.governmentOpening.population.isNull {
                        r.governmentOpening.population[pid] = JS(scaledPop)
                    }
                }
            }
        }

        // 3. 逐国覆写国名、配色、文化、宗教、政体细分与基础领袖
        let nations = r.world.nations.asArray
        let validCultures = Set(NativeCreation.cultureIds)

        for (i, n) in nations.enumerated() where i < scenario.nations.count {
            let spec = scenario.nations[i]
            let nid = n.id.asString

            let resolvedStyle = Regimes.styles.first(where: { $0.id == spec.style && Regimes.styleProfiles[$0.id] != nil })
                ?? Regimes.styles.first(where: { $0.id == spec.style })
                ?? Regimes.styles.first(where: { $0.base == spec.polity })
                ?? Regimes.styles[0]
            let validPolity = resolvedStyle.base
            let validCulture = validCultures.contains(spec.culture) ? spec.culture : "chinese"
            let validReligion = Regimes.creeds[spec.religion] != nil ? spec.religion : "confucian"

            n.name = JS(spec.name)
            n.color = JS(spec.color)

            let civN = r.civilization.nations[nid]
            if !civN.isNull {
                let shortVal = spec.shortName.isEmpty ? spec.name : spec.shortName
                civN.name.value = JS(shortVal)
                civN.name.custom = JS(spec.name)
                civN.cultureId = JS(validCulture)
                civN.religionId = JS(validReligion)
                civN.polity = JS(validPolity)
            }
            if !r.upperCombat.isNull && !r.upperCombat.nations[nid].isNull {
                r.upperCombat.nations[nid].polity = JS(validPolity)
            }

            let book = Regimes.book(r, nid)
            book.style = JS(resolvedStyle.id)
            book.history = .array([JS(validPolity)])
            book.empires = JS(validPolity == "Empire" ? 1 : 0)
            book.parties = .null
            r.regimes.style[nid] = JS(resolvedStyle.id)

            // v9.0.0：按历史时代与国情预置真实开局国策与法案（二战/一战/冷战采用 HOI4 经济/征兵/贸易/治理法案与国家专项国策）
            let scEra = HistoricalEra(rawValue: scenario.eraOverride ?? "") ?? HistoricalEra.from(year: scenario.year)
            if Regimes.isModernEra(scEra) {
                let openingLaws = Self.openingModernLaws(scenarioId: scenario.id, spec: spec, era: scEra)
                book.reforms = .array(openingLaws.map { JS($0) })
            }

            for p in provinces where p.controller.optionalString == nid {
                let pid = p.id.asString
                r.regimes.faith[pid] = JS(validReligion)
                if !r.sovereignty.isNull && !r.sovereignty.provinces[pid].isNull {
                    r.sovereignty.provinces[pid].mapCultureId = JS(validCulture)
                }
                if let city = cityByProvince[pid] {
                    let civCity = r.civilization.cities[city.id.asString]
                    if !civCity.isNull { civCity.cultureId = JS(validCulture) }
                }
            }

            if !r.nobility.isNull && !r.nobility.families.isNull {
                for (fkey, fam) in r.nobility.families.objectEntries where fam.nationId.optionalString == nid {
                    fam.religionId = JS(validReligion)
                    let kfam = r.kin.families[fkey]
                    if !kfam.isNull {
                        kfam.cultureName = JS(validCulture)
                        for m in People.ids(kfam.memberIds) {
                            if let person = People.person(r, m) {
                                person.cultureName = JS(validCulture)
                                person.religionId = JS(validReligion)
                            }
                        }
                    }
                }
            }

            applyRulerOverride(
                run: r,
                nationId: nid,
                spec: spec,
                scenario: scenario,
                culture: validCulture,
                religion: validReligion,
                polity: validPolity
            )
        }

        // 4. 同步开局军团番号与初始水师母港名
        var provinceNameById = [String: String]()
        for p in provinces { provinceNameById[p.id.asString] = p.name.asString }
        for army in r.world.armies.asArray where army.troops.asNumber > 0 && army.status.asString != "destroyed" {
            let aid = army.id.asString
            let homeId = r.tactics.forces[aid].homeId.optionalString ?? army.provinceId.asString
            if let pname = provinceNameById[homeId], !pname.isEmpty {
                let unitKey = r.units[aid].optionalString ?? "Infantry"
                let unitName = UnitKinds.byKey[unitKey]?.name ?? UnitKinds.name(unitKey)
                army.name = JS("\(pname)\(unitName)")
            }
        }
        if !r.navy.isNull && !r.navy.fleets.isNull && !r.harbors.isNull && !r.harbors.sites.isNull {
            var harborProvById = [String: String]()
            for site in r.harbors.sites.asArray {
                if let sid = site.id.optionalString, let pid = site.provinceId.optionalString {
                    harborProvById[sid] = pid
                }
            }
            let fleetModernEra = Regimes.isModernEra(HistoricalEra(rawValue: scenario.eraOverride ?? "") ?? HistoricalEra.from(year: scenario.year))
            for fl in r.navy.fleets.asArray {
                if let dockId = fl.dockId.optionalString,
                   let pid = harborProvById[dockId],
                   let pname = provinceNameById[pid], !pname.isEmpty {
                    fl.name = JS(fleetModernEra ? "\(pname)舰队" : "\(pname)港水师")
                }
            }
        }

        // 5. 注入史实名君年龄保护、历史顺位继承人、名将元帅/海军上将/内阁大臣、政党世家、时代科技、工业产能与主力舰队
        HistoricalRoster.apply(run: r, scenarioId: scenario.id)
        // v38.8.4：在名录覆写开局君主后回填 opening leaderId，供双轨首脑在换君/改朝后自动交接给动态内阁
        if !r.regimes.isNull, !r.regimes.historicalHeadOfGov.isNull {
            for (nid, row) in r.regimes.historicalHeadOfGov.objectEntries {
                let lid = r.people.nations[nid].leaderId
                if !lid.isNull { row.leaderId = lid }
            }
        }

        // 5.5 v10.0.0：按真实历史编制与战略要冲重部署开局常备军（彻底废除按省份数 2/3 在西伯利亚/荒原无脑爆兵的痼疾！）
        deployHistoricalStartingArmies(run: r, scenario: scenario, popDensities: popDensities, travel: travel)

        // 6. 覆写全部开篇史册条目与开局系统事件，确保彻底清除 Creation.base 遗留的随机旧国名与旧君主名
        rewriteOpeningChronicle(run: r, scenario: scenario)

        // 7. 兼容旧调用方（显式传入 engine 时即时缔结开局同盟与战事；NativeCreation 流程中由 applyDiplomacy 在建好 statics 后调用）
        if let engine {
            applyDiplomacy(run: r, scenario: scenario, engine: engine)
        }

        // 8. 写入世家开局关系，并确保回放箱保持清空等待开局最终首帧采集
        FamilyPolitics.seedOpeningRelations(r, seed: r.world.custom.seed.optionalString ?? scenario.id)
        r.regimes.replay = .null
    }

    /// v10.0.0：历史剧本真实开局兵力编制与前线战略部署器。
    /// - 数量依据 `HistoricalPowerSpec.startingArmies`（或由工业/科技/动员推导的真实编制），彻底告别苏联/广土大国按省份数在西伯利亚/青藏荒原狂刷几十支军的荒谬现象；
    /// - 部署点严格按战略价值排序：交战前线 > 非盟友边境 > 首都 > 稠密核心都会/港口，对低密度荒原（popDensity < 38）施加 −110 惩罚，确保精锐全部驻防关键战线与枢纽！
    private static func deployHistoricalStartingArmies(
        run r: JS,
        scenario: HistoricalScenario,
        popDensities: [UInt8]?,
        travel: CreationGeography.Graph?
    ) {
        let provinces = r.world.provinces.asArray
        let nations = r.world.nations.asArray
        guard !provinces.isEmpty, !nations.isEmpty else { return }

        var specIdByNationId = [String: String]()
        var nationIdBySpecId = [String: String]()
        var capitalNameByNationId = [String: String]()
        var armyScaleByNationId = [String: Double]()
        for (i, n) in nations.enumerated() where i < scenario.nations.count {
            let nid = n.id.asString
            let sid = scenario.nations[i].id
            specIdByNationId[nid] = sid
            nationIdBySpecId[sid] = nid
            capitalNameByNationId[nid] = scenario.nations[i].capitalName
            if let ascl = scenario.nations[i].historicalArmyScale, ascl.isFinite {
                armyScaleByNationId[nid] = max(0.5, min(2.0, ascl))
            }
        }

        var warEnemies = [String: Set<String>]()
        for w in scenario.openingWars {
            if let a = nationIdBySpecId[w.attackerId], let b = nationIdBySpecId[w.defenderId] {
                warEnemies[a, default: []].insert(b)
                warEnemies[b, default: []].insert(a)
            }
        }
        var openingAllies = [String: Set<String>]()
        for al in scenario.openingAlliances {
            let mids = al.memberIds.compactMap { nationIdBySpecId[$0] }
            for a in mids {
                for b in mids where a != b {
                    openingAllies[a, default: []].insert(b)
                }
            }
        }

        var provIndexById = [String: Int](minimumCapacity: provinces.count)
        var provById = [String: JS](minimumCapacity: provinces.count)
        var densityByPid = [String: Int](minimumCapacity: provinces.count)
        for (i, p) in provinces.enumerated() {
            let pid = p.id.asString
            provIndexById[pid] = i
            provById[pid] = p
            densityByPid[pid] = (popDensities != nil && i < (popDensities?.count ?? 0)) ? Int(popDensities![i]) : 85
        }
        var harborPids = Set<String>()
        if !r.harbors.isNull && !r.harbors.sites.isNull {
            for site in r.harbors.sites.asArray {
                if let pid = site.provinceId.optionalString { harborPids.insert(pid) }
            }
        }
        var capitalPidByNation = [String: String]()
        for c in r.world.cities.asArray {
            if c.isCapital.isTruthy, let nid = c.nationId.optionalString, let pid = c.provinceId.optionalString {
                capitalPidByNation[nid] = pid
            }
        }
        var cityNameByPid = [String: String]()
        for c in r.world.cities.asArray {
            if let pid = c.provinceId.optionalString, let nm = c.name.optionalString, !nm.isEmpty {
                cityNameByPid[pid] = nm
            }
        }
        var scByPid = [String: JS]()
        for sp in r.world.statecraft.provinces.asArray {
            if let pid = sp.provinceId.optionalString { scByPid[pid] = sp }
        }
        let sortedPops = r.world.statecraft.provinces.asArray.map(\.population.asNumber).sorted()
        let medPop: Double = {
            guard !sortedPops.isEmpty else { return 10_000 }
            let mid = sortedPops.count >> 1
            return sortedPops.count % 2 == 1 ? sortedPops[mid] : (sortedPops[mid - 1] + sortedPops[mid]) / 2
        }()

        // 保留既有 armyPositions 中已知的 provinceId -> travelCell 映射（当外部单测未传 travel 时仍可无缝复用）
        var knownCellByPid = [String: Int]()
        if !r.armyPositions.isNull && !r.armyPositions.records.isNull {
            for a in r.world.armies.asArray {
                let aid = a.id.asString
                let pid = a.provinceId.asString
                if knownCellByPid[pid] == nil, let node = r.armyPositions.records[aid].nodes[0].optionalNumber {
                    knownCellByPid[pid] = Int(node)
                }
            }
        }

        // 清空 OpeningGovernment 按领土 2/3 暴力铺开的旧军队与附属账本，重新按史实编制精准驻防
        r.world.armies = .array()
        r.units = .object()
        r.tactics.forces = .object()
        r.forceSpeed.armies = .object()
        r.combatPersonnel.armies = .object()
        r.armyAutonomy.armies = .object()
        r.upperCombat.armies = .object()
        if !r.armyPositions.isNull { r.armyPositions.records = .object() }

        let era = HistoricalEra.current(r)
        let seed = r.world.custom.seed.optionalString ?? scenario.id
        let tick = r.clock.tick.asInt
        var nextId = 1

        for n in nations {
            let nid = n.id.asString
            let owned = provinces.filter { $0.controller.optionalString == nid && $0.legalOwner.optionalString == nid }
            guard !owned.isEmpty else { continue }

            let hp = r.regimes.historicalPower.isNull ? JS.null : r.regimes.historicalPower[nid]
            let indIdx = hp.industryIndex.optionalNumber ?? 1.0
            let mpScale = hp.manpowerScale.optionalNumber ?? 1.0
            let techMil = Int(hp.techMil.optionalNumber ?? 3.0)
            let warSupport = hp.warSupport.optionalNumber ?? 60.0

            var targetArmies: Int
            if let explicit = hp.startingArmies.optionalNumber, explicit >= 1 {
                targetArmies = max(1, min(26, Int(explicit.rounded())))
            } else {
                let fallbackEst = 3.5 + indIdx * 4.5 + mpScale * 3.0 + Double(techMil) * 0.7
                let fallbackCap = max(3, min(28, Int(fallbackEst.rounded())))
                let maxCap = hp.maxArmies.optionalNumber.flatMap { $0.isFinite ? Int($0.rounded()) : nil } ?? fallbackCap
                let ratio = max(0.32, min(0.68, 0.44 + (warSupport - 55.0) / 220.0))
                let raw = max(1, Int((Double(maxCap) * ratio).rounded()))
                let ownedLimit = max(2, owned.count * 2)
                targetArmies = max(1, min(22, min(raw, ownedLimit)))
            }
            if let ascl = armyScaleByNationId[nid], abs(ascl - 1.0) > 0.01 {
                targetArmies = max(1, min(26, Int((Double(targetArmies) * ascl).rounded())))
            }
            // 袖珍小国（1–2 州）开局严格限制常备军数，杜绝单州小国叠出 4–5 支大军
            if owned.count == 1 {
                targetArmies = min(targetArmies, 2)
            } else if owned.count == 2 {
                targetArmies = min(targetArmies, 3)
            }

            let capPid = capitalPidByNation[nid] ?? owned.first(where: { $0.name.optionalString == capitalNameByNationId[nid] })?.id.asString ?? owned[0].id.asString
            let enemies = warEnemies[nid] ?? []
            let allies = openingAllies[nid] ?? []
            let culture = r.civilization.isNull ? "" : (r.civilization.nations[nid].cultureId.optionalString ?? "")
            let cavalry = Armies.stateTraits(r, nid).contains("CavalryTradition")
            let dTraits = Armies.damageTraits(r, nid)

            // 逐州战略权重评分：前线敌境 > 潜在敌对边境 > 首都 > 稠密工业核心/军港；低密度寒漠荒原重罚（禁止把兵撒进西伯利亚！）
            var scored = [(prov: JS, pid: String, score: Double, isWilderness: Bool)]()
            scored.reserveCapacity(owned.count)
            for p in owned {
                let pid = p.id.asString
                let dens = densityByPid[pid] ?? 85
                var sc = Double(dens) * 0.28
                let isCap = (pid == capPid)
                if isCap { sc += 82.0 }
                var bordersWar = false
                var bordersForeign = false
                for nb in p.neighbors.asArray {
                    guard let np = provById[nb.asString], let other = np.controller.optionalString, other != nid else { continue }
                    if enemies.contains(other) { bordersWar = true }
                    else if !allies.contains(other) { bordersForeign = true }
                }
                if bordersWar { sc += 145.0 }
                else if bordersForeign { sc += 56.0 }
                if harborPids.contains(pid) { sc += 22.0 }
                let isWild = (dens < 40 && !bordersWar && !isCap)
                if isWild { sc -= 120.0 }
                scored.append((p, pid, sc, isWild))
            }
            scored.sort { a, b in a.score != b.score ? a.score > b.score : a.pid < b.pid }

            // 过滤掉纯荒原备选（除非该国全部领土皆为荒原），允许在战略热点最多叠防 3 支主力军团
            let strategicPool = scored.filter { !$0.isWilderness }
            let pool = strategicPool.isEmpty ? scored : strategicPool
            var assignedCount = [String: Int]()
            var picks = [JS]()
            picks.reserveCapacity(targetArmies)
            var cursor = 0
            while picks.count < targetArmies {
                let cand = pool[cursor % pool.count]
                let used = assignedCount[cand.pid] ?? 0
                let maxStack = (cursor < pool.count) ? 1 : (cand.score >= 120 ? 3 : 2)
                if used < maxStack || cursor >= pool.count * 3 {
                    picks.append(cand.prov)
                    assignedCount[cand.pid] = used + 1
                }
                cursor += 1
                if cursor > targetArmies * 8 + pool.count * 4 { break }
            }

            for prov in picks {
                let pid = prov.id.asString
                let armyId = "force-\(nextId)"
                nextId += 1

                let pop = scByPid[pid]?.population.optionalNumber ?? medPop
                let baseStr = Muster.legionStrength(pop, median: medPop)
                let densityFactor = max(0.55, min(1.30, 0.72 + (pop / max(1.0, medPop)) * 0.28))
                let strMult = max(0.55, min(2.25, indIdx.squareRoot() * mpScale * (0.65 + 0.35 * densityFactor)))
                let saseboExpedition = specIdByNationId[nid] == "japan_1894" && cityNameByPid[pid] == "佐世保" && harborPids.contains(pid)
                let troops = saseboExpedition ? 3_600 : max(800, Int((Double(baseStr) * strMult / 100.0).rounded() * 100.0))

                let milLvl = WorldDepth.techLevel(r, nation: nid, branch: .military)
                let uk = UnitKinds.pickForEra(era, culture: culture, id: armyId, techMil: milLvl, industryIndex: indIdx)
                let uName = Regimes.unitName(r, nid, uk)
                Regimes.noteExtraUnit(r, army: armyId, uk)
                let branchInfo = Regimes.assignArmyBranchAndName(r, nation: nid, armyId: armyId, home: pid, unitKey: uk.key, unitName: uName, kind: "regular")
                let finalName = branchInfo.name.isEmpty ? ((cityNameByPid[pid] ?? prov.name.asString) + uName) : branchInfo.name

                let a = JS.object()
                a.id = JS(armyId); a.name = JS(finalName); a.nationId = JS(nid); a.provinceId = JS(pid); a.originId = JS(pid)
                a.troops = JS(troops); a.morale = JS(min(98.0, 76.0 + (warSupport - 50.0) * 0.30)); a.supplies = JS(100)
                a.status = JS("idle"); a.route = .array(); a.progress = JS(0)
                r.world.armies.push(a)
                r.units[armyId] = JS(uk.key)

                let force = JS.object()
                force.homeId = JS(pid); force.kind = JS("regular"); force.fullStrength = JS(troops)
                r.tactics.forces[armyId] = force

                let sp = JS.object()
                sp.nationAtInitialization = JS(nid); sp.initializedTick = JS(tick); sp.cavalryTradition = JS(cavalry)
                sp.base = JS(Armies.speed(seed: seed, armyId: armyId, nationId: nid, tick: tick, cavalry: cavalry))
                r.forceSpeed.armies[armyId] = sp

                let cp = JS.object()
                cp.nationAtInitialization = JS(nid); cp.initializedTick = JS(tick); cp.command = JS("central")
                cp.damageTraitsAtInitialization = .array(dTraits.map { JS($0) })
                cp.damageToArmy = JS(Native.fr((dTraits.contains("FieldCombatElite") ? Native.fr(1.5) : 1) * 40))
                cp.damageToProvince = JS(Native.fr((dTraits.contains("SiegeCapture") ? Native.fr(1.5) : 1) * 10))
                r.combatPersonnel.armies[armyId] = cp

                let dec = JS.object()
                dec.targetId = .null; dec.garrisonId = .null; dec.campaignId = .null; dec.decision = JS("waiting")
                dec.nextTick = JS(0); dec.issuedTick = .null; dec.reason = JS("等待自主军令评估。")
                r.armyAutonomy.armies[armyId] = dec

                let up = JS.object()
                up.base = JS(Native.fr(Native.fr(1) * 1.25)); up.initializedTick = JS(tick)
                r.upperCombat.armies[armyId] = up

                if travel == nil, !r.armyPositions.isNull, let cellId = knownCellByPid[pid] ?? knownCellByPid.values.first {
                    let tr = JS.object()
                    tr.version = JS(1); tr.armyId = JS(armyId); tr.origin = prov.center.clone()
                    tr.nodes = .array([JS(cellId)]); tr.leg = JS(0); tr.offset = JS(0); tr.crossed = JS(false); tr.status = JS("arrived")
                    r.armyPositions.records[armyId] = tr
                }
            }
        }
        r.tactics.nextArmyId = JS(nextId)
        if let travel, !r.armyPositions.isNull {
            let binding = r.armyPositions.binding.optionalString ?? ""
            r.armyPositions = CreationGeography.armyPositions(r, graph: travel, binding: binding)
        }
    }

    /// v9.0.0：为一战/二战/冷战剧本的真实国家预置开局 HOI4 级经济动员、征兵、贸易、治理体制与国家专属专项国策。
    private static func openingModernLaws(scenarioId: String, spec: HistoricalNationSpec, era: HistoricalEra) -> [String] {
        let sid = spec.id
        let is1939 = scenarioId == "ww2_europe_1939"
        let is1941 = scenarioId == "ww2_asia_1941"
        let is1936 = scenarioId == "ww2_eve_1936"
        let is1914 = scenarioId == "ww1_1914"
        let is1950 = scenarioId == "coldwar_1950"

        var laws = [String]()
        // 1. 经济动员法案
        if (is1939 && ["germany", "poland", "uk", "france"].contains(sid))
            || (is1941 && ["japan", "roc", "yanan", "manchukuo"].contains(sid))
            || (is1914 && ["germany", "austria_hungary", "france", "russia", "britain", "serbia", "belgium", "ottoman"].contains(sid)) {
            laws.append("econ_war")
        } else if (is1936 && ["germany", "ussr", "italy"].contains(sid))
            || ["ussr", "ussr_fe", "prc", "usa_pacific", "philippines", "uk_burma", "uk_malaya", "dutch_ei", "northeast"].contains(sid)
            || (scenarioId == "china_1931" && ["roc", "cpc", "japan", "northeast"].contains(sid))
            || (scenarioId == "china_1937" && ["roc", "cpc", "japan", "manchukuo", "shanxi", "guangxi", "sichuan"].contains(sid)) {
            laws.append("econ_partial")
        } else {
            laws.append("econ_civilian")
        }

        // 2. 现代征兵法案
        if ["germany", "ussr", "ussr_fe", "japan", "roc", "yanan", "cpc", "prc", "poland", "france", "austria_hungary", "russia", "serbia"].contains(sid) && !is1936 {
            laws.append("draft_extensive")
        } else if ["uk", "britain", "usa", "usa_pacific", "sweden", "switzerland", "ireland", "portugal"].contains(sid) && !is1914 {
            laws.append(is1939 || is1941 ? "draft_limited" : "draft_volunteer")
        } else {
            laws.append("draft_limited")
        }

        // 3. 贸易路线
        if ["germany", "ussr", "ussr_fe", "japan", "italy", "prc", "warsaw_east", "manchukuo"].contains(sid) {
            laws.append("trade_autarky")
        } else if ["uk", "britain", "usa", "usa_pacific", "netherlands", "dutch_ei", "uk_malaya", "sweden", "switzerland", "belgium"].contains(sid) {
            laws.append("trade_free")
        } else {
            laws.append("trade_export")
        }

        // 4. 国家治理体制
        if spec.style == "communist" || spec.style == "socialist" {
            laws.append("gov_planned")
        } else if ["nazi", "fascist", "dictatorship", "junta", "warlord", "regency"].contains(spec.style) || sid == "japan" {
            laws.append("gov_wartime_ctrl")
        } else {
            laws.append("gov_const_parl")
        }

        // 5. 国家专属 HOI4 专项国策
        switch sid {
        case "germany":
            laws.append("focus_four_year")
            if !is1914 { laws.append("focus_blitz_armored") }
        case "ussr", "ussr_fe":
            laws.append("focus_five_year")
            if is1950 { laws.append("focus_atomic_proj") }
        case "uk", "britain":
            if !is1914 { laws.append("focus_radar_airdef") }
            laws.append("focus_carrier_fleet")
        case "usa", "usa_pacific":
            laws.append("focus_lend_lease")
            laws.append("focus_carrier_fleet")
            if is1950 { laws.append("focus_atomic_proj") }
        case "japan":
            laws.append("focus_carrier_fleet")
            laws.append("focus_four_year")
        case "roc", "yanan", "cpc", "prc":
            laws.append("focus_people_war")
            if is1950 { laws.append("focus_five_year") }
        case "france":
            laws.append("focus_radar_airdef")
        case "finland", "switzerland", "greece", "poland", "yugoslavia":
            laws.append("focus_people_war")
        default:
            break
        }
        return laws
    }

    /// 缔结历史剧本的开局同盟、宗属与开局战事，并初始化 v8.0.0 历史路线/事件链/军事学说与实装将领。
    public static func applyDiplomacy(
        run r: JS,
        scenario: HistoricalScenario,
        engine: DeclarationEngine?,
        route: String = "historical"
    ) {
        let nations = r.world.nations.asArray
        var specIdToNationId = [String: String]()
        for (i, n) in nations.enumerated() where i < scenario.nations.count {
            specIdToNationId[scenario.nations[i].id] = n.id.asString
        }
        HistoricalEvents.initScenario(r, scenario: scenario, route: route, specIdToNationId: specIdToNationId)
        // v38.5.2 修复：必须在 `HistoricalEvents.initScenario` 写入 `specIdToNationId` 映射之后构筑开局定向历史防线，
        // 此前放在 `applyOverrides` 中因 `historicalSpecToNation` 尚为空导致马奇诺 Lv.9 / 齐格菲 Lv.6 被静默跳过！
        if scenario.id == "ww2_europe_1939" || scenario.id == "ww2_eve_1936" {
            if let fr = specIdToNationId["france"], let de = specIdToNationId["germany"] {
                let maginotLvl = scenario.id == "ww2_europe_1939" ? 9 : 6
                HistoricalEvents.fortifyBorderFacing(
                    r,
                    nationId: fr,
                    facingNationId: de,
                    cityHints: ["斯特拉斯堡", "科尔马", "贝尔福"],
                    level: maginotLvl
                )
                if scenario.id == "ww2_europe_1939" {
                    HistoricalEvents.fortifyBorderFacing(
                        r,
                        nationId: de,
                        facingNationId: fr,
                        cityHints: ["萨尔布吕肯", "弗赖堡", "卡尔斯鲁厄"],
                        level: 6
                    )
                }
            }
        }
        applyOpeningAlliances(run: r, scenario: scenario, specIdToNationId: specIdToNationId, locked: route != "sandbox")
        applyOpeningVassals(run: r, scenario: scenario, specIdToNationId: specIdToNationId)
        applyOpeningWars(run: r, scenario: scenario, specIdToNationId: specIdToNationId, engine: engine ?? Session.engine)
        HistoricalDiplomacy.applyOpeningLinks(r, scenario: scenario)
        applyOpeningUnitedFronts(run: r, scenario: scenario, specIdToNationId: specIdToNationId)
        deployOpeningStrategicGarrisons(run: r, scenario: scenario, specIdToNationId: specIdToNationId)
        MilitaryDoctrines.assignHistoricalCommanders(r)
    }

    /// v17.4.0 剧本开局关键战区战略先遣部署（#077）：
    /// 彻底解决淞沪无兵在上海、沈阳/华沙/莫斯科开局唱空城计等历史沉浸硬伤；
    /// 若该国开局已有足够师团编制（≥15）或目标州已有友军，则原地重编或从后方抽调一军前置，绝不突破史实常备编制上限。
    private static func deployOpeningStrategicGarrisons(
        run r: JS,
        scenario: HistoricalScenario,
        specIdToNationId: [String: String]
    ) {
        func deploy(_ specId: String, cityHint: String, troops: Int, name: String) {
            guard let nid = specIdToNationId[specId], Vassals.alive(r, nid) else { return }
            let existing = r.world.armies.asArray.filter {
                $0.nationId.optionalString == nid && $0.status.asString != "destroyed" && $0.troops.asNumber > 0
            }
            // 若该国已达到精锐师团编制上限（≥15），优先在目标州就地命名或抽调后方一军前置，严格遵守 OOB 编制上限
            if let targetProv = HistoricalEvents.locateProvinceByHint(r, nationId: nid, cityHint: cityHint) {
                let targetPid = targetProv.id.asString
                if let here = existing.first(where: { $0.provinceId.optionalString == targetPid }) {
                    here.name = JS(name)
                    if here.troops.asNumber < Double(troops) { here.troops = JS(troops) }
                    return
                }
                if existing.count >= 15, let donor = existing.last {
                    let aid = donor.id.asString
                    donor.provinceId = JS(targetPid)
                    donor.name = JS(name)
                    if donor.troops.asNumber < Double(troops) { donor.troops = JS(troops) }
                    if let cell = Armies.homeCells[targetPid], !r.armyPositions.isNull && !r.armyPositions.records.isNull {
                        let t = JS.object()
                        t.version = JS(1); t.armyId = JS(aid); t.origin = targetProv.center.clone(); t.nodes = .array([JS(cell)])
                        t.leg = JS(0); t.offset = JS(0); t.crossed = JS(false); t.status = JS("arrived")
                        r.armyPositions.records[aid] = t
                        Vassals.bump(r.armyPositions)
                    }
                    if !r.armyAutonomy.isNull && !r.armyAutonomy.armies[aid].isNull {
                        r.armyAutonomy.armies[aid].targetId = JS(targetPid)
                    }
                    return
                }
            }
            _ = HistoricalEvents.deployHistoricalArmyAtCity(r, nationId: nid, cityHint: cityHint, troops: troops, customName: name)
        }
        switch scenario.id {
        case "china_1937":
            // 正面与地方抗日部队真实部署
            deploy("roc", cityHint: "北平/天津/保定", troops: 28000, name: "第二十九军")
            deploy("roc", cityHint: "上海/苏州", troops: 26000, name: "第八十七·八十八德械师")
            deploy("roc", cityHint: "南京/镇江", troops: 26000, name: "中央教导总队")
            deploy("roc", cityHint: "武汉/长沙", troops: 24000, name: "武汉驻军")
            deploy("roc", cityHint: "徐州/郑州", troops: 22000, name: "津浦线守军")
            deploy("roc", cityHint: "广州/汕头", troops: 18000, name: "粤军主力")
            deploy("cpc", cityHint: "延安/绥德", troops: 18000, name: "陕北红军主力")
            deploy("cpc", cityHint: "延安/榆林", troops: 15000, name: "陕北红军留守部队")
            deploy("shanxi", cityHint: "太原/大同", troops: 22000, name: "晋绥军主力")
            deploy("shandong", cityHint: "济南/青岛", troops: 18000, name: "第三集团军")
            deploy("guangxi", cityHint: "桂林/梧州", troops: 20000, name: "桂军主力")
            deploy("sichuan", cityHint: "重庆/成都", troops: 20000, name: "川军主力")
            deploy("yunnan", cityHint: "昆明/大理", troops: 16000, name: "滇军主力")
            // 日军陆海多路实景编制 + 三支前沿两栖舰队（上海/青岛/华南）
            deploy("japan", cityHint: "唐山/山海关/旅大", troops: 36000, name: "日军华北驻屯部队")
            deploy("japan", cityHint: "旅大/汉城", troops: 30000, name: "关东军机动兵团")
            deploy("japan", cityHint: "台北/高雄", troops: 24000, name: "台湾驻军")
            deploy("japan", cityHint: "佐世保/福冈/大阪", troops: 28000, name: "九州驻军")
            deploy("manchukuo", cityHint: "长春/沈阳", troops: 18000, name: "伪满治安军")
            if let jp = specIdToNationId["japan"] {
                HistoricalEvents.stageNavalTaskForce(r, nationId: jp, cityHint: "上海", ships: 14, fleetName: "帝国海军第三舰队")
                HistoricalEvents.stageNavalTaskForce(r, nationId: jp, cityHint: "青岛", ships: 12, fleetName: "青岛近海舰队")
                HistoricalEvents.stageNavalTaskForce(r, nationId: jp, cityHint: "广州", ships: 10, fleetName: "华南近海舰队")
            }
        case "china_1931":
            deploy("roc", cityHint: "上海/苏州", troops: 18000, name: "驻沪第十九路军")
            deploy("roc", cityHint: "武汉/南京", troops: 20000, name: "中央教导总队")
            deploy("northeast", cityHint: "沈阳/长春/锦州", troops: 14000, name: "东北边防军关外留守旅")
            deploy("cpc", cityHint: "瑞金/赣州", troops: 14000, name: "中央红军第一方面军")
            deploy("japan", cityHint: "大连/旅大/平壤/京城/汉城", troops: 34000, name: "日本关东军先遣突击师团")
            if let jp = specIdToNationId["japan"] {
                HistoricalEvents.stageNavalTaskForce(r, nationId: jp, cityHint: "上海", ships: 12, fleetName: "帝国海军第三舰队")
                HistoricalEvents.stageNavalTaskForce(r, nationId: jp, cityHint: "大连/旅大", ships: 10, fleetName: "联合舰队旅顺分遣队")
            }
        case "ww2_eve_1936":
            deploy("germany", cityHint: "柏林/科隆", troops: 28000, name: "国防军第一装甲师")
            deploy("france", cityHint: "巴黎/斯特拉斯堡", troops: 24000, name: "莱茵边防集群")
            deploy("ussr", cityHint: "莫斯科/基辅", troops: 30000, name: "红军基辅特别军区")
            deploy("uk", cityHint: "伦敦/曼彻斯特", troops: 18000, name: "英国远征军")
            if let uk = specIdToNationId["uk"] {
                HistoricalEvents.stageNavalTaskForce(r, nationId: uk, cityHint: "伦敦", ships: 14, fleetName: "皇家海军本土舰队")
            }
        case "ww2_europe_1939":
            deploy("germany", cityHint: "柏林/柯尼斯堡/布雷斯劳", troops: 34000, name: "古德里安第十九装甲军")
            deploy("germany", cityHint: "布雷斯劳/慕尼黑", troops: 30000, name: "南方集团军群")
            deploy("france", cityHint: "梅斯/斯特拉斯堡/巴黎", troops: 26000, name: "马奇诺防线第一集团军")
            deploy("poland", cityHint: "华沙/克拉科夫", troops: 22000, name: "波兰波兹南集群")
            deploy("ussr", cityHint: "明斯克/基辅/莫斯科", troops: 34000, name: "红军西部方面军")
            deploy("uk", cityHint: "伦敦/爱丁堡", troops: 20000, name: "英国远征军主力")
            if let uk = specIdToNationId["uk"] {
                HistoricalEvents.stageNavalTaskForce(r, nationId: uk, cityHint: "伦敦", ships: 16, fleetName: "皇家海军本土舰队")
            }
        case "ww2_asia_1941":
            deploy("roc", cityHint: "重庆/长沙/武汉", troops: 28000, name: "第九战区长沙守备军")
            deploy("cpc", cityHint: "延安/太原", troops: 20000, name: "八路军敌后野战纵队")
            deploy("japan", cityHint: "上海/广州/台北", troops: 32000, name: "日军中国派遣军主力")
            deploy("japan", cityHint: "台北/西贡/海口", troops: 26000, name: "日本南方军先遣集团")
            if let jp = specIdToNationId["japan"] {
                HistoricalEvents.stageNavalTaskForce(r, nationId: jp, cityHint: "新加坡", ships: 16, fleetName: "联合舰队第一航空舰队")
                HistoricalEvents.stageNavalTaskForce(r, nationId: jp, cityHint: "马尼拉", ships: 12, fleetName: "南遣舰队主力")
            }
            if let us = specIdToNationId["usa_pacific"] {
                HistoricalEvents.stageNavalTaskForce(r, nationId: us, cityHint: "马尼拉", ships: 16, fleetName: "美国太平洋舰队")
            }
        case "liberation_1946":
            deploy("cpc_1946", cityHint: "哈尔滨/齐齐哈尔/佳木斯", troops: 28000, name: "东北民主联军")
            deploy("cpc_1946", cityHint: "延安/太原/石家庄", troops: 24000, name: "晋冀鲁豫野战军")
            deploy("cpc_1946", cityHint: "临沂/济南/徐州", troops: 24000, name: "华东野战军")
            deploy("roc_1946", cityHint: "南京/徐州/上海", troops: 30000, name: "整编第七十四师兵团")
            deploy("roc_1946", cityHint: "沈阳/锦州/北平", troops: 28000, name: "东北保安司令部主力")
            deploy("roc_1946", cityHint: "西安/郑州", troops: 24000, name: "西安绥靖公署兵团")
        case "ww1_1914":
            deploy("germany", cityHint: "科隆/柏林", troops: 34000, name: "德意志第一集团军")
            deploy("germany", cityHint: "柯尼斯堡/布雷斯劳", troops: 26000, name: "兴登堡第八集团军")
            deploy("france", cityHint: "巴黎/里昂/梅斯", troops: 30000, name: "霞飞法国第五集团军")
            deploy("russia", cityHint: "华沙/莫斯科/圣彼得堡", troops: 34000, name: "俄军西北方面军")
            deploy("austria", cityHint: "维也纳/布达佩斯", troops: 26000, name: "奥匈加利西亚集群")
            if let uk = specIdToNationId["uk"] {
                HistoricalEvents.stageNavalTaskForce(r, nationId: uk, cityHint: "伦敦", ships: 16, fleetName: "皇家海军大舰队")
            }
            if let de = specIdToNationId["germany"] {
                HistoricalEvents.stageNavalTaskForce(r, nationId: de, cityHint: "汉堡", ships: 12, fleetName: "德意志公海舰队")
            }
        case "jiawu_1894":
            deploy("qing_1894", cityHint: "天津/沈阳/平壤", troops: 24000, name: "清军毅军与淮军主力")
            deploy("qing_1894", cityHint: "威海/旅顺", troops: 18000, name: "北洋旅威守备军")
            deploy("japan_1894", cityHint: "釜山/汉城/广岛", troops: 28000, name: "日本第一军")
            deploy("japan_1894", cityHint: "广岛/佐世保", troops: 22000, name: "日本第二军")
            if let qing = specIdToNationId["qing_1894"] {
                HistoricalEvents.stageNavalTaskForce(r, nationId: qing, cityHint: "威海", ships: 10, fleetName: "大清北洋水师")
            }
            if let jp = specIdToNationId["japan_1894"] {
                HistoricalEvents.stageNavalTaskForce(r, nationId: jp, cityHint: "威海", ships: 14, fleetName: "日本联合舰队")
            }
        case "opium_1840":
            deploy("qing_1840", cityHint: "广州/虎门/南京", troops: 22000, name: "两广绿营水陆守军")
            deploy("uk_1840", cityHint: "香港/广州/加尔各答", troops: 18000, name: "大英东方远征军")
            if let uk = specIdToNationId["uk_1840"] {
                HistoricalEvents.stageNavalTaskForce(r, nationId: uk, cityHint: "广州", ships: 14, fleetName: "皇家海军东方舰队")
            }
        case "sanguo_208":
            deploy("caowei", cityHint: "许昌/襄阳/南郡", troops: 32000, name: "曹魏虎豹骑南征军")
            deploy("sunwu", cityHint: "建业/柴桑/江夏", troops: 22000, name: "周瑜江东大都督水军")
            deploy("liubei", cityHint: "江夏/樊口/新野", troops: 18000, name: "刘备荆州精锐")
            if let wu = specIdToNationId["sunwu"] {
                HistoricalEvents.stageNavalTaskForce(r, nationId: wu, cityHint: "建业", ships: 10, fleetName: "江东艨艟水师")
            }
        case "tang_755":
            deploy("tang", cityHint: "灵武/灵州/长安", troops: 26000, name: "朔方军")
            deploy("anlushan", cityHint: "范阳/幽州/渔阳", troops: 34000, name: "范阳军")
        case "zhanguo_260bce":
            deploy("qin", cityHint: "咸阳/长安/上党", troops: 34000, name: "王龁上党秦军")
            deploy("zhao", cityHint: "邯郸/上党/太原", troops: 30000, name: "廉颇赵国边骑军")
            deploy("chu", cityHint: "寿春/郢都/荆州", troops: 24000, name: "楚国申息之师")
        case "sengoku_1560":
            deploy("oda", cityHint: "清洲/名古屋", troops: 14000, name: "织田信长马廻众")
            deploy("imagawa", cityHint: "骏府/静冈/滨松", troops: 22000, name: "今川义元上洛大军")
            deploy("takeda", cityHint: "甲府", troops: 18000, name: "武田赤备骑马队")
            deploy("uesugi", cityHint: "春日山/新潟", troops: 18000, name: "越后毘沙门天军")
        case "song_jin_1142":
            deploy("song", cityHint: "临安/杭州/襄阳", troops: 26000, name: "南宋岳家军·荆襄劲旅")
            deploy("jin", cityHint: "开封/中都/北京", troops: 30000, name: "金国铁浮屠拐子马")
        case "napoleon_1812":
            deploy("france", cityHint: "华沙/柯尼斯堡/维尔纽斯", troops: 36000, name: "法兰西大军团近卫军")
            deploy("russia", cityHint: "莫斯科/斯摩棱斯克", troops: 32000, name: "俄罗斯西部第一集团军")
            if let uk = specIdToNationId["britain"] {
                HistoricalEvents.stageNavalTaskForce(r, nationId: uk, cityHint: "伦敦", ships: 14, fleetName: "皇家海军海峡舰队")
            }
        case "coldwar_1950":
            deploy("usa", cityHint: "华盛顿/纽约", troops: 30000, name: "美军战略远征集团")
            deploy("ussr", cityHint: "莫斯科/柏林", troops: 34000, name: "苏军驻德近卫坦克集群")
            deploy("prc", cityHint: "北京/沈阳", troops: 32000, name: "中国人民解放军东北边防集群")
        case "rome_218bce":
            deploy("rome", cityHint: "罗马/那不勒斯", troops: 28000, name: "罗马执政官主力军团")
            deploy("carthage", cityHint: "迦太基/巴塞罗那/瓦伦西亚", troops: 26000, name: "汉尼拔远征战象军")
        case "crusades_1187":
            deploy("ayyubid", cityHint: "大马士革/开罗", troops: 28000, name: "萨拉丁马穆鲁克精锐")
            deploy("jerusalem", cityHint: "耶路撒冷", troops: 18000, name: "圣殿医院骑士团")
        case "ming_qing_1644":
            deploy("qing_1644", cityHint: "沈阳/山海关", troops: 32000, name: "满洲八旗铁骑")
            deploy("dashun_1644", cityHint: "北京/西安", troops: 28000, name: "大顺闯王老营军")
            deploy("nanming_1644", cityHint: "南京/扬州", troops: 22000, name: "南明江北四镇兵团")
        case "europe_1870":
            deploy("prussia_1870", cityHint: "柏林/科隆", troops: 32000, name: "毛奇普鲁士第二军团")
            deploy("france_1870", cityHint: "巴黎/梅斯/斯特拉斯堡", troops: 28000, name: "法兰西莱茵军团")
        case "chunqiu_632bce":
            deploy("jin_632", cityHint: "绛城/晋阳", troops: 22000, name: "晋国三军")
            deploy("chu_632", cityHint: "郢都/襄阳", troops: 22000, name: "楚国中军")
        case "hanwu_133bce":
            deploy("han_133", cityHint: "长安/西安/洛阳", troops: 32000, name: "韩安国马邑诸军")
            deploy("xiongnu_133", cityHint: "乌兰巴托/呼和浩特", troops: 28000, name: "单于控弦控骑主力")
        case "wudai_936":
            deploy("liao_936", cityHint: "沈阳/赤峰/北京", troops: 26000, name: "契丹皮室铁骑")
            deploy("later_jin_936", cityHint: "晋阳/太原/汴州", troops: 22000, name: "河东牙军")
        case "beifa_1927":
            deploy("nra_1927", cityHint: "广州/武汉/南昌", troops: 26000, name: "国民革命军第四军铁军")
            deploy("fengtian_1927", cityHint: "北京/沈阳/天津", troops: 28000, name: "安国军奉系主力")
        case "cuban_1962":
            deploy("usa_1962", cityHint: "华盛顿/迈阿密", troops: 30000, name: "美军大西洋战备集群")
            deploy("ussr_1962", cityHint: "莫斯科", troops: 32000, name: "苏军战略近卫集群")
        default:
            break
        }
    }

    private static func applyOpeningUnitedFronts(
        run r: JS,
        scenario: HistoricalScenario,
        specIdToNationId: [String: String]
    ) {
        switch scenario.id {
        case "china_1937":
            guard let leader = specIdToNationId["roc"], let agg = specIdToNationId["japan"] else { return }
            let members = ["roc", "cpc", "shanxi", "shandong", "guangxi", "sichuan", "yunnan", "ma_clique"]
                .compactMap { specIdToNationId[$0] }
            _ = UnitedFront.form(r, id: "uf_china_1937", name: "本局抗日协作", leaderId: leader, aggressorId: agg, memberIds: members, silent: true,
                                 coordinateOnly: (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624)
        case "ww2_asia_1941":
            guard let leader = specIdToNationId["roc"], let agg = specIdToNationId["japan"] else { return }
            let members = ["roc", "cpc"].compactMap { specIdToNationId[$0] }
            _ = UnitedFront.form(r, id: "uf_china_1941", name: "中华抗日统一战线", leaderId: leader, aggressorId: agg, memberIds: members, silent: true)
        default:
            break
        }
    }

    private static func applyOpeningVassals(
        run r: JS,
        scenario: HistoricalScenario,
        specIdToNationId: [String: String]
    ) {
        guard let list = scenario.openingVassals, !list.isEmpty else { return }
        if r.vassals.isNull {
            let v = JS.object()
            v.version = JS(1); v.revision = JS(0); v.enabled = JS(true)
            v.originTime = r.life.gameTime.clone(); v.originTick = r.clock.tick.clone()
            v.records = .array()
            r.vassals = v
        }
        let now = JS(Native.fr(r.life.gameTime.asNumber))
        for spec in list {
            guard let lordId = specIdToNationId[spec.overlordId],
                  let vassalId = specIdToNationId[spec.vassalId],
                  lordId != vassalId,
                  Vassals.overlord(r, vassalId) == nil else { continue }
            let rec = JS.object()
            rec.overlordId = JS(lordId)
            rec.vassalId = JS(vassalId)
            rec.tributeRate = JS(max(0.05, min(0.35, spec.tributeRate)))
            rec.time = now.clone()
            rec.tick = r.clock.tick.clone()
            rec.updateDay = JS(1)
            // v39.0.4：记录傀儡/附庸国开局核心宣称州集合（供 v39.0.2 零飞地解析器使用：如伪满仅保留东北热河，进关攻城自动移交日本！）
            if !r.regimes.isNull {
                if r.regimes.vassalClaims.isNull { r.regimes.vassalClaims = JS.object() }
                let ownPids = r.world.provinces.asArray
                    .filter { $0.controller.optionalString == vassalId }
                    .map { JS($0.id.asString) }
                if !ownPids.isEmpty { r.regimes.vassalClaims[vassalId] = .array(ownPids) }
            }
            rec.endedTick = .null
            rec.endReason = .null
            r.vassals.records.push(rec)
            Vassals.bump(r.vassals)
            DiplomacyDeep.adjustOpinionMod(r, lordId, vassalId, delta: 25)
        }
    }

    /// 在全部历史覆写与 `HistoricalRoster.apply` 完成后，统一重写开篇登基史册与开局事件，彻底消除随机旧名。
    private static func rewriteOpeningChronicle(run r: JS, scenario: HistoricalScenario) {
        let nations = r.world.nations.asArray
        var nationNameById = [String: String]()
        var specByNationId = [String: HistoricalNationSpec]()
        for (i, n) in nations.enumerated() {
            let nid = n.id.asString
            nationNameById[nid] = n.name.asString
            if i < scenario.nations.count { specByNationId[nid] = scenario.nations[i] }
        }

        if !r.chronicle.isNull && !r.chronicle.entries.isNull {
            for entry in r.chronicle.entries.asArray where entry.kind.optionalString == "accession" {
                guard let nid = entry.nationIds.asArray.first?.optionalString,
                      let nationName = nationNameById[nid] else { continue }
                let spec = specByNationId[nid]
                var rulerName = spec?.rulerName ?? ""
                var rulerTitle = spec?.rulerTitle ?? ""
                var rulerId = "ruler-\(nid)-1"
                var regnal = ""
                if !r.chronicle.leaders[nid].isNull && r.chronicle.leaders[nid].length > 0 {
                    let lead = r.chronicle.leaders[nid][0]
                    if let lid = lead.id.optionalString, !lid.isEmpty { rulerId = lid }
                    if let nm = lead.name.optionalString, !nm.isEmpty { rulerName = nm }
                    if let rg = lead.regnalName.optionalString, !rg.isEmpty { regnal = rg }
                }
                let civRuler = r.civilization.rulers[rulerId]
                if !civRuler.isNull {
                    if let t = civRuler.titleAtAccession.optionalString, !t.isEmpty { rulerTitle = t }
                    if rulerName.isEmpty, let nm = civRuler.name.optionalString { rulerName = nm }
                    if regnal.isEmpty, let g = civRuler.given.optionalString { regnal = g }
                }
                if !rulerName.isEmpty {
                    let titlePrefix = rulerTitle.isEmpty ? "" : rulerTitle
                    entry.text = JS("\(nationName)开篇：\(titlePrefix)\(rulerName)主政（\(scenario.yearDisplayText)）")
                    entry.reason = JS("历史剧本「\(scenario.title)」开局设定：按真实历史疆界、政体与史实人物开局推演。")
                    for p in entry.people.asArray {
                        p.name = JS(rulerName)
                        if !regnal.isEmpty { p.regnalName = JS(regnal) }
                    }
                }
            }
        }

        // 清理 Creation.base / OpeningGovernment / CreationForces 留下的旧随机名开局事件，写入干净的历史开篇纪事
        if !r.world.isNull && !r.world.events.isNull {
            let e = JS.object()
            e.id = JS(1)
            e.day = JS(0)
            e.kind = JS("system")
            e.text = JS("历史剧本「\(scenario.title)」开局（\(scenario.yearDisplayText)）")
            e.reason = JS(scenario.description)
            r.world.events = .array([e])
            r.world.nextEventId = JS(2)
        }
    }

    private static func splitRulerName(_ fullName: String, culture: String) -> (given: String, house: String) {
        let trimmed = fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ("无名", "") }
        if trimmed.contains("·") {
            let parts = trimmed.split(separator: "·", omittingEmptySubsequences: true).map(String.init)
            if parts.count >= 2 {
                if ["hungarian", "mongol", "turkic", "tibetan"].contains(culture) {
                    return (parts.dropFirst().joined(separator: "·"), parts[0])
                }
                return (parts.dropLast().joined(separator: "·"), parts.last ?? "")
            }
        }
        if culture == "japanese" {
            if trimmed.contains("天皇") { return (trimmed, "") }
            let longClans = ["长宗我部", "宇喜多", "小早川"]
            for c in longClans where trimmed.hasPrefix(c) && trimmed.count > c.count {
                return (String(trimmed.dropFirst(c.count)), c)
            }
            if trimmed.count >= 3 {
                return (String(trimmed.dropFirst(2)), String(trimmed.prefix(2)))
            }
        }
        if culture == "chinese" || culture == "korean" || culture == "vietnamese" {
            let compoundSurnames = ["司马", "公孙", "诸葛", "欧阳", "上官", "夏侯", "慕容", "宇文", "独孤", "拓跋", "耶律", "完颜", "爱新觉罗"]
            for s in compoundSurnames where trimmed.hasPrefix(s) && trimmed.count > s.count {
                return (String(trimmed.dropFirst(s.count)), s)
            }
            if trimmed.count >= 2 && trimmed.count <= 4 && !trimmed.hasSuffix("王") && !trimmed.hasSuffix("帝") {
                return (String(trimmed.dropFirst(1)), String(trimmed.prefix(1)))
            }
        }
        return (trimmed, "")
    }

    private static func applyRulerOverride(
        run r: JS,
        nationId nid: String,
        spec: HistoricalNationSpec,
        scenario: HistoricalScenario,
        culture: String,
        religion: String,
        polity: String
    ) {
        let parsed = splitRulerName(spec.rulerName, culture: culture)
        let given = parsed.given
        let house = parsed.house
        let isFemale = spec.rulerTitle.contains("女王") || spec.rulerTitle.contains("女皇") || spec.rulerTitle.contains("太后")
        let gender = isFemale ? 1 : 0

        let mil = Double(max(1, min(100, spec.rulerMilitary)))
        let adm = Double(max(1, min(100, spec.rulerAdmin)))
        let dip = Double(max(1, min(100, spec.rulerDiplo)))
        let cha = Double(max(1, min(100, spec.rulerCharisma)))
        let traitJS = JS.array(spec.rulerTraits.map { JS($0) })

        // A. chronicle.leaders[nid][0]
        var rulerId = "ruler-\(nid)-1"
        if !r.chronicle.isNull && !r.chronicle.leaders[nid].isNull && r.chronicle.leaders[nid].length > 0 {
            let lead = r.chronicle.leaders[nid][0]
            if let existingId = lead.id.optionalString, !existingId.isEmpty { rulerId = existingId }
            lead.name = JS(spec.rulerName)
            lead.family = JS(house)
            lead.regnalName = JS(given)
        }

        // B. civilization.rulers[rulerId]
        let civRuler = r.civilization.rulers[rulerId]
        if !civRuler.isNull {
            civRuler.name = JS(spec.rulerName)
            civRuler.given = JS(given)
            civRuler.house = JS(house)
            civRuler.regnalName = JS(given)
            civRuler.cultureId = JS(culture)
            civRuler.religionId = JS(religion)
            civRuler.polityAtAccession = JS(polity)
            civRuler.titleAtAccession = JS(spec.rulerTitle)
            civRuler.gender = JS(gender)
        }

        // C. people.persons[leaderPersonId] & kin.persons[leaderPersonId]
        let leaderPidNum = r.people.nations[nid].leaderId.optionalNumber
        if let pidNum = leaderPidNum {
            let pidKey = String(Int(pidNum))
            let court = r.people.persons[pidKey]
            if !court.isNull {
                court.name = JS(spec.rulerName)
                court.family = JS(house)
                if court.base.isNull { court.base = JS.object() }
                court.base.military = JS(mil)
                court.base.administrative = JS(adm)
                court.base.diplomatic = JS(dip)
                court.base.charisma = JS(cha)
                court.traits = traitJS.clone()
            }
            let kinPerson = r.kin.persons[pidKey]
            if !kinPerson.isNull {
                kinPerson.firstName = JS(given)
                kinPerson.lastName = JS(house)
                kinPerson.cultureName = JS(culture)
                kinPerson.religionId = JS(religion)
                kinPerson.gender = JS(gender)
                if kinPerson.base.isNull { kinPerson.base = JS.object() }
                kinPerson.base.military = JS(mil)
                kinPerson.base.administrative = JS(adm)
                kinPerson.base.diplomatic = JS(dip)
                kinPerson.base.charisma = JS(cha)
                kinPerson.traits = traitJS.clone()
                if case .object = kinPerson.identity.storage {
                    kinPerson.identity.name = JS(spec.rulerName)
                    kinPerson.identity.given = JS(given)
                    kinPerson.identity.house = JS(house)
                    kinPerson.identity.cultureId = JS(culture)
                    kinPerson.identity.gender = JS(gender)
                } else {
                    let ident = JS.object()
                    ident.name = JS(spec.rulerName)
                    ident.given = JS(given)
                    ident.house = JS(house)
                    ident.cultureId = JS(culture)
                    ident.gender = JS(gender)
                    kinPerson.identity = ident
                }
                if !kinPerson.roles.isNull {
                    for role in kinPerson.roles.asArray where role.nativeKind.optionalString == "leader" {
                        role.title = JS(spec.rulerTitle)
                    }
                }
                // 同步统治家族姓氏
                let fid = kinPerson.familyId.asInt
                if fid > 0, !house.isEmpty {
                    let fam = r.kin.families[String(fid)]
                    if !fam.isNull {
                        fam.surname = JS(house)
                        fam.cultureName = JS(culture)
                    }
                }
            }
        }

        // D. 更新开篇史册条目为真实历史开篇描述
        if !r.chronicle.isNull && !r.chronicle.entries.isNull {
            for entry in r.chronicle.entries.asArray where entry.kind.optionalString == "accession" {
                let matchesRuler = entry.people.isArray && entry.people.asArray.contains { $0.id.optionalString == rulerId }
                let matchesNation = entry.nationIds.isArray && entry.nationIds.asArray.contains { $0.optionalString == nid }
                if matchesRuler || matchesNation {
                    entry.text = JS("\(spec.name)开篇：\(spec.rulerTitle)\(spec.rulerName)主政（\(scenario.yearDisplayText) · \(scenario.eraName)）")
                    entry.reason = JS("历史剧本「\(scenario.title)」开局设定：按真实历史年代、政体与人物开局推演。")
                    for p in entry.people.asArray where p.id.optionalString == rulerId {
                        p.name = JS(spec.rulerName)
                        p.regnalName = JS(given)
                    }
                    break
                }
            }
        }
    }

    private static func applyOpeningAlliances(
        run r: JS,
        scenario: HistoricalScenario,
        specIdToNationId: [String: String],
        locked: Bool = true
    ) {
        guard !scenario.openingAlliances.isEmpty else { return }
        if r.alliances.isNull {
            let a = JS.object()
            a.version = JS(1); a.revision = JS(0); a.nextId = JS(1); a.enabled = JS(true)
            a.originTime = r.life.gameTime.clone(); a.originTick = r.clock.tick.clone()
            a.records = .array(); a.lastAction = .object()
            r.alliances = a
        }
        let now = JS(Native.fr(r.life.gameTime.asNumber))
        var alreadyAllied = Set<String>()

        for al in scenario.openingAlliances {
            var members = [String]()
            for mid in al.memberIds {
                if let nid = specIdToNationId[mid], !alreadyAllied.contains(nid), !members.contains(nid) {
                    members.append(nid)
                }
            }
            guard members.count >= 2 else { continue }
            for m in members { alreadyAllied.insert(m) }

            let nextId = r.alliances.nextId.asNumber
            r.alliances.nextId = JS(nextId + 1)
            let rec = JS.object()
            rec.id = JS(nextId)
            rec.name = JS(al.name)
            rec.founders = .array(members.prefix(2).map { JS($0) })
            rec.members = .array(members.map { JS($0) })
            rec.startedTime = now.clone()
            rec.joinedTime = JS(-100)
            rec.startedTick = r.clock.tick.clone()
            rec.endedTick = .null
            rec.unbreakable = JS(locked)
            r.alliances.records.push(rec)
            for m in members { r.alliances.lastAction[m] = now.clone() }
            Vassals.bump(r.alliances)

            // 提升盟友双边好感度
            for i in 0..<members.count {
                for j in (i + 1)..<members.count {
                    DiplomacyDeep.adjustOpinionMod(r, members[i], members[j], delta: 35)
                }
            }
            let namesText = members.map { Vassals.name(r, $0) }.joined(separator: "、")
            _ = People.announce(
                r,
                kind: "diplomacy",
                text: "\(al.name)结盟",
                reason: "开局同盟成员有\(namesText)。各国参战时间见外交纪事。",
                nations: members,
                province: nil
            )
        }
    }

    private static func applyOpeningWars(
        run r: JS,
        scenario: HistoricalScenario,
        specIdToNationId: [String: String],
        engine: DeclarationEngine?
    ) {
        guard !scenario.openingWars.isEmpty else { return }
        var openedAny = false
        // 开局战事表只登记已参战的双方。通牒、保证条约和外援不能替未参战的缔约方宣战。
        let explicitPairs = HistoricalDiplomacy.explicitOpeningPairs(r, scenario: scenario)

        for war in scenario.openingWars {
            guard let aNid = specIdToNationId[war.attackerId],
                  let dNid = specIdToNationId[war.defenderId],
                  aNid != dNid else { continue }

            // 已处于交战状态时不重复注册。
            if Wars.relation(r, aNid, dNid)?.status.asString == "war" {
                continue
            }
            DiplomacyDeep.adjustOpinionMod(r, aNid, dNid, delta: -45)
            if explicitPairs {
                if Wars.relation(r, aNid, dNid) == nil {
                    let rel = JS.object()
                    rel.a = JS(aNid); rel.b = JS(dNid); rel.status = JS("peace"); rel.sinceDay = r.world.day.clone()
                    r.world.statecraft.relations.push(rel)
                }
                if registerHistoricalWarDirectly(r, attacker: aNid, defender: dNid,
                                                casusBelli: war.casusBelli, scenario: scenario, callAllies: false) {
                    openedAny = true
                }
                continue
            }

            if let engine, DiplomacyBridge.declareWar(r, aNid, dNid, engine: engine) == nil {
                openedAny = true
                let an = Vassals.name(r, aNid), bn = Vassals.name(r, dNid)
                _ = People.recordHistory(
                    r,
                    kind: "diplomacy",
                    text: "\(war.casusBelli)：\(an)与\(bn)开战",
                    reason: "历史剧本「\(scenario.title)」开局既定战事（\(scenario.yearDisplayText)）。",
                    nations: [aNid, dNid],
                    province: nil
                )
                continue
            }

            // 跨洋或未直接接壤的历史交战国（如 1939 德英、1941 日美菲/日英缅）：直接按引擎规范登记完整战争与阵营
            if registerHistoricalWarDirectly(r, attacker: aNid, defender: dNid, casusBelli: war.casusBelli, scenario: scenario) {
                openedAny = true
            }
        }

        if openedAny {
            War26.reconcileForces(r, [])
            if Naval.sea != nil {
                Naval.reconcileLandOwners(r)
            }
            DiplomacyBridge.reconcile(r)
        }
    }

    @discardableResult
    static func registerHistoricalWarDirectly(
        _ r: JS,
        attacker aNid: String,
        defender dNid: String,
        casusBelli: String,
        scenario: HistoricalScenario,
        callAllies: Bool = true,
        isOpening: Bool = true
    ) -> Bool {
        guard Vassals.alive(r, aNid), Vassals.alive(r, dNid),
              Wars.relation(r, aNid, dNid) != nil else { return false }

        let attackerStateId = Wars.stateNumber(r, aNid)
        let defenderStateId = Wars.stateNumber(r, dNid)
        // v14.0.0 修复：callAllies == false 时仅登记双边局部战事，不再强行拖拽英法与苏联开战或九一八一日触发全国同盟大战！
        let members: JS
        if callAllies {
            members = Vassals.buildParticipants(r, attacker: aNid, defender: dNid)
        } else {
            let p0 = JS.object(); p0.stateId = JS(attackerStateId); p0.side = JS(0); p0.isLeader = JS(true)
            let p1 = JS.object(); p1.stateId = JS(defenderStateId); p1.side = JS(1); p1.isLeader = JS(true)
            p0.role = JS(0); p1.role = JS(1)
            for p in [p0, p1] { p.isPrimary = JS(true); p.joinedAt = r.life.gameTime.clone() }
            members = .array([p0, p1])
        }
        Vassals.openCoalitionRelations(r, members)
        let defenderProvs = Wars.orderedProvinces(r, dNid)
        let targetProvIds = Array(defenderProvs.prefix(max(1, min(3, defenderProvs.count))))
            .map { Wars.provinceNumber(r.nativeWars, $0.id.asString) }
            .filter { $0 > 0 }

        let goal = JS.object()
        goal.id = JS(1)
        goal.type = JS(1)
        goal.addedBy = JS(attackerStateId)
        goal.target = JS(defenderStateId)
        goal.beneficiary = JS(attackerStateId)
        let scope = JS.object()
        scope.provinceIds = .array(targetProvIds.map { JS($0) })
        scope.requiredCount = JS(max(1, targetProvIds.count))
        goal.scope = scope
        let goals = JS.array([goal])

        let war = Wars.register(r, attacker: aNid, defender: dNid, goals: goals, members: members)

        // 同步写入 nativeDiplomacy.declarations 与双方冷却时间
        if !r.nativeDiplomacy.isNull {
            let decl = JS.object()
            decl.warId = war.id.clone()
            decl.attackerId = JS(attackerStateId)
            decl.defenderId = JS(defenderStateId)
            decl.casusBelliId = JS(1)
            let dGoal = goal.clone()
            dGoal.primary = JS(true)
            dGoal.scopeType = JS(0)
            dGoal.districtId = JS(0)
            dGoal.secondaryStateId = JS(0)
            decl.goals = .array([dGoal])
            r.nativeDiplomacy.declarations.push(decl)
            let now = JS(Native.fr(r.life.gameTime.asNumber))
            if !r.nativeDiplomacy.nations[aNid].isNull { r.nativeDiplomacy.nations[aNid].activeTime = now.clone() }
            if !r.nativeDiplomacy.nations[dNid].isNull { r.nativeDiplomacy.nations[dNid].passiveTime = now.clone() }
            Vassals.bump(r.nativeDiplomacy)
        }

        let an = Vassals.name(r, aNid), bn = Vassals.name(r, dNid)
        let side0 = members.asArray.filter { $0.side.asInt == 0 }.count
        let side1 = members.asArray.filter { $0.side.asInt == 1 }.count
        var headline = "\(an)与\(bn)交战 · \(casusBelli)"
        if side0 > 1 || side1 > 1 { headline += "（\(an)方\(side0)国 vs \(bn)方\(side1)国）" }
        _ = People.announce(
            r,
            kind: "diplomacy",
            text: headline,
            reason: isOpening
                ? "历史剧本「\(scenario.title)」开局战事（\(scenario.yearDisplayText) · \(casusBelli)）。"
                : "历史事件「\(casusBelli)」触发战事（\(scenario.title)）。",
            nations: members.asArray.map { Wars.nationOf(r.nativeWars, $0.stateId.asInt) },
            province: nil
        )
        return true
    }

    // MARK: - 3. 官方精选 12 大真实历史剧本库（含 1936 战云密布、1931 九一八抗战与 27 国细化欧洲）

    public static let officialScenarios: [HistoricalScenario] = [
        zhanguo260BCE,
        sanguo208,
        tang755,
        songJin1142,
        sengoku1560,
        napoleon1812,
        ww1_1914,
        china1931,
        ww2Eve1936,
        ww2Europe1939,
        ww2Asia1941,
        coldwar1950,
    ]

    // 剧本 1：战国七雄（公元前 260 年 · 长平决战前夜 · 华夏精图 · 10 国）
    private static let zhanguo260BCE = HistoricalScenario(
        id: "zhanguo_260bce",
        title: "战国七雄",
        subtitle: "长平决战 · 合纵连横",
        region: .huaxia,
        year: -260,
        startMonth: 4,
        startDay: 1,
        eraName: "周赧王五十五年",
        description: "公元前260年，王龁进攻上党，廉颇率赵军拒秦。临阵换将、邯郸求援与信陵君合纵，将由诸侯各自抉择。匈奴、百越与羌戎各以一个阵营合并参演。",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 240,
        nations: [
            HistoricalNationSpec(
                id: "qin", name: "秦国", shortName: "秦", color: "#363E4A",
                culture: "chinese", religion: "confucian", polity: "Empire", style: "despotism",
                capitalLon: 108.7, capitalLat: 34.3, capitalName: "咸阳",
                anchors: [
                    HistoricalAnchor(lon: 107.2, lat: 34.4, provinceName: "雍城", weight: 1.2),
                    HistoricalAnchor(lon: 104.1, lat: 30.7, provinceName: "成都", weight: 1.35),
                    HistoricalAnchor(lon: 106.5, lat: 29.6, provinceName: "江州", weight: 1.1),
                    HistoricalAnchor(lon: 107.0, lat: 33.1, provinceName: "汉中", weight: 1.15),
                    HistoricalAnchor(lon: 110.5, lat: 34.9, provinceName: "河东", weight: 0.95),
                    HistoricalAnchor(lon: 109.7, lat: 38.0, provinceName: "上郡", weight: 1.05),
                    HistoricalAnchor(lon: 104.6, lat: 35.0, provinceName: "陇西", weight: 1.25),
                    HistoricalAnchor(lon: 112.1, lat: 31.8, provinceName: "襄阳", weight: 1.0),
                ],
                rulerName: "嬴稷", rulerTitle: "秦昭襄王",
                rulerMilitary: 88, rulerAdmin: 86, rulerDiplo: 82, rulerCharisma: 84,
                rulerTraits: ["Unifier", "Ambitious", "IronFist", "Strategist"]
            ),
            HistoricalNationSpec(
                id: "zhao", name: "赵国", shortName: "赵", color: "#C6444B",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 114.5, capitalLat: 36.6, capitalName: "邯郸",
                anchors: [
                    HistoricalAnchor(lon: 114.6, lat: 39.8, provinceName: "代郡", weight: 1.05),
                    HistoricalAnchor(lon: 113.1, lat: 36.2, provinceName: "上党", weight: 0.9),
                    HistoricalAnchor(lon: 112.5, lat: 37.9, provinceName: "晋阳", weight: 1.05),
                    HistoricalAnchor(lon: 111.8, lat: 40.4, provinceName: "云中", weight: 1.0),
                    HistoricalAnchor(lon: 115.0, lat: 37.2, provinceName: "巨鹿", weight: 0.9),
                ],
                rulerName: "赵丹", rulerTitle: "赵孝成王",
                rulerMilitary: 74, rulerAdmin: 66, rulerDiplo: 72, rulerCharisma: 70,
                rulerTraits: ["Brave", "BattleHardened"]
            ),
            HistoricalNationSpec(
                id: "qi", name: "齐国", shortName: "齐", color: "#2E7BC1",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 118.3, capitalLat: 36.8, capitalName: "临淄",
                anchors: [
                    HistoricalAnchor(lon: 120.8, lat: 37.5, provinceName: "胶东", weight: 1.1),
                    HistoricalAnchor(lon: 116.5, lat: 36.4, provinceName: "济北", weight: 0.95),
                    HistoricalAnchor(lon: 118.4, lat: 35.1, provinceName: "琅琊", weight: 1.0),
                    HistoricalAnchor(lon: 120.4, lat: 36.4, provinceName: "即墨", weight: 0.95),
                    HistoricalAnchor(lon: 117.0, lat: 35.6, provinceName: "曲阜", weight: 0.85),
                ],
                rulerName: "田建", rulerTitle: "齐王建",
                rulerMilitary: 52, rulerAdmin: 70, rulerDiplo: 64, rulerCharisma: 68,
                rulerTraits: ["Dovish", "Financier"]
            ),
            HistoricalNationSpec(
                id: "chu", name: "楚国", shortName: "楚", color: "#2D8C52",
                culture: "chinese", religion: "chineseFolk", polity: "Kingdom", style: "feudal",
                capitalLon: 114.89, capitalLat: 33.73, capitalName: "陈郢",
                anchors: [
                    HistoricalAnchor(lon: 116.8, lat: 32.6, provinceName: "寿春", weight: 1.15),
                    HistoricalAnchor(lon: 112.2, lat: 30.3, provinceName: "江陵", weight: 1.15),
                    HistoricalAnchor(lon: 113.0, lat: 28.2, provinceName: "长沙", weight: 1.25),
                    HistoricalAnchor(lon: 120.6, lat: 31.3, provinceName: "吴郡", weight: 1.2),
                    HistoricalAnchor(lon: 120.6, lat: 30.0, provinceName: "会稽", weight: 1.15),
                    HistoricalAnchor(lon: 119.4, lat: 32.4, provinceName: "广陵", weight: 1.05),
                    HistoricalAnchor(lon: 113.38, lat: 31.72, provinceName: "随城", weight: 0.95),
                    HistoricalAnchor(lon: 115.9, lat: 28.7, provinceName: "豫章", weight: 1.15),
                    HistoricalAnchor(lon: 117.2, lat: 34.3, provinceName: "彭城", weight: 0.95),
                ],
                rulerName: "熊完", rulerTitle: "楚考烈王",
                rulerMilitary: 68, rulerAdmin: 72, rulerDiplo: 76, rulerCharisma: 75,
                rulerTraits: ["Diplomatic", "Patient"]
            ),
            HistoricalNationSpec(
                id: "wei", name: "魏国", shortName: "魏", color: "#D9A426",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 114.3, capitalLat: 34.8, capitalName: "大梁",
                anchors: [
                    HistoricalAnchor(lon: 113.8, lat: 35.3, provinceName: "朝歌", weight: 0.85),
                    HistoricalAnchor(lon: 111.0, lat: 35.1, provinceName: "安邑", weight: 0.85),
                    HistoricalAnchor(lon: 115.6, lat: 34.4, provinceName: "睢阳", weight: 0.85),
                ],
                rulerName: "魏圉", rulerTitle: "魏安釐王",
                rulerMilitary: 64, rulerAdmin: 68, rulerDiplo: 70, rulerCharisma: 66,
                rulerTraits: ["Patient", "Scholar"]
            ),
            HistoricalNationSpec(
                id: "han", name: "韩国", shortName: "韩", color: "#8B52B8",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 113.7, capitalLat: 34.4, capitalName: "新郑",
                anchors: [
                    HistoricalAnchor(lon: 113.5, lat: 34.1, provinceName: "阳翟", weight: 0.8),
                    HistoricalAnchor(lon: 112.5, lat: 33.0, provinceName: "南阳", weight: 0.8),
                    HistoricalAnchor(lon: 112.4, lat: 34.6, provinceName: "洛阳", weight: 0.8),
                ],
                rulerName: "韩然", rulerTitle: "韩桓惠王",
                rulerMilitary: 56, rulerAdmin: 62, rulerDiplo: 74, rulerCharisma: 60,
                rulerTraits: ["Diplomatic", "Lawgiver"]
            ),
            HistoricalNationSpec(
                id: "yan", name: "燕国", shortName: "燕", color: "#1E8E88",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 116.4, capitalLat: 39.9, capitalName: "蓟城",
                anchors: [
                    HistoricalAnchor(lon: 123.2, lat: 41.3, provinceName: "襄平", weight: 1.25),
                    HistoricalAnchor(lon: 117.4, lat: 40.1, provinceName: "渔阳", weight: 1.0),
                    HistoricalAnchor(lon: 115.9, lat: 39.5, provinceName: "涿郡", weight: 0.95),
                    HistoricalAnchor(lon: 118.7, lat: 40.9, provinceName: "右北平", weight: 1.1),
                    HistoricalAnchor(lon: 125.8, lat: 39.0, provinceName: "乐浪", weight: 1.25),
                ],
                rulerName: "燕武成王", rulerTitle: "燕王",
                rulerMilitary: 66, rulerAdmin: 64, rulerDiplo: 68, rulerCharisma: 66,
                rulerTraits: ["Ambitious", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "xiongnu", name: "匈奴", shortName: "匈奴", color: "#B87333",
                culture: "mongol", religion: "tengri", polity: "Tribal", style: "khanate",
                capitalLon: 109.8, capitalLat: 41.2, capitalName: "阴山王庭",
                anchors: [
                    HistoricalAnchor(lon: 108.3, lat: 41.1, provinceName: "五原", weight: 1.25),
                    HistoricalAnchor(lon: 110.1, lat: 41.0, provinceName: "阴山", weight: 1.2),
                    HistoricalAnchor(lon: 101.1, lat: 42.0, provinceName: "居延", weight: 1.3),
                    HistoricalAnchor(lon: 119.0, lat: 43.2, provinceName: "大宁", weight: 1.3),
                ],
                rulerName: "匈奴诸部", rulerTitle: "诸部代表",
                rulerMilitary: 84, rulerAdmin: 58, rulerDiplo: 62, rulerCharisma: 78,
                rulerTraits: ["Hawkish", "Brave", "Conqueror"]
            ),
            HistoricalNationSpec(
                id: "baiyue", name: "百越", shortName: "百越", color: "#2A7A68",
                culture: "vietnamese", religion: "chineseFolk", polity: "Tribal", style: "chiefdom",
                capitalLon: 113.3, capitalLat: 23.1, capitalName: "番禺",
                anchors: [
                    HistoricalAnchor(lon: 119.3, lat: 26.1, provinceName: "东冶", weight: 1.25),
                    HistoricalAnchor(lon: 110.3, lat: 25.3, provinceName: "桂林", weight: 1.2),
                    HistoricalAnchor(lon: 108.4, lat: 22.8, provinceName: "象郡", weight: 1.25),
                    HistoricalAnchor(lon: 105.8, lat: 21.0, provinceName: "交趾", weight: 1.3),
                    HistoricalAnchor(lon: 121.0, lat: 23.8, provinceName: "夷洲", weight: 1.2),
                ],
                rulerName: "百越诸部", rulerTitle: "诸部代表",
                rulerMilitary: 72, rulerAdmin: 66, rulerDiplo: 68, rulerCharisma: 74,
                rulerTraits: ["NavalMastery", "BattleHardened"]
            ),
            HistoricalNationSpec(
                id: "qiangrong", name: "羌戎", shortName: "羌", color: "#9C5B34",
                culture: "tibetan", religion: "tengri", polity: "Tribal", style: "chiefdom",
                capitalLon: 101.2, capitalLat: 36.7, capitalName: "临羌",
                anchors: [
                    HistoricalAnchor(lon: 100.4, lat: 38.9, provinceName: "张掖", weight: 1.2),
                    HistoricalAnchor(lon: 98.5, lat: 39.7, provinceName: "酒泉", weight: 1.2),
                    HistoricalAnchor(lon: 97.2, lat: 31.1, provinceName: "昌都", weight: 1.3),
                    HistoricalAnchor(lon: 100.2, lat: 25.6, provinceName: "大理", weight: 1.3),
                    HistoricalAnchor(lon: 102.7, lat: 25.0, provinceName: "滇池", weight: 1.25),
                ],
                rulerName: "羌戎诸部", rulerTitle: "诸部代表",
                rulerMilitary: 78, rulerAdmin: 56, rulerDiplo: 58, rulerCharisma: 72,
                rulerTraits: ["Brave", "BattleHardened"]
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "qin", defenderId: "zhao", casusBelli: "长平之战 · 上党决战"),
        ],
        openingAlliances: [],
        tags: ["先秦", "中国", "长平之战", "经典"],
        rebelMode: "historical",
        eraOverride: "antiquity"
    )

    // 剧本 2：三国鼎立 · 赤壁风云（公元 208 年 · 建安十三年 · 华夏精图 · 9 国）
    private static let sanguo208 = HistoricalScenario(
        id: "sanguo_208",
        title: "三国鼎立 · 赤壁风云",
        subtitle: "曹操南下 · 孙刘合纵",
        region: .huaxia,
        year: 208,
        startMonth: 10,
        startDay: 1,
        eraName: "建安十三年",
        description: "建安十三年，曹操平定河北后挥师南下荆州，舳舻千里直指江东。孙权、刘备结盟于柴桑，赤壁烈火一触即发；益州刘璋、西凉马腾、汉中张鲁、辽东公孙、塞北鲜卑与交州士燮各守一方。",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 250,
        nations: [
            HistoricalNationSpec(
                id: "caowei", name: "曹魏", shortName: "魏", color: "#2D64A8",
                culture: "chinese", religion: "confucian", polity: "Empire", style: "warlord",
                capitalLon: 113.8, capitalLat: 34.0, capitalName: "许昌",
                anchors: [
                    HistoricalAnchor(lon: 112.4, lat: 34.6, provinceName: "洛阳", weight: 1.15),
                    HistoricalAnchor(lon: 114.5, lat: 36.3, provinceName: "邺城", weight: 1.2),
                    HistoricalAnchor(lon: 108.9, lat: 34.3, provinceName: "长安", weight: 1.2),
                    HistoricalAnchor(lon: 117.2, lat: 34.3, provinceName: "徐州", weight: 1.15),
                    HistoricalAnchor(lon: 118.5, lat: 36.7, provinceName: "青州", weight: 1.25),
                    HistoricalAnchor(lon: 116.4, lat: 39.9, provinceName: "幽州", weight: 1.2),
                    HistoricalAnchor(lon: 112.5, lat: 37.9, provinceName: "晋阳", weight: 1.15),
                    HistoricalAnchor(lon: 112.5, lat: 33.0, provinceName: "宛城", weight: 1.05),
                    HistoricalAnchor(lon: 112.1, lat: 32.0, provinceName: "襄阳", weight: 1.05),
                    HistoricalAnchor(lon: 117.3, lat: 31.9, provinceName: "合淝", weight: 1.0),
                ],
                rulerName: "曹操", rulerTitle: "丞相",
                rulerMilitary: 94, rulerAdmin: 92, rulerDiplo: 84, rulerCharisma: 90,
                rulerTraits: ["Genius", "Strategist", "Visionary", "Unifier"]
            ),
            HistoricalNationSpec(
                id: "sunwu", name: "孙吴", shortName: "吴", color: "#C84038",
                culture: "chinese", religion: "chineseFolk", polity: "Kingdom", style: "feudal",
                capitalLon: 120.62, capitalLat: 31.30, capitalName: "吴县",
                anchors: [
                    HistoricalAnchor(lon: 118.8, lat: 32.1, provinceName: "建业", weight: 1.25),
                    HistoricalAnchor(lon: 120.6, lat: 30.0, provinceName: "会稽", weight: 1.2),
                    HistoricalAnchor(lon: 116.0, lat: 29.7, provinceName: "柴桑", weight: 1.05),
                    HistoricalAnchor(lon: 115.9, lat: 28.7, provinceName: "豫章", weight: 1.15),
                    HistoricalAnchor(lon: 114.8, lat: 30.4, provinceName: "江夏", weight: 0.95),
                    HistoricalAnchor(lon: 118.3, lat: 27.0, provinceName: "建安", weight: 1.25),
                    HistoricalAnchor(lon: 121.0, lat: 23.8, provinceName: "夷洲", weight: 1.2),
                ],
                rulerName: "孙权", rulerTitle: "讨虏将军",
                rulerMilitary: 80, rulerAdmin: 86, rulerDiplo: 88, rulerCharisma: 86,
                rulerTraits: ["NavalMastery", "Diplomatic", "SeaVision"]
            ),
            HistoricalNationSpec(
                id: "liubei", name: "刘备", shortName: "汉", color: "#2E8B57",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 114.28, capitalLat: 30.56, capitalName: "夏口",
                anchors: [
                    HistoricalAnchor(lon: 112.23, lat: 30.06, provinceName: "公安", weight: 0.95),
                    HistoricalAnchor(lon: 111.7, lat: 29.0, provinceName: "武陵", weight: 1.05),
                    HistoricalAnchor(lon: 111.6, lat: 26.4, provinceName: "零陵", weight: 1.1),
                    HistoricalAnchor(lon: 113.0, lat: 28.2, provinceName: "长沙", weight: 1.05),
                    HistoricalAnchor(lon: 112.7, lat: 25.8, provinceName: "桂阳", weight: 1.0),
                ],
                rulerName: "刘备", rulerTitle: "左将军",
                rulerMilitary: 82, rulerAdmin: 80, rulerDiplo: 88, rulerCharisma: 95,
                rulerTraits: ["Charismatic", "Benevolent", "Beloved", "NaturalLeader"]
            ),
            HistoricalNationSpec(
                id: "liuzhang", name: "益州刘璋", shortName: "蜀", color: "#D4A017",
                culture: "chinese", religion: "daoism", polity: "Empire", style: "jiedushi",
                capitalLon: 104.1, capitalLat: 30.7, capitalName: "成都",
                anchors: [
                    HistoricalAnchor(lon: 105.2, lat: 31.6, provinceName: "梓潼", weight: 1.05),
                    HistoricalAnchor(lon: 106.5, lat: 29.6, provinceName: "江州", weight: 1.1),
                    HistoricalAnchor(lon: 109.5, lat: 31.0, provinceName: "永安", weight: 1.0),
                    HistoricalAnchor(lon: 102.7, lat: 25.0, provinceName: "建宁", weight: 1.4),
                    HistoricalAnchor(lon: 99.2, lat: 25.1, provinceName: "永昌", weight: 1.35),
                ],
                rulerName: "刘璋", rulerTitle: "益州牧",
                rulerMilitary: 46, rulerAdmin: 64, rulerDiplo: 58, rulerCharisma: 62,
                rulerTraits: ["Merciful", "Dovish"]
            ),
            HistoricalNationSpec(
                id: "mateng", name: "西凉马腾", shortName: "凉", color: "#A85632",
                culture: "chinese", religion: "chineseFolk", polity: "Empire", style: "warlord",
                capitalLon: 102.6, capitalLat: 37.9, capitalName: "武威",
                anchors: [
                    HistoricalAnchor(lon: 105.7, lat: 34.6, provinceName: "天水", weight: 1.05),
                    HistoricalAnchor(lon: 104.6, lat: 35.0, provinceName: "陇西", weight: 1.05),
                    HistoricalAnchor(lon: 103.8, lat: 36.1, provinceName: "金城", weight: 1.05),
                    HistoricalAnchor(lon: 100.5, lat: 38.9, provinceName: "张掖", weight: 1.2),
                    HistoricalAnchor(lon: 98.5, lat: 39.7, provinceName: "酒泉", weight: 1.3),
                ],
                rulerName: "马腾", rulerTitle: "征西将军",
                rulerMilitary: 84, rulerAdmin: 60, rulerDiplo: 62, rulerCharisma: 78,
                rulerTraits: ["Brave", "BattleHardened", "Veteran"]
            ),
            HistoricalNationSpec(
                id: "zhanglu", name: "汉中张鲁", shortName: "米", color: "#7D3C98",
                culture: "chinese", religion: "daoism", polity: "Theocracy", style: "theocracy",
                capitalLon: 107.0, capitalLat: 33.1, capitalName: "南郑",
                anchors: [
                    HistoricalAnchor(lon: 106.2, lat: 33.2, provinceName: "阳平", weight: 0.9),
                    HistoricalAnchor(lon: 106.8, lat: 31.8, provinceName: "巴州", weight: 0.85),
                ],
                rulerName: "张鲁", rulerTitle: "师君",
                rulerMilitary: 62, rulerAdmin: 76, rulerDiplo: 66, rulerCharisma: 78,
                rulerTraits: ["Just", "Benevolent"]
            ),
            HistoricalNationSpec(
                id: "gongsun", name: "辽东公孙", shortName: "辽", color: "#5D6D7E",
                culture: "chinese", religion: "confucian", polity: "Empire", style: "jiedushi",
                capitalLon: 123.2, capitalLat: 41.3, capitalName: "襄平",
                anchors: [
                    HistoricalAnchor(lon: 125.8, lat: 39.0, provinceName: "乐浪", weight: 1.2),
                    HistoricalAnchor(lon: 127.0, lat: 37.5, provinceName: "带方", weight: 1.2),
                    HistoricalAnchor(lon: 124.9, lat: 41.9, provinceName: "玄菟", weight: 1.25),
                ],
                rulerName: "公孙康", rulerTitle: "辽东太守",
                rulerMilitary: 70, rulerAdmin: 72, rulerDiplo: 68, rulerCharisma: 66,
                rulerTraits: ["Patient", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "xianbei", name: "鲜卑", shortName: "鲜卑", color: "#B7950B",
                culture: "mongol", religion: "tengri", polity: "Tribal", style: "khanate",
                capitalLon: 114.2, capitalLat: 42.4, capitalName: "弹汗山",
                anchors: [
                    HistoricalAnchor(lon: 110.0, lat: 41.2, provinceName: "阴山", weight: 1.25),
                    HistoricalAnchor(lon: 108.3, lat: 41.1, provinceName: "五原", weight: 1.25),
                    HistoricalAnchor(lon: 101.1, lat: 42.0, provinceName: "居延", weight: 1.3),
                ],
                rulerName: "魁头", rulerTitle: "大人",
                rulerMilitary: 86, rulerAdmin: 68, rulerDiplo: 72, rulerCharisma: 82,
                rulerTraits: ["Brave", "Hawkish", "Tactician"]
            ),
            HistoricalNationSpec(
                id: "shixie", name: "交州士燮", shortName: "交", color: "#1E8E88",
                culture: "chinese", religion: "confucian", polity: "Empire", style: "jiedushi",
                capitalLon: 105.8, capitalLat: 21.0, capitalName: "交趾",
                anchors: [
                    HistoricalAnchor(lon: 113.3, lat: 23.1, provinceName: "番禺", weight: 1.25),
                    HistoricalAnchor(lon: 110.3, lat: 25.3, provinceName: "桂林", weight: 1.15),
                    HistoricalAnchor(lon: 109.2, lat: 21.7, provinceName: "合浦", weight: 1.1),
                    HistoricalAnchor(lon: 110.3, lat: 20.0, provinceName: "琼州", weight: 1.1),
                ],
                rulerName: "士燮", rulerTitle: "交趾太守",
                rulerMilitary: 64, rulerAdmin: 84, rulerDiplo: 82, rulerCharisma: 80,
                rulerTraits: ["Scholar", "Administrator", "Patient"]
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "caowei", defenderId: "liubei", casusBelli: "赤壁之战 · 荆襄南征"),
            HistoricalWarSpec(attackerId: "caowei", defenderId: "sunwu", casusBelli: "赤壁之战 · 江东决战"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "孙刘联盟", memberIds: ["sunwu", "liubei"]),
        ],
        tags: ["三国", "赤壁之战", "中国", "名将"],
        rebelMode: "historical",
        eraOverride: "antiquity"
    )

    // 剧本 3：盛唐天宝（公元 755 年 · 天宝十四载 · 中国全图 · 8 方）
    private static let tang755 = HistoricalScenario(
        id: "tang_755",
        title: "盛唐天宝",
        subtitle: "天宝十四载 · 范阳起兵",
        region: .china,
        year: 755,
        startMonth: 12,
        startDay: 16,
        eraName: "天宝十四载",
        description: "天宝十四载十一月初九，安禄山在范阳起兵。唐廷仍据长安、洛阳，回纥尚未出兵。范阳军代表安史军各部，开局以范阳、平卢等据点示意，不等于整个河东已归安氏。",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 260,
        nations: [
            HistoricalNationSpec(
                id: "tang", name: "大唐", shortName: "唐", color: "#D49B2A",
                culture: "chinese", religion: "confucian", polity: "Empire", style: "dynasty",
                capitalLon: 108.9, capitalLat: 34.3, capitalName: "长安",
                anchors: [
                    HistoricalAnchor(lon: 112.4, lat: 34.6, provinceName: "洛阳", weight: 1.2),
                    HistoricalAnchor(lon: 112.5, lat: 37.9, provinceName: "太原", weight: 1.2),
                    HistoricalAnchor(lon: 116.43, lat: 37.16, provinceName: "平原", weight: 1.2),
                    HistoricalAnchor(lon: 115.65, lat: 34.41, provinceName: "睢阳", weight: 1.2),
                    HistoricalAnchor(lon: 106.20, lat: 38.00, provinceName: "灵武", weight: 1.2),
                    HistoricalAnchor(lon: 104.1, lat: 30.7, provinceName: "成都", weight: 1.3),
                    HistoricalAnchor(lon: 119.4, lat: 32.4, provinceName: "扬州", weight: 1.35),
                    HistoricalAnchor(lon: 113.3, lat: 23.1, provinceName: "广州", weight: 1.4),
                    HistoricalAnchor(lon: 114.3, lat: 34.8, provinceName: "汴州", weight: 1.2),
                    HistoricalAnchor(lon: 112.2, lat: 30.3, provinceName: "江陵", weight: 1.25),
                    HistoricalAnchor(lon: 102.6, lat: 37.9, provinceName: "凉州", weight: 1.25),
                    HistoricalAnchor(lon: 94.7, lat: 40.1, provinceName: "敦煌", weight: 1.3),
                    HistoricalAnchor(lon: 82.9, lat: 41.7, provinceName: "安西", weight: 1.35),
                    HistoricalAnchor(lon: 89.2, lat: 44.0, provinceName: "庭州", weight: 1.3),
                    HistoricalAnchor(lon: 118.6, lat: 24.9, provinceName: "泉州", weight: 1.3),
                    HistoricalAnchor(lon: 105.8, lat: 21.0, provinceName: "交趾", weight: 1.3),
                    HistoricalAnchor(lon: 118.5, lat: 36.7, provinceName: "青州", weight: 1.2),
                ],
                rulerName: "李隆基", rulerTitle: "唐玄宗",
                rulerMilitary: 76, rulerAdmin: 82, rulerDiplo: 88, rulerCharisma: 92,
                rulerTraits: ["Charismatic", "Visionary", "Scholar"]
            ),
            HistoricalNationSpec(
                id: "tibet", name: "吐蕃", shortName: "蕃", color: "#B83B2E",
                culture: "tibetan", religion: "tantric", polity: "Kingdom", style: "absolute",
                capitalLon: 91.1, capitalLat: 29.7, capitalName: "逻些",
                anchors: [
                    HistoricalAnchor(lon: 97.2, lat: 31.1, provinceName: "昌都", weight: 1.3),
                    HistoricalAnchor(lon: 101.8, lat: 36.6, provinceName: "湟中", weight: 1.25),
                    HistoricalAnchor(lon: 103.6, lat: 32.6, provinceName: "松州", weight: 1.0),
                    HistoricalAnchor(lon: 88.9, lat: 29.3, provinceName: "日喀则", weight: 1.35),
                    HistoricalAnchor(lon: 80.1, lat: 32.5, provinceName: "阿里", weight: 1.45),
                    HistoricalAnchor(lon: 92.0, lat: 31.5, provinceName: "那曲", weight: 1.35),
                ],
                rulerName: "赤松德赞", rulerTitle: "赞普",
                rulerMilitary: 88, rulerAdmin: 82, rulerDiplo: 76, rulerCharisma: 86,
                rulerTraits: ["Brave", "Conqueror", "Ambitious"]
            ),
            HistoricalNationSpec(
                id: "uyghur", name: "回纥", shortName: "回纥", color: "#2D7FB8",
                culture: "turkic", religion: "tengri", polity: "Tribal", style: "khanate",
                capitalLon: 102.8, capitalLat: 47.2, capitalName: "鄂尔浑",
                anchors: [
                    HistoricalAnchor(lon: 106.9, lat: 47.9, provinceName: "库伦", weight: 1.55),
                    HistoricalAnchor(lon: 101.1, lat: 42.0, provinceName: "居延", weight: 1.25),
                    HistoricalAnchor(lon: 91.0, lat: 48.0, provinceName: "科布多", weight: 1.55),
                    HistoricalAnchor(lon: 117.0, lat: 48.0, provinceName: "呼伦贝尔", weight: 1.5),
                    HistoricalAnchor(lon: 111.7, lat: 40.8, provinceName: "阴山", weight: 1.3),
                ],
                rulerName: "磨延啜", rulerTitle: "葛勒可汗",
                rulerMilitary: 86, rulerAdmin: 70, rulerDiplo: 78, rulerCharisma: 82,
                rulerTraits: ["BattleHardened", "Hawkish", "Tactician"]
            ),
            HistoricalNationSpec(
                id: "nanzhao", name: "南诏", shortName: "诏", color: "#259155",
                culture: "chinese", religion: "buddhism", polity: "Kingdom", style: "feudal",
                capitalLon: 100.2, capitalLat: 25.6, capitalName: "太和城",
                anchors: [
                    HistoricalAnchor(lon: 100.2, lat: 25.6, provinceName: "大理", weight: 1.1),
                    HistoricalAnchor(lon: 102.7, lat: 25.0, provinceName: "拓东", weight: 1.2),
                    HistoricalAnchor(lon: 99.1, lat: 25.1, provinceName: "永昌", weight: 1.15),
                    HistoricalAnchor(lon: 100.3, lat: 25.2, provinceName: "蒙舍", weight: 1.15),
                ],
                rulerName: "阁罗凤", rulerTitle: "南诏王",
                rulerMilitary: 82, rulerAdmin: 74, rulerDiplo: 76, rulerCharisma: 78,
                rulerTraits: ["Strategist", "Brave"]
            ),
            HistoricalNationSpec(
                id: "bohai", name: "渤海国", shortName: "渤", color: "#7E4B9E",
                culture: "korean", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 129.0, capitalLat: 44.1, capitalName: "上京龙泉府",
                anchors: [
                    HistoricalAnchor(lon: 123.5, lat: 41.8, provinceName: "沈阳", weight: 1.15),
                    HistoricalAnchor(lon: 130.5, lat: 42.9, provinceName: "珲春", weight: 1.25),
                    HistoricalAnchor(lon: 126.6, lat: 45.8, provinceName: "哈尔滨", weight: 1.4),
                    HistoricalAnchor(lon: 133.0, lat: 47.5, provinceName: "伯力", weight: 1.45),
                ],
                rulerName: "大钦茂", rulerTitle: "渤海文王",
                rulerMilitary: 72, rulerAdmin: 84, rulerDiplo: 82, rulerCharisma: 80,
                rulerTraits: ["Scholar", "Administrator", "Diligent"]
            ),
            HistoricalNationSpec(
                id: "silla", name: "新罗", shortName: "罗", color: "#4CA8DE",
                culture: "korean", religion: "buddhism", polity: "Kingdom", style: "absolute",
                capitalLon: 129.2, capitalLat: 35.8, capitalName: "庆州",
                anchors: [
                    HistoricalAnchor(lon: 127.0, lat: 37.5, provinceName: "汉城", weight: 1.15),
                    HistoricalAnchor(lon: 125.8, lat: 39.0, provinceName: "平壤", weight: 1.1),
                    HistoricalAnchor(lon: 127.1, lat: 35.8, provinceName: "全州", weight: 1.1),
                ],
                rulerName: "金宪英", rulerTitle: "景德王",
                rulerMilitary: 68, rulerAdmin: 78, rulerDiplo: 80, rulerCharisma: 76,
                rulerTraits: ["Scholar", "Merciful"]
            ),
            HistoricalNationSpec(
                id: "abbasid", name: "阿拔斯王朝", shortName: "大食", color: "#2F3B47",
                culture: "arab", religion: "islam", polity: "Theocracy", style: "caliphate",
                capitalLon: 73.8, capitalLat: 41.2, capitalName: "怛罗斯西境",
                anchors: [
                    HistoricalAnchor(lon: 73.5, lat: 42.6, provinceName: "怛罗斯", weight: 1.15),
                    HistoricalAnchor(lon: 73.6, lat: 39.2, provinceName: "葱岭西道", weight: 1.00),
                ],
                rulerName: "阿布·贾法尔·曼苏尔", rulerTitle: "哈里发",
                rulerMilitary: 88, rulerAdmin: 78, rulerDiplo: 74, rulerCharisma: 84,
                rulerTraits: ["Tactician", "Hawkish", "IronFist"]
            ),
            // Keep the indices of the seven older factions stable. The uprising
            // predates the accession at Luoyang and the later Shi succession.
            HistoricalNationSpec(
                id: "anlushan", name: "范阳军", shortName: "范阳", color: "#A73F37",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 116.36, capitalLat: 39.89, capitalName: "范阳",
                anchors: [
                    HistoricalAnchor(lon: 120.45, lat: 41.57, provinceName: "柳城", weight: 1.1),
                    HistoricalAnchor(lon: 117.40, lat: 40.04, provinceName: "渔阳", weight: 1.1),
                ],
                rulerName: "安禄山", rulerTitle: "范阳节度使",
                rulerMilitary: 88, rulerAdmin: 73, rulerDiplo: 83, rulerCharisma: 85,
                rulerTraits: ["Ambitious", "Veteran"]
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "anlushan", defenderId: "tang", casusBelli: "范阳起兵"),
        ],
        tags: ["大唐", "安史之乱", "丝绸之路", "中国"],
        rebelMode: "historical",
        eraOverride: "medieval"
    )

    // 剧本 4：宋金对峙 · 绍兴和议（公元 1142 年 · 华夏精图 · 8 国）
    private static let songJin1142 = HistoricalScenario(
        id: "song_jin_1142",
        title: "宋金对峙 · 绍兴和议",
        subtitle: "划淮为界 · 九州鼎立",
        region: .huaxia,
        year: 1142,
        startMonth: 1,
        startDay: 1,
        eraName: "绍兴十二年",
        description: "公元1142年，宋金绍兴和议初定，大金铁骑雄踞中原燕云，南宋偏安临安坐拥江南巴蜀富庶之地；西夏雄守河西、大理据守西南、蒙古诸部兴起于漠北草原，高丽、吐蕃诸部与大越环峙四方。",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 240,
        nations: [
            HistoricalNationSpec(
                id: "jin", name: "金朝", shortName: "金", color: "#C99327",
                culture: "chinese", religion: "confucian", polity: "Empire", style: "dynasty",
                capitalLon: 126.90, capitalLat: 44.10, capitalName: "上京会宁府",
                anchors: [
                    HistoricalAnchor(lon: 116.4, lat: 39.9, provinceName: "燕京", weight: 1.35),
                    HistoricalAnchor(lon: 114.3, lat: 34.8, provinceName: "汴京", weight: 1.2),
                    HistoricalAnchor(lon: 108.9, lat: 34.3, provinceName: "长安", weight: 1.15),
                    HistoricalAnchor(lon: 112.5, lat: 37.9, provinceName: "太原", weight: 1.15),
                    HistoricalAnchor(lon: 117.0, lat: 36.7, provinceName: "济南", weight: 1.15),
                    HistoricalAnchor(lon: 123.4, lat: 41.8, provinceName: "沈阳", weight: 1.2),
                    HistoricalAnchor(lon: 112.4, lat: 34.6, provinceName: "洛阳", weight: 1.1),
                    HistoricalAnchor(lon: 113.3, lat: 40.1, provinceName: "大同", weight: 1.1),
                ],
                rulerName: "完颜亶", rulerTitle: "金熙宗",
                rulerMilitary: 82, rulerAdmin: 80, rulerDiplo: 76, rulerCharisma: 78,
                rulerTraits: ["Conqueror", "Reformer", "BattleHardened"]
            ),
            HistoricalNationSpec(
                id: "nsong", name: "南宋", shortName: "宋", color: "#2B78AD",
                culture: "chinese", religion: "confucian", polity: "Empire", style: "dynasty",
                capitalLon: 120.2, capitalLat: 30.3, capitalName: "临安",
                anchors: [
                    HistoricalAnchor(lon: 118.8, lat: 32.1, provinceName: "建康", weight: 1.2),
                    HistoricalAnchor(lon: 119.4, lat: 32.4, provinceName: "扬州", weight: 1.15),
                    HistoricalAnchor(lon: 112.1, lat: 32.0, provinceName: "襄阳", weight: 1.1),
                    HistoricalAnchor(lon: 114.3, lat: 30.5, provinceName: "鄂州", weight: 1.15),
                    HistoricalAnchor(lon: 104.1, lat: 30.7, provinceName: "成都", weight: 1.25),
                    HistoricalAnchor(lon: 113.0, lat: 28.2, provinceName: "潭州", weight: 1.15),
                    HistoricalAnchor(lon: 118.7, lat: 24.9, provinceName: "泉州", weight: 1.2),
                    HistoricalAnchor(lon: 113.3, lat: 23.1, provinceName: "广州", weight: 1.25),
                ],
                rulerName: "赵构", rulerTitle: "宋高宗",
                rulerMilitary: 62, rulerAdmin: 78, rulerDiplo: 82, rulerCharisma: 76,
                rulerTraits: ["Financier", "Patient", "Scholar"]
            ),
            HistoricalNationSpec(
                id: "xixia", name: "西夏", shortName: "夏", color: "#9E4A36",
                culture: "chinese", religion: "buddhism", polity: "Empire", style: "dynasty",
                capitalLon: 106.3, capitalLat: 38.5, capitalName: "兴庆府",
                anchors: [
                    HistoricalAnchor(lon: 102.6, lat: 37.9, provinceName: "凉州", weight: 1.15),
                    HistoricalAnchor(lon: 100.5, lat: 38.9, provinceName: "张掖", weight: 1.15),
                    HistoricalAnchor(lon: 98.5, lat: 39.7, provinceName: "酒泉", weight: 1.2),
                    HistoricalAnchor(lon: 106.3, lat: 38.1, provinceName: "灵州", weight: 1.05),
                ],
                rulerName: "李仁孝", rulerTitle: "夏仁宗",
                rulerMilitary: 76, rulerAdmin: 84, rulerDiplo: 80, rulerCharisma: 80,
                rulerTraits: ["Scholar", "Administrator", "Patient"]
            ),
            HistoricalNationSpec(
                id: "dali", name: "大理", shortName: "理", color: "#2E8B57",
                culture: "chinese", religion: "buddhism", polity: "Kingdom", style: "feudal",
                capitalLon: 100.2, capitalLat: 25.6, capitalName: "大理",
                anchors: [
                    HistoricalAnchor(lon: 102.7, lat: 25.0, provinceName: "拓东", weight: 1.2),
                    HistoricalAnchor(lon: 99.2, lat: 25.1, provinceName: "永昌", weight: 1.15),
                ],
                rulerName: "段正严", rulerTitle: "大理宪宗",
                rulerMilitary: 68, rulerAdmin: 78, rulerDiplo: 76, rulerCharisma: 78,
                rulerTraits: ["Benevolent", "Merciful", "Patient"]
            ),
            HistoricalNationSpec(
                id: "mongol", name: "蒙古诸部", shortName: "蒙", color: "#5E8A63",
                culture: "mongol", religion: "tengri", polity: "Tribal", style: "khanate",
                capitalLon: 109.8, capitalLat: 42.5, capitalName: "斡难河",
                anchors: [
                    HistoricalAnchor(lon: 111.7, lat: 40.8, provinceName: "阴山", weight: 1.25),
                    HistoricalAnchor(lon: 101.1, lat: 42.0, provinceName: "居延", weight: 1.25),
                ],
                rulerName: "合不勒汗", rulerTitle: "大汗",
                rulerMilitary: 88, rulerAdmin: 64, rulerDiplo: 66, rulerCharisma: 84,
                rulerTraits: ["Hawkish", "Brave", "Conqueror"]
            ),
            HistoricalNationSpec(
                id: "goryeo", name: "高丽", shortName: "丽", color: "#4EA0D8",
                culture: "korean", religion: "buddhism", polity: "Kingdom", style: "absolute",
                capitalLon: 126.6, capitalLat: 38.0, capitalName: "开京",
                anchors: [
                    HistoricalAnchor(lon: 125.8, lat: 39.0, provinceName: "平壤", weight: 1.1),
                    HistoricalAnchor(lon: 127.0, lat: 37.6, provinceName: "汉阳", weight: 1.05),
                    HistoricalAnchor(lon: 129.2, lat: 35.8, provinceName: "庆州", weight: 1.1),
                ],
                rulerName: "王楷", rulerTitle: "高丽仁宗",
                rulerMilitary: 64, rulerAdmin: 76, rulerDiplo: 80, rulerCharisma: 74,
                rulerTraits: ["Scholar", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "tibet_tribes", name: "吐蕃诸部", shortName: "蕃", color: "#B83B2E",
                culture: "tibetan", religion: "tantric", polity: "Theocracy", style: "lamaism",
                capitalLon: 97.2, capitalLat: 31.1, capitalName: "昌都",
                anchors: [
                    HistoricalAnchor(lon: 97.0, lat: 33.0, provinceName: "玉树", weight: 1.2),
                    HistoricalAnchor(lon: 100.0, lat: 31.6, provinceName: "甘孜", weight: 1.2),
                    HistoricalAnchor(lon: 101.8, lat: 36.6, provinceName: "湟中", weight: 1.15),
                ],
                rulerName: "多吉杰布", rulerTitle: "康藏诸部首领",
                rulerMilitary: 70, rulerAdmin: 76, rulerDiplo: 74, rulerCharisma: 82,
                rulerTraits: ["Just", "Patient"]
            ),
            HistoricalNationSpec(
                id: "daiviet", name: "大越", shortName: "越", color: "#248A6A",
                culture: "vietnamese", religion: "buddhism", polity: "Kingdom", style: "absolute",
                capitalLon: 105.8, capitalLat: 21.0, capitalName: "升龙",
                anchors: [
                    HistoricalAnchor(lon: 105.8, lat: 19.8, provinceName: "九真", weight: 1.1),
                    HistoricalAnchor(lon: 107.6, lat: 16.5, provinceName: "顺化", weight: 1.1),
                ],
                rulerName: "李天祚", rulerTitle: "李英宗",
                rulerMilitary: 72, rulerAdmin: 74, rulerDiplo: 76, rulerCharisma: 74,
                rulerTraits: ["BattleHardened", "Patient"]
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "mongol", defenderId: "jin", casusBelli: "漠北草原与金边之争"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "金夏盟约", memberIds: ["jin", "xixia"]),
        ],
        tags: ["宋金", "两宋", "中国", "华夏"],
        rebelMode: "historical",
        eraOverride: "medieval"
    )

    // 剧本 5：日本战国 · 桶狭间（公元 1560 年 · 永禄三年 · 日本列岛放大精图 · 24 家战国大名）
    private static let sengoku1560 = HistoricalScenario(
        id: "sengoku_1560",
        title: "日本战国 · 桶狭间",
        subtitle: "永禄三年 · 24 家大名令制国超细精图 · 群雄上洛",
        region: .japanDetail,
        year: 1560,
        startMonth: 5,
        startDay: 19,
        eraName: "永禄三年",
        description: "永禄三年五月十九日，今川义元率军进入尾张。织田信长面临抉择，松平元康仍在今川一方。今川此次出兵的最终目的，后世说法不一。甲斐、越后、关东和西国诸家也各有打算。",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 310,
        nations: [
            HistoricalNationSpec(
                id: "oda", name: "织田家", shortName: "织田", color: "#C6444B",
                culture: "japanese", religion: "shinto", polity: "Kingdom", style: "feudal",
                capitalLon: 136.85, capitalLat: 35.21, capitalName: "清洲",
                anchors: [
                    HistoricalAnchor(lon: 136.91, lat: 35.18, provinceName: "那古野", weight: 1.15),
                    HistoricalAnchor(lon: 136.94, lat: 35.38, provinceName: "犬山", weight: 1.05),
                ],
                rulerName: "织田信长", rulerTitle: "上总介",
                rulerMilitary: 95, rulerAdmin: 92, rulerDiplo: 84, rulerCharisma: 94,
                rulerTraits: ["Genius", "Unifier", "Visionary", "Conqueror"]
            ),
            HistoricalNationSpec(
                id: "imagawa", name: "今川家", shortName: "今川", color: "#8E44AD",
                culture: "japanese", religion: "buddhism", polity: "Kingdom", style: "feudal",
                capitalLon: 138.38, capitalLat: 34.98, capitalName: "骏府",
                anchors: [
                    HistoricalAnchor(lon: 137.73, lat: 34.71, provinceName: "滨松", weight: 0.9),
                    HistoricalAnchor(lon: 138.01, lat: 34.77, provinceName: "挂川", weight: 0.85),
                ],
                rulerName: "今川义元", rulerTitle: "治部大辅",
                rulerMilitary: 80, rulerAdmin: 86, rulerDiplo: 84, rulerCharisma: 82,
                rulerTraits: ["Administrator", "Diplomatic", "Financier"]
            ),
            HistoricalNationSpec(
                id: "takeda", name: "武田家", shortName: "武田", color: "#A93226",
                culture: "japanese", religion: "buddhism", polity: "Kingdom", style: "feudal",
                capitalLon: 138.57, capitalLat: 35.66, capitalName: "甲府",
                anchors: [
                    // 1560 年以武田家控制的上原城为诹访据点。出处见 HistoricalAtlas/Coasts/SOURCES.md。
                    HistoricalAnchor(lon: 138.149006, lat: 36.008835, provinceName: "诹访", weight: 0.95),
                    HistoricalAnchor(lon: 138.20, lat: 36.56, provinceName: "海津", weight: 1.0),
                    HistoricalAnchor(lon: 137.97, lat: 36.24, provinceName: "松本", weight: 0.95),
                ],
                rulerName: "武田信玄", rulerTitle: "甲斐守",
                rulerMilitary: 96, rulerAdmin: 88, rulerDiplo: 86, rulerCharisma: 90,
                rulerTraits: ["Strategist", "Tactician", "Lawgiver"]
            ),
            HistoricalNationSpec(
                id: "uesugi", name: "上杉家", shortName: "上杉", color: "#2980B9",
                culture: "japanese", religion: "buddhism", polity: "Kingdom", style: "feudal",
                capitalLon: 138.20, capitalLat: 37.14, capitalName: "春日山",
                anchors: [
                    HistoricalAnchor(lon: 138.85, lat: 37.45, provinceName: "长冈", weight: 1.0),
                    HistoricalAnchor(lon: 139.33, lat: 37.95, provinceName: "新发田", weight: 1.0),
                    HistoricalAnchor(lon: 137.21, lat: 36.70, provinceName: "富山", weight: 0.95),
                ],
                rulerName: "长尾景虎", rulerTitle: "越后守",
                rulerMilitary: 98, rulerAdmin: 76, rulerDiplo: 72, rulerCharisma: 88,
                rulerTraits: ["Brave", "Just", "Tactician", "BattleHardened"]
            ),
            HistoricalNationSpec(
                id: "hojo", name: "北条家", shortName: "北条", color: "#1F618D",
                culture: "japanese", religion: "shinto", polity: "Kingdom", style: "feudal",
                capitalLon: 139.15, capitalLat: 35.25, capitalName: "小田原",
                anchors: [
                    HistoricalAnchor(lon: 139.75, lat: 35.69, provinceName: "江户", weight: 1.05),
                    HistoricalAnchor(lon: 139.49, lat: 35.92, provinceName: "川越", weight: 0.95),
                    HistoricalAnchor(lon: 140.22, lat: 35.72, provinceName: "佐仓", weight: 1.0),
                ],
                rulerName: "北条氏政", rulerTitle: "北条家当主",
                rulerMilitary: 80, rulerAdmin: 84, rulerDiplo: 78, rulerCharisma: 78,
                rulerTraits: ["Administrator", "Patient", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "mori", name: "毛利家", shortName: "毛利", color: "#27AE60",
                culture: "japanese", religion: "shinto", polity: "Kingdom", style: "feudal",
                capitalLon: 132.71, capitalLat: 34.67, capitalName: "吉田郡山",
                anchors: [
                    HistoricalAnchor(lon: 132.46, lat: 34.39, provinceName: "广岛", weight: 0.95),
                    HistoricalAnchor(lon: 131.47, lat: 34.18, provinceName: "山口", weight: 1.0),
                    HistoricalAnchor(lon: 133.36, lat: 34.49, provinceName: "福山", weight: 0.9),
                ],
                rulerName: "毛利元就", rulerTitle: "陆奥守",
                rulerMilitary: 90, rulerAdmin: 88, rulerDiplo: 94, rulerCharisma: 88,
                rulerTraits: ["Strategist", "MasterDiplomat", "Patient"]
            ),
            HistoricalNationSpec(
                id: "miyoshi", name: "三好家", shortName: "三好", color: "#D68910",
                culture: "japanese", religion: "buddhism", polity: "Kingdom", style: "feudal",
                capitalLon: 135.64, capitalLat: 34.72, capitalName: "饭盛山",
                anchors: [
                    HistoricalAnchor(lon: 135.48, lat: 34.57, provinceName: "堺港", weight: 0.90),
                    HistoricalAnchor(lon: 134.55, lat: 34.07, provinceName: "德岛", weight: 0.95),
                    HistoricalAnchor(lon: 134.69, lat: 34.84, provinceName: "姬路", weight: 0.95),
                    HistoricalAnchor(lon: 135.53, lat: 34.69, provinceName: "大坂", weight: 0.85),
                ],
                rulerName: "三好长庆", rulerTitle: "修理大夫",
                rulerMilitary: 84, rulerAdmin: 86, rulerDiplo: 82, rulerCharisma: 84,
                rulerTraits: ["Administrator", "Visionary"]
            ),
            HistoricalNationSpec(
                id: "shimazu", name: "岛津家", shortName: "岛津", color: "#34495E",
                culture: "japanese", religion: "shinto", polity: "Kingdom", style: "feudal",
                capitalLon: 130.56, capitalLat: 31.60, capitalName: "鹿儿岛",
                anchors: [
                    HistoricalAnchor(lon: 131.06, lat: 31.72, provinceName: "都城", weight: 0.95),
                    HistoricalAnchor(lon: 131.47, lat: 32.05, provinceName: "佐土原", weight: 0.95),
                ],
                rulerName: "岛津贵久", rulerTitle: "陆奥守",
                rulerMilitary: 88, rulerAdmin: 80, rulerDiplo: 76, rulerCharisma: 84,
                rulerTraits: ["Brave", "BattleHardened", "Veteran"]
            ),
            HistoricalNationSpec(
                id: "otomo", name: "大友家", shortName: "大友", color: "#E67E22",
                culture: "japanese", religion: "catholic", polity: "Kingdom", style: "feudal",
                capitalLon: 131.61, capitalLat: 33.24, capitalName: "府内",
                anchors: [
                    HistoricalAnchor(lon: 131.80, lat: 33.12, provinceName: "臼杵", weight: 0.9),
                    HistoricalAnchor(lon: 131.19, lat: 33.60, provinceName: "中津", weight: 0.9),
                    HistoricalAnchor(lon: 130.88, lat: 33.88, provinceName: "小仓", weight: 0.9),
                ],
                rulerName: "大友宗麟", rulerTitle: "丰后守",
                rulerMilitary: 78, rulerAdmin: 80, rulerDiplo: 86, rulerCharisma: 80,
                rulerTraits: ["Diplomatic", "SeaVision"]
            ),
            HistoricalNationSpec(
                id: "date", name: "伊达家", shortName: "伊达", color: "#16A085",
                culture: "japanese", religion: "shinto", polity: "Kingdom", style: "feudal",
                capitalLon: 140.11, capitalLat: 37.92, capitalName: "米泽",
                anchors: [
                    HistoricalAnchor(lon: 140.87, lat: 38.27, provinceName: "仙台", weight: 1.0),
                    HistoricalAnchor(lon: 140.43, lat: 37.59, provinceName: "二本松", weight: 0.9),
                    HistoricalAnchor(lon: 139.93, lat: 37.49, provinceName: "会津若松", weight: 0.95),
                ],
                rulerName: "伊达晴宗", rulerTitle: "奥州探题",
                rulerMilitary: 78, rulerAdmin: 78, rulerDiplo: 80, rulerCharisma: 78,
                rulerTraits: ["Ambitious", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "chosokabe", name: "长宗我部家", shortName: "长宗", color: "#2E7D32",
                culture: "japanese", religion: "shinto", polity: "Kingdom", style: "feudal",
                capitalLon: 133.62, capitalLat: 33.60, capitalName: "冈丰",
                anchors: [
                    HistoricalAnchor(lon: 133.53, lat: 33.56, provinceName: "高知", weight: 0.95),
                    HistoricalAnchor(lon: 132.77, lat: 33.84, provinceName: "松山", weight: 0.95),
                ],
                rulerName: "长宗我部国亲", rulerTitle: "宫内少辅",
                rulerMilitary: 82, rulerAdmin: 78, rulerDiplo: 74, rulerCharisma: 80,
                rulerTraits: ["Brave", "Ambitious"]
            ),
            HistoricalNationSpec(
                id: "asakura", name: "朝仓家", shortName: "朝仓", color: "#6C3483",
                culture: "japanese", religion: "buddhism", polity: "Kingdom", style: "feudal",
                capitalLon: 136.30, capitalLat: 36.00, capitalName: "一乘谷",
                anchors: [
                    HistoricalAnchor(lon: 136.07, lat: 35.65, provinceName: "敦贺", weight: 0.9),
                    HistoricalAnchor(lon: 136.66, lat: 36.56, provinceName: "金泽", weight: 0.95),
                    HistoricalAnchor(lon: 136.97, lat: 37.04, provinceName: "七尾", weight: 0.9),
                ],
                rulerName: "朝仓义景", rulerTitle: "左卫门督",
                rulerMilitary: 62, rulerAdmin: 74, rulerDiplo: 70, rulerCharisma: 72,
                rulerTraits: ["Scholar", "Patient"]
            ),
            HistoricalNationSpec(
                id: "saito", name: "斋藤家", shortName: "斋藤", color: "#B9770E",
                culture: "japanese", religion: "buddhism", polity: "Kingdom", style: "feudal",
                capitalLon: 136.78, capitalLat: 35.43, capitalName: "稻叶山",
                anchors: [
                    HistoricalAnchor(lon: 136.61, lat: 35.36, provinceName: "大垣", weight: 0.85),
                    HistoricalAnchor(lon: 137.25, lat: 36.15, provinceName: "高山", weight: 0.95),
                ],
                rulerName: "斋藤义龙", rulerTitle: "美浓守",
                rulerMilitary: 84, rulerAdmin: 74, rulerDiplo: 70, rulerCharisma: 76,
                rulerTraits: ["BattleHardened", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "ryuzoji", name: "龙造寺家", shortName: "龙造寺", color: "#4A6FA5",
                culture: "japanese", religion: "shinto", polity: "Kingdom", style: "feudal",
                capitalLon: 130.30, capitalLat: 33.26, capitalName: "佐贺",
                anchors: [
                    HistoricalAnchor(lon: 129.87, lat: 32.75, provinceName: "长崎", weight: 0.95),
                    HistoricalAnchor(lon: 130.71, lat: 32.80, provinceName: "熊本", weight: 0.95),
                    HistoricalAnchor(lon: 129.55, lat: 33.37, provinceName: "平户", weight: 0.9),
                ],
                rulerName: "龙造寺隆信", rulerTitle: "山城守",
                rulerMilitary: 86, rulerAdmin: 70, rulerDiplo: 68, rulerCharisma: 80,
                rulerTraits: ["Hawkish", "Brave", "Conqueror"]
            ),
            // v10.0.0 新增 10 家 1560 史实战国大名（共 24 家，AoH3 级超细令制国格局！）
            HistoricalNationSpec(
                id: "matsudaira", name: "松平家", shortName: "松平", color: "#2E86C1",
                culture: "japanese", religion: "buddhism", polity: "Kingdom", style: "feudal",
                capitalLon: 137.16, capitalLat: 34.95, capitalName: "冈崎",
                anchors: [
                    HistoricalAnchor(lon: 137.39, lat: 34.77, provinceName: "吉田", weight: 0.85),
                ],
                rulerName: "松平元康", rulerTitle: "藏人佐",
                rulerMilitary: 90, rulerAdmin: 94, rulerDiplo: 90, rulerCharisma: 88,
                rulerTraits: ["Patient", "Strategist", "Administrator", "Lawgiver"]
            ),
            HistoricalNationSpec(
                id: "ashikaga", name: "足利幕府", shortName: "足利", color: "#7D3C98",
                culture: "japanese", religion: "buddhism", polity: "Empire", style: "shogunate",
                capitalLon: 135.77, capitalLat: 35.01, capitalName: "京都",
                anchors: [
                    HistoricalAnchor(lon: 135.58, lat: 35.01, provinceName: "龟山", weight: 0.85),
                    HistoricalAnchor(lon: 135.13, lat: 35.30, provinceName: "福知山", weight: 0.85),
                ],
                rulerName: "足利义辉", rulerTitle: "征夷大将军",
                rulerMilitary: 88, rulerAdmin: 76, rulerDiplo: 82, rulerCharisma: 86,
                rulerTraits: ["Brave", "Just", "NaturalLeader"]
            ),
            HistoricalNationSpec(
                id: "azai", name: "浅井家", shortName: "浅井", color: "#1ABC9C",
                culture: "japanese", religion: "buddhism", polity: "Kingdom", style: "feudal",
                capitalLon: 136.28, capitalLat: 35.46, capitalName: "小谷",
                anchors: [
                    HistoricalAnchor(lon: 136.26, lat: 35.38, provinceName: "长滨", weight: 0.8),
                ],
                rulerName: "浅井长政", rulerTitle: "备前守",
                rulerMilitary: 84, rulerAdmin: 78, rulerDiplo: 80, rulerCharisma: 86,
                rulerTraits: ["Brave", "Just", "Charismatic"]
            ),
            HistoricalNationSpec(
                id: "rokkaku", name: "六角家", shortName: "六角", color: "#9B59B6",
                culture: "japanese", religion: "buddhism", polity: "Kingdom", style: "feudal",
                capitalLon: 136.16, capitalLat: 35.15, capitalName: "观音寺",
                anchors: [
                    HistoricalAnchor(lon: 136.13, lat: 34.77, provinceName: "上野伊贺", weight: 0.85),
                ],
                rulerName: "六角义贤", rulerTitle: "左京大夫",
                rulerMilitary: 76, rulerAdmin: 80, rulerDiplo: 82, rulerCharisma: 78,
                rulerTraits: ["Administrator", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "kitabatake", name: "北畠家", shortName: "北畠", color: "#D35400",
                culture: "japanese", religion: "shinto", polity: "Kingdom", style: "feudal",
                capitalLon: 136.32, capitalLat: 34.51, capitalName: "多艺御所",
                anchors: [
                    HistoricalAnchor(lon: 136.51, lat: 34.72, provinceName: "津城", weight: 0.85),
                    HistoricalAnchor(lon: 135.17, lat: 34.23, provinceName: "和歌山", weight: 0.95),
                    HistoricalAnchor(lon: 135.99, lat: 33.72, provinceName: "新宫", weight: 0.9),
                ],
                rulerName: "北畠具教", rulerTitle: "伊势国司",
                rulerMilitary: 88, rulerAdmin: 74, rulerDiplo: 76, rulerCharisma: 82,
                rulerTraits: ["Brave", "BattleHardened", "Scholar"]
            ),
            HistoricalNationSpec(
                id: "amago", name: "尼子家", shortName: "尼子", color: "#2471A3",
                culture: "japanese", religion: "shinto", polity: "Kingdom", style: "feudal",
                capitalLon: 133.19, capitalLat: 35.36, capitalName: "月山富田",
                anchors: [
                    HistoricalAnchor(lon: 134.24, lat: 35.50, provinceName: "鸟取", weight: 0.95),
                    HistoricalAnchor(lon: 133.33, lat: 35.43, provinceName: "米子", weight: 0.9),
                    HistoricalAnchor(lon: 134.83, lat: 35.30, provinceName: "竹田", weight: 0.85),
                ],
                rulerName: "尼子晴久", rulerTitle: "修理大夫",
                rulerMilitary: 84, rulerAdmin: 82, rulerDiplo: 78, rulerCharisma: 82,
                rulerTraits: ["BattleHardened", "Stubborn", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "ukita", name: "宇喜多家", shortName: "宇喜多", color: "#C0392B",
                culture: "japanese", religion: "buddhism", polity: "Kingdom", style: "feudal",
                capitalLon: 133.93, capitalLat: 34.66, capitalName: "冈山",
                anchors: [
                    HistoricalAnchor(lon: 134.00, lat: 35.07, provinceName: "津山", weight: 0.85),
                ],
                rulerName: "宇喜多直家", rulerTitle: "和泉守",
                rulerMilitary: 82, rulerAdmin: 86, rulerDiplo: 92, rulerCharisma: 80,
                rulerTraits: ["Strategist", "Ambitious", "MasterDiplomat"]
            ),
            HistoricalNationSpec(
                id: "satake", name: "佐竹家", shortName: "佐竹", color: "#5499C7",
                culture: "japanese", religion: "shinto", polity: "Kingdom", style: "feudal",
                capitalLon: 140.53, capitalLat: 36.54, capitalName: "太田",
                anchors: [
                    HistoricalAnchor(lon: 140.47, lat: 36.37, provinceName: "水户", weight: 0.9),
                    HistoricalAnchor(lon: 139.88, lat: 36.56, provinceName: "宇都宫", weight: 0.95),
                    HistoricalAnchor(lon: 140.21, lat: 37.13, provinceName: "白河", weight: 0.9),
                ],
                rulerName: "佐竹义昭", rulerTitle: "常陆介",
                rulerMilitary: 82, rulerAdmin: 82, rulerDiplo: 80, rulerCharisma: 82,
                rulerTraits: ["Veteran", "Patient", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "mogami", name: "最上家", shortName: "最上", color: "#5D6D7E",
                culture: "japanese", religion: "buddhism", polity: "Kingdom", style: "feudal",
                capitalLon: 140.34, capitalLat: 38.25, capitalName: "山形",
                anchors: [
                    HistoricalAnchor(lon: 139.83, lat: 38.73, provinceName: "庄内", weight: 0.95),
                    HistoricalAnchor(lon: 140.10, lat: 39.72, provinceName: "秋田", weight: 1.0),
                ],
                rulerName: "最上义守", rulerTitle: "出羽守",
                rulerMilitary: 76, rulerAdmin: 80, rulerDiplo: 84, rulerCharisma: 78,
                rulerTraits: ["Diplomatic", "Patient"]
            ),
            HistoricalNationSpec(
                id: "nanbu", name: "南部家", shortName: "南部", color: "#1E8449",
                culture: "japanese", religion: "shinto", polity: "Kingdom", style: "feudal",
                capitalLon: 141.26, capitalLat: 40.38, capitalName: "三户",
                anchors: [
                    HistoricalAnchor(lon: 141.49, lat: 40.51, provinceName: "八户", weight: 1.0),
                    HistoricalAnchor(lon: 140.46, lat: 40.60, provinceName: "弘前", weight: 1.0),
                ],
                rulerName: "南部晴政", rulerTitle: "大膳大夫",
                rulerMilitary: 84, rulerAdmin: 80, rulerDiplo: 76, rulerCharisma: 82,
                rulerTraits: ["Conqueror", "Brave", "CavalryTradition"]
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "imagawa", defenderId: "oda", casusBelli: "桶狭间之战 · 今川军进入尾张"),
            HistoricalWarSpec(attackerId: "matsudaira", defenderId: "oda", casusBelli: "松平元康随今川军攻丸根砦"),
            HistoricalWarSpec(attackerId: "takeda", defenderId: "uesugi", casusBelli: "川中岛合战 · 信浓争锋"),
            HistoricalWarSpec(attackerId: "mori", defenderId: "amago", casusBelli: "石见银山争夺 · 毛利与尼子交战"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "甲相骏三国同盟", memberIds: ["takeda", "hojo", "imagawa"]),
            HistoricalAllianceSpec(name: "越前北近江同盟", memberIds: ["asakura", "azai"]),
        ],
        openingVassals: [
            HistoricalVassalSpec(overlordId: "imagawa", vassalId: "matsudaira", tributeRate: 0.15),
        ],
        tags: ["日本战国", "桶狭间", "24家大名", "高精全图"],
        rebelMode: "historical",
        eraOverride: "gunpowder"
    )

    // 剧本 6：拿破仑欧陆 · 远征莫斯科（公元 1812 年 · 欧洲全图 · 10 国）
    private static let napoleon1812 = HistoricalScenario(
        id: "napoleon_1812",
        title: "拿破仑欧陆 · 远征莫斯科",
        subtitle: "法兰西帝国巅峰 · 大军东征",
        region: .europe,
        year: 1812,
        startMonth: 6,
        startDay: 24,
        eraName: "法兰西第一帝国",
        description: "1812年6月24日，法军主力开始越过涅曼河。普鲁士和奥地利依约派出辅助军。丹麦与法国结盟，仍与英国交战。法兰西第一帝国及其莱茵邦联、华沙大公国与意大利诸邦雄踞欧陆，大英帝国以制海权与西班牙半岛战线牵制法军，俄、奥、普、奥斯曼与北欧诸王各自博弈。英国乔治三世在位，威尔士亲王乔治摄政，利物浦伯爵组阁。葡萄牙女王玛丽亚一世与摄政王若昂的宫廷在里约热内卢。瑞典国王卡尔十三世在位，王储卡尔·约翰（贝尔纳多特）主持政务。",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 260,
        nations: [
            HistoricalNationSpec(
                id: "france", name: "法兰西第一帝国", shortName: "法", color: "#2557A7",
                culture: "french", religion: "catholic", polity: "Empire", style: "empire",
                capitalLon: 2.3, capitalLat: 48.9, capitalName: "巴黎",
                anchors: [
                    HistoricalAnchor(lon: 4.8, lat: 45.8, provinceName: "里昂", weight: 1.25),
                    HistoricalAnchor(lon: 5.4, lat: 43.3, provinceName: "马赛", weight: 1.2),
                    HistoricalAnchor(lon: -0.6, lat: 44.8, provinceName: "波尔多", weight: 1.25),
                    HistoricalAnchor(lon: 4.4, lat: 50.8, provinceName: "布鲁塞尔", weight: 1.15),
                    HistoricalAnchor(lon: 4.9, lat: 52.4, provinceName: "阿姆斯特丹", weight: 1.15),
                    HistoricalAnchor(lon: 8.7, lat: 50.1, provinceName: "法兰克福", weight: 1.2),
                    HistoricalAnchor(lon: 11.6, lat: 48.1, provinceName: "慕尼黑", weight: 1.1),
                    HistoricalAnchor(lon: 9.2, lat: 45.5, provinceName: "米兰", weight: 1.2),
                    HistoricalAnchor(lon: 12.5, lat: 41.9, provinceName: "罗马", weight: 1.25),
                    HistoricalAnchor(lon: 14.3, lat: 40.8, provinceName: "那不勒斯", weight: 1.2),
                    HistoricalAnchor(lon: 21.0, lat: 52.2, provinceName: "华沙", weight: 1.2),
                    HistoricalAnchor(lon: 9.0, lat: 42.2, provinceName: "阿雅克肖", weight: 1.1),
                ],
                rulerName: "拿破仑·波拿巴", rulerTitle: "皇帝",
                rulerMilitary: 99, rulerAdmin: 92, rulerDiplo: 82, rulerCharisma: 96,
                rulerTraits: ["Genius", "Strategist", "Conqueror", "Lawgiver"]
            ),
            HistoricalNationSpec(
                id: "russia", name: "俄罗斯帝国", shortName: "俄", color: "#2D7D4F",
                culture: "slavic", religion: "orthodox", polity: "Empire", style: "tsardom",
                capitalLon: 30.3, capitalLat: 59.9, capitalName: "圣彼得堡",
                anchors: [
                    HistoricalAnchor(lon: 37.6, lat: 55.8, provinceName: "莫斯科", weight: 1.5),
                    HistoricalAnchor(lon: 30.5, lat: 50.4, provinceName: "基辅", weight: 1.35),
                    HistoricalAnchor(lon: 27.6, lat: 53.9, provinceName: "明斯克", weight: 1.25),
                    HistoricalAnchor(lon: 32.0, lat: 54.8, provinceName: "斯摩棱斯克", weight: 1.3),
                    HistoricalAnchor(lon: 46.0, lat: 55.8, provinceName: "喀山", weight: 1.6),
                    HistoricalAnchor(lon: 30.7, lat: 46.5, provinceName: "敖德萨", weight: 1.25),
                    HistoricalAnchor(lon: 24.93545, lat: 60.16952, provinceName: "赫尔辛福斯", weight: 1.35),
                    HistoricalAnchor(lon: 24.1, lat: 56.9, provinceName: "里加", weight: 1.15),
                    HistoricalAnchor(lon: 39.7, lat: 47.2, provinceName: "顿河畔罗斯托夫", weight: 1.5),
                    HistoricalAnchor(lon: 44.8, lat: 41.7, provinceName: "第比利斯", weight: 1.35),
                ],
                rulerName: "亚历山大一世", rulerTitle: "沙皇",
                rulerMilitary: 80, rulerAdmin: 82, rulerDiplo: 88, rulerCharisma: 86,
                rulerTraits: ["Diplomatic", "Patient", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "britain", name: "大不列颠及爱尔兰联合王国", shortName: "英", color: "#C63637",
                culture: "english", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: -0.1, capitalLat: 51.5, capitalName: "伦敦",
                anchors: [
                    HistoricalAnchor(lon: -3.2, lat: 55.9, provinceName: "爱丁堡", weight: 1.25),
                    HistoricalAnchor(lon: -2.2, lat: 53.5, provinceName: "曼彻斯特", weight: 1.15),
                    HistoricalAnchor(lon: -6.3, lat: 53.3, provinceName: "都柏林", weight: 1.3),
                    HistoricalAnchor(lon: 13.4, lat: 38.1, provinceName: "巴勒莫", weight: 1.15),
                    HistoricalAnchor(lon: 9.1, lat: 39.2, provinceName: "卡利亚里", weight: 1.1),
                ],
                rulerName: "乔治三世", rulerTitle: "英国国王",
                rulerMilitary: 58, rulerAdmin: 60, rulerDiplo: 64, rulerCharisma: 74,
                rulerTraits: ["Patient"],
                headOfGovernment: "罗伯特·詹金逊", headOfGovernmentTitle: "首相·利物浦伯爵"
            ),
            HistoricalNationSpec(
                id: "austria", name: "奥地利帝国", shortName: "奥", color: "#D9A726",
                culture: "german", religion: "catholic", polity: "Empire", style: "empire",
                capitalLon: 16.4, capitalLat: 48.2, capitalName: "维也纳",
                anchors: [
                    HistoricalAnchor(lon: 14.4, lat: 50.1, provinceName: "布拉格", weight: 1.1),
                    HistoricalAnchor(lon: 19.0, lat: 47.5, provinceName: "布达佩斯", weight: 1.25),
                    HistoricalAnchor(lon: 19.9, lat: 50.1, provinceName: "克拉科夫", weight: 1.05),
                    HistoricalAnchor(lon: 12.3, lat: 45.4, provinceName: "威尼斯", weight: 1.0),
                    HistoricalAnchor(lon: 23.6, lat: 46.8, provinceName: "克卢日", weight: 1.15),
                ],
                rulerName: "弗朗茨一世", rulerTitle: "皇帝",
                rulerMilitary: 70, rulerAdmin: 80, rulerDiplo: 88, rulerCharisma: 76,
                rulerTraits: ["MasterDiplomat", "Patient"]
            ),
            HistoricalNationSpec(
                id: "prussia", name: "普鲁士王国", shortName: "普", color: "#465362",
                culture: "german", religion: "protestant", polity: "Kingdom", style: "absolute",
                capitalLon: 13.4, capitalLat: 52.5, capitalName: "柏林",
                anchors: [
                    HistoricalAnchor(lon: 20.5, lat: 54.7, provinceName: "柯尼斯堡", weight: 1.1),
                    HistoricalAnchor(lon: 17.0, lat: 51.1, provinceName: "布雷斯劳", weight: 1.05),
                    HistoricalAnchor(lon: 14.6, lat: 53.4, provinceName: "什切青", weight: 1.0),
                ],
                rulerName: "腓特烈·威廉三世", rulerTitle: "国王",
                rulerMilitary: 76, rulerAdmin: 78, rulerDiplo: 72, rulerCharisma: 72,
                rulerTraits: ["Reformer", "Veteran"]
            ),
            HistoricalNationSpec(
                id: "spain", name: "西班牙王国", shortName: "西", color: "#E09F1F",
                culture: "spanish", religion: "catholic", polity: "Kingdom", style: "constitutional",
                capitalLon: -6.29, capitalLat: 36.53, capitalName: "加的斯",
                anchors: [
                    HistoricalAnchor(lon: -3.7, lat: 40.4, provinceName: "马德里", weight: 1.15),
                    HistoricalAnchor(lon: -6.0, lat: 37.4, provinceName: "塞维利亚", weight: 1.2),
                    HistoricalAnchor(lon: 2.2, lat: 41.4, provinceName: "巴塞罗那", weight: 1.1),
                    HistoricalAnchor(lon: -0.4, lat: 39.5, provinceName: "瓦伦西亚", weight: 1.1),
                    HistoricalAnchor(lon: -5.6, lat: 42.6, provinceName: "莱昂", weight: 1.15),
                ],
                rulerName: "加的斯摄政团", rulerTitle: "最高摄政委员会",
                rulerMilitary: 66, rulerAdmin: 64, rulerDiplo: 70, rulerCharisma: 72,
                rulerTraits: ["Brave", "Stubborn"],
                headOfGovernment: "华金·德·莫斯奎拉", headOfGovernmentTitle: "摄政主席"
            ),
            HistoricalNationSpec(
                id: "portugal", name: "葡萄牙王国", shortName: "葡", color: "#1E8449",
                culture: "portuguese", religion: "catholic", polity: "Kingdom", style: "absolute",
                capitalLon: -9.1498, capitalLat: 38.72509, capitalName: "里斯本",
                anchors: [
                    HistoricalAnchor(lon: -8.6, lat: 41.1, provinceName: "波尔图", weight: 0.9),
                    HistoricalAnchor(lon: -8.0, lat: 37.0, provinceName: "法鲁", weight: 0.85),
                ],
                rulerName: "玛丽亚一世", rulerTitle: "葡萄牙女王",
                rulerMilitary: 52, rulerAdmin: 60, rulerDiplo: 65, rulerCharisma: 72,
                rulerTraits: ["Patient"],
                headOfGovernment: "若昂", headOfGovernmentTitle: "摄政王"
            ),
            HistoricalNationSpec(
                id: "ottoman", name: "奥斯曼帝国", shortName: "奥斯曼", color: "#196F3D",
                culture: "turkic", religion: "islam", polity: "Kingdom", style: "sultanate",
                capitalLon: 28.9, capitalLat: 41.0, capitalName: "君士坦丁堡",
                anchors: [
                    HistoricalAnchor(lon: 23.3, lat: 42.7, provinceName: "索菲亚", weight: 1.2),
                    HistoricalAnchor(lon: 23.7, lat: 38.0, provinceName: "雅典", weight: 1.25),
                    HistoricalAnchor(lon: 20.5, lat: 44.8, provinceName: "贝尔格莱德", weight: 1.15),
                    HistoricalAnchor(lon: 32.9, lat: 39.9, provinceName: "安卡拉", weight: 1.45),
                    HistoricalAnchor(lon: 27.1, lat: 38.4, provinceName: "伊兹密尔", weight: 1.25),
                    HistoricalAnchor(lon: 39.7, lat: 41.0, provinceName: "特拉布宗", weight: 1.35),
                    HistoricalAnchor(lon: 25.1, lat: 35.3, provinceName: "伊拉克利翁", weight: 1.15),
                    HistoricalAnchor(lon: 10.2, lat: 36.8, provinceName: "突尼斯", weight: 1.4),
                    HistoricalAnchor(lon: 3.0, lat: 36.7, provinceName: "阿尔及尔", weight: 1.45),
                ],
                rulerName: "马哈茂德二世", rulerTitle: "苏丹",
                rulerMilitary: 76, rulerAdmin: 82, rulerDiplo: 76, rulerCharisma: 80,
                rulerTraits: ["Reformer", "IronFist"]
            ),
            HistoricalNationSpec(
                id: "sweden", name: "瑞典王国", shortName: "瑞", color: "#2874A6",
                culture: "norse", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: 18.1, capitalLat: 59.3, capitalName: "斯德哥尔摩",
                anchors: [
                    HistoricalAnchor(lon: 12.0, lat: 57.7, provinceName: "哥德堡", weight: 1.15),
                    HistoricalAnchor(lon: 20.3, lat: 63.8, provinceName: "于默奥", weight: 1.35),
                ],
                rulerName: "卡尔十三世", rulerTitle: "瑞典国王",
                rulerMilitary: 72, rulerAdmin: 64, rulerDiplo: 72, rulerCharisma: 70,
                rulerTraits: ["NavalMastery"],
                headOfGovernment: "卡尔·约翰", headOfGovernmentTitle: "主持政务的王储"
            ),
            HistoricalNationSpec(
                id: "denmark", name: "丹麦-挪威", shortName: "丹", color: "#A93226",
                culture: "norse", religion: "protestant", polity: "Kingdom", style: "absolute",
                capitalLon: 12.56553, capitalLat: 55.67594, capitalName: "哥本哈根",
                anchors: [
                    HistoricalAnchor(lon: 10.74609, lat: 59.91273, provinceName: "克里斯蒂安尼亚", weight: 1.25),
                    HistoricalAnchor(lon: 5.3, lat: 60.4, provinceName: "卑尔根", weight: 1.2),
                    HistoricalAnchor(lon: 10.4, lat: 63.4, provinceName: "特隆赫姆", weight: 1.3),
                ],
                rulerName: "弗雷德里克六世", rulerTitle: "国王",
                rulerMilitary: 68, rulerAdmin: 76, rulerDiplo: 70, rulerCharisma: 72,
                rulerTraits: ["NavalMastery", "Patient"]
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "france", defenderId: "russia", casusBelli: "1812俄法战争 · 远征莫斯科"),
            HistoricalWarSpec(attackerId: "france", defenderId: "britain", casusBelli: "拿破仑战争 · 欧陆封锁"),
            HistoricalWarSpec(attackerId: "france", defenderId: "spain", casusBelli: "伊比利亚半岛战争"),
            HistoricalWarSpec(attackerId: "france", defenderId: "portugal", casusBelli: "半岛战争中的英葡联军"),
            HistoricalWarSpec(attackerId: "denmark", defenderId: "britain", casusBelli: "1807 年以来的丹英海上战争"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "半岛抗法同盟", memberIds: ["britain", "portugal", "spain"]),
            HistoricalAllianceSpec(name: "法丹同盟", memberIds: ["france", "denmark"]),
        ],
        tags: ["拿破仑", "欧洲", "近代", "列强"],
        rebelMode: "historical",
        eraOverride: "gunpowder"
    )

    // 剧本 7：第一次世界大战 · 欧陆炮火（公元 1914 年 8 月 · 欧洲精图 · 20 国细化）
    private static let ww1_1914 = HistoricalScenario(
        id: "ww1_1914",
        title: "第一次世界大战 · 欧陆炮火",
        subtitle: "1914年8月 · 同盟国 vs 协约国 · 20国欧洲精图",
        region: .europe,
        year: 1914,
        startMonth: 8,
        startDay: 1,
        eraName: "一战欧洲",
        description: "1914年8月1日，奥匈与塞尔维亚已在交战，德国向俄国宣战。法国总动员，比利时仍保持中立。德国是否经比利时进军，关系到英国会不会卷入欧洲大战。",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 310,
        nations: [
            HistoricalNationSpec(
                id: "germany", name: "德意志帝国", shortName: "德", color: "#4A5568",
                culture: "german", religion: "protestant", polity: "Empire", style: "dualMonarchy",
                capitalLon: 13.4, capitalLat: 52.5, capitalName: "柏林",
                anchors: [
                    HistoricalAnchor(lon: 11.6, lat: 48.1, provinceName: "慕尼黑", weight: 1.05),
                    HistoricalAnchor(lon: 10.0, lat: 53.5, provinceName: "汉堡", weight: 1.05),
                    HistoricalAnchor(lon: 7.0, lat: 50.9, provinceName: "科隆", weight: 1.0),
                    HistoricalAnchor(lon: 7.75, lat: 48.58, provinceName: "斯特拉斯堡", weight: 0.9),
                    HistoricalAnchor(lon: 20.5, lat: 54.7, provinceName: "柯尼斯堡", weight: 1.05),
                    HistoricalAnchor(lon: 17.0, lat: 51.1, provinceName: "布雷斯劳", weight: 1.0),
                    HistoricalAnchor(lon: 16.9, lat: 52.4, provinceName: "波森", weight: 0.95),
                    HistoricalAnchor(lon: 18.6, lat: 54.3, provinceName: "但泽", weight: 0.95),
                ],
                rulerName: "威廉二世", rulerTitle: "德皇",
                rulerMilitary: 84, rulerAdmin: 82, rulerDiplo: 66, rulerCharisma: 80,
                rulerTraits: ["Hawkish", "Ambitious", "NavalMastery"],
                headOfGovernment: "特奥巴尔德·冯·贝特曼-霍尔韦格", headOfGovernmentTitle: "帝国宰相"
            ),
            HistoricalNationSpec(
                id: "austria_hungary", name: "奥匈帝国", shortName: "奥匈", color: "#D4A017",
                culture: "german", religion: "catholic", polity: "Empire", style: "dualMonarchy",
                capitalLon: 16.4, capitalLat: 48.2, capitalName: "维也纳",
                anchors: [
                    HistoricalAnchor(lon: 19.0, lat: 47.5, provinceName: "布达佩斯", weight: 1.15),
                    HistoricalAnchor(lon: 14.4, lat: 50.1, provinceName: "布拉格", weight: 1.05),
                    HistoricalAnchor(lon: 19.9, lat: 50.1, provinceName: "克拉科夫", weight: 1.0),
                    HistoricalAnchor(lon: 24.0, lat: 49.8, provinceName: "伦贝格", weight: 1.0),
                    HistoricalAnchor(lon: 16.0, lat: 45.8, provinceName: "萨格勒布", weight: 0.95),
                    HistoricalAnchor(lon: 18.4, lat: 43.9, provinceName: "萨拉热窝", weight: 0.95),
                    HistoricalAnchor(lon: 23.6, lat: 46.8, provinceName: "克卢日", weight: 1.0),
                    HistoricalAnchor(lon: 13.8, lat: 45.65, provinceName: "的里雅斯特", weight: 0.9),
                ],
                rulerName: "弗朗茨·约瑟夫", rulerTitle: "皇帝",
                rulerMilitary: 72, rulerAdmin: 76, rulerDiplo: 74, rulerCharisma: 78,
                rulerTraits: ["Patient", "Just"]
            ),
            HistoricalNationSpec(
                id: "ottoman", name: "奥斯曼帝国", shortName: "奥斯曼", color: "#C25B3E",
                culture: "turkic", religion: "islam", polity: "Kingdom", style: "sultanate",
                capitalLon: 28.9, capitalLat: 41.0, capitalName: "君士坦丁堡",
                anchors: [
                    HistoricalAnchor(lon: 32.9, lat: 39.9, provinceName: "安卡拉", weight: 1.25),
                    HistoricalAnchor(lon: 27.1, lat: 38.4, provinceName: "伊兹密尔", weight: 1.15),
                    HistoricalAnchor(lon: 35.3, lat: 37.0, provinceName: "阿达纳", weight: 1.2),
                    HistoricalAnchor(lon: 41.3, lat: 39.9, provinceName: "埃尔祖鲁姆", weight: 1.3),
                    HistoricalAnchor(lon: 36.3, lat: 33.5, provinceName: "大马士革", weight: 1.2),
                ],
                rulerName: "穆罕默德五世", rulerTitle: "苏丹",
                rulerMilitary: 68, rulerAdmin: 66, rulerDiplo: 68, rulerCharisma: 70,
                rulerTraits: ["Veteran", "Patient"]
            ),
            HistoricalNationSpec(
                id: "britain", name: "大英帝国", shortName: "英", color: "#C63637",
                culture: "english", religion: "protestant", polity: "Federation", style: "union",
                capitalLon: -0.1, capitalLat: 51.5, capitalName: "伦敦",
                anchors: [
                    HistoricalAnchor(lon: -3.2, lat: 55.9, provinceName: "爱丁堡", weight: 1.25),
                    HistoricalAnchor(lon: -2.2, lat: 53.5, provinceName: "曼彻斯特", weight: 1.15),
                    HistoricalAnchor(lon: -6.26, lat: 53.35, provinceName: "都柏林", weight: 1.25),
                    HistoricalAnchor(lon: -5.9, lat: 54.6, provinceName: "贝尔法斯特", weight: 1.0),
                    HistoricalAnchor(lon: 33.4, lat: 35.2, provinceName: "尼科西亚", weight: 1.0),
                ],
                rulerName: "乔治五世", rulerTitle: "国王",
                rulerMilitary: 82, rulerAdmin: 88, rulerDiplo: 90, rulerCharisma: 86,
                rulerTraits: ["NavalMastery", "SeaVision", "Financier"],
                headOfGovernment: "赫伯特·亨利·阿斯奎斯", headOfGovernmentTitle: "首相"
            ),
            HistoricalNationSpec(
                id: "france", name: "法兰西第三共和国", shortName: "法", color: "#2B5C9E",
                culture: "french", religion: "catholic", polity: "Republic", style: "parliamentary",
                capitalLon: 2.3, capitalLat: 48.9, capitalName: "巴黎",
                anchors: [
                    HistoricalAnchor(lon: 4.8, lat: 45.8, provinceName: "里昂", weight: 1.15),
                    HistoricalAnchor(lon: 5.4, lat: 43.3, provinceName: "马赛", weight: 1.15),
                    HistoricalAnchor(lon: -0.6, lat: 44.8, provinceName: "波尔多", weight: 1.2),
                    HistoricalAnchor(lon: 3.1, lat: 50.6, provinceName: "里尔", weight: 0.9),
                    HistoricalAnchor(lon: 5.4, lat: 49.16, provinceName: "凡尔登", weight: 0.9),
                    HistoricalAnchor(lon: 3.0, lat: 36.7, provinceName: "阿尔及尔", weight: 1.4),
                    HistoricalAnchor(lon: 10.2, lat: 36.8, provinceName: "突尼斯", weight: 1.25),
                ],
                rulerName: "雷蒙·普恩加莱", rulerTitle: "总统",
                rulerMilitary: 78, rulerAdmin: 82, rulerDiplo: 84, rulerCharisma: 80,
                rulerTraits: ["BattleHardened", "Diplomatic"],
                headOfGovernment: "勒内·维维亚尼", headOfGovernmentTitle: "总理"
            ),
            HistoricalNationSpec(
                id: "russia", name: "俄罗斯帝国", shortName: "俄", color: "#2E8B57",
                culture: "slavic", religion: "orthodox", polity: "Empire", style: "tsardom",
                capitalLon: 30.3, capitalLat: 59.9, capitalName: "圣彼得堡",
                anchors: [
                    HistoricalAnchor(lon: 37.6, lat: 55.8, provinceName: "莫斯科", weight: 1.5),
                    HistoricalAnchor(lon: 21.0, lat: 52.2, provinceName: "华沙", weight: 1.1),
                    HistoricalAnchor(lon: 24.93545, lat: 60.16952, provinceName: "赫尔辛福斯", weight: 1.3),
                    HistoricalAnchor(lon: 24.1, lat: 56.9, provinceName: "里加", weight: 1.1),
                    HistoricalAnchor(lon: 27.6, lat: 53.9, provinceName: "明斯克", weight: 1.2),
                    HistoricalAnchor(lon: 30.5, lat: 50.4, provinceName: "基辅", weight: 1.3),
                    HistoricalAnchor(lon: 30.7, lat: 46.5, provinceName: "敖德萨", weight: 1.2),
                    HistoricalAnchor(lon: 44.5, lat: 48.7, provinceName: "察里津", weight: 1.55),
                    HistoricalAnchor(lon: 44.8, lat: 41.7, provinceName: "第比利斯", weight: 1.4),
                    HistoricalAnchor(lon: 40.5, lat: 64.5, provinceName: "阿尔汉格尔斯克", weight: 1.6),
                ],
                rulerName: "尼古拉二世", rulerTitle: "沙皇",
                rulerMilitary: 68, rulerAdmin: 64, rulerDiplo: 72, rulerCharisma: 74,
                rulerTraits: ["Stubborn", "Just"],
                headOfGovernment: "伊万·戈列梅金", headOfGovernmentTitle: "大臣会议主席"
            ),
            HistoricalNationSpec(
                id: "italy", name: "意大利王国", shortName: "意", color: "#3E8E41",
                culture: "italian", religion: "catholic", polity: "Kingdom", style: "constitutional",
                capitalLon: 12.5, capitalLat: 41.9, capitalName: "罗马",
                anchors: [
                    HistoricalAnchor(lon: 9.2, lat: 45.5, provinceName: "米兰", weight: 1.05),
                    HistoricalAnchor(lon: 12.3, lat: 45.4, provinceName: "威尼斯", weight: 0.95),
                    HistoricalAnchor(lon: 14.3, lat: 40.8, provinceName: "那不勒斯", weight: 1.1),
                    HistoricalAnchor(lon: 13.4, lat: 38.1, provinceName: "巴勒莫", weight: 1.15),
                ],
                rulerName: "维托里奥·埃马努埃莱三世", rulerTitle: "国王",
                rulerMilitary: 70, rulerAdmin: 74, rulerDiplo: 78, rulerCharisma: 74,
                rulerTraits: ["Diplomatic", "Patient"],
                headOfGovernment: "安东尼奥·萨兰德拉", headOfGovernmentTitle: "首相"
            ),
            HistoricalNationSpec(
                id: "serbia", name: "塞尔维亚王国", shortName: "塞", color: "#6A5ACD",
                culture: "slavic", religion: "orthodox", polity: "Kingdom", style: "constitutional",
                capitalLon: 20.46, capitalLat: 44.82, capitalName: "贝尔格莱德",
                anchors: [
                    HistoricalAnchor(lon: 21.9, lat: 43.3, provinceName: "尼什", weight: 0.85),
                    HistoricalAnchor(lon: 21.4, lat: 42.0, provinceName: "斯科普里", weight: 0.85),
                ],
                rulerName: "彼得一世", rulerTitle: "国王",
                rulerMilitary: 82, rulerAdmin: 76, rulerDiplo: 78, rulerCharisma: 86,
                rulerTraits: ["Brave", "BattleHardened", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "belgium", name: "比利时王国", shortName: "比", color: "#B87A3D",
                culture: "french", religion: "catholic", polity: "Kingdom", style: "constitutional",
                capitalLon: 4.35, capitalLat: 50.85, capitalName: "布鲁塞尔",
                anchors: [
                    HistoricalAnchor(lon: 4.4, lat: 51.2, provinceName: "安特卫普", weight: 0.72),
                    HistoricalAnchor(lon: 5.57, lat: 50.63, provinceName: "列日", weight: 0.72),
                ],
                rulerName: "阿尔贝一世", rulerTitle: "国王",
                rulerMilitary: 84, rulerAdmin: 80, rulerDiplo: 82, rulerCharisma: 88,
                rulerTraits: ["Brave", "Beloved", "Just"]
            ),
            HistoricalNationSpec(
                id: "netherlands", name: "荷兰王国", shortName: "荷", color: "#E67E22",
                culture: "dutch", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: 4.9, capitalLat: 52.4, capitalName: "阿姆斯特丹",
                anchors: [
                    HistoricalAnchor(lon: 4.5, lat: 51.9, provinceName: "鹿特丹", weight: 0.78),
                    HistoricalAnchor(lon: 6.6, lat: 53.2, provinceName: "格罗宁根", weight: 0.78),
                ],
                rulerName: "威廉明娜", rulerTitle: "女王",
                rulerMilitary: 64, rulerAdmin: 86, rulerDiplo: 84, rulerCharisma: 88,
                rulerTraits: ["Financier", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "luxembourg", name: "卢森堡大公国", shortName: "卢", color: "#5DADE2",
                culture: "french", religion: "catholic", polity: "Kingdom", style: "principality",
                capitalLon: 6.13, capitalLat: 49.61, capitalName: "卢森堡",
                anchors: [],
                rulerName: "玛丽-阿德莱德", rulerTitle: "女大公",
                rulerMilitary: 50, rulerAdmin: 76, rulerDiplo: 80, rulerCharisma: 80,
                rulerTraits: ["Dovish", "Patient"]
            ),
            HistoricalNationSpec(
                id: "switzerland", name: "瑞士联邦", shortName: "瑞士", color: "#D93838",
                culture: "german", religion: "protestant", polity: "Federation", style: "confederation",
                capitalLon: 7.45, capitalLat: 46.95, capitalName: "伯尔尼",
                anchors: [
                    HistoricalAnchor(lon: 8.54, lat: 47.37, provinceName: "苏黎世", weight: 0.72),
                    HistoricalAnchor(lon: 6.14, lat: 46.20, provinceName: "日内瓦", weight: 0.72),
                ],
                rulerName: "阿图尔·霍夫曼", rulerTitle: "瑞士联邦主席",
                rulerMilitary: 55, rulerAdmin: 88, rulerDiplo: 88, rulerCharisma: 80,
                rulerTraits: ["Patient", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "spain", name: "西班牙王国", shortName: "西", color: "#E2B13C",
                culture: "spanish", religion: "catholic", polity: "Kingdom", style: "constitutional",
                capitalLon: -3.7, capitalLat: 40.4, capitalName: "马德里",
                anchors: [
                    HistoricalAnchor(lon: 2.2, lat: 41.4, provinceName: "巴塞罗那", weight: 1.1),
                    HistoricalAnchor(lon: -6.0, lat: 37.4, provinceName: "塞维利亚", weight: 1.15),
                    HistoricalAnchor(lon: -0.4, lat: 39.5, provinceName: "瓦伦西亚", weight: 1.05),
                ],
                rulerName: "阿方索十三世", rulerTitle: "国王",
                rulerMilitary: 66, rulerAdmin: 72, rulerDiplo: 78, rulerCharisma: 76,
                rulerTraits: ["Dovish", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "portugal", name: "葡萄牙共和国", shortName: "葡", color: "#2D7A4F",
                culture: "portuguese", religion: "catholic", polity: "Republic", style: "presidential",
                capitalLon: -9.14, capitalLat: 38.72, capitalName: "里斯本",
                anchors: [
                    HistoricalAnchor(lon: -8.61, lat: 41.15, provinceName: "波尔图", weight: 0.85),
                ],
                rulerName: "曼努埃尔·德·阿里亚加", rulerTitle: "总统",
                rulerMilitary: 64, rulerAdmin: 74, rulerDiplo: 78, rulerCharisma: 74,
                rulerTraits: ["Diplomatic", "Patient"]
            ),
            HistoricalNationSpec(
                id: "sweden", name: "瑞典王国", shortName: "瑞", color: "#2E75B6",
                culture: "norse", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: 18.1, capitalLat: 59.3, capitalName: "斯德哥尔摩",
                anchors: [
                    HistoricalAnchor(lon: 12.0, lat: 57.7, provinceName: "哥德堡", weight: 1.05),
                    HistoricalAnchor(lon: 20.3, lat: 63.8, provinceName: "于默奥", weight: 1.25),
                ],
                rulerName: "古斯塔夫五世", rulerTitle: "国王",
                rulerMilitary: 64, rulerAdmin: 82, rulerDiplo: 84, rulerCharisma: 80,
                rulerTraits: ["Dovish", "Financier"]
            ),
            HistoricalNationSpec(
                id: "norway", name: "挪威王国", shortName: "挪", color: "#9E3B3B",
                culture: "norse", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: 10.74609, capitalLat: 59.91273, capitalName: "克里斯蒂安尼亚",
                anchors: [
                    HistoricalAnchor(lon: 5.3, lat: 60.4, provinceName: "卑尔根", weight: 1.1),
                    HistoricalAnchor(lon: 10.4, lat: 63.4, provinceName: "特隆赫姆", weight: 1.2),
                ],
                rulerName: "哈康七世", rulerTitle: "国王",
                rulerMilitary: 68, rulerAdmin: 78, rulerDiplo: 80, rulerCharisma: 84,
                rulerTraits: ["Just", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "denmark", name: "丹麦王国", shortName: "丹", color: "#B83B4B",
                culture: "norse", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: 12.56553, capitalLat: 55.67594, capitalName: "哥本哈根",
                anchors: [
                    HistoricalAnchor(lon: 10.21, lat: 56.16, provinceName: "奥胡斯", weight: 0.78),
                ],
                rulerName: "克里斯蒂安十世", rulerTitle: "国王",
                rulerMilitary: 62, rulerAdmin: 80, rulerDiplo: 82, rulerCharisma: 84,
                rulerTraits: ["Dovish", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "romania", name: "罗马尼亚王国", shortName: "罗", color: "#C9A227",
                culture: "roman", religion: "orthodox", polity: "Kingdom", style: "constitutional",
                capitalLon: 26.1, capitalLat: 44.4, capitalName: "布加勒斯特",
                anchors: [
                    HistoricalAnchor(lon: 28.6, lat: 44.2, provinceName: "康斯坦察", weight: 0.9),
                    HistoricalAnchor(lon: 27.6, lat: 47.2, provinceName: "雅西", weight: 0.9),
                ],
                rulerName: "卡罗尔一世", rulerTitle: "国王",
                rulerMilitary: 74, rulerAdmin: 80, rulerDiplo: 80, rulerCharisma: 78,
                rulerTraits: ["Veteran", "Patient"]
            ),
            HistoricalNationSpec(
                id: "bulgaria", name: "保加利亚王国", shortName: "保", color: "#9A7D3A",
                culture: "slavic", religion: "orthodox", polity: "Kingdom", style: "absolute",
                capitalLon: 23.32, capitalLat: 42.70, capitalName: "索菲亚",
                anchors: [
                    HistoricalAnchor(lon: 24.75, lat: 42.14, provinceName: "普罗夫迪夫", weight: 0.85),
                    HistoricalAnchor(lon: 27.91, lat: 43.21, provinceName: "瓦尔纳", weight: 0.82),
                ],
                rulerName: "斐迪南一世", rulerTitle: "沙皇",
                rulerMilitary: 72, rulerAdmin: 76, rulerDiplo: 78, rulerCharisma: 74,
                rulerTraits: ["Ambitious", "Hawkish"]
            ),
            HistoricalNationSpec(
                id: "greece", name: "希腊王国", shortName: "希", color: "#4DA6E0",
                culture: "greek", religion: "orthodox", polity: "Kingdom", style: "dualMonarchy",
                capitalLon: 23.7, capitalLat: 38.0, capitalName: "雅典",
                anchors: [
                    HistoricalAnchor(lon: 22.9, lat: 40.6, provinceName: "塞萨洛尼基", weight: 0.95),
                    HistoricalAnchor(lon: 25.1, lat: 35.3, provinceName: "伊拉克利翁", weight: 1.05),
                ],
                rulerName: "康斯坦丁一世", rulerTitle: "国王",
                rulerMilitary: 78, rulerAdmin: 74, rulerDiplo: 76, rulerCharisma: 80,
                rulerTraits: ["Veteran", "BattleHardened"]
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "germany", defenderId: "russia", casusBelli: "八月炮火 · 东线宣战"),
            HistoricalWarSpec(attackerId: "austria_hungary", defenderId: "serbia", casusBelli: "七月危机 · 巴尔干战火"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "德奥同盟", memberIds: ["germany", "austria_hungary"]),
            HistoricalAllianceSpec(name: "法俄同盟", memberIds: ["france", "russia"]),
        ],
        tags: ["一战", "欧洲精图", "20国细化", "堑壕战"],
        rebelMode: "historical",
        eraOverride: "ww1"
    )

    // 剧本 8：民国危局 · 九一八事变（公元 1931 年 9 月 · 中国全图 · 15 势力精绘）
    private static let china1931 = HistoricalScenario(
        id: "china_1931",
        title: "民国危局 · 九一八事变",
        subtitle: "1931年9月 · 柳条湖风雷与全民族觉醒 · 15势力精绘",
        region: .china,
        year: 1931,
        startMonth: 9,
        startDay: 18,
        eraName: "民国二十年",
        description: "1931年9月，日本关东军蓄谋制造柳条湖事件，铁蹄踏碎白山黑水。南京国民政府、张学良东北军、瑞金红军、晋绥、新桂、川军、滇军、西北马家军、新疆与西藏各据一方，周边英属印缅、法属印支、苏联远东与外蒙古环峙四境。",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 360,
        nations: [
            HistoricalNationSpec(
                id: "roc", name: "中华民国国民政府", shortName: "国", color: "#463EC4",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "presidential",
                capitalLon: 118.8, capitalLat: 32.1, capitalName: "南京",
                anchors: [
                    HistoricalAnchor(lon: 121.5, lat: 31.2, provinceName: "上海", weight: 1.15),
                    HistoricalAnchor(lon: 120.2, lat: 30.3, provinceName: "杭州", weight: 1.05),
                    HistoricalAnchor(lon: 117.18, lat: 34.26, provinceName: "徐州", weight: 1.05),
                    HistoricalAnchor(lon: 117.28, lat: 31.86, provinceName: "合肥", weight: 1.0),
                    HistoricalAnchor(lon: 115.86, lat: 28.68, provinceName: "南昌", weight: 1.05),
                    HistoricalAnchor(lon: 114.3, lat: 30.6, provinceName: "武汉", weight: 1.2),
                    HistoricalAnchor(lon: 113.0, lat: 28.2, provinceName: "长沙", weight: 1.15),
                    HistoricalAnchor(lon: 112.57, lat: 26.89, provinceName: "衡阳", weight: 1.0),
                    HistoricalAnchor(lon: 113.65, lat: 34.76, provinceName: "郑州", weight: 1.15),
                    HistoricalAnchor(lon: 117.0, lat: 36.67, provinceName: "济南", weight: 1.15),
                    HistoricalAnchor(lon: 120.38, lat: 36.07, provinceName: "青岛", weight: 1.0),
                    HistoricalAnchor(lon: 108.94, lat: 34.27, provinceName: "西安", weight: 1.15),
                    HistoricalAnchor(lon: 119.3, lat: 26.07, provinceName: "福州", weight: 1.1),
                    HistoricalAnchor(lon: 118.1, lat: 24.48, provinceName: "厦门", weight: 1.0),
                ],
                rulerName: "蒋中正", rulerTitle: "国民政府主席",
                rulerMilitary: 82, rulerAdmin: 80, rulerDiplo: 84, rulerCharisma: 84,
                rulerTraits: ["Stubborn", "IronFist", "Diplomatic"],
                historicalPopScale: 1.35
            ),
            HistoricalNationSpec(
                id: "northeast", name: "东北政务委员会", shortName: "奉", color: "#7C6899",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "junta",
                capitalLon: 123.43, capitalLat: 41.80, capitalName: "沈阳",
                anchors: [
                    HistoricalAnchor(lon: 125.3, lat: 43.9, provinceName: "长春", weight: 1.15),
                    HistoricalAnchor(lon: 126.55, lat: 43.84, provinceName: "吉林", weight: 1.0),
                    HistoricalAnchor(lon: 124.35, lat: 43.17, provinceName: "四平", weight: 0.95),
                    HistoricalAnchor(lon: 126.6, lat: 45.8, provinceName: "哈尔滨", weight: 1.25),
                    HistoricalAnchor(lon: 129.63, lat: 44.55, provinceName: "牡丹江", weight: 1.0),
                    HistoricalAnchor(lon: 130.36, lat: 46.80, provinceName: "佳木斯", weight: 1.0),
                    HistoricalAnchor(lon: 123.9, lat: 47.3, provinceName: "齐齐哈尔", weight: 1.2),
                    HistoricalAnchor(lon: 127.53, lat: 50.24, provinceName: "黑河", weight: 1.0),
                    HistoricalAnchor(lon: 119.76, lat: 49.21, provinceName: "海拉尔", weight: 1.05),
                    HistoricalAnchor(lon: 117.45, lat: 49.59, provinceName: "满洲里", weight: 0.95),
                    HistoricalAnchor(lon: 122.26, lat: 43.62, provinceName: "通辽", weight: 0.95),
                    HistoricalAnchor(lon: 118.90, lat: 42.26, provinceName: "赤峰", weight: 0.95),
                    HistoricalAnchor(lon: 121.1, lat: 41.1, provinceName: "锦州", weight: 1.05),
                    HistoricalAnchor(lon: 122.24, lat: 40.67, provinceName: "营口", weight: 0.95),
                    HistoricalAnchor(lon: 124.38, lat: 40.13, provinceName: "安东", weight: 0.95),
                    HistoricalAnchor(lon: 117.9, lat: 41.0, provinceName: "承德", weight: 1.05),
                    HistoricalAnchor(lon: 116.4, lat: 39.9, provinceName: "北平", weight: 1.1),
                    HistoricalAnchor(lon: 117.2, lat: 39.1, provinceName: "天津", weight: 1.0),
                ],
                rulerName: "张学良", rulerTitle: "东北边防军司令长官",
                rulerMilitary: 76, rulerAdmin: 74, rulerDiplo: 78, rulerCharisma: 84,
                rulerTraits: ["Charismatic", "Brave", "Patient"]
            ),
            HistoricalNationSpec(
                id: "cpc", name: "中央苏区", shortName: "红", color: "#C82829",
                culture: "chinese", religion: "chineseFolk", polity: "Republic", style: "communist",
                capitalLon: 116.03, capitalLat: 25.88, capitalName: "瑞金",
                anchors: [
                    HistoricalAnchor(lon: 114.93, lat: 25.85, provinceName: "赣州", weight: 0.85),
                    HistoricalAnchor(lon: 116.36, lat: 25.83, provinceName: "长汀", weight: 0.85),
                    HistoricalAnchor(lon: 114.99, lat: 27.11, provinceName: "吉安", weight: 0.85),
                ],
                rulerName: "毛泽东", rulerTitle: "红一方面军总政治委员",
                rulerMilitary: 95, rulerAdmin: 92, rulerDiplo: 88, rulerCharisma: 96,
                rulerTraits: ["Genius", "Strategist", "Visionary", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "japan", name: "大日本帝国", shortName: "日", color: "#D48166",
                culture: "japanese", religion: "shinto", polity: "Empire", style: "dualMonarchy",
                capitalLon: 139.69, capitalLat: 35.69, capitalName: "东京",
                anchors: [
                    HistoricalAnchor(lon: 135.50, lat: 34.69, provinceName: "大阪", weight: 1.25),
                    HistoricalAnchor(lon: 136.91, lat: 35.18, provinceName: "名古屋", weight: 1.12),
                    HistoricalAnchor(lon: 132.46, lat: 34.39, provinceName: "广岛", weight: 1.12),
                    HistoricalAnchor(lon: 130.40, lat: 33.59, provinceName: "福冈", weight: 1.25),
                    HistoricalAnchor(lon: 129.72, lat: 33.16, provinceName: "佐世保", weight: 1.05),
                    HistoricalAnchor(lon: 140.87, lat: 38.27, provinceName: "仙台", weight: 1.15),
                    HistoricalAnchor(lon: 141.35, lat: 43.06, provinceName: "札幌", weight: 1.25),
                    HistoricalAnchor(lon: 127.0, lat: 37.6, provinceName: "京城", weight: 1.2),
                    HistoricalAnchor(lon: 125.75, lat: 39.02, provinceName: "平壤", weight: 1.15),
                    HistoricalAnchor(lon: 129.0, lat: 35.18, provinceName: "釜山", weight: 1.15),
                    HistoricalAnchor(lon: 121.6, lat: 38.9, provinceName: "大连", weight: 0.92),
                    HistoricalAnchor(lon: 121.5, lat: 25.0, provinceName: "台北", weight: 1.2),
                ],
                rulerName: "裕仁", rulerTitle: "天皇",
                rulerMilitary: 74, rulerAdmin: 78, rulerDiplo: 74, rulerCharisma: 82,
                rulerTraits: ["Stubborn", "Patient", "NaturalLeader"],
                headOfGovernment: "若槻礼次郎", headOfGovernmentTitle: "内阁总理大臣",
                historicalArmyScale: 1.25
            ),
            HistoricalNationSpec(
                id: "shanxi", name: "晋绥地方", shortName: "晋", color: "#8B6C42",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "junta",
                capitalLon: 112.55, capitalLat: 37.87, capitalName: "太原",
                anchors: [
                    HistoricalAnchor(lon: 113.3, lat: 40.08, provinceName: "大同", weight: 1.0),
                    HistoricalAnchor(lon: 111.67, lat: 40.84, provinceName: "归绥", weight: 1.05),
                    HistoricalAnchor(lon: 109.84, lat: 40.66, provinceName: "包头", weight: 1.0),
                ],
                rulerName: "阎锡山", rulerTitle: "晋绥地方首领",
                rulerMilitary: 80, rulerAdmin: 86, rulerDiplo: 84, rulerCharisma: 78,
                rulerTraits: ["Financier", "Administrator", "Patient"]
            ),
            HistoricalNationSpec(
                id: "guangxi", name: "两广西南政委会", shortName: "粤桂", color: "#2D8A68",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "junta",
                capitalLon: 110.29, capitalLat: 25.27, capitalName: "桂林",
                anchors: [
                    HistoricalAnchor(lon: 113.26, lat: 23.13, provinceName: "广州", weight: 1.18),
                    HistoricalAnchor(lon: 114.17, lat: 22.30, provinceName: "香港", weight: 0.72),
                    HistoricalAnchor(lon: 116.68, lat: 23.35, provinceName: "汕头", weight: 1.0),
                    HistoricalAnchor(lon: 108.37, lat: 22.82, provinceName: "南宁", weight: 1.08),
                    HistoricalAnchor(lon: 109.41, lat: 24.33, provinceName: "柳州", weight: 1.0),
                ],
                rulerName: "李宗仁", rulerTitle: "第四集团军总司令",
                rulerMilitary: 91, rulerAdmin: 82, rulerDiplo: 82, rulerCharisma: 88,
                rulerTraits: ["Tactician", "BattleHardened", "NaturalLeader"]
            ),
            HistoricalNationSpec(
                id: "sichuan", name: "川康地方", shortName: "川", color: "#D4A017",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "junta",
                capitalLon: 104.07, capitalLat: 30.67, capitalName: "成都",
                anchors: [
                    HistoricalAnchor(lon: 106.55, lat: 29.56, provinceName: "重庆", weight: 1.15),
                    HistoricalAnchor(lon: 106.71, lat: 26.57, provinceName: "贵阳", weight: 1.1),
                    HistoricalAnchor(lon: 104.64, lat: 28.75, provinceName: "宜宾", weight: 1.0),
                ],
                rulerName: "刘湘", rulerTitle: "川军总司令",
                rulerMilitary: 82, rulerAdmin: 78, rulerDiplo: 76, rulerCharisma: 82,
                rulerTraits: ["BattleHardened", "Veteran", "Brave"]
            ),
            HistoricalNationSpec(
                id: "ma_clique", name: "甘宁青马氏", shortName: "马", color: "#A85632",
                culture: "chinese", religion: "islam", polity: "Republic", style: "junta",
                capitalLon: 103.83, capitalLat: 36.06, capitalName: "兰州",
                anchors: [
                    HistoricalAnchor(lon: 101.78, lat: 36.62, provinceName: "西宁", weight: 1.2),
                    HistoricalAnchor(lon: 106.27, lat: 38.47, provinceName: "银川", weight: 1.15),
                    HistoricalAnchor(lon: 98.49, lat: 39.73, provinceName: "酒泉", weight: 1.25),
                ],
                rulerName: "马鸿宾", rulerTitle: "甘肃省代主席",
                rulerMilitary: 80, rulerAdmin: 74, rulerDiplo: 74, rulerCharisma: 76,
                rulerTraits: ["BattleHardened", "IronFist"]
            ),
            HistoricalNationSpec(
                id: "xinjiang", name: "新疆地方", shortName: "新", color: "#8E5A9E",
                culture: "chinese", religion: "islam", polity: "Republic", style: "junta",
                capitalLon: 87.62, capitalLat: 43.82, capitalName: "迪化",
                anchors: [
                    HistoricalAnchor(lon: 75.99, lat: 39.47, provinceName: "喀什", weight: 1.35),
                    HistoricalAnchor(lon: 81.33, lat: 43.92, provinceName: "伊犁", weight: 1.25),
                    HistoricalAnchor(lon: 93.51, lat: 42.82, provinceName: "哈密", weight: 1.25),
                ],
                rulerName: "金树仁", rulerTitle: "新疆省主席",
                rulerMilitary: 66, rulerAdmin: 68, rulerDiplo: 68, rulerCharisma: 66,
                rulerTraits: ["Stubborn", "Paranoid"]
            ),
            HistoricalNationSpec(
                id: "ussr_fe", name: "苏联", shortName: "苏", color: "#9B1C1C",
                culture: "slavic", religion: "orthodox", polity: "Republic", style: "communist",
                capitalLon: 131.9, capitalLat: 43.1, capitalName: "海参崴",
                anchors: [
                    HistoricalAnchor(lon: 135.1, lat: 48.5, provinceName: "伯力", weight: 1.4),
                    HistoricalAnchor(lon: 113.5, lat: 52.0, provinceName: "赤塔", weight: 1.6),
                    HistoricalAnchor(lon: 104.3, lat: 52.3, provinceName: "伊尔库茨克", weight: 1.6),
                ],
                rulerName: "约瑟夫·斯大林", rulerTitle: "最高领袖",
                rulerMilitary: 90, rulerAdmin: 88, rulerDiplo: 82, rulerCharisma: 86,
                rulerTraits: ["IronFist", "BattleHardened", "Strategist"]
            ),
            HistoricalNationSpec(
                id: "mongolia", name: "蒙古人民共和国", shortName: "蒙", color: "#B7950B",
                culture: "mongol", religion: "buddhism", polity: "Republic", style: "communist",
                capitalLon: 106.91, capitalLat: 47.92, capitalName: "乌兰巴托",
                anchors: [
                    HistoricalAnchor(lon: 91.64, lat: 48.0, provinceName: "科布多", weight: 1.4),
                    HistoricalAnchor(lon: 114.5, lat: 48.07, provinceName: "巴彦图门", weight: 1.4),
                ],
                rulerName: "曾格勒廷·吉格吉德扎布", rulerTitle: "总理",
                rulerMilitary: 74, rulerAdmin: 78, rulerDiplo: 76, rulerCharisma: 74,
                rulerTraits: ["IronFist", "Veteran"]
            ),
            // v9.0.0 补齐 1931 中国全图四境真实势力（追加在末尾 11..14，完整保留 0..10 名将花名册索引）
            HistoricalNationSpec(
                id: "tibet", name: "西藏地方政府", shortName: "藏", color: "#55828B",
                culture: "tibetan", religion: "tantric", polity: "Theocracy", style: "lamaism",
                capitalLon: 91.13, capitalLat: 29.65, capitalName: "拉萨",
                anchors: [
                    HistoricalAnchor(lon: 88.88, lat: 29.27, provinceName: "日喀则", weight: 1.32),
                    HistoricalAnchor(lon: 94.36, lat: 29.65, provinceName: "林芝", weight: 1.25),
                    HistoricalAnchor(lon: 97.17, lat: 31.14, provinceName: "昌都", weight: 1.20),
                    HistoricalAnchor(lon: 80.10, lat: 32.50, provinceName: "阿里", weight: 1.35),
                ],
                rulerName: "土登嘉措", rulerTitle: "十三世达赖",
                rulerMilitary: 62, rulerAdmin: 78, rulerDiplo: 78, rulerCharisma: 86,
                rulerTraits: ["Patient", "Just"]
            ),
            HistoricalNationSpec(
                id: "yunnan", name: "云南地方", shortName: "滇", color: "#6A8E4E",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "junta",
                capitalLon: 102.71, capitalLat: 25.04, capitalName: "昆明",
                anchors: [
                    HistoricalAnchor(lon: 100.23, lat: 25.60, provinceName: "大理", weight: 1.18),
                    HistoricalAnchor(lon: 99.16, lat: 25.11, provinceName: "保山", weight: 1.15),
                ],
                rulerName: "龙云", rulerTitle: "云南省主席",
                rulerMilitary: 82, rulerAdmin: 80, rulerDiplo: 78, rulerCharisma: 84,
                rulerTraits: ["BattleHardened", "Veteran", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "uk_india", name: "英属印度", shortName: "英印", color: "#C95252",
                culture: "english", religion: "hinduism", polity: "Republic", style: "protectorate",
                capitalLon: 77.21, capitalLat: 28.61, capitalName: "新德里",
                anchors: [
                    HistoricalAnchor(lon: 88.36, lat: 22.57, provinceName: "加尔各答", weight: 1.05),
                    HistoricalAnchor(lon: 96.08, lat: 21.95, provinceName: "曼德勒", weight: 1.00),
                    HistoricalAnchor(lon: 74.35, lat: 31.55, provinceName: "拉合尔", weight: 1.10),
                ],
                rulerName: "威林登勋爵", rulerTitle: "印度总督",
                rulerMilitary: 78, rulerAdmin: 84, rulerDiplo: 82, rulerCharisma: 78,
                rulerTraits: ["Administrator", "Financier"]
            ),
            HistoricalNationSpec(
                id: "indochina", name: "法属印度支那", shortName: "印支", color: "#4A74B4",
                culture: "vietnamese", religion: "catholic", polity: "Republic", style: "protectorate",
                capitalLon: 105.84, capitalLat: 21.03, capitalName: "河内",
                anchors: [
                    HistoricalAnchor(lon: 102.63, lat: 17.97, provinceName: "万象", weight: 1.1),
                    HistoricalAnchor(lon: 107.59, lat: 16.46, provinceName: "顺化", weight: 1.05),
                ],
                rulerName: "皮埃尔·帕斯基耶", rulerTitle: "印支总督",
                rulerMilitary: 66, rulerAdmin: 76, rulerDiplo: 74, rulerCharisma: 70,
                rulerTraits: ["Administrator", "Patient"]
            ),
        ],
        openingWars: [],
        openingAlliances: [
            // v14.0.0 史实还原：九一八前夜东北军独立驻防关外，不预设全国捆绑同盟；待西安事变/七七事变或玩家拍板后方结成抗日统一战线！
            HistoricalAllianceSpec(name: "国民政府国防协定", memberIds: ["roc", "shanxi", "sichuan", "yunnan", "ma_clique"]),
            HistoricalAllianceSpec(name: "苏蒙互助协定", memberIds: ["ussr_fe", "mongolia"]),
        ],
        tags: ["民国", "九一八事变", "抗战史实链", "15势力精绘"],
        rebelMode: "historical",
        eraOverride: "ww2"
    )

    // 剧本 9：二战前夜 · 欧陆风云（公元 1936 年 · 欧洲精图 · 28 国完整还原奥地利/捷克斯洛伐克/低地三国）
    private static let ww2Eve1936 = HistoricalScenario(
        id: "ww2_eve_1936",
        title: "二战前夜 · 战云密布",
        subtitle: "1936年 · 德奥合并·慕尼黑·闪击波兰全史实链",
        region: .europe,
        year: 1936,
        startMonth: 1,
        startDay: 1,
        eraName: "大战前夜",
        description: "1936年，凡尔赛体系摇摇欲坠：莱茵兰非军事区、西班牙内战、德奥合并、慕尼黑协定、苏德密约、白色方案闪击波兰、威瑟演习、黄色方案绕道低地三国直至巴巴罗萨全面爆发——28国细化欧洲局部地图，支持严格史实路线或自由架空推演！",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 340,
        nations: [
            HistoricalNationSpec(
                id: "germany", name: "德意志第三帝国", shortName: "德", color: "#3D454F",
                culture: "german", religion: "protestant", polity: "Republic", style: "nazi",
                capitalLon: 13.4, capitalLat: 52.5, capitalName: "柏林",
                anchors: [
                    HistoricalAnchor(lon: 11.6, lat: 48.1, provinceName: "慕尼黑", weight: 1.05),
                    HistoricalAnchor(lon: 10.0, lat: 53.5, provinceName: "汉堡", weight: 1.05),
                    HistoricalAnchor(lon: 7.0, lat: 50.9, provinceName: "科隆", weight: 1.05),
                    HistoricalAnchor(lon: 20.5, lat: 54.7, provinceName: "柯尼斯堡", weight: 0.95),
                    HistoricalAnchor(lon: 17.0, lat: 51.1, provinceName: "布雷斯劳", weight: 0.95),
                ],
                rulerName: "阿道夫·希特勒", rulerTitle: "元首",
                rulerMilitary: 84, rulerAdmin: 80, rulerDiplo: 70, rulerCharisma: 90,
                rulerTraits: ["Hawkish", "Conqueror", "Tyrant", "Ambitious"]
            ),
            HistoricalNationSpec(
                id: "ussr", name: "苏联", shortName: "苏", color: "#B92B27",
                culture: "slavic", religion: "orthodox", polity: "Republic", style: "communist",
                capitalLon: 37.6, capitalLat: 55.8, capitalName: "莫斯科",
                anchors: [
                    HistoricalAnchor(lon: 30.3, lat: 59.9, provinceName: "列宁格勒", weight: 1.35),
                    HistoricalAnchor(lon: 30.5, lat: 50.4, provinceName: "基辅", weight: 1.3),
                    HistoricalAnchor(lon: 27.6, lat: 53.9, provinceName: "明斯克", weight: 1.15),
                    HistoricalAnchor(lon: 44.5, lat: 48.7, provinceName: "斯大林格勒", weight: 1.55),
                    HistoricalAnchor(lon: 36.2, lat: 50.0, provinceName: "哈尔科夫", weight: 1.35),
                    HistoricalAnchor(lon: 30.7, lat: 46.5, provinceName: "敖德萨", weight: 1.2),
                    HistoricalAnchor(lon: 44.8, lat: 41.7, provinceName: "第比利斯", weight: 1.45),
                    HistoricalAnchor(lon: 33.1, lat: 68.9, provinceName: "摩尔曼斯克", weight: 1.4),
                    HistoricalAnchor(lon: 40.5, lat: 64.5, provinceName: "阿尔汉格尔斯克", weight: 1.6),
                ],
                rulerName: "约瑟夫·斯大林", rulerTitle: "总书记",
                rulerMilitary: 86, rulerAdmin: 88, rulerDiplo: 80, rulerCharisma: 84,
                rulerTraits: ["IronFist", "Paranoid", "BattleHardened"],
                historicalPopScale: 1.25
            ),
            HistoricalNationSpec(
                id: "uk", name: "大英帝国", shortName: "英", color: "#D34848",
                culture: "english", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: -0.1, capitalLat: 51.5, capitalName: "伦敦",
                anchors: [
                    HistoricalAnchor(lon: -3.2, lat: 55.9, provinceName: "爱丁堡", weight: 1.25),
                    HistoricalAnchor(lon: -2.2, lat: 53.5, provinceName: "曼彻斯特", weight: 1.15),
                    HistoricalAnchor(lon: -5.9, lat: 54.6, provinceName: "贝尔法斯特", weight: 0.85),
                    HistoricalAnchor(lon: 33.4, lat: 35.2, provinceName: "尼科西亚", weight: 1.1),
                ],
                rulerName: "乔治五世", rulerTitle: "国王",
                rulerMilitary: 72, rulerAdmin: 82, rulerDiplo: 88, rulerCharisma: 90,
                rulerTraits: ["Brave", "Just", "Beloved"],
                headOfGovernment: "斯坦利·鲍德温", headOfGovernmentTitle: "首相"
            ),
            HistoricalNationSpec(
                id: "france", name: "法兰西第三共和国", shortName: "法", color: "#265DA6",
                culture: "french", religion: "catholic", polity: "Republic", style: "parliamentary",
                capitalLon: 2.3, capitalLat: 48.9, capitalName: "巴黎",
                anchors: [
                    HistoricalAnchor(lon: 4.8, lat: 45.8, provinceName: "里昂", weight: 1.15),
                    HistoricalAnchor(lon: 5.4, lat: 43.3, provinceName: "马赛", weight: 1.15),
                    HistoricalAnchor(lon: -0.6, lat: 44.8, provinceName: "波尔多", weight: 1.2),
                    HistoricalAnchor(lon: 7.7, lat: 48.6, provinceName: "斯特拉斯堡", weight: 0.95),
                    HistoricalAnchor(lon: 3.0, lat: 36.7, provinceName: "阿尔及尔", weight: 1.45),
                    HistoricalAnchor(lon: 10.2, lat: 36.8, provinceName: "突尼斯", weight: 1.3),
                    HistoricalAnchor(lon: -6.8, lat: 34.0, provinceName: "拉巴特", weight: 1.35),
                ],
                rulerName: "阿尔贝·勒布伦", rulerTitle: "法兰西共和国总统",
                rulerMilitary: 60, rulerAdmin: 78, rulerDiplo: 80, rulerCharisma: 76,
                rulerTraits: ["Patient", "Administrator"],
                headOfGovernment: "皮埃尔·赖伐尔", headOfGovernmentTitle: "总理"
            ),
            HistoricalNationSpec(
                id: "poland", name: "波兰第二共和国", shortName: "波", color: "#E06D7E",
                culture: "polish", religion: "catholic", polity: "Republic", style: "presidential",
                capitalLon: 21.0, capitalLat: 52.2, capitalName: "华沙",
                anchors: [
                    HistoricalAnchor(lon: 19.9, lat: 50.1, provinceName: "克拉科夫", weight: 0.95),
                    HistoricalAnchor(lon: 16.9, lat: 52.4, provinceName: "波兹南", weight: 0.9),
                    HistoricalAnchor(lon: 18.6, lat: 54.3, provinceName: "格但斯克", weight: 0.9),
                    HistoricalAnchor(lon: 24.0, lat: 49.8, provinceName: "利沃夫", weight: 0.95),
                ],
                rulerName: "伊格纳齐·莫希齐茨基", rulerTitle: "波兰共和国总统",
                rulerMilitary: 56, rulerAdmin: 80, rulerDiplo: 82, rulerCharisma: 76,
                rulerTraits: [],
                headOfGovernment: "马里安·曾德拉姆-科希恰乌科夫斯基", headOfGovernmentTitle: "总理"
            ),
            HistoricalNationSpec(
                id: "italy", name: "意大利王国", shortName: "意", color: "#3C8D40",
                culture: "italian", religion: "catholic", polity: "Kingdom", style: "dualMonarchy",
                capitalLon: 12.5, capitalLat: 41.9, capitalName: "罗马",
                anchors: [
                    HistoricalAnchor(lon: 9.2, lat: 45.5, provinceName: "米兰", weight: 1.05),
                    HistoricalAnchor(lon: 12.3, lat: 45.4, provinceName: "威尼斯", weight: 0.95),
                    HistoricalAnchor(lon: 14.3, lat: 40.8, provinceName: "那不勒斯", weight: 1.1),
                    HistoricalAnchor(lon: 13.4, lat: 38.1, provinceName: "巴勒莫", weight: 1.15),
                ],
                rulerName: "贝尼托·墨索里尼", rulerTitle: "领袖首相",
                rulerMilitary: 68, rulerAdmin: 74, rulerDiplo: 76, rulerCharisma: 82,
                rulerTraits: ["Ambitious", "Hawkish", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "spain", name: "西班牙第二共和国", shortName: "西", color: "#E0A426",
                culture: "spanish", religion: "catholic", polity: "Republic", style: "parliamentary",
                capitalLon: -3.7, capitalLat: 40.4, capitalName: "马德里",
                anchors: [
                    HistoricalAnchor(lon: 2.2, lat: 41.4, provinceName: "巴塞罗那", weight: 1.1),
                    HistoricalAnchor(lon: -6.0, lat: 37.4, provinceName: "塞维利亚", weight: 1.15),
                    HistoricalAnchor(lon: -0.4, lat: 39.5, provinceName: "瓦伦西亚", weight: 1.05),
                ],
                rulerName: "尼塞托·阿尔卡拉-萨莫拉", rulerTitle: "西班牙共和国总统",
                rulerMilitary: 54, rulerAdmin: 80, rulerDiplo: 80, rulerCharisma: 78,
                rulerTraits: ["Patient", "Diplomatic"],
                headOfGovernment: "曼努埃尔·波特拉", headOfGovernmentTitle: "总理"
            ),
            HistoricalNationSpec(
                id: "finland", name: "芬兰共和国", shortName: "芬", color: "#76A5AF",
                culture: "norse", religion: "protestant", polity: "Republic", style: "presidential",
                capitalLon: 24.93545, capitalLat: 60.16952, capitalName: "赫尔辛基",
                anchors: [
                    HistoricalAnchor(lon: 23.8, lat: 61.5, provinceName: "坦佩雷", weight: 1.05),
                    HistoricalAnchor(lon: 25.5, lat: 65.0, provinceName: "奥卢", weight: 1.25),
                    HistoricalAnchor(lon: 28.7, lat: 60.7, provinceName: "维堡", weight: 0.9),
                ],
                rulerName: "佩尔·埃温德·斯温胡武德", rulerTitle: "总统",
                rulerMilitary: 78, rulerAdmin: 84, rulerDiplo: 82, rulerCharisma: 84,
                rulerTraits: ["Veteran", "Stubborn", "Just"],
                headOfGovernment: "卡尔·古斯塔夫·曼纳海姆", headOfGovernmentTitle: "国防委员会主席"
            ),
            HistoricalNationSpec(
                id: "sweden", name: "瑞典王国", shortName: "瑞", color: "#2E75B6",
                culture: "norse", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: 18.1, capitalLat: 59.3, capitalName: "斯德哥尔摩",
                anchors: [
                    HistoricalAnchor(lon: 12.0, lat: 57.7, provinceName: "哥德堡", weight: 1.05),
                    HistoricalAnchor(lon: 20.3, lat: 63.8, provinceName: "于默奥", weight: 1.2),
                ],
                rulerName: "古斯塔夫五世", rulerTitle: "国王",
                rulerMilitary: 64, rulerAdmin: 82, rulerDiplo: 86, rulerCharisma: 80,
                rulerTraits: ["Dovish", "Financier"]
            ),
            HistoricalNationSpec(
                id: "norway", name: "挪威王国", shortName: "挪", color: "#9E3B3B",
                culture: "norse", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: 10.74609, capitalLat: 59.91273, capitalName: "奥斯陆",
                anchors: [
                    HistoricalAnchor(lon: 5.3, lat: 60.4, provinceName: "卑尔根", weight: 1.1),
                    HistoricalAnchor(lon: 10.4, lat: 63.4, provinceName: "特隆赫姆", weight: 1.2),
                    HistoricalAnchor(lon: 17.4, lat: 68.4, provinceName: "纳尔维克", weight: 1.25),
                ],
                rulerName: "哈康七世", rulerTitle: "国王",
                rulerMilitary: 68, rulerAdmin: 78, rulerDiplo: 80, rulerCharisma: 84,
                rulerTraits: ["Just", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "netherlands", name: "荷兰王国", shortName: "荷", color: "#E67E22",
                culture: "dutch", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: 4.9, capitalLat: 52.4, capitalName: "阿姆斯特丹",
                anchors: [
                    HistoricalAnchor(lon: 4.5, lat: 51.9, provinceName: "鹿特丹", weight: 0.78),
                    HistoricalAnchor(lon: 6.6, lat: 53.2, provinceName: "格罗宁根", weight: 0.78),
                ],
                rulerName: "威廉明娜", rulerTitle: "女王",
                rulerMilitary: 64, rulerAdmin: 86, rulerDiplo: 84, rulerCharisma: 88,
                rulerTraits: ["Financier", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "romania", name: "罗马尼亚王国", shortName: "罗", color: "#C9A227",
                culture: "roman", religion: "orthodox", polity: "Kingdom", style: "constitutional",
                capitalLon: 26.1, capitalLat: 44.4, capitalName: "布加勒斯特",
                anchors: [
                    HistoricalAnchor(lon: 23.6, lat: 46.8, provinceName: "克卢日", weight: 1.0),
                    HistoricalAnchor(lon: 28.6, lat: 44.2, provinceName: "康斯坦察", weight: 0.95),
                    HistoricalAnchor(lon: 27.6, lat: 47.2, provinceName: "雅西", weight: 0.95),
                ],
                rulerName: "卡罗尔二世", rulerTitle: "国王",
                rulerMilitary: 68, rulerAdmin: 70, rulerDiplo: 72, rulerCharisma: 70,
                rulerTraits: ["Ambitious", "Greedy"]
            ),
            HistoricalNationSpec(
                id: "hungary", name: "匈牙利王国", shortName: "匈", color: "#8D5A38",
                culture: "hungarian", religion: "catholic", polity: "Kingdom", style: "regency",
                capitalLon: 19.0, capitalLat: 47.5, capitalName: "布达佩斯",
                anchors: [
                    HistoricalAnchor(lon: 21.6, lat: 47.5, provinceName: "德布勒森", weight: 0.88),
                    HistoricalAnchor(lon: 20.1, lat: 46.3, provinceName: "塞格德", weight: 0.85),
                ],
                rulerName: "米克洛什·霍尔蒂", rulerTitle: "摄政王",
                rulerMilitary: 76, rulerAdmin: 74, rulerDiplo: 74, rulerCharisma: 76,
                rulerTraits: ["NavalMastery", "Veteran"]
            ),
            HistoricalNationSpec(
                id: "yugoslavia", name: "南斯拉夫王国", shortName: "南", color: "#5B6ABF",
                culture: "slavic", religion: "orthodox", polity: "Kingdom", style: "regency",
                capitalLon: 20.5, capitalLat: 44.8, capitalName: "贝尔格莱德",
                anchors: [
                    HistoricalAnchor(lon: 16.0, lat: 45.8, provinceName: "萨格勒布", weight: 0.95),
                    HistoricalAnchor(lon: 18.4, lat: 43.9, provinceName: "萨拉热窝", weight: 0.95),
                    HistoricalAnchor(lon: 21.4, lat: 42.0, provinceName: "斯科普里", weight: 0.9),
                ],
                rulerName: "保罗亲王", rulerTitle: "摄政王",
                rulerMilitary: 70, rulerAdmin: 72, rulerDiplo: 76, rulerCharisma: 74,
                rulerTraits: ["Diplomatic", "Patient"]
            ),
            HistoricalNationSpec(
                id: "greece", name: "希腊王国", shortName: "希", color: "#4DA6E0",
                culture: "greek", religion: "orthodox", polity: "Kingdom", style: "dualMonarchy",
                capitalLon: 23.7, capitalLat: 38.0, capitalName: "雅典",
                anchors: [
                    HistoricalAnchor(lon: 22.9, lat: 40.6, provinceName: "塞萨洛尼基", weight: 0.95),
                    HistoricalAnchor(lon: 25.1, lat: 35.3, provinceName: "伊拉克利翁", weight: 1.1),
                ],
                rulerName: "乔治二世", rulerTitle: "国王",
                rulerMilitary: 68, rulerAdmin: 76, rulerDiplo: 80, rulerCharisma: 78,
                rulerTraits: ["Patient", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "turkey", name: "土耳其共和国", shortName: "土", color: "#C0392B",
                culture: "turkic", religion: "islam", polity: "Republic", style: "presidential",
                capitalLon: 32.9, capitalLat: 39.9, capitalName: "安卡拉",
                anchors: [
                    HistoricalAnchor(lon: 28.9, lat: 41.0, provinceName: "伊斯坦布尔", weight: 1.15),
                    HistoricalAnchor(lon: 27.1, lat: 38.4, provinceName: "伊兹密尔", weight: 1.15),
                    HistoricalAnchor(lon: 41.3, lat: 39.9, provinceName: "埃尔祖鲁姆", weight: 1.3),
                    HistoricalAnchor(lon: 35.3, lat: 37.0, provinceName: "阿达纳", weight: 1.2),
                ],
                rulerName: "穆斯塔法·凯末尔", rulerTitle: "国父总统",
                rulerMilitary: 95, rulerAdmin: 94, rulerDiplo: 92, rulerCharisma: 96,
                rulerTraits: ["Genius", "Reformer", "Unifier", "Visionary"]
            ),
            HistoricalNationSpec(
                id: "belgium", name: "比利时王国", shortName: "比", color: "#B87A3D",
                culture: "french", religion: "catholic", polity: "Kingdom", style: "constitutional",
                capitalLon: 4.35, capitalLat: 50.85, capitalName: "布鲁塞尔",
                anchors: [
                    HistoricalAnchor(lon: 4.4, lat: 51.2, provinceName: "安特卫普", weight: 0.72),
                    HistoricalAnchor(lon: 5.57, lat: 50.63, provinceName: "列日", weight: 0.70),
                ],
                rulerName: "利奥波德三世", rulerTitle: "国王",
                rulerMilitary: 72, rulerAdmin: 78, rulerDiplo: 76, rulerCharisma: 78,
                rulerTraits: ["Stubborn", "Patient"]
            ),
            HistoricalNationSpec(
                id: "luxembourg", name: "卢森堡大公国", shortName: "卢", color: "#5DADE2",
                culture: "french", religion: "catholic", polity: "Kingdom", style: "principality",
                capitalLon: 6.13, capitalLat: 49.61, capitalName: "卢森堡",
                anchors: [],
                rulerName: "夏洛特女大公", rulerTitle: "大公",
                rulerMilitary: 52, rulerAdmin: 82, rulerDiplo: 84, rulerCharisma: 86,
                rulerTraits: ["Dovish", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "switzerland", name: "瑞士联邦", shortName: "瑞士", color: "#D93838",
                culture: "german", religion: "protestant", polity: "Federation", style: "confederation",
                capitalLon: 7.45, capitalLat: 46.95, capitalName: "伯尔尼",
                anchors: [
                    HistoricalAnchor(lon: 8.54, lat: 47.37, provinceName: "苏黎世", weight: 0.72),
                    HistoricalAnchor(lon: 6.14, lat: 46.20, provinceName: "日内瓦", weight: 0.72),
                ],
                rulerName: "阿尔贝特·迈耶", rulerTitle: "瑞士联邦主席",
                rulerMilitary: 55, rulerAdmin: 88, rulerDiplo: 88, rulerCharisma: 80,
                rulerTraits: ["Patient", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "denmark", name: "丹麦王国", shortName: "丹", color: "#B83B4B",
                culture: "norse", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: 12.56553, capitalLat: 55.67594, capitalName: "哥本哈根",
                anchors: [
                    HistoricalAnchor(lon: 10.21, lat: 56.16, provinceName: "奥胡斯", weight: 0.78),
                ],
                rulerName: "克里斯蒂安十世", rulerTitle: "国王",
                rulerMilitary: 62, rulerAdmin: 80, rulerDiplo: 82, rulerCharisma: 86,
                rulerTraits: ["Dovish", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "portugal", name: "葡萄牙共和国", shortName: "葡", color: "#2D7A4F",
                culture: "portuguese", religion: "catholic", polity: "Republic", style: "dictatorship",
                capitalLon: -9.14, capitalLat: 38.72, capitalName: "里斯本",
                anchors: [
                    HistoricalAnchor(lon: -8.61, lat: 41.15, provinceName: "波尔图", weight: 0.85),
                ],
                rulerName: "安东尼奥·萨拉查", rulerTitle: "总理",
                rulerMilitary: 66, rulerAdmin: 84, rulerDiplo: 84, rulerCharisma: 76,
                rulerTraits: ["Financier", "Patient", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "ireland", name: "爱尔兰自由邦", shortName: "爱", color: "#3CB371",
                culture: "english", religion: "catholic", polity: "Republic", style: "parliamentary",
                capitalLon: -6.26, capitalLat: 53.35, capitalName: "都柏林",
                anchors: [
                    HistoricalAnchor(lon: -8.47, lat: 51.90, provinceName: "科克", weight: 0.85),
                ],
                rulerName: "埃蒙·德瓦莱拉", rulerTitle: "总理",
                rulerMilitary: 68, rulerAdmin: 80, rulerDiplo: 84, rulerCharisma: 82,
                rulerTraits: ["Stubborn", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "bulgaria", name: "保加利亚王国", shortName: "保", color: "#4E8B63",
                culture: "slavic", religion: "orthodox", polity: "Kingdom", style: "constitutional",
                capitalLon: 23.32, capitalLat: 42.70, capitalName: "索菲亚",
                anchors: [
                    HistoricalAnchor(lon: 24.75, lat: 42.14, provinceName: "普罗夫迪夫", weight: 0.85),
                    HistoricalAnchor(lon: 27.91, lat: 43.21, provinceName: "瓦尔纳", weight: 0.82),
                ],
                rulerName: "鲍里斯三世", rulerTitle: "沙皇",
                rulerMilitary: 72, rulerAdmin: 78, rulerDiplo: 84, rulerCharisma: 82,
                rulerTraits: ["Diplomatic", "Patient"]
            ),
            HistoricalNationSpec(
                id: "austria", name: "奥地利联邦国", shortName: "奥", color: "#E5C158",
                culture: "german", religion: "catholic", polity: "Republic", style: "dictatorship",
                capitalLon: 16.37, capitalLat: 48.21, capitalName: "维也纳",
                anchors: [
                    HistoricalAnchor(lon: 15.44, lat: 47.07, provinceName: "格拉茨", weight: 0.78),
                    HistoricalAnchor(lon: 11.40, lat: 47.26, provinceName: "因斯布鲁克", weight: 0.78),
                ],
                rulerName: "库尔特·许士尼格", rulerTitle: "联邦总理",
                rulerMilitary: 64, rulerAdmin: 78, rulerDiplo: 76, rulerCharisma: 74,
                rulerTraits: ["Patient", "Dovish", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "czechoslovakia", name: "捷克斯洛伐克", shortName: "捷", color: "#5482B8",
                culture: "slavic", religion: "catholic", polity: "Republic", style: "parliamentary",
                capitalLon: 14.42, capitalLat: 50.08, capitalName: "布拉格",
                anchors: [
                    HistoricalAnchor(lon: 16.61, lat: 49.19, provinceName: "布尔诺", weight: 0.82),
                    HistoricalAnchor(lon: 17.11, lat: 48.15, provinceName: "布拉迪斯拉发", weight: 0.85),
                    HistoricalAnchor(lon: 21.26, lat: 48.72, provinceName: "科希策", weight: 0.82),
                ],
                rulerName: "爱德华·贝奈斯", rulerTitle: "总统",
                rulerMilitary: 74, rulerAdmin: 86, rulerDiplo: 86, rulerCharisma: 82,
                rulerTraits: ["Diplomatic", "Administrator", "Scholar"]
            ),
            HistoricalNationSpec(
                id: "lithuania", name: "立陶宛共和国", shortName: "立", color: "#A58A3C",
                culture: "polish", religion: "catholic", polity: "Republic", style: "presidential",
                capitalLon: 23.90, capitalLat: 54.90, capitalName: "考纳斯",
                anchors: [
                    HistoricalAnchor(lon: 23.31, lat: 55.93, provinceName: "希奥利艾", weight: 0.78),
                ],
                rulerName: "安塔纳斯·斯梅托纳", rulerTitle: "总统",
                rulerMilitary: 64, rulerAdmin: 74, rulerDiplo: 74, rulerCharisma: 72,
                rulerTraits: ["Patient", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "latvia", name: "拉脱维亚共和国", shortName: "拉", color: "#8C3B4A",
                culture: "polish", religion: "protestant", polity: "Republic", style: "presidential",
                capitalLon: 24.11, capitalLat: 56.95, capitalName: "里加",
                anchors: [],
                rulerName: "卡尔利斯·乌尔马尼斯", rulerTitle: "总统",
                rulerMilitary: 64, rulerAdmin: 76, rulerDiplo: 74, rulerCharisma: 76,
                rulerTraits: ["Administrator", "Patient"]
            ),
            HistoricalNationSpec(
                id: "estonia", name: "爱沙尼亚共和国", shortName: "爱沙", color: "#4D82B8",
                culture: "norse", religion: "protestant", polity: "Republic", style: "presidential",
                capitalLon: 24.75, capitalLat: 59.44, capitalName: "塔林",
                anchors: [],
                rulerName: "康斯坦丁·帕茨", rulerTitle: "总统",
                rulerMilitary: 64, rulerAdmin: 76, rulerDiplo: 74, rulerCharisma: 74,
                rulerTraits: ["Administrator", "Patient"]
            ),
        ],
        openingWars: [],
        openingAlliances: [
            HistoricalAllianceSpec(name: "英法协约同盟", memberIds: ["uk", "france"]),
            HistoricalAllianceSpec(name: "小协约国", memberIds: ["czechoslovakia", "romania", "yugoslavia"]),
        ],
        tags: ["1936", "德奥合并", "慕尼黑", "28国细化"],
        rebelMode: "historical",
        eraOverride: "ww2"
    )

    // 剧本 10：二战欧洲战场 · 欧陆烽烟（公元 1939 年 9 月 · 欧洲精图 · 27 国细化）
    private static let ww2Europe1939 = HistoricalScenario(
        id: "ww2_europe_1939",
        title: "二战欧洲战场 · 欧陆烽烟",
        subtitle: "1939年9月 · 闪电战降临 · 27国细化欧洲",
        region: .europe,
        year: 1939,
        startMonth: 9,
        startDay: 1,
        eraName: "二战欧洲",
        description: "1939年9月1日，德军入侵波兰，斯洛伐克军队从南线参战。英法要求德国撤军。两天后，英国和法国先后向德国宣战。意大利此时尚未参战。",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 340,
        nations: [
            HistoricalNationSpec(
                id: "germany", name: "德意志第三帝国", shortName: "德", color: "#3D454F",
                culture: "german", religion: "protestant", polity: "Republic", style: "nazi",
                capitalLon: 13.4, capitalLat: 52.5, capitalName: "柏林",
                anchors: [
                    HistoricalAnchor(lon: 11.6, lat: 48.1, provinceName: "慕尼黑", weight: 1.1),
                    HistoricalAnchor(lon: 10.0, lat: 53.5, provinceName: "汉堡", weight: 1.05),
                    HistoricalAnchor(lon: 7.0, lat: 50.9, provinceName: "科隆", weight: 1.05),
                    HistoricalAnchor(lon: 16.4, lat: 48.2, provinceName: "维也纳", weight: 1.05),
                    HistoricalAnchor(lon: 14.4, lat: 50.1, provinceName: "布拉格", weight: 1.0),
                    HistoricalAnchor(lon: 20.5, lat: 54.7, provinceName: "柯尼斯堡", weight: 0.95),
                    HistoricalAnchor(lon: 17.0, lat: 51.1, provinceName: "布雷斯劳", weight: 0.95),
                ],
                rulerName: "阿道夫·希特勒", rulerTitle: "元首",
                rulerMilitary: 82, rulerAdmin: 76, rulerDiplo: 62, rulerCharisma: 88,
                rulerTraits: ["Hawkish", "Conqueror", "Tyrant", "Ambitious"]
            ),
            HistoricalNationSpec(
                id: "ussr", name: "苏联", shortName: "苏", color: "#B92B27",
                culture: "slavic", religion: "orthodox", polity: "Republic", style: "communist",
                capitalLon: 37.6, capitalLat: 55.8, capitalName: "莫斯科",
                anchors: [
                    HistoricalAnchor(lon: 30.3, lat: 59.9, provinceName: "列宁格勒", weight: 1.35),
                    HistoricalAnchor(lon: 30.5, lat: 50.4, provinceName: "基辅", weight: 1.3),
                    HistoricalAnchor(lon: 27.6, lat: 53.9, provinceName: "明斯克", weight: 1.15),
                    HistoricalAnchor(lon: 44.5, lat: 48.7, provinceName: "斯大林格勒", weight: 1.55),
                    HistoricalAnchor(lon: 36.2, lat: 50.0, provinceName: "哈尔科夫", weight: 1.35),
                    HistoricalAnchor(lon: 30.7, lat: 46.5, provinceName: "敖德萨", weight: 1.2),
                    HistoricalAnchor(lon: 44.8, lat: 41.7, provinceName: "第比利斯", weight: 1.45),
                    HistoricalAnchor(lon: 33.1, lat: 68.9, provinceName: "摩尔曼斯克", weight: 1.4),
                    HistoricalAnchor(lon: 40.5, lat: 64.5, provinceName: "阿尔汉格尔斯克", weight: 1.6),
                ],
                rulerName: "约瑟夫·斯大林", rulerTitle: "总书记",
                rulerMilitary: 86, rulerAdmin: 88, rulerDiplo: 80, rulerCharisma: 84,
                rulerTraits: ["IronFist", "Paranoid", "BattleHardened"]
            ),
            HistoricalNationSpec(
                id: "uk", name: "大英帝国", shortName: "英", color: "#D34848",
                culture: "english", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: -0.1, capitalLat: 51.5, capitalName: "伦敦",
                anchors: [
                    HistoricalAnchor(lon: -3.2, lat: 55.9, provinceName: "爱丁堡", weight: 1.25),
                    HistoricalAnchor(lon: -2.2, lat: 53.5, provinceName: "曼彻斯特", weight: 1.15),
                    HistoricalAnchor(lon: -5.9, lat: 54.6, provinceName: "贝尔法斯特", weight: 0.85),
                    HistoricalAnchor(lon: 33.4, lat: 35.2, provinceName: "尼科西亚", weight: 1.1),
                ],
                rulerName: "乔治六世", rulerTitle: "国王",
                rulerMilitary: 74, rulerAdmin: 82, rulerDiplo: 86, rulerCharisma: 90,
                rulerTraits: ["Brave", "Just", "Beloved"],
                headOfGovernment: "内维尔·张伯伦", headOfGovernmentTitle: "首相"
            ),
            HistoricalNationSpec(
                id: "france", name: "法兰西第三共和国", shortName: "法", color: "#265DA6",
                culture: "french", religion: "catholic", polity: "Republic", style: "parliamentary",
                capitalLon: 2.3, capitalLat: 48.9, capitalName: "巴黎",
                anchors: [
                    HistoricalAnchor(lon: 4.8, lat: 45.8, provinceName: "里昂", weight: 1.15),
                    HistoricalAnchor(lon: 5.4, lat: 43.3, provinceName: "马赛", weight: 1.15),
                    HistoricalAnchor(lon: -0.6, lat: 44.8, provinceName: "波尔多", weight: 1.2),
                    HistoricalAnchor(lon: 7.7, lat: 48.6, provinceName: "斯特拉斯堡", weight: 0.95),
                    HistoricalAnchor(lon: 3.0, lat: 36.7, provinceName: "阿尔及尔", weight: 1.45),
                    HistoricalAnchor(lon: 10.2, lat: 36.8, provinceName: "突尼斯", weight: 1.3),
                    HistoricalAnchor(lon: -6.8, lat: 34.0, provinceName: "拉巴特", weight: 1.35),
                ],
                rulerName: "阿尔贝·勒布伦", rulerTitle: "法兰西共和国总统",
                rulerMilitary: 60, rulerAdmin: 78, rulerDiplo: 80, rulerCharisma: 76,
                rulerTraits: ["Patient", "Administrator"],
                headOfGovernment: "爱德华·达拉第", headOfGovernmentTitle: "总理"
            ),
            HistoricalNationSpec(
                id: "poland", name: "波兰第二共和国", shortName: "波", color: "#E06D7E",
                culture: "polish", religion: "catholic", polity: "Republic", style: "presidential",
                capitalLon: 21.0, capitalLat: 52.2, capitalName: "华沙",
                anchors: [
                    HistoricalAnchor(lon: 19.9, lat: 50.1, provinceName: "克拉科夫", weight: 0.95),
                    HistoricalAnchor(lon: 16.9, lat: 52.4, provinceName: "波兹南", weight: 0.9),
                    HistoricalAnchor(lon: 18.6, lat: 54.3, provinceName: "但泽", weight: 0.9),
                    HistoricalAnchor(lon: 24.0, lat: 49.8, provinceName: "利沃夫", weight: 1.0),
                    HistoricalAnchor(lon: 23.7, lat: 52.1, provinceName: "布列斯特", weight: 0.95),
                ],
                rulerName: "伊格纳齐·莫希齐茨基", rulerTitle: "波兰共和国总统",
                rulerMilitary: 56, rulerAdmin: 80, rulerDiplo: 82, rulerCharisma: 76,
                rulerTraits: [],
                headOfGovernment: "费利齐安·斯瓦沃伊-斯克瓦德科夫斯基", headOfGovernmentTitle: "总理"
            ),
            HistoricalNationSpec(
                id: "italy", name: "意大利王国", shortName: "意", color: "#3B8749",
                culture: "italian", religion: "catholic", polity: "Kingdom", style: "dualMonarchy",
                capitalLon: 12.5, capitalLat: 41.9, capitalName: "罗马",
                anchors: [
                    HistoricalAnchor(lon: 9.2, lat: 45.5, provinceName: "米兰", weight: 1.05),
                    HistoricalAnchor(lon: 12.3, lat: 45.4, provinceName: "威尼斯", weight: 1.0),
                    HistoricalAnchor(lon: 14.3, lat: 40.8, provinceName: "那不勒斯", weight: 1.1),
                    HistoricalAnchor(lon: 13.4, lat: 38.1, provinceName: "巴勒莫", weight: 1.15),
                    HistoricalAnchor(lon: 9.1, lat: 39.2, provinceName: "卡利亚里", weight: 1.1),
                    HistoricalAnchor(lon: 19.8, lat: 41.3, provinceName: "地拉那", weight: 0.9),
                    HistoricalAnchor(lon: 13.2, lat: 32.9, provinceName: "的黎波里", weight: 1.45),
                ],
                rulerName: "贝尼托·墨索里尼", rulerTitle: "领袖首相",
                rulerMilitary: 68, rulerAdmin: 74, rulerDiplo: 76, rulerCharisma: 82,
                rulerTraits: ["Ambitious", "Hawkish", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "spain", name: "西班牙", shortName: "西", color: "#D99B26",
                culture: "spanish", religion: "catholic", polity: "Republic", style: "fascist",
                capitalLon: -3.7, capitalLat: 40.4, capitalName: "马德里",
                anchors: [
                    HistoricalAnchor(lon: 2.2, lat: 41.4, provinceName: "巴塞罗那", weight: 1.1),
                    HistoricalAnchor(lon: -6.0, lat: 37.4, provinceName: "塞维利亚", weight: 1.15),
                    HistoricalAnchor(lon: -2.9, lat: 43.3, provinceName: "毕尔巴鄂", weight: 1.05),
                    HistoricalAnchor(lon: -0.4, lat: 39.5, provinceName: "瓦伦西亚", weight: 1.05),
                ],
                rulerName: "弗朗西斯科·佛朗哥", rulerTitle: "考迪罗",
                rulerMilitary: 78, rulerAdmin: 76, rulerDiplo: 74, rulerCharisma: 72,
                rulerTraits: ["IronFist", "Patient", "Veteran"]
            ),
            HistoricalNationSpec(
                id: "finland", name: "芬兰共和国", shortName: "芬", color: "#6FA8DC",
                culture: "norse", religion: "protestant", polity: "Republic", style: "presidential",
                capitalLon: 24.93545, capitalLat: 60.16952, capitalName: "赫尔辛基",
                anchors: [
                    HistoricalAnchor(lon: 25.5, lat: 65.0, provinceName: "奥卢", weight: 1.2),
                    HistoricalAnchor(lon: 28.7, lat: 60.7, provinceName: "维堡", weight: 0.95),
                    HistoricalAnchor(lon: 25.7, lat: 66.5, provinceName: "罗瓦涅米", weight: 1.2),
                ],
                rulerName: "屈厄斯蒂·卡利奥", rulerTitle: "总统",
                rulerMilitary: 76, rulerAdmin: 82, rulerDiplo: 84, rulerCharisma: 86,
                rulerTraits: ["Patient", "Beloved", "Just"],
                headOfGovernment: "卡尔·古斯塔夫·曼纳海姆", headOfGovernmentTitle: "国防军总司令"
            ),
            HistoricalNationSpec(
                id: "sweden", name: "瑞典王国", shortName: "瑞", color: "#2E75B6",
                culture: "norse", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: 18.1, capitalLat: 59.3, capitalName: "斯德哥尔摩",
                anchors: [
                    HistoricalAnchor(lon: 12.0, lat: 57.7, provinceName: "哥德堡", weight: 1.05),
                    HistoricalAnchor(lon: 20.3, lat: 63.8, provinceName: "于默奥", weight: 1.2),
                ],
                rulerName: "古斯塔夫五世", rulerTitle: "国王",
                rulerMilitary: 64, rulerAdmin: 82, rulerDiplo: 86, rulerCharisma: 80,
                rulerTraits: ["Dovish", "Financier"]
            ),
            HistoricalNationSpec(
                id: "norway", name: "挪威王国", shortName: "挪", color: "#9E3B3B",
                culture: "norse", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: 10.74609, capitalLat: 59.91273, capitalName: "奥斯陆",
                anchors: [
                    HistoricalAnchor(lon: 5.3, lat: 60.4, provinceName: "卑尔根", weight: 1.1),
                    HistoricalAnchor(lon: 10.4, lat: 63.4, provinceName: "特隆赫姆", weight: 1.2),
                    HistoricalAnchor(lon: 17.4, lat: 68.4, provinceName: "纳尔维克", weight: 1.25),
                ],
                rulerName: "哈康七世", rulerTitle: "国王",
                rulerMilitary: 68, rulerAdmin: 78, rulerDiplo: 80, rulerCharisma: 84,
                rulerTraits: ["Just", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "netherlands", name: "荷兰王国", shortName: "荷", color: "#E67E22",
                culture: "dutch", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: 4.9, capitalLat: 52.4, capitalName: "阿姆斯特丹",
                anchors: [
                    HistoricalAnchor(lon: 4.5, lat: 51.9, provinceName: "鹿特丹", weight: 0.78),
                    HistoricalAnchor(lon: 6.6, lat: 53.2, provinceName: "格罗宁根", weight: 0.78),
                ],
                rulerName: "威廉明娜", rulerTitle: "女王",
                rulerMilitary: 64, rulerAdmin: 86, rulerDiplo: 84, rulerCharisma: 88,
                rulerTraits: ["Financier", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "romania", name: "罗马尼亚王国", shortName: "罗", color: "#C9A227",
                culture: "roman", religion: "orthodox", polity: "Kingdom", style: "absolute",
                capitalLon: 26.1, capitalLat: 44.85, capitalName: "布加勒斯特",
                anchors: [
                    HistoricalAnchor(lon: 23.6, lat: 46.8, provinceName: "克卢日", weight: 1.0),
                    HistoricalAnchor(lon: 28.6, lat: 44.2, provinceName: "康斯坦察", weight: 0.95),
                    HistoricalAnchor(lon: 27.6, lat: 47.2, provinceName: "雅西", weight: 0.95),
                ],
                rulerName: "卡罗尔二世", rulerTitle: "国王",
                rulerMilitary: 68, rulerAdmin: 70, rulerDiplo: 72, rulerCharisma: 70,
                rulerTraits: ["Ambitious", "Greedy"]
            ),
            HistoricalNationSpec(
                id: "hungary", name: "匈牙利王国", shortName: "匈", color: "#8D5A38",
                culture: "hungarian", religion: "catholic", polity: "Kingdom", style: "regency",
                capitalLon: 19.0, capitalLat: 47.5, capitalName: "布达佩斯",
                anchors: [
                    HistoricalAnchor(lon: 21.6, lat: 47.5, provinceName: "德布勒森", weight: 0.88),
                    HistoricalAnchor(lon: 20.1, lat: 46.3, provinceName: "塞格德", weight: 0.85),
                ],
                rulerName: "米克洛什·霍尔蒂", rulerTitle: "摄政王",
                rulerMilitary: 76, rulerAdmin: 74, rulerDiplo: 74, rulerCharisma: 76,
                rulerTraits: ["NavalMastery", "Veteran"]
            ),
            HistoricalNationSpec(
                id: "yugoslavia", name: "南斯拉夫王国", shortName: "南", color: "#5B6ABF",
                culture: "slavic", religion: "orthodox", polity: "Kingdom", style: "regency",
                capitalLon: 20.5, capitalLat: 44.8, capitalName: "贝尔格莱德",
                anchors: [
                    HistoricalAnchor(lon: 16.0, lat: 45.8, provinceName: "萨格勒布", weight: 0.95),
                    HistoricalAnchor(lon: 18.4, lat: 43.9, provinceName: "萨拉热窝", weight: 0.95),
                    HistoricalAnchor(lon: 21.4, lat: 42.0, provinceName: "斯科普里", weight: 0.9),
                ],
                rulerName: "保罗亲王", rulerTitle: "摄政王",
                rulerMilitary: 70, rulerAdmin: 72, rulerDiplo: 76, rulerCharisma: 74,
                rulerTraits: ["Diplomatic", "Patient"]
            ),
            HistoricalNationSpec(
                id: "greece", name: "希腊王国", shortName: "希", color: "#4DA6E0",
                culture: "greek", religion: "orthodox", polity: "Kingdom", style: "dualMonarchy",
                capitalLon: 23.7, capitalLat: 38.0, capitalName: "雅典",
                anchors: [
                    HistoricalAnchor(lon: 22.9, lat: 40.6, provinceName: "塞萨洛尼基", weight: 0.95),
                    HistoricalAnchor(lon: 25.1, lat: 35.3, provinceName: "伊拉克利翁", weight: 1.1),
                ],
                rulerName: "乔治二世", rulerTitle: "国王",
                rulerMilitary: 68, rulerAdmin: 76, rulerDiplo: 80, rulerCharisma: 78,
                rulerTraits: ["Patient", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "turkey", name: "土耳其共和国", shortName: "土", color: "#C0392B",
                culture: "turkic", religion: "islam", polity: "Republic", style: "presidential",
                capitalLon: 32.9, capitalLat: 39.9, capitalName: "安卡拉",
                anchors: [
                    HistoricalAnchor(lon: 28.9, lat: 41.0, provinceName: "伊斯坦布尔", weight: 1.15),
                    HistoricalAnchor(lon: 27.1, lat: 38.4, provinceName: "伊兹密尔", weight: 1.15),
                    HistoricalAnchor(lon: 41.3, lat: 39.9, provinceName: "埃尔祖鲁姆", weight: 1.3),
                    HistoricalAnchor(lon: 35.3, lat: 37.0, provinceName: "阿达纳", weight: 1.2),
                ],
                rulerName: "伊斯梅特·伊纳尼", rulerTitle: "总统",
                rulerMilitary: 80, rulerAdmin: 84, rulerDiplo: 90, rulerCharisma: 82,
                rulerTraits: ["MasterDiplomat", "Reformer", "Patient"]
            ),
            // v8.0.0 彻底细化拆分：比利时、卢森堡、瑞士、丹麦、葡萄牙、爱尔兰、保加利亚、斯洛伐克、波罗的海三国（共 27 国！）
            HistoricalNationSpec(
                id: "belgium", name: "比利时王国", shortName: "比", color: "#B87A3D",
                culture: "french", religion: "catholic", polity: "Kingdom", style: "constitutional",
                capitalLon: 4.35, capitalLat: 50.85, capitalName: "布鲁塞尔",
                anchors: [
                    HistoricalAnchor(lon: 4.4, lat: 51.2, provinceName: "安特卫普", weight: 0.72),
                    HistoricalAnchor(lon: 5.57, lat: 50.63, provinceName: "列日", weight: 0.70),
                ],
                rulerName: "利奥波德三世", rulerTitle: "国王",
                rulerMilitary: 72, rulerAdmin: 78, rulerDiplo: 76, rulerCharisma: 78,
                rulerTraits: ["Stubborn", "Patient"]
            ),
            HistoricalNationSpec(
                id: "luxembourg", name: "卢森堡大公国", shortName: "卢", color: "#5DADE2",
                culture: "french", religion: "catholic", polity: "Kingdom", style: "principality",
                capitalLon: 6.13, capitalLat: 49.61, capitalName: "卢森堡",
                anchors: [],
                rulerName: "夏洛特女大公", rulerTitle: "大公",
                rulerMilitary: 52, rulerAdmin: 82, rulerDiplo: 84, rulerCharisma: 86,
                rulerTraits: ["Dovish", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "switzerland", name: "瑞士联邦", shortName: "瑞士", color: "#D93838",
                culture: "german", religion: "protestant", polity: "Federation", style: "confederation",
                capitalLon: 7.45, capitalLat: 46.95, capitalName: "伯尔尼",
                anchors: [
                    HistoricalAnchor(lon: 8.54, lat: 47.37, provinceName: "苏黎世", weight: 0.72),
                    HistoricalAnchor(lon: 6.14, lat: 46.20, provinceName: "日内瓦", weight: 0.72),
                ],
                rulerName: "菲利普·埃特", rulerTitle: "瑞士联邦主席",
                rulerMilitary: 55, rulerAdmin: 88, rulerDiplo: 88, rulerCharisma: 80,
                rulerTraits: ["Patient", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "denmark", name: "丹麦王国", shortName: "丹", color: "#B83B4B",
                culture: "norse", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: 12.56553, capitalLat: 55.67594, capitalName: "哥本哈根",
                anchors: [
                    HistoricalAnchor(lon: 10.21, lat: 56.16, provinceName: "奥胡斯", weight: 0.78),
                ],
                rulerName: "克里斯蒂安十世", rulerTitle: "国王",
                rulerMilitary: 62, rulerAdmin: 80, rulerDiplo: 82, rulerCharisma: 86,
                rulerTraits: ["Dovish", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "portugal", name: "葡萄牙共和国", shortName: "葡", color: "#2D7A4F",
                culture: "portuguese", religion: "catholic", polity: "Republic", style: "dictatorship",
                capitalLon: -9.14, capitalLat: 38.72, capitalName: "里斯本",
                anchors: [
                    HistoricalAnchor(lon: -8.61, lat: 41.15, provinceName: "波尔图", weight: 0.85),
                ],
                rulerName: "安东尼奥·萨拉查", rulerTitle: "总理",
                rulerMilitary: 66, rulerAdmin: 84, rulerDiplo: 84, rulerCharisma: 76,
                rulerTraits: ["Financier", "Patient", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "ireland", name: "爱尔兰", shortName: "爱", color: "#3CB371",
                culture: "english", religion: "catholic", polity: "Republic", style: "parliamentary",
                capitalLon: -6.26, capitalLat: 53.35, capitalName: "都柏林",
                anchors: [
                    HistoricalAnchor(lon: -8.47, lat: 51.90, provinceName: "科克", weight: 0.85),
                ],
                rulerName: "埃蒙·德瓦莱拉", rulerTitle: "总理",
                rulerMilitary: 68, rulerAdmin: 80, rulerDiplo: 84, rulerCharisma: 82,
                rulerTraits: ["Stubborn", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "bulgaria", name: "保加利亚王国", shortName: "保", color: "#4E8B63",
                culture: "slavic", religion: "orthodox", polity: "Kingdom", style: "constitutional",
                capitalLon: 23.32, capitalLat: 42.70, capitalName: "索菲亚",
                anchors: [
                    HistoricalAnchor(lon: 24.75, lat: 42.14, provinceName: "普罗夫迪夫", weight: 0.85),
                    HistoricalAnchor(lon: 27.91, lat: 43.21, provinceName: "瓦尔纳", weight: 0.82),
                ],
                rulerName: "鲍里斯三世", rulerTitle: "沙皇",
                rulerMilitary: 72, rulerAdmin: 78, rulerDiplo: 84, rulerCharisma: 82,
                rulerTraits: ["Diplomatic", "Patient"]
            ),
            HistoricalNationSpec(
                id: "slovakia", name: "斯洛伐克共和国", shortName: "斯", color: "#6E88B8",
                culture: "slavic", religion: "catholic", polity: "Republic", style: "dictatorship",
                capitalLon: 17.85, capitalLat: 48.45, capitalName: "布拉迪斯拉发",
                anchors: [
                    HistoricalAnchor(lon: 21.26, lat: 48.72, provinceName: "科希策", weight: 0.72),
                ],
                rulerName: "约瑟夫·蒂索", rulerTitle: "总统",
                rulerMilitary: 60, rulerAdmin: 70, rulerDiplo: 68, rulerCharisma: 68,
                rulerTraits: ["Dovish", "Patient"]
            ),
            HistoricalNationSpec(
                id: "lithuania", name: "立陶宛共和国", shortName: "立", color: "#A58A3C",
                culture: "polish", religion: "catholic", polity: "Republic", style: "presidential",
                capitalLon: 23.90, capitalLat: 54.90, capitalName: "考纳斯",
                anchors: [
                    HistoricalAnchor(lon: 23.31, lat: 55.93, provinceName: "希奥利艾", weight: 0.78),
                ],
                rulerName: "安塔纳斯·斯梅托纳", rulerTitle: "总统",
                rulerMilitary: 64, rulerAdmin: 74, rulerDiplo: 74, rulerCharisma: 72,
                rulerTraits: ["Patient", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "latvia", name: "拉脱维亚共和国", shortName: "拉", color: "#8C3B4A",
                culture: "polish", religion: "protestant", polity: "Republic", style: "presidential",
                capitalLon: 24.11, capitalLat: 56.95, capitalName: "里加",
                anchors: [],
                rulerName: "卡尔利斯·乌尔马尼斯", rulerTitle: "总统",
                rulerMilitary: 64, rulerAdmin: 76, rulerDiplo: 74, rulerCharisma: 76,
                rulerTraits: ["Administrator", "Patient"]
            ),
            HistoricalNationSpec(
                id: "estonia", name: "爱沙尼亚共和国", shortName: "爱沙", color: "#4D82B8",
                culture: "norse", religion: "protestant", polity: "Republic", style: "presidential",
                capitalLon: 24.75, capitalLat: 59.44, capitalName: "塔林",
                anchors: [],
                rulerName: "康斯坦丁·帕茨", rulerTitle: "总统",
                rulerMilitary: 64, rulerAdmin: 76, rulerDiplo: 74, rulerCharisma: 74,
                rulerTraits: ["Administrator", "Patient"]
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "germany", defenderId: "poland", casusBelli: "白色方案 · 闪击波兰"),
            HistoricalWarSpec(attackerId: "slovakia", defenderId: "poland", casusBelli: "斯洛伐克参加对波兰的入侵"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "英法协作", memberIds: ["uk", "france"]),
            HistoricalAllianceSpec(name: "德斯军事协作", memberIds: ["germany", "slovakia"]),
        ],
        openingVassals: [
            HistoricalVassalSpec(overlordId: "germany", vassalId: "slovakia", tributeRate: 0.15),
        ],
        tags: ["二战", "欧洲战场", "闪电战", "27国细化"],
        rebelMode: "historical",
        eraOverride: "ww2"
    )

    // 剧本 11：二战亚洲太平洋 · 太平洋风暴（公元 1941 年 12 月 · 东亚与太平洋 · 13 国细化）
    private static let ww2Asia1941 = HistoricalScenario(
        id: "ww2_asia_1941",
        title: "二战亚洲太平洋 · 太平洋风暴",
        subtitle: "1941年12月 · 全民族抗战与太平洋战火 · 13国细化",
        region: .eastAsiaJapan,
        year: 1941,
        startMonth: 12,
        startDay: 1,
        eraName: "二战亚太",
        description: "1941 年 12 月 1 日，中日战事仍在持续。日本已决定对美英开战，珍珠港和马来亚的战事尚未开始。泰国尚未与日本缔结同盟。",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 320,
        nations: [
            HistoricalNationSpec(
                id: "roc", name: "中华民国国民政府", shortName: "国", color: "#463EC4",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "presidential",
                capitalLon: 106.5, capitalLat: 29.5, capitalName: "重庆",
                anchors: [
                    HistoricalAnchor(lon: 104.1, lat: 30.7, provinceName: "成都", weight: 1.35),
                    HistoricalAnchor(lon: 102.7, lat: 25.0, provinceName: "昆明", weight: 1.4),
                    HistoricalAnchor(lon: 108.9, lat: 34.3, provinceName: "西安", weight: 1.15),
                    HistoricalAnchor(lon: 113.0, lat: 28.2, provinceName: "长沙", weight: 1.2),
                    HistoricalAnchor(lon: 110.3, lat: 25.3, provinceName: "桂林", weight: 1.25),
                    HistoricalAnchor(lon: 106.7, lat: 26.6, provinceName: "贵阳", weight: 1.25),
                    HistoricalAnchor(lon: 103.8, lat: 36.1, provinceName: "兰州", weight: 1.5),
                    HistoricalAnchor(lon: 114.9, lat: 25.8, provinceName: "赣州", weight: 1.15),
                ],
                rulerName: "林森", rulerTitle: "国民政府主席",
                rulerMilitary: 68, rulerAdmin: 82, rulerDiplo: 84, rulerCharisma: 86,
                rulerTraits: ["Patient", "Scholar", "Just"],
                headOfGovernment: "蒋中正", headOfGovernmentTitle: "军事委员会委员长"
            ),
            HistoricalNationSpec(
                id: "yanan", name: "陕甘宁边区政府", shortName: "边区", color: "#C82829",
                culture: "chinese", religion: "chineseFolk", polity: "Republic", style: "communist",
                capitalLon: 109.5, capitalLat: 36.6, capitalName: "延安",
                anchors: [
                    HistoricalAnchor(lon: 113.1, lat: 36.2, provinceName: "长治", weight: 0.95),
                    HistoricalAnchor(lon: 114.5, lat: 38.0, provinceName: "石家庄", weight: 0.95),
                    HistoricalAnchor(lon: 112.5, lat: 37.9, provinceName: "太原", weight: 0.95),
                ],
                rulerName: "毛泽东", rulerTitle: "主席",
                rulerMilitary: 95, rulerAdmin: 90, rulerDiplo: 88, rulerCharisma: 96,
                rulerTraits: ["Genius", "Strategist", "Visionary", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "japan", name: "大日本帝国", shortName: "日", color: "#D48166",
                culture: "japanese", religion: "shinto", polity: "Empire", style: "dualMonarchy",
                capitalLon: 139.7, capitalLat: 35.7, capitalName: "东京",
                anchors: [
                    HistoricalAnchor(lon: 135.5, lat: 34.7, provinceName: "大阪", weight: 1.15),
                    HistoricalAnchor(lon: 136.9, lat: 35.2, provinceName: "名古屋", weight: 1.05),
                    HistoricalAnchor(lon: 130.4, lat: 33.6, provinceName: "福冈", weight: 1.2),
                    HistoricalAnchor(lon: 141.3, lat: 43.1, provinceName: "札幌", weight: 1.35),
                    HistoricalAnchor(lon: 127.0, lat: 37.6, provinceName: "汉城", weight: 1.25),
                    HistoricalAnchor(lon: 129.0, lat: 35.2, provinceName: "釜山", weight: 1.15),
                    HistoricalAnchor(lon: 121.5, lat: 25.0, provinceName: "台北", weight: 1.2),
                    HistoricalAnchor(lon: 121.5, lat: 31.2, provinceName: "上海", weight: 1.15),
                    HistoricalAnchor(lon: 118.8, lat: 32.1, provinceName: "南京", weight: 1.1),
                    HistoricalAnchor(lon: 116.4, lat: 39.9, provinceName: "北平", weight: 1.1),
                    HistoricalAnchor(lon: 114.3, lat: 30.6, provinceName: "武汉", weight: 1.05),
                    HistoricalAnchor(lon: 113.3, lat: 23.1, provinceName: "广州", weight: 1.05),
                    HistoricalAnchor(lon: 127.7, lat: 26.2, provinceName: "那霸", weight: 1.1),
                    HistoricalAnchor(lon: 110.3, lat: 20.0, provinceName: "海口", weight: 1.1),
                ],
                rulerName: "裕仁", rulerTitle: "天皇",
                rulerMilitary: 74, rulerAdmin: 78, rulerDiplo: 74, rulerCharisma: 82,
                rulerTraits: ["Stubborn", "Patient", "NaturalLeader"],
                headOfGovernment: "东条英机", headOfGovernmentTitle: "内阁总理大臣",
                historicalArmyScale: 1.20
            ),
            HistoricalNationSpec(
                id: "manchukuo", name: "伪满洲国", shortName: "满", color: "#B7950B",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "regency",
                capitalLon: 125.3, capitalLat: 43.9, capitalName: "长春",
                anchors: [
                    HistoricalAnchor(lon: 123.4, lat: 41.8, provinceName: "奉天", weight: 1.2),
                    HistoricalAnchor(lon: 126.55, lat: 43.84, provinceName: "吉林", weight: 1.1),
                    HistoricalAnchor(lon: 126.6, lat: 45.8, provinceName: "哈尔滨", weight: 1.25),
                    HistoricalAnchor(lon: 121.6, lat: 38.9, provinceName: "大连", weight: 1.1),
                    HistoricalAnchor(lon: 121.13, lat: 41.11, provinceName: "锦州", weight: 1.1),
                    HistoricalAnchor(lon: 124.38, lat: 40.13, provinceName: "安东", weight: 1.05),
                    HistoricalAnchor(lon: 123.9, lat: 47.3, provinceName: "齐齐哈尔", weight: 1.25),
                    HistoricalAnchor(lon: 127.50, lat: 50.14, provinceName: "黑河", weight: 1.15),
                    HistoricalAnchor(lon: 130.36, lat: 46.80, provinceName: "佳木斯", weight: 1.15),
                    HistoricalAnchor(lon: 129.63, lat: 44.55, provinceName: "牡丹江", weight: 1.1),
                    HistoricalAnchor(lon: 119.76, lat: 49.21, provinceName: "海拉尔", weight: 1.15),
                    HistoricalAnchor(lon: 117.45, lat: 49.59, provinceName: "满洲里", weight: 1.1),
                    HistoricalAnchor(lon: 122.26, lat: 43.62, provinceName: "通辽", weight: 1.05),
                    HistoricalAnchor(lon: 118.90, lat: 42.26, provinceName: "赤峰", weight: 1.05),
                    HistoricalAnchor(lon: 117.9, lat: 41.0, provinceName: "承德", weight: 1.15),
                ],
                rulerName: "爱新觉罗·溥仪", rulerTitle: "康德皇帝",
                rulerMilitary: 42, rulerAdmin: 54, rulerDiplo: 60, rulerCharisma: 56,
                rulerTraits: ["Dovish", "Paranoid"]
            ),
            HistoricalNationSpec(
                id: "ussr_fe", name: "苏联", shortName: "苏", color: "#9B1C1C",
                culture: "slavic", religion: "orthodox", polity: "Republic", style: "communist",
                capitalLon: 131.9, capitalLat: 43.1, capitalName: "海参崴",
                anchors: [
                    HistoricalAnchor(lon: 135.1, lat: 48.5, provinceName: "伯力", weight: 1.45),
                    HistoricalAnchor(lon: 113.5, lat: 52.0, provinceName: "赤塔", weight: 1.65),
                    HistoricalAnchor(lon: 127.55, lat: 50.42, provinceName: "布拉戈维申斯克", weight: 1.4),
                ],
                rulerName: "约瑟夫·斯大林", rulerTitle: "最高统帅",
                rulerMilitary: 90, rulerAdmin: 88, rulerDiplo: 82, rulerCharisma: 86,
                rulerTraits: ["BattleHardened", "IronFist", "Veteran"]
            ),
            HistoricalNationSpec(
                id: "uk_burma", name: "英属印缅", shortName: "英缅", color: "#D65A5A",
                culture: "english", religion: "protestant", polity: "Republic", style: "protectorate",
                capitalLon: 96.2, capitalLat: 16.8, capitalName: "仰光",
                anchors: [
                    HistoricalAnchor(lon: 96.1, lat: 22.0, provinceName: "曼德勒", weight: 1.15),
                    HistoricalAnchor(lon: 97.4, lat: 25.4, provinceName: "密支那", weight: 1.15),
                    HistoricalAnchor(lon: 88.4, lat: 22.6, provinceName: "加尔各答", weight: 1.25),
                    HistoricalAnchor(lon: 93.9, lat: 24.8, provinceName: "英帕尔", weight: 1.15),
                    HistoricalAnchor(lon: 114.2, lat: 22.3, provinceName: "香港", weight: 0.48),
                ],
                rulerName: "罗伯特·布鲁克-波帕姆", rulerTitle: "远东总司令",
                rulerMilitary: 80, rulerAdmin: 78, rulerDiplo: 80, rulerCharisma: 78,
                rulerTraits: ["Veteran", "Patient"]
            ),
            HistoricalNationSpec(
                id: "indochina", name: "法属印度支那", shortName: "印支", color: "#4A74B4",
                culture: "vietnamese", religion: "catholic", polity: "Republic", style: "protectorate",
                capitalLon: 105.8, capitalLat: 21.0, capitalName: "河内",
                anchors: [
                    HistoricalAnchor(lon: 106.7, lat: 10.8, provinceName: "西贡", weight: 1.15),
                    HistoricalAnchor(lon: 107.6, lat: 16.5, provinceName: "顺化", weight: 1.1),
                    HistoricalAnchor(lon: 102.6, lat: 18.0, provinceName: "万象", weight: 1.05),
                    HistoricalAnchor(lon: 104.9, lat: 11.6, provinceName: "金边", weight: 1.05),
                ],
                rulerName: "让·德古", rulerTitle: "总督",
                rulerMilitary: 66, rulerAdmin: 74, rulerDiplo: 72, rulerCharisma: 68,
                rulerTraits: ["Administrator", "Patient"]
            ),
            HistoricalNationSpec(
                id: "philippines", name: "美属菲律宾", shortName: "美菲", color: "#3B82C4",
                culture: "english", religion: "catholic", polity: "Federation", style: "federal",
                capitalLon: 121.0, capitalLat: 14.6, capitalName: "马尼拉",
                anchors: [
                    HistoricalAnchor(lon: 123.9, lat: 10.3, provinceName: "宿务", weight: 1.15),
                    HistoricalAnchor(lon: 125.6, lat: 7.1, provinceName: "达沃", weight: 1.1),
                ],
                rulerName: "道格拉斯·麦克阿瑟", rulerTitle: "远东总司令",
                rulerMilitary: 90, rulerAdmin: 80, rulerDiplo: 82, rulerCharisma: 90,
                rulerTraits: ["Charismatic", "NavalMastery", "Tactician"]
            ),
            HistoricalNationSpec(
                id: "thailand", name: "泰国", shortName: "泰", color: "#2E8B57",
                culture: "vietnamese", religion: "buddhism", polity: "Kingdom", style: "junta",
                capitalLon: 100.5, capitalLat: 13.8, capitalName: "曼谷",
                anchors: [
                    HistoricalAnchor(lon: 99.0, lat: 18.8, provinceName: "清迈", weight: 1.15),
                    HistoricalAnchor(lon: 102.1, lat: 15.0, provinceName: "呵叻", weight: 1.05),
                ],
                rulerName: "銮披汶·颂堪", rulerTitle: "元帅",
                rulerMilitary: 74, rulerAdmin: 74, rulerDiplo: 78, rulerCharisma: 76,
                rulerTraits: ["Ambitious", "Diplomatic"]
            ),
            // v8.0.0 细化拆分亚太战区：英属马来新加坡、荷属东印度、蒙古人民共和国、美军太平洋前哨（共 13 国）
            HistoricalNationSpec(
                id: "uk_malaya", name: "英属马来亚", shortName: "马来", color: "#E06D7E",
                culture: "english", religion: "protestant", polity: "Republic", style: "protectorate",
                capitalLon: 103.82, capitalLat: 1.35, capitalName: "新加坡",
                anchors: [
                    HistoricalAnchor(lon: 101.69, lat: 3.14, provinceName: "吉隆坡", weight: 1.0),
                    HistoricalAnchor(lon: 110.35, lat: 1.55, provinceName: "古晋", weight: 1.05),
                    HistoricalAnchor(lon: 116.07, lat: 5.98, provinceName: "亚庇", weight: 1.05),
                ],
                rulerName: "亚瑟·帕西瓦尔", rulerTitle: "马来亚总司令",
                rulerMilitary: 72, rulerAdmin: 76, rulerDiplo: 74, rulerCharisma: 74,
                rulerTraits: ["Patient", "Veteran"]
            ),
            HistoricalNationSpec(
                id: "dutch_ei", name: "荷属东印度", shortName: "东印", color: "#E67E22",
                culture: "dutch", religion: "protestant", polity: "Republic", style: "protectorate",
                capitalLon: 106.85, capitalLat: -6.21, capitalName: "巴达维亚",
                anchors: [
                    HistoricalAnchor(lon: 112.75, lat: -7.25, provinceName: "泗水", weight: 1.05),
                    HistoricalAnchor(lon: 98.67, lat: 3.59, provinceName: "棉兰", weight: 1.1),
                    HistoricalAnchor(lon: 116.85, lat: -1.27, provinceName: "巴厘巴板", weight: 1.1),
                ],
                rulerName: "海因·特·波尔滕", rulerTitle: "荷印陆军总司令",
                rulerMilitary: 76, rulerAdmin: 78, rulerDiplo: 76, rulerCharisma: 76,
                rulerTraits: ["NavalMastery", "Brave"]
            ),
            HistoricalNationSpec(
                id: "mongolia", name: "蒙古人民共和国", shortName: "蒙", color: "#A88B2E",
                culture: "mongol", religion: "buddhism", polity: "Republic", style: "communist",
                capitalLon: 106.91, capitalLat: 47.92, capitalName: "乌兰巴托",
                anchors: [
                    HistoricalAnchor(lon: 97.0, lat: 46.5, provinceName: "科布多", weight: 1.25),
                    HistoricalAnchor(lon: 114.5, lat: 48.0, provinceName: "乔巴山", weight: 1.2),
                ],
                rulerName: "霍尔洛·乔巴山", rulerTitle: "元帅",
                rulerMilitary: 84, rulerAdmin: 78, rulerDiplo: 76, rulerCharisma: 82,
                rulerTraits: ["IronFist", "BattleHardened"]
            ),
            HistoricalNationSpec(
                id: "usa_pacific", name: "美利坚合众国", shortName: "美", color: "#1F5EA8",
                culture: "english", religion: "protestant", polity: "Federation", style: "federal",
                capitalLon: 144.79, capitalLat: 13.44, capitalName: "关岛",
                anchors: [
                    HistoricalAnchor(lon: 145.75, lat: 15.18, provinceName: "塞班", weight: 1.05),
                    HistoricalAnchor(lon: 134.48, lat: 7.34, provinceName: "帕劳", weight: 0.95),
                    HistoricalAnchor(lon: 145.8, lat: -5.2, provinceName: "马当", weight: 1.10),
                    HistoricalAnchor(lon: 143.6, lat: -3.55, provinceName: "韦瓦克", weight: 1.10),
                ],
                rulerName: "富兰克林·罗斯福", rulerTitle: "总统",
                rulerMilitary: 92, rulerAdmin: 94, rulerDiplo: 92, rulerCharisma: 94,
                rulerTraits: ["Genius", "NavalMastery", "Strategist"],
                headOfGovernment: "道格拉斯·麦克阿瑟", headOfGovernmentTitle: "远东陆军总司令"
            ),
        ],
        openingWars: [
            // v14.0.0 史实分歧修复：1941 年 12 月初开局仅中日已全面交战；第 4 日「偷袭珍珠港」事件真正拍板南进太平洋大战或北进苏联远东！
            HistoricalWarSpec(attackerId: "japan", defenderId: "roc", casusBelli: "全面抗日战争"),
            HistoricalWarSpec(attackerId: "japan", defenderId: "yanan", casusBelli: "华北敌后抗战"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "中国抗日民族统一战线", memberIds: ["roc", "yanan"]),
            HistoricalAllianceSpec(name: "太平洋盟国防卫协定", memberIds: ["uk_burma", "uk_malaya", "dutch_ei", "philippines", "usa_pacific"]),
            HistoricalAllianceSpec(name: "日本与伪满洲国", memberIds: ["japan", "manchukuo"]),
            HistoricalAllianceSpec(name: "苏蒙互助同盟", memberIds: ["ussr_fe", "mongolia"]),
        ],
        openingVassals: [
            HistoricalVassalSpec(overlordId: "japan", vassalId: "manchukuo", tributeRate: 0.20),
        ],
        tags: ["二战", "亚太战场", "抗战", "13国细化"],
        rebelMode: "historical",
        eraOverride: "ww2"
    )

    // 剧本 12：冷战铁幕 · 1950（公元 1950 年 6 月 · 世界全图 · 28 国细化）
    private static let coldwar1950 = HistoricalScenario(
        id: "coldwar_1950",
        title: "冷战铁幕 · 1950",
        subtitle: "两大阵营 · 核威慑时代（28国全球精图）",
        region: .world,
        year: 1950,
        startMonth: 6,
        startDay: 1,
        eraName: "冷战时代",
        description: "1950年6月，铁幕横贯欧陆、新中国屹立东方，美苏两大超级大国进入原子弹与战略导弹威慑时代。二十八个主要国家完整呈现北美、西欧、东德波兰、朝鲜半岛、中东、南亚、东南亚与拉美冷战格局。",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 340,
        nations: [
            HistoricalNationSpec(
                id: "usa", name: "美利坚合众国", shortName: "美", color: "#2B6CB0",
                culture: "english", religion: "protestant", polity: "Federation", style: "federal",
                capitalLon: -77.0, capitalLat: 38.9, capitalName: "华盛顿",
                anchors: [
                    HistoricalAnchor(lon: -74.0, lat: 40.7, provinceName: "纽约", weight: 1.4),
                    HistoricalAnchor(lon: -87.6, lat: 41.9, provinceName: "芝加哥", weight: 1.5),
                    HistoricalAnchor(lon: -118.2, lat: 34.1, provinceName: "洛杉矶", weight: 1.55),
                    HistoricalAnchor(lon: -95.4, lat: 29.8, provinceName: "休斯敦", weight: 1.35),
                    HistoricalAnchor(lon: -149.9, lat: 61.2, provinceName: "安克雷奇", weight: 1.45),
                ],
                rulerName: "哈里·杜鲁门", rulerTitle: "总统",
                rulerMilitary: 88, rulerAdmin: 88, rulerDiplo: 88, rulerCharisma: 84,
                rulerTraits: ["NavalMastery", "IronFist", "Financier"]
            ),
            HistoricalNationSpec(
                id: "ussr", name: "苏联", shortName: "苏", color: "#B92B27",
                culture: "slavic", religion: "orthodox", polity: "Republic", style: "communist",
                capitalLon: 37.6, capitalLat: 55.8, capitalName: "莫斯科",
                anchors: [
                    HistoricalAnchor(lon: 30.3, lat: 59.9, provinceName: "列宁格勒", weight: 1.45),
                    HistoricalAnchor(lon: 30.5, lat: 50.4, provinceName: "基辅", weight: 1.4),
                    HistoricalAnchor(lon: 60.6, lat: 56.8, provinceName: "斯维尔德洛夫斯克", weight: 1.85),
                    HistoricalAnchor(lon: 82.9, lat: 55.0, provinceName: "新西伯利亚", weight: 2.0),
                    HistoricalAnchor(lon: 131.9, lat: 43.1, provinceName: "海参崴", weight: 1.75),
                    HistoricalAnchor(lon: 69.2, lat: 41.3, provinceName: "塔什干", weight: 1.6),
                ],
                rulerName: "约瑟夫·斯大林", rulerTitle: "部长会议主席",
                rulerMilitary: 90, rulerAdmin: 88, rulerDiplo: 82, rulerCharisma: 86,
                rulerTraits: ["IronFist", "BattleHardened", "Paranoid"]
            ),
            HistoricalNationSpec(
                id: "prc", name: "中华人民共和国", shortName: "中", color: "#D9363E",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "communist",
                capitalLon: 116.4, capitalLat: 39.9, capitalName: "北京",
                anchors: [
                    HistoricalAnchor(lon: 121.5, lat: 31.2, provinceName: "上海", weight: 1.35),
                    HistoricalAnchor(lon: 113.3, lat: 23.1, provinceName: "广州", weight: 1.35),
                    HistoricalAnchor(lon: 104.1, lat: 30.7, provinceName: "成都", weight: 1.4),
                    HistoricalAnchor(lon: 123.4, lat: 41.8, provinceName: "沈阳", weight: 1.3),
                    HistoricalAnchor(lon: 87.6, lat: 43.8, provinceName: "乌鲁木齐", weight: 1.6),
                    HistoricalAnchor(lon: 91.1, lat: 29.7, provinceName: "拉萨", weight: 1.5),
                ],
                rulerName: "毛泽东", rulerTitle: "主席",
                rulerMilitary: 96, rulerAdmin: 90, rulerDiplo: 88, rulerCharisma: 96,
                rulerTraits: ["Genius", "Strategist", "Visionary", "Unifier"],
                headOfGovernment: "周恩来", headOfGovernmentTitle: "政务院总理",
                historicalPopScale: 1.40
            ),
            HistoricalNationSpec(
                id: "uk", name: "大英帝国", shortName: "英", color: "#C84B52",
                culture: "english", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: -0.1, capitalLat: 51.5, capitalName: "伦敦",
                anchors: [
                    HistoricalAnchor(lon: -3.2, lat: 55.9, provinceName: "爱丁堡", weight: 1.15),
                    HistoricalAnchor(lon: 36.8, lat: -1.3, provinceName: "内罗毕", weight: 1.45),
                    HistoricalAnchor(lon: 103.8, lat: 1.3, provinceName: "新加坡", weight: 1.25),
                ],
                rulerName: "乔治六世", rulerTitle: "国王",
                rulerMilitary: 70, rulerAdmin: 82, rulerDiplo: 86, rulerCharisma: 90,
                rulerTraits: ["Brave", "Just", "Beloved"],
                headOfGovernment: "克莱门特·艾德礼", headOfGovernmentTitle: "首相"
            ),
            HistoricalNationSpec(
                id: "france", name: "法兰西第四共和国", shortName: "法", color: "#2E5FA8",
                culture: "french", religion: "catholic", polity: "Republic", style: "parliamentary",
                capitalLon: 2.3, capitalLat: 48.9, capitalName: "巴黎",
                anchors: [
                    HistoricalAnchor(lon: 5.4, lat: 43.3, provinceName: "马赛", weight: 1.1),
                    HistoricalAnchor(lon: 3.0, lat: 36.7, provinceName: "阿尔及尔", weight: 1.4),
                    HistoricalAnchor(lon: -17.4, lat: 14.7, provinceName: "达喀尔", weight: 1.75),
                    HistoricalAnchor(lon: 15.3, lat: -4.3, provinceName: "布拉柴维尔", weight: 1.55),
                    HistoricalAnchor(lon: 47.5, lat: -18.9, provinceName: "塔那那利佛", weight: 1.4),
                ],
                rulerName: "樊尚·奥里奥尔", rulerTitle: "总统",
                rulerMilitary: 76, rulerAdmin: 80, rulerDiplo: 84, rulerCharisma: 78,
                rulerTraits: ["Diplomatic", "Patient"],
                headOfGovernment: "乔治·比多", headOfGovernmentTitle: "总理"
            ),
            HistoricalNationSpec(
                id: "west_europe", name: "德意志联邦共和国", shortName: "西德", color: "#4A89C8",
                culture: "german", religion: "catholic", polity: "Federation", style: "federal",
                capitalLon: 7.1, capitalLat: 50.7, capitalName: "波恩",
                anchors: [
                    HistoricalAnchor(lon: 10.0, lat: 53.55, provinceName: "汉堡", weight: 1.05),
                    HistoricalAnchor(lon: 11.58, lat: 48.14, provinceName: "慕尼黑", weight: 1.05),
                    HistoricalAnchor(lon: 8.68, lat: 50.11, provinceName: "法兰克福", weight: 1.0),
                    HistoricalAnchor(lon: 6.96, lat: 50.94, provinceName: "科隆", weight: 0.95),
                ],
                rulerName: "康拉德·阿登纳", rulerTitle: "总理",
                rulerMilitary: 76, rulerAdmin: 90, rulerDiplo: 88, rulerCharisma: 84,
                rulerTraits: ["Administrator", "Financier", "Reformer"]
            ),
            HistoricalNationSpec(
                id: "warsaw_east", name: "波兰人民共和国", shortName: "波", color: "#A63A46",
                culture: "polish", religion: "catholic", polity: "Republic", style: "communist",
                capitalLon: 21.0, capitalLat: 52.2, capitalName: "华沙",
                anchors: [
                    HistoricalAnchor(lon: 19.94, lat: 50.06, provinceName: "克拉科夫", weight: 1.0),
                    HistoricalAnchor(lon: 18.65, lat: 54.35, provinceName: "格但斯克", weight: 0.98),
                    HistoricalAnchor(lon: 14.4, lat: 50.1, provinceName: "布拉格", weight: 0.95),
                ],
                rulerName: "博莱斯瓦夫·贝鲁特", rulerTitle: "总统",
                rulerMilitary: 76, rulerAdmin: 78, rulerDiplo: 74, rulerCharisma: 74,
                rulerTraits: ["IronFist", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "india", name: "印度共和国", shortName: "印", color: "#E08E26",
                culture: "indian", religion: "hinduism", polity: "Republic", style: "parliamentary",
                capitalLon: 77.2, capitalLat: 28.6, capitalName: "新德里",
                anchors: [
                    HistoricalAnchor(lon: 72.9, lat: 19.1, provinceName: "孟买", weight: 1.35),
                    HistoricalAnchor(lon: 88.4, lat: 22.6, provinceName: "加尔各答", weight: 1.35),
                    HistoricalAnchor(lon: 80.3, lat: 13.1, provinceName: "金奈", weight: 1.3),
                    HistoricalAnchor(lon: 77.59, lat: 12.97, provinceName: "班加罗尔", weight: 1.25),
                ],
                rulerName: "贾瓦哈拉尔·尼赫鲁", rulerTitle: "总理",
                rulerMilitary: 72, rulerAdmin: 84, rulerDiplo: 90, rulerCharisma: 86,
                rulerTraits: ["MasterDiplomat", "Scholar", "Visionary"],
                historicalPopScale: 1.30
            ),
            HistoricalNationSpec(
                id: "japan", name: "日本", shortName: "日", color: "#D46A7E",
                culture: "japanese", religion: "shinto", polity: "Kingdom", style: "constitutional",
                capitalLon: 139.7, capitalLat: 35.7, capitalName: "东京",
                anchors: [
                    HistoricalAnchor(lon: 135.5, lat: 34.7, provinceName: "大阪", weight: 1.05),
                    HistoricalAnchor(lon: 141.3, lat: 43.1, provinceName: "札幌", weight: 1.05),
                ],
                rulerName: "裕仁", rulerTitle: "天皇",
                rulerMilitary: 64, rulerAdmin: 78, rulerDiplo: 82, rulerCharisma: 84,
                rulerTraits: ["Patient", "Dovish", "Just"],
                headOfGovernment: "吉田茂", headOfGovernmentTitle: "内阁总理大臣"
            ),
            HistoricalNationSpec(
                id: "yugo_mideast", name: "南斯拉夫联邦", shortName: "南", color: "#3D9970",
                culture: "slavic", religion: "orthodox", polity: "Republic", style: "socialist",
                capitalLon: 20.5, capitalLat: 44.8, capitalName: "贝尔格莱德",
                anchors: [
                    HistoricalAnchor(lon: 16.0, lat: 45.8, provinceName: "萨格勒布", weight: 1.05),
                    HistoricalAnchor(lon: 18.4, lat: 43.9, provinceName: "萨拉热窝", weight: 1.0),
                    HistoricalAnchor(lon: 21.4, lat: 42.0, provinceName: "斯科普里", weight: 0.95),
                ],
                rulerName: "约瑟普·铁托", rulerTitle: "总理",
                rulerMilitary: 86, rulerAdmin: 82, rulerDiplo: 88, rulerCharisma: 88,
                rulerTraits: ["Charismatic", "BattleHardened", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "latam", name: "巴西合众国", shortName: "巴", color: "#27AE60",
                culture: "portuguese", religion: "catholic", polity: "Federation", style: "federal",
                capitalLon: -43.2, capitalLat: -22.9, capitalName: "里约热内卢",
                anchors: [
                    HistoricalAnchor(lon: -46.6, lat: -23.6, provinceName: "圣保罗", weight: 1.4),
                    HistoricalAnchor(lon: -38.5, lat: -13.0, provinceName: "萨尔瓦多", weight: 1.35),
                    HistoricalAnchor(lon: -60.0, lat: -3.1, provinceName: "马瑙斯", weight: 1.45),
                    HistoricalAnchor(lon: -74.1, lat: 4.6, provinceName: "波哥大", weight: 1.35),
                ],
                rulerName: "尤里科·加斯帕尔·杜特拉", rulerTitle: "总统",
                rulerMilitary: 74, rulerAdmin: 78, rulerDiplo: 78, rulerCharisma: 76,
                rulerTraits: ["Veteran", "Administrator", "Patient"]
            ),
            HistoricalNationSpec(
                id: "australia", name: "澳大利亚联邦", shortName: "澳", color: "#5B9BD5",
                culture: "english", religion: "protestant", polity: "Federation", style: "federal",
                capitalLon: 149.1, capitalLat: -35.3, capitalName: "堪培拉",
                anchors: [
                    HistoricalAnchor(lon: 151.2, lat: -33.9, provinceName: "悉尼", weight: 1.4),
                    HistoricalAnchor(lon: 145.0, lat: -37.8, provinceName: "墨尔本", weight: 1.4),
                    HistoricalAnchor(lon: 115.9, lat: -32.0, provinceName: "珀斯", weight: 1.7),
                    HistoricalAnchor(lon: 174.8, lat: -41.3, provinceName: "惠灵顿", weight: 1.55),
                ],
                rulerName: "罗伯特·孟席斯", rulerTitle: "总理",
                rulerMilitary: 74, rulerAdmin: 84, rulerDiplo: 84, rulerCharisma: 80,
                rulerTraits: ["NavalMastery", "Financier", "Diplomatic"]
            ),
            // v38.7.8 细化全球 16 个 1950 年主要主权国家（追加在索引 12..27，完整保留 0..11 既有索引与单测契约）
            HistoricalNationSpec(
                id: "canada", name: "加拿大", shortName: "加", color: "#D96B52",
                culture: "english", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: -75.7, capitalLat: 45.4, capitalName: "渥太华",
                anchors: [
                    HistoricalAnchor(lon: -79.4, lat: 43.7, provinceName: "多伦多", weight: 1.35),
                    HistoricalAnchor(lon: -73.6, lat: 45.5, provinceName: "蒙特利尔", weight: 1.35),
                    HistoricalAnchor(lon: -123.1, lat: 49.3, provinceName: "温哥华", weight: 1.55),
                ],
                rulerName: "路易·圣洛朗", rulerTitle: "总理",
                rulerMilitary: 72, rulerAdmin: 86, rulerDiplo: 88, rulerCharisma: 80,
                rulerTraits: ["Diplomatic", "Financier"]
            ),
            HistoricalNationSpec(
                id: "mexico", name: "墨西哥合众国", shortName: "墨", color: "#3A8D5E",
                culture: "spanish", religion: "catholic", polity: "Federation", style: "federal",
                capitalLon: -99.1, capitalLat: 19.4, capitalName: "墨西哥城",
                anchors: [
                    HistoricalAnchor(lon: -100.3, lat: 25.7, provinceName: "蒙特雷", weight: 1.3),
                    HistoricalAnchor(lon: -103.3, lat: 20.7, provinceName: "瓜达拉哈拉", weight: 1.25),
                ],
                rulerName: "米格尔·阿莱曼", rulerTitle: "总统",
                rulerMilitary: 68, rulerAdmin: 82, rulerDiplo: 80, rulerCharisma: 78,
                rulerTraits: ["Reformer", "Financier"]
            ),
            HistoricalNationSpec(
                id: "italy", name: "意大利共和国", shortName: "意", color: "#4E9A51",
                culture: "italian", religion: "catholic", polity: "Republic", style: "parliamentary",
                capitalLon: 12.5, capitalLat: 41.9, capitalName: "罗马",
                anchors: [
                    HistoricalAnchor(lon: 9.2, lat: 45.5, provinceName: "米兰", weight: 1.1),
                    HistoricalAnchor(lon: 14.3, lat: 40.8, provinceName: "那不勒斯", weight: 1.05),
                ],
                rulerName: "阿尔契德·加斯贝利", rulerTitle: "总理",
                rulerMilitary: 68, rulerAdmin: 86, rulerDiplo: 88, rulerCharisma: 80,
                rulerTraits: ["Diplomatic", "Reformer"]
            ),
            HistoricalNationSpec(
                id: "spain", name: "西班牙", shortName: "西", color: "#D4A024",
                culture: "spanish", religion: "catholic", polity: "Republic", style: "dictatorship",
                capitalLon: -3.7, capitalLat: 40.4, capitalName: "马德里",
                anchors: [
                    HistoricalAnchor(lon: 2.2, lat: 41.4, provinceName: "巴塞罗那", weight: 1.15),
                    HistoricalAnchor(lon: -6.0, lat: 37.4, provinceName: "塞维利亚", weight: 1.15),
                ],
                rulerName: "弗朗西斯科·佛朗哥", rulerTitle: "考迪罗",
                rulerMilitary: 78, rulerAdmin: 76, rulerDiplo: 76, rulerCharisma: 72,
                rulerTraits: ["IronFist", "Patient", "Veteran"]
            ),
            HistoricalNationSpec(
                id: "turkey", name: "土耳其共和国", shortName: "土", color: "#B84A39",
                culture: "turkic", religion: "islam", polity: "Republic", style: "parliamentary",
                capitalLon: 32.9, capitalLat: 39.9, capitalName: "安卡拉",
                anchors: [
                    HistoricalAnchor(lon: 29.0, lat: 41.0, provinceName: "伊斯坦布尔", weight: 1.25),
                    HistoricalAnchor(lon: 27.1, lat: 38.4, provinceName: "伊兹密尔", weight: 1.1),
                ],
                rulerName: "杰拉勒·拜亚尔", rulerTitle: "总统",
                rulerMilitary: 76, rulerAdmin: 82, rulerDiplo: 84, rulerCharisma: 78,
                rulerTraits: ["Administrator", "Diplomatic"],
                headOfGovernment: "阿德南·曼德列斯", headOfGovernmentTitle: "总理"
            ),
            HistoricalNationSpec(
                id: "egypt", name: "埃及王国", shortName: "埃", color: "#C8A44D",
                culture: "egyptian", religion: "islam", polity: "Kingdom", style: "constitutional",
                capitalLon: 31.2, capitalLat: 30.0, capitalName: "开罗",
                anchors: [
                    HistoricalAnchor(lon: 29.9, lat: 31.2, provinceName: "亚历山大", weight: 1.2),
                    HistoricalAnchor(lon: 32.5, lat: 15.6, provinceName: "喀土穆", weight: 1.35),
                ],
                rulerName: "法鲁克一世", rulerTitle: "国王",
                rulerMilitary: 62, rulerAdmin: 64, rulerDiplo: 72, rulerCharisma: 68,
                rulerTraits: ["Stubborn"]
            ),
            HistoricalNationSpec(
                id: "iran", name: "伊朗帝国", shortName: "伊", color: "#6A8F4E",
                culture: "persian", religion: "islam", polity: "Empire", style: "constitutional",
                capitalLon: 51.4, capitalLat: 35.7, capitalName: "德黑兰",
                anchors: [
                    HistoricalAnchor(lon: 51.7, lat: 32.7, provinceName: "伊斯法罕", weight: 1.25),
                    HistoricalAnchor(lon: 46.3, lat: 38.1, provinceName: "大不里士", weight: 1.15),
                ],
                rulerName: "穆罕默德-礼萨·巴列维", rulerTitle: "沙阿",
                rulerMilitary: 74, rulerAdmin: 78, rulerDiplo: 82, rulerCharisma: 76,
                rulerTraits: ["Reformer", "Ambitious"]
            ),
            HistoricalNationSpec(
                id: "saudi", name: "沙特阿拉伯王国", shortName: "沙", color: "#2D7A4F",
                culture: "arab", religion: "islam", polity: "Kingdom", style: "absolute",
                capitalLon: 46.7, capitalLat: 24.7, capitalName: "利雅得",
                anchors: [
                    HistoricalAnchor(lon: 39.2, lat: 21.5, provinceName: "吉达", weight: 1.25),
                    HistoricalAnchor(lon: 44.4, lat: 33.3, provinceName: "巴格达", weight: 1.25),
                ],
                rulerName: "伊本·沙特", rulerTitle: "国王",
                rulerMilitary: 82, rulerAdmin: 80, rulerDiplo: 84, rulerCharisma: 86,
                rulerTraits: ["Unifier", "Financier", "Patient"]
            ),
            HistoricalNationSpec(
                id: "pakistan", name: "巴基斯坦自治领", shortName: "巴基", color: "#228B5A",
                culture: "indian", religion: "islam", polity: "Republic", style: "parliamentary",
                capitalLon: 67.0, capitalLat: 24.9, capitalName: "卡拉奇",
                anchors: [
                    HistoricalAnchor(lon: 74.3, lat: 31.5, provinceName: "拉合尔", weight: 1.2),
                    HistoricalAnchor(lon: 90.4, lat: 23.8, provinceName: "达卡", weight: 1.1),
                ],
                rulerName: "利亚格特·阿里·汗", rulerTitle: "总理",
                rulerMilitary: 72, rulerAdmin: 80, rulerDiplo: 82, rulerCharisma: 80,
                rulerTraits: ["Administrator", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "indonesia", name: "印度尼西亚共和国", shortName: "印尼", color: "#C45B3B",
                culture: "indian", religion: "islam", polity: "Republic", style: "presidential",
                capitalLon: 106.8, capitalLat: -6.2, capitalName: "雅加达",
                anchors: [
                    HistoricalAnchor(lon: 112.7, lat: -7.3, provinceName: "泗水", weight: 1.2),
                    HistoricalAnchor(lon: 98.7, lat: 3.6, provinceName: "棉兰", weight: 1.25),
                ],
                rulerName: "苏加诺", rulerTitle: "总统",
                rulerMilitary: 74, rulerAdmin: 76, rulerDiplo: 86, rulerCharisma: 92,
                rulerTraits: ["Charismatic", "Visionary", "Unifier"]
            ),
            HistoricalNationSpec(
                id: "korea_north", name: "朝鲜民主主义人民共和国", shortName: "朝", color: "#C0392B",
                culture: "korean", religion: "confucian", polity: "Republic", style: "communist",
                capitalLon: 125.8, capitalLat: 39.0, capitalName: "平壤",
                anchors: [
                    HistoricalAnchor(lon: 127.5, lat: 39.9, provinceName: "咸兴", weight: 0.9),
                ],
                rulerName: "金日成", rulerTitle: "内阁首相",
                rulerMilitary: 82, rulerAdmin: 76, rulerDiplo: 76, rulerCharisma: 82,
                rulerTraits: ["IronFist", "Hawkish"]
            ),
            HistoricalNationSpec(
                id: "korea_south", name: "大韩民国", shortName: "韩", color: "#3B74B8",
                culture: "korean", religion: "confucian", polity: "Republic", style: "presidential",
                capitalLon: 127.0, capitalLat: 37.6, capitalName: "汉城",
                anchors: [
                    HistoricalAnchor(lon: 129.1, lat: 35.2, provinceName: "釜山", weight: 0.9),
                ],
                rulerName: "李承晚", rulerTitle: "总统",
                rulerMilitary: 68, rulerAdmin: 72, rulerDiplo: 80, rulerCharisma: 76,
                rulerTraits: ["Stubborn", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "vietnam", name: "越南民主共和国", shortName: "越", color: "#B83B28",
                culture: "vietnamese", religion: "confucian", polity: "Republic", style: "communist",
                capitalLon: 105.8, capitalLat: 21.0, capitalName: "河内",
                anchors: [
                    HistoricalAnchor(lon: 106.7, lat: 10.8, provinceName: "西贡", weight: 1.1),
                ],
                rulerName: "胡志明", rulerTitle: "国家主席",
                rulerMilitary: 86, rulerAdmin: 84, rulerDiplo: 88, rulerCharisma: 92,
                rulerTraits: ["Charismatic", "Strategist", "Patient"]
            ),
            HistoricalNationSpec(
                id: "argentina", name: "阿根廷共和国", shortName: "阿", color: "#5FA8D3",
                culture: "spanish", religion: "catholic", polity: "Federation", style: "presidential",
                capitalLon: -58.4, capitalLat: -34.6, capitalName: "布宜诺斯艾利斯",
                anchors: [
                    HistoricalAnchor(lon: -70.7, lat: -33.4, provinceName: "圣地亚哥", weight: 1.35),
                    HistoricalAnchor(lon: -77.0, lat: -12.0, provinceName: "利马", weight: 1.35),
                ],
                rulerName: "胡安·庇隆", rulerTitle: "总统",
                rulerMilitary: 76, rulerAdmin: 78, rulerDiplo: 78, rulerCharisma: 88,
                rulerTraits: ["Charismatic", "Reformer"]
            ),
            HistoricalNationSpec(
                id: "south_africa", name: "南非联邦", shortName: "南非", color: "#8C6D3F",
                culture: "english", religion: "protestant", polity: "Kingdom", style: "parliamentary",
                capitalLon: 28.2, capitalLat: -25.7, capitalName: "比勒陀利亚",
                anchors: [
                    HistoricalAnchor(lon: 18.4, lat: -33.9, provinceName: "开普敦", weight: 1.45),
                ],
                rulerName: "丹尼尔·马兰", rulerTitle: "总理",
                rulerMilitary: 72, rulerAdmin: 76, rulerDiplo: 66, rulerCharisma: 70,
                rulerTraits: ["Stubborn", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "east_germany", name: "德意志民主共和国", shortName: "东德", color: "#7B3A42",
                culture: "german", religion: "protestant", polity: "Republic", style: "communist",
                capitalLon: 13.4, capitalLat: 52.5, capitalName: "东柏林",
                anchors: [
                    HistoricalAnchor(lon: 12.4, lat: 51.3, provinceName: "莱比锡", weight: 0.92),
                    HistoricalAnchor(lon: 13.7, lat: 51.0, provinceName: "德累斯顿", weight: 0.90),
                ],
                rulerName: "威廉·皮克", rulerTitle: "总统",
                rulerMilitary: 72, rulerAdmin: 78, rulerDiplo: 72, rulerCharisma: 72,
                rulerTraits: ["Administrator", "Patient"],
                headOfGovernment: "奥托·格罗提渥", headOfGovernmentTitle: "总理"
            ),
        ],
        openingWars: [],
        openingAlliances: [
            HistoricalAllianceSpec(name: "北大西洋公约组织", memberIds: ["usa", "uk", "france", "canada", "italy"]),
            HistoricalAllianceSpec(name: "中苏友好同盟互助条约", memberIds: ["ussr", "prc"]),
        ],
        tags: ["冷战", "世界全图", "核威慑", "现代", "28国细化"],
        rebelMode: "historical",
        eraOverride: "modern"
    )

}
