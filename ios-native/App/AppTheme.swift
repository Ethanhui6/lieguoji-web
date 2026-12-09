import SwiftUI
import CoreText
import LieguojiCore

/// v20.0.0（M1-04）从 `LieguojiApp.swift` 拆出的全局视觉 Token 体系与文化/政体译名表。
/// 新中式极简古籍编辑风三色体系 × 统一全字库正楷（TW-Kai）经典书卷排版：
/// - 宣纸底色：`#F5F0E6`（主纸面）/ `#FAF7F0`（亮纸面）
/// - 松烟暖墨：`#241D17`（主文字）/ `#5E564E`（辅助灰墨）/ `rgba(36,29,23,0.11)`（极细淡墨分割线）
/// - 特色朱砂红：`#A83226`（主按钮、选中态、关键进度条、警示与真实篆刻印章）
/// - 统一离线字族：`TW-Kai-98_1`（标题/页签/正文/按钮/经典等宽数字全站一致，绝不切换字形、绝不落回系统字体）
enum Theme {
    static let fontName = "TW-Kai-98_1"
    static private(set) var serifFontName = "NotoSerifSC-ExtraLight"
    static private(set) var numeralFontName = "CormorantGaramond-Light"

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

    static let paper = Color(red: 0.961, green: 0.941, blue: 0.902)       // #F5F0E6 宣纸暖白
    static let paperLight = Color(red: 0.980, green: 0.969, blue: 0.941)  // #FAF7F0 亮宣白
    static let paper2 = paperLight
    /// UI 2.0 L2 精装册页卡面（微暖高纯宣纸，与底纸拉开清晰景深层次）
    static let folioSurface = Color(red: 0.988, green: 0.980, blue: 0.961) // #FCFAF5
    /// UI 2.0 L2 卡片柔润暖墨描边
    static let folioBorder = Color(red: 0.141, green: 0.114, blue: 0.090).opacity(0.13)
    /// UI 2.0 L1 云绢悬浮舱底色（高可读低透暖宣，浮于舆图之上不遮山河气韵）
    static let cloudGlass = Color(red: 0.976, green: 0.961, blue: 0.929).opacity(0.92)
    static let cloudGlassStroke = Color(red: 0.72, green: 0.59, blue: 0.36).opacity(0.32)
    static let ink = Color(red: 0.141, green: 0.114, blue: 0.090)         // #241D17 松烟暖墨
    static let ink2 = Color(red: 0.369, green: 0.337, blue: 0.306)        // #5E564E 辅助灰墨
    static let inkSoft = Color(red: 0.141, green: 0.114, blue: 0.090).opacity(0.54)
    static let hairline = Color(red: 0.141, green: 0.114, blue: 0.090).opacity(0.10) // 极细淡墨分割线（留白呼吸感）
    static let line = Color(red: 0.141, green: 0.114, blue: 0.090).opacity(0.16)     // 柔润纸边线
    static let wash = Color(red: 0.922, green: 0.894, blue: 0.847)        // 浅绢底衬色
    static let seal = Color(red: 0.659, green: 0.196, blue: 0.149)        // #A83226 特色朱砂红（主按钮与核心强调色）
    static let jade = Color(red: 0.247, green: 0.333, blue: 0.286)        // 克制青墨（正面/和平/生态语义）
    static let gold = Color(red: 0.459, green: 0.357, blue: 0.180)        // #755B2E 沉古金（WCAG AA >= 5.5:1 可读性）
    static let goldRim = Color(red: 0.82, green: 0.69, blue: 0.43)        // 浅鎏金丝（御卷细框与漆面内嵌）
    static let danger = seal
    /// UI 2.0 语义浅晕底色（标签、状态条、轻高亮卡统一使用）
    static let sealWash = Color(red: 0.659, green: 0.196, blue: 0.149).opacity(0.085)
    static let goldWash = Color(red: 0.72, green: 0.56, blue: 0.26).opacity(0.10)
    static let jadeWash = Color(red: 0.247, green: 0.333, blue: 0.286).opacity(0.095)
    /// UI 2.0 暖墨环境投影（绝不用冷黑脏影）
    static let shadowSoft = Color(red: 0.16, green: 0.12, blue: 0.08).opacity(0.075)
    static let shadowLift = Color(red: 0.16, green: 0.12, blue: 0.08).opacity(0.145)

