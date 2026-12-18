import SwiftUI
import UIKit

// MARK: - 1. Stringers 60fps 动效库权威物理弹簧曲线（实采自 stringers.io/motion/code/swiftui/*.swift）

/// 全站唯一 SwiftUI 动效与物理弹簧定义（替代历史多代重复曲线，全部可打断、零拖尾、尊重无障碍降动效）。
enum GiltMotion {
    /// 按钮按下轻压缩（来源：`music-player-micro-controls` / `elastic-quantity-stepper`）
    static let pressDown = Animation.easeOut(duration: 0.09)
    static let readingRelease = Animation.easeOut(duration: 0.14)
    static let readingChange = Animation.easeInOut(duration: 0.17)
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
    static let toastExpand = Animation.spring(response: 0.50, dampingFraction: 0.66)
    static let toastCollapse = Animation.spring(response: 0.44, dampingFraction: 0.78)
    static let toastTiltSettle = Animation.spring(response: 0.55, dampingFraction: 0.46)

    /// 胶片显影开屏入场曲线（来源：`film-exposure-transition` 软 S 暗房显影）
    static let exposureLift = Animation.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.58)
    static let exposureSettle = Animation.spring(response: 0.48, dampingFraction: 0.86)

    /// 播放 / 暂停双形变与音控微交互（来源：`music-player-micro-controls`）
    static let transportCrisp = Animation.spring(response: 0.36, dampingFraction: 0.84)
    static let transportOpen = Animation.spring(response: 0.42, dampingFraction: 0.86)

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

    /// Opening a page can follow a row or tab tap in the same transaction.
    func pageOpen() {
        guard canFire() else { return }
        lightGen.impactOccurred(intensity: 0.55)
        lightGen.prepare()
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
        /// 书架行 / 列表项：按下背景轻染 `bar` + 保持原位 + 刻度触觉（0.30 / 0.82）
        case row
        /// 顶栏/关闭/图标微钮：scale 0.967 + 轻触觉 + 利落回弹（0.24 / 0.72）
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

private struct NationReadingKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var nationReading: Bool {
        get { self[NationReadingKey.self] }
        set { self[NationReadingKey.self] = newValue }
    }
}

private struct GiltSpringButtonBody: View {
    @Environment(\.nationReading) private var reading
    let configuration: ButtonStyle.Configuration
    let variant: GiltSpringButtonStyle.Variant
    let hapticEnabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var pressedScale: CGFloat {
        if reading { return variant == .standard || variant == .primary ? 0.991 : 1 }
        switch variant {
        case .standard: return 0.965
        case .primary:  return 0.942
        case .row:      return 1.0
        case .subtle:   return 0.967
        }
    }

    private var pressedOpacity: Double {
        if reading { return variant == .subtle ? 0.91 : 1 }
        switch variant {
        case .standard: return 0.88
        case .primary:  return 0.92
        case .row:      return 1.0
        case .subtle:   return 0.95
        }
    }

    private var releaseAnimation: Animation {
        if reading { return GiltMotion.readingRelease }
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
                        .fill(pressed ? GiltTokens.Palette.tealWash : Color.clear)
                        .opacity(reading ? 0.52 : 1)
                }
            }
            .scaleEffect(pressed && !reduceMotion ? pressedScale : 1.0)
            .offset(y: pressed && !reduceMotion && !reading && variant == .primary ? 1.0 : 0)
            .opacity(pressed ? pressedOpacity : 1.0)
            .animation(
                reduceMotion ? GiltMotion.fade : (pressed ? GiltMotion.pressDown : releaseAnimation),
                value: pressed
            )
            .onChange(of: pressed) { _, isDown in
                // Lists can become scroll gestures after touch-down. Wait for
                // the committed selection instead of vibrating twice per row.
                guard isDown, hapticEnabled, !reading else { return }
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
                .combined(with: .scale(scale: 0.92, anchor: anchor)),
            removal: .opacity
                .combined(with: .offset(y: fromTop ? -12 : 12))
                .combined(with: .scale(scale: 0.95, anchor: anchor))
        )
    }

    /// 全屏图层只交接透明度，避免缩放整个安全区。镜头运动由同一条地图时钟驱动。
    static func exposureOverlay(reduceMotion: Bool = false) -> AnyTransition {
        .opacity.animation(reduceMotion ? .easeOut(duration: 0.12)
                           : .timingCurve(0.3, 0, 0.2, 1, duration: 0.28))
    }
}

