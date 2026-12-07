import Foundation

/// v17.9.0 MapChart 随时接入工具链（#235 ～ #241 / #255 / #256）：
/// - 原生解析 MapChart 官方 `.txt` / `.json`（World Simple/Detailed、Europe、Asia、China Provinces、HOI4、EU4、Vic3、Historical 等）；
/// - 内置 8 套精选离线矢量区划模板（世界 / 二战欧陆 / 东亚中华 / 中国省市 / 中东 / 地中海 / 北美 / 日本令制国）；
/// - 支持分色成图（PNG/JPG 像素数组）自动去水印（`Created with MapChart` 底部横幅与白边裁除）+ 海洋掩膜 + 感知颜色聚类矢量化 + 孤岛碎块自愈；
/// - 支持通用 GeoJSON（FeatureCollection）与 SVG `<path>` 行政区划直接导入；
/// - 结合 `HistoricalBasemaps` 自动套印 1:10m Natural Earth 真实山脉高程与 Priority-Flood 树状水系，并支持双向导出 `.txt` / `.lieguoji`。
public enum MapChartImporter {

    public enum SourceFormat: String, Codable, CaseIterable, Sendable {
        case mapChartJSON = "mapchart_json"
        case offlineTemplate = "offline_template"
        case pngColorMap = "png_color_map"
        case geoJSON = "geojson"
        case svgPaths = "svg"
    }

    public struct ImportedRegion: Codable, Sendable, Equatable, Identifiable {
        public let id: String
        public var code: String
        public var label: String
        public var colorHex: String
        public var paths: [String]
        /// 归一化经纬度锚点或画布归一化中心点 `[0..1]`
        public var anchorLon: Double?
        public var anchorLat: Double?
        public var normX: Double
        public var normY: Double
        public var areaWeight: Double
        public var isWasteland: Bool

        public init(
            id: String,
            code: String,
            label: String,
            colorHex: String,
            paths: [String],
            anchorLon: Double? = nil,
            anchorLat: Double? = nil,
            normX: Double = 0.5,
            normY: Double = 0.5,
            areaWeight: Double = 1.0,
            isWasteland: Bool = false
        ) {
            self.id = id
            self.code = code
            self.label = label
            self.colorHex = colorHex
            self.paths = paths
            self.anchorLon = anchorLon
            self.anchorLat = anchorLat
            self.normX = normX
            self.normY = normY
            self.areaWeight = areaWeight
            self.isWasteland = isWasteland
        }
    }

    public struct ImportedMapBlueprint: Codable, Sendable, Equatable {
        public var title: String
        public var format: SourceFormat
        public var mapType: String
        public var region: HistoricalRegion
        public var regions: [ImportedRegion]
        /// 可选栅格归属网格（宽 × 高，-1 = 海洋，0..<regions.count = 对应势力索引）
        public var gridWidth: Int
        public var gridHeight: Int
        public var ownerGrid: [Int16]
        public var overlayRealDEM: Bool
        public var overlayRealRivers: Bool
        public var contentHash: String

        public init(
            title: String,
            format: SourceFormat,
            mapType: String,
            region: HistoricalRegion,
            regions: [ImportedRegion],
            gridWidth: Int = 0,
            gridHeight: Int = 0,
            ownerGrid: [Int16] = [],
            overlayRealDEM: Bool = true,
            overlayRealRivers: Bool = true
        ) {
            self.title = title
            self.format = format
            self.mapType = mapType
            self.region = region
            self.regions = regions
            self.gridWidth = gridWidth
            self.gridHeight = gridHeight
            self.ownerGrid = ownerGrid
            self.overlayRealDEM = overlayRealDEM
            self.overlayRealRivers = overlayRealRivers
            self.contentHash = MapChartImporter.computeStableHash(title: title, region: region.rawValue, regions: regions)
        }
    }

    public struct GeoAnchor: Sendable {
        public let zhName: String
        public let lon: Double
        public let lat: Double
        public let culture: String
        public let regionHint: HistoricalRegion
    }

    // MARK: - 1. 全球 ISO-2 / MapChart 区划代码 → 真实经纬度与中文词典

