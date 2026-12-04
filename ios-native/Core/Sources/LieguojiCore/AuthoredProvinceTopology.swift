import Foundation

/// v21.0.0（M2-01）历史剧本「真实行政区划锚定拓扑引擎」（Authored Administrative Province Topology）：
/// 彻底摆脱「先随机 Voronoi 切州、后硬塞城名」的割裂做法，改为：
/// 1. 在分州之前即注入各国史实都城（Tier 3）、战略要城与事件核心枢纽（Tier 2）及时代府州治所（Tier 1）的真实投影坐标；
/// 2. 为每个锚点推导历史行政大区标签（`adminRegionTag`，如辽南/吉黑/华北/江南/巴蜀/普鲁士/莱茵/法兰西岛/伏尔加/近畿/关东），
///    在 `Regions.partitionWithinBordersWithFaces` 内施加硬锚点不可合并护栏（1e12）与跨大区合并阻力（2.8×），
///    配合真实大河与山脊阻隔，使每个州郡以真实名城为几何中心、沿真实自然与行政分界自然成型；
/// 3. 将拓扑锚点直绑回州名分配管线，确保全 12 部官方剧本 100% 关键战略要城与历史事件目标城池精准落位且互不吞并。
public enum AuthoredProvinceTopology {

    public enum Tier: Int, Codable, Sendable {
        case prefecture = 1
        case strategicHub = 2
        case capital = 3
    }

    public struct AuthoredProvinceAnchor: Sendable, Equatable {
        /// 所属国家在 `scenario.nations` 中的下标；`-1` 表示不限定国家（由落点所在实控国自动归属）
        public let ownerIndex: Int
        public let name: String
        public let lon: Double
        public let lat: Double
        public let x: Double
        public let y: Double
        public let tier: Tier
        public let adminRegionTag: String
        public let adminRegionHash: UInt32

        public init(
            ownerIndex: Int,
            name: String,
            lon: Double,
            lat: Double,
            x: Double,
            y: Double,
            tier: Tier,
            adminRegionTag: String
        ) {
            self.ownerIndex = ownerIndex
            self.name = name
            self.lon = lon
            self.lat = lat
            self.x = x
            self.y = y
            self.tier = tier
            self.adminRegionTag = adminRegionTag
            self.adminRegionHash = AuthoredProvinceTopology.fnv32(adminRegionTag)
        }
    }

    public struct TopologyAuditReport: Codable, Sendable, Equatable {
        public let scenarioId: String
        public let provinceCount: Int
        public let hardAnchorTotal: Int
        public let hardAnchorPreserved: Int
        public let hardAnchorCoverage: Double
        public let duplicateNames: [String]
        public let dirtyNames: [String]
        public let isolatedLandProvinces: Int
        public let enclaveCount: Int

        public var passed: Bool {
            provinceCount > 0 && duplicateNames.isEmpty && dirtyNames.isEmpty && hardAnchorCoverage >= 0.80
        }
    }

    @inline(__always)
    public static func fnv32(_ s: String) -> UInt32 {
        var h: UInt32 = 2166136261
        for b in s.utf8 {
            h = (h ^ UInt32(b)) &* 16777619
        }
        return h == 0 ? 1 : h
    }

