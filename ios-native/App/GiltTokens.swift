import SwiftUI
import UIKit
import LieguojiCore

/// Registered at the window so presented drawers and UIKit controls resolve the same palette.
struct GameAppearanceTrait: UITraitDefinition {
    static let defaultValue = AppAppearanceMode.system
    static let affectsColorAppearance = true
}

enum GiltTokens {
    static let fontName = "TW-Kai-98_1"

    private static func adaptive(
        light l: (CGFloat, CGFloat, CGFloat, CGFloat),
        dark d: (CGFloat, CGFloat, CGFloat, CGFloat),
        atlas: (CGFloat, CGFloat, CGFloat)? = nil
    ) -> SwiftUI.Color {
        SwiftUI.Color(uiColor: UIColor { traits in
            if traits[GameAppearanceTrait.self] == .atlas, let a = atlas {
                return UIColor(red: a.0, green: a.1, blue: a.2, alpha: l.3)
            }
            if traits[GameAppearanceTrait.self].resolvesDark(systemIsDark: traits.userInterfaceStyle == .dark) {
                return UIColor(red: d.0, green: d.1, blue: d.2, alpha: d.3)
            }
            return UIColor(red: l.0, green: l.1, blue: l.2, alpha: l.3)
        })
    }

    private static func adaptiveUI(
        light l: (CGFloat, CGFloat, CGFloat, CGFloat),
        dark d: (CGFloat, CGFloat, CGFloat, CGFloat),
        atlas: (CGFloat, CGFloat, CGFloat)? = nil
    ) -> UIColor {
        UIColor { traits in
            if traits[GameAppearanceTrait.self] == .atlas, let a = atlas {
                return UIColor(red: a.0, green: a.1, blue: a.2, alpha: l.3)
            }
            if traits[GameAppearanceTrait.self].resolvesDark(systemIsDark: traits.userInterfaceStyle == .dark) {
                return UIColor(red: d.0, green: d.1, blue: d.2, alpha: d.3)
            }
            return UIColor(red: l.0, green: l.1, blue: l.2, alpha: l.3)
        }
    }

    // MARK: - 1. 色彩体系（Brass Fretlight Color Palette & Roles）

    enum Palette {
        /// 主画布底面 `canvas`：Dark 烟墨玄石 `#0D0E10` ↔ Light 暖宣古卷 `#F6F1E8`
        static let canvas = adaptive(light: (0.965, 0.945, 0.910, 1.0), dark: (0.051, 0.053, 0.061, 1.0), atlas: (0.9686, 0.9843, 0.9804))
        /// 栏底与导航底面 `bar`：Dark `#121315` ↔ Light `#FBF8F2`
        static let bar = adaptive(light: (0.984, 0.973, 0.949, 1.0), dark: (0.071, 0.074, 0.084, 1.0), atlas: (0.9098, 0.9529, 0.9412))
        /// 标准浮卡面 `surfaceRaised`：Dark `#18191C` ↔ Light `#FFFFFF`
        static let surfaceRaised = adaptive(light: (1.0, 1.0, 1.0, 1.0), dark: (0.094, 0.098, 0.110, 1.0), atlas: (1.0, 1.0, 1.0))
        /// 抬升/凹槽控件面 `wash`：Dark `#212226` ↔ Light `#EDE6DA`
        static let wash = adaptive(light: (0.929, 0.902, 0.855, 1.0), dark: (0.129, 0.135, 0.151, 1.0), atlas: (0.851, 0.9333, 0.9098))

