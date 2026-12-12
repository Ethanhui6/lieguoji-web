import SwiftUI
import UIKit

/// UI 3.0 六扇区光学磨砂按住拖选径向轮盘（v39.2.6 重铸）：
/// - 支持「按住不松手 → 上下左右拖动扫选 → 松手即发」完整连续肌肉记忆交互；
/// - 拖出后滑回中心 30pt 死区松手安静取消；原地短停未拖动直接松手自动进入驻留点选态；
/// - 6 枚 60° 黄金盲操扇区 + ±4.5° 跨界迟滞防抖 + 磁吸外弹 + 动态指针 + 顶部预览胶囊 + 三段触觉刻度；
/// - 全程自适应方案 A「宣纸刊本」与方案 B「青岩御图」双外观，彻底去除虚线杂环与廉价厚渐变。
struct RadialWheelAction: Identifiable {
    let id: String
    let title: String
    var detail: String = ""
    let glyph: PhosphorGlyph
    var accent: Bool = false
    var tint: Color? = nil
    let action: () -> Void
}

@MainActor
private final class RadialDragTracker: ObservableObject {
    @Published var activeIndex: Int? = nil
    @Published var pointerAngle: Double = -.pi / 2.0
    @Published var pointerStrength: CGFloat = 0
    @Published var pullOffset: CGSize = .zero
    @Published var pinnedForTap: Bool = false

    private(set) var hasLeftDeadZone: Bool = false
    private var beganAt: CFTimeInterval = CACurrentMediaTime()
    private var committed: Bool = false

    private let selectGen = UISelectionFeedbackGenerator()
    private let confirmGen = UIImpactFeedbackGenerator(style: .rigid)
    private let cancelGen = UIImpactFeedbackGenerator(style: .soft)

    let deadZone: CGFloat = 30
    private let hysteresisRad: Double = 4.5 * .pi / 180.0

    func begin() {
        beganAt = CACurrentMediaTime()
        hasLeftDeadZone = false
        pinnedForTap = false
        committed = false
        activeIndex = nil
        pointerStrength = 0
        pullOffset = .zero
        selectGen.prepare()
        confirmGen.prepare()
        cancelGen.prepare()
    }

    func update(point: CGPoint, origin: CGPoint, count: Int) {
        guard !committed, count > 0 else { return }
        let dx = point.x - origin.x
        let dy = point.y - origin.y
        let dist = hypot(dx, dy)
        let angle = atan2(Double(dy), Double(dx))

        if dist < deadZone {
            pointerStrength = max(0, dist / deadZone) * 0.25
            pullOffset = CGSize(width: dx * 0.08, height: dy * 0.08)
            if activeIndex != nil {
                activeIndex = nil
                if GameFeel.shared.haptics { selectGen.selectionChanged() }
            }
            return
        }

        hasLeftDeadZone = true
        pointerAngle = angle
        let clampedDist = min(1.0, (dist - deadZone) / 68.0)
        pointerStrength = 0.35 + clampedDist * 0.65
        let maxPull: CGFloat = 5.0
        let nx = dx / max(1, dist)
        let ny = dy / max(1, dist)
        pullOffset = CGSize(width: nx * clampedDist * maxPull, height: ny * clampedDist * maxPull)

        let step = (Double.pi * 2.0) / Double(count)
        let startBase = -Double.pi / 2.0 - step / 2.0
        var rel = (angle - startBase).truncatingRemainder(dividingBy: Double.pi * 2.0)
        if rel < 0 { rel += Double.pi * 2.0 }
        let rawIndex = min(count - 1, max(0, Int(floor(rel / step))))

        if let prev = activeIndex, prev != rawIndex {
            let prevCenter = -Double.pi / 2.0 + Double(prev) * step
            var delta = (angle - prevCenter).truncatingRemainder(dividingBy: Double.pi * 2.0)
            if delta > Double.pi { delta -= Double.pi * 2.0 }
            if delta < -Double.pi { delta += Double.pi * 2.0 }
            if abs(delta) < step * 0.5 + hysteresisRad {
                return
            }
        }

        if activeIndex != rawIndex {
            activeIndex = rawIndex
            if GameFeel.shared.haptics { selectGen.selectionChanged() }
        }
    }

    enum ReleaseOutcome {
        case execute(Int)
        case pinForTap
        case cancel
        case ignore
    }