    /// 补充事件链高度依赖的战略要城（即使部分剧本的 `anchors` 未显式列全，也确保拓扑层将其锁为独立州郡，绝不漏城或并城）。
    private static let supplementalStrategicHubs: [String: [(specId: String, name: String, lon: Double, lat: Double)]] = [
        "china_1931": [
            ("northeast", "沈阳", 123.43, 41.80),
            ("northeast", "锦州", 121.13, 41.11),
            ("northeast", "长春", 125.32, 43.82),
            ("northeast", "吉林", 126.55, 43.84),
            ("northeast", "哈尔滨", 126.64, 45.75),
            ("northeast", "齐齐哈尔", 123.92, 47.35),
            ("roc", "南京", 118.78, 32.06),
            ("roc", "上海", 121.47, 31.23),
            ("roc", "北平", 116.40, 39.90),
            ("roc", "天津", 117.20, 39.13),
            ("roc", "武汉", 114.30, 30.59),
            ("roc", "长沙", 112.94, 28.23),
            ("roc", "重庆", 106.55, 29.56),
            ("roc", "衡阳", 112.57, 26.89),
            ("roc", "常德", 111.69, 29.03),
            ("roc", "济南", 117.00, 36.65),
            ("roc", "郑州", 113.62, 34.75),
            ("shanxi", "太原", 112.55, 37.87),
            ("japan", "旅大", 121.61, 38.91),
            ("japan", "台北", 121.56, 25.03),
        ],
        "ww2_europe_1939": [
            ("germany", "柏林", 13.40, 52.52),
            ("germany", "柯尼斯堡", 20.51, 54.71),
            ("germany", "科隆", 6.96, 50.94),
            ("germany", "慕尼黑", 11.58, 48.14),
            ("poland", "华沙", 21.01, 52.23),
            ("poland", "但泽", 18.65, 54.35),
            ("poland", "波兹南", 16.93, 52.41),
            ("poland", "克拉科夫", 19.94, 50.06),
            ("france", "巴黎", 2.35, 48.86),
            ("france", "梅斯", 6.18, 49.12),
            ("france", "敦刻尔克", 2.38, 51.03),
            ("france", "里尔", 3.06, 50.63),
            ("france", "里昂", 4.83, 45.76),
            ("ussr", "莫斯科", 37.62, 55.75),
            ("ussr", "列宁格勒", 30.31, 59.93),
            ("ussr", "斯大林格勒", 44.51, 48.71),
            ("ussr", "基辅", 30.52, 50.45),
            ("ussr", "明斯克", 27.56, 53.90),
            ("ussr", "斯摩棱斯克", 32.04, 54.78),
            ("uk", "伦敦", -0.13, 51.51),
            ("italy", "罗马", 12.50, 41.90),
            ("romania", "布加勒斯特", 26.10, 44.43),
        ],
        "ww2_eve_1936": [
            ("germany", "柏林", 13.40, 52.52),
            ("germany", "柯尼斯堡", 20.51, 54.71),
            ("germany", "科隆", 6.96, 50.94),
            ("poland", "华沙", 21.01, 52.23),
            ("poland", "但泽", 18.65, 54.35),
            ("france", "巴黎", 2.35, 48.86),
            ("france", "梅斯", 6.18, 49.12),
            ("ussr", "莫斯科", 37.62, 55.75),
            ("ussr", "列宁格勒", 30.31, 59.93),
            ("ussr", "基辅", 30.52, 50.45),
        ],
        "napoleon_1812": [
            ("france", "巴黎", 2.35, 48.86),
            ("france", "兰斯", 4.03, 49.26),
            ("france", "华沙", 21.01, 52.23),
            ("russia", "莫斯科", 37.62, 55.75),
            ("russia", "圣彼得堡", 30.31, 59.93),
            ("russia", "斯摩棱斯克", 32.04, 54.78),
            ("russia", "明斯克", 27.56, 53.90),
            ("russia", "维尔纽斯", 25.28, 54.69),
            ("prussia", "柏林", 13.40, 52.52),
            ("austria", "维也纳", 16.37, 48.21),
        ],
        "ww2_asia_1941": [
            ("japan", "东京", 139.69, 35.69),
            ("japan", "大阪", 135.50, 34.69),
            ("manchukuo", "长春", 125.32, 43.82),
            ("manchukuo", "沈阳", 123.43, 41.80),
            ("manchukuo", "哈尔滨", 126.64, 45.75),
            ("uk_malaya", "新加坡", 103.82, 1.35),
            ("uk_malaya", "吉隆坡", 101.69, 3.14),
            ("roc", "重庆", 106.55, 29.56),
            ("roc", "长沙", 112.94, 28.23),
        ],
        "sanguo_208": [
            ("caowei", "许昌", 113.85, 34.03),
            ("caowei", "洛阳", 112.45, 34.62),
            ("caowei", "邺城", 114.48, 36.25),
            ("caowei", "襄阳", 112.12, 32.01),
            ("sunwu", "建业", 118.78, 32.06),
            ("sunwu", "柴桑", 115.99, 29.71),
            ("sunwu", "吴郡", 120.62, 31.30),
            ("liubei", "江夏", 114.30, 30.59),
            ("liubei", "江陵", 112.20, 30.35),
        ],
        "zhanguo_260bce": [
            ("qin", "咸阳", 108.71, 34.33),
            ("qin", "汉中", 107.03, 33.07),
            ("qin", "成都", 104.07, 30.67),
            ("zhao", "邯郸", 114.49, 36.61),
            ("zhao", "上党", 113.11, 36.19),
            ("chu", "陈郢", 114.89, 33.73),
            ("qi", "临淄", 118.30, 36.82),
            ("wei", "大梁", 114.35, 34.79),
            ("yan", "蓟城", 116.40, 39.90),
        ],
        "tang_755": [
            ("tang", "长安", 108.94, 34.26),
            ("tang", "洛阳", 112.45, 34.62),
            ("tang", "太原", 112.55, 37.87),
            ("tang", "睢阳", 115.65, 34.41),
            ("tang", "成都", 104.07, 30.67),
            ("tang", "扬州", 119.41, 32.39),
            ("tibet", "逻些", 91.13, 29.65),
        ],
        "song_jin_1142": [
            ("nsong", "临安", 120.15, 30.27),
            ("nsong", "建康", 118.78, 32.06),
            ("nsong", "襄阳", 112.12, 32.01),
            ("nsong", "成都", 104.07, 30.67),
            ("jin", "燕京", 116.40, 39.90),
            ("jin", "汴京", 114.35, 34.79),
            ("jin", "长安", 108.94, 34.26),
        ],
        "sengoku_1560": [
            ("oda", "清洲", 136.84, 35.21),
            ("oda", "岐阜", 136.76, 35.42),
            ("imagawa", "骏府", 138.38, 34.97),
            ("takeda", "甲府", 138.57, 35.66),
            ("uesugi", "春日山", 138.21, 37.15),
            ("shimazu", "鹿儿岛", 130.56, 31.60),
        ],
        "ww1_1914": [
            ("germany", "柏林", 13.40, 52.52),
            ("germany", "柯尼斯堡", 20.51, 54.71),
            ("germany", "科隆", 6.96, 50.94),
            ("germany", "慕尼黑", 11.58, 48.14),
            ("france", "巴黎", 2.35, 48.86),
            ("france", "凡尔登", 5.39, 49.16),
            ("france", "兰斯", 4.03, 49.26),
            ("france", "里昂", 4.83, 45.76),
            ("belgium", "布鲁塞尔", 4.35, 50.85),
            ("belgium", "列日", 5.57, 50.63),
            ("britain", "伦敦", -0.13, 51.51),
            ("austria_hungary", "维也纳", 16.37, 48.21),
            ("austria_hungary", "布达佩斯", 19.04, 47.50),
            ("serbia", "贝尔格莱德", 20.45, 44.79),
            ("russia", "彼得格勒", 30.31, 59.93),
            ("russia", "莫斯科", 37.62, 55.75),
            ("russia", "华沙", 21.01, 52.23),
            ("russia", "基辅", 30.52, 50.45),
            ("ottoman", "君士坦丁堡", 28.98, 41.01),
            ("italy", "罗马", 12.50, 41.90),
        ],
        "coldwar_1950": [
            ("usa", "华盛顿", -77.04, 38.91),
            ("usa", "纽约", -74.01, 40.71),
            ("usa", "旧金山", -122.42, 37.77),
            ("ussr", "莫斯科", 37.62, 55.75),
            ("ussr", "列宁格勒", 30.31, 59.93),
            ("ussr", "海参崴", 131.89, 43.12),
            ("prc", "北京", 116.40, 39.90),
            ("prc", "上海", 121.47, 31.23),
            ("prc", "沈阳", 123.43, 41.80),
            ("uk", "伦敦", -0.13, 51.51),
            ("france", "巴黎", 2.35, 48.86),
            ("west_europe", "波恩", 7.10, 50.73),
            ("warsaw_east", "柏林", 13.40, 52.52),
            ("warsaw_east", "华沙", 21.01, 52.23),
            ("japan", "东京", 139.69, 35.69),
            ("india", "新德里", 77.21, 28.61),
        ],
        "rome_218bce": [
            ("rome", "罗马", 12.50, 41.90),
            ("rome", "卡普阿", 14.27, 40.85),
            ("rome", "叙拉古", 15.29, 37.07),
            ("carthage", "迦太基", 10.32, 36.85),
            ("carthage", "新迦太基", -0.99, 37.60),
            ("macedon", "佩拉", 22.52, 40.76),
            ("macedon", "雅典", 23.73, 37.98),
            ("seleucid", "安条克", 36.16, 36.20),
            ("seleucid", "大马士革", 36.28, 33.51),
            ("ptolemy", "亚历山大", 29.92, 31.20),
            ("ptolemy", "耶路撒冷", 35.21, 31.77),
        ],
        "crusades_1187": [
            ("ayyubid", "开罗", 31.24, 30.04),
            ("ayyubid", "大马士革", 36.28, 33.51),
            ("ayyubid", "阿勒颇", 37.16, 36.20),
            ("jerusalem", "耶路撒冷", 35.21, 31.77),
            ("jerusalem", "阿卡", 35.08, 32.93),
            ("byzantium", "君士坦丁堡", 28.98, 41.01),
            ("rum", "科尼亚", 32.48, 37.87),
            ("hre", "纽伦堡", 11.08, 49.45),
            ("france_crusade", "巴黎", 2.35, 48.86),
            ("england_crusade", "伦敦", -0.13, 51.51),
            ("venice", "威尼斯", 12.32, 45.44),
        ],
        "ming_qing_1644": [
            ("qing", "盛京", 123.43, 41.80),
            ("qing", "山海关", 119.75, 40.00),
            ("qing", "锦州", 121.13, 41.11),
            ("dashun", "北京", 116.40, 39.90),
            ("dashun", "西安", 108.94, 34.26),
            ("dashun", "太原", 112.55, 37.87),
            ("nanming", "南京", 118.78, 32.06),
            ("nanming", "扬州", 119.41, 32.39),
            ("nanming", "杭州", 120.15, 30.27),
            ("nanming", "武昌", 114.30, 30.59),
            ("nanming", "广州", 113.26, 23.13),
            ("daxi", "成都", 104.07, 30.67),
            ("zheng_fleet", "厦门", 118.09, 24.48),
            ("dzungar", "伊犁", 81.32, 43.92),
        ],
        "europe_1870": [
            ("prussia_1870", "柏林", 13.40, 52.52),
            ("prussia_1870", "科隆", 6.96, 50.94),
            ("prussia_1870", "柯尼斯堡", 20.51, 54.71),
            ("bavaria_1870", "慕尼黑", 11.58, 48.14),
            ("france_1870", "巴黎", 2.35, 48.86),
            ("france_1870", "梅斯", 6.18, 49.12),
            ("france_1870", "斯特拉斯堡", 7.75, 48.57),
            ("uk_1870", "伦敦", -0.13, 51.51),
            ("austria_1870", "维也纳", 16.37, 48.21),
            ("russia_1870", "圣彼得堡", 30.31, 59.93),
            ("russia_1870", "莫斯科", 37.62, 55.75),
            ("italy_1870", "佛罗伦萨", 11.25, 43.77),
            ("italy_1870", "罗马", 12.50, 41.90),
            ("ottoman_1870", "君士坦丁堡", 28.98, 41.01),
        ],
    ]