    /// 供离线封面渲染器共用的 UIKit 色板工具（集中定义于 AppTheme，杜绝非主题文件散落裸 RGB）。
    static let inkUIColor = UIColor(red: 0.141, green: 0.114, blue: 0.090, alpha: 0.92)
    static let paperOutlineUIColor = UIColor(red: 0.961, green: 0.941, blue: 0.902, alpha: 0.92)
    static func uiColor(_ rgb: RGB, alpha: CGFloat = 1.0) -> UIColor {
        UIColor(red: CGFloat(rgb.r), green: CGFloat(rgb.g), blue: CGFloat(rgb.b), alpha: alpha)
    }

    /// 皇家朱砂漆红渐变：主按钮与核心选中态的统一立体漆面质感（彻底取代死板黑块）。
    static let cinnabarGradient = LinearGradient(
        colors: [Color(red: 0.73, green: 0.24, blue: 0.18), Theme.seal, Color(red: 0.57, green: 0.15, blue: 0.11)],
        startPoint: .top, endPoint: .bottom
    )
    /// 沉古金丝高光渐变：典藏卡片点缀与皇室/奇观焦点徽条。
    static let goldGradient = LinearGradient(
        colors: [Color(red: 0.85, green: 0.73, blue: 0.48), Color(red: 0.66, green: 0.52, blue: 0.27)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    /// 温润宣纸叠层渐变：用于悬浮 HUD 胶囊、御卷标题卡片与次级触感控件。
    static let vellumGradient = LinearGradient(
        colors: [Color(red: 0.992, green: 0.984, blue: 0.964), Color(red: 0.958, green: 0.937, blue: 0.896)],
        startPoint: .top, endPoint: .bottom
    )

    /// Backdrop behind the map. Follows the sea preset so the edges are not a different blue.
    static func seaColor(_ ocean: String) -> Color {
        let c = MapPalette.ocean(ocean).deep
        return Color(red: Double(c.r), green: Double(c.g), blue: Double(c.b))
    }

    /// 全站唯一古典正楷（TW-Kai）：标题、正文、数字与地图地名严格统一字族（零系统黑体混搭）。
    /// `TW-Kai` 0–9 本身即原生 0.500em 等宽数字；小数点右侧多余空白由 `EditorialValueText` 负字距收紧。
    static func serif(_ size: CGFloat) -> Font { .custom(fontName, size: size + (size <= 16 ? 0.6 : 0.4)) }
    static func numeral(_ size: CGFloat) -> Font { .custom(fontName, size: size) }
    static func sans(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let boost: CGFloat = size <= 13 ? 1.1 : (size <= 15 ? 0.8 : 0.4)
        return .custom(fontName, size: size + boost)
    }
    static func kai(_ size: CGFloat) -> Font { .custom(fontName, size: size + (size <= 13 ? 0.8 : 0.4)) }

    /// 统一古籍编辑六阶字号（全系 TW-Kai，靠字号、字距与朱墨明暗自然分层）。
    enum TypeScale {
        static var hero: Font { serif(29) }
        static var sheetTitle: Font { serif(25) }
        static var section: Font { serif(16.5) }
        static let body = sans(14.8, weight: .regular)
        static let label = sans(13.2, weight: .regular)
        static let caption = sans(12.0, weight: .regular)
    }

    static var title: Font { serif(23) }
    static var section: Font { serif(16.5) }
    static let body = sans(14.8, weight: .regular)
    static let label = sans(13.2, weight: .regular)
    static let caption = sans(12.2, weight: .regular)

    /// 呼吸感大幅提升的古籍排版尺度（边距与留白提升 40%~60%）。
    enum Layout {
        static let pageInset: CGFloat = 20
        static let sectionInset: CGFloat = 20
        static let cardPadding: CGFloat = 16
        static let stackGap: CGFloat = 16
        static let sectionGap: CGFloat = 24
        static let rowPadV: CGFloat = 13
        static let iconGutter: CGFloat = 24
        static let headerTop: CGFloat = 12
    }
    /// 统一控件与同心圆角尺度（UI 2.0 柔润秩序圆角阶梯）：
    enum Control {
        static let screenInset: CGFloat = 16
        static let topHeight: CGFloat = 42
        static let dockHeight: CGFloat = 46
        static let sealButtonSize: CGFloat = 38
        static let tickerHeight: CGFloat = 32
        static let gap: CGFloat = 8
        static let cornerSheet: CGFloat = 28
        static let cornerCard: CGFloat = 14
        static let cornerControl: CGFloat = 10
        static let cornerChip: CGFloat = 7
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
