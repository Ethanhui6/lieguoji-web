import SwiftUI
import UIKit
import CoreText
import LieguojiCore

/// Saved appearance keys are stable across upgrades. The map style and simulation remain independent.
enum AppAppearanceMode: String, CaseIterable, Identifiable, Sendable {
    static let storageKey = "ui.appearance.mode"
    private static let brassMigrationKey = "ui.appearance.brass_v1_migrated"
    case obsidian = "obsidian"
    case vellum = "vellum"
    case atlas = "atlas"
    case system = "system"

    /// 保留玩家已经选过的外观。只有全新安装才默认使用烟墨金。
    static func migrateDefaultIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: brassMigrationKey) else { return }
        defaults.set(true, forKey: brassMigrationKey)
        if defaults.object(forKey: storageKey) == nil {
            defaults.set(AppAppearanceMode.obsidian.rawValue, forKey: storageKey)
        }
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .obsidian: return "烟墨金"
        case .vellum: return "白纸金线"
        case .atlas: return "青碧舆图"
        case .system: return "跟随系统"
        }
    }

    var subtitle: String {
        switch self {
        case .obsidian: return "暖黑琥珀 · 曜金主调"
        case .vellum: return "暖宣羊皮 · 日间明调"
        case .atlas: return "淡青纸面 · 碧色标记"
        case .system: return "自动适配系统昼夜"
        }
    }

    /// A presented sheet can keep the old UIKit style until it is dismissed.
    /// Only a system selection follows that style. Explicit choices are authoritative.
    func resolvesDark(systemIsDark: Bool) -> Bool {
        switch self {
        case .obsidian: return true
        case .vellum, .atlas: return false
        case .system: return systemIsDark
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .obsidian: return .dark
        case .vellum, .atlas: return .light
        case .system: return nil
        }
    }
}

/// 全站语义外观兼容桥接层：全部色彩、字阶、圆角与间距统一由 `GiltTokens` 单一真相源驱动，消除多代 Token 漂移。
enum Theme {
    static let fontName = GiltTokens.fontName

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

    // MARK: - 色彩（全部代理至 GiltTokens.Palette）

    static let amber = GiltTokens.Palette.amber
    static let amberInk = GiltTokens.Palette.amberInk
    static let cobalt = GiltTokens.Palette.cobalt
    static let chipTeal = GiltTokens.Palette.chipTeal
    static let chipBronze = GiltTokens.Palette.chipBronze
    static let chipRust = GiltTokens.Palette.chipRust

    static let onAccent = GiltTokens.Palette.onAccent
    static let onSemanticFill = GiltTokens.Palette.onSemanticFill
    static func contrastInk(on color: Color) -> Color { GiltTokens.Palette.contrastInk(on: color) }
    static let paper = GiltTokens.Palette.bar
    static let paperLight = GiltTokens.Palette.surfaceRaised
    static let paper2 = GiltTokens.Palette.surfaceRaised
    static let folioSurface = GiltTokens.Palette.canvas
    static let folioBorder = GiltTokens.Palette.hairline
    static let cloudGlass = GiltTokens.Palette.hudSurface
    static let cloudGlassStroke = GiltTokens.Palette.hudBorder
    static let glassHighlight = GiltTokens.Palette.hudHighlight
    static let obsidianMistEdge = GiltTokens.Palette.obsidianMistEdge

    static let ink = GiltTokens.Palette.ink
    static let ink2 = GiltTokens.Palette.secondary
    static let inkSoft = GiltTokens.Palette.tertiary
    static let hairline = GiltTokens.Palette.hairline
    static let line = GiltTokens.Palette.border
    static let wash = GiltTokens.Palette.wash

    static let teal = GiltTokens.Palette.teal
    static let tealInk = GiltTokens.Palette.tealInk
    static let tealWash = GiltTokens.Palette.tealWash
    static let mark = GiltTokens.Palette.mark

    static let commandSurface = GiltTokens.Palette.commandSurface
    static let seal = GiltTokens.Palette.cinnabar
    static let jade = GiltTokens.Palette.celadon
    static let goldDeep = GiltTokens.Palette.goldDeep
    static let gold = GiltTokens.Palette.goldDeep
    static let goldRim = GiltTokens.Palette.gold
    static let danger = GiltTokens.Palette.cinnabar