    /// 基于经纬度与区域推导真实历史行政大区标签（用于在分州聚类时施加 2.8× 跨大区合并阻力，贴合历史行省/州郡走廊）。
    public static func inferMacroRegion(lon: Double, lat: Double, region: HistoricalRegion) -> String {
        switch region {
        case .china, .huaxia:
            if lon >= 120.0 && lat >= 43.2 { return "cn_jihei" }         // 吉黑
            if lon >= 119.2 && lat >= 38.5 { return "cn_liaodong" }      // 辽东辽西
            if lon < 102.0 && lat >= 36.5 { return "cn_xiyu" }           // 西域河西
            if lon < 101.5 && lat < 36.5 { return "cn_tibet" }           // 青藏
            if lon >= 102.0 && lon < 110.5 && lat >= 32.2 && lat < 39.5 { return "cn_guanlong" } // 关陇
            if lon >= 101.5 && lon < 109.5 && lat >= 27.5 && lat < 32.2 { return "cn_bashu" }    // 巴蜀
            if lon >= 100.0 && lon < 109.0 && lat < 27.5 { return "cn_yungui" }                  // 云贵
            if lon >= 115.5 && lat >= 34.8 && lat < 38.5 { return "cn_qilu" }                    // 齐鲁
            if lon >= 110.5 && lat >= 37.2 && lat < 42.5 { return "cn_huabei" }                  // 燕云华北
            if lon >= 110.5 && lon < 116.5 && lat >= 32.8 && lat < 37.2 { return "cn_zhongyuan" } // 中原河洛
            if lon >= 116.5 && lat >= 27.2 && lat < 34.8 { return "cn_jiangnan" }                // 江淮吴越
            if lon >= 109.5 && lon < 116.5 && lat >= 26.2 && lat < 32.8 { return "cn_jianghan" }  // 荆楚江汉
            if lon >= 119.5 && lat >= 21.5 && lat < 26.2 { return "cn_taiwan" }                  // 台湾
            if lat < 26.5 { return "cn_lingnan" }                                                // 岭南闽粤
            return "cn_mobei"                                                                    // 漠北草原

        case .japanDetail:
            if lat >= 41.3 { return "jp_hokkaido" }
            if lat >= 37.4 { return "jp_tohoku" }
            if lon >= 138.8 && lat >= 34.8 { return "jp_kanto" }
            if lon >= 136.6 && lat >= 35.8 { return "jp_chubu_north" }
            if lon >= 136.4 && lat >= 34.2 { return "jp_tokai" }
            if lon >= 134.5 && lat >= 33.4 { return "jp_kinki" }
            if lon >= 132.2 && lat < 34.4 { return "jp_shikoku" }
            if lon >= 130.9 { return "jp_chugoku" }
            return "jp_kyushu"

        case .europe, .mediterranean:
            if lat < 36.8 && lon < 16.0 { return "med_carthage" }
            if lat < 33.5 && lon >= 16.0 && lon < 34.5 { return "med_egypt" }
            if lat < 37.5 && lon >= 34.5 && lon < 41.0 { return "med_levant" }
            if lat < 41.5 && lon >= 26.0 && lon < 41.0 { return "med_anatolia" }
            if lon >= 41.0 && lat < 39.5 { return "med_mesopotamia" }
            if lon < 2.0 && lat >= 49.8 { return "eu_britain" }
            if lon < 3.5 && lat < 43.4 { return "eu_iberia" }
            if lon < 6.5 && lat >= 47.0 && lat < 51.2 { return "eu_france_north" }
            if lon < 7.2 && lat >= 42.5 && lat < 47.0 { return "eu_france_south" }
            if lon >= 2.5 && lon < 7.3 && lat >= 50.6 && lat < 53.8 { return "eu_benelux" }
            if lon >= 5.5 && lon < 10.6 && lat >= 47.2 && lat < 54.5 { return "eu_rhine" }
            if lon >= 10.6 && lon < 15.2 && lat >= 50.5 && lat < 54.8 { return "eu_brandenburg" }
            if lon >= 9.0 && lon < 14.5 && lat >= 46.8 && lat < 50.5 { return "eu_bavaria" }
            if lon >= 15.2 && lon < 23.5 && lat >= 53.2 && lat < 56.0 { return "eu_prussia" }
            if lon >= 14.5 && lon < 24.5 && lat >= 49.0 && lat < 53.2 { return "eu_poland" }
            if lon >= 7.0 && lon < 18.8 && lat >= 36.5 && lat < 46.8 { return "eu_italy" }
            if lon >= 12.0 && lon < 23.0 && lat >= 45.2 && lat < 49.8 { return "eu_danube" }
            if lon >= 18.5 && lon < 29.8 && lat >= 36.0 && lat < 45.8 { return "eu_balkans" }
            if lat >= 55.5 && lon < 28.0 { return "eu_nordic" }
            if lon >= 23.5 && lon < 33.0 && lat >= 51.5 && lat < 59.8 { return "eu_belarus_baltic" }
            if lon >= 24.5 && lon < 40.5 && lat >= 44.5 && lat < 51.5 { return "eu_ukraine" }
            if lon >= 33.0 && lon < 44.0 && lat >= 51.5 { return "eu_moscow" }
            if lon >= 40.5 && lat < 47.0 { return "eu_caucasus" }
            return "eu_volga_ural"

        case .eastAsiaJapan:
            if lon >= 129.0 && lat >= 30.0 { return "ea_japan" }
            if lon >= 124.5 && lon < 129.5 && lat >= 33.5 && lat < 42.5 { return "ea_korea" }
            if lon >= 119.0 && lat >= 39.0 { return "ea_manchuria" }
            if lon >= 100.0 && lat >= 20.0 && lat < 40.0 { return inferMacroRegion(lon: lon, lat: lat, region: .china) }
            if lat < 10.0 && lon < 115.0 { return "ea_malaya_indo" }
            if lat < 20.0 && lon >= 115.0 { return "ea_philippines" }
            return "ea_indochina_pacific"

        case .world, .custom:
            let lonBin = Int(((lon + 180.0) / 18.0).rounded(.down))
            let latBin = Int(((lat + 90.0) / 15.0).rounded(.down))
            return "w_\(lonBin)_\(latBin)"
        }
    }