    public static let codeDictionary: [String: GeoAnchor] = [
        // 东亚与中国省级/历史核心
        "CN": GeoAnchor(zhName: "中国", lon: 108.9, lat: 34.3, culture: "chinese", regionHint: .china),
        "CN-BJ": GeoAnchor(zhName: "京畿直隶", lon: 116.4, lat: 39.9, culture: "chinese", regionHint: .china),
        "CN-SH": GeoAnchor(zhName: "松江沪上", lon: 121.5, lat: 31.2, culture: "chinese", regionHint: .china),
        "CN-JS": GeoAnchor(zhName: "江南江宁", lon: 118.8, lat: 32.1, culture: "chinese", regionHint: .china),
        "CN-ZJ": GeoAnchor(zhName: "两浙临安", lon: 120.2, lat: 30.3, culture: "chinese", regionHint: .china),
        "CN-GD": GeoAnchor(zhName: "岭南广府", lon: 113.3, lat: 23.1, culture: "chinese", regionHint: .china),
        "CN-SC": GeoAnchor(zhName: "巴蜀天府", lon: 104.1, lat: 30.7, culture: "chinese", regionHint: .china),
        "CN-CQ": GeoAnchor(zhName: "渝州山城", lon: 106.5, lat: 29.6, culture: "chinese", regionHint: .china),
        "CN-SN": GeoAnchor(zhName: "关中秦川", lon: 108.9, lat: 34.3, culture: "chinese", regionHint: .china),
        "CN-HA": GeoAnchor(zhName: "中州河洛", lon: 113.6, lat: 34.7, culture: "chinese", regionHint: .china),
        "CN-SD": GeoAnchor(zhName: "齐鲁东莱", lon: 117.0, lat: 36.7, culture: "chinese", regionHint: .china),
        "CN-HB": GeoAnchor(zhName: "荆楚江汉", lon: 114.3, lat: 30.6, culture: "chinese", regionHint: .china),
        "CN-HN": GeoAnchor(zhName: "三湘长沙", lon: 113.0, lat: 28.2, culture: "chinese", regionHint: .china),
        "CN-LN": GeoAnchor(zhName: "辽东奉天", lon: 123.4, lat: 41.8, culture: "chinese", regionHint: .china),
        "CN-JL": GeoAnchor(zhName: "吉林松花", lon: 125.3, lat: 43.9, culture: "chinese", regionHint: .china),
        "CN-HL": GeoAnchor(zhName: "龙江漠北", lon: 126.6, lat: 45.8, culture: "chinese", regionHint: .china),
        "CN-SX": GeoAnchor(zhName: "三晋太原", lon: 112.5, lat: 37.9, culture: "chinese", regionHint: .china),
        "CN-HE": GeoAnchor(zhName: "燕赵幽冀", lon: 114.5, lat: 38.0, culture: "chinese", regionHint: .china),
        "CN-FJ": GeoAnchor(zhName: "八闽福州", lon: 119.3, lat: 26.1, culture: "chinese", regionHint: .china),
        "CN-TW": GeoAnchor(zhName: "台湾东宁", lon: 121.5, lat: 25.0, culture: "chinese", regionHint: .china),
        "CN-YN": GeoAnchor(zhName: "滇南大理", lon: 102.7, lat: 25.0, culture: "chinese", regionHint: .china),
        "CN-XZ": GeoAnchor(zhName: "雪域吐蕃", lon: 91.1, lat: 29.7, culture: "tibetan", regionHint: .china),
        "CN-XJ": GeoAnchor(zhName: "西域安西", lon: 87.6, lat: 43.8, culture: "turkic", regionHint: .china),
        "CN-NM": GeoAnchor(zhName: "漠南草原", lon: 111.7, lat: 40.8, culture: "mongol", regionHint: .china),
        // v18.1.0 补齐中国全部 34 省级区划代码
        "CN-TJ": GeoAnchor(zhName: "津门沽口", lon: 117.2, lat: 39.1, culture: "chinese", regionHint: .china),
        "CN-AH": GeoAnchor(zhName: "江淮皖南", lon: 117.3, lat: 31.9, culture: "chinese", regionHint: .china),
        "CN-JX": GeoAnchor(zhName: "豫章赣鄱", lon: 115.9, lat: 28.7, culture: "chinese", regionHint: .china),
        "CN-GX": GeoAnchor(zhName: "八桂岭西", lon: 108.4, lat: 22.8, culture: "chinese", regionHint: .china),
        "CN-HI": GeoAnchor(zhName: "琼崖南海", lon: 110.3, lat: 20.0, culture: "chinese", regionHint: .china),
        "CN-GZ": GeoAnchor(zhName: "黔中夜郎", lon: 106.7, lat: 26.6, culture: "chinese", regionHint: .china),
        "CN-GS": GeoAnchor(zhName: "陇右河西", lon: 103.8, lat: 36.1, culture: "chinese", regionHint: .china),
        "CN-QH": GeoAnchor(zhName: "青海河湟", lon: 101.8, lat: 36.6, culture: "tibetan", regionHint: .china),
        "CN-NX": GeoAnchor(zhName: "朔方西夏", lon: 106.3, lat: 38.5, culture: "chinese", regionHint: .china),
        "CN-HK": GeoAnchor(zhName: "香江维港", lon: 114.2, lat: 22.3, culture: "chinese", regionHint: .china),
        "CN-MO": GeoAnchor(zhName: "濠镜澳门", lon: 113.5, lat: 22.2, culture: "chinese", regionHint: .china),
        // 东南亚、南亚、中亚与大洋洲完整 ISO-2
        "MY": GeoAnchor(zhName: "马来亚", lon: 101.7, lat: 3.1, culture: "vietnamese", regionHint: .world),
        "SG": GeoAnchor(zhName: "新加坡狮城", lon: 103.8, lat: 1.3, culture: "chinese", regionHint: .world),
        "KH": GeoAnchor(zhName: "高棉柬埔寨", lon: 104.9, lat: 11.6, culture: "vietnamese", regionHint: .eastAsiaJapan),
        "LA": GeoAnchor(zhName: "老挝澜沧", lon: 102.6, lat: 18.0, culture: "vietnamese", regionHint: .eastAsiaJapan),
        "BN": GeoAnchor(zhName: "渤泥文莱", lon: 114.9, lat: 4.9, culture: "vietnamese", regionHint: .world),
        "PK": GeoAnchor(zhName: "巴基斯坦", lon: 73.1, lat: 33.7, culture: "indian", regionHint: .world),
        "BD": GeoAnchor(zhName: "孟加拉", lon: 90.4, lat: 23.8, culture: "indian", regionHint: .world),
        "LK": GeoAnchor(zhName: "锡兰斯里兰卡", lon: 79.9, lat: 6.9, culture: "indian", regionHint: .world),
        "NP": GeoAnchor(zhName: "尼泊尔廓尔喀", lon: 85.3, lat: 27.7, culture: "indian", regionHint: .world),
        "BT": GeoAnchor(zhName: "不丹", lon: 89.6, lat: 27.5, culture: "tibetan", regionHint: .world),
        "AF": GeoAnchor(zhName: "阿富汗", lon: 69.2, lat: 34.5, culture: "persian", regionHint: .world),
        "KZ": GeoAnchor(zhName: "哈萨克草原", lon: 71.4, lat: 51.2, culture: "turkic", regionHint: .world),
        "UZ": GeoAnchor(zhName: "河中乌兹别克", lon: 69.2, lat: 41.3, culture: "turkic", regionHint: .world),
        "TM": GeoAnchor(zhName: "土库曼", lon: 58.4, lat: 37.9, culture: "turkic", regionHint: .world),
        "KG": GeoAnchor(zhName: "吉尔吉斯", lon: 74.6, lat: 42.9, culture: "turkic", regionHint: .world),
        "TJ": GeoAnchor(zhName: "塔吉克", lon: 68.8, lat: 38.6, culture: "persian", regionHint: .world),
        "NZ": GeoAnchor(zhName: "新西兰", lon: 174.8, lat: -41.3, culture: "english", regionHint: .world),
        // 东欧、巴尔干、波罗的海与高加索完整 ISO-2
        "BY": GeoAnchor(zhName: "白俄罗斯", lon: 27.6, lat: 53.9, culture: "slavic", regionHint: .europe),
        "LT": GeoAnchor(zhName: "立陶宛", lon: 25.3, lat: 54.7, culture: "polish", regionHint: .europe),
        "LV": GeoAnchor(zhName: "拉脱维亚", lon: 24.1, lat: 56.9, culture: "german", regionHint: .europe),
        "EE": GeoAnchor(zhName: "爱沙尼亚", lon: 24.7, lat: 59.4, culture: "norse", regionHint: .europe),
        "SK": GeoAnchor(zhName: "斯洛伐克", lon: 17.1, lat: 48.1, culture: "slavic", regionHint: .europe),
        "HR": GeoAnchor(zhName: "克罗地亚", lon: 16.0, lat: 45.8, culture: "slavic", regionHint: .europe),
        "SI": GeoAnchor(zhName: "斯洛文尼亚", lon: 14.5, lat: 46.1, culture: "slavic", regionHint: .europe),
        "BA": GeoAnchor(zhName: "波斯尼亚", lon: 18.4, lat: 43.9, culture: "slavic", regionHint: .europe),
        "AL": GeoAnchor(zhName: "阿尔巴尼亚", lon: 19.8, lat: 41.3, culture: "greek", regionHint: .europe),
        "MK": GeoAnchor(zhName: "马其顿", lon: 21.4, lat: 42.0, culture: "greek", regionHint: .europe),
        "ME": GeoAnchor(zhName: "黑山", lon: 19.3, lat: 42.4, culture: "slavic", regionHint: .europe),
        "MD": GeoAnchor(zhName: "摩尔多瓦", lon: 28.9, lat: 47.0, culture: "slavic", regionHint: .europe),
        "GE": GeoAnchor(zhName: "格鲁吉亚", lon: 44.8, lat: 41.7, culture: "slavic", regionHint: .europe),
        "AM": GeoAnchor(zhName: "亚美尼亚", lon: 44.5, lat: 40.2, culture: "greek", regionHint: .europe),
        "AZ": GeoAnchor(zhName: "阿塞拜疆", lon: 49.9, lat: 40.4, culture: "turkic", regionHint: .europe),
        "IS": GeoAnchor(zhName: "冰岛", lon: -21.9, lat: 64.1, culture: "norse", regionHint: .europe),
        "LU": GeoAnchor(zhName: "卢森堡", lon: 6.1, lat: 49.6, culture: "french", regionHint: .europe),
        "MT": GeoAnchor(zhName: "马耳他", lon: 14.5, lat: 35.9, culture: "italian", regionHint: .mediterranean),
        "CY": GeoAnchor(zhName: "塞浦路斯", lon: 33.4, lat: 35.2, culture: "greek", regionHint: .mediterranean),
        // 中东、非洲与美洲完整 ISO-2
        "IL": GeoAnchor(zhName: "以色列", lon: 35.2, lat: 31.8, culture: "arab", regionHint: .mediterranean),
        "JO": GeoAnchor(zhName: "约旦", lon: 35.9, lat: 31.9, culture: "arab", regionHint: .mediterranean),
        "LB": GeoAnchor(zhName: "黎巴嫩", lon: 35.5, lat: 33.9, culture: "arab", regionHint: .mediterranean),
        "YE": GeoAnchor(zhName: "也门", lon: 44.2, lat: 15.4, culture: "arab", regionHint: .world),
        "OM": GeoAnchor(zhName: "阿曼", lon: 58.6, lat: 23.6, culture: "arab", regionHint: .world),
        "AE": GeoAnchor(zhName: "阿联酋", lon: 54.4, lat: 24.5, culture: "arab", regionHint: .world),
        "QA": GeoAnchor(zhName: "卡塔尔", lon: 51.5, lat: 25.3, culture: "arab", regionHint: .world),
        "KW": GeoAnchor(zhName: "科威特", lon: 48.0, lat: 29.4, culture: "arab", regionHint: .world),
        "LY": GeoAnchor(zhName: "利比亚", lon: 13.2, lat: 32.9, culture: "arab", regionHint: .mediterranean),
        "SD": GeoAnchor(zhName: "苏丹", lon: 32.5, lat: 15.6, culture: "arab", regionHint: .world),
        "NG": GeoAnchor(zhName: "尼日利亚", lon: 7.5, lat: 9.1, culture: "egyptian", regionHint: .world),
        "KE": GeoAnchor(zhName: "肯尼亚", lon: 36.8, lat: -1.3, culture: "egyptian", regionHint: .world),
        "TZ": GeoAnchor(zhName: "坦桑尼亚", lon: 35.7, lat: -6.2, culture: "egyptian", regionHint: .world),
        "CD": GeoAnchor(zhName: "刚果", lon: 15.3, lat: -4.3, culture: "egyptian", regionHint: .world),
        "AO": GeoAnchor(zhName: "安哥拉", lon: 13.2, lat: -8.8, culture: "portuguese", regionHint: .world),
        "MZ": GeoAnchor(zhName: "莫桑比克", lon: 32.6, lat: -25.9, culture: "portuguese", regionHint: .world),
        "MG": GeoAnchor(zhName: "马达加斯加", lon: 47.5, lat: -18.9, culture: "french", regionHint: .world),
        "GH": GeoAnchor(zhName: "加纳", lon: -0.2, lat: 5.6, culture: "english", regionHint: .world),
        "SN": GeoAnchor(zhName: "塞内加尔", lon: -17.4, lat: 14.7, culture: "french", regionHint: .world),
        "ML": GeoAnchor(zhName: "马里", lon: -8.0, lat: 12.6, culture: "french", regionHint: .world),
        "CL": GeoAnchor(zhName: "智利", lon: -70.6, lat: -33.4, culture: "spanish", regionHint: .world),
        "CO": GeoAnchor(zhName: "哥伦比亚", lon: -74.1, lat: 4.7, culture: "spanish", regionHint: .world),
        "VE": GeoAnchor(zhName: "委内瑞拉", lon: -66.9, lat: 10.5, culture: "spanish", regionHint: .world),
        "EC": GeoAnchor(zhName: "厄瓜多尔", lon: -78.5, lat: -0.2, culture: "spanish", regionHint: .world),
        "BO": GeoAnchor(zhName: "玻利维亚", lon: -68.1, lat: -16.5, culture: "spanish", regionHint: .world),
        "PY": GeoAnchor(zhName: "巴拉圭", lon: -57.6, lat: -25.3, culture: "spanish", regionHint: .world),
        "UY": GeoAnchor(zhName: "乌拉圭", lon: -56.2, lat: -34.9, culture: "spanish", regionHint: .world),
        "CU": GeoAnchor(zhName: "古巴", lon: -82.4, lat: 23.1, culture: "spanish", regionHint: .world),
        "PA": GeoAnchor(zhName: "巴拿马", lon: -79.5, lat: 9.0, culture: "spanish", regionHint: .world),
        "GT": GeoAnchor(zhName: "危地马拉", lon: -90.5, lat: 14.6, culture: "spanish", regionHint: .world),
        // 美国核心州代码（兼容 MapChart USA States）
        "US-CA": GeoAnchor(zhName: "加利福尼亚", lon: -119.4, lat: 36.8, culture: "english", regionHint: .world),
        "US-TX": GeoAnchor(zhName: "德克萨斯", lon: -99.9, lat: 31.9, culture: "english", regionHint: .world),
        "US-NY": GeoAnchor(zhName: "纽约州", lon: -74.0, lat: 40.7, culture: "english", regionHint: .world),
        "US-FL": GeoAnchor(zhName: "佛罗里达", lon: -81.5, lat: 27.7, culture: "english", regionHint: .world),
        "US-IL": GeoAnchor(zhName: "伊利诺伊", lon: -87.6, lat: 41.9, culture: "english", regionHint: .world),
        "US-PA": GeoAnchor(zhName: "宾夕法尼亚", lon: -77.2, lat: 40.9, culture: "english", regionHint: .world),
        "US-OH": GeoAnchor(zhName: "俄亥俄", lon: -82.9, lat: 40.4, culture: "english", regionHint: .world),
        "US-WA": GeoAnchor(zhName: "华盛顿州", lon: -120.7, lat: 47.7, culture: "english", regionHint: .world),
        "US-MA": GeoAnchor(zhName: "马萨诸塞", lon: -71.1, lat: 42.4, culture: "english", regionHint: .world),
        "US-VA": GeoAnchor(zhName: "弗吉尼亚", lon: -78.7, lat: 37.4, culture: "english", regionHint: .world),
        "US-GA": GeoAnchor(zhName: "佐治亚", lon: -83.5, lat: 32.2, culture: "english", regionHint: .world),
        "US-MI": GeoAnchor(zhName: "密歇根", lon: -84.5, lat: 44.3, culture: "english", regionHint: .world),
        "US-CO": GeoAnchor(zhName: "科罗拉多", lon: -105.8, lat: 39.5, culture: "english", regionHint: .world),
        "US-AK": GeoAnchor(zhName: "阿拉斯加", lon: -149.9, lat: 61.2, culture: "english", regionHint: .world),
        "US-HI": GeoAnchor(zhName: "夏威夷", lon: -157.8, lat: 21.3, culture: "english", regionHint: .world),
        // 日本补齐核心都道府县代码（兼容 MapChart Japan Prefectures）
        "JP-01": GeoAnchor(zhName: "虾夷北海道", lon: 141.3, lat: 43.1, culture: "japanese", regionHint: .japanDetail),
        "JP-02": GeoAnchor(zhName: "陆奥津轻", lon: 140.7, lat: 40.8, culture: "japanese", regionHint: .japanDetail),
        "JP-07": GeoAnchor(zhName: "磐城会津", lon: 140.5, lat: 37.8, culture: "japanese", regionHint: .japanDetail),
        "JP-11": GeoAnchor(zhName: "武藏秩父", lon: 139.6, lat: 35.9, culture: "japanese", regionHint: .japanDetail),
        "JP-12": GeoAnchor(zhName: "安房下总", lon: 140.1, lat: 35.6, culture: "japanese", regionHint: .japanDetail),
        "JP-14": GeoAnchor(zhName: "相模小田原", lon: 139.6, lat: 35.4, culture: "japanese", regionHint: .japanDetail),
        "JP-17": GeoAnchor(zhName: "加贺能登", lon: 136.6, lat: 36.6, culture: "japanese", regionHint: .japanDetail),
        "JP-20": GeoAnchor(zhName: "信浓松代", lon: 138.2, lat: 36.6, culture: "japanese", regionHint: .japanDetail),
        "JP-21": GeoAnchor(zhName: "美浓岐阜", lon: 136.8, lat: 35.4, culture: "japanese", regionHint: .japanDetail),
        "JP-22": GeoAnchor(zhName: "骏河远江", lon: 138.4, lat: 35.0, culture: "japanese", regionHint: .japanDetail),
        "JP-24": GeoAnchor(zhName: "伊势志摩", lon: 136.5, lat: 34.7, culture: "japanese", regionHint: .japanDetail),
        "JP-25": GeoAnchor(zhName: "近江安土", lon: 136.1, lat: 35.1, culture: "japanese", regionHint: .japanDetail),
        "JP-27": GeoAnchor(zhName: "摄津大坂", lon: 135.5, lat: 34.7, culture: "japanese", regionHint: .japanDetail),
        "JP-28": GeoAnchor(zhName: "播磨姬路", lon: 135.2, lat: 34.7, culture: "japanese", regionHint: .japanDetail),
        "JP-29": GeoAnchor(zhName: "大和奈良", lon: 135.8, lat: 34.7, culture: "japanese", regionHint: .japanDetail),
        "JP-30": GeoAnchor(zhName: "纪伊熊野", lon: 135.2, lat: 34.2, culture: "japanese", regionHint: .japanDetail),
        "JP-33": GeoAnchor(zhName: "备前冈山", lon: 133.9, lat: 34.7, culture: "japanese", regionHint: .japanDetail),
        "JP-35": GeoAnchor(zhName: "周防长门", lon: 131.5, lat: 34.2, culture: "japanese", regionHint: .japanDetail),
        "JP-37": GeoAnchor(zhName: "赞岐高松", lon: 134.0, lat: 34.3, culture: "japanese", regionHint: .japanDetail),
        "JP-38": GeoAnchor(zhName: "伊予松山", lon: 132.8, lat: 33.8, culture: "japanese", regionHint: .japanDetail),
        "JP-39": GeoAnchor(zhName: "土佐高知", lon: 133.5, lat: 33.6, culture: "japanese", regionHint: .japanDetail),
        "JP-40": GeoAnchor(zhName: "筑前博多", lon: 130.4, lat: 33.6, culture: "japanese", regionHint: .japanDetail),
        "JP-42": GeoAnchor(zhName: "肥前长崎", lon: 129.9, lat: 32.7, culture: "japanese", regionHint: .japanDetail),
        "JP-43": GeoAnchor(zhName: "肥后熊本", lon: 130.7, lat: 32.8, culture: "japanese", regionHint: .japanDetail),
        "JP-44": GeoAnchor(zhName: "丰后府内", lon: 131.6, lat: 33.2, culture: "japanese", regionHint: .japanDetail),
        "JP-47": GeoAnchor(zhName: "琉球那霸", lon: 127.7, lat: 26.2, culture: "japanese", regionHint: .japanDetail),
        "JP": GeoAnchor(zhName: "日本", lon: 139.7, lat: 35.7, culture: "japanese", regionHint: .eastAsiaJapan),
        "KR": GeoAnchor(zhName: "韩国", lon: 127.0, lat: 37.5, culture: "korean", regionHint: .eastAsiaJapan),
        "KP": GeoAnchor(zhName: "朝鲜", lon: 125.8, lat: 39.0, culture: "korean", regionHint: .eastAsiaJapan),
        "MN": GeoAnchor(zhName: "蒙古", lon: 106.9, lat: 47.9, culture: "mongol", regionHint: .eastAsiaJapan),
        "VN": GeoAnchor(zhName: "越南", lon: 105.8, lat: 21.0, culture: "vietnamese", regionHint: .eastAsiaJapan),
        "TH": GeoAnchor(zhName: "暹罗泰国", lon: 100.5, lat: 13.7, culture: "vietnamese", regionHint: .eastAsiaJapan),
        "MM": GeoAnchor(zhName: "缅甸", lon: 96.2, lat: 16.8, culture: "indian", regionHint: .eastAsiaJapan),
        "IN": GeoAnchor(zhName: "印度", lon: 77.2, lat: 28.6, culture: "indian", regionHint: .world),
        "ID": GeoAnchor(zhName: "南洋群岛", lon: 106.8, lat: -6.2, culture: "vietnamese", regionHint: .world),
        "PH": GeoAnchor(zhName: "吕宋菲律宾", lon: 121.0, lat: 14.6, culture: "vietnamese", regionHint: .eastAsiaJapan),
        "AU": GeoAnchor(zhName: "澳大利亚", lon: 149.1, lat: -35.3, culture: "english", regionHint: .world),
        // 欧洲
        "FR": GeoAnchor(zhName: "法兰西", lon: 2.3, lat: 48.9, culture: "french", regionHint: .europe),
        "DE": GeoAnchor(zhName: "德意志", lon: 13.4, lat: 52.5, culture: "german", regionHint: .europe),
        "GB": GeoAnchor(zhName: "不列颠", lon: -0.1, lat: 51.5, culture: "english", regionHint: .europe),
        "UK": GeoAnchor(zhName: "不列颠", lon: -0.1, lat: 51.5, culture: "english", regionHint: .europe),
        "RU": GeoAnchor(zhName: "俄罗斯", lon: 37.6, lat: 55.8, culture: "slavic", regionHint: .europe),
        "SU": GeoAnchor(zhName: "苏联", lon: 37.6, lat: 55.8, culture: "slavic", regionHint: .europe),
        "IT": GeoAnchor(zhName: "意大利", lon: 12.5, lat: 41.9, culture: "italian", regionHint: .europe),
        "ES": GeoAnchor(zhName: "西班牙", lon: -3.7, lat: 40.4, culture: "spanish", regionHint: .europe),
        "PT": GeoAnchor(zhName: "葡萄牙", lon: -9.1, lat: 38.7, culture: "portuguese", regionHint: .europe),
        "PL": GeoAnchor(zhName: "波兰", lon: 21.0, lat: 52.2, culture: "polish", regionHint: .europe),
        "AT": GeoAnchor(zhName: "奥地利", lon: 16.4, lat: 48.2, culture: "german", regionHint: .europe),
        "HU": GeoAnchor(zhName: "匈牙利", lon: 19.0, lat: 47.5, culture: "hungarian", regionHint: .europe),
        "CZ": GeoAnchor(zhName: "波希米亚捷克", lon: 14.4, lat: 50.1, culture: "slavic", regionHint: .europe),
        "NL": GeoAnchor(zhName: "尼德兰", lon: 4.9, lat: 52.4, culture: "dutch", regionHint: .europe),
        "BE": GeoAnchor(zhName: "比利时", lon: 4.4, lat: 50.8, culture: "french", regionHint: .europe),
        "CH": GeoAnchor(zhName: "瑞士", lon: 7.4, lat: 46.9, culture: "german", regionHint: .europe),
        "SE": GeoAnchor(zhName: "瑞典", lon: 18.1, lat: 59.3, culture: "norse", regionHint: .europe),
        "NO": GeoAnchor(zhName: "挪威", lon: 10.8, lat: 59.9, culture: "norse", regionHint: .europe),
        "DK": GeoAnchor(zhName: "丹麦", lon: 12.6, lat: 55.7, culture: "norse", regionHint: .europe),
        "FI": GeoAnchor(zhName: "芬兰", lon: 24.9, lat: 60.2, culture: "norse", regionHint: .europe),
        "GR": GeoAnchor(zhName: "希腊", lon: 23.7, lat: 38.0, culture: "greek", regionHint: .mediterranean),
        "RO": GeoAnchor(zhName: "罗马尼亚", lon: 26.1, lat: 44.4, culture: "slavic", regionHint: .europe),
        "BG": GeoAnchor(zhName: "保加利亚", lon: 23.3, lat: 42.7, culture: "slavic", regionHint: .europe),
        "RS": GeoAnchor(zhName: "塞尔维亚", lon: 20.5, lat: 44.8, culture: "slavic", regionHint: .europe),
        "UA": GeoAnchor(zhName: "乌克兰", lon: 30.5, lat: 50.5, culture: "slavic", regionHint: .europe),
        "IE": GeoAnchor(zhName: "爱尔兰", lon: -6.3, lat: 53.3, culture: "english", regionHint: .europe),
        // 中东、北非与地中海
        "TR": GeoAnchor(zhName: "奥斯曼土耳其", lon: 29.0, lat: 41.0, culture: "turkic", regionHint: .mediterranean),
        "IR": GeoAnchor(zhName: "波斯伊朗", lon: 51.4, lat: 35.7, culture: "persian", regionHint: .mediterranean),
        "IQ": GeoAnchor(zhName: "巴格达两河", lon: 44.4, lat: 33.3, culture: "arab", regionHint: .mediterranean),
        "SA": GeoAnchor(zhName: "阿拉伯", lon: 46.7, lat: 24.7, culture: "arab", regionHint: .mediterranean),
        "EG": GeoAnchor(zhName: "埃及", lon: 31.2, lat: 30.0, culture: "egyptian", regionHint: .mediterranean),
        "SY": GeoAnchor(zhName: "叙利亚", lon: 36.3, lat: 33.5, culture: "arab", regionHint: .mediterranean),
        "MA": GeoAnchor(zhName: "摩洛哥", lon: -6.8, lat: 34.0, culture: "arab", regionHint: .mediterranean),
        "DZ": GeoAnchor(zhName: "阿尔及利亚", lon: 3.1, lat: 36.7, culture: "arab", regionHint: .mediterranean),
        "TN": GeoAnchor(zhName: "迦太基突尼斯", lon: 10.2, lat: 36.8, culture: "arab", regionHint: .mediterranean),
        "ET": GeoAnchor(zhName: "埃塞俄比亚", lon: 38.7, lat: 9.0, culture: "egyptian", regionHint: .world),
        "ZA": GeoAnchor(zhName: "南非", lon: 28.2, lat: -25.7, culture: "english", regionHint: .world),
        // 美洲
        "US": GeoAnchor(zhName: "美利坚", lon: -77.0, lat: 38.9, culture: "english", regionHint: .world),
        "CA": GeoAnchor(zhName: "加拿大", lon: -75.7, lat: 45.4, culture: "english", regionHint: .world),
        "MX": GeoAnchor(zhName: "墨西哥", lon: -99.1, lat: 19.4, culture: "spanish", regionHint: .world),
        "BR": GeoAnchor(zhName: "巴西", lon: -47.9, lat: -15.8, culture: "portuguese", regionHint: .world),
        "AR": GeoAnchor(zhName: "阿根廷", lon: -58.4, lat: -34.6, culture: "spanish", regionHint: .world),
        "PE": GeoAnchor(zhName: "秘鲁印加", lon: -77.0, lat: -12.0, culture: "inca", regionHint: .world),
        // 日本战国主要区划代码
        "JP-26": GeoAnchor(zhName: "山城京都", lon: 135.8, lat: 35.0, culture: "japanese", regionHint: .japanDetail),
        "JP-23": GeoAnchor(zhName: "尾张三河", lon: 136.9, lat: 35.2, culture: "japanese", regionHint: .japanDetail),
        "JP-13": GeoAnchor(zhName: "武藏江户", lon: 139.7, lat: 35.7, culture: "japanese", regionHint: .japanDetail),
        "JP-19": GeoAnchor(zhName: "甲斐信浓", lon: 138.6, lat: 35.7, culture: "japanese", regionHint: .japanDetail),
        "JP-15": GeoAnchor(zhName: "越后上杉", lon: 139.0, lat: 37.9, culture: "japanese", regionHint: .japanDetail),
        "JP-34": GeoAnchor(zhName: "安艺中国", lon: 132.5, lat: 34.4, culture: "japanese", regionHint: .japanDetail),
        "JP-46": GeoAnchor(zhName: "萨摩大隅", lon: 130.6, lat: 31.6, culture: "japanese", regionHint: .japanDetail),
        "JP-04": GeoAnchor(zhName: "陆奥奥羽", lon: 140.9, lat: 38.3, culture: "japanese", regionHint: .japanDetail),
    ]