    static let sealWash = GiltTokens.Palette.cinnabarWash
    static let goldWash = GiltTokens.Palette.goldWash
    static let jadeWash = GiltTokens.Palette.celadonWash
    static let shadowSoft = GiltTokens.Palette.shadowSoft
    static let shadowLift = GiltTokens.Palette.shadowLift

    static let inkUIColor = GiltTokens.Palette.inkUIColor
    static let paperOutlineUIColor = GiltTokens.Palette.paperOutlineUIColor
    static func uiColor(_ rgb: RGB, alpha: CGFloat = 1.0) -> UIColor {
        GiltTokens.Palette.uiColor(rgb, alpha: alpha)
    }

    static let cinnabarGradient = LinearGradient(
        colors: [GiltTokens.Palette.cinnabar, GiltTokens.Palette.cinnabar.opacity(0.92)],
        startPoint: .top, endPoint: .bottom
    )
    static let goldGradient = LinearGradient(
        colors: [GiltTokens.Palette.goldDeep, GiltTokens.Palette.goldDeep.opacity(0.88)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    static let vellumGradient = LinearGradient(
        colors: [GiltTokens.Palette.canvas, GiltTokens.Palette.bar],
        startPoint: .top, endPoint: .bottom
    )

    static func seaColor(_ ocean: String) -> Color {
        GiltTokens.Palette.seaColor(ocean)
    }

    // MARK: - 字体（全部代理至 GiltTokens.Typography）

    static func serif(_ size: CGFloat) -> Font { GiltTokens.Typography.serif(size) }
    static func numeral(_ size: CGFloat) -> Font { GiltTokens.Typography.numeral(size) }
    static func sans(_ size: CGFloat, weight: Font.Weight = .regular) -> Font { GiltTokens.Typography.sans(size) }
    static func kai(_ size: CGFloat) -> Font { GiltTokens.Typography.kai(size) }

    enum TypeScale {
        static var hero: Font { serif(31) }
        static var sheetTitle: Font { serif(24) }
        static var section: Font { serif(16.5) }
        static let body = sans(15.0)
        static let label = sans(13.5)
        static let caption = sans(12.2)
    }

    static var title: Font { serif(23.0) }
    static var section: Font { serif(16.5) }
    static let body = sans(15.0)
    static let label = sans(13.5)
    static let caption = sans(12.4)

    // MARK: - 统一排版与几何网格（代理至 GiltTokens.Space / Radius）

    enum Layout {
        static let pageInset: CGFloat = GiltTokens.Space.pageMargin
        static let sectionInset: CGFloat = GiltTokens.Space.pageMargin
        static let cardPadding: CGFloat = GiltTokens.Space.cardPadding
        static let stackGap: CGFloat = GiltTokens.Space.stackGap
        static let sectionGap: CGFloat = GiltTokens.Space.sectionGap
        static let rowPadV: CGFloat = GiltTokens.Space.rowPadV
        static let iconGutter: CGFloat = GiltTokens.Space.iconGutter
        static let headerTop: CGFloat = 12
    }

    enum Control {
        static let screenInset: CGFloat = 16
        static let topHeight: CGFloat = GiltTokens.Space.topBarHeight
        static let dockHeight: CGFloat = GiltTokens.Space.dockHeight
        static let sealButtonSize: CGFloat = 38
        static let tickerHeight: CGFloat = 32
        static let gap: CGFloat = 8
        static let cornerSheet: CGFloat = GiltTokens.Radius.sheet
        static let cornerDeck: CGFloat = GiltTokens.Radius.hud
        static let cornerCard: CGFloat = GiltTokens.Radius.card
        static let cornerNote: CGFloat = GiltTokens.Radius.note
        static let cornerControl: CGFloat = GiltTokens.Radius.control
        static let cornerChip: CGFloat = GiltTokens.Radius.chip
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

extension AppAppearanceMode {
    var swatches: [Color] {
        let values: [UInt32]
        switch self {
        case .obsidian, .system: values = [0x18191C, 0xDDB45E, 0xF4F2EE]
        case .vellum: values = [0xF6F1E8, 0xC98C22, 0x382D20]
        case .atlas: values = [0xE8F3F0, 0x7ADAC1, 0x09675C]
        }
        return values.map { rgb in
            Color(UIColor(red: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                          blue: CGFloat(rgb & 255) / 255, alpha: 1))
        }
    }
}