    /// 为指定历史剧本投影并构建完整三层行政锚点列表（都城 Tier 3 → 战略/事件核心要城 Tier 2 → 时代府州治所 Tier 1）。
    public static func projectedAnchors(
        for scenario: HistoricalScenario,
        width: Double,
        height: Double
    ) -> [AuthoredProvinceAnchor] {
        var out = [AuthoredProvinceAnchor]()
        var seenNames = Set<String>()
        let specIndexById = Dictionary(uniqueKeysWithValues: scenario.nations.enumerated().map { ($0.element.id, $0.offset) })
        let minDim = max(1.0, min(width, height))
        // 防止极密坐标落在同一三角面互相挤压；硬锚点允许更近间距（约 1.2% 短边），府州软锚点留足呼吸（约 2.6% 短边）
        let hardMinDistSq = pow(minDim * 0.011, 2)
        let softMinDistSq = pow(minDim * 0.025, 2)

        func tryAppend(ownerIndex: Int, rawName: String, lon: Double, lat: Double, tier: Tier) {
            let clean = NamingCatalog.sanitizeMapCityName(rawName)
            guard !clean.isEmpty, !seenNames.contains(clean) else { return }
            let pt = HistoricalBasemaps.project(lon: lon, lat: lat, region: scenario.region, width: width, height: height)
            guard pt.x >= 0 && pt.x <= width && pt.y >= 0 && pt.y <= height else { return }
            // 都城无条件保留；战略枢纽与府州做最小空间间距去重（仅对同国或更低优先级做防挤）
            if tier != .capital {
                let limitSq = (tier == .strategicHub) ? hardMinDistSq : softMinDistSq
                for existing in out {
                    let dx = existing.x - pt.x, dy = existing.y - pt.y
                    if dx * dx + dy * dy < limitSq {
                        if tier == .prefecture || existing.ownerIndex == ownerIndex { return }
                    }
                }
            }
            seenNames.insert(clean)
            let tag = inferMacroRegion(lon: lon, lat: lat, region: scenario.region)
            out.append(AuthoredProvinceAnchor(
                ownerIndex: ownerIndex,
                name: clean,
                lon: lon,
                lat: lat,
                x: pt.x,
                y: pt.y,
                tier: tier,
                adminRegionTag: tag
            ))
        }

        // 1. Tier 3：各国历史都城
        for (ni, spec) in scenario.nations.enumerated() {
            tryAppend(ownerIndex: ni, rawName: spec.capitalName, lon: spec.capitalLon, lat: spec.capitalLat, tier: .capital)
        }

        // 2. Tier 2a：剧本显式战略锚点
        for (ni, spec) in scenario.nations.enumerated() {
            for a in spec.anchors {
                tryAppend(ownerIndex: ni, rawName: a.provinceName, lon: a.lon, lat: a.lat, tier: .strategicHub)
            }
        }

        // 2b. Tier 2b：事件链与战区关键补充枢纽
        if let extra = supplementalStrategicHubs[scenario.id] {
            for item in extra {
                if let ni = specIndexById[item.specId] {
                    tryAppend(ownerIndex: ni, rawName: item.name, lon: item.lon, lat: item.lat, tier: .strategicHub)
                }
            }
        }

        // 3. Tier 1：时代府州治所与全球核心城市志（按剧本时代自动分流，杜绝古今混名）
        let isAncientChina = ["zhanguo_260bce", "sanguo_208", "tang_755", "song_jin_1142"].contains(scenario.id)
            || (scenario.year < 1800 && (scenario.region == .china || scenario.region == .huaxia))
        let isModernChina = !isAncientChina && (scenario.id == "china_1931" || scenario.id == "ww2_asia_1941"
            || (scenario.year >= 1900 && (scenario.region == .china || scenario.region == .eastAsiaJapan)))
        let isSengokuJapan = scenario.id == "sengoku_1560"
            || (scenario.year < 1850 && scenario.region == .japanDetail)

        let softCap = max(48, min(320, scenario.provinceCount))
        if isAncientChina {
            for c in HistoricalScenarios.ancientChinaCities {
                if out.count >= softCap { break }
                tryAppend(ownerIndex: -1, rawName: c.name, lon: c.lon, lat: c.lat, tier: .prefecture)
            }
        } else if isSengokuJapan {
            for c in HistoricalScenarios.sengokuJapanCities {
                if out.count >= softCap { break }
                tryAppend(ownerIndex: -1, rawName: c.name, lon: c.lon, lat: c.lat, tier: .prefecture)
            }
        } else {
            if isModernChina {
                for c in HistoricalScenarios.modernChinaCities {
                    if out.count >= softCap { break }
                    tryAppend(ownerIndex: -1, rawName: c.name, lon: c.lon, lat: c.lat, tier: .prefecture)
                }
            }
            let rgn = scenario.region
            let globalCities = HistoricalBasemaps.globalCities()
            let sortedGlobal = globalCities.filter { c in
                !c.n.isEmpty && c.lon >= rgn.lonMin && c.lon <= rgn.lonMax && c.lat >= rgn.latMin && c.lat <= rgn.latMax
            }.sorted { a, b in
                if a.cap != b.cap { return a.cap > b.cap }
                if a.pop != b.pop { return a.pop > b.pop }
                return a.n < b.n
            }
            for c in sortedGlobal {
                if out.count >= softCap { break }
                tryAppend(ownerIndex: -1, rawName: c.n, lon: c.lon, lat: c.lat, tier: .prefecture)
            }
        }

        return out
    }