    func end(cancelled: Bool) -> ReleaseOutcome {
        guard !committed else { return .ignore }
        if cancelled {
            committed = true
            if GameFeel.shared.haptics { cancelGen.impactOccurred(intensity: 0.65) }
            return .cancel
        }
        if let idx = activeIndex {
            committed = true
            if GameFeel.shared.haptics { confirmGen.impactOccurred(intensity: 0.90) }
            return .execute(idx)
        }
        let elapsed = CACurrentMediaTime() - beganAt
        if !hasLeftDeadZone && elapsed < 0.85 {
            pinnedForTap = true
            pointerStrength = 0
            pullOffset = .zero
            return .pinForTap
        }
        committed = true
        if GameFeel.shared.haptics { cancelGen.impactOccurred(intensity: 0.6) }
        return .cancel
    }

    func markCommittedByTap() -> Bool {
        guard !committed else { return false }
        committed = true
        if GameFeel.shared.haptics { confirmGen.impactOccurred(intensity: 0.85) }
        return true
    }
}

private struct RadialWedgeShape: Shape {
    let startAngle: Angle
    let endAngle: Angle
    let innerRadius: CGFloat
    let outerRadius: CGFloat
    let gapPoints: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let innerPad = Double(gapPoints / max(1, innerRadius)) * 0.5
        let outerPad = Double(gapPoints / max(1, outerRadius)) * 0.5
        let oStart = Angle.radians(startAngle.radians + outerPad)
        let oEnd = Angle.radians(endAngle.radians - outerPad)
        let iStart = Angle.radians(startAngle.radians + innerPad)
        let iEnd = Angle.radians(endAngle.radians - innerPad)

        var p = Path()
        guard oEnd.radians > oStart.radians, iEnd.radians > iStart.radians else { return p }
        p.addArc(center: center, radius: outerRadius, startAngle: oStart, endAngle: oEnd, clockwise: false)
        p.addArc(center: center, radius: innerRadius, startAngle: iEnd, endAngle: iStart, clockwise: true)
        p.closeSubpath()
        return p
    }
}

private struct RadialRimArcShape: Shape {
    let startAngle: Angle
    let endAngle: Angle
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addArc(
            center: CGPoint(x: rect.midX, y: rect.midY),
            radius: radius,
            startAngle: startAngle,
            endAngle: endAngle,
            clockwise: false
        )
        return p
    }
}

struct RadialActionWheel: View {
    let actions: [RadialWheelAction]
    @Binding var open: Bool
    var centerTitle: String = "天命台"
    var subtitle: String = ""
    var colorAccent: Color = Theme.seal
    var activeIndex: Int? = nil
    var pointerAngle: Double = -.pi / 2.0
    var pointerStrength: CGFloat = 0
    var pullOffset: CGSize = .zero
    var pinnedForTap: Bool = false
    var onSelectAction: ((Int) -> Void)? = nil
    var onCenterAction: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let innerRadius: CGFloat = 43
    private let outerRadius: CGFloat = 116
    private let liftDistance: CGFloat = 9

