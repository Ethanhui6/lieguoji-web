import SwiftUI
import UIKit

/// 轮盘上只放双字题签，完整命令由指示条、读屏与确认页提供。
enum WheelCommand: String {
    case rally, muster, province, more, nation, defend, found, rebel, fort, focus

    static func choices(owner: Int) -> [Self] {
        owner < 0 ? [.found, .rebel, .province, .more, .fort, .focus]
                  : [.rally, .muster, .province, .more, .nation, .defend]
    }

    /// v42.0.4：长按轮盘松手即刻执行，不再弹出任何系统级确认弹窗。
    var requiresConfirmation: Bool { false }
}

private extension WheelCommand {
    var label: (short: String, full: String, glyph: PhosphorGlyph) {
        switch self {
        case .rally: return ("来援", "全军来援", .march)
        case .muster: return ("速募", "速募三军", .military)
        case .province: return ("州郡", "州郡详览", .region)
        case .more: return ("天命", "全部天命", .magicWand)
        case .nation: return ("国政", "所属国政", .nation)
        case .defend: return ("固守", "全军固守", .fortress)
        case .found: return ("立国", "和平立国", .flag)
        case .rebel: return ("举兵", "举兵立国", .military)
        case .fort: return ("筑塞", "筑修要塞", .shieldStar)
        case .focus: return ("移近", "移近检视", .compass)
        }
    }

    var hint: String {
        switch self {
        case .rally, .defend, .muster, .rebel, .found, .fort: return "松手即发"
        case .province, .more, .nation, .focus: return "松手打开"
        }
    }
}

/// Only the artwork is clamped. Direction changes and placement always use
/// the gesture's original screen point and its already unprojected world point.
struct QuickWheelFrame {
    let center: CGPoint
    let caption: CGPoint
    let captionWidth: CGFloat

    init(anchor: CGPoint, size: CGSize, top: CGFloat, bottom: CGFloat,
         leading: CGFloat = 0, trailing: CGFloat = 0) {
        let w = max(1, size.width), h = max(1, size.height)
        let side = max(0, (w - 248) / 2)
        let left = max(0, min(leading, side)), right = w - max(0, min(trailing, side))
        let radius = min(124, (right - left) / 2)
        let x = min(max(left + radius, anchor.x), right - radius)
        let t = max(0, min(top, (h - 244) / 2)), b = max(0, min(bottom, (h - 244) / 2))
        let inset = min(122, (h - t - b) / 2)
        let y = min(max(t + inset, anchor.y), h - b - inset)
        center = CGPoint(x: x, y: y)
        let above = y - t >= h - b - y
        if max(y - t, h - b - y) >= 174 {
            captionWidth = max(1, min(276, right - left - 24))
            let margin = captionWidth / 2 + 12
            caption = CGPoint(x: min(right - margin, max(left + margin, x)), y: y + (above ? -148 : 148))
        } else {
            // A short landscape window has room for a caption beside the wheel.
            let free = max(x - left, right - x) - 132
            captionWidth = free >= 116 ? min(232, free - 12) : 0
            caption = CGPoint(x: x + (x - left > right - x ? -1 : 1) * (132 + captionWidth / 2), y: y)
        }
    }
}

enum WheelSelection {
    /// 死区缩至 18pt 兼顾零误触与瞬间跟手；近屏幕四周夹持时优先以实际可见轮盘圆心做 1:1 扇区跟随。
    static func index(point: CGPoint, origin: CGPoint, count: Int, previous: Int?) -> Int? {
        let dx = point.x - origin.x, dy = point.y - origin.y
        guard count > 0, dx.isFinite, dy.isFinite, hypot(dx, dy) >= 18 else { return nil }
        return sector(dx: dx, dy: dy, count: count, previous: previous)
    }

    static func index(point: CGPoint, anchor: CGPoint, wheelCenter: CGPoint, count: Int,
                      previous: Int?, hasLeftOrigin: Bool) -> Int? {
        guard count > 0, point.x.isFinite, point.y.isFinite else { return nil }
        let shift = hypot(wheelCenter.x - anchor.x, wheelCenter.y - anchor.y)
        if shift <= 8 {
            return index(point: point, origin: wheelCenter, count: count, previous: previous)
        }
        // 屏幕四周夹持场景：手指仍在原始落点微抖时不误选；一旦滑离 14pt 即按视觉轮盘圆心 1:1 跟手选区，滑回轮心 22pt 取消。
        if !hasLeftOrigin && hypot(point.x - anchor.x, point.y - anchor.y) < 14 {
            return nil
        }
        let dx = point.x - wheelCenter.x, dy = point.y - wheelCenter.y
        guard hypot(dx, dy) >= 22 else { return nil }
        return sector(dx: dx, dy: dy, count: count, previous: previous)
    }