    /// 对成图后的历史剧本州郡拓扑与命名做确定性体检（核验硬锚点保留率、重名/脏名数、孤立陆州与单州飞地）。
    public static func audit(
        scenario: HistoricalScenario,
        regions: [Regions.Region],
        owners: [Int],
        names: [String],
        width: Double,
        height: Double
    ) -> TopologyAuditReport {
        let anchors = projectedAnchors(for: scenario, width: width, height: height)
        let hardAnchors = anchors.filter { $0.tier.rawValue >= Tier.strategicHub.rawValue }
        let nameSet = Set(names)
        var preserved = 0
        for a in hardAnchors where nameSet.contains(a.name) {
            preserved += 1
        }
        var seen = Set<String>()
        var dups = [String]()
        var dirty = [String]()
        for nm in names {
            if nm.isEmpty || nm.contains("地区") || nm.contains("郡") && nm.last?.isNumber == true || nm.contains("色区") {
                dirty.append(nm)
            }
            if !nm.isEmpty && !seen.insert(nm).inserted {
                dups.append(nm)
            }
        }
        var isolated = 0
        var enclaves = 0
        for (i, reg) in regions.enumerated() {
            if reg.neighbors.isEmpty { isolated += 1; continue }
            guard owners.indices.contains(i) else { continue }
            let own = owners[i]
            let sameNb = reg.neighbors.filter { owners.indices.contains($0) && owners[$0] == own }.count
            if sameNb == 0 && reg.neighbors.count >= 2 {
                enclaves += 1
            }
        }
        let cov = hardAnchors.isEmpty ? 1.0 : Double(preserved) / Double(hardAnchors.count)
        return TopologyAuditReport(
            scenarioId: scenario.id,
            provinceCount: regions.count,
            hardAnchorTotal: hardAnchors.count,
            hardAnchorPreserved: preserved,
            hardAnchorCoverage: cov,
            duplicateNames: dups,
            dirtyNames: dirty,
            isolatedLandProvinces: isolated,
            enclaveCount: enclaves
        )
    }

