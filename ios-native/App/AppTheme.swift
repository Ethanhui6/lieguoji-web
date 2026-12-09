import SwiftUI
import UIKit
import CoreText
import LieguojiCore

/// UI 3.0 全局双外观方案（v39.2.5）：
/// - `vellum`：方案 A「宣纸刊本 · 苹果静雅版」（日间默认，温润暖宣微磨砂与克制松烟墨）；
/// - `obsidian`：方案 B「青岩御图 · 现代博物暗调版」（玄石烟熏玻璃与暖象牙墨字，长时观战护眼）；
/// - `system`：随系统浅色/深色自动切换。
enum AppAppearanceMode: String, CaseIterable, Identifiable {
    static let storageKey = "ui.appearance.mode"
    case vellum = "vellum"
    case obsidian = "obsidian"
    case system = "system"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vellum: return "宣纸刊本"
        case .obsidian: return "青岩御图"
        case .system: return "跟随系统"
        }
    }

    var subtitle: String {
        switch self {
        case .vellum: return "浅色暖宣 · 苹果静雅"
        case .obsidian: return "深色玄石 · 护眼暗调"
        case .system: return "自动适配系统昼夜"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .vellum: return .light
        case .obsidian: return .dark
        case .system: return nil
        }
    }
}

/// UI 3.0 双外观语义视觉 Token 体系（方案 A 宣纸刊本 × 方案 B 青岩御图）× 全站纯正楷（TW-Kai）精修排版。
/// - 严格苹果连续超椭圆同心圆角：`R_outer = R_inner + padding`；
/// - 彻底去装饰冗余：单层光学材质、单道 `0.55pt` 细边、哑光克制强调色与充裕留白。
enum Theme {
    static let fontName = "TW-Kai-98_1"
    static private(set) var serifFontName = "NotoSerifSC-ExtraLight"
    static private(set) var numeralFontName = "CormorantGaramond-Light"