    var body: some View {
        let items = Array(actions.prefix(6))
        let total = max(1, items.count)
        let stepRad = (Double.pi * 2.0) / Double(total)
        let midRadius = (innerRadius + outerRadius) * 0.52

        let activeItem: RadialWheelAction? = activeIndex.flatMap { items.indices.contains($0) ? items[$0] : nil }
        let activeAccent: Color = (activeItem?.accent == true) ? Theme.seal : Theme.teal
        let hasSelection = activeItem != nil

        ZStack {
            Circle()
                .fill(Theme.paper.opacity(0.008))
                .frame(width: outerRadius * 2.02, height: outerRadius * 2.02)
                .shadow(color: Theme.shadowLift, radius: 20, y: 8)
                .allowsHitTesting(false)

            // 静态外圈极细淡金发丝基准轨（仅在展开时轻现，呼应金线卷首表盘秩序）
            Circle()
                .strokeBorder(Theme.goldRim.opacity(open ? (hasSelection ? 0.24 : 0.48) : 0), lineWidth: 0.75)
                .frame(width: (outerRadius + 5.5) * 2, height: (outerRadius + 5.5) * 2)
                .scaleEffect(open ? 1.0 : 0.78)
                .animation(reduceMotion ? nil : Motion.radialBloom, value: open)
                .allowsHitTesting(false)

            ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                let centerRad = -Double.pi / 2.0 + Double(idx) * stepRad
                let startAng = Angle.radians(centerRad - stepRad * 0.5)
                let endAng = Angle.radians(centerRad + stepRad * 0.5)
                let isSelected = (activeIndex == idx)
                let wedgeAccent: Color = item.accent ? Theme.seal : Theme.teal
                let wedge = RadialWedgeShape(
                    startAngle: startAng,
                    endAngle: endAng,
                    innerRadius: innerRadius,
                    outerRadius: outerRadius,
                    gapPoints: 3.4
                )
                let lift: CGFloat = open ? (isSelected ? liftDistance : 0) : -14
                let ox = CGFloat(cos(centerRad)) * lift + (isSelected ? pullOffset.width * 0.52 : 0)
                let oy = CGFloat(sin(centerRad)) * lift + (isSelected ? pullOffset.height * 0.52 : 0)
                let lx = CGFloat(cos(centerRad)) * midRadius
                let ly = CGFloat(sin(centerRad)) * midRadius
                let selectedFill: Color = item.accent ? Theme.seal : Theme.ink
                let selectedFg: Color = item.accent ? Theme.onAccent : Theme.folioSurface
                let fgColor: Color = isSelected ? selectedFg : (item.accent ? Theme.seal : Theme.ink)
                let iconColor: Color = isSelected ? selectedFg : (item.tint ?? (item.accent ? Theme.seal : Theme.ink2))

                ZStack {
                    if isSelected {
                        wedge.fill(selectedFill)
                        // 单扇区外缘亮弧（Obsidian Mist × aurora-radial-pie-menu 克制焦点语法）
                        RadialRimArcShape(
                            startAngle: Angle.radians(startAng.radians + 0.04),
                            endAngle: Angle.radians(endAng.radians - 0.04),
                            radius: outerRadius + 5.0
                        )
                        .stroke(
                            wedgeAccent,
                            style: StrokeStyle(lineWidth: 2.3, lineCap: .round)
                        )
                        .allowsHitTesting(false)
                    } else {
                        ZStack {
                            wedge.fill(.ultraThinMaterial)
                            wedge.fill(Theme.cloudGlass)
                        }
                    }
                    wedge.stroke(
                        isSelected ? wedgeAccent.opacity(0.45) : Theme.cloudGlassStroke,
                        lineWidth: isSelected ? 0.95 : 0.7
                    )

                    VStack(spacing: 4) {
                        PhosphorIcon(
                            glyph: item.glyph,
                            size: isSelected ? 20 : 17.5,
                            weight: (isSelected || item.accent) ? .fill : .light
                        )
                        .foregroundStyle(iconColor)
                        Text(item.title)
                            .font(Theme.sans(11.2))
                            .foregroundStyle(fgColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .offset(x: lx, y: ly)
                }
                .frame(width: outerRadius * 2, height: outerRadius * 2)
                .contentShape(wedge)
                .onTapGesture {
                    if let onSelectAction {
                        onSelectAction(idx)
                    } else {
                        GameFeel.shared.tap()
                        withAnimation(reduceMotion ? nil : Motion.popupClose) { open = false }
                        item.action()
                    }
                }
                .offset(x: ox, y: oy)
                .scaleEffect(open ? (isSelected ? 1.03 : (hasSelection ? 0.985 : 1.0)) : 0.72)
                .opacity(open ? (isSelected || !hasSelection ? 1.0 : 0.72) : 0.0)
                .animation(
                    reduceMotion ? nil : (open ? Motion.radialBloom.delay(Double(idx) * 0.010) : Motion.popupClose),
                    value: open
                )
                .animation(reduceMotion ? nil : Motion.snappyPress, value: activeIndex)
                .accessibilityLabel(item.title)
            }

            // 沿指尖连续方位滑移的外弧端头微光点（拖选锁定扇区时即时响应）
            if open, hasSelection {
                let dotR = outerRadius + liftDistance + 5.0
                Circle()
                    .fill(activeAccent)
                    .frame(width: 5.2, height: 5.2)
                    .overlay(Circle().stroke(Theme.folioSurface.opacity(0.85), lineWidth: 1.0))
                    .offset(
                        x: CGFloat(cos(pointerAngle)) * dotR + pullOffset.width * 0.52,
                        y: CGFloat(sin(pointerAngle)) * dotR + pullOffset.height * 0.52
                    )
                    .allowsHitTesting(false)
            }

            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                Circle()
                    .fill(Theme.folioSurface.opacity(0.95))
                Circle()
                    .strokeBorder(hasSelection ? activeAccent.opacity(0.68) : Theme.cloudGlassStroke, lineWidth: 0.85)
                Circle()
                    .strokeBorder(Theme.goldRim.opacity(0.62), lineWidth: 0.75)
                    .frame(width: 66, height: 66)

                ForEach(0..<total, id: \.self) { idx in
                    let ang = -Double.pi / 2.0 + Double(idx) * stepRad
                    let lit = (activeIndex == idx)
                    Circle()
                        .fill(lit ? activeAccent : Theme.goldRim.opacity(0.55))
                        .frame(width: lit ? 4.2 : 2.1, height: lit ? 4.2 : 2.1)
                        .offset(x: CGFloat(cos(ang)) * 29.5, y: CGFloat(sin(ang)) * 29.5)
                }

                if pointerStrength > 0.20 {
                    let len: CGFloat = 14 + pointerStrength * 21
                    let tipX = 37 + CGFloat(cos(pointerAngle)) * len
                    let tipY = 37 + CGFloat(sin(pointerAngle)) * len
                    Path { p in
                        p.move(to: CGPoint(x: 37, y: 37))
                        p.addLine(to: CGPoint(x: tipX, y: tipY))
                    }
                    .stroke(activeAccent.opacity(0.9), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                    .frame(width: 74, height: 74)
                    .allowsHitTesting(false)
                }

                VStack(spacing: 2) {
                    Circle()
                        .fill(colorAccent)
                        .frame(width: 5, height: 5)
                    Text(centerTitle)
                        .font(Theme.serif(12.2))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                    Text(activeIndex != nil ? "松手执行" : (pinnedForTap ? "点按取消" : "滑回取消"))
                        .font(Theme.sans(9.5))
                        .foregroundStyle(Theme.ink2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                }
                .padding(.horizontal, 8)
            }
            .frame(width: 74, height: 74)
            .offset(x: pullOffset.width * 0.45, y: pullOffset.height * 0.45)
            .scaleEffect(open ? 1.0 : 0.70)
            .opacity(open ? 1.0 : 0.0)
            .contentShape(Circle())
            .onTapGesture {
                onCenterAction?()
            }
            .animation(reduceMotion ? nil : Motion.radialBloom, value: open)
            .accessibilityLabel("\(centerTitle)，取消或关闭")
        }
        .frame(width: (outerRadius + liftDistance + 12) * 2, height: (outerRadius + liftDistance + 12) * 2)
        .allowsHitTesting(open)
    }
}

/// 地图全屏安全夹持的上下文 6 扇区按住拖选微操浮层。
struct MapRadialQuickOverlay: View {
    @ObservedObject var model: GameModel
    @ObservedObject var controller: MapController
    let province: Int
    let anchor: CGPoint
    let world: SIMD2<Double>
    let canvasSize: CGSize
    let onOpenQuickSheet: (Int) -> Void
    let onOpenProvince: (Int) -> Void
    let onOpenNation: (Int) -> Void
    let say: (String) -> Void
    let onDismiss: () -> Void

    @State private var open = false
    @StateObject private var tracker = RadialDragTracker()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var clampedCenter: CGPoint {
        let margin: CGFloat = 140
        let topMargin: CGFloat = 196
        let bottomMargin: CGFloat = 156
        let x = min(max(margin, anchor.x), max(margin, canvasSize.width - margin))
        let y = min(max(topMargin, anchor.y - 18), max(topMargin, canvasSize.height - bottomMargin))
        return CGPoint(x: x, y: y)
    }

    private var dragOrigin: CGPoint {
        let c = clampedCenter
        let shift = hypot(anchor.x - c.x, anchor.y - c.y)
        return shift > 26 ? anchor : c
    }

    private func closeSmoothly(afterExecute: (() -> Void)? = nil) {
        controller.onLongPressDrag = nil
        withAnimation(reduceMotion ? nil : Motion.popupClose) { open = false }
        if let afterExecute {
            afterExecute()
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 145_000_000)
            onDismiss()
        }
    }

    var body: some View {
        if let map = model.map, let state = model.state, map.meta.provinces.indices.contains(province) {
            let p = map.meta.provinces[province]
            let owner = state.owners.indices.contains(province) ? state.owners[province] : p.nation
            let nation = map.meta.nations.indices.contains(owner) ? map.meta.nations[owner] : nil
            let ownerColor = nation.map { Names.color($0.color) } ?? Theme.seal
            let ownArmies = state.armies.indices.filter { state.armies[$0].nation == owner }
            let hereCount = state.armies.filter { $0.province == province }.count
            let center = clampedCenter
            let origin = dragOrigin

            let actions: [RadialWheelAction] = {
                if owner < 0 {
                    return [
                        RadialWheelAction(id: "found", title: "和平立国", detail: "在\(p.name)建立全新势力", glyph: .flag, accent: true, tint: Theme.seal) {
                            Task {
                                let e = await model.foundNation(province, war: false)
                                say(e ?? "已在\(p.name)建立新国")
                            }
                        },
                        RadialWheelAction(id: "rebel", title: "举兵立国", detail: "于\(p.name)揭竿起势", glyph: .military, tint: Theme.seal) {
                            Task {
                                let e = await model.foundNation(province, war: true)
                                say(e ?? "已在\(p.name)举兵立国")
                            }
                        },
                        RadialWheelAction(id: "prov", title: "州郡详览", detail: "查看\(p.name)地理与物产", glyph: .region, tint: Theme.ink) {
                            onOpenProvince(province)
                        },
                        RadialWheelAction(id: "more", title: "全部天命", detail: "展开完整州郡操控台", glyph: .magicWand, accent: true) {
                            onOpenQuickSheet(province)
                        },
                        RadialWheelAction(id: "fort", title: "筑修要塞", detail: "提前加固\(p.name)险隘城防", glyph: .shieldStar, tint: Theme.gold) {
                            Task {
                                let e = await model.editProvince(province, population: nil, fortress: true)
                                say(e ?? "\(p.name)要塞已加筑完备")
                            }
                        },
                        RadialWheelAction(id: "focus", title: "移近检视", detail: "平滑移近聚焦\(p.name)", glyph: .brush, tint: Theme.jade) {
                            controller.fly(to: province)
                        },
                    ]
                }
                return [
                    RadialWheelAction(id: "rally", title: "全军来援", detail: ownArmies.isEmpty ? "\(nation?.name ?? "该国")暂无可调野战军" : "调集 \(ownArmies.count) 支军队开赴\(p.name)", glyph: .march, tint: Theme.seal) {
                        Task {
                            let out = await model.rts(armies: ownArmies, to: province, defend: false)
                            say(out.ok ? "\(ownArmies.count) 支军队开赴\(p.name)" : out.reason)
                        }
                    },
                    RadialWheelAction(id: "muster", title: "速募三军", detail: "在\(p.name)立即整编 3 支新军", glyph: .military, tint: Theme.seal) {
                        Task {
                            let e = await model.addArmy(owner, province: province, count: 3, at: world)
                            if e == nil { model.playMuster(nation: owner, province: province, count: 3, at: world) }
                            say(e ?? "已在\(p.name)集结 3 支新军")
                        }
                    },
                    RadialWheelAction(id: "prov", title: "州郡详览", detail: "\(p.name) · 现驻 \(hereCount) 军", glyph: .region, tint: Theme.ink) {
                        onOpenProvince(province)
                    },
                    RadialWheelAction(id: "more", title: "全部天命", detail: "打开\(p.name)完整六栏天命台", glyph: .magicWand, accent: true) {
                        onOpenQuickSheet(province)
                    },
                    RadialWheelAction(id: "nation", title: "所属国政", detail: "检视「\(nation?.name ?? "")」朝政外交", glyph: .nation, tint: Theme.gold) {
                        onOpenNation(owner)
                    },
                    RadialWheelAction(id: "defend", title: "全军固守", detail: ownArmies.isEmpty ? "\(nation?.name ?? "该国")暂无可调野战军" : "令 \(ownArmies.count) 支军队固守\(p.name)", glyph: .fortress, tint: Theme.jade) {
                        Task {
                            let out = await model.rts(armies: ownArmies, to: province, defend: true)
                            say(out.ok ? "\(ownArmies.count) 支军队固守\(p.name)" : out.reason)
                        }
                    },
                ]
            }()

            let activeAction = tracker.activeIndex.flatMap { actions.indices.contains($0) ? actions[$0] : nil }
            let previewTitle = activeAction.map { "\($0.title) · \($0.detail)" }
                ?? (tracker.pinnedForTap ? "\(p.name) · 轻点任一扇区执行" : "\(p.name) · 按住向四周滑动，松手即发")

            ZStack {
                Theme.ink.opacity(open ? 0.14 : 0.0)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        closeSmoothly()
                    }
                    .animation(reduceMotion ? nil : Motion.fade, value: open)

                let pillRim: Color = activeAction.map { $0.accent ? Theme.seal.opacity(0.62) : Theme.teal.opacity(0.75) } ?? Theme.goldRim.opacity(0.68)
                HStack(spacing: 8) {
                    Circle()
                        .fill(activeAction.map { $0.accent ? Theme.seal : Theme.teal } ?? ownerColor)
                        .frame(width: 6.0, height: 6.0)
                    if let act = activeAction {
                        (Text(act.title).foregroundStyle(act.accent ? Theme.seal : Theme.tealInk)
                         + Text(" · \(act.detail)").foregroundStyle(Theme.ink2))
                            .font(Theme.label)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    } else {
                        Text(previewTitle)
                            .font(Theme.label)
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 36)
                .glass(Capsule(style: .continuous))
                .overlay(Capsule(style: .continuous).strokeBorder(pillRim, lineWidth: 0.85).allowsHitTesting(false))
                .position(x: center.x, y: max(68, center.y - 154))
                .opacity(open ? 1.0 : 0.0)
                .scaleEffect(open ? 1.0 : 0.92)
                .animation(reduceMotion ? nil : Motion.snappyPress, value: tracker.activeIndex)
                .animation(reduceMotion ? nil : Motion.radialBloom, value: open)
                .allowsHitTesting(false)

                RadialActionWheel(
                    actions: actions,
                    open: $open,
                    centerTitle: p.name,
                    subtitle: "\(hereCount)军",
                    colorAccent: ownerColor,
                    activeIndex: tracker.activeIndex,
                    pointerAngle: tracker.pointerAngle,
                    pointerStrength: tracker.pointerStrength,
                    pullOffset: tracker.pullOffset,
                    pinnedForTap: tracker.pinnedForTap,
                    onSelectAction: { idx in
                        guard actions.indices.contains(idx), tracker.markCommittedByTap() else { return }
                        closeSmoothly(afterExecute: actions[idx].action)
                    },
                    onCenterAction: {
                        closeSmoothly()
                    }
                )
                .position(center)
            }
            .onAppear {
                tracker.begin()
                controller.onLongPressDrag = { phase, pt in
                    switch phase {
                    case .began:
                        tracker.begin()
                    case .changed:
                        tracker.update(point: pt, origin: origin, count: actions.count)
                    case .ended:
                        switch tracker.end(cancelled: false) {
                        case .execute(let idx):
                            if actions.indices.contains(idx) {
                                closeSmoothly(afterExecute: actions[idx].action)
                            } else {
                                closeSmoothly()
                            }
                        case .pinForTap:
                            break
                        case .cancel:
                            closeSmoothly()
                        case .ignore:
                            break
                        }
                    case .cancelled:
                        _ = tracker.end(cancelled: true)
                        closeSmoothly()
                    }
                }
                withAnimation(reduceMotion ? nil : Motion.radialBloom) { open = true }
            }
            .onDisappear {
                controller.onLongPressDrag = nil
            }
        }
    }
}

/// v38.6.5 编年史「古舟航道」滚动目录：一叶微型墨舟沿弯曲虚线海道随选定年份平滑航行，点击年份即刻跳转。
struct SailingChronicleTOC: View {
    let years: [Int]
    @Binding var selectedYear: Int?
    let formatYear: (Int) -> String
    let onSelect: (Int) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var activeIndex: Int {
        guard !years.isEmpty else { return 0 }
        if let sel = selectedYear, let idx = years.firstIndex(of: sel) { return idx }
        return 0
    }

