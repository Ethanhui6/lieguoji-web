import SwiftUI
import UIKit

/// 按住选向、松手执行。中心留空透出地图，只有跨扇区才更新视图。
struct RadialWheelAction: Identifiable {
    let id: String
    let title: String
    var detail: String = ""
    let glyph: PhosphorGlyph
    let action: () -> Void
}

enum WheelSelection {
    /// A fixed origin keeps the dead zone beneath the finger, even at a clamped edge.
    static func index(point: CGPoint, origin: CGPoint, count: Int, previous: Int?) -> Int? {
        let dx = point.x - origin.x, dy = point.y - origin.y
        guard count > 0, dx.isFinite, dy.isFinite, hypot(dx, dy) >= 30 else { return nil }
        let turn = 2 * Double.pi, step = turn / Double(count)
        let angle = atan2(Double(dy), Double(dx)) + .pi / 2
        if let last = previous, last >= 0, last < count {
            let delta = (angle - Double(last) * step).remainder(dividingBy: turn)
            if abs(delta) < step * 0.5 + 4.5 * .pi / 180 { return last }
        }
        let normalized = (angle + step * 0.5 + turn).truncatingRemainder(dividingBy: turn)
        return min(count - 1, Int(normalized / step))
    }
}

@MainActor
private final class RadialDragTracker: ObservableObject {
    @Published var activeIndex: Int? = nil
    @Published var pinnedForTap: Bool = false

    private(set) var hasLeftDeadZone: Bool = false
    private var committed: Bool = false

    private let selectGen = UISelectionFeedbackGenerator()
    private let confirmGen = UIImpactFeedbackGenerator(style: .rigid)
    private let cancelGen = UIImpactFeedbackGenerator(style: .soft)

    func begin() {
        hasLeftDeadZone = false
        pinnedForTap = false
        committed = false
        activeIndex = nil
        selectGen.prepare()
        confirmGen.prepare()
        cancelGen.prepare()
    }

