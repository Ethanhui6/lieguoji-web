import SwiftUI
import UIKit
import LieguojiCore

/// 《列国纪》唯一视觉 Token 真相源（1:1 映射根目录 `DESIGN.md` · Gilt Frontispiece）。
/// - 浅色（`vellum` · 金线宣卷）：纯白书页 `#FFFFFF`、栏底 `#F8F8F6`、柔炭墨 `#3A3F42`、1pt 淡金线 `#C8BB93`、交互青 `#62A5C0`（小字 `#2E6A83`）、淡金底晕 `#F3ECD3`。
/// - 深色（`obsidian` · 青岩金卷）：深岩书页 `#141516`、暗栏 `#1B1C1D`、暖象牙 `#E6E4DE`、暗淡金线 `#A99C74`、暗交互青 `#7DBAD3`、暗金底晕 `#3A3524`，零脏黑投影。
/// - 战棋克制语义色：仅保留牛血暗朱砂（`cinnabar`）承载战事/宣战/高危破坏，克制青玉（`celadon`）承载和平/通航。
enum GiltTokens {
    static let fontName = "TW-Kai-98_1"

    private static func adaptive(
        light l: (CGFloat, CGFloat, CGFloat, CGFloat),
        dark d: (CGFloat, CGFloat, CGFloat, CGFloat)
    ) -> SwiftUI.Color {
        SwiftUI.Color(uiColor: UIColor { traits in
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

    // MARK: - 1. 色彩体系（Color Palette & Roles）

    enum Palette {
        /// 书页纯面 `canvas`：Light `#FFFFFF` ↔ Dark `#141516`
        static let canvas = adaptive(light: (1.0, 1.0, 1.0, 1.0), dark: (0.078, 0.082, 0.086, 1.0))
        /// 栏底与按压反馈面 `bar`：Light `#F8F8F6` ↔ Dark `#1B1C1D`
        static let bar = adaptive(light: (0.973, 0.973, 0.965, 1.0), dark: (0.106, 0.110, 0.114, 1.0))
        /// 浅阶纸衬：Light `#FCFCFA` ↔ Dark `#18191B`
        static let surfaceRaised = adaptive(light: (0.988, 0.988, 0.980, 1.0), dark: (0.094, 0.098, 0.106, 1.0))
        /// 次级凹槽底衬：Light `#F2F1EC` ↔ Dark `#222426`
        static let wash = adaptive(light: (0.949, 0.945, 0.925, 1.0), dark: (0.133, 0.141, 0.149, 1.0))

        /// 柔炭主墨 `ink`：Light `#3A3F42` (10.6:1) ↔ Dark `#E6E4DE`
        static let ink = adaptive(light: (0.227, 0.247, 0.259, 1.0), dark: (0.902, 0.894, 0.871, 1.0))
        /// 次级墨 `secondary`：Light `#6F7578` (4.8:1) ↔ Dark `#A4A6A4`
        static let secondary = adaptive(light: (0.435, 0.459, 0.471, 1.0), dark: (0.643, 0.651, 0.643, 1.0))
        /// 三级墨 `tertiary`：Light `#9C9FA0` ↔ Dark `#6E7172`
        static let tertiary = adaptive(light: (0.612, 0.624, 0.627, 1.0), dark: (0.431, 0.443, 0.447, 1.0))

        /// 1pt 刊印分割线 `hairline`：Light `#E3E2DD` ↔ Dark `#2C2D2E`
        static let hairline = adaptive(light: (0.890, 0.886, 0.867, 1.0), dark: (0.173, 0.176, 0.180, 1.0))
        /// 控件描边线：Light `#D1CFC9` ↔ Dark `#393B3D`
        static let border = adaptive(light: (0.820, 0.814, 0.790, 1.0), dark: (0.224, 0.231, 0.239, 1.0))

        /// 1pt 纯线淡金 `gold`（仅作盾徽、发丝线、唯一空心卡框与过往柱条；严禁作实心按钮底或投影）：Light `#C8BB93` ↔ Dark `#A99C74`
        static let gold = adaptive(light: (0.784, 0.733, 0.576, 1.0), dark: (0.663, 0.612, 0.455, 1.0))
        /// 深哑金 `gold-deep`（2pt 进度刻线、小号金字与微标）：Light `#A8996A` ↔ Dark `#C8BB93`
        static let goldDeep = adaptive(light: (0.659, 0.600, 0.416, 1.0), dark: (0.784, 0.733, 0.576, 1.0))

        /// 交互青 `teal`（选中底线、亮弧、当日柱条、箭头符号）：Light `#62A5C0` ↔ Dark `#7DBAD3`
        static let teal = adaptive(light: (0.384, 0.647, 0.753, 1.0), dark: (0.490, 0.729, 0.827, 1.0))
        /// 高对比交互青字色（确保小字号链接 ≥ 4.5:1 可读）：Light `#2E6A83` ↔ Dark `#8AC6DF`
        static let tealInk = adaptive(light: (0.180, 0.416, 0.514, 1.0), dark: (0.541, 0.776, 0.875, 1.0))
        static let tealWash = adaptive(light: (0.384, 0.647, 0.753, 0.10), dark: (0.490, 0.729, 0.827, 0.16))

        /// 淡金荧光底晕 `mark`（替代加粗与厚重色块的典籍强调）：Light `#F3ECD3` ↔ Dark `#3A3524`
        static let mark = adaptive(light: (0.953, 0.925, 0.827, 1.0), dark: (0.227, 0.208, 0.141, 1.0))
        static let goldWash = adaptive(light: (0.953, 0.925, 0.827, 0.72), dark: (0.227, 0.208, 0.141, 0.68))

        /// 战棋克制语义色 1：牛血暗朱砂（仅限宣战、战火预警、高危破坏操作，对比度 > 6.5:1）：Light `#8A2B26` ↔ Dark `#C45A50`
        static let cinnabar = adaptive(light: (0.541, 0.169, 0.149, 1.0), dark: (0.769, 0.353, 0.314, 1.0))
        static let cinnabarWash = adaptive(light: (0.541, 0.169, 0.149, 0.08), dark: (0.769, 0.353, 0.314, 0.16))

        /// 战棋克制语义色 2：青玉（和平、通航、正向增益）：Light `#2F5D4E` ↔ Dark `#66A891`
        static let celadon = adaptive(light: (0.184, 0.365, 0.306, 1.0), dark: (0.400, 0.659, 0.569, 1.0))
        static let celadonWash = adaptive(light: (0.184, 0.365, 0.306, 0.09), dark: (0.400, 0.659, 0.569, 0.15))

        /// 强调实心底上的恒定高对比暖象牙前景色 `#FBF9F4`
        static let onAccent = SwiftUI.Color(red: 0.984, green: 0.976, blue: 0.957)

        /// 舆图悬浮轻薄书页玻璃（叠加 `.ultraThinMaterial`）：浅色纯净纸霜 ↔ 深色青岩冷雾零脏影
        static let hudSurface = adaptive(light: (0.996, 0.996, 0.992, 0.88), dark: (0.078, 0.082, 0.088, 0.82))
        static let hudBorder = adaptive(light: (0.865, 0.858, 0.835, 0.94), dark: (0.902, 0.894, 0.871, 0.14))
        static let hudHighlight = adaptive(light: (1.0, 1.0, 1.0, 0.92), dark: (1.0, 1.0, 1.0, 0.16))
        static let obsidianMistEdge = adaptive(light: (0.784, 0.733, 0.576, 0.0), dark: (0.267, 0.337, 0.392, 0.18))

        /// 轻影约束：浅色仅保留 5%–8% 柔雾纸影（Note Card / 地图浮条）；深色严格零脏影
        static let shadowSoft = adaptive(light: (0.0, 0.0, 0.0, 0.045), dark: (0.0, 0.0, 0.0, 0.0))
        static let shadowLift = adaptive(light: (0.0, 0.0, 0.0, 0.075), dark: (0.0, 0.0, 0.0, 0.0))

        /// UIKit 离线渲染器适配色
        static let inkUIColor = adaptiveUI(light: (0.227, 0.247, 0.259, 0.94), dark: (0.902, 0.894, 0.871, 0.94))
        static let paperOutlineUIColor = adaptiveUI(light: (0.973, 0.973, 0.965, 0.94), dark: (0.078, 0.082, 0.086, 0.94))

        static func uiColor(_ rgb: RGB, alpha: CGFloat = 1.0) -> UIColor {
            UIColor(red: CGFloat(rgb.r), green: CGFloat(rgb.g), blue: CGFloat(rgb.b), alpha: alpha)
        }

        static func seaColor(_ ocean: String) -> SwiftUI.Color {
            let c = MapPalette.ocean(ocean).deep
            return SwiftUI.Color(red: Double(c.r), green: Double(c.g), blue: Double(c.b))
        }
    }

    // MARK: - 2. 典籍字阶（Typography — 全站纯正楷 TW-Kai-98_1）

    enum Typography {
        static func serif(_ size: CGFloat) -> SwiftUI.Font {
            let boost: CGFloat = size <= 15 ? 1.0 : (size <= 20 ? 0.6 : 0.4)
            return .custom(fontName, size: max(12.2, size + boost))
        }

        static func numeral(_ size: CGFloat) -> SwiftUI.Font {
            let boost: CGFloat = size <= 11.5 ? 1.2 : (size <= 14 ? 0.6 : 0.2)
            return .custom(fontName, size: max(11.6, size + boost))
        }

        static func sans(_ size: CGFloat) -> SwiftUI.Font {
            let boost: CGFloat = size <= 11.5 ? 1.5 : (size <= 13.5 ? 1.2 : (size <= 15.5 ? 0.85 : 0.45))
            return .custom(fontName, size: max(11.8, size + boost))
        }

        static func kai(_ size: CGFloat) -> SwiftUI.Font {
            let boost: CGFloat = size <= 13 ? 1.1 : 0.5
            return .custom(fontName, size: max(12.0, size + boost))
        }

        /// 对应 `DESIGN.md` 权威 8 阶字号角色
        static var dropCap: SwiftUI.Font { numeral(54) }
        static var bookTitle: SwiftUI.Font { serif(23) }
        static var figure: SwiftUI.Font { numeral(28) }
        static var section: SwiftUI.Font { serif(18) }
        static var navTitle: SwiftUI.Font { serif(17) }
        static var reading: SwiftUI.Font { serif(15.5) }
        static let body: SwiftUI.Font = sans(15.0)
        static let label: SwiftUI.Font = sans(13.5)
        static let meta: SwiftUI.Font = sans(12.5)
        static let tab: SwiftUI.Font = kai(10.5)
    }

    // MARK: - 3. 统一几何圆角（Squared Architectural Radii — 告别满屏大胶囊与 20pt 浮岛）

    enum Radius {
        /// 标签、金线重点卡、分段内滑块（`DESIGN.md`: `card: 4px`）
        static let chip: CGFloat = 4
        static let card: CGFloat = 4
        /// 批注卡、输入框、常规按钮（`DESIGN.md`: `note-card: 6px`）
        static let note: CGFloat = 6
        static let control: CGFloat = 6
        /// 地图悬浮工具条、微操指挥条、图层弹出盘（收敛利落，与内页 4–6pt 和谐同族）
        static let hud: CGFloat = 8
        /// 底部抽屉与横屏侧栏外缘
        static let sheet: CGFloat = 18
    }

    // MARK: - 4. 间距、基准线与触控安全网格（Layout, Spacing & Rhythm）

    enum Space {
        /// 卷首阅读页双侧留白（窄屏自动收敛，标准屏贴近 `DESIGN.md` 30pt 呼吸感）
        static let readingMargin: CGFloat = 24
        /// 常规抽屉与列表页双侧统一基线
        static let pageMargin: CGFloat = 20
        /// 地图浮条边缘安全距
        static let hudInset: CGFloat = 12
        /// 统一导航栏高度（`DESIGN.md`: `nav-height: 46px`）
        static let navHeight: CGFloat = 46
        /// 竖屏底部导航栏高度
        static let dockHeight: CGFloat = 48
        /// 地图顶栏高度（严格 ≥ 42pt，内置 44pt 触控区）
        static let topBarHeight: CGFloat = 42
        /// 书架行最小高度（`DESIGN.md`: `row-height: 60px` 移动端适配）
        static let rowHeight: CGFloat = 56
        /// 卷首盾徽到书名留白
        static let emblemToTitle: CGFloat = 44
        /// 节间呼吸距（`DESIGN.md`: `section-gap: 26px`）
        static let sectionGap: CGFloat = 24
        static let stackGap: CGFloat = 12
        static let cardPadding: CGFloat = 16
        static let rowPadV: CGFloat = 13
        static let iconGutter: CGFloat = 24
        /// Apple HIG 最小触控热区
        static let minTouch: CGFloat = 44
        /// 1pt 发丝线与 2pt 强调刻线
        static let hairline: CGFloat = 0.9
        static let ruleAccent: CGFloat = 2.0
    }
}