    private static func adaptive(
        light l: (CGFloat, CGFloat, CGFloat, CGFloat),
        dark d: (CGFloat, CGFloat, CGFloat, CGFloat)
    ) -> Color {
        Color(uiColor: UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(red: d.0, green: d.1, blue: d.2, alpha: d.3)
            }
            return UIColor(red: l.0, green: l.1, blue: l.2, alpha: l.3)
        })
    }

    private static func adaptiveUI(
        light l: (CGFloat, CGFloat, CGFloat, CGFloat),
        dark d: (CGFloat, CGFloat, CGFloat, CGFloat)
    ) -> UIColor {
        UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(red: d.0, green: d.1, blue: d.2, alpha: d.3)
            }
            return UIColor(red: l.0, green: l.1, blue: l.2, alpha: l.3)
        }
    }

    private static func registerFont(resource: String) -> String? {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "ttf", subdirectory: "Fonts")
            ?? Bundle.main.url(forResource: resource, withExtension: "ttf") else { return nil }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        guard let provider = CGDataProvider(url: url as CFURL),
              let cgFont = CGFont(provider),
              let psName = cgFont.postScriptName as String? else { return nil }
        return psName
    }

    static func registerBundledFonts() {
        _ = registerFont(resource: "TW-Kai")
    }

    /// 强调色实心底（朱砂钮/深色图面）上的恒定暖象牙前景色，浅深双外观下始终保持高对比度。
    static let onAccent = Color(red: 0.984, green: 0.976, blue: 0.957) // #FBF9F4
    /// L0 抽屉主底面：A 暖宣 #F5F1E8 ↔ B 玄石 #14181C
    static let paper = adaptive(light: (0.961, 0.945, 0.910, 1.0), dark: (0.078, 0.094, 0.110, 1.0))
    /// 浅阶卡面底衬：A 亮宣 #FAF7F1 ↔ B 暗岩 #1B2026
    static let paperLight = adaptive(light: (0.980, 0.969, 0.945, 1.0), dark: (0.106, 0.125, 0.149, 1.0))
    static let paper2 = paperLight
    /// L2 册页卡面：A 素宣 #FCFBF7 ↔ B 青岩 #1F252C（与主底面拉开清晰静谧景深）
    static let folioSurface = adaptive(light: (0.988, 0.984, 0.969, 1.0), dark: (0.122, 0.145, 0.173, 1.0))
    /// L2 单道光学细边（告别厚框与双层金边）
    static let folioBorder = adaptive(light: (0.141, 0.118, 0.094, 0.10), dark: (0.922, 0.902, 0.863, 0.11))
    /// L1 悬浮光学玻璃润色层（叠加于原生 `.ultraThinMaterial` 之上）
    static let cloudGlass = adaptive(light: (0.965, 0.949, 0.918, 0.78), dark: (0.102, 0.118, 0.133, 0.76))
    static let cloudGlassStroke = adaptive(light: (0.141, 0.118, 0.094, 0.12), dark: (0.950, 0.935, 0.905, 0.16))
    /// 悬浮舱顶缘极细镜面反光（苹果玻璃质感核心）
    static let glassHighlight = adaptive(light: (1.0, 0.996, 0.984, 0.72), dark: (1.0, 0.992, 0.976, 0.14))
    /// 主副墨阶：A 松烟暖墨 #1F1A15 / #5B534B ↔ B 暖象牙 #ECE7DD / #A49F96
    static let ink = adaptive(light: (0.122, 0.102, 0.082, 1.0), dark: (0.925, 0.906, 0.867, 1.0))
    static let ink2 = adaptive(light: (0.357, 0.325, 0.294, 1.0), dark: (0.643, 0.624, 0.588, 1.0))
    static let inkSoft = adaptive(light: (0.122, 0.102, 0.082, 0.50), dark: (0.925, 0.906, 0.867, 0.50))
    static let hairline = adaptive(light: (0.122, 0.102, 0.082, 0.085), dark: (0.925, 0.906, 0.867, 0.095))
    static let line = adaptive(light: (0.122, 0.102, 0.082, 0.14), dark: (0.925, 0.906, 0.867, 0.15))
    /// 次级凹槽底衬：A 浅绢 #ECE6DA ↔ B 深槽 #262D36
    static let wash = adaptive(light: (0.925, 0.902, 0.855, 1.0), dark: (0.149, 0.176, 0.212, 1.0))
    /// 克制哑光朱砂主强调色：A #9E2E24 ↔ B #C95244（暗底略提明度确保 WCAG AA）
    static let seal = adaptive(light: (0.620, 0.180, 0.141, 1.0), dark: (0.788, 0.322, 0.267, 1.0))
    /// 克制青玉语义色（正面/通航/和平）
    static let jade = adaptive(light: (0.220, 0.365, 0.310, 1.0), dark: (0.435, 0.678, 0.580, 1.0))
    /// 沉古琥珀语义色（典章/荣誉/提示）
    static let gold = adaptive(light: (0.490, 0.376, 0.184, 1.0), dark: (0.808, 0.675, 0.420, 1.0))
    /// 极克制暖金细丝（仅保留兼容，不再大面积套框）
    static let goldRim = adaptive(light: (0.68, 0.57, 0.38, 0.48), dark: (0.82, 0.71, 0.49, 0.38))
    static let danger = seal
    /// 柔和语义浅晕底色
    static let sealWash = adaptive(light: (0.620, 0.180, 0.141, 0.085), dark: (0.788, 0.322, 0.267, 0.16))
    static let goldWash = adaptive(light: (0.68, 0.53, 0.25, 0.10), dark: (0.808, 0.675, 0.420, 0.16))
    static let jadeWash = adaptive(light: (0.220, 0.365, 0.310, 0.095), dark: (0.435, 0.678, 0.580, 0.16))
    /// 极克制单层环境投影（A 暖墨轻影 ↔ B 深岩收敛影）
    static let shadowSoft = adaptive(light: (0.14, 0.11, 0.08, 0.055), dark: (0.0, 0.0, 0.0, 0.28))
    static let shadowLift = adaptive(light: (0.14, 0.11, 0.08, 0.115), dark: (0.0, 0.0, 0.0, 0.42))

    /// 供离线封面渲染器共用的 UIKit 色板工具。
    static let inkUIColor = adaptiveUI(light: (0.122, 0.102, 0.082, 0.92), dark: (0.925, 0.906, 0.867, 0.92))
    static let paperOutlineUIColor = adaptiveUI(light: (0.961, 0.945, 0.910, 0.92), dark: (0.078, 0.094, 0.110, 0.92))
    static func uiColor(_ rgb: RGB, alpha: CGFloat = 1.0) -> UIColor {
        UIColor(red: CGFloat(rgb.r), green: CGFloat(rgb.g), blue: CGFloat(rgb.b), alpha: alpha)
    }

    /// UI 3.0 去油腻哑光强调填充（收敛旧版三段高光漆面渐变，保留符号兼容）。
    static let cinnabarGradient = LinearGradient(
        colors: [Theme.seal, Theme.seal.opacity(0.92)],
        startPoint: .top, endPoint: .bottom
    )
    /// 沉古哑金微渐变。
    static let goldGradient = LinearGradient(
        colors: [Theme.gold, Theme.gold.opacity(0.88)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    /// 素面底衬渐变。
    static let vellumGradient = LinearGradient(
        colors: [Theme.folioSurface, Theme.paper],
        startPoint: .top, endPoint: .bottom
    )

    /// Backdrop behind the map. Follows the sea preset so the edges are not a different blue.
    static func seaColor(_ ocean: String) -> Color {
        let c = MapPalette.ocean(ocean).deep
        return Color(red: Double(c.r), green: Double(c.g), blue: Double(c.b))
    }

    /// UI 3.0 全站纯正楷（TW-Kai）精修光学字阶补偿：
    /// 抬高小字号可读下限并收束字阶落差，避免单字重楷书在移动端小屏发虚拥挤。
    static func serif(_ size: CGFloat) -> Font {
        let boost: CGFloat = size <= 15 ? 1.0 : (size <= 20 ? 0.6 : 0.4)
        return .custom(fontName, size: max(12.2, size + boost))
    }
    static func numeral(_ size: CGFloat) -> Font {
        let boost: CGFloat = size <= 11.5 ? 1.2 : (size <= 14 ? 0.6 : 0.2)
        return .custom(fontName, size: max(11.6, size + boost))
    }
    static func sans(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let boost: CGFloat = size <= 11.5 ? 1.5 : (size <= 13.5 ? 1.2 : (size <= 15.5 ? 0.85 : 0.45))
        return .custom(fontName, size: max(11.8, size + boost))
    }
    static func kai(_ size: CGFloat) -> Font {
        let boost: CGFloat = size <= 13 ? 1.1 : 0.5
        return .custom(fontName, size: max(12.0, size + boost))
    }

    /// 统一纯楷编辑六阶标尺（靠字号阶梯、留白、疏朗字距与主副墨阶建立清晰主次）。
    enum TypeScale {
        static var hero: Font { serif(31) }
        static var sheetTitle: Font { serif(26) }
        static var section: Font { serif(16.5) }
        static let body = sans(15.0, weight: .regular)
        static let label = sans(13.5, weight: .regular)
        static let caption = sans(12.2, weight: .regular)
    }

    static var title: Font { serif(23.5) }
    static var section: Font { serif(16.5) }
    static let body = sans(15.0, weight: .regular)
    static let label = sans(13.5, weight: .regular)
    static let caption = sans(12.4, weight: .regular)

    /// 严格 4pt / 8pt 苹果呼吸排版网格。
    enum Layout {
        static let pageInset: CGFloat = 20
        static let sectionInset: CGFloat = 20
        static let cardPadding: CGFloat = 16
        static let stackGap: CGFloat = 12
        static let sectionGap: CGFloat = 24
        static let rowPadV: CGFloat = 13
        static let iconGutter: CGFloat = 24
        static let headerTop: CGFloat = 12
    }
    /// 严格苹果同心连续圆角阶梯（`R_outer = R_inner + padding`）：
    /// - Sheet `32`（外距 `12`）→ Card `20`（内距 `8–10`）→ Control `12` / `10`
    /// - Floating Deck `24`（内距 `12`）→ Tile `12`
    enum Control {
        static let screenInset: CGFloat = 16
        static let topHeight: CGFloat = 42
        static let dockHeight: CGFloat = 48
        static let sealButtonSize: CGFloat = 38
        static let tickerHeight: CGFloat = 32
        static let gap: CGFloat = 8
        static let cornerSheet: CGFloat = 32
        static let cornerDeck: CGFloat = 24
        static let cornerCard: CGFloat = 20
        static let cornerControl: CGFloat = 12
        static let cornerChip: CGFloat = 8
    }
}

enum Names {
    static let polity = ["Kingdom": "王国", "Empire": "帝国", "Federation": "联邦", "Republic": "共和国", "Tribal": "部落联盟", "Theocracy": "神权",
                         "Duchy": "公国", "Khaganate": "汗国", "Principality": "公国", "Sultanate": "苏丹国", "Caliphate": "哈里发国"]
    /// The cultures of the catalog in its order (CULTURE_IDS47).
    static var cultureIds = ["chinese", "japanese", "english", "arab", "roman", "french", "german", "greek", "persian", "slavic", "norse", "indian", "korean", "mongol", "turkic", "egyptian", "spanish", "italian", "vietnamese", "tibetan", "hungarian", "polish", "portuguese", "dutch", "aztec", "inca"]
    static var culture = ["chinese": "中华", "japanese": "日本", "english": "英格兰", "arab": "阿拉伯", "roman": "罗马", "french": "法兰西",
                          "german": "日耳曼", "greek": "希腊", "persian": "波斯", "slavic": "斯拉夫", "norse": "北欧", "indian": "印度",
                          "korean": "朝鲜", "mongol": "蒙古", "turkic": "突厥", "turkish": "突厥", "steppe": "草原游牧", "egyptian": "埃及", "spanish": "西班牙", "italian": "意大利",
                          "vietnamese": "越南", "tibetan": "吐蕃", "hungarian": "匈牙利", "polish": "波兰", "portuguese": "葡萄牙", "dutch": "尼德兰", "aztec": "阿兹特克", "inca": "印加"]
    static var religion = ["none": "无指定宗教", "confucian": "儒教", "quanzhen": "全真道", "zhengyi": "正一道", "chan": "禅宗", "pureLand": "净土宗", "tiantai": "天台宗", "tantric": "藏传密宗", "whiteLotus": "白莲教", "manichean": "明教", "nestorian": "景教", "chineseFolk": "中国民间信仰", "daoism": "道教", "buddhism": "佛教", "shinto": "神道",
                           "islam": "伊斯兰教", "catholic": "天主教", "orthodox": "东正教", "protestant": "新教", "judaism": "犹太教",
                           "hinduism": "印度教", "hindu": "印度教", "zoroastrian": "祆教", "grecoRoman": "希腊罗马多神信仰", "norse": "北欧传统信仰",
                           "tengri": "腾格里信仰", "kemetic": "古埃及信仰", "aztecFaith": "阿兹特克信仰", "incaFaith": "印加太阳信仰"]
    static let terrain = ["plain": "平原", "forest": "森林", "mountain": "山地"]
    static let unit = Dictionary(uniqueKeysWithValues: UnitKinds.kinds.map { ($0.key, $0.name) })
    static func travel(_ t: String) -> String { ["moving": "行军中", "arrived": "驻扎", "blocked": "受阻", "halted": "已停止"][t] ?? t }
    static func status(_ s: String) -> String { ["idle": "待命", "fighting": "交战", "retreating": "撤退", "sieging": "围城", "destroyed": "覆灭"][s] ?? s }
    static let templates: [(id: String, name: String)] = [
        ("continents", "多大陆"), ("pangea", "联合大陆"), ("archipelago", "群岛"), ("highIsland", "高山大岛"),
        ("inlandSea", "内海环陆"), ("twinStrait", "双陆夹峡"), ("tectonic", "板块造山"),
    ]
    static func color(_ css: String) -> Color {
        let c = RGB(css: css) ?? RGB(0.6, 0.6, 0.6)
        return Color(red: Double(c.r), green: Double(c.g), blue: Double(c.b))
    }
    static func wan(_ n: Int) -> String {
        if n >= 100_000_000 { return String(format: "%.2f亿", Double(n) / 100_000_000) }
        if n >= 10_000 { return String(format: "%.1f万", Double(n) / 10_000) }
        return "\(n)"
    }
}