    func update(point: CGPoint, origin: CGPoint, count: Int) {
        guard !committed, count > 0 else { return }
        let rawIndex = WheelSelection.index(point: point, origin: origin, count: count, previous: activeIndex)
        if rawIndex != nil { hasLeftDeadZone = true }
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
        if !hasLeftDeadZone {
            pinnedForTap = true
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
        // 视觉扇面让出地图，点击区域仍覆盖完整方向。两侧短边与内外圆弧平滑相接。
        if gapPoints == 0 {
            p.addArc(center: center, radius: outerRadius, startAngle: oStart, endAngle: oEnd, clockwise: false)
            p.addArc(center: center, radius: innerRadius, startAngle: iEnd, endAngle: iStart, clockwise: true)
        } else {
            func point(_ r: CGFloat, _ theta: Double) -> CGPoint {
                CGPoint(x: center.x + r * CGFloat(cos(theta)), y: center.y + r * CGFloat(sin(theta)))
            }
            let start = startAngle.radians, end = endAngle.radians
            let outerCut = 10.0 / Double(outerRadius), innerCut = 7.0 / Double(innerRadius)
            let edgeOuter = outerRadius - 10, edgeInner = innerRadius + 7
            let padOuter = Double(gapPoints / edgeOuter) * 0.5
            let padInner = Double(gapPoints / edgeInner) * 0.5
            let first = oStart.radians + outerCut
            p.addArc(center: center, radius: outerRadius, startAngle: .radians(first),
                     endAngle: .radians(oEnd.radians - outerCut), clockwise: false)
            p.addQuadCurve(to: point(edgeOuter, end - padOuter), control: point(outerRadius, oEnd.radians))
            p.addLine(to: point(edgeInner, end - padInner))
            p.addQuadCurve(to: point(innerRadius, iEnd.radians - innerCut), control: point(innerRadius, iEnd.radians))
            p.addArc(center: center, radius: innerRadius, startAngle: .radians(iEnd.radians - innerCut),
                     endAngle: .radians(iStart.radians + innerCut), clockwise: true)
            p.addQuadCurve(to: point(edgeInner, start + padInner), control: point(innerRadius, iStart.radians))
            p.addLine(to: point(edgeOuter, start + padOuter))
            p.addQuadCurve(to: point(outerRadius, first), control: point(outerRadius, oStart.radians))
        }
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
    var activeIndex: Int? = nil
    var onSelectAction: ((Int) -> Void)? = nil
    var onCenterAction: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var highContrast
    private let innerRadius: CGFloat = 51
    private let outerRadius: CGFloat = 111

    var body: some View {
        let step = 2 * Double.pi / Double(max(1, actions.count))
        ZStack {
            ForEach(actions.indices, id: \.self) { i in
                let item = actions[i]
                let angle = -Double.pi / 2 + Double(i) * step
                let a = Angle.radians(angle - step * 0.5)
                let b = Angle.radians(angle + step * 0.5)
                let lit = activeIndex == i
                let wedge = RadialWedgeShape(startAngle: a, endAngle: b, innerRadius: innerRadius,
                                             outerRadius: outerRadius, gapPoints: 7.2)
                let dx = CGFloat(cos(angle)), dy = CGFloat(sin(angle))
                let lift: CGFloat = reduceMotion ? 0 : (open ? (lit ? 6 : 0) : -12)
                Button {
                    onSelectAction?(i)
                } label: {
                    ZStack {
                        wedge.fill(GiltTokens.Palette.bar.opacity(highContrast || lit ? 1 : 0.85))
                        wedge.fill(Theme.mark).opacity(lit ? 1 : 0)
                        wedge.stroke(lit ? Theme.goldRim : Theme.hairline.opacity(0.6), lineWidth: 0.65)
                        RadialRimArcShape(startAngle: .radians(a.radians + 0.16), endAngle: .radians(b.radians - 0.16), radius: outerRadius - 3)
                            .stroke(Theme.goldDeep.opacity(lit ? 1 : 0.49), style: StrokeStyle(lineWidth: lit ? 1.6 : 0.72, lineCap: .round))
                        VStack(spacing: 3) {
                            PhosphorIcon(glyph: item.glyph, size: 16, weight: lit ? .fill : .light)
                                .foregroundStyle(lit ? Theme.tealInk : Theme.goldDeep)
                            Text(item.title).font(Theme.kai(13)).foregroundStyle(Theme.ink)
                                .lineLimit(1).minimumScaleFactor(0.84)
                        }
                        .frame(width: 56)
                        .offset(x: dx * 81, y: dy * 81)
                    }
                    .frame(width: outerRadius * 2, height: outerRadius * 2)
                    .contentShape(RadialWedgeShape(startAngle: a, endAngle: b, innerRadius: innerRadius,
                                                   outerRadius: outerRadius, gapPoints: 0))
                }
                .buttonStyle(.giltSubtle)
                .offset(x: dx * lift, y: dy * lift)
                .opacity(open ? 1 : 0)
                .scaleEffect(reduceMotion || open ? 1 : 0.93)
                .animation(reduceMotion ? nil : .spring(response: 0.21, dampingFraction: 0.86), value: activeIndex)
                .accessibilityLabel(item.title)
                .accessibilityHint(item.detail)
            }
            Circle().fill(Color.clear).frame(width: 88, height: 88)
                .contentShape(Circle()).onTapGesture { onCenterAction?() }
                .accessibilityLabel("收起指令").accessibilityAddTraits(.isButton)
        }
        .frame(width: 242, height: 242)
        .allowsHitTesting(open)
    }
}

/// 地图全屏安全夹持的上下文 6 扇区按住拖选微操浮层。
struct MapRadialQuickOverlay: View {
    @ObservedObject var model: GameModel
    let controller: MapController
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
        let margin = min(124, canvasSize.width / 2)
        let vertical = min(126, canvasSize.height / 2)
        return CGPoint(x: min(max(margin, anchor.x), canvasSize.width - margin),
                       y: min(max(vertical, anchor.y), canvasSize.height - vertical))
    }

    private func closeSmoothly(afterExecute: (() -> Void)? = nil) {
        controller.onLongPressDrag = nil
        guard open else { return }
        withAnimation(.easeOut(duration: reduceMotion ? 0.07 : 0.12)) { open = false }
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
            let ownerColor = nation.map { Names.color($0.color) } ?? Theme.goldDeep
            let center = clampedCenter
            let origin = anchor

            let actions: [RadialWheelAction] = {
                if owner < 0 {
                    return [
                        RadialWheelAction(id: "found", title: "和平立国", detail: "在\(p.name)建立全新势力", glyph: .flag) {
                            Task {
                                let e = await model.foundNation(province, war: false)
                                say(e ?? "已在\(p.name)建立新国")
                            }
                        },
                        RadialWheelAction(id: "rebel", title: "举兵立国", detail: "于\(p.name)揭竿起势", glyph: .military) {
                            Task {
                                let e = await model.foundNation(province, war: true)
                                say(e ?? "已在\(p.name)举兵立国")
                            }
                        },
                        RadialWheelAction(id: "prov", title: "州郡详览", detail: "查看\(p.name)地理与物产", glyph: .region) {
                            onOpenProvince(province)
                        },
                        RadialWheelAction(id: "more", title: "全部天命", detail: "展开完整州郡操控台", glyph: .magicWand) {
                            onOpenQuickSheet(province)
                        },
                        RadialWheelAction(id: "fort", title: "筑修要塞", detail: "提前加固\(p.name)险隘城防", glyph: .shieldStar) {
                            Task {
                                let e = await model.editProvince(province, population: nil, fortress: true)
                                say(e ?? "\(p.name)要塞已加筑完备")
                            }
                        },
                        RadialWheelAction(id: "focus", title: "移近检视", detail: "平滑移近聚焦\(p.name)", glyph: .brush) {
                            controller.fly(to: province)
                        },
                    ]
                }
                return [
                    RadialWheelAction(id: "rally", title: "全军来援", detail: "调集本国各军至\(p.name)", glyph: .march) {
                        Task {
                            guard let current = model.state, current.owners.indices.contains(province),
                                  current.owners[province] == owner else { say("州郡归属已改变"); return }
                            let indices = current.armies.indices.filter { current.armies[$0].nation == owner }
                            let out = await model.rts(armies: indices, to: province, defend: false)
                            say(out.ok ? "\(indices.count) 支军队开赴\(p.name)" : out.reason)
                        }
                    },
                    RadialWheelAction(id: "muster", title: "速募三军", detail: "在\(p.name)立即整编 3 支新军", glyph: .military) {
                        Task {
                            let e = await model.addArmy(owner, province: province, count: 3, at: world)
                            if e == nil { model.playMuster(nation: owner, province: province, count: 3, at: world) }
                            say(e ?? "已在\(p.name)集结 3 支新军")
                        }
                    },
                    RadialWheelAction(id: "prov", title: "州郡详览", detail: "\(p.name) · 驻军与物产", glyph: .region) {
                        onOpenProvince(province)
                    },
                    RadialWheelAction(id: "more", title: "全部天命", detail: "打开\(p.name)完整六栏天命台", glyph: .magicWand) {
                        onOpenQuickSheet(province)
                    },
                    RadialWheelAction(id: "nation", title: "所属国政", detail: "检视「\(nation?.name ?? "")」朝政外交", glyph: .nation) {
                        onOpenNation(owner)
                    },
                    RadialWheelAction(id: "defend", title: "全军固守", detail: "调集本国各军固守\(p.name)", glyph: .fortress) {
                        Task {
                            guard let current = model.state, current.owners.indices.contains(province),
                                  current.owners[province] == owner else { say("州郡归属已改变"); return }
                            let indices = current.armies.indices.filter { current.armies[$0].nation == owner }
                            let out = await model.rts(armies: indices, to: province, defend: true)
                            say(out.ok ? "\(indices.count) 支军队固守\(p.name)" : out.reason)
                        }
                    },
                ]
            }()

            let activeAction = tracker.activeIndex.flatMap { actions.indices.contains($0) ? actions[$0] : nil }
            let caption = activeAction?.detail ?? (tracker.pinnedForTap ? "\(p.name) · 轻点指令" : "\(p.name) · 滑回中心取消")
            let below = center.y < 191
            let captionY = below ? center.y + 142 : center.y - 142
            let captionWidth = max(1, min(236, canvasSize.width - 24))

            ZStack {
                Color.clear.ignoresSafeArea().contentShape(Rectangle()).onTapGesture { closeSmoothly() }
                if captionY > 24 && captionY < canvasSize.height - 24 {
                    HStack(spacing: 7) {
                        Circle().fill(ownerColor).frame(width: 5, height: 5)
                        Text(caption).font(Theme.kai(13.5)).foregroundStyle(Theme.ink)
                            .lineLimit(1).minimumScaleFactor(0.85)
                            .contentTransition(.opacity)
                    }
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(Theme.folioSurface.opacity(0.96), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .frame(maxWidth: captionWidth)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: caption)
                    .position(x: center.x, y: captionY)
                    .opacity(open ? 1 : 0)
                    .allowsHitTesting(false)
                }
                RadialActionWheel(
                    actions: actions,
                    open: $open,
                    activeIndex: tracker.activeIndex,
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
                withAnimation(reduceMotion ? .easeOut(duration: 0.09) : .spring(response: 0.24, dampingFraction: 0.88)) { open = true }
                controller.onLongPressDrag = { phase, pt in
                    switch phase {
                    case .began:
                        tracker.begin()
                    case .changed:
                        tracker.update(point: pt, origin: origin, count: actions.count)
                    case .ended:
                        tracker.update(point: pt, origin: origin, count: actions.count)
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
                controller.flushWheelGesture()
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
                        .foregroundStyle(Theme.tealInk)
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
                                .fill(isCur ? Theme.tealInk : Theme.ink2.opacity(0.35))
                                .frame(width: isCur ? 6 : 4, height: isCur ? 6 : 4)
                                .position(x: px, y: py)
                                .onTapGesture {
                                    jump(to: yr, idx: idx)
                                }
                        }

                        // 微型古帆船（随年份距离自适应航行时长）
                        InkSailboatGlyph()
                            .fill(Theme.tealInk)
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
                                    .foregroundStyle(on ? Theme.tealInk : Theme.ink2)
                                    .padding(.horizontal, 7.5)
                                    .frame(height: 24)
                                    .background(
                                        on ? Theme.tealInk.opacity(0.10) : Theme.wash.opacity(0.48),
                                        in: Capsule()
                                    )
                                    .overlay(
                                        Capsule().strokeBorder(on ? Theme.tealInk.opacity(0.45) : Theme.hairline, lineWidth: 0.6)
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
