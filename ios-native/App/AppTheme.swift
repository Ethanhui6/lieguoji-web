import SwiftUI
import UIKit
import CoreText
import LieguojiCore

/// UI 3.1「金线卷首 · Gilt Frontispiece」舆图双外观方案（v39.2.8）：
/// - `vellum`：「金线宣卷」（日间默认，忠实映射 `DESIGN.md`：素白/米灰宣面、#3A3F42 柔炭墨印、#C8BB93 1pt 淡金细线与 #62A5C0 交互青）；
/// - `obsidian`：「青岩金卷」（夜间观战，融合 `DESIGN.md` 暗色墨阶与 `Obsidian Mist` 零脏影烟熏玻璃 + 冷雾高光描边）；
/// - `system`：随系统浅色/深色自动切换。
/// 注：保留 `vellum` / `obsidian` / `system` 原始键值，兼容既有玩家偏好存档。
enum AppAppearanceMode: String, CaseIterable, Identifiable {
    static let storageKey = "ui.appearance.mode"
    case vellum = "vellum"
    case obsidian = "obsidian"
    case system = "system"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vellum: return "金线宣卷"
        case .obsidian: return "青岩金卷"
        case .system: return "跟随系统"
        }
    }

    var subtitle: String {
        switch self {
        case .vellum: return "素白炭墨 · 金线卷首"
        case .obsidian: return "深岩冷雾 · 护眼暗调"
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

    /// 强调色实心底（暗朱砂钮/深色图面）上的恒定暖象牙前景色，浅深双外观下始终保持高对比度。
    static let onAccent = Color(red: 0.984, green: 0.976, blue: 0.957) // #FBF9F4
    /// L0 抽屉主底面 / 栏底：Light #F8F8F6 (`bar`) ↔ Dark #1B1C1D (`bar`)
    static let paper = adaptive(light: (0.973, 0.973, 0.965, 1.0), dark: (0.106, 0.110, 0.114, 1.0))
    /// 浅阶卡面底衬：Light #FCFCFA ↔ Dark #18191B
    static let paperLight = adaptive(light: (0.988, 0.988, 0.980, 1.0), dark: (0.094, 0.098, 0.106, 1.0))
    static let paper2 = paperLight
    /// L2 册页卡面（书页纯面）：Light #FFFFFF (`canvas`) ↔ Dark #141516 (`canvas`)
    static let folioSurface = adaptive(light: (1.0, 1.0, 1.0, 1.0), dark: (0.078, 0.082, 0.086, 1.0))
    /// L2 单道 1pt 刊印细线：Light #E3E2DD ↔ Dark #2C2D2E
    static let folioBorder = adaptive(light: (0.890, 0.886, 0.867, 1.0), dark: (0.173, 0.176, 0.180, 1.0))
    /// L1 悬浮光学玻璃润色层（叠加于 `.ultraThinMaterial`，兼顾实时金属舆图通透与读数锐度）
    static let cloudGlass = adaptive(light: (0.992, 0.992, 0.986, 0.82), dark: (0.078, 0.086, 0.098, 0.74))
    static let cloudGlassStroke = adaptive(light: (0.855, 0.847, 0.820, 0.92), dark: (1.0, 1.0, 1.0, 0.12))
    /// 悬浮舱顶缘极细镜面反光（Obsidian Mist 深色冷白边 / Light 纯白反射边）
    static let glassHighlight = adaptive(light: (1.0, 1.0, 1.0, 0.88), dark: (1.0, 1.0, 1.0, 0.16))
    /// 深色青岩冷雾边缘环境微晕（Obsidian Mist #445664 柔和漫射；浅色保持透明零干扰）
    static let obsidianMistEdge = adaptive(light: (0.784, 0.733, 0.576, 0.0), dark: (0.267, 0.337, 0.392, 0.22))
    /// 主副墨阶（拒绝刺眼纯黑）：Light #3A3F42 / #6F7578 / #9C9FA0 ↔ Dark #E6E4DE / #A4A6A4 / #6E7172
    static let ink = adaptive(light: (0.227, 0.247, 0.259, 1.0), dark: (0.902, 0.894, 0.871, 1.0))
    static let ink2 = adaptive(light: (0.435, 0.459, 0.471, 1.0), dark: (0.643, 0.651, 0.643, 1.0))
    static let inkSoft = adaptive(light: (0.612, 0.624, 0.627, 1.0), dark: (0.431, 0.443, 0.447, 1.0))
    static let hairline = adaptive(light: (0.890, 0.886, 0.867, 1.0), dark: (0.173, 0.176, 0.180, 1.0))
    static let line = adaptive(light: (0.820, 0.814, 0.790, 1.0), dark: (0.224, 0.231, 0.239, 1.0))
    /// 次级凹槽底衬：Light #F2F1EC ↔ Dark #222426
    static let wash = adaptive(light: (0.949, 0.945, 0.925, 1.0), dark: (0.133, 0.141, 0.149, 1.0))
    /// Gilt Frontispiece 交互青（用于亮弧、当前页签底线、大号导航与可点微标）：Light #62A5C0 ↔ Dark #7DBAD3
    static let teal = adaptive(light: (0.384, 0.647, 0.753, 1.0), dark: (0.490, 0.729, 0.827, 1.0))
    /// 高对比交互青字色（确保小字号链接与标签 ≥ 4.5:1 可读）：Light #2E6A83 ↔ Dark #8AC6DF
    static let tealInk = adaptive(light: (0.180, 0.416, 0.514, 1.0), dark: (0.541, 0.776, 0.875, 1.0))
    static let tealWash = adaptive(light: (0.384, 0.647, 0.753, 0.10), dark: (0.490, 0.729, 0.827, 0.16))
    /// 典籍荧光浅金底晕（Gilt Frontispiece `mark`，替代厚重高亮色块）：Light #F3ECD3 ↔ Dark #3A3524
    static let mark = adaptive(light: (0.953, 0.925, 0.827, 1.0), dark: (0.227, 0.208, 0.141, 1.0))
    /// 沉静牛血暗朱砂（战棋主印 / 军情 / 危险操作，与 #3A3F42 炭墨及淡金线协调，对比度 > 6.5:1）：Light #8A2B26 ↔ Dark #C45A50
    static let seal = adaptive(light: (0.541, 0.169, 0.149, 1.0), dark: (0.769, 0.353, 0.314, 1.0))
    /// 克制青玉语义色（和平 / 通航 / 正向增益）
    static let jade = adaptive(light: (0.204, 0.388, 0.325, 1.0), dark: (0.420, 0.678, 0.584, 1.0))
    /// 深哑金（进度刻线、小号金字与徽章微标）：Light #A8996A (`gold-deep`) ↔ Dark #C8BB93
    static let goldDeep = adaptive(light: (0.659, 0.600, 0.416, 1.0), dark: (0.784, 0.733, 0.576, 1.0))
    static let gold = goldDeep
    /// 1pt 纯线淡金（卷首盾徽、唯一金线框与发丝装饰线；严禁作实心按钮底或投影）：Light #C8BB93 ↔ Dark #A99C74
    static let goldRim = adaptive(light: (0.784, 0.733, 0.576, 1.0), dark: (0.663, 0.612, 0.455, 1.0))
    static let danger = seal
    /// 柔和语义浅晕底色
    static let sealWash = adaptive(light: (0.541, 0.169, 0.149, 0.08), dark: (0.769, 0.353, 0.314, 0.16))
    static let goldWash = adaptive(light: (0.953, 0.925, 0.827, 0.72), dark: (0.227, 0.208, 0.141, 0.68))
    static let jadeWash = adaptive(light: (0.204, 0.388, 0.325, 0.09), dark: (0.420, 0.678, 0.584, 0.15))
    /// 轻影约束：浅色仅保留 4%–8% 柔雾纸影；深色卡片遵循 Obsidian Mist 零脏影，改由明度差与 1pt 描边塑形
    static let shadowSoft = adaptive(light: (0.0, 0.0, 0.0, 0.045), dark: (0.0, 0.0, 0.0, 0.0))
    static let shadowLift = adaptive(light: (0.0, 0.0, 0.0, 0.085), dark: (0.0, 0.0, 0.0, 0.0))

    /// 供离线封面渲染器共用的 UIKit 色板工具。
    static let inkUIColor = adaptiveUI(light: (0.227, 0.247, 0.259, 0.94), dark: (0.902, 0.894, 0.871, 0.94))
    static let paperOutlineUIColor = adaptiveUI(light: (0.973, 0.973, 0.965, 0.94), dark: (0.078, 0.082, 0.086, 0.94))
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
    /// 混合同心连续圆角阶梯（`Gilt Frontispiece` 利落典籍内页 × 苹果人机工程悬浮舆图舱）：
    /// - 抽屉与地图浮岛：`cornerSheet = 28`、`cornerDeck = 20`（贴合屏角、握持顺手）；
    /// - 册页卡、批注卡与行内控件：`cornerCard = 8`、`cornerNote = 6`、`cornerControl = 6`、`cornerChip = 4`；
    /// - 分段器严格同心：外槽 `cornerControl + 4 = 10` = 内滑块 `6` + 内距 `4`。
    enum Control {
        static let screenInset: CGFloat = 16
        static let topHeight: CGFloat = 42
        static let dockHeight: CGFloat = 48
        static let sealButtonSize: CGFloat = 38
        static let tickerHeight: CGFloat = 32
        static let gap: CGFloat = 8
        static let cornerSheet: CGFloat = 28
        static let cornerDeck: CGFloat = 20
        static let cornerCard: CGFloat = 8
        static let cornerNote: CGFloat = 6
        static let cornerControl: CGFloat = 6
        static let cornerChip: CGFloat = 4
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