        /// 暖象牙主字 `ink`：Dark `#F4F2EE` ↔ Light `#1A1612`
        static let ink = adaptive(light: (0.102, 0.086, 0.071, 1.0), dark: (0.957, 0.949, 0.933, 1.0), atlas: (0.0824, 0.2157, 0.2078))
        /// 中性温灰次字 `secondary`：Dark `#A9A8A6` ↔ Light `#6B6358`
        static let secondary = adaptive(light: (0.420, 0.388, 0.345, 1.0), dark: (0.663, 0.659, 0.651, 1.0), atlas: (0.2471, 0.3804, 0.3608))
        /// 浅灰三级字 `tertiary`：Dark `#78797C` ↔ Light `#A0978A`
        static let tertiary = adaptive(light: (0.627, 0.592, 0.541, 1.0), dark: (0.471, 0.475, 0.486, 1.0), atlas: (0.3451, 0.4784, 0.4627))

        /// 1pt 烟金细线 `hairline`：Dark `#2F3136` ↔ Light `#DDD5C7`
        static let hairline = adaptive(light: (0.867, 0.835, 0.780, 1.0), dark: (0.184, 0.192, 0.212, 1.0), atlas: (0.7333, 0.8314, 0.8078))
        /// 控件描边线 `border`：Dark `#3F4148` ↔ Light `#CEC4B2`
        static let border = adaptive(light: (0.808, 0.769, 0.698, 1.0), dark: (0.247, 0.255, 0.282, 1.0), atlas: (0.5765, 0.7059, 0.6784))

        /// 核心香槟锻金主行动色 `amber`：Dark `#DDB45E`（雅致古金，告别刺眼香蕉黄）↔ Light `#C98C22`
        static let amber = adaptive(light: (0.788, 0.549, 0.133, 1.0), dark: (0.867, 0.706, 0.369, 1.0), atlas: (0.4784, 0.8549, 0.7569))
        /// 锻金/黄铜胶囊专用高对比深墨字 `amberInk`：`#1A1205`（永不使用白字压金色！）
        static let amberInk = SwiftUI.Color(red: 0.102, green: 0.071, blue: 0.020)

        /// 拉丝古铜 `gold`（黄铜饰边、次强调、金属暗部）：Dark `#BD9852` ↔ Light `#9B772A`
        static let gold = adaptive(light: (0.608, 0.467, 0.165, 1.0), dark: (0.741, 0.596, 0.322, 1.0), atlas: (0.2078, 0.498, 0.451))
        /// 浅香槟高光金 `goldDeep`（大号数值、高亮描边、金属亮部）：Dark `#EDCE89` ↔ Light `#9E6910`
        static let goldDeep = adaptive(light: (0.620, 0.412, 0.063, 1.0), dark: (0.929, 0.808, 0.537, 1.0), atlas: (0.0353, 0.4039, 0.3608))

        /// 交互焦点色 `teal`（选中指示、开关激活、焦点链接 — 统一收口香槟古金系）
        static let teal = adaptive(light: (0.722, 0.478, 0.075, 1.0), dark: (0.867, 0.706, 0.369, 1.0), atlas: (0.0353, 0.4039, 0.3608))
        /// 高对比交互文字 `tealInk`
        static let tealInk = adaptive(light: (0.569, 0.361, 0.035, 1.0), dark: (0.910, 0.776, 0.486, 1.0), atlas: (0.0275, 0.3529, 0.3137))
        static let tealWash = adaptive(light: (0.788, 0.549, 0.133, 0.12), dark: (0.867, 0.706, 0.369, 0.14), atlas: (0.098, 0.4627, 0.4039))

        /// 选中态半透香槟玻璃底晕 `mark`（用于分段滑块与底栏透镜，彻底避免大面积实心黄块抢焦）
        static let mark = adaptive(light: (0.976, 0.933, 0.847, 1.0), dark: (0.867, 0.706, 0.369, 0.16), atlas: (0.7529, 0.9255, 0.8784))
        static let goldWash = adaptive(light: (0.788, 0.549, 0.133, 0.14), dark: (0.867, 0.706, 0.369, 0.18), atlas: (0.0863, 0.4706, 0.4078))