    /// 常见英文国名/区域名到 ISO 代码的快捷归一化（兼容 HOI4/EU4/GeoJSON `ADMIN` 与 MapChart 英文标签）。
    private static let englishNameToCode: [String: String] = [
        "china": "CN", "japan": "JP", "korea": "KR", "south korea": "KR", "north korea": "KP",
        "mongolia": "MN", "vietnam": "VN", "thailand": "TH", "india": "IN", "indonesia": "ID",
        "australia": "AU", "france": "FR", "germany": "DE", "german reich": "DE", "prussia": "DE",
        "united kingdom": "GB", "britain": "GB", "england": "GB", "russia": "RU", "soviet union": "SU",
        "ussr": "SU", "italy": "IT", "spain": "ES", "portugal": "PT", "poland": "PL",
        "austria": "AT", "hungary": "HU", "netherlands": "NL", "belgium": "BE", "switzerland": "CH",
        "sweden": "SE", "norway": "NO", "denmark": "DK", "finland": "FI", "greece": "GR",
        "romania": "RO", "bulgaria": "BG", "serbia": "RS", "ukraine": "UA", "turkey": "TR",
        "ottoman": "TR", "iran": "IR", "persia": "IR", "iraq": "IQ", "saudi arabia": "SA",
        "egypt": "EG", "united states": "US", "usa": "US", "canada": "CA", "mexico": "MX",
        "brazil": "BR", "argentina": "AR", "peru": "PE",
        "chile": "CL", "colombia": "CO", "venezuela": "VE", "cuba": "CU", "new zealand": "NZ",
        "malaysia": "MY", "singapore": "SG", "cambodia": "KH", "laos": "LA", "myanmar": "MM", "burma": "MM",
        "pakistan": "PK", "bangladesh": "BD", "afghanistan": "AF", "kazakhstan": "KZ", "uzbekistan": "UZ",
        "belarus": "BY", "lithuania": "LT", "latvia": "LV", "estonia": "EE", "slovakia": "SK",
        "czechia": "CZ", "czech republic": "CZ", "croatia": "HR", "slovenia": "SI", "bosnia": "BA",
        "albania": "AL", "georgia": "GE", "armenia": "AM", "azerbaijan": "AZ", "iceland": "IS",
        "israel": "IL", "jordan": "JO", "libya": "LY", "sudan": "SD", "nigeria": "NG", "kenya": "KE",
        "south africa": "ZA", "ethiopia": "ET", "morocco": "MA", "algeria": "DZ", "tunisia": "TN",
        "taiwan": "CN-TW", "hong kong": "CN-HK", "manchuria": "CN-LN", "tibet": "CN-XZ", "xinjiang": "CN-XJ",
    ]