// MARK: - 5. 实采 Stringers 60fps 矢量形变与 GPU 扫光修饰器

/// 播放 ↔ 暂停双四边矢量平滑形变（直采自 `music-player-micro-controls.swift`）。
struct PlayPauseMorphShape: Shape {
    /// 0 = 播放三角，1 = 双竖暂停条
    var t: CGFloat
    var animatableData: CGFloat {
        get { t }
        set { t = newValue }
    }

    func path(in r: CGRect) -> Path {
        let playL: [(CGFloat, CGFloat)] = [(0.04, 0.0), (0.52, 0.25), (0.52, 0.75), (0.04, 1.0)]
        let playR: [(CGFloat, CGFloat)] = [(0.52, 0.25), (1.0, 0.5), (1.0, 0.5), (0.52, 0.75)]
        let pauseL: [(CGFloat, CGFloat)] = [(0.08, 0.03), (0.34, 0.03), (0.34, 0.97), (0.08, 0.97)]
        let pauseR: [(CGFloat, CGFloat)] = [(0.66, 0.03), (0.92, 0.03), (0.92, 0.97), (0.66, 0.97)]
        var p = Path()
        for (a, b) in [(playL, pauseL), (playR, pauseR)] {
            for i in 0..<4 {
                let x = a[i].0 + (b[i].0 - a[i].0) * t
                let y = a[i].1 + (b[i].1 - a[i].1) * t
                let pt = CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height)
                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            p.closeSubpath()
        }
        return p
    }
}