        /// 战棋语义色 1：战火朱锈（宣战、战火预警、高危破坏操作）：Dark `#EA7460` ↔ Light `#9E3629`
        static let cinnabar = adaptive(light: (0.620, 0.212, 0.161, 1.0), dark: (0.918, 0.455, 0.376, 1.0))
        static let cinnabarWash = adaptive(light: (0.620, 0.212, 0.161, 0.10), dark: (0.918, 0.455, 0.376, 0.16))

        /// 战棋语义色 2：天青玉（和平、联姻、海贸、正向增益）：Dark `#5DBCB1` ↔ Light `#266664`
        static let celadon = adaptive(light: (0.149, 0.400, 0.392, 1.0), dark: (0.365, 0.737, 0.694, 1.0), atlas: (0.1137, 0.3922, 0.3647))
        static let celadonWash = adaptive(light: (0.149, 0.400, 0.392, 0.11), dark: (0.365, 0.737, 0.694, 0.16))

        /// Brass Fretlight 扩展标签与工具色：海青芯片 / 铜棕芯片 / 锈红芯片 / 实用钴蓝工具钮
        static let chipTeal = SwiftUI.Color(red: 0.243, green: 0.486, blue: 0.541)
        static let chipBronze = SwiftUI.Color(red: 0.541, green: 0.416, blue: 0.243)
        static let chipRust = SwiftUI.Color(red: 0.561, green: 0.294, blue: 0.231)
        static let cobalt = SwiftUI.Color(red: 0.122, green: 0.435, blue: 0.922)

        /// 深色/红底按钮上的恒定高对比暖象牙前景色 `#FBF8F2`
        static let onAccent = SwiftUI.Color(red: 0.984, green: 0.973, blue: 0.949)
        /// 语义彩底前景色（`Theme.seal` / `Theme.jade` / `Theme.tealInk` 实心按钮与徽章专用）：
        /// 浅色与青碧主题底色偏深用暖象牙 `#FBF8F2`，深色烟墨金底色偏亮用深墨 `#1A1205`，三套主题全线 ≥5.3:1 对比度。
        static let onSemanticFill = adaptive(light: (0.984, 0.973, 0.949, 1.0), dark: (0.102, 0.071, 0.020, 1.0))
        /// 地图预览/史画上恒定深暖黑压底幕色 `#1A1205`（双主题恒深，防止深色模式下 `Theme.ink` 反白导致白底白字）
        static let mapScrim = amberInk
        /// Solid actions need a dark ground in all themes for the fixed light ink.
        static let commandSurface = adaptive(light: (0.145, 0.314, 0.282, 1.0), dark: (0.205, 0.365, 0.325, 1.0), atlas: (0.055, 0.325, 0.290))

        /// 舆图悬浮烟黑玄玻璃舱（叠加 `.ultraThinMaterial`）：微透舆图天光 + 顶部香槟拉丝高光边
        static let hudSurface = adaptive(light: (0.984, 0.973, 0.949, 0.88), dark: (0.075, 0.078, 0.090, 0.78), atlas: (0.9529, 0.9843, 0.9765))
        static let hudBorder = adaptive(light: (0.847, 0.812, 0.749, 0.95), dark: (0.267, 0.275, 0.302, 0.84), atlas: (0.5529, 0.749, 0.7059))
        static let hudHighlight = adaptive(light: (1.0, 1.0, 1.0, 0.92), dark: (0.929, 0.808, 0.537, 0.30), atlas: (1.0, 1.0, 1.0))
        static let obsidianMistEdge = adaptive(light: (0.788, 0.549, 0.133, 0.06), dark: (0.867, 0.706, 0.369, 0.10), atlas: (0.098, 0.4118, 0.3333))

