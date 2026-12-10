import SwiftUI
import UIKit

// MARK: - 1. Stringers 60fps 动效库权威物理弹簧曲线（实采自 stringers.io/motion/code/swiftui/*.swift）

/// 全站唯一 SwiftUI 动效与物理弹簧定义（替代历史多代重复曲线，全部可打断、零拖尾、尊重无障碍降动效）。
enum GiltMotion {
    /// 按钮按下轻压缩（来源：`music-player-micro-controls` / `elastic-quantity-stepper`）
    static let pressDown = Animation.easeOut(duration: 0.09)
    /// 常规按钮松手弹簧回弹（来源：`shared-element-card-expand` / `contextual-quick-action-popover`）
    static let pressSpring = Animation.spring(response: 0.24, dampingFraction: 0.72)
    /// 主操作 / 落印按钮饱满回弹（来源：`music-player-micro-controls`）
    static let primarySpring = Animation.spring(response: 0.34, dampingFraction: 0.64)
    /// 书架行 / 列表行回弹（来源：`editorial-gallery-drawer`）
    static let rowSpring = Animation.spring(response: 0.30, dampingFraction: 0.82)

    /// 数量步进器弹性滚数与复位（来源：`elastic-quantity-stepper`）
    static let stepperRoll = Animation.spring(response: 0.38, dampingFraction: 0.82)
    static let stepperSettle = Animation.spring(response: 0.40, dampingFraction: 0.80)

    /// 分段器 / 页签下划线与滑块弹簧（跟手微弹，快切不抽搐）
    static let segmentSlide = Animation.spring(response: 0.34, dampingFraction: 0.80)

    /// 多档位底部抽屉吸附与落稳（来源：`multi-detent-spring-sheet`）
    static let sheetSnap = Animation.spring(response: 0.42, dampingFraction: 0.84)
    static let sheetDrop = Animation.spring(response: 0.44, dampingFraction: 0.86)

    /// 卡片展开 / 收起与页内子页转场（来源：`shared-element-card-expand`）
    static let cardOpen = Animation.spring(response: 0.42, dampingFraction: 0.84)
    static let cardClose = Animation.spring(response: 0.38, dampingFraction: 0.86)
    static let pagePush = Animation.spring(response: 0.40, dampingFraction: 0.86)

    /// 居中缩放模态弹窗（来源：`blur-scale-modal-dialog`）
    static let modalPresent = Animation.spring(response: 0.52, dampingFraction: 0.68)
    static let modalDismiss = Animation.smooth(duration: 0.36)

    /// 悬浮通知与史事灵动横幅（来源：`dynamic-pill-toast-notification`）
    static let toastExpand = Animation.spring(response: 0.42, dampingFraction: 0.62)
    static let toastCollapse = Animation.spring(response: 0.30, dampingFraction: 0.70)

    /// 地图浮层 / 图层盘 / 微操指挥条（来源：`contextual-quick-action-popover`）
    static let popoverOpen = Animation.spring(response: 0.36, dampingFraction: 0.80)
    static let popoverClose = Animation.easeOut(duration: 0.13)

    /// 侧滑快捷操作弹性行（来源：`swipe-to-action-spring-row`）
    static let swipeSpring = Animation.spring(response: 0.36, dampingFraction: 0.80)

    /// 8pt 刊印柱状图弹性生长（来源：`interactive-mini-bar-chart-morph`）
    static let chartBar = Animation.spring(response: 0.58, dampingFraction: 0.64)
    static let chartUI = Animation.spring(response: 0.46, dampingFraction: 0.80)

    /// 长按蓄力按钮中途松手回弹（来源：`hold-to-confirm-fill-button`）
    static let holdRebound = Animation.spring(response: 0.42, dampingFraction: 0.58)

    /// 六向径向轮盘绽放与扇区磁吸（来源：`aurora-radial-pie-menu`）
    static let radialBloom = Animation.spring(response: 0.32, dampingFraction: 0.74)
    static let radialSnap = Animation.spring(response: 0.22, dampingFraction: 0.78)

    /// 纯色/透明度轻量渐变与镜头呼吸
    static let fade = Animation.easeOut(duration: 0.15)
    static let breathe = Animation.spring(response: 0.48, dampingFraction: 0.88)