    var body: some View {
        if years.count >= 2 {
            let shown = Array(years.prefix(12))
            let denom = max(1, shown.count - 1)
            let clampedIdx = min(shown.count - 1, max(0, activeIndex))
            let progress = CGFloat(clampedIdx) / CGFloat(denom)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("岁纪航道")
                        .font(Theme.sans(11))
                        .foregroundStyle(Theme.ink2)
                        .tracking(0.8)
                    Spacer()
                    Text(formatYear(shown[clampedIdx]))
                        .font(Theme.numeral(11.5))
                        .foregroundStyle(Theme.seal)
                }

                GeometryReader { geo in
                    let w = max(40, geo.size.width - 20)
                    let startX: CGFloat = 10
                    let midY: CGFloat = 14
                    let boatX = startX + w * progress
                    let waveY = midY - CGFloat(sin(Double(progress) * Double.pi * 2.0) * 3.5)

                    ZStack(alignment: .topLeading) {
                        // 弯曲虚线海道
                        SeaRouteCurve()
                            .stroke(Theme.ink.opacity(0.22), style: StrokeStyle(lineWidth: 1.1, lineCap: .round, dash: [3.5, 3.5]))
                            .frame(width: w, height: 18)
                            .offset(x: startX, y: 5)

                        // 年份锚点
                        ForEach(Array(shown.enumerated()), id: \.offset) { idx, yr in
                            let frac = CGFloat(idx) / CGFloat(denom)
                            let px = startX + w * frac
                            let py = midY - CGFloat(sin(Double(frac) * Double.pi * 2.0) * 3.5)
                            let isCur = idx == clampedIdx
                            Circle()
                                .fill(isCur ? Theme.seal : Theme.ink2.opacity(0.35))
                                .frame(width: isCur ? 6 : 4, height: isCur ? 6 : 4)
                                .position(x: px, y: py)
                                .onTapGesture {
                                    jump(to: yr, idx: idx)
                                }
                        }

                        // 微型古帆船（随年份距离自适应航行时长）
                        InkSailboatGlyph()
                            .fill(Theme.seal)
                            .frame(width: 14, height: 13)
                            .position(x: boatX, y: waveY - 7)
                    }
                }
                .frame(height: 26)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(Array(shown.enumerated()), id: \.offset) { idx, yr in
                            let on = (idx == clampedIdx)
                            Button {
                                jump(to: yr, idx: idx)
                            } label: {
                                Text(formatYear(yr))
                                    .font(Theme.numeral(10.8))
                                    .foregroundStyle(on ? Theme.seal : Theme.ink2)
                                    .padding(.horizontal, 7.5)
                                    .frame(height: 24)
                                    .background(
                                        on ? Theme.seal.opacity(0.10) : Theme.wash.opacity(0.48),
                                        in: Capsule()
                                    )
                                    .overlay(
                                        Capsule().strokeBorder(on ? Theme.seal.opacity(0.45) : Theme.hairline, lineWidth: 0.6)
                                    )
                            }
                            .buttonStyle(PressStyle())
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Theme.paperLight.opacity(0.92), in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.7))
        }
    }

    private func jump(to year: Int, idx: Int) {
        GameFeel.shared.tap()
        let dist = abs(idx - activeIndex)
        let dur = min(0.72, max(0.28, 0.28 + Double(dist) * 0.045))
        withAnimation(reduceMotion ? nil : .timingCurve(0.65, 0, 0.35, 1, duration: dur)) {
            selectedYear = year
        }
        onSelect(year)
    }
}