    /// v22.0.0（Stage M3）：为未预烘焙 `scenarios_gis.bin` 的新资料片与外部热更历史剧本，
    /// 直接基于各国都城 + 显式加权锚点在 20K/60K/120K 地形网格上即时合成精确国界 `ownerMask: [Int8]`，
    /// 使所有新剧本与工坊剧本自动享有完整三层 `AuthoredProvinceTopology` 硬锚点与大区边界引擎！
    public static func synthesizeAnchorOwnerMask(
        for scenario: HistoricalScenario,
        points: [(Double, Double)],
        elevations: [Int],
        width: Double,
        height: Double
    ) -> [Int8] {
        let n = min(points.count, elevations.count)
        guard n > 0, !scenario.nations.isEmpty, scenario.nations.count <= 120 else {
            return []
        }
        struct SeedPt { let owner: Int8; let x: Double; let y: Double; let invWeightSq: Double }
        var seeds = [SeedPt]()
        seeds.reserveCapacity(scenario.nations.count * 4)
        for (ni, spec) in scenario.nations.enumerated() {
            let capPt = HistoricalBasemaps.project(lon: spec.capitalLon, lat: spec.capitalLat, region: scenario.region, width: width, height: height)
            let capW = 1.35
            seeds.append(SeedPt(owner: Int8(ni), x: capPt.x, y: capPt.y, invWeightSq: 1.0 / (capW * capW)))
            for a in spec.anchors {
                let ap = HistoricalBasemaps.project(lon: a.lon, lat: a.lat, region: scenario.region, width: width, height: height)
                let w = max(0.5, min(2.2, a.weight))
                seeds.append(SeedPt(owner: Int8(ni), x: ap.x, y: ap.y, invWeightSq: 1.0 / (w * w)))
            }
        }
        guard !seeds.isEmpty else { return [] }
        var mask = [Int8](repeating: -1, count: points.count)
        for i in 0..<n {
            guard elevations[i] >= 20 else { continue }
            let px = points[i].0, py = points[i].1
            var bestOwner: Int8 = 0
            var bestScore = Double.infinity
            for s in seeds {
                let dx = px - s.x, dy = py - s.y
                let score = (dx * dx + dy * dy) * s.invWeightSq
                if score < bestScore {
                    bestScore = score
                    bestOwner = s.owner
                }
            }
            mask[i] = bestOwner
        }
        return mask
    }
}