    public static func lookupAnchor(codeOrName raw: String) -> (code: String, anchor: GeoAnchor)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let up = trimmed.uppercased()
        if let hit = codeDictionary[up] { return (up, hit) }
        // 处理带下划线/空格后缀的 MapChart path ID（如 "FR_Paris"、"DE-BY"）
        if let prefix = up.split(whereSeparator: { $0 == "_" || $0 == " " }).first.map(String.init),
           let hit = codeDictionary[prefix] {
            return (prefix, hit)
        }
        let low = trimmed.lowercased()
        if let mapped = englishNameToCode[low], let hit = codeDictionary[mapped] {
            return (mapped, hit)
        }
        for (k, v) in codeDictionary where trimmed.contains(v.zhName) {
            return (k, v)
        }
        return nil
    }

    // MARK: - 2. 原生 MapChart `.txt` / `.json` 解析器（#235）

    /// 解析从 MapChart 官网 / App 导出的 `.txt` 或 `.json` 配置文件，自动推断覆盖海域分区、势力色组与坐标锚点。
    public static func parseMapChartConfig(_ text: String, preferredTitle: String? = nil) -> Result<ImportedMapBlueprint, Error> {
        guard let data = text.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failure(NSError(domain: "MapChartImporter", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法解析 MapChart JSON/TXT 文本，请确认文件为 MapChart 导出的配置格式。"]))
        }

        let titleRaw = (raw["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = !titleRaw.isEmpty ? titleRaw : (preferredTitle ?? "MapChart 导入舆图")
        let groups = (raw["groups"] as? [String: Any]) ?? [:]
        guard !groups.isEmpty else {
            return .failure(NSError(domain: "MapChartImporter", code: 2, userInfo: [NSLocalizedDescriptionKey: "MapChart 配置中未检测到有效着色分组（groups 为空）。"]))
        }

        var imported = [ImportedRegion]()
        var regionVotes: [HistoricalRegion: Int] = [:]
        let sortedColors = groups.keys.sorted()

        for (idx, rawHex) in sortedColors.enumerated() {
            guard let g = groups[rawHex] as? [String: Any] else { continue }
            let paths = (g["paths"] as? [String]) ?? []
            guard !paths.isEmpty else { continue }
            let hex = normalizeHex(rawHex, fallbackIndex: idx)
            let labelRaw = (g["label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            var sumLon = 0.0, sumLat = 0.0, matchedCount = 0
            var primaryCode = paths[0].uppercased()
            var inferredName: String? = nil
            for p in paths {
                if let hit = lookupAnchor(codeOrName: p) {
                    sumLon += hit.anchor.lon
                    sumLat += hit.anchor.lat
                    matchedCount += 1
                    regionVotes[hit.anchor.regionHint, default: 0] += 1
                    if inferredName == nil {
                        primaryCode = hit.code
                        inferredName = hit.anchor.zhName
                    }
                }
            }
            if matchedCount == 0, let labelHit = lookupAnchor(codeOrName: labelRaw) {
                sumLon = labelHit.anchor.lon
                sumLat = labelHit.anchor.lat
                matchedCount = 1
                primaryCode = labelHit.code
                inferredName = labelHit.anchor.zhName
                regionVotes[labelHit.anchor.regionHint, default: 0] += 1
            }

            let finalLabel: String = {
                if !labelRaw.isEmpty {
                    if let hit = lookupAnchor(codeOrName: labelRaw), labelRaw.allSatisfy({ $0.isASCII }) {
                        return hit.anchor.zhName
                    }
                    let clean = NamingCatalog.sanitizeMapCityName(labelRaw)
                    if !clean.isEmpty { return clean }
                }
                if let inferredName, !inferredName.isEmpty { return inferredName }
                var tmpUsed = Set(imported.map(\.label))
                return nearestRealRegionLabel(
                    lon: matchedCount > 0 ? (sumLon / Double(matchedCount)) : 110.0,
                    lat: matchedCount > 0 ? (sumLat / Double(matchedCount)) : 35.0,
                    region: .world,
                    fallbackIndex: idx,
                    used: &tmpUsed
                )
            }()

            let aLon: Double? = matchedCount > 0 ? (sumLon / Double(matchedCount)) : nil
            let aLat: Double? = matchedCount > 0 ? (sumLat / Double(matchedCount)) : nil
            imported.append(ImportedRegion(
                id: "mc-\(idx + 1)-\(primaryCode)",
                code: primaryCode,
                label: finalLabel,
                colorHex: hex,
                paths: paths,
                anchorLon: aLon,
                anchorLat: aLat,
                normX: 0.5,
                normY: 0.5,
                areaWeight: Double(max(1, paths.count))
            ))
        }

        guard !imported.isEmpty else {
            return .failure(NSError(domain: "MapChartImporter", code: 3, userInfo: [NSLocalizedDescriptionKey: "未提取到任何包含领土路径的国家分组。"]))
        }

        // 自动推断最契合的真实地理投影区域（若横跨多洲则自动升级为 .world）
        let region: HistoricalRegion = inferRegion(from: imported, votes: regionVotes)
        for i in imported.indices {
            if let lon = imported[i].anchorLon, let lat = imported[i].anchorLat {
                let pt = projectNormalized(lon: lon, lat: lat, region: region)
                imported[i].normX = pt.x
                imported[i].normY = pt.y
            } else {
                let angle = Double(i) * 2.399963
                let r = 0.16 + 0.28 * Double(i % 5) / 4.0
                imported[i].normX = min(0.90, max(0.10, 0.5 + cos(angle) * r))
                imported[i].normY = min(0.88, max(0.12, 0.5 + sin(angle) * r))
            }
        }

        return .success(ImportedMapBlueprint(
            title: title,
            format: .mapChartJSON,
            mapType: inferMapType(region: region, paths: imported.flatMap(\.paths)),
            region: region,
            regions: imported
        ))
    }

    // MARK: - 3. 内置 8 套离线 MapChart 精选区划模板库（#236）

    public struct OfflineTemplate: Identifiable, Sendable {
        public let id: String
        public let title: String
        public let subtitle: String
        public let region: HistoricalRegion
        public let badge: String
        public let sampleConfigJSON: String
    }

    public static let offlineTemplates: [OfflineTemplate] = [
        OfflineTemplate(
            id: "mc_world_modern",
            title: "世界格局全图（MapChart World）",
            subtitle: "涵盖五大洲核心列强，自动套印全球真实山脉与大江大河",
            region: .world,
            badge: "全球",
            sampleConfigJSON: """
            {"title":"世界格局全图","groups":{"#c6444b":{"label":"中国","paths":["CN"]},"#2d6fb2":{"label":"美利坚","paths":["US"]},"#6c9232":{"label":"俄罗斯","paths":["RU"]},"#4c5bb8":{"label":"法兰西","paths":["FR","BE"]},"#71501e":{"label":"德意志","paths":["DE","AT"]},"#e87a8a":{"label":"不列颠","paths":["GB","IE"]},"#ef945b":{"label":"印度","paths":["IN"]},"#e8b84b":{"label":"日本","paths":["JP"]},"#2d8c52":{"label":"巴西","paths":["BR"]},"#38b8b0":{"label":"奥斯曼土耳其","paths":["TR"]},"#b28222":{"label":"埃及","paths":["EG"]},"#824caa":{"label":"澳大利亚","paths":["AU"]}}}
            """
        ),
        OfflineTemplate(
            id: "mc_ww2_europe",
            title: "欧陆风云精图（MapChart Europe / HOI4）",
            subtitle: "英法德苏意波奥西瑞等 14 国欧陆版图，直通一战/二战/拿破仑",
            region: .europe,
            badge: "欧陆",
            sampleConfigJSON: """
            {"title":"欧陆风云精图","groups":{"#5e646e":{"label":"德意志","paths":["DE","AT","CZ"]},"#2d6fb2":{"label":"法兰西","paths":["FR"]},"#e05b54":{"label":"不列颠","paths":["GB"]},"#a83226":{"label":"苏联","paths":["RU","UA"]},"#2d8c52":{"label":"意大利","paths":["IT"]},"#d578cc":{"label":"波兰","paths":["PL"]},"#e8b84b":{"label":"西班牙","paths":["ES"]},"#38b8b0":{"label":"瑞典","paths":["SE"]},"#6b96ee":{"label":"芬兰","paths":["FI"]},"#c46233":{"label":"奥斯曼土耳其","paths":["TR"]},"#8dcdf2":{"label":"希腊","paths":["GR"]},"#9c82e8":{"label":"罗马尼亚","paths":["RO"]},"#a6c64d":{"label":"匈牙利","paths":["HU"]},"#f2b688":{"label":"尼德兰","paths":["NL","BE"]}}}
            """
        ),
        OfflineTemplate(
            id: "mc_east_asia",
            title: "东亚与中华大区（MapChart Asia）",
            subtitle: "华夏、日本、朝鲜半岛、蒙古高原、西域、吐蕃与中南半岛",
            region: .eastAsiaJapan,
            badge: "东亚",
            sampleConfigJSON: """
            {"title":"东亚与中华大区","groups":{"#c6444b":{"label":"华夏中原","paths":["CN-BJ","CN-HA","CN-SN","CN-JS","CN-ZJ","CN-SC","CN-GD"]},"#e8b84b":{"label":"日本","paths":["JP"]},"#2d6fb2":{"label":"朝鲜半岛","paths":["KR","KP"]},"#6c9232":{"label":"蒙古高原","paths":["MN","CN-NM"]},"#824caa":{"label":"雪域吐蕃","paths":["CN-XZ"]},"#b28222":{"label":"西域丝路","paths":["CN-XJ"]},"#2d8c52":{"label":"大越安南","paths":["VN"]},"#38b8b0":{"label":"暹罗缅甸","paths":["TH","MM"]},"#ef945b":{"label":"吕宋南洋","paths":["PH","ID"]}}}
            """
        ),
        OfflineTemplate(
            id: "mc_china_provinces",
            title: "神州分省精图（MapChart China Provinces）",
            subtitle: "按关中、中原、江南、巴蜀、岭南、燕赵、关东、齐鲁、三湘等群雄割据",
            region: .china,
            badge: "神州",
            sampleConfigJSON: """
            {"title":"神州分省群雄","groups":{"#c6444b":{"label":"关中秦川","paths":["CN-SN"]},"#2d6fb2":{"label":"燕赵京畿","paths":["CN-BJ","CN-HE"]},"#e8b84b":{"label":"中州河洛","paths":["CN-HA"]},"#2d8c52":{"label":"江南吴越","paths":["CN-JS","CN-ZJ","CN-SH"]},"#824caa":{"label":"巴蜀天府","paths":["CN-SC","CN-CQ"]},"#ef945b":{"label":"岭南南粤","paths":["CN-GD","CN-FJ"]},"#38b8b0":{"label":"荆楚江汉","paths":["CN-HB","CN-HN"]},"#c46233":{"label":"关东奉天","paths":["CN-LN","CN-JL","CN-HL"]},"#6c9232":{"label":"齐鲁东海","paths":["CN-SD"]},"#b28222":{"label":"三晋太原","paths":["CN-SX"]},"#7ad2b4":{"label":"滇南大理","paths":["CN-YN"]},"#9c82e8":{"label":"雪域吐蕃","paths":["CN-XZ"]}}}
            """
        ),
        OfflineTemplate(
            id: "mc_mediterranean",
            title: "环地中海古典精图（MapChart Mediterranean）",
            subtitle: "罗马、希腊、埃及、迦太基、伊比利亚、高卢与波斯两河",
            region: .mediterranean,
            badge: "地中海",
            sampleConfigJSON: """
            {"title":"环地中海古典世界","groups":{"#a83226":{"label":"罗马","paths":["IT"]},"#2d6fb2":{"label":"希腊雅典","paths":["GR"]},"#e8b84b":{"label":"托勒密埃及","paths":["EG"]},"#824caa":{"label":"迦太基","paths":["TN","DZ"]},"#2d8c52":{"label":"高卢法兰西","paths":["FR"]},"#ef945b":{"label":"伊比利亚","paths":["ES","PT"]},"#38b8b0":{"label":"安纳托利亚","paths":["TR"]},"#b28222":{"label":"巴比伦波斯","paths":["IQ","IR"]},"#6c9232":{"label":"叙利亚黎凡特","paths":["SY"]},"#c46233":{"label":"阿拉伯","paths":["SA"]}}}
            """
        ),
        OfflineTemplate(
            id: "mc_middle_east",
            title: "中东与新月沃地（MapChart Middle East）",
            subtitle: "奥斯曼、波斯、阿拉伯、埃及、叙利亚与巴格达角逐十字路口",
            region: .mediterranean,
            badge: "中东",
            sampleConfigJSON: """
            {"title":"中东与新月沃地","groups":{"#c6444b":{"label":"奥斯曼","paths":["TR"]},"#2d8c52":{"label":"波斯萨法维","paths":["IR"]},"#e8b84b":{"label":"埃及马穆鲁克","paths":["EG"]},"#38b8b0":{"label":"阿拉伯半岛","paths":["SA"]},"#824caa":{"label":"两河巴格达","paths":["IQ"]},"#ef945b":{"label":"大马士革叙利亚","paths":["SY"]},"#2d6fb2":{"label":"希腊爱琴海","paths":["GR"]}}}
            """
        ),
        OfflineTemplate(
            id: "mc_north_america",
            title: "新大陆争霸（MapChart North America）",
            subtitle: "美利坚、加拿大、墨西哥与南美列国海陆格局",
            region: .world,
            badge: "美洲",
            sampleConfigJSON: """
            {"title":"新大陆争霸","groups":{"#2d6fb2":{"label":"美利坚","paths":["US"]},"#c6444b":{"label":"加拿大","paths":["CA"]},"#2d8c52":{"label":"墨西哥","paths":["MX"]},"#e8b84b":{"label":"巴西","paths":["BR"]},"#38b8b0":{"label":"阿根廷","paths":["AR"]},"#824caa":{"label":"秘鲁印加","paths":["PE"]}}}
            """
        ),
        OfflineTemplate(
            id: "mc_japan_sengoku",
            title: "扶桑令制国精图（MapChart Japan）",
            subtitle: "京都、尾张、关东、甲斐、越后、中国、萨摩与奥羽八大强藩",
            region: .japanDetail,
            badge: "扶桑",
            sampleConfigJSON: """
            {"title":"扶桑战国八强","groups":{"#a83226":{"label":"织田尾张","paths":["JP-23"]},"#2d6fb2":{"label":"德川关东","paths":["JP-13"]},"#e8b84b":{"label":"室町京都","paths":["JP-26"]},"#c46233":{"label":"武田甲斐","paths":["JP-19"]},"#38b8b0":{"label":"上杉越后","paths":["JP-15"]},"#2d8c52":{"label":"毛利中国","paths":["JP-34"]},"#824caa":{"label":"岛津萨摩","paths":["JP-46"]},"#4c5bb8":{"label":"伊达奥羽","paths":["JP-04"]}}}
            """
        ),
    ]

    public static func loadOfflineTemplate(id: String) -> ImportedMapBlueprint? {
        guard let tpl = offlineTemplates.first(where: { $0.id == id }) else { return nil }
        guard case .success(var bp) = parseMapChartConfig(tpl.sampleConfigJSON, preferredTitle: tpl.title) else { return nil }
        bp.format = .offlineTemplate
        bp.region = tpl.region
        bp.mapType = tpl.id
        return bp
    }

    // MARK: - 4. PNG/JPG 分色成图自动去水印 + 颜色聚类矢量化导入（#237 / #239）

    /// 将解码后的 MapChart 分色图 RGBA 像素流转换为可推演蓝图：
    /// 1. 自动裁除底部 7.5%「Created with mapchart.net」水印带与外圈纯白/纯黑边框；
    /// 2. 自动识别海洋/背景色（边框采样众数 + 近白/浅海蓝掩膜）；
    /// 3. 感知颜色聚类提取各国领土色块，并以 3×3 众数滤波自愈抗锯齿杂色与单像素孤点（#239）。
    public static func vectorizeRGBAImage(
        rgba: [UInt8],
        width: Int,
        height: Int,
        region: HistoricalRegion = .world,
        title: String = "分色地图导入",
        stripWatermark: Bool = true,
        targetGridW: Int = 220,
        targetGridH: Int = 132,
        colorTolerance: Double = 36.0,
        minRegionCells: Int = 0
    ) -> Result<ImportedMapBlueprint, Error> {
        guard width >= 16, height >= 16, rgba.count >= width * height * 4 else {
            return .failure(NSError(domain: "MapChartImporter", code: 10, userInfo: [NSLocalizedDescriptionKey: "输入图像尺寸无效或像素缓冲不完整。"]))
        }

        // Step 1: 裁除底部「Created with MapChart」水印带（约底部 7.5%）与左右 1% 边距
        let cropTop = 0
        let cropBottom = stripWatermark ? max(16, Int(Double(height) * 0.925)) : height
        let cropLeft = stripWatermark ? Int(Double(width) * 0.01) : 0
        let cropRight = stripWatermark ? max(cropLeft + 16, Int(Double(width) * 0.99)) : width
        let effW = max(1, cropRight - cropLeft)
        let effH = max(1, cropBottom - cropTop)

        // Step 2: 边框采样识别海洋/背景主色（按 16 阶量化直方图）
        @inline(__always) func quantKey(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> Int {
            ((Int(r) >> 4) << 8) | ((Int(g) >> 4) << 4) | (Int(b) >> 4)
        }
        var borderHist = [Int: Int]()
        func samplePixel(_ x: Int, _ y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
            let off = (y * width + x) * 4
            return (rgba[off], rgba[off + 1], rgba[off + 2], rgba[off + 3])
        }
        for x in stride(from: cropLeft, to: cropRight, by: max(1, effW / 64)) {
            let pTop = samplePixel(x, cropTop)
            let pBot = samplePixel(x, max(cropTop, cropBottom - 1))
            if pTop.a > 128 { borderHist[quantKey(pTop.r, pTop.g, pTop.b), default: 0] += 1 }
            if pBot.a > 128 { borderHist[quantKey(pBot.r, pBot.g, pBot.b), default: 0] += 1 }
        }
        for y in stride(from: cropTop, to: cropBottom, by: max(1, effH / 48)) {
            let pL = samplePixel(cropLeft, y)
            let pR = samplePixel(max(cropLeft, cropRight - 1), y)
            if pL.a > 128 { borderHist[quantKey(pL.r, pL.g, pL.b), default: 0] += 1 }
            if pR.a > 128 { borderHist[quantKey(pR.r, pR.g, pR.b), default: 0] += 1 }
        }
        let bgKey = borderHist.max(by: { $0.value < $1.value })?.key ?? quantKey(255, 255, 255)
        let bgR = Double(((bgKey >> 8) & 0xF) * 17)
        let bgG = Double(((bgKey >> 4) & 0xF) * 17)
        let bgB = Double((bgKey & 0xF) * 17)

        func isOceanOrBorder(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8) -> Bool {
            if a < 120 { return true }
            let dr = Double(r) - bgR, dg = Double(g) - bgG, db = Double(b) - bgB
            if (dr * dr + dg * dg + db * db) < 40.0 * 40.0 { return true }
            // 纯黑/深灰细国界线先滤除，后续由两轮拓扑自愈填平国界缝
            if r < 34 && g < 34 && b < 34 { return true }
            return false
        }

        // Step 3: 高精度保边采样（v18.1.0 默认 220×132，最高 360×220，支持自定义色差容差抗 JPEG 压缩杂色）
        let gw = max(32, min(360, targetGridW))
        let gh = max(20, min(220, targetGridH))
        let safeTol = max(14.0, min(72.0, colorTolerance.isFinite ? colorTolerance : 36.0))
        let tolSq = safeTol * safeTol
        var clusters: [(r: Double, g: Double, b: Double, count: Int, sumX: Double, sumY: Double)] = []
        var grid = [Int16](repeating: -1, count: gw * gh)

        for gy in 0..<gh {
            let py = cropTop + Int((Double(gy) + 0.5) / Double(gh) * Double(effH))
            let sy = min(cropBottom - 1, max(cropTop, py))
            for gx in 0..<gw {
                let px = cropLeft + Int((Double(gx) + 0.5) / Double(gw) * Double(effW))
                let sx = min(cropRight - 1, max(cropLeft, px))
                let p = samplePixel(sx, sy)
                if isOceanOrBorder(p.r, p.g, p.b, p.a) { continue }
                let pr = Double(p.r), pg = Double(p.g), pb = Double(p.b)
                var bestIdx = -1
                var bestDistSq = tolSq
                for ci in clusters.indices {
                    let c = clusters[ci]
                    let d2 = (pr - c.r) * (pr - c.r) + (pg - c.g) * (pg - c.g) + (pb - c.b) * (pb - c.b)
                    if d2 < bestDistSq {
                        bestDistSq = d2
                        bestIdx = ci
                    }
                }
                if bestIdx >= 0 {
                    let old = clusters[bestIdx]
                    let nc = old.count + 1
                    clusters[bestIdx] = (
                        r: (old.r * Double(old.count) + pr) / Double(nc),
                        g: (old.g * Double(old.count) + pg) / Double(nc),
                        b: (old.b * Double(old.count) + pb) / Double(nc),
                        count: nc,
                        sumX: old.sumX + Double(gx) / Double(gw),
                        sumY: old.sumY + Double(gy) / Double(gh)
                    )
                    grid[gy * gw + gx] = Int16(bestIdx)
                } else if clusters.count < 64 {
                    let ni = clusters.count
                    clusters.append((r: pr, g: pg, b: pb, count: 1, sumX: Double(gx) / Double(gw), sumY: Double(gy) / Double(gh)))
                    grid[gy * gw + gx] = Int16(ni)
                }
            }
        }

        // Step 4: 两轮拓扑自愈（去抗锯齿孤点与细国界线缝隙）
        grid = healOwnerGrid(grid, width: gw, height: gh)
        grid = healOwnerGrid(grid, width: gw, height: gh)
        var counts = [Int: Int]()
        var sumX = [Int: Double]()
        var sumY = [Int: Double]()
        for gy in 0..<gh {
            for gx in 0..<gw {
                let id = Int(grid[gy * gw + gx])
                guard id >= 0 else { continue }
                counts[id, default: 0] += 1
                sumX[id, default: 0] += (Double(gx) + 0.5) / Double(gw)
                sumY[id, default: 0] += (Double(gy) + 0.5) / Double(gh)
            }
        }
        let autoMinCells = max(3, (gw * gh) / 4500)
        let minCells = minRegionCells > 0 ? minRegionCells : autoMinCells
        let validOldIds = counts.filter { $0.value >= minCells }.sorted { $0.value > $1.value }.prefix(48).map(\.key)
        guard !validOldIds.isEmpty else {
            return .failure(NSError(domain: "MapChartImporter", code: 11, userInfo: [NSLocalizedDescriptionKey: "未在图像中识别出有效领土色块，请选用清晰分色的 MapChart 地图。"]))
        }
        var remap = [Int: Int16]()
        var regions = [ImportedRegion]()
        var usedLabels = Set<String>()
        for (newIdx, oldId) in validOldIds.enumerated() {
            remap[oldId] = Int16(newIdx)
            let c = clusters[oldId]
            let hex = String(format: "#%02x%02x%02x", Int(max(0, min(255, c.r.rounded()))), Int(max(0, min(255, c.g.rounded()))), Int(max(0, min(255, c.b.rounded()))))
            let cnt = max(1, counts[oldId] ?? 1)
            let nx = (sumX[oldId] ?? 0.5) / Double(cnt)
            let ny = (sumY[oldId] ?? 0.5) / Double(cnt)
            let geo = unprojectNormalized(nx: nx, ny: ny, region: region)
            let realName = nearestRealRegionLabel(lon: geo.lon, lat: geo.lat, region: region, fallbackIndex: newIdx, used: &usedLabels)
            regions.append(ImportedRegion(
                id: "png-\(newIdx + 1)",
                code: "R\(newIdx + 1)",
                label: realName,
                colorHex: hex,
                paths: ["R\(newIdx + 1)"],
                anchorLon: geo.lon,
                anchorLat: geo.lat,
                normX: nx,
                normY: ny,
                areaWeight: Double(cnt)
            ))
        }
        for i in grid.indices {
            let old = Int(grid[i])
            grid[i] = old >= 0 ? (remap[old] ?? -1) : -1
        }
        grid = healOwnerGrid(grid, width: gw, height: gh)

        return .success(ImportedMapBlueprint(
            title: title,
            format: .pngColorMap,
            mapType: "png_vectorized_\(gw)x\(gh)",
            region: region,
            regions: regions,
            gridWidth: gw,
            gridHeight: gh,
            ownerGrid: grid
        ))
    }

    // MARK: - 5. 通用 GeoJSON & SVG 行政区划真实多边形栅格化导入（#238 / v18.0.0）

    public static func parseGeoJSON(_ text: String, title: String = "GeoJSON 导入舆图") -> Result<ImportedMapBlueprint, Error> {
        guard let data = text.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let features = root["features"] as? [[String: Any]], !features.isEmpty else {
            return .failure(NSError(domain: "MapChartImporter", code: 20, userInfo: [NSLocalizedDescriptionKey: "无效的 GeoJSON FeatureCollection 文件。"]))
        }

        var regions = [ImportedRegion]()
        var featureRings = [[[(Double, Double)]]]()
        var votes: [HistoricalRegion: Int] = [:]
        var usedLabels = Set<String>()
        for (idx, feat) in features.prefix(64).enumerated() {
            let props = (feat["properties"] as? [String: Any]) ?? [:]
            let rawName = (props["name"] as? String)
                ?? (props["NAME"] as? String)
                ?? (props["ADMIN"] as? String)
                ?? (props["id"] as? String)
                ?? ""
            let iso = (props["ISO_A2"] as? String) ?? (props["iso_a2"] as? String) ?? (props["id"] as? String) ?? ""
            var lonSum = 0.0, latSum = 0.0, ptCount = 0
            var rings = [[(Double, Double)]]()
            if let geom = feat["geometry"] as? [String: Any] {
                if let coords = geom["coordinates"] {
                    collectGeoJSONCoords(coords, lonSum: &lonSum, latSum: &latSum, count: &ptCount)
                }
                rings = extractGeoJSONExteriorRings(geom)
            }
            let hit = lookupAnchor(codeOrName: iso) ?? lookupAnchor(codeOrName: rawName)
            let lon = ptCount > 0 ? (lonSum / Double(ptCount)) : hit?.anchor.lon
            let lat = ptCount > 0 ? (latSum / Double(ptCount)) : hit?.anchor.lat
            if let h = hit { votes[h.anchor.regionHint, default: 0] += 1 }
            let cleanLabel: String = {
                if let zh = hit?.anchor.zhName, !zh.isEmpty {
                    usedLabels.insert(zh)
                    return zh
                }
                let cleaned = NamingCatalog.sanitizeMapCityName(rawName)
                if !cleaned.isEmpty && usedLabels.insert(cleaned).inserted { return cleaned }
                return nearestRealRegionLabel(lon: lon ?? 0, lat: lat ?? 0, region: hit?.anchor.regionHint ?? .world, fallbackIndex: idx, used: &usedLabels)
            }()
            let hex = NationColors.palette[idx % NationColors.palette.count]
            regions.append(ImportedRegion(
                id: "geo-\(idx + 1)",
                code: hit?.code ?? (iso.isEmpty ? "G\(idx + 1)" : iso.uppercased()),
                label: cleanLabel,
                colorHex: hex,
                paths: [iso.isEmpty ? cleanLabel : iso],
                anchorLon: lon,
                anchorLat: lat,
                areaWeight: Double(max(1, ptCount))
            ))
            featureRings.append(rings)
        }
        let reg = inferRegion(from: regions, votes: votes)
        for i in regions.indices {
            if let lon = regions[i].anchorLon, let lat = regions[i].anchorLat {
                let pt = projectNormalized(lon: lon, lat: lat, region: reg)
                regions[i].normX = pt.x; regions[i].normY = pt.y
            }
        }
        // v18.0.0 扫描线栅格化真实 GeoJSON 多边形，保留精确海岸线与国界！
        let gw = 220, gh = 132
        var grid = [Int16](repeating: -1, count: gw * gh)
        var anyPainted = false
        for (fi, rings) in featureRings.enumerated() where !rings.isEmpty {
            for ring in rings where ring.count >= 3 {
                let normPoly = ring.map { pt -> (Double, Double) in
                    let p = projectNormalizedUnclamped(lon: pt.0, lat: pt.1, region: reg)
                    return (p.x * Double(gw), p.y * Double(gh))
                }
                if rasterizePolygon(normPoly, owner: Int16(fi), grid: &grid, width: gw, height: gh) {
                    anyPainted = true
                }
            }
        }
        if anyPainted {
            grid = healOwnerGrid(grid, width: gw, height: gh)
        }
        return .success(ImportedMapBlueprint(
            title: title,
            format: .geoJSON,
            mapType: anyPainted ? "geojson_\(gw)x\(gh)" : "geojson",
            region: reg,
            regions: regions,
            gridWidth: anyPainted ? gw : 0,
            gridHeight: anyPainted ? gh : 0,
            ownerGrid: anyPainted ? grid : []
        ))
    }

    public static func parseSVGPaths(_ svg: String, title: String = "SVG 矢量导入舆图", region: HistoricalRegion = .world) -> Result<ImportedMapBlueprint, Error> {
        guard let regex = try? NSRegularExpression(pattern: "<path\\b[^>]*>", options: [.caseInsensitive]) else {
            return .failure(NSError(domain: "MapChartImporter", code: 30, userInfo: [NSLocalizedDescriptionKey: "SVG 解析器初始化失败。"]))
        }
        let ns = svg as NSString
        let matches = regex.matches(in: svg, range: NSRange(location: 0, length: ns.length))
        var groupsByColor = [String: (ids: [String], polygons: [[(Double, Double)]])]()
        var minX = Double.infinity, maxX = -Double.infinity, minY = Double.infinity, maxY = -Double.infinity

        for m in matches {
            let tag = ns.substring(with: m.range)
            let pid = extractAttr(tag, name: "id") ?? extractAttr(tag, name: "data-name") ?? ""
            let dAttr = extractAttr(tag, name: "d") ?? ""
            guard !pid.isEmpty || !dAttr.isEmpty else { continue }
            let fill = extractAttr(tag, name: "fill") ?? "#c6444b"
            let cleanFill = fill.lowercased()
            if cleanFill == "none" || cleanFill == "#ffffff" || cleanFill == "white" { continue }
            var entry = groupsByColor[cleanFill] ?? ([], [])
            if !pid.isEmpty { entry.ids.append(pid) }
            if !dAttr.isEmpty {
                let polys = parseSVGPathData(dAttr)
                for poly in polys where poly.count >= 3 {
                    entry.polygons.append(poly)
                    for pt in poly {
                        if pt.0 < minX { minX = pt.0 }
                        if pt.0 > maxX { maxX = pt.0 }
                        if pt.1 < minY { minY = pt.1 }
                        if pt.1 > maxY { maxY = pt.1 }
                    }
                }
            }
            groupsByColor[cleanFill] = entry
        }
        guard !groupsByColor.isEmpty else {
            return .failure(NSError(domain: "MapChartImporter", code: 31, userInfo: [NSLocalizedDescriptionKey: "SVG 中未找到带 id 或矢量路径的 `<path>` 区划要素。"]))
        }
        let sortedGroups = Array(groupsByColor.sorted(by: { $0.key < $1.key }).prefix(48))
        var regions = [ImportedRegion]()
        var votes: [HistoricalRegion: Int] = [:]
        var usedLabels = Set<String>()
        let hasGeom = minX.isFinite && maxX > minX && minY.isFinite && maxY > minY
        let spanX = max(1e-5, maxX - minX)
        let spanY = max(1e-5, maxY - minY)

        let gw = 220, gh = 132
        var grid = [Int16](repeating: -1, count: gw * gh)
        var anyPainted = false

        for (idx, (color, group)) in sortedGroups.enumerated() {
            let firstHit = group.ids.compactMap { lookupAnchor(codeOrName: $0) }.first
            if let h = firstHit { votes[h.anchor.regionHint, default: 0] += 1 }
            var sumNX = 0.0, sumNY = 0.0, nCnt = 0
            if hasGeom {
                for poly in group.polygons {
                    let scaled = poly.map { pt -> (Double, Double) in
                        let nx = 0.04 + ((pt.0 - minX) / spanX) * 0.92
                        let ny = 0.04 + ((pt.1 - minY) / spanY) * 0.92
                        sumNX += nx; sumNY += ny; nCnt += 1
                        return (nx * Double(gw), ny * Double(gh))
                    }
                    if rasterizePolygon(scaled, owner: Int16(idx), grid: &grid, width: gw, height: gh) {
                        anyPainted = true
                    }
                }
            }
            let nx = nCnt > 0 ? (sumNX / Double(nCnt)) : 0.5
            let ny = nCnt > 0 ? (sumNY / Double(nCnt)) : 0.5
            let geo = unprojectNormalized(nx: nx, ny: ny, region: region)
            let label: String = {
                if let zh = firstHit?.anchor.zhName, !zh.isEmpty { usedLabels.insert(zh); return zh }
                if let rawId = group.ids.first {
                    let cleaned = NamingCatalog.sanitizeMapCityName(rawId)
                    if !cleaned.isEmpty && usedLabels.insert(cleaned).inserted { return cleaned }
                }
                return nearestRealRegionLabel(lon: firstHit?.anchor.lon ?? geo.lon, lat: firstHit?.anchor.lat ?? geo.lat, region: firstHit?.anchor.regionHint ?? region, fallbackIndex: idx, used: &usedLabels)
            }()
            regions.append(ImportedRegion(
                id: "svg-\(idx + 1)",
                code: firstHit?.code ?? (group.ids.first?.uppercased() ?? "S\(idx + 1)"),
                label: label,
                colorHex: normalizeHex(color, fallbackIndex: idx),
                paths: group.ids.isEmpty ? ["S\(idx + 1)"] : group.ids,
                anchorLon: firstHit?.anchor.lon ?? geo.lon,
                anchorLat: firstHit?.anchor.lat ?? geo.lat,
                normX: nx,
                normY: ny,
                areaWeight: Double(max(1, group.ids.count + group.polygons.count))
            ))
        }
        let inferred = votes.isEmpty ? region : inferRegion(from: regions, votes: votes)
        for i in regions.indices where regions[i].normX == 0.5 && regions[i].normY == 0.5 {
            if let lon = regions[i].anchorLon, let lat = regions[i].anchorLat {
                let pt = projectNormalized(lon: lon, lat: lat, region: inferred)
                regions[i].normX = pt.x; regions[i].normY = pt.y
            }
        }
        if anyPainted {
            grid = healOwnerGrid(grid, width: gw, height: gh)
        }
        return .success(ImportedMapBlueprint(
            title: title,
            format: .svgPaths,
            mapType: anyPainted ? "svg_\(gw)x\(gh)" : "svg",
            region: inferred,
            regions: regions,
            gridWidth: anyPainted ? gw : 0,
            gridHeight: anyPainted ? gh : 0,
            ownerGrid: anyPainted ? grid : []
        ))
    }

    // MARK: - 5.5 外部导入栅格真实投影到 Voronoi 世界网格（v18.0.0）

    /// 将 MapChart / PNG / GeoJSON / SVG 解析得到的 `ownerGrid` 精确投影到 20K/60K/120K Voronoi 网格：
    /// 保留外部地图的真实海岸线与各国疆域边界，并在 `overlayRealDEM == true` 时融合 Natural Earth 真实海拔起伏。
    public static func projectOwnerGridToDocument(
        grid: [Int16],
        gridWidth gw: Int,
        gridHeight gh: Int,
        document doc: TerrainDocument,
        region: HistoricalRegion,
        nationCount: Int,
        overlayRealDEM: Bool
    ) -> (heights: [Int], ownerMask: [Int8], popDensity: [UInt8])? {
        guard gw >= 8, gh >= 8, grid.count == gw * gh, !doc.points.isEmpty else { return nil }
        let baseHeights: [UInt8]? = (overlayRealDEM && region != .custom)
            ? HistoricalBasemaps.generateHeights(region: region, document: doc)
            : nil

        // 计算粗网格离岸距离场（用于无真实 DEM 时生成自然山脊与平原坡度）
        var distCoast = [Int](repeating: 0, count: gw * gh)
        var queue = [Int]()
        queue.reserveCapacity(gw * gh)
        var visited = [Bool](repeating: false, count: gw * gh)
        for y in 0..<gh {
            for x in 0..<gw {
                let idx = y * gw + x
                if grid[idx] < 0 {
                    visited[idx] = true
                    queue.append(idx)
                }
            }
        }
        var head = 0
        while head < queue.count {
            let cur = queue[head]; head += 1
            let cx = cur % gw, cy = cur / gw
            let nd = distCoast[cur] + 1
            let nbs = [(cx - 1, cy), (cx + 1, cy), (cx, cy - 1), (cx, cy + 1)]
            for (nx, ny) in nbs where nx >= 0 && nx < gw && ny >= 0 && ny < gh {
                let ni = ny * gw + nx
                if !visited[ni] {
                    visited[ni] = true
                    distCoast[ni] = nd
                    queue.append(ni)
                }
            }
        }
        let maxDist = max(1, distCoast.max() ?? 1)

        let nPts = doc.points.count
        var heights = [Int](repeating: 10, count: nPts)
        var ownerMask = [Int8](repeating: -1, count: nPts)
        var popDensity = [UInt8](repeating: 24, count: nPts)
        let invW = 1.0 / max(1.0, doc.width)
        let invH = 1.0 / max(1.0, doc.height)

        for i in 0..<nPts {
            let pt = doc.points[i]
            let gx = max(0, min(gw - 1, Int((pt.0 * invW) * Double(gw))))
            let gy = max(0, min(gh - 1, Int((pt.1 * invH) * Double(gh))))
            let raw = Int(grid[gy * gw + gx])
            if raw >= 0 && raw < nationCount {
                ownerMask[i] = Int8(min(126, raw))
                let dFrac = Double(distCoast[gy * gw + gx]) / Double(maxDist)
                if let dem = baseHeights, i < dem.count {
                    let demVal = Int(dem[i])
                    heights[i] = demVal >= 22 ? min(98, demVal) : min(68, max(24, Int(26.0 + dFrac * 34.0)))
                } else {
                    let wave = sin(Double(gx) * 0.27) * cos(Double(gy) * 0.23) * 9.0
                    let h = Int((25.0 + pow(dFrac, 0.78) * 52.0 + wave).rounded())
                    heights[i] = max(22, min(92, h))
                }
                let coastalBoost = dFrac < 0.35 ? 45.0 : 0.0
                let density = Int((75.0 + coastalBoost + (1.0 - dFrac) * 65.0).rounded())
                popDensity[i] = UInt8(max(24, min(240, density)))
            } else if raw == -2 {
                ownerMask[i] = -2
                heights[i] = 48
                popDensity[i] = 12
            } else {
                ownerMask[i] = -1
                if let dem = baseHeights, i < dem.count {
                    heights[i] = min(16, max(2, Int(dem[i])))
                } else {
                    heights[i] = 9
                }
                popDensity[i] = 0
            }
        }
        return (heights, ownerMask, popDensity)
    }

    // MARK: - 6. 双向导出（MapChart `.txt` & `.lieguoji` 剧本分享包，#255 / #256）

    public static func exportMapChartConfig(_ blueprint: ImportedMapBlueprint) -> String {
        var groups = [String: Any]()
        for r in blueprint.regions where !r.isWasteland {
            groups[r.colorHex] = [
                "label": r.label,
                "paths": r.paths.isEmpty ? [r.code] : r.paths,
            ]
        }
        let doc: [String: Any] = [
            "title": blueprint.title,
            "mapType": blueprint.mapType,
            "groups": groups,
            "background": "#8EAFB1",
            "borders": "#241D17",
            "exportedBy": "Lieguoji-v17.9.0",
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: doc, options: [.prettyPrinted, .sortedKeys]),
              let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }

    /// 将《列国纪》任意官方或自定义 `HistoricalScenario` 导出为标准 MapChart `.txt` 配置（#250–#255），
    /// 方便创作者在 MapChart 中微调疆界后再无损导回。
    public static func exportScenarioAsMapChart(_ scenario: HistoricalScenario) -> String {
        let regions: [ImportedRegion] = scenario.nations.enumerated().map { idx, spec in
            let pt = projectNormalized(lon: spec.capitalLon, lat: spec.capitalLat, region: scenario.region)
            return ImportedRegion(
                id: spec.id,
                code: spec.id.uppercased(),
                label: spec.name,
                colorHex: normalizeHex(spec.color, fallbackIndex: idx),
                paths: [spec.id.uppercased()],
                anchorLon: spec.capitalLon,
                anchorLat: spec.capitalLat,
                normX: pt.x,
                normY: pt.y,
                areaWeight: max(1.0, spec.anchors.first?.weight ?? 1.0)
            )
        }
        let bp = ImportedMapBlueprint(
            title: scenario.title,
            format: .mapChartJSON,
            mapType: inferMapType(region: scenario.region, paths: regions.map(\.code)),
            region: scenario.region,
            regions: regions
        )
        return exportMapChartConfig(bp)
    }

    public static func computeStableHash(title: String, region: String, regions: [ImportedRegion]) -> String {
        var h: UInt64 = 14695981039346656037
        func mix(_ s: String) {
            for b in s.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        }
        mix(title); mix("|"); mix(region)
        for r in regions {
            mix("|"); mix(r.code); mix(":"); mix(r.colorHex); mix(":"); mix(r.label)
        }
        return String(format: "%016llx", h)
    }

    // MARK: - 内部辅助函数（拓扑自愈、坐标投影与解析）

    public static func healOwnerGrid(_ input: [Int16], width: Int, height: Int) -> [Int16] {
        guard width >= 3, height >= 3, input.count == width * height else { return input }
        var out = input
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let idx = y * width + x
                let cur = input[idx]
                let nbs = [input[idx - 1], input[idx + 1], input[idx - width], input[idx + width]]
                var same = 0
                var freq = [Int16: Int]()
                for nb in nbs {
                    if nb == cur { same += 1 }
                    if nb >= 0 { freq[nb, default: 0] += 1 }
                }
                if cur >= 0 && same == 0 {
                    if let dom = freq.max(by: { $0.value < $1.value }), dom.value >= 2 {
                        out[idx] = dom.key
                    } else {
                        out[idx] = -1
                    }
                } else if cur < 0, let dom = freq.max(by: { $0.value < $1.value }), dom.value >= 3 {
                    // 填补内部 1 像素抗锯齿细界缝
                    out[idx] = dom.key
                }
            }
        }
        return out
    }

    private static func normalizeHex(_ raw: String, fallbackIndex: Int) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") && s.count == 7 { return s.lowercased() }
        if s.count == 6, UInt32(s, radix: 16) != nil { return "#" + s.lowercased() }
        return NationColors.palette[fallbackIndex % NationColors.palette.count]
    }

    private static func inferRegion(from regions: [ImportedRegion], votes: [HistoricalRegion: Int]) -> HistoricalRegion {
        let lons = regions.compactMap(\.anchorLon)
        let lats = regions.compactMap(\.anchorLat)
        if let minLon = lons.min(), let maxLon = lons.max(), let minLat = lats.min(), let maxLat = lats.max() {
            let lonSpan = maxLon - minLon
            let latSpan = maxLat - minLat
            if lonSpan > 110 || latSpan > 65 { return .world }
            if minLon >= 127 && maxLon <= 147 && minLat >= 29 && maxLat <= 46 { return .japanDetail }
            if minLon >= 72 && maxLon <= 137 && minLat >= 17 && maxLat <= 54 { return .china }
            if minLon >= 85 && maxLon <= 152 && minLat >= -10 && maxLat <= 52 { return .eastAsiaJapan }
            if minLon >= -13 && maxLon <= 48 && minLat >= 34 && maxLat <= 69 { return .europe }
            if minLon >= -12 && maxLon <= 56 && minLat >= 22 && maxLat <= 56 { return .mediterranean }
        }
        return votes.max(by: { $0.value < $1.value })?.key ?? .world
    }

    private static func inferMapType(region: HistoricalRegion, paths: [String]) -> String {
        if paths.contains(where: { $0.uppercased().hasPrefix("CN-") }) { return "china_provinces" }
        if paths.contains(where: { $0.uppercased().hasPrefix("JP-") }) { return "japan_prefectures" }
        switch region {
        case .europe: return "europe_detailed"
        case .china, .huaxia: return "china_provinces"
        case .eastAsiaJapan: return "asia_detailed"
        case .japanDetail: return "japan_prefectures"
        case .mediterranean: return "mediterranean"
        default: return "world_simple"
        }
    }

    public static func projectNormalized(lon: Double, lat: Double, region: HistoricalRegion) -> (x: Double, y: Double) {
        let x = (lon - region.lonMin) / max(1e-5, region.lonMax - region.lonMin)
        let y = 1.0 - (lat - region.latMin) / max(1e-5, region.latMax - region.latMin)
        return (min(0.95, max(0.05, x)), min(0.95, max(0.05, y)))
    }

    public static func unprojectNormalized(nx: Double, ny: Double, region: HistoricalRegion) -> (lon: Double, lat: Double) {
        let lon = region.lonMin + nx * (region.lonMax - region.lonMin)
        let lat = region.latMin + (1.0 - ny) * (region.latMax - region.latMin)
        return (lon, lat)
    }

    private static func collectGeoJSONCoords(_ obj: Any, lonSum: inout Double, latSum: inout Double, count: inout Int) {
        if let pair = obj as? [NSNumber], pair.count >= 2 {
            lonSum += pair[0].doubleValue
            latSum += pair[1].doubleValue
            count += 1
            return
        }
        if let arr = obj as? [Any] {
            for item in arr {
                collectGeoJSONCoords(item, lonSum: &lonSum, latSum: &latSum, count: &count)
            }
        }
    }

    private static func extractAttr(_ tag: String, name: String) -> String? {
        let pat = "(?:^|[\\s<])\(name)\\s*=\\s*\"([^\"]+)\""
        guard let r = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]),
              let m = r.firstMatch(in: tag, range: NSRange(location: 0, length: (tag as NSString).length)),
              m.numberOfRanges >= 2 else { return nil }
        return (tag as NSString).substring(with: m.range(at: 1))
    }

    private static func projectNormalizedUnclamped(lon: Double, lat: Double, region: HistoricalRegion) -> (x: Double, y: Double) {
        let x = (lon - region.lonMin) / max(1e-5, region.lonMax - region.lonMin)
        let y = 1.0 - (lat - region.latMin) / max(1e-5, region.latMax - region.latMin)
        return (x, y)
    }

    /// 扫描线多边形填充（偶数奇偶规则），将 GeoJSON / SVG 矢量多边形精准写入 `ownerGrid`。
    private static func rasterizePolygon(_ poly: [(Double, Double)], owner: Int16, grid: inout [Int16], width: Int, height: Int) -> Bool {
        guard poly.count >= 3 else { return false }
        var minY = Double.infinity, maxY = -Double.infinity
        for p in poly {
            if p.1 < minY { minY = p.1 }
            if p.1 > maxY { maxY = p.1 }
        }
        let yStart = max(0, Int(floor(minY)))
        let yEnd = min(height - 1, Int(ceil(maxY)))
        guard yStart <= yEnd else { return false }
        var painted = false
        var xs = [Double]()
        let n = poly.count
        for y in yStart...yEnd {
            let sy = Double(y) + 0.5
            xs.removeAll(keepingCapacity: true)
            var j = n - 1
            for i in 0..<n {
                let yi = poly[i].1, yj = poly[j].1
                if (yi < sy && yj >= sy) || (yj < sy && yi >= sy) {
                    let x = poly[i].0 + (sy - yi) / (yj - yi) * (poly[j].0 - poly[i].0)
                    xs.append(x)
                }
                j = i
            }
            if xs.count < 2 { continue }
            xs.sort()
            var k = 0
            while k + 1 < xs.count {
                let x0 = max(0, Int(floor(xs[k])))
                let x1 = min(width - 1, Int(ceil(xs[k + 1])))
                if x0 <= x1 {
                    let rowOff = y * width
                    for x in x0...x1 {
                        grid[rowOff + x] = owner
                        painted = true
                    }
                }
                k += 2
            }
        }
        return painted
    }

    private static func extractGeoJSONExteriorRings(_ geom: [String: Any]) -> [[(Double, Double)]] {
        guard let type = geom["type"] as? String, let coords = geom["coordinates"] else { return [] }
        func parseRing(_ obj: Any) -> [(Double, Double)] {
            guard let pts = obj as? [[NSNumber]] else { return [] }
            return pts.compactMap { p in p.count >= 2 ? (p[0].doubleValue, p[1].doubleValue) : nil }
        }
        if type == "Polygon", let rings = coords as? [Any], let outer = rings.first {
            let r = parseRing(outer)
            return r.count >= 3 ? [r] : []
        }
        if type == "MultiPolygon", let polys = coords as? [[Any]] {
            return polys.compactMap { poly -> [(Double, Double)]? in
                guard let outer = poly.first else { return nil }
                let r = parseRing(outer)
                return r.count >= 3 ? r : nil
            }
        }
        return []
    }

    /// 轻量级 SVG `<path d="...">` 多边形解析器（支持 M/m/L/l/H/h/V/v/C/c/Q/q/Z/z）。
    private static func parseSVGPathData(_ d: String) -> [[(Double, Double)]] {
        let chars = Array(d.unicodeScalars)
        var i = 0
        var polys = [[(Double, Double)]]()
        var curPoly = [(Double, Double)]()
        var cx = 0.0, cy = 0.0, sx = 0.0, sy = 0.0
        var cmd: Character = " "

        func skipSep() {
            while i < chars.count {
                let v = chars[i].value
                if v == 0x20 || v == 0x09 || v == 0x0A || v == 0x0D || v == 0x2C { i += 1 } else { break }
            }
        }
        func readNum() -> Double? {
            skipSep()
            guard i < chars.count else { return nil }
            let start = i
            if chars[i] == "+" || chars[i] == "-" { i += 1 }
            var sawDigit = false
            while i < chars.count && chars[i].value >= 0x30 && chars[i].value <= 0x39 { sawDigit = true; i += 1 }
            if i < chars.count && chars[i] == "." {
                i += 1
                while i < chars.count && chars[i].value >= 0x30 && chars[i].value <= 0x39 { sawDigit = true; i += 1 }
            }
            if sawDigit && i < chars.count && (chars[i] == "e" || chars[i] == "E") {
                i += 1
                if i < chars.count && (chars[i] == "+" || chars[i] == "-") { i += 1 }
                while i < chars.count && chars[i].value >= 0x30 && chars[i].value <= 0x39 { i += 1 }
            }
            guard sawDigit else { i = start; return nil }
            let token = String(String.UnicodeScalarView(chars[start..<i]))
            return Double(token)
        }

        while i < chars.count {
            skipSep()
            guard i < chars.count else { break }
            let sc = chars[i]
            if (sc.value >= 0x41 && sc.value <= 0x5A) || (sc.value >= 0x61 && sc.value <= 0x7A) {
                cmd = Character(sc)
                i += 1
            }
            switch cmd {
            case "M", "m":
                if curPoly.count >= 3 { polys.append(curPoly) }
                curPoly = []
                guard let x = readNum(), let y = readNum() else { break }
                cx = (cmd == "m") ? cx + x : x
                cy = (cmd == "m") ? cy + y : y
                sx = cx; sy = cy
                curPoly.append((cx, cy))
                cmd = (cmd == "m") ? "l" : "L"
            case "L", "l":
                guard let x = readNum(), let y = readNum() else { i += 1; break }
                cx = (cmd == "l") ? cx + x : x
                cy = (cmd == "l") ? cy + y : y
                curPoly.append((cx, cy))
            case "H", "h":
                guard let x = readNum() else { i += 1; break }
                cx = (cmd == "h") ? cx + x : x
                curPoly.append((cx, cy))
            case "V", "v":
                guard let y = readNum() else { i += 1; break }
                cy = (cmd == "v") ? cy + y : y
                curPoly.append((cx, cy))
            case "C", "c":
                guard let _ = readNum(), let _ = readNum(),
                      let _ = readNum(), let _ = readNum(),
                      let x = readNum(), let y = readNum() else { i += 1; break }
                cx = (cmd == "c") ? cx + x : x
                cy = (cmd == "c") ? cy + y : y
                curPoly.append((cx, cy))
            case "Q", "q":
                guard let _ = readNum(), let _ = readNum(),
                      let x = readNum(), let y = readNum() else { i += 1; break }
                cx = (cmd == "q") ? cx + x : x
                cy = (cmd == "q") ? cy + y : y
                curPoly.append((cx, cy))
            case "Z", "z":
                cx = sx; cy = sy
                if curPoly.count >= 3 { polys.append(curPoly) }
                curPoly = []
            default:
                i += 1
            }
        }
        if curPoly.count >= 3 { polys.append(curPoly) }
        return polys
    }

    /// 根据经纬度坐标解析最贴近的真实中文名城（绝不输出「色区 1」「政区 2」）。
    public static func nearestRealRegionLabel(
        lon: Double,
        lat: Double,
        region: HistoricalRegion,
        fallbackIndex: Int,
        used: inout Set<String>
    ) -> String {
        let cities = HistoricalBasemaps.globalCities()
        if !cities.isEmpty && region != .custom {
            var bestName = ""
            var bestScore = Double.infinity
            let cLat = max(0.25, cos(lat * Double.pi / 180.0))
            for c in cities {
                let clean = NamingCatalog.sanitizeMapCityName(c.n)
                guard !clean.isEmpty, !used.contains(clean) else { continue }
                let d = hypot((c.lon - lon) * cLat, c.lat - lat)
                let popBoost = max(0.0, log10(max(1000.0, c.pop)) - 3.0) * 0.08
                let score = d - min(0.45, popBoost + (c.cap > 0 ? 0.18 : 0.0))
                if score < bestScore {
                    bestScore = score
                    bestName = clean
                }
            }
            if !bestName.isEmpty && bestScore < 14.0 {
                used.insert(bestName)
                return bestName
            }
        }
        let curatedPool = [
            "长安", "洛阳", "金陵", "姑苏", "临安", "蓉城", "江陵", "广陵", "临淄", "邯郸",
            "汴梁", "幽州", "襄阳", "太原", "武昌", "彭城", "建康", "广州", "泉州", "泉城",
            "咸阳", "宛城", "寿春", "汉中", "敦煌", "凉州", "并州", "冀州", "青州", "兖州",
            "荆州", "扬州", "益州", "雍州", "豫州", "徐州", "幽燕", "三吴", "巴蜀", "关中",
            "陇西", "河西", "辽东", "胶东", "岭南", "淮南", "江东", "云梦", "潇湘", "苍梧",
        ]
        for offset in 0..<curatedPool.count {
            let cand = curatedPool[(fallbackIndex + offset) % curatedPool.count]
            if used.insert(cand).inserted { return cand }
        }
        let dirs = ["东", "西", "南", "北", "上", "下", "新", "古"]
        for d in dirs {
            for base in curatedPool {
                let cand = "\(d)\(base)"
                if used.insert(cand).inserted { return cand }
            }
        }
        return "新城"
    }

    // MARK: - v38.6.2 手绘/PNG 转标准舆图去噪与海岸平滑增强（M9）

    /// 清除栅格归属图中的微小孤立噪点连通域（像素数 `< minComponentPixels`），自动并入接触边最长的邻接大区（或海洋 `-1`）。
    public static func denoiseSmallComponents(
        _ input: [Int16],
        width: Int,
        height: Int,
        minComponentPixels: Int = 6
    ) -> [Int16] {
        let total = width * height
        guard width >= 3, height >= 3, input.count == total, minComponentPixels > 1 else { return input }
        var out = input
        var visited = [UInt8](repeating: 0, count: total)
        var queue = [Int]()
        var comp = [Int]()
        let dirs = [(-1, 0), (1, 0), (0, -1), (0, 1)]

        for start in 0..<total where visited[start] == 0 {
            let label = out[start]
            visited[start] = 1
            queue.removeAll(keepingCapacity: true)
            comp.removeAll(keepingCapacity: true)
            queue.append(start)
            var head = 0
            var borderCounts = [Int16: Int]()
            while head < queue.count {
                let idx = queue[head]; head += 1
                comp.append(idx)
                let x = idx % width, y = idx / width
                for (dx, dy) in dirs {
                    let nx = x + dx, ny = y + dy
                    guard nx >= 0 && nx < width && ny >= 0 && ny < height else { continue }
                    let nIdx = ny * width + nx
                    let nLab = out[nIdx]
                    if nLab == label {
                        if visited[nIdx] == 0 {
                            visited[nIdx] = 1
                            queue.append(nIdx)
                        }
                    } else {
                        borderCounts[nLab, default: 0] += 1
                    }
                }
            }
            if comp.count < minComponentPixels,
               let bestNeighbor = borderCounts.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }).first?.key {
                for idx in comp { out[idx] = bestNeighbor }
            }
        }
        return out
    }

    /// 对手绘 PNG 的 8 邻域海岸线执行温和多数滤波，消除 1 像素锯齿与孤立水点。
    public static func smoothCoastalMask(_ input: [Int16], width: Int, height: Int, passes: Int = 1) -> [Int16] {
        let total = width * height
        guard width >= 3, height >= 3, input.count == total, passes > 0 else { return input }
        var cur = input
        for _ in 0..<min(4, passes) {
            var next = cur
            for y in 1..<(height - 1) {
                for x in 1..<(width - 1) {
                    let idx = y * width + x
                    let c = cur[idx]
                    var seaCount = 0
                    var landCounts = [Int16: Int]()
                    for dy in -1...1 {
                        for dx in -1...1 where !(dx == 0 && dy == 0) {
                            let v = cur[(y + dy) * width + (x + dx)]
                            if v < 0 { seaCount += 1 }
                            else { landCounts[v, default: 0] += 1 }
                        }
                    }
                    if c >= 0 && seaCount >= 6 {
                        next[idx] = -1
                    } else if c < 0 && seaCount <= 2,
                              let bestLand = landCounts.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }).first?.key {
                        next[idx] = bestLand
                    }
                }
            }
            cur = next
        }
        return cur
    }
}
