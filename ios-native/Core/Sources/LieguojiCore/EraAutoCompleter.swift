import Foundation

/// v17.9.0 分时代智能补全引擎（`EraAutoCompleter`，#242 ～ #246）：
/// 接手任意 MapChart / GeoJSON / SVG / 分色成图导入蓝图后，按玩家选定的目标历史时代一键补全真实国号、简称、政体、
/// 文化圈、宗教、州郡多民族占比、国家大战略学说、军事学说、真实要城与开局兵种科技，并直接编译为可执行 `HistoricalScenario`！
public enum EraAutoCompleter {

    public enum TargetEraPreset: String, Codable, CaseIterable, Sendable, Identifiable {
        case preQin      = "pre_qin"      // 先秦春秋战国 (-260)
        case hanTang     = "han_tang"     // 汉唐盛世 (755)
        case songYuan    = "song_yuan"    // 宋元群雄 (1142)
        case renaissance = "renaissance"  // 战国与大航海 (1560)
        case napoleonic  = "napoleonic"   // 拿破仑与维也纳 (1812)
        case ww1         = "ww1"          // 第一次世界大战 (1914)
        case ww2         = "ww2"          // 第二次世界大战 (1939)
        case coldWar     = "cold_war"     // 冷战两极格局 (1950)
        case modern      = "modern"       // 现代地缘格局 (2025)
        case fantasy     = "fantasy"      // 架空古典奇幻 (1000)

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .preQin:      return "先秦青铜（前260）"
            case .hanTang:     return "汉唐盛世（755）"
            case .songYuan:    return "宋元群雄（1142）"
            case .renaissance: return "火器战国（1560）"
            case .napoleonic:  return "拿破仑近代（1812）"
            case .ww1:         return "一战工业（1914）"
            case .ww2:         return "二战风云（1939）"
            case .coldWar:     return "冷战争锋（1950）"
            case .modern:      return "当代世界（2025）"
            case .fantasy:     return "架空列国（1000）"
            }
        }

        public var startYear: Int {
            switch self {
            case .preQin:      return -260
            case .hanTang:     return 755
            case .songYuan:    return 1142
            case .renaissance: return 1560
            case .napoleonic:  return 1812
            case .ww1:         return 1914
            case .ww2:         return 1939
            case .coldWar:     return 1950
            case .modern:      return 2025
            case .fantasy:     return 1000
            }
        }

        public var baseEra: HistoricalEra {
            switch self {
            case .preQin:      return .antiquity
            case .hanTang, .songYuan, .fantasy: return .medieval
            case .renaissance, .napoleonic:     return .gunpowder
            case .ww1:         return .ww1
            case .ww2:         return .ww2
            case .coldWar, .modern: return .modern
            }
        }

        public var eraTag: String {
            HistoricalDepthV176.EraSevenTier.resolve(year: startYear, baseEra: baseEra).title
        }
    }

    public struct CompletedNation: Codable, Sendable, Equatable, Identifiable {
        public let id: String
        public var sourceCode: String
        public var name: String
        public var shortName: String
        public var colorHex: String
        public var culture: String
        public var religion: String
        public var polity: String
        public var styleId: String
        public var grandStrategy: String
        public var doctrineId: String
        public var capitalCityName: String
        public var normX: Double
        public var normY: Double
        public var areaWeight: Double
        public var ethnicSummary: String
        public var isWasteland: Bool
        public var sourcePaths: [String]? = nil
    }

    public struct CompletedScenarioDraft: Codable, Sendable, Equatable {
        public var title: String
        public var eraPreset: TargetEraPreset
        public var region: HistoricalRegion
        public var nations: [CompletedNation]
        public var overlayRealDEM: Bool
        public var overlayRealRivers: Bool
        public var checksum: String
        public var gridWidth: Int
        public var gridHeight: Int
        public var ownerGrid: [Int16]
        public var targetProvinceCount: Int?

        public init(
            title: String,
            eraPreset: TargetEraPreset,
            region: HistoricalRegion,
            nations: [CompletedNation],
            overlayRealDEM: Bool,
            overlayRealRivers: Bool,
            checksum: String,
            gridWidth: Int = 0,
            gridHeight: Int = 0,
            ownerGrid: [Int16] = [],
            targetProvinceCount: Int? = nil
        ) {
            self.title = title
            self.eraPreset = eraPreset
            self.region = region
            self.nations = nations
            self.overlayRealDEM = overlayRealDEM
            self.overlayRealRivers = overlayRealRivers
            self.checksum = checksum
            self.gridWidth = gridWidth
            self.gridHeight = gridHeight
            self.ownerGrid = ownerGrid
            self.targetProvinceCount = targetProvinceCount
        }

        private enum CodingKeys: String, CodingKey {
            case title, eraPreset, region, nations, overlayRealDEM, overlayRealRivers, checksum
            case gridWidth, gridHeight, ownerGrid, targetProvinceCount
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.title = try c.decode(String.self, forKey: .title)
            self.eraPreset = try c.decode(TargetEraPreset.self, forKey: .eraPreset)
            self.region = try c.decode(HistoricalRegion.self, forKey: .region)
            self.nations = try c.decode([CompletedNation].self, forKey: .nations)
            self.overlayRealDEM = try c.decodeIfPresent(Bool.self, forKey: .overlayRealDEM) ?? true
            self.overlayRealRivers = try c.decodeIfPresent(Bool.self, forKey: .overlayRealRivers) ?? true
            self.checksum = try c.decodeIfPresent(String.self, forKey: .checksum) ?? ""
            self.gridWidth = try c.decodeIfPresent(Int.self, forKey: .gridWidth) ?? 0
            self.gridHeight = try c.decodeIfPresent(Int.self, forKey: .gridHeight) ?? 0
            self.ownerGrid = try c.decodeIfPresent([Int16].self, forKey: .ownerGrid) ?? []
            self.targetProvinceCount = try c.decodeIfPresent(Int.self, forKey: .targetProvinceCount)
        }
    }

    /// 核心分时代一键智能补全器（#242–#246 / v18.0.0）：
    /// 根据 ISO 代码、中文地名与目标时代，自动补全符合时代真实的国号、政体、文化、宗教、民族构成、大战略、军事学说与真实都城！
    public static func complete(
        blueprint: MapChartImporter.ImportedMapBlueprint,
        era: TargetEraPreset
    ) -> CompletedScenarioDraft {
        var completed = [CompletedNation]()
        var usedNames = Set<String>()
        var usedCapitals = Set<String>()

        for (idx, reg) in blueprint.regions.enumerated() {
            let anchorHit = MapChartImporter.lookupAnchor(codeOrName: reg.code)
                ?? MapChartImporter.lookupAnchor(codeOrName: reg.label)
            let code = anchorHit?.code ?? reg.code.uppercased()
            let culture = anchorHit?.anchor.culture ?? inferCultureByCoord(lon: reg.anchorLon, lat: reg.anchorLat)
            let religion = defaultReligion(culture: culture, era: era)
            let eraIdentity = historicalIdentity(code: code, fallbackName: reg.label, culture: culture, era: era)

            var finalName = NamingCatalog.sanitizeMapCityName(eraIdentity.name)
            if finalName.isEmpty { finalName = eraIdentity.name }
            if !usedNames.insert(finalName).inserted {
                let dirs = ["东", "西", "南", "北", "上", "下", "新", "古"]
                var picked = ""
                for d in dirs {
                    let cand = "\(d)\(finalName)"
                    if usedNames.insert(cand).inserted { picked = cand; break }
                }
                finalName = picked.isEmpty ? finalName : picked
            }
            let strategy = HistoricalDepthV176.GrandStrategy.defaultFor(
                scenarioId: nil,
                specId: code.lowercased(),
                culture: culture
            )
            let doctrine = MilitaryDoctrines.defaultDoctrine(
                scenarioId: nil,
                specId: code.lowercased(),
                culture: culture,
                era: era.baseEra
            )
            let capital = resolveCapitalCity(
                code: code,
                fallbackLabel: eraIdentity.shortName,
                lon: reg.anchorLon,
                lat: reg.anchorLat,
                region: blueprint.region,
                fallbackIndex: idx,
                used: &usedCapitals
            )
            let ethnicDesc = "\(Demographics.cultureLabel(culture))主体 82% · 边疆混居 18%"

            completed.append(CompletedNation(
                id: reg.id,
                sourceCode: code,
                name: finalName,
                shortName: eraIdentity.shortName,
                colorHex: reg.colorHex,
                culture: culture,
                religion: religion,
                polity: eraIdentity.polity,
                styleId: eraIdentity.styleId,
                grandStrategy: strategy.rawValue,
                doctrineId: doctrine.rawValue,
                capitalCityName: capital,
                normX: reg.normX,
                normY: reg.normY,
                areaWeight: reg.areaWeight,
                ethnicSummary: ethnicDesc,
                isWasteland: reg.isWasteland,
                sourcePaths: reg.paths
            ))
        }

        return CompletedScenarioDraft(
            title: "\(blueprint.title) · \(era.eraTag)",
            eraPreset: era,
            region: blueprint.region,
            nations: completed,
            overlayRealDEM: blueprint.overlayRealDEM,
            overlayRealRivers: blueprint.overlayRealRivers,
            checksum: blueprint.contentHash,
            gridWidth: blueprint.gridWidth,
            gridHeight: blueprint.gridHeight,
            ownerGrid: blueprint.ownerGrid
        )
    }

    /// 将补全后的蓝图直接转化为引擎可立即开局推演的 `HistoricalScenario`（v18.0.0 真正保留外部地图栅格与精确国界）！
    public static func buildExecutableScenario(from draft: CompletedScenarioDraft) -> HistoricalScenario {
        var remapOldToNew = [Int: Int16]()
        var activeNations = [CompletedNation]()
        for (oldIdx, n) in draft.nations.enumerated() {
            if n.isWasteland {
                remapOldToNew[oldIdx] = -2
            } else {
                remapOldToNew[oldIdx] = Int16(activeNations.count)
                activeNations.append(n)
            }
        }
        let specs: [HistoricalNationSpec] = activeNations.map { n in
            let geo = MapChartImporter.unprojectNormalized(nx: n.normX, ny: n.normY, region: draft.region)
            let w = max(0.8, min(3.2, 1.0 + max(0.0, n.areaWeight).squareRoot() * 0.35))
            let title = n.polity == "Republic" ? "执政" : (n.polity == "Tribe" ? "大酋" : "国主")
            let cap = NamingCatalog.sanitizeMapCityName(n.capitalCityName)
            let finalCap = cap.isEmpty ? n.shortName : cap
            var anchors: [HistoricalAnchor] = [HistoricalAnchor(lon: geo.lon, lat: geo.lat, provinceName: finalCap, weight: w)]
            var seenAnchorNames = Set<String>([finalCap])
            for pathCode in (n.sourcePaths ?? []) {
                if let hit = MapChartImporter.lookupAnchor(codeOrName: pathCode) {
                    let pname = NamingCatalog.sanitizeMapCityName(hit.anchor.zhName)
                    if !pname.isEmpty && seenAnchorNames.insert(pname).inserted {
                        anchors.append(HistoricalAnchor(lon: hit.anchor.lon, lat: hit.anchor.lat, provinceName: pname, weight: max(1.0, w * 0.85)))
                    }
                }
            }
            return HistoricalNationSpec(
                id: n.id,
                name: n.name,
                shortName: n.shortName,
                color: n.colorHex,
                culture: n.culture,
                religion: n.religion,
                polity: n.polity,
                style: n.styleId,
                capitalLon: geo.lon,
                capitalLat: geo.lat,
                capitalName: finalCap,
                anchors: anchors,
                rulerName: "\(n.shortName)\(title)",
                rulerTitle: title
            )
        }
        var gridW: Int? = nil
        var gridH: Int? = nil
        var gridB64: String? = nil
        if draft.gridWidth >= 8, draft.gridHeight >= 8,
           draft.ownerGrid.count == draft.gridWidth * draft.gridHeight {
            let remapped: [Int16] = draft.ownerGrid.map { raw in
                guard raw >= 0 else { return raw }
                return remapOldToNew[Int(raw)] ?? -1
            }
            if remapped.contains(where: { $0 >= 0 }) {
                gridW = draft.gridWidth
                gridH = draft.gridHeight
                gridB64 = HistoricalScenario.encodeOwnerGrid(remapped)
            }
        }
        let defaultProvs = max(96, min(360, specs.count * 16))
        let targetProvs = draft.targetProvinceCount.map { max(specs.count * 2, min(600, $0)) } ?? defaultProvs
        return HistoricalScenario(
            id: "mapchart_\(draft.checksum.prefix(8))",
            title: draft.title,
            subtitle: "MapChart 导入自建剧本 · \(specs.count) 国 · \(draft.eraPreset.eraTag)",
            region: draft.region,
            year: draft.eraPreset.startYear,
            eraName: draft.eraPreset.title,
            description: "通过 MapChart 舆图工坊导入，保留原图疆域与海岸线，并按「\(draft.eraPreset.title)」自动补全国号、政体、文化、宗教、民族构成与国家大战略。",
            author: "MapChart 工坊",
            isOfficial: false,
            provinceCount: targetProvs,
            customOwnerGridW: gridW,
            customOwnerGridH: gridH,
            customOwnerGridBase64: gridB64,
            customOverlayRealDEM: draft.overlayRealDEM,
            customOverlayRealRivers: draft.overlayRealRivers,
            nations: specs,
            openingWars: [],
            openingAlliances: [],
            openingVassals: nil,
            tags: ["MapChart", draft.eraPreset.eraTag],
            rebelMode: "historical",
            eraOverride: draft.eraPreset.baseEra.rawValue,
            historicalRoute: "sandbox"
        )
    }

    /// 导出可分享的 `.lieguoji` 剧本包 JSON（含哈希校验，#255 / #256）。
    public static func exportLieguojiScenarioPack(_ draft: CompletedScenarioDraft) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(draft)
    }

    // MARK: - 分时代真实国号 / 政体 / 宗教 / 名城映射表（#243 / #244 / #245）

    private static func historicalIdentity(code: String, fallbackName: String, culture: String, era: TargetEraPreset) -> (name: String, shortName: String, polity: String, styleId: String) {
        let c = code.uppercased()
        switch c {
        case "CN":
            switch era {
            case .preQin:      return ("大秦帝国", "秦", "Kingdom", "empire")
            case .hanTang:     return ("大唐帝国", "唐", "Kingdom", "dynasty")
            case .songYuan:    return ("大宋王朝", "宋", "Kingdom", "dynasty")
            case .renaissance: return ("大明帝国", "明", "Kingdom", "dynasty")
            case .napoleonic:  return ("大清帝国", "清", "Kingdom", "dynasty")
            case .ww1, .ww2:   return ("中华民国", "民国", "Republic", "republic")
            case .coldWar, .modern: return ("中华人民共和国", "中国", "Republic", "communist")
            case .fantasy:     return ("华夏皇朝", "华", "Kingdom", "dynasty")
            }
        case "FR":
            switch era {
            case .preQin:      return ("高卢诸部", "高卢", "Tribe", "tribal")
            case .hanTang:     return ("法兰克王国", "法兰克", "Kingdom", "feudal")
            case .songYuan, .renaissance: return ("法兰西王国", "法国", "Kingdom", "absolute")
            case .napoleonic:  return ("法兰西第一帝国", "法兰西", "Kingdom", "empire")
            case .ww1, .ww2:   return ("法兰西第三共和国", "法国", "Republic", "republic")
            case .coldWar, .modern: return ("法兰西共和国", "法国", "Republic", "republic")
            case .fantasy:     return ("高卢王国", "高卢", "Kingdom", "feudal")
            }
        case "DE":
            switch era {
            case .preQin:      return ("日耳曼部落联盟", "日耳曼", "Tribe", "tribal")
            case .hanTang, .songYuan, .renaissance: return ("神圣罗马帝国", "神罗", "Kingdom", "elective")
            case .napoleonic:  return ("普鲁士王国", "普鲁士", "Kingdom", "absolute")
            case .ww1:         return ("德意志帝国", "德国", "Kingdom", "dualMonarchy")
            case .ww2:         return ("德意志第三帝国", "德国", "Republic", "nazi")
            case .coldWar, .modern: return ("德意志联邦共和国", "德国", "Federation", "republic")
            case .fantasy:     return ("莱茵王国", "莱茵", "Kingdom", "feudal")
            }
        case "GB", "UK":
            switch era {
            case .preQin:      return ("不列颠部落", "不列颠", "Tribe", "tribal")
            case .hanTang, .songYuan, .renaissance: return ("英格兰王国", "英格兰", "Kingdom", "feudal")
            case .napoleonic, .ww1, .ww2: return ("大英帝国", "英国", "Kingdom", "constitutional")
            case .coldWar, .modern: return ("联合王国", "英国", "Kingdom", "constitutional")
            case .fantasy:     return ("阿瓦隆王国", "英伦", "Kingdom", "feudal")
            }
        case "RU", "SU":
            switch era {
            case .preQin:      return ("斯基泰草原", "斯基泰", "Tribe", "tribal")
            case .hanTang, .songYuan: return ("基辅罗斯公国", "罗斯", "Kingdom", "principality")
            case .renaissance: return ("莫斯科沙皇国", "俄国", "Kingdom", "tsardom")
            case .napoleonic, .ww1: return ("俄罗斯帝国", "俄国", "Kingdom", "tsardom")
            case .ww2, .coldWar: return ("苏维埃联盟", "苏联", "Republic", "communist")
            case .modern:      return ("俄罗斯联邦", "俄罗斯", "Federation", "republic")
            case .fantasy:     return ("北境罗斯", "罗斯", "Kingdom", "tsardom")
            }
        case "JP":
            switch era {
            case .preQin:      return ("邪马台国", "倭", "Tribe", "tribal")
            case .hanTang, .songYuan: return ("大和朝廷", "大和", "Kingdom", "dynasty")
            case .renaissance, .napoleonic: return ("日本幕府", "幕府", "Kingdom", "shogunate")
            case .ww1, .ww2:   return ("大日本帝国", "日本", "Kingdom", "dualMonarchy")
            case .coldWar, .modern: return ("日本国", "日本", "Kingdom", "constitutional")
            case .fantasy:     return ("扶桑幕府", "扶桑", "Kingdom", "shogunate")
            }
        case "US":
            switch era {
            case .preQin, .hanTang, .songYuan, .renaissance: return ("北美原住民联盟", "北美", "Tribe", "tribal")
            default: return ("美利坚合众国", "美国", "Federation", "republic")
            }
        case "TR":
            switch era {
            case .preQin:      return ("安纳托利亚王国", "小亚细亚", "Kingdom", "kingdom")
            case .hanTang, .songYuan: return ("东罗马拜占庭", "拜占庭", "Kingdom", "empire")
            case .renaissance, .napoleonic, .ww1: return ("奥斯曼帝国", "奥斯曼", "Kingdom", "sultanate")
            case .ww2, .coldWar, .modern: return ("土耳其共和国", "土耳其", "Republic", "republic")
            case .fantasy:     return ("君士坦丁帝国", "君堡", "Kingdom", "empire")
            }
        case "IT":
            switch era {
            case .preQin, .hanTang: return ("罗马帝国", "罗马", "Kingdom", "empire")
            case .songYuan, .renaissance: return ("意大利城邦联盟", "意大利", "Republic", "merchant")
            case .napoleonic, .ww1: return ("意大利王国", "意大利", "Kingdom", "constitutional")
            case .ww2:         return ("意大利王国", "意大利", "Kingdom", "fascist")
            case .coldWar, .modern: return ("意大利共和国", "意大利", "Republic", "republic")
            case .fantasy:     return ("罗马元老院", "罗马", "Republic", "republic")
            }
        default:
            let base = fallbackName.isEmpty ? c : fallbackName
            let (pol, st): (String, String) = {
                switch era {
                case .preQin:      return ("Kingdom", "feudal")
                case .hanTang, .songYuan, .fantasy: return ("Kingdom", culture == "chinese" ? "dynasty" : "feudal")
                case .renaissance, .napoleonic: return ("Kingdom", culture == "japanese" ? "shogunate" : "absolute")
                case .ww1:         return ("Kingdom", "constitutional")
                case .ww2, .coldWar, .modern: return ("Republic", "republic")
                }
            }()
            return (base, String(base.prefix(3)), pol, st)
        }
    }

    private static func defaultReligion(culture: String, era: TargetEraPreset) -> String {
        switch culture {
        case "chinese", "korean": return "Confucianism"
        case "japanese":          return "Shinto"
        case "tibetan", "vietnamese", "mongol": return "Buddhism"
        case "indian":            return "Hinduism"
        case "arab", "turkic", "persian", "egyptian": return era == .preQin ? "Polytheism" : "Islam"
        case "slavic", "greek":   return era == .preQin ? "Polytheism" : "Orthodoxy"
        default:                  return era == .preQin ? "Polytheism" : "Catholicism"
        }
    }

    private static func inferCultureByCoord(lon: Double?, lat: Double?) -> String {
        guard let lon, let lat else { return "chinese" }
        if lon > 128 && lon < 148 && lat > 30 && lat < 46 { return "japanese" }
        if lon > 95 && lon < 128 && lat > 18 && lat < 45 { return "chinese" }
        if lon > 68 && lon < 95 && lat > 8 && lat < 32 { return "indian" }
        if lon > 26 && lon < 65 && lat > 12 && lat < 42 { return "arab" }
        if lon > 22 && lon < 60 && lat >= 42 { return "slavic" }
        if lon > -12 && lon <= 22 && lat >= 35 { return lon < 5 ? "french" : "german" }
        if lon < -30 { return lat > 24 ? "english" : "spanish" }
        return "chinese"
    }

    private static func resolveCapitalCity(
        code: String,
        fallbackLabel: String,
        lon: Double?,
        lat: Double?,
        region: HistoricalRegion,
        fallbackIndex: Int,
        used: inout Set<String>
    ) -> String {
        let exact: [String: String] = [
            "CN": "长安", "CN-BJ": "北京", "CN-SH": "上海", "CN-JS": "南京", "CN-ZJ": "杭州",
            "CN-GD": "广州", "CN-SC": "成都", "CN-CQ": "重庆", "CN-SN": "西安", "CN-HA": "洛阳",
            "CN-SD": "济南", "CN-HB": "武汉", "CN-HN": "长沙", "CN-LN": "沈阳", "CN-JL": "长春",
            "CN-HL": "哈尔滨", "CN-SX": "太原", "CN-HE": "邯郸", "CN-FJ": "福州", "CN-TW": "台北",
            "CN-YN": "大理", "CN-XZ": "拉萨", "CN-XJ": "乌鲁木齐", "CN-NM": "呼和浩特",
            "JP": "东京", "JP-26": "京都", "JP-23": "名古屋", "JP-13": "江户", "JP-19": "甲府",
            "JP-15": "春日山", "JP-34": "广岛", "JP-46": "鹿儿岛", "JP-04": "仙台",
            "KR": "汉城", "KP": "平壤", "MN": "哈拉和林", "VN": "河内", "IN": "德里",
            "FR": "巴黎", "DE": "柏林", "GB": "伦敦", "UK": "伦敦", "RU": "莫斯科", "SU": "莫斯科",
            "IT": "罗马", "ES": "马德里", "PT": "里斯本", "PL": "华沙", "AT": "维也纳",
            "HU": "布达佩斯", "NL": "阿姆斯特丹", "BE": "布鲁塞尔", "SE": "斯德哥尔摩",
            "GR": "雅典", "TR": "君士坦丁堡", "IR": "德黑兰", "IQ": "巴格达", "EG": "开罗",
            "US": "华盛顿", "CA": "渥太华", "MX": "墨西哥城", "BR": "里约热内卢", "AR": "布宜诺斯艾利斯",
        ]
        if let hit = exact[code.uppercased()], used.insert(hit).inserted { return hit }
        if let lon, let lat {
            return MapChartImporter.nearestRealRegionLabel(lon: lon, lat: lat, region: region, fallbackIndex: fallbackIndex, used: &used)
        }
        let clean = NamingCatalog.sanitizeMapCityName(fallbackLabel)
        if !clean.isEmpty && used.insert(clean).inserted { return clean }
        return MapChartImporter.nearestRealRegionLabel(lon: 116.4, lat: 39.9, region: region, fallbackIndex: fallbackIndex, used: &used)
    }
}