private struct SeaRouteCurve: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let steps = 28
        for i in 0...steps {
            let frac = CGFloat(i) / CGFloat(steps)
            let x = rect.minX + rect.width * frac
            let y = rect.midY - CGFloat(sin(Double(frac) * Double.pi * 2.0) * 3.5)
            if i == 0 { p.move(to: CGPoint(x: x, y: y)) }
            else { p.addLine(to: CGPoint(x: x, y: y)) }
        }
        return p
    }
}

private struct InkSailboatGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        // 主帆
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - 1.5, y: rect.maxY * 0.68),
            control: CGPoint(x: rect.maxX, y: rect.midY * 0.55)
        )
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY * 0.68))
        p.closeSubpath()
        // 前帆
        p.move(to: CGPoint(x: rect.midX - 1.2, y: rect.maxY * 0.16))
        p.addLine(to: CGPoint(x: rect.minX + 2.0, y: rect.maxY * 0.68))
        p.addLine(to: CGPoint(x: rect.midX - 1.2, y: rect.maxY * 0.68))
        p.closeSubpath()
        // 船身
        p.move(to: CGPoint(x: rect.minX + 0.5, y: rect.maxY * 0.76))
        p.addLine(to: CGPoint(x: rect.maxX - 0.5, y: rect.maxY * 0.76))
        p.addLine(to: CGPoint(x: rect.maxX - 2.6, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + 2.6, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