    private static func sector(dx: CGFloat, dy: CGFloat, count: Int, previous: Int?) -> Int {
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

/// A single release can either commit, pin for a tap, or cancel. A late
/// second release cannot turn a cancelled gesture into a new order.
struct WheelPress {
    enum Outcome: Equatable { case execute(Int), pinForTap, cancel, ignore }
    private(set) var activeIndex: Int?
    private(set) var pinnedForTap = false
    private var leftCenter = false
    private var committed = false

    mutating func update(point: CGPoint, origin: CGPoint, count: Int) {
        update(point: point, anchor: origin, wheelCenter: origin, count: count)
    }
    mutating func update(point: CGPoint, anchor: CGPoint, wheelCenter: CGPoint, count: Int) {
        guard !committed, !pinnedForTap else { return }
        if !leftCenter && point.x.isFinite && point.y.isFinite && hypot(point.x - anchor.x, point.y - anchor.y) >= 14 {
            leftCenter = true
        }
        activeIndex = WheelSelection.index(
            point: point,
            anchor: anchor,
            wheelCenter: wheelCenter,
            count: count,
            previous: activeIndex,
            hasLeftOrigin: leftCenter
        )
        if activeIndex != nil { leftCenter = true }
    }
    mutating func end(cancelled: Bool) -> Outcome {
        guard !committed else { return .ignore }
        if cancelled { committed = true; return .cancel }
        guard !pinnedForTap else { return .ignore }
        if let index = activeIndex { committed = true; return .execute(index) }
        if leftCenter { committed = true; return .cancel }
        pinnedForTap = true
        return .pinForTap
    }
    mutating func tap() -> Bool {
        guard !committed else { return false }
        committed = true
        return true
    }
}

@MainActor
private final class RadialDragTracker: ObservableObject {
    @Published private(set) var activeIndex: Int?
    @Published private(set) var pinnedForTap = false
    @Published private(set) var dragPoint: CGPoint?
    private var press = WheelPress()
    private let selectGen = UISelectionFeedbackGenerator()
    private let confirmGen = UIImpactFeedbackGenerator(style: .rigid)
    private let cancelGen = UIImpactFeedbackGenerator(style: .soft)

    func begin() {
        press = WheelPress()
        pinnedForTap = false
        activeIndex = nil
        dragPoint = nil
        selectGen.prepare()
        confirmGen.prepare()
        cancelGen.prepare()
    }
    func update(point: CGPoint, anchor: CGPoint, wheelCenter: CGPoint, count: Int) {
        if point.x.isFinite && point.y.isFinite {
            dragPoint = point
        }
        press.update(point: point, anchor: anchor, wheelCenter: wheelCenter, count: count)
        if activeIndex != press.activeIndex {
            activeIndex = press.activeIndex
            if GameFeel.shared.haptics { selectGen.selectionChanged() }
        }
    }
    func end(cancelled: Bool) -> WheelPress.Outcome {
        dragPoint = nil
        let result = press.end(cancelled: cancelled)
        if press.pinnedForTap != pinnedForTap { pinnedForTap = press.pinnedForTap }
        if GameFeel.shared.haptics {
            switch result {
            case .cancel: cancelGen.impactOccurred(intensity: 0.6)
            case .execute: confirmGen.impactOccurred(intensity: 0.85)
            default: break
            }
        }
        return result
    }
    func markCommittedByTap() -> Bool {
        guard press.tap() else { return false }
        dragPoint = nil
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
    let actions: [WheelCommand]
    @Binding var open: Bool
    var activeIndex: Int? = nil
    var pointerOffset: CGSize? = nil
    var onSelectAction: ((Int) -> Void)? = nil
    var onCenterAction: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var highContrast
    private let innerRadius: CGFloat = 47
    private let outerRadius: CGFloat = 112

    var body: some View {
        let step = 2 * Double.pi / Double(max(1, actions.count))
        ZStack {
            ForEach(actions.indices, id: \.self) { i in
                let item = actions[i].label
                let angle = -Double.pi / 2 + Double(i) * step
                let a = Angle.radians(angle - step * 0.5)
                let b = Angle.radians(angle + step * 0.5)
                let lit = activeIndex == i
                let wedge = RadialWedgeShape(startAngle: a, endAngle: b, innerRadius: innerRadius,
                                             outerRadius: outerRadius, gapPoints: 5.5)
                let dx = CGFloat(cos(angle)), dy = CGFloat(sin(angle))
                let lift: CGFloat = reduceMotion ? 0 : (open ? (lit ? 5 : 0) : -12)
                Button {
                    onSelectAction?(i)
                } label: {
                    ZStack {
                        wedge.fill(GiltTokens.Palette.bar.opacity(highContrast || lit ? 1 : 0.88))
                        wedge.fill(Theme.mark).opacity(lit ? 1 : 0)
                        wedge.stroke(lit ? Theme.goldRim : Theme.hairline.opacity(0.6), lineWidth: lit ? 1.15 : 0.65)
                        RadialRimArcShape(startAngle: .radians(a.radians + 0.16), endAngle: .radians(b.radians - 0.16), radius: outerRadius - 3)
                            .stroke(Theme.goldDeep.opacity(lit ? 1 : 0.49), style: StrokeStyle(lineWidth: lit ? 2.0 : 0.72, lineCap: .round))
                        VStack(spacing: 2) {
                            PhosphorIcon(glyph: item.glyph, size: 17, weight: lit ? .fill : .light)
                                .foregroundStyle(lit ? Theme.tealInk : Theme.goldDeep)
                            Text(item.short).font(Theme.kai(15)).foregroundStyle(Theme.ink)
                                .lineLimit(1).minimumScaleFactor(0.84)
                        }
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        .frame(width: 44, height: 46)
                        .offset(x: dx * 79, y: dy * 79)
                    }
                    .frame(width: outerRadius * 2, height: outerRadius * 2)
                    .contentShape(RadialWedgeShape(startAngle: a, endAngle: b, innerRadius: innerRadius,
                                                   outerRadius: outerRadius, gapPoints: 0))
                }
                .buttonStyle(.giltSubtle)
                .contentShape(RadialWedgeShape(startAngle: a, endAngle: b, innerRadius: innerRadius,
                                               outerRadius: outerRadius, gapPoints: 0))
                .offset(x: dx * lift, y: dy * lift)
                .opacity(open ? 1 : 0)
                .scaleEffect(reduceMotion || open ? 1 : 0.93)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.065), value: activeIndex)
                .accessibilityLabel(item.full)
                .accessibilityHint(actions[i].hint)
                .accessibilityIdentifier("quick.wheel." + actions[i].rawValue)
            }

            // 120Hz 实时指向标：零弹簧滞后直跟指尖方向，滑入中心环即刻亮起取消提示。
            if open {
                Circle()
                    .strokeBorder(activeIndex == nil ? Theme.goldDeep.opacity(0.55) : Theme.hairline.opacity(0.45), lineWidth: 1.0)
                    .background(Circle().fill(GiltTokens.Palette.bar.opacity(activeIndex == nil ? 0.52 : 0.28)))
                    .frame(width: 44, height: 44)
                    .allowsHitTesting(false)

                if let offset = pointerOffset {
                    let dist = hypot(offset.width, offset.height)
                    if dist >= 6 {
                        let clampedR = min(outerRadius - 12, dist)
                        let nx = offset.width / dist
                        let ny = offset.height / dist
                        Path { path in
                            path.move(to: CGPoint(x: 121, y: 121))
                            path.addLine(to: CGPoint(x: 121 + nx * clampedR, y: 121 + ny * clampedR))
                        }
                        .stroke(Theme.goldDeep.opacity(activeIndex == nil ? 0.45 : 0.85),
                                style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                        .frame(width: 242, height: 242)
                        .allowsHitTesting(false)
                        .animation(nil, value: pointerOffset)

                        Circle()
                            .fill(activeIndex == nil ? Theme.goldDeep.opacity(0.6) : Theme.amber)
                            .overlay(Circle().strokeBorder(GiltTokens.Palette.bar, lineWidth: 1.2))
                            .frame(width: activeIndex == nil ? 8 : 11, height: activeIndex == nil ? 8 : 11)
                            .offset(x: nx * min(innerRadius - 3, dist), y: ny * min(innerRadius - 3, dist))
                            .allowsHitTesting(false)
                            .animation(nil, value: pointerOffset)
                    }
                }
            }

            Button { onCenterAction?() } label: {
                Circle().fill(Theme.ink.opacity(0)).frame(width: 88, height: 88).contentShape(Circle())
            }
            .buttonStyle(.giltSubtle)
            .accessibilityLabel("收起指令")
        }
        .frame(width: 242, height: 242)
        .allowsHitTesting(open)
    }
}

/// 地图全屏安全夹持的上下文 6 扇区按住拖选微操浮层。
/// v42.0.4：剥离 `@ObservedObject` 彻底避免模拟推演心跳打断 120Hz 拖选；松手即刻执行，无系统确认弹窗。
struct MapRadialQuickOverlay: View {
    let model: GameModel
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

    private struct Snapshot {
        let name: String
        let owner: Int
        let color: Color
        let target: QuickTarget
        let actions: [WheelCommand]
    }
    @State private var snapshot: Snapshot?
    @State private var wheelFrameCenter: CGPoint = .zero
    @State private var localAnchorPoint: CGPoint = .zero
    @State private var globalOriginOffset: CGPoint = .zero

    private func makeSnapshot() -> Snapshot? {
        guard let map = model.map, let state = model.state,
              map.meta.provinces.indices.contains(province), state.owners.indices.contains(province) else { return nil }
        let p = map.meta.provinces[province]
        let owner = state.owners[province]
        let target = QuickTarget(model: model, province: province, owner: owner, world: world)
        let color = map.meta.nations.indices.contains(owner) ? Names.color(map.meta.nations[owner].color) : Theme.goldDeep
        return Snapshot(name: p.name, owner: owner, color: color, target: target, actions: WheelCommand.choices(owner: owner))
    }

    private func closeSmoothly() {
        guard open else { return }
        controller.onLongPressDrag = nil
        withAnimation(.easeOut(duration: reduceMotion ? 0.06 : 0.11)) {
            open = false
            onDismiss()
        }
    }

    private func fail(_ reason: String) {
        guard open else { return }
        closeSmoothly()
        GameFeel.shared.notify(.error)
        say(reason.isEmpty ? "未能执行，请核对当前州郡。" : reason)
    }

    private func executeImmediately(_ command: WheelCommand, snap: Snapshot) {
        guard open else { return }
        let target = snap.target
        guard target.matches(model), let live = model.state else {
            fail("世界或州郡归属已变化，请重新长按。")
            return
        }
        controller.onLongPressDrag = nil
        switch command {
        case .province:
            closeSmoothly()
            onOpenProvince(province)
            return
        case .more:
            closeSmoothly()
            onOpenQuickSheet(province)
            return
        case .nation:
            closeSmoothly()
            onOpenNation(target.owner)
            return
        case .focus:
            closeSmoothly()
            controller.fly(to: province)
            return
        default:
            break
        }

        let roster: QuickRoster?
        if command == .rally || command == .defend {
            guard let orders = QuickRoster(live, owner: target.owner) else {
                fail("该国没有可调遣的军团。")
                return
            }
            roster = orders
        } else {
            roster = nil
        }

        closeSmoothly()
        Task { @MainActor in
            guard target.matches(model), let latest = model.state else {
                say("世界或州郡归属已变化，指令已取消。")
                return
            }
            let error: String?
            let success: String
            switch command {
            case .rally, .defend:
                guard let indices = roster?.resolve(latest) else {
                    say("军团名册已变化，请重新核对。")
                    return
                }
                let defend = command == .defend
                let result = await model.rts(armies: indices, to: target.province, defend: defend)
                error = result.ok ? nil : result.reason
                success = "\(indices.count) 支军队" + (defend ? "奉命固守\(snap.name)" : "已奉命来援\(snap.name)")
            case .muster:
                error = await model.addArmy(target.owner, province: target.province, count: 3, at: target.world)
                success = "已在\(snap.name)集结 3 支新军"
                if error == nil && target.matches(model) {
                    model.playMuster(nation: target.owner, province: target.province, count: 3, at: target.world)
                }
            case .found, .rebel:
                error = await model.foundNation(target.province, war: command == .rebel)
                success = command == .rebel ? "已在\(snap.name)举兵立国" : "已在\(snap.name)立国"
            case .fort:
                error = await model.editProvince(target.province, population: nil, fortress: true)
                success = "\(snap.name)要塞已筑"
            default:
                return
            }
            guard target.sameWorld(model) else { return }
            GameFeel.shared.notify(error == nil ? .success : .error)
            if let error { say(error.isEmpty ? "指令未能执行，请稍后重试。" : error) }
            else { say(success) }
        }
    }

    private func arm(_ snap: Snapshot, localAnchor: CGPoint, frameCenter: CGPoint, globalOrigin: CGPoint) {
        wheelFrameCenter = frameCenter
        localAnchorPoint = localAnchor
        globalOriginOffset = globalOrigin
        guard !open else { return }
        snapshot = snap
        tracker.begin()
        withAnimation(reduceMotion ? .easeOut(duration: 0.08) : .spring(response: 0.20, dampingFraction: 0.88)) { open = true }
        controller.onLongPressDrag = { phase, rawPt in
            let pt = CGPoint(x: rawPt.x - globalOriginOffset.x, y: rawPt.y - globalOriginOffset.y)
            switch phase {
            case .began:
                tracker.begin()
            case .changed:
                tracker.update(point: pt, anchor: localAnchorPoint, wheelCenter: wheelFrameCenter, count: snap.actions.count)
            case .ended:
                tracker.update(point: pt, anchor: localAnchorPoint, wheelCenter: wheelFrameCenter, count: snap.actions.count)
                switch tracker.end(cancelled: false) {
                case .execute(let idx):
                    guard snap.actions.indices.contains(idx) else { closeSmoothly(); return }
                    executeImmediately(snap.actions[idx], snap: snap)
                case .pinForTap: break
                case .cancel: closeSmoothly()
                case .ignore: break
                }
            case .cancelled:
                _ = tracker.end(cancelled: true)
                closeSmoothly()
            }
        }
        controller.flushWheelGesture()
    }

    var body: some View {
        let activeSnap = snapshot ?? makeSnapshot()
        if let snap = activeSnap {
            let selected = tracker.activeIndex.flatMap { snap.actions.indices.contains($0) ? snap.actions[$0] : nil }
            let caption = selected.map { "\($0.label.full) · \($0.hint)" }
                ?? (tracker.pinnedForTap ? "\(snap.name) · 轻点指令" : "\(snap.name) · 滑向扇区松手即发")
            GeometryReader { outer in
                let safe = outer.safeAreaInsets
                GeometryReader { full in
                    let globalOrigin = full.frame(in: .global).origin
                    let localAnchor = CGPoint(x: anchor.x - globalOrigin.x, y: anchor.y - globalOrigin.y)
                    let fullSize = full.size.width > 1 && full.size.height > 1 ? full.size : canvasSize
                    let frame = QuickWheelFrame(
                        anchor: localAnchor,
                        size: fullSize,
                        top: safe.top,
                        bottom: safe.bottom,
                        leading: safe.leading,
                        trailing: safe.trailing
                    )
                    let pointerOffset: CGSize? = tracker.dragPoint.map {
                        CGSize(width: $0.x - frame.center.x, height: $0.y - frame.center.y)
                    }
                    ZStack {
                        Rectangle().fill(Theme.ink.opacity(0)).ignoresSafeArea().contentShape(Rectangle()).onTapGesture { closeSmoothly() }
                        if frame.captionWidth > 0 {
                            HStack(spacing: 7) {
                                Circle().fill(snap.color).frame(width: 6, height: 6)
                                Text(caption).font(Theme.kai(14)).foregroundStyle(Theme.ink)
                                    .lineLimit(2).multilineTextAlignment(.center)
                            }
                            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                            .padding(.horizontal, 12).frame(maxWidth: frame.captionWidth, minHeight: 38)
                            .background(Theme.folioSurface.opacity(0.97), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous)
                                    .strokeBorder(selected != nil ? Theme.goldRim : Theme.hairline, lineWidth: 0.9)
                            )
                            .shadow(color: GiltTokens.Palette.shadowLift, radius: 10, y: 4)
                            .position(frame.caption).opacity(open ? 1 : 0).allowsHitTesting(false)
                        }
                        RadialActionWheel(
                            actions: snap.actions,
                            open: $open,
                            activeIndex: tracker.activeIndex,
                            pointerOffset: pointerOffset,
                            onSelectAction: { idx in
                                guard snap.actions.indices.contains(idx), tracker.markCommittedByTap() else { return }
                                executeImmediately(snap.actions[idx], snap: snap)
                            },
                            onCenterAction: { closeSmoothly() }
                        )
                        .position(frame.center)
                    }
                    .onAppear {
                        arm(snap, localAnchor: localAnchor, frameCenter: frame.center, globalOrigin: globalOrigin)
                    }
                    .onChange(of: frame.center) { _, nextCenter in
                        wheelFrameCenter = nextCenter
                        localAnchorPoint = localAnchor
                        globalOriginOffset = globalOrigin
                    }
                }
                .ignoresSafeArea()
            }
            .onDisappear { controller.onLongPressDrag = nil }
        } else {
            Rectangle().fill(Theme.ink.opacity(0))
                .onAppear { controller.onLongPressDrag = nil; onDismiss() }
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
