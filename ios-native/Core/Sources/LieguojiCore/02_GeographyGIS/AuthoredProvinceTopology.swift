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
            ("northeast", "锦州", 121.10, 41.10),
            ("northeast", "长春", 125.30, 43.90),
            ("northeast", "吉林", 126.55, 43.84),
            ("northeast", "哈尔滨", 126.60, 45.80),
            ("northeast", "齐齐哈尔", 123.90, 47.30),
            ("northeast", "佳木斯", 130.36, 46.80),
            ("northeast", "牡丹江", 129.63, 44.55),
            ("northeast", "海拉尔", 119.76, 49.21),
            ("northeast", "黑河", 127.53, 50.24),
            ("northeast", "承德", 117.90, 41.00),
            ("northeast", "北平", 116.40, 39.90),
            ("northeast", "天津", 117.20, 39.10),
            ("roc", "南京", 118.78, 32.06),
            ("roc", "上海", 121.47, 31.23),
            ("roc", "武汉", 114.30, 30.59),
            ("roc", "长沙", 112.94, 28.23),
            ("sichuan", "重庆", 106.55, 29.56),
            ("roc", "衡阳", 112.57, 26.89),
            ("roc", "常德", 111.69, 29.03),
            ("roc", "济南", 117.00, 36.65),
            ("roc", "郑州", 113.62, 34.75),
            ("shanxi", "太原", 112.55, 37.87),
            ("japan", "东京", 139.69, 35.69),
            ("japan", "大阪", 135.50, 34.69),
            ("japan", "福冈", 130.40, 33.59),
            ("japan", "京城", 127.00, 37.60),
            ("japan", "大连", 121.60, 38.90),
            ("japan", "台北", 121.50, 25.00),
        ],
        "ww2_europe_1939": [
            ("germany", "柏林", 13.40, 52.52),
            ("germany", "柯尼斯堡", 20.51, 54.71),
            ("germany", "科隆", 6.96, 50.94),
            ("germany", "法兰克福", 8.68, 50.11),
            ("germany", "慕尼黑", 11.58, 48.14),
            ("poland", "华沙", 21.01, 52.23),
            ("poland", "但泽", 18.65, 54.35),
            ("poland", "波兹南", 16.93, 52.41),
            ("poland", "克拉科夫", 19.94, 50.06),
            ("france", "巴黎", 2.35, 48.86),
            ("france", "梅斯", 6.18, 49.12),
            ("france", "斯特拉斯堡", 7.75, 48.57),
            ("france", "南锡", 6.18, 48.69),
            ("france", "色当", 4.94, 49.70),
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
            ("romania", "布加勒斯特", 26.10, 44.85),
        ],
        "ww2_eve_1936": [
            ("germany", "柏林", 13.40, 52.52),
            ("germany", "柯尼斯堡", 20.51, 54.71),
            ("germany", "科隆", 6.96, 50.94),
            ("germany", "法兰克福", 8.68, 50.11),
            ("poland", "华沙", 21.01, 52.23),
            ("poland", "但泽", 18.65, 54.35),
            ("france", "巴黎", 2.35, 48.86),
            ("france", "梅斯", 6.18, 49.12),
            ("france", "斯特拉斯堡", 7.75, 48.57),
            ("france", "色当", 4.94, 49.70),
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
            ("japan", "福冈", 130.40, 33.59),
            ("manchukuo", "长春", 125.30, 43.90),
            ("manchukuo", "奉天", 123.43, 41.80),
            ("manchukuo", "哈尔滨", 126.64, 45.75),
            ("manchukuo", "齐齐哈尔", 123.92, 47.35),
            ("manchukuo", "大连", 121.61, 38.91),
            ("manchukuo", "锦州", 121.13, 41.11),
            ("manchukuo", "牡丹江", 129.63, 44.55),
            ("manchukuo", "佳木斯", 130.36, 46.80),
            ("manchukuo", "海拉尔", 119.76, 49.21),
            ("manchukuo", "黑河", 127.50, 50.14),
            ("manchukuo", "承德", 117.96, 40.95),
            ("uk_malaya", "新加坡", 103.82, 1.35),
            ("uk_malaya", "吉隆坡", 101.69, 3.14),
            ("roc", "重庆", 106.55, 29.56),
            ("roc", "长沙", 112.94, 28.23),
        ],
        "sanguo_208": [
            ("caowei", "许昌", 113.80, 34.00),
            ("caowei", "洛阳", 112.40, 34.60),
            ("caowei", "邺城", 114.50, 36.30),
            ("caowei", "襄阳", 112.10, 32.00),
            ("sunwu", "建业", 118.80, 32.10),
            ("sunwu", "柴桑", 116.00, 29.70),
            ("sunwu", "吴县", 120.62, 31.30),
            ("sunwu", "江夏", 114.80, 30.40),
            ("liubei", "夏口", 114.28, 30.56),
            ("liubei", "公安", 112.23, 30.06),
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
            ("oda", "清洲", 136.85, 35.21),
            ("saito", "稻叶山", 136.78, 35.43),
            ("imagawa", "骏府", 138.38, 34.98),
            ("takeda", "甲府", 138.57, 35.66),
            ("uesugi", "春日山", 138.20, 37.14),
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
            ("ottoman", "君士坦丁堡", 28.90, 41.00),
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
            if lon >= 129.6 && lat >= 30.0 && lat <= 45.8 { return "jp_home" } // 日本列岛本土
            if lon >= 124.4 && lon < 129.6 && lat >= 33.8 && lat < 40.2 { return "kr_peninsula" } // 朝鲜半岛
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

    /// v34.0.0 阶段 D2：玩家开局可选的州郡细分粒度档位（标准 / 精细 / 钢铁雄心级）。
    public enum ProvinceGranularity: String, Codable, CaseIterable, Identifiable, Sendable {
        case standard
        case fine
        case ultraFine

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .standard: return "标准州郡"
            case .fine: return "精细州郡"
            case .ultraFine: return "极细州郡"
            }
        }

        public var shortTitle: String {
            switch self {
            case .standard: return "标准"
            case .fine: return "精细"
            case .ultraFine: return "极细"
            }
        }

        public var subtitle: String {
            switch self {
            case .standard: return "轻快流畅 · 适合百年长局"
            case .fine: return "均衡默认 · 兼顾战线与速度"
            case .ultraFine: return "高密要隘 · 深度战线微操"
            }
        }

        public var densityScale: Double {
            switch self {
            case .standard: return 0.78
            case .fine: return 1.0
            case .ultraFine: return 1.42
            }
        }
    }

    /// v24.0.0/v34.0.0 HoI4/AoH3 级自适应州郡密度计算：
    /// 不再强行写死州数，而是结合「实际可玩陆地网格数 × 历史战区地理密度 × 网格档位（20K/60K/120K）× 玩家自选粒度（标准/精细/钢铁雄心级）× 硬锚点规模」动态决定细粒度州郡数。
    public static func adaptiveProvinceTarget(
        for scenario: HistoricalScenario,
        playableLandCells: Int,
        meshPoints: Int,
        granularity: ProvinceGranularity = .fine
    ) -> Int {
        let hardAnchorCount = scenario.nations.count + scenario.nations.reduce(0) { $0 + $1.anchors.count }
            + (supplementalStrategicHubs[scenario.id]?.count ?? 0)
        // v39.0.1：提高 20K 离线底图的城郡细粒度（约 15–18 格/州），配合 LGA1 真实城郡边界让主要城市独立成州；60K/120K 保持流畅且严守 700MB 内存红线
        let baseCellsPerProv: Double
        switch scenario.region {
        case .japanDetail, .huaxia:
            baseCellsPerProv = meshPoints > 80_000 ? 50.0 : (meshPoints > 25_000 ? 32.0 : 15.5)
        case .europe, .china, .mediterranean, .eastAsiaJapan:
            baseCellsPerProv = meshPoints > 80_000 ? 56.0 : (meshPoints > 25_000 ? 36.0 : 17.0)
        case .world, .custom:
            baseCellsPerProv = meshPoints > 80_000 ? 62.0 : (meshPoints > 25_000 ? 40.0 : 18.5)
        }
        let scale = granularity.densityScale
        let cellsPerProv = max(7.0, baseCellsPerProv / scale)
        let naturalFromLand = Int((Double(max(120, playableLandCells)) / cellsPerProv).rounded())
        let authoredFloor = max(scenario.nations.count * 2, max(scenario.provinceCount, hardAnchorCount + scenario.nations.count * 2))
        let tierScale: Double = meshPoints > 80_000 ? 2.2 : (meshPoints > 25_000 ? 1.6 : 1.08)
        let authoredScaled = Int((Double(authoredFloor) * tierScale * scale).rounded())
        let meshCap: Int
        if granularity == .ultraFine {
            meshCap = meshPoints > 80_000 ? 2400 : (meshPoints > 25_000 ? 1550 : 680)
        } else {
            meshCap = meshPoints > 80_000 ? 1850 : (meshPoints > 25_000 ? 1200 : 560)
        }
        let minCellsPerProv = (granularity == .ultraFine) ? 6 : 8
        // 取自然地理细分数与剧本基线的较高值，并严格限制在当前网格的健康几何上限内（每州 >= 6–8 格）
        let healthyCeiling = min(meshCap, max(scenario.nations.count * 3, playableLandCells / minCellsPerProv))
        return max(scenario.nations.count * 2, min(healthyCeiling, max(naturalFromLand, authoredScaled)))
    }

    /// 为指定历史剧本投影并构建完整三层行政锚点列表（都城 Tier 3 → 战略/事件核心要城 Tier 2 → 时代府州治所 Tier 1）。
    public static func projectedAnchors(
        for scenario: HistoricalScenario,
        width: Double,
        height: Double,
        targetProvinceCount: Int? = nil
    ) -> [AuthoredProvinceAnchor] {
        var out = [AuthoredProvinceAnchor]()
        var seenNames = Set<String>()
        let specIndexById = Dictionary(scenario.nations.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        let minDim = max(1.0, min(width, height))
        let effTarget = max(scenario.provinceCount, targetProvinceCount ?? scenario.provinceCount)
        // v24.0.0：按目标州密度动态收紧最小锚点间距，支撑文明时代/钢铁雄心级密布城邦与要隘，不再硬截断于 320 州！
        let hardMinDistSq = pow(minDim * (effTarget >= 340 ? 0.0085 : 0.011), 2)
        let softMinDistSq = pow(minDim * (effTarget >= 420 ? 0.014 : (effTarget >= 280 ? 0.018 : 0.022)), 2)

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

        // 2c. v38.0.6：融合离线 LGG2 二进制 GIS 包中预编译的真实战略锚点（古中国/日本战国仅接收显式绑定国家的锚点，杜绝现代/域外城市混入古剧本）
        let gisAnchors = HistoricalBasemaps.scenarioAnchors(id: scenario.id)
        for ga in gisAnchors {
            let ownerIdx = (ga.nationIndex >= 0 && Int(ga.nationIndex) < scenario.nations.count) ? Int(ga.nationIndex) : -1
            if ownerIdx < 0 && (isAncientChina || isSengokuJapan) { continue }
            let mappedTier: Tier
            switch ga.role {
            case .capital: mappedTier = .capital
            case .hub, .port, .chokepoint: mappedTier = .strategicHub
            }
            tryAppend(ownerIndex: ownerIdx, rawName: ga.name, lon: ga.lon, lat: ga.lat, tier: mappedTier)
        }

        // v24.0.0：解除旧版 320 硬封顶，按动态目标州数自动释放全部匹配时代府州治所与全球名城锚点！
        let softCap = max(96, min(3200, effTarget))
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
                !c.n.isEmpty && c.lon >= rgn.playWest && c.lon <= rgn.playEast && c.lat >= rgn.playSouth && c.lat <= rgn.playNorth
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
        let anchors = projectedAnchors(for: scenario, width: width, height: height, targetProvinceCount: regions.count)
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

    /// v24.0.0 地貌/山川/大河/海峡测地线多源 Dijkstra 真实历史国界合成引擎：
    /// 彻底取代旧版欧氏直线 Voronoi，沿真实网格邻接图按「高山岭脊 3.1× / 丘陵 1.3× / 真实大河 1.55× / 跨海 8.0× 强阻隔」扩散，
    /// 并对超出战区历史可达半径的边疆与无锚点远岛自动划为不可通行无人之地（-2），杜绝跨海乱切与古代政权吞并西伯利亚/海外群岛！
    public static func synthesizeAnchorOwnerMask(
        for scenario: HistoricalScenario,
        document doc: TerrainDocument,
        elevations: [Int]
    ) -> [Int8] {
        let points = doc.points
        let neighbors = doc.neighbors
        let n = min(points.count, min(elevations.count, neighbors.count))
        guard n > 0, !scenario.nations.isEmpty, scenario.nations.count <= 120 else {
            return []
        }
        let width = doc.width, height = doc.height
        let minDim = max(1.0, min(width, height))

        // 1. 预投影本战区真实大河线段，为跨河边施加自然水系边界阻力（莱茵/多瑙/长江/黄河/淮河/第聂伯等）
        struct RiverSeg { let x1: Double, y1: Double, x2: Double, y2: Double, minX: Double, maxX: Double, minY: Double, maxY: Double }
        var riverSegs = [RiverSeg]()
        if scenario.region != .custom {
            let rgn = scenario.region
            let lonMin = rgn.playWest - 2.0, lonMax = rgn.playEast + 2.0
            let latMin = rgn.playSouth - 2.0, latMax = rgn.playNorth + 2.0
            for rv in HistoricalGeography.realRivers where rv.points.count >= 2 && rv.tier >= 2 {
                guard rv.points.contains(where: { $0.lon >= lonMin && $0.lon <= lonMax && $0.lat >= latMin && $0.lat <= latMax }) else { continue }
                let pts = rv.points.map { HistoricalBasemaps.project(lon: $0.lon, lat: $0.lat, region: rgn, width: width, height: height) }
                for k in 0..<(pts.count - 1) {
                    let a = pts[k], b = pts[k + 1]
                    riverSegs.append(RiverSeg(
                        x1: a.x, y1: a.y, x2: b.x, y2: b.y,
                        minX: min(a.x, b.x) - 6.0, maxX: max(a.x, b.x) + 6.0,
                        minY: min(a.y, b.y) - 6.0, maxY: max(a.y, b.y) + 6.0
                    ))
                }
            }
        }
        let riverGrid: UniformGrid2D? = riverSegs.isEmpty ? nil : UniformGrid2D(
            boxes: riverSegs.map { ($0.minX, $0.minY, $0.maxX, $0.maxY) },
            minX: -10, minY: -10, maxX: max(1.0, width) + 10, maxY: max(1.0, height) + 10,
            targetCellCount: max(256, riverSegs.count * 2)
        )
        @inline(__always)
        func crossesMajorRiver(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) -> Bool {
            guard let rGrid = riverGrid else { return false }
            let mx = (ax + bx) * 0.5, my = (ay + by) * 0.5
            var hit = false
            rGrid.forEachInCell(x: mx, y: my) { sIdx in
                if hit { return }
                let s = riverSegs[sIdx]
                if mx < s.minX || mx > s.maxX || my < s.minY || my > s.maxY { return }
                let vx = s.x2 - s.x1, vy = s.y2 - s.y1
                let s1 = (ax - s.x1) * vy - (ay - s.y1) * vx
                let s2 = (bx - s.x1) * vy - (by - s.y1) * vx
                if s1 * s2 <= 0 {
                    let l2 = vx * vx + vy * vy
                    guard l2 > 1e-6 else { return }
                    let t = ((mx - s.x1) * vx + (my - s.y1) * vy) / l2
                    if t >= -0.05 && t <= 1.05 { hit = true }
                }
            }
            return hit
        }

        // 2. 将全部都城与战略锚点精确落位到最近陆地网格单元（UniformGrid2D 加速，与线性扫逐位等价）
        let landCells = (0..<n).filter { elevations[$0] >= 20 }
        guard !landCells.isEmpty else { return [] }
        let landPts = landCells.map { points[$0] }
        let landGrid = UniformGrid2D(points: landPts, minX: 0, minY: 0, maxX: max(1.0, width), maxY: max(1.0, height))
        struct SeedNode { let cell: Int; let owner: Int8; let weight: Double; let isCapital: Bool }
        var seeds = [SeedNode]()
        seeds.reserveCapacity(scenario.nations.count * 5)
        var lockedSeedOwner = [Int: Int8]()

        func nearestLandCell(x: Double, y: Double, maxDistSq: Double) -> Int? {
            guard let hit = landGrid.nearest(toX: x, y: y, maxDistSq: maxDistSq, distanceSq: { li in
                let dx = landPts[li].0 - x, dy = landPts[li].1 - y
                return dx * dx + dy * dy
            }) else { return nil }
            return landCells[hit]
        }

        let compactEnclaveCaps: Set<String> = ["香港", "澳门", "直布罗陀", "新加坡", "卢森堡", "马耳他", "但泽"]
        let anchorSnapLimitSq = pow(minDim * 0.14, 2)
        for (ni, spec) in scenario.nations.enumerated() {
            let capPt = HistoricalBasemaps.project(lon: spec.capitalLon, lat: spec.capitalLat, region: scenario.region, width: width, height: height)
            let isEnclave = spec.anchors.isEmpty && compactEnclaveCaps.contains(spec.capitalName)
            let capWeight = isEnclave ? 0.58 : 1.45
            if let capCell = nearestLandCell(x: capPt.x, y: capPt.y, maxDistSq: Double.infinity) {
                seeds.append(SeedNode(cell: capCell, owner: Int8(ni), weight: capWeight, isCapital: true))
                lockedSeedOwner[capCell] = Int8(ni)
            }
            for a in spec.anchors {
                let ap = HistoricalBasemaps.project(lon: a.lon, lat: a.lat, region: scenario.region, width: width, height: height)
                if let cell = nearestLandCell(x: ap.x, y: ap.y, maxDistSq: anchorSnapLimitSq) {
                    let w = max(0.55, min(2.1, a.weight))
                    seeds.append(SeedNode(cell: cell, owner: Int8(ni), weight: w, isCapital: false))
                    if lockedSeedOwner[cell] == nil { lockedSeedOwner[cell] = Int8(ni) }
                }
            }
        }
        // 同时将 supplementalStrategicHubs 中的显式归属要城纳入种子，确保大剧本历史边界精确贴合名城！
        if let extra = supplementalStrategicHubs[scenario.id] {
            let specIdx = Dictionary(scenario.nations.enumerated().map { ($0.element.id, Int8(clamping: $0.offset)) }, uniquingKeysWith: { first, _ in first })
            for item in extra {
                guard let owner = specIdx[item.specId] else { continue }
                let ap = HistoricalBasemaps.project(lon: item.lon, lat: item.lat, region: scenario.region, width: width, height: height)
                if let cell = nearestLandCell(x: ap.x, y: ap.y, maxDistSq: anchorSnapLimitSq), lockedSeedOwner[cell] == nil {
                    seeds.append(SeedNode(cell: cell, owner: owner, weight: 1.15, isCapital: false))
                    lockedSeedOwner[cell] = owner
                }
            }
        }
        guard !seeds.isEmpty else { return [] }

        // 3. 多源测地线 Dijkstra（最小二叉堆，20K 网格 < 12ms）：山川河流自动收束国界，海域高昂阻力杜绝跨海乱切！
        struct HeapEntry { let cost: Double; let cell: Int; let owner: Int8; let invWeight: Double }
        var heap = [HeapEntry]()
        heap.reserveCapacity(n * 2)
        @inline(__always) func heapPush(_ e: HeapEntry) {
            heap.append(e)
            var idx = heap.count - 1
            while idx > 0 {
                let p = (idx - 1) >> 1
                if heap[idx].cost < heap[p].cost {
                    heap.swapAt(idx, p); idx = p
                } else { break }
            }
        }
        @inline(__always) func heapPop() -> HeapEntry? {
            guard !heap.isEmpty else { return nil }
            let top = heap[0]
            let last = heap.removeLast()
            if !heap.isEmpty {
                heap[0] = last
                var idx = 0
                let cnt = heap.count
                while true {
                    let l = (idx << 1) + 1
                    let r = l + 1
                    var s = idx
                    if l < cnt && heap[l].cost < heap[s].cost { s = l }
                    if r < cnt && heap[r].cost < heap[s].cost { s = r }
                    if s == idx { break }
                    heap.swapAt(idx, s); idx = s
                }
            }
            return top
        }

        var bestCost = [Double](repeating: Double.infinity, count: n)
        var cellOwner = [Int8](repeating: -1, count: n)
        for s in seeds {
            let invW = 1.0 / max(0.45, s.weight)
            if 0.0 < bestCost[s.cell] || s.isCapital {
                bestCost[s.cell] = 0.0
                cellOwner[s.cell] = s.owner
                heapPush(HeapEntry(cost: 0.0, cell: s.cell, owner: s.owner, invWeight: invW))
            }
        }

        // 战区可达半径（超过则标为 -2 剧本外荒地，绝不让春秋晋楚吞并西伯利亚/日本或罗马吞并北欧撒哈拉）
        let maxTheaterReach: Double = {
            switch scenario.region {
            case .world: return minDim * 4.5
            case .europe: return minDim * 0.72
            case .mediterranean: return minDim * 0.44
            case .huaxia: return minDim * 0.34
            case .china: return minDim * 0.48
            case .eastAsiaJapan: return minDim * 0.62
            case .japanDetail: return minDim * 0.42
            case .custom: return minDim * 4.0
            }
        }()
        let seaEmbarkFee = minDim * 0.068

        while let cur = heapPop() {
            if cur.cost > bestCost[cur.cell] + 1e-9 { continue }
            if cur.cost > maxTheaterReach * 1.45 { break }
            let u = cur.cell
            let ux = points[u].0, uy = points[u].1
            let uElev = elevations[u]
            let uLand = uElev >= 20
            for v in neighbors[u] where v >= 0 && v < n {
                let vx = points[v].0, vy = points[v].1
                let dist = ((vx - ux) * (vx - ux) + (vy - uy) * (vy - uy)).squareRoot()
                let vElev = elevations[v]
                let vLand = vElev >= 20
                let stepCost: Double
                if uLand && vLand {
                    let peak = max(uElev, vElev)
                    var tFactor = peak >= 72 ? 3.10 : (peak >= 58 ? 1.90 : (peak >= 45 ? 1.28 : 1.0))
                    if abs(uElev - vElev) >= 18 { tFactor *= 1.40 }
                    if crossesMajorRiver(ux, uy, vx, vy) { tFactor *= 1.55 }
                    stepCost = dist * tFactor * cur.invWeight
                } else if uLand && !vLand {
                    // 下海高昂壁垒：仅在窄海峡可跨越，彻底阻绝跨海直线侵占无锚点远岛
                    stepCost = (dist * 8.0 + seaEmbarkFee) * cur.invWeight
                } else if !uLand && vLand {
                    stepCost = (dist * 4.2 + seaEmbarkFee * 0.35) * cur.invWeight
                } else {
                    stepCost = dist * 6.5 * cur.invWeight
                }
                let nc = cur.cost + stepCost
                if nc < bestCost[v] {
                    bestCost[v] = nc
                    cellOwner[v] = cur.owner
                    heapPush(HeapEntry(cost: nc, cell: v, owner: cur.owner, invWeight: cur.invWeight))
                }
            }
        }

        // 4. 组装最终掩膜：海格 -1，仅上古华夏(.huaxia)与古典地中海(.mediterranean)保留剧本外边疆无人区(-2)；
        // 全幅大区(.china/.europe/.eastAsiaJapan/.japanDetail/.world)100%涂满陆地边缘，杜绝四周残留大片灰白缺口！
        var mask = [Int8](repeating: -1, count: points.count)
        let enableWastelandCutoff = (scenario.region == .huaxia || scenario.region == .mediterranean)
        for i in 0..<n {
            guard elevations[i] >= 20 else { continue }
            if let locked = lockedSeedOwner[i] {
                mask[i] = locked
            } else if cellOwner[i] >= 0 && (!enableWastelandCutoff || bestCost[i] <= maxTheaterReach) {
                mask[i] = cellOwner[i]
            } else if enableWastelandCutoff {
                mask[i] = -2
            } else {
                mask[i] = cellOwner[i] >= 0 ? cellOwner[i] : 0
            }
        }

        // 5. 1 遍陆地边界多数平滑（消除单格锯齿飞点，严格保护种子点与 -2 荒地边界）
        let snap = mask
        for i in landCells where lockedSeedOwner[i] == nil && snap[i] >= 0 {
            var same = 0
            var counts = [Int8: Int]()
            for nb in neighbors[i] where nb >= 0 && nb < n && elevations[nb] >= 20 {
                let o = snap[nb]
                if o == snap[i] { same += 1 }
                else if o >= 0 { counts[o, default: 0] += 1 }
            }
            if same <= 1, let dom = counts.max(by: { $0.value < $1.value }), dom.value >= 3 {
                mask[i] = dom.key
            }
        }
        return mask
    }

    /// 兼容旧版 5 参数签名（无 `TerrainDocument` 时回落为带距离保护的加权 Voronoi；主干建世与缩略图均优先调用上方 `document:` 测地线版本）。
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