    /// 阶梯入场延迟（最多 10 项封顶，防末项滞后）
    static func stagger(_ index: Int, step: Double = 0.024) -> Double {
        Double(min(max(0, index), 10)) * step
    }
}

// MARK: - 2. 统一触觉反馈调度器（带 50ms 防重震窗口，与既有 `GameFeel.shared` 无缝协同）

@MainActor
final class GiltHaptics {
    static let shared = GiltHaptics()

    private let lightGen = UIImpactFeedbackGenerator(style: .light)
    private let mediumGen = UIImpactFeedbackGenerator(style: .medium)
    private let rigidGen = UIImpactFeedbackGenerator(style: .rigid)
    private let softGen = UIImpactFeedbackGenerator(style: .soft)
    private let selectionGen = UISelectionFeedbackGenerator()
    private let notifyGen = UINotificationFeedbackGenerator()

    private var lastFireTime: CFTimeInterval = 0
    private let dedupInterval: CFTimeInterval = 0.048

    private init() {
        lightGen.prepare()
        selectionGen.prepare()
    }

    private func canFire(minGap: CFTimeInterval? = nil) -> Bool {
        guard GameFeel.shared.haptics else { return false }
        let now = CACurrentMediaTime()
        let gap = minGap ?? dedupInterval
        if now - lastFireTime < gap { return false }
        lastFireTime = now
        return true
    }

    /// 常规按钮跟指轻触（落指即震，轻脆无噪）
    func tapLight() {
        guard canFire() else { return }
        lightGen.impactOccurred(intensity: 0.68)
        lightGen.prepare()
    }

    /// 主操作 / 出征 / 确认落印触感
    func tapPrimary() {
        guard canFire() else { return }
        mediumGen.impactOccurred(intensity: 0.82)
        mediumGen.prepare()
    }

    /// 列表行、分段器、步进器与轮盘换格刻度触感
    func selection() {
        guard canFire(minGap: 0.036) else { return }
        selectionGen.selectionChanged()
        selectionGen.prepare()
    }

    /// 抽屉跨档位 / 主题切换轻柔触感
    func detent() {
        guard canFire() else { return }
        softGen.impactOccurred(intensity: 0.72)
        softGen.prepare()
    }

    /// 边界阻尼 / 长按锁止硬核触感
    func confirmRigid() {
        guard canFire(minGap: 0.025) else { return }
        rigidGen.impactOccurred(intensity: 0.88)
        rigidGen.prepare()
    }

    /// 通知结果触感（成功 / 警示 / 失败）
    func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        guard canFire(minGap: 0.025) else { return }
        notifyGen.notificationOccurred(type)
        notifyGen.prepare()
    }
}

// MARK: - 3. 全站统一弹簧回弹 + 自动触觉 ButtonStyle

/// 统一四档手感按压风格：
/// - 按下即时给予精确物理压沉与跟指触觉反馈；
/// - 松手按 Stringers 动效库弹簧参数微过冲回正；
/// - 开启系统「减弱动态效果」时自动退化为平滑透明/底色变化。
struct GiltSpringButtonStyle: ButtonStyle {
    enum Variant {
        /// 常规按钮：scale 0.965 + 轻触觉 + 利落回弹（0.24 / 0.72）
        case standard
        /// 主操作 / 落印按钮：scale 0.942 + 中触觉 + 饱满回弹（0.34 / 0.64）
        case primary
        /// 书架行 / 列表项：按下背景轻染 `bar` + 微缩 0.988 + 刻度触觉（0.30 / 0.82）
        case row
        /// 顶栏/关闭/图标微钮：scale 0.91 + 轻触觉 + 利落回弹（0.24 / 0.72）
        case subtle
    }

    var variant: Variant = .standard
    var hapticEnabled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        GiltSpringButtonBody(
            configuration: configuration,
            variant: variant,
            hapticEnabled: hapticEnabled
        )
    }
}

