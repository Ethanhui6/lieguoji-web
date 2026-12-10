import SwiftUI
import UIKit
import LieguojiCore

/// 《列国纪》唯一视觉 Token 真相源（1:1 映射根目录 `DESIGN.md` · Brass Fretlight 曜金玄案）。
/// - 深色默认（`obsidian` · 曜金玄案）：暖黑玄案 `#0B0A08`、炭黑浮卡 `#151311`、抬升面 `#1F1C18`、1pt 炭金细线 `#2D2924`、
///   琥珀亮金主操作 `#F2B03D`（恒配 `#1A1205` 深琥珀墨字）、古铜次强调 `#C9A24D`、暖象牙正文 `#F5F0E7`、温石次文 `#A69E91`。
/// - 浅色伴生（`vellum` · 暖宣古卷）：暖羊皮底 `#F6F1E8`、素白浮卡 `#FFFFFF`、暖米抬升 `#EDE6DA`、1pt 暖灰细线 `#DDD5C7`、
///   鎏金主操作 `#E09A1F`（恒配 `#1A1205` 深墨字）、古铜 `#A9832F`、玄炭正文 `#1A1612`。
/// - 战棋语义色：朱锈战火（`cinnabar`）、海青通航（`celadon`）、古铜经贸（`chipBronze`）、实用钴蓝（`cobalt`）。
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

    // MARK: - 1. 色彩体系（Brass Fretlight Color Palette & Roles）

    enum Palette {
        /// 主画布底面 `canvas`：Dark `#0B0A08` ↔ Light `#F6F1E8`
        static let canvas = adaptive(light: (0.965, 0.945, 0.910, 1.0), dark: (0.043, 0.039, 0.031, 1.0))
        /// 栏底与导航底面 `bar`：Dark `#12100E` ↔ Light `#FBF8F2`
        static let bar = adaptive(light: (0.984, 0.973, 0.949, 1.0), dark: (0.071, 0.063, 0.055, 1.0))
        /// 标准浮卡面 `surfaceRaised`：Dark `#151311` ↔ Light `#FFFFFF`
        static let surfaceRaised = adaptive(light: (1.0, 1.0, 1.0, 1.0), dark: (0.082, 0.075, 0.067, 1.0))
        /// 抬升/凹槽控件面 `wash`：Dark `#1F1C18` ↔ Light `#EDE6DA`
        static let wash = adaptive(light: (0.929, 0.902, 0.855, 1.0), dark: (0.122, 0.110, 0.094, 1.0))

        /// 暖象牙主字 `ink`：Dark `#F5F0E7` ↔ Light `#1A1612`
        static let ink = adaptive(light: (0.102, 0.086, 0.071, 1.0), dark: (0.961, 0.941, 0.906, 1.0))
        /// 暖石次字 `secondary`：Dark `#A69E91` ↔ Light `#6B6358`
        static let secondary = adaptive(light: (0.420, 0.388, 0.345, 1.0), dark: (0.651, 0.620, 0.569, 1.0))
        /// 浅石三级字 `tertiary`：Dark `#6E675D` ↔ Light `#A0978A`
        static let tertiary = adaptive(light: (0.627, 0.592, 0.541, 1.0), dark: (0.431, 0.404, 0.365, 1.0))

        /// 1pt 炭金细线 `hairline`：Dark `#2D2924` ↔ Light `#DDD5C7`
        static let hairline = adaptive(light: (0.867, 0.835, 0.780, 1.0), dark: (0.176, 0.161, 0.141, 1.0))
        /// 控件描边线 `border`：Dark `#3C362E` ↔ Light `#CEC4B2`
        static let border = adaptive(light: (0.808, 0.769, 0.698, 1.0), dark: (0.235, 0.212, 0.180, 1.0))

        /// 核心琥珀亮金主行动色 `amber`：Dark `#F2B03D` ↔ Light `#E09A1F`
        static let amber = adaptive(light: (0.878, 0.604, 0.122, 1.0), dark: (0.949, 0.690, 0.239, 1.0))
        /// 琥珀/黄铜胶囊专用高对比深墨字 `amberInk`：`#1A1205`（永不使用白字压琥珀！）
        static let amberInk = SwiftUI.Color(red: 0.102, green: 0.071, blue: 0.020)

        /// 古铜次金 `gold`（黄铜饰边、辅助胶囊、数据增量）：Dark `#C9A24D` ↔ Light `#A9832F`
        static let gold = adaptive(light: (0.663, 0.514, 0.184, 1.0), dark: (0.788, 0.635, 0.302, 1.0))
        /// 亮琥珀强调金 `goldDeep`（大号数值、进度线、选中标）：Dark `#F2B03D` ↔ Light `#B6780E`
        static let goldDeep = adaptive(light: (0.714, 0.471, 0.055, 1.0), dark: (0.949, 0.690, 0.239, 1.0))

        /// 交互焦点色 `teal`（选中指示、开关激活、焦点链接 — 统一归口 Brass Fretlight 琥珀金系）：Dark `#F2B03D` ↔ Light `#C78110`
        static let teal = adaptive(light: (0.780, 0.506, 0.063, 1.0), dark: (0.949, 0.690, 0.239, 1.0))
        /// 高对比交互文字 `tealInk`：Dark `#F2B03D` ↔ Light `#9B6106`
        static let tealInk = adaptive(light: (0.608, 0.380, 0.024, 1.0), dark: (0.949, 0.690, 0.239, 1.0))
        static let tealWash = adaptive(light: (0.878, 0.604, 0.122, 0.13), dark: (0.949, 0.690, 0.239, 0.15))

        /// 选中态暖铜底晕 `mark`：Dark `#2A2215` ↔ Light `#FBF0D9`
        static let mark = adaptive(light: (0.984, 0.941, 0.851, 1.0), dark: (0.165, 0.133, 0.082, 1.0))
        static let goldWash = adaptive(light: (0.878, 0.604, 0.122, 0.16), dark: (0.788, 0.635, 0.302, 0.18))

        /// 战棋语义色 1：战火朱锈（宣战、战火预警、高危破坏操作）：Dark `#EA7460`（暖黑玄案上高可读）↔ Light `#9E3629`
        static let cinnabar = adaptive(light: (0.620, 0.212, 0.161, 1.0), dark: (0.918, 0.455, 0.376, 1.0))
        static let cinnabarWash = adaptive(light: (0.620, 0.212, 0.161, 0.10), dark: (0.918, 0.455, 0.376, 0.18))

        /// 战棋语义色 2：海青（和平、海贸、正向增益 — Brass Fretlight `chip-teal`）：Dark `#4CA3B0` ↔ Light `#2F6976`
        static let celadon = adaptive(light: (0.184, 0.412, 0.463, 1.0), dark: (0.298, 0.639, 0.690, 1.0))
        static let celadonWash = adaptive(light: (0.184, 0.412, 0.463, 0.11), dark: (0.298, 0.639, 0.690, 0.17))

        /// Brass Fretlight 扩展标签与工具色：海青芯片 / 铜棕芯片 / 锈红芯片 / 实用钴蓝工具钮
        static let chipTeal = SwiftUI.Color(red: 0.243, green: 0.486, blue: 0.541)
        static let chipBronze = SwiftUI.Color(red: 0.541, green: 0.416, blue: 0.243)
        static let chipRust = SwiftUI.Color(red: 0.561, green: 0.294, blue: 0.231)
        static let cobalt = SwiftUI.Color(red: 0.122, green: 0.435, blue: 0.922)

        /// 深色/红底按钮上的恒定高对比暖象牙前景色 `#FBF8F2`
        static let onAccent = SwiftUI.Color(red: 0.984, green: 0.973, blue: 0.949)
        /// 地图预览/史画上恒定深暖黑压底幕色 `#1A1205`（双主题恒深，防止深色模式下 `Theme.ink` 反白导致白底白字）
        static let mapScrim = amberInk

        /// 舆图悬浮暖黑玄玻璃舱（叠加 `.ultraThinMaterial`）：深色曜黑半透 + 1pt 炭金细线 / 浅色暖宣霜玻璃
        static let hudSurface = adaptive(light: (0.984, 0.973, 0.949, 0.90), dark: (0.071, 0.063, 0.055, 0.86))
        static let hudBorder = adaptive(light: (0.847, 0.812, 0.749, 0.95), dark: (0.235, 0.212, 0.180, 0.92))
        static let hudHighlight = adaptive(light: (1.0, 1.0, 1.0, 0.90), dark: (0.788, 0.635, 0.302, 0.24))
        static let obsidianMistEdge = adaptive(light: (0.878, 0.604, 0.122, 0.06), dark: (0.949, 0.690, 0.239, 0.11))

        /// 阴影纪律：Brass Fretlight 深色严格零脏影（靠 1pt `#2D2924` 发丝线分层），浅色仅极轻微投影
        static let shadowSoft = adaptive(light: (0.102, 0.086, 0.071, 0.05), dark: (0.0, 0.0, 0.0, 0.0))
        static let shadowLift = adaptive(light: (0.102, 0.086, 0.071, 0.09), dark: (0.0, 0.0, 0.0, 0.32))

        /// UIKit 离线渲染器适配色
        static let inkUIColor = adaptiveUI(light: (0.102, 0.086, 0.071, 0.95), dark: (0.961, 0.941, 0.906, 0.95))
        static let paperOutlineUIColor = adaptiveUI(light: (0.965, 0.945, 0.910, 0.94), dark: (0.043, 0.039, 0.031, 0.94))

        static func uiColor(_ rgb: RGB, alpha: CGFloat = 1.0) -> UIColor {
            UIColor(red: CGFloat(rgb.r), green: CGFloat(rgb.g), blue: CGFloat(rgb.b), alpha: alpha)
        }

        static func seaColor(_ ocean: String) -> SwiftUI.Color {
            let c = MapPalette.ocean(ocean).deep
            return SwiftUI.Color(red: Double(c.r), green: Double(c.g), blue: Double(c.b))
        }
    }

    // MARK: - 2. 字阶（Typography — 全站纯正楷 TW-Kai-98_1）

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

        /// 对应 `DESIGN.md` Brass Fretlight 权威字号角色
        static var dropCap: SwiftUI.Font { numeral(46) }
        static var bookTitle: SwiftUI.Font { serif(28) }
        static var figure: SwiftUI.Font { numeral(32) }
        static var section: SwiftUI.Font { serif(20) }
        static var navTitle: SwiftUI.Font { serif(18) }
        static var reading: SwiftUI.Font { serif(15.5) }
        static let body: SwiftUI.Font = sans(15.0)
        static let label: SwiftUI.Font = sans(13.5)
        static let meta: SwiftUI.Font = sans(12.5)
        static let tab: SwiftUI.Font = kai(10.5)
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