        /// 锻打金属主按钮专用高光/暗部端色（保证三套主题全渐变区间配 `amberInk` 均 ≥ 5.47:1）
        private static let metallicHighlight = adaptive(
            light: (0.886, 0.690, 0.255, 1.0),
            dark: (0.929, 0.808, 0.537, 1.0),
            atlas: (0.620, 0.910, 0.835)
        )
        private static let metallicShadow = adaptive(
            light: (0.730, 0.502, 0.118, 1.0),
            dark: (0.741, 0.596, 0.322, 1.0),
            atlas: (0.355, 0.755, 0.665)
        )
        /// 锻打香槟古金主操作金属渐变（仅授予每屏唯一核心主按钮，三主题亮暗两端配 `amberInk` 全线 5.47–13.20:1）
        static let goldMetallicGradient = LinearGradient(
            colors: [metallicHighlight, amber, metallicShadow],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        /// 卡片与胶囊顶部微高光斜边描边（用 1pt 光学折边替代死板纯平灰框）
        static let cardTopRim = LinearGradient(
            colors: [hudHighlight.opacity(0.62), hairline, hairline.opacity(0.72)],
            startPoint: .top,
            endPoint: .bottom
        )
        /// 选中态半透香槟镜片描边
        static let selectedGlassRim = LinearGradient(
            colors: [goldDeep.opacity(0.72), gold.opacity(0.30)],
            startPoint: .top,
            endPoint: .bottom
        )

        /// 阴影纪律：Brass Fretlight 深色严格零脏影（靠 1pt `#2D2924` 发丝线分层），浅色仅极轻微投影
        static let shadowSoft = adaptive(light: (0.102, 0.086, 0.071, 0.05), dark: (0.0, 0.0, 0.0, 0.0))
        static let shadowLift = adaptive(light: (0.102, 0.086, 0.071, 0.09), dark: (0.0, 0.0, 0.0, 0.32))

        /// UIKit 离线渲染器适配色（含青碧舆图第三主题分支）
        static let inkUIColor = adaptiveUI(light: (0.102, 0.086, 0.071, 0.95), dark: (0.961, 0.941, 0.906, 0.95), atlas: (0.0824, 0.2157, 0.2078))
        static let paperOutlineUIColor = adaptiveUI(light: (0.965, 0.945, 0.910, 0.94), dark: (0.043, 0.039, 0.031, 0.94), atlas: (0.9686, 0.9843, 0.9804))

        /// 按 WCAG 2.1 sRGB 相对亮度计算实际对比度（无 `pow` 重载歧义，兼容 P3 广色域夹紧）。
        private static func relativeLuminance(of color: SwiftUI.Color) -> Double? {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) else {
                return nil
            }
            func lin(_ v: CGFloat) -> Double {
                let c = min(1.0, max(0.0, Double(v)))
                return c <= 0.03928 ? c / 12.92 : c * (c * (c * 0.305306011 + 0.682171111) + 0.012522878)
            }
            return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
        }

        private static func contrastRatio(_ l1: Double, _ l2: Double) -> Double {
            (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
        }

        private static let onAccentLuminance: Double = 0.9462
        private static let amberInkLuminance: Double = 0.00795

        /// 任意自选国色底面上的高对比前景色与中灰稳底方案：
        /// 先按实际 WCAG 对比度择优；若两种墨色均低于 4.5:1（如 `#737373`–`#7C7C7C` 中灰段），返回恒深底衬 `mapScrim(0.88)` 配 `onAccent`（合成 ≥ 12.5:1）。
        static func contrastBadge(on color: SwiftUI.Color, minimumRatio: Double = 4.5) -> (ink: SwiftUI.Color, plate: SwiftUI.Color?) {
            guard let lum = relativeLuminance(of: color) else {
                return (onAccent, mapScrim.opacity(0.88))
            }
            let lightCR = contrastRatio(onAccentLuminance, lum)
            let darkCR = contrastRatio(amberInkLuminance, lum)
            if max(lightCR, darkCR) >= minimumRatio {
                return (lightCR >= darkCR ? onAccent : amberInk, nil)
            }
            return (onAccent, mapScrim.opacity(0.88))
        }

        /// 任意自选国色底面上的高对比前景色（按实际对比度选择暖象牙或深墨；需覆盖中灰段时配合 `contrastBadge(on:)` 或独立色样）
        static func contrastInk(on color: SwiftUI.Color) -> SwiftUI.Color {
            guard let lum = relativeLuminance(of: color) else {
                return onAccent
            }
            let lightCR = contrastRatio(onAccentLuminance, lum)
            let darkCR = contrastRatio(amberInkLuminance, lum)
            return lightCR >= darkCR ? onAccent : amberInk
        }

        static func uiColor(_ rgb: RGB, alpha: CGFloat = 1.0) -> UIColor {
            UIColor(red: CGFloat(rgb.r), green: CGFloat(rgb.g), blue: CGFloat(rgb.b), alpha: alpha)
        }

        static func seaColor(_ ocean: String) -> SwiftUI.Color {
            let c = MapPalette.ocean(ocean).deep
            return SwiftUI.Color(red: Double(c.r), green: Double(c.g), blue: Double(c.b))
        }
    }