private struct GiltSpringButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let variant: GiltSpringButtonStyle.Variant
    let hapticEnabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var pressedScale: CGFloat {
        switch variant {
        case .standard: return 0.965
        case .primary:  return 0.942
        case .row:      return 0.988
        case .subtle:   return 0.910
        }
    }

    private var pressedOpacity: Double {
        switch variant {
        case .standard: return 0.88
        case .primary:  return 0.92
        case .row:      return 0.94
        case .subtle:   return 0.78
        }
    }

    private var releaseAnimation: Animation {
        switch variant {
        case .standard, .subtle: return GiltMotion.pressSpring
        case .primary:           return GiltMotion.primarySpring
        case .row:               return GiltMotion.rowSpring
        }
    }

    var body: some View {
        let pressed = configuration.isPressed
        configuration.label
            .background {
                if variant == .row {
                    RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous)
                        .fill(pressed ? GiltTokens.Palette.bar : Color.clear)
                }
            }
            .scaleEffect(pressed && !reduceMotion ? pressedScale : 1.0)
            .offset(y: pressed && !reduceMotion && variant == .primary ? 1.0 : 0)
            .opacity(pressed ? pressedOpacity : 1.0)
            .animation(
                reduceMotion ? GiltMotion.fade : (pressed ? GiltMotion.pressDown : releaseAnimation),
                value: pressed
            )
            .onChange(of: pressed) { _, isDown in
                guard isDown, hapticEnabled else { return }
                switch variant {
                case .standard, .subtle:
                    GiltHaptics.shared.tapLight()
                case .primary:
                    GiltHaptics.shared.tapPrimary()
                case .row:
                    GiltHaptics.shared.selection()
                }
            }
    }
}

extension ButtonStyle where Self == GiltSpringButtonStyle {
    static var giltStandard: GiltSpringButtonStyle { GiltSpringButtonStyle(variant: .standard) }
    static var giltPrimary: GiltSpringButtonStyle { GiltSpringButtonStyle(variant: .primary) }
    static var giltRow: GiltSpringButtonStyle { GiltSpringButtonStyle(variant: .row) }
    static var giltSubtle: GiltSpringButtonStyle { GiltSpringButtonStyle(variant: .subtle) }
}

// MARK: - 4. 统一页面转场（SwiftUI Transitions）

enum GiltTransitions {
    /// 页内前后推进转场（左右轻移 + 轻微景深缩放，配合 `GiltMotion.pagePush` 可打断弹簧）
    static func pageSlide(backward: Bool, reduceMotion: Bool = false) -> AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .opacity
                .combined(with: .offset(x: backward ? -26 : 26))
                .combined(with: .scale(scale: 0.986, anchor: .center)),
            removal: .opacity
                .combined(with: .offset(x: backward ? 20 : -20))
                .combined(with: .scale(scale: 0.986, anchor: .center))
        )
    }

    /// 居中缩放模态弹窗转场（来源：`blur-scale-modal-dialog`）
    static func modalScale(reduceMotion: Bool = false) -> AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .opacity
                .combined(with: .scale(scale: 0.92, anchor: .center))
                .combined(with: .offset(y: 12)),
            removal: .opacity
                .combined(with: .scale(scale: 0.96, anchor: .center))
        )
    }

    /// 地图浮层 / 图层盘 / 微操条锚点弹出转场（来源：`contextual-quick-action-popover`）
    static func popover(anchor: UnitPoint = .topTrailing, offsetY: CGFloat = -6, reduceMotion: Bool = false) -> AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .opacity
                .combined(with: .scale(scale: 0.90, anchor: anchor))
                .combined(with: .offset(y: offsetY)),
            removal: .opacity
                .combined(with: .scale(scale: 0.95, anchor: anchor))
                .combined(with: .offset(y: offsetY * 0.5))
        )
    }

    /// 灵动通知与传报横幅转场（来源：`dynamic-pill-toast-notification`）
    static func toastBanner(fromTop: Bool = false, reduceMotion: Bool = false) -> AnyTransition {
        if reduceMotion { return .opacity }
        let edge: Edge = fromTop ? .top : .bottom
        let anchor: UnitPoint = fromTop ? .top : .bottom
        return .asymmetric(
            insertion: .move(edge: edge)
                .combined(with: .opacity)
                .combined(with: .scale(scale: 0.94, anchor: anchor)),
            removal: .opacity
                .combined(with: .offset(y: fromTop ? -10 : 10))
                .combined(with: .scale(scale: 0.96, anchor: anchor))
        )
    }
}