/// 抽屉顶部可变弯折抓手（直采自 `multi-detent-spring-sheet.swift`：静止为细胶囊，高档位微折为向下提示折线）。
struct BrassGrabberShape: Shape {
    var bend: CGFloat
    var animatableData: CGFloat {
        get { bend }
        set { bend = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let y = rect.midY - bend / 2
        p.move(to: CGPoint(x: rect.minX + 2.5, y: y))
        p.addLine(to: CGPoint(x: rect.midX, y: y + bend))
        p.addLine(to: CGPoint(x: rect.maxX - 2.5, y: y))
        return p
    }
}

/// 金属斜向条光扫掠修饰器（基于 `metallic-glare-sweep.swift` 主核 + 柔晕 + 细尾韵轮廓，纯 GPU 合成零离屏开销）。
struct BrassGlareSweepModifier: ViewModifier {
    var active: Bool = true
    var period: Double = 3.8
    @State private var sweep: CGFloat = -1.25
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay {
            if active && !reduceMotion && !ShotTour.on {
                GeometryReader { geo in
                    let w = max(1, geo.size.width)
                    let bandW = max(56, w * 0.42)
                    LinearGradient(
                        stops: [
                            .init(color: Color.clear, location: 0.0),
                            .init(color: GiltTokens.Palette.onAccent.opacity(0.08), location: 0.22),
                            .init(color: GiltTokens.Palette.onAccent.opacity(0.14), location: 0.50),
                            .init(color: GiltTokens.Palette.onAccent.opacity(0.06), location: 0.72),
                            .init(color: GiltTokens.Palette.onAccent.opacity(0.045), location: 0.84),
                            .init(color: Color.clear, location: 1.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(width: bandW, height: geo.size.height * 2.2)
                    .rotationEffect(.degrees(18))
                    .offset(x: sweep * (w + bandW), y: -geo.size.height * 0.6)
                }
                // 两个调用点都是胶囊。只裁扫光层，保留按钮外的真实投影。
                .clipShape(Capsule())
                .allowsHitTesting(false)
                .task(id: active) {
                    guard active && !reduceMotion && !ShotTour.on else { return }
                    while !Task.isCancelled {
                        sweep = -0.65
                        withAnimation(.timingCurve(0.32, 0.0, 0.22, 1.0, duration: 1.15)) {
                            sweep = 1.25
                        }
                        let wait = max(1.6, period)
                        try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                    }
                }
            }
        }
    }
}

/// 阶梯弹性显影入场修饰器（驱动标题舞台、快捷卡与关键操作条的分拍 60/120fps 编排动画）。
struct GiltEntranceModifier: ViewModifier {
    let visible: Bool
    var delay: Double = 0
    var offsetY: CGFloat = 14
    var scale: CGFloat = 0.965
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let on = visible || reduceMotion || ShotTour.on
        content
            .opacity(on ? 1.0 : 0.0)
            .offset(y: on ? 0 : offsetY)
            .scaleEffect(on ? 1.0 : scale, anchor: .center)
            .animation(
                (reduceMotion || ShotTour.on) ? nil : GiltMotion.exposureSettle.delay(delay),
                value: visible
            )
    }
}

/// 抽屉与内页分组卡自动轻盈浮现修饰器（纯 GPU 透明度+微位移，零重排零拖尾）。
struct GiltCardAppearModifier: ViewModifier {
    var delay: Double = 0
    var offsetY: CGFloat = 10
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let on = appeared || reduceMotion || ShotTour.on
        content
            .opacity(on ? 1.0 : 0.0)
            .offset(y: on ? 0 : offsetY)
            .scaleEffect(on ? 1.0 : 0.985, anchor: .center)
            .onAppear {
                guard !appeared else { return }
                if reduceMotion || ShotTour.on {
                    appeared = true
                } else {
                    withAnimation(GiltMotion.cardOpen.delay(delay)) {
                        appeared = true
                    }
                }
            }
    }
}

/// 连续柔呼吸辉光环（用于开屏星徽、推演播放态脉动圆环与日期实时指示点，尊重降动效）。
struct GiltBreathingGlowModifier: ViewModifier {
    var active: Bool
    var minOpacity: Double = 0.48
    var maxOpacity: Double = 1.0
    var maxScale: CGFloat = 1.08
    var duration: Double = 2.1
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let animate = active && !reduceMotion && !ShotTour.on
        content
            .opacity(animate ? (pulse ? maxOpacity : minOpacity) : maxOpacity)
            .scaleEffect(animate ? (pulse ? maxScale : 1.0) : 1.0)
            .task(id: animate) {
                guard animate else {
                    pulse = false
                    return
                }
                pulse = false
                withAnimation(.easeInOut(duration: duration).repeatForever(autoreverses: true)) {
                    pulse = true
                }
            }
    }
}

extension View {
    func brassGlareSweep(active: Bool = true, period: Double = 3.8) -> some View {
        modifier(BrassGlareSweepModifier(active: active, period: period))
    }

    func giltEntrance(visible: Bool, delay: Double = 0, offsetY: CGFloat = 14, scale: CGFloat = 0.965) -> some View {
        modifier(GiltEntranceModifier(visible: visible, delay: delay, offsetY: offsetY, scale: scale))
    }

    func giltCardAppear(delay: Double = 0, offsetY: CGFloat = 10) -> some View {
        modifier(GiltCardAppearModifier(delay: delay, offsetY: offsetY))
    }

    func giltBreathingGlow(active: Bool = true, minOpacity: Double = 0.48, maxOpacity: Double = 1.0, maxScale: CGFloat = 1.08, duration: Double = 2.1) -> some View {
        modifier(GiltBreathingGlowModifier(active: active, minOpacity: minOpacity, maxOpacity: maxOpacity, maxScale: maxScale, duration: duration))
    }
}