    // MARK: - 2. 台湾楷体。数字与标点共用原字库的半角字宽，不跨字形压缩。

    enum Typography {
        static func serif(_ size: CGFloat) -> SwiftUI.Font {
            .custom(fontName, size: max(12.5, size + (size <= 16 ? 0.6 : 0.3)))
        }

        static func numeral(_ size: CGFloat) -> SwiftUI.Font {
            .custom(fontName, size: max(11.5, size + 0.5))
        }

        /// Retain the old call-site name so the same face applies throughout older pages.
        static func sans(_ size: CGFloat) -> SwiftUI.Font { kai(size) }

        static func kai(_ size: CGFloat) -> SwiftUI.Font {
            .custom(fontName, size: max(11.5, size + (size < 15 ? 0.8 : 0.3)))
        }

        /// 权威字号角色
        static var dropCap: SwiftUI.Font { numeral(42) }
        static var bookTitle: SwiftUI.Font { serif(28) }
        static var figure: SwiftUI.Font { numeral(28) }
        static var section: SwiftUI.Font { serif(20) }
        static var navTitle: SwiftUI.Font { serif(18.5) }
        static var reading: SwiftUI.Font { sans(14.5) }
        static let body: SwiftUI.Font = sans(14.0)
        static let label: SwiftUI.Font = kai(13.0)
        static let meta: SwiftUI.Font = sans(11.8)
        static let tab: SwiftUI.Font = kai(11.2)
    }

    // MARK: - 3. 统一几何圆角（Brass Fretlight 18pt 浮卡 + 胶囊主行动钮）

    enum Radius {
        /// 轻标签与分段滑块
        static let chip: CGFloat = 10
        /// 标准浮卡（`DESIGN.md`: `card: 18px`）
        static let card: CGFloat = 18
        /// 横幅与提示卡（`DESIGN.md`: `banner: 16px`）
        static let note: CGFloat = 16
        /// 常规输入与次级控件
        static let control: CGFloat = 12
        /// 地图悬浮工具条与底坞（流线胶囊舱）
        static let hud: CGFloat = 22
        /// 底部抽屉与侧栏外缘
        static let sheet: CGFloat = 24
    }

    // MARK: - 4. 间距、基准线与触控安全网格（Layout, Spacing & Rhythm）

    enum Space {
        static let readingMargin: CGFloat = 20
        static let pageMargin: CGFloat = 16
        static let hudInset: CGFloat = 12
        static let navHeight: CGFloat = 48
        static let dockHeight: CGFloat = 52
        static let topBarHeight: CGFloat = 42
        static let rowHeight: CGFloat = 54
        static let pillHeight: CGFloat = 50
        static let emblemToTitle: CGFloat = 32
        static let sectionGap: CGFloat = 22
        static let stackGap: CGFloat = 12
        static let cardPadding: CGFloat = 16
        static let rowPadV: CGFloat = 13
        static let iconGutter: CGFloat = 24
        static let minTouch: CGFloat = 44
        static let hairline: CGFloat = 1.0
        static let ruleAccent: CGFloat = 3.0
    }
}
