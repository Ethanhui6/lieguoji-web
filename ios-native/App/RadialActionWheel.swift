import SwiftUI
import UIKit

/// 地图触点来自按下时的镜头。军标只带身份，不把数组下标或行军路线留到松手时。
struct MapQuickPress: Identifiable {
    let id = UUID()
    let worldID: UUID
    let province: Int?
    let point: CGPoint
    let world: SIMD2<Double>
    let water: Bool
    let canDeploy: Bool
    let nearby: NearbyUnits?
    let harbour: HarbourAnchor?
    var listOnly = false
}

/// 六个扇区在一次手势内保持位置不变。不可执行的命令在展开前替换。
enum WheelCommand: String {
    case rally, muster, province, more, nation, defend, focus, mark, overview, editor
    case army, fleet, units, march, retreat, halt, sail, anchor, watch, unwatch
    case military, navy, nations, port

    static func choices(owner: Int, canDeploy: Bool = true, hasForces: Bool = true) -> [Self] {
        guard owner >= 0 else { return [.focus, .mark, .province, .more, .nations, .overview] }
        return [hasForces ? .rally : .focus, canDeploy ? .muster : .mark, .province, .more,
                .nation, hasForces ? .defend : .overview]
    }

    static func unit(fleet: Bool, watched: Bool, move: Bool, halt: Bool, retreat: Bool,
                     ground: Bool) -> [Self] {
        let watch: Self = watched ? .unwatch : .watch
        if fleet {
            return [move ? .sail : .focus, halt ? .anchor : .mark, .fleet, watch, .nation, .navy]
        }
        return [move ? .march : .focus, halt ? .halt : .mark, .army, watch, .nation,
                retreat ? .retreat : (ground ? .more : .military)]
    }

    static func fleetChoices(watched: Bool, crew: Int, decision: String, travel: String, hasPort: Bool) -> [Self] {
        let available = crew > 0 && decision != "busy"
        return unit(fleet: true, watched: watched, move: available && hasPort,
                    halt: available && (travel == "moving" || travel == "blocked"),
                    retreat: false, ground: false)
    }

    static func surroundings(ground: Bool, water: Bool, group: Bool, port: Bool) -> [Self] {
        if ground {
            return [group ? .units : .focus, .mark, .province, .more,
                    port || water ? .navy : .military, group ? .focus : .overview]
        }
        return [group ? .units : .focus, .mark, port ? .port : .nations, water ? .navy : .military,
                group ? .focus : .editor, .overview]
    }

    var requiresConfirmation: Bool { false }
}

private extension WheelCommand {
    var label: (short: String, full: String, glyph: PhosphorGlyph) {
        switch self {
        case .rally: return ("来援", "全军来援", .march)
        case .muster: return ("速募", "原地招募三军", .military)
        case .province: return ("州郡", "州郡详览", .region)
        case .more: return ("天命", "全部天命", .magicWand)
        case .nation: return ("国政", "所属国政", .nation)
        case .defend: return ("固守", "全军固守", .fortress)
        case .focus: return ("移近", "移近长按地点", .compass)
        case .mark: return ("标注", "在此添加标注", .flag)
        case .overview: return ("全图", "展开全图", .globe)
        case .editor: return ("编图", "地图编辑", .brush)
        case .army: return ("军团", "军团详情", .military)
        case .fleet: return ("舰队", "舰队详情", .boat)
        case .units: return ("选军", "选择此处的军队或港口", .users)
        case .march: return ("调兵", "选择行军目标", .march)
        case .retreat: return ("撤退", "选择撤退地点", .retreat)
        case .halt: return ("止步", "停止行军", .pause)
        case .sail: return ("起航", "选择目标港口", .boat)
        case .anchor: return ("下锚", "下锚待命", .anchor)
        case .watch: return ("关注", "关注这支部队", .eye)
        case .unwatch: return ("取关", "取消关注", .eyeClosed)
        case .military: return ("军情", "全军概览", .military)
        case .navy: return ("水师", "水师名册与船坞", .boat)
        case .nations: return ("列国", "列国一览", .nation)
        case .port: return ("近港", "查看图上最近的港口", .anchor)
        }
    }

    var hint: String {
        switch self {
        case .rally, .defend, .muster, .halt, .anchor, .watch, .unwatch: return "松手即发"
        case .march, .retreat, .sail: return "松手选目标"
        default: return "松手打开"
        }
    }
}

/// 按安全区域布置轮盘与题签，落点本身始终不动。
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
    /// 圆心的取消键、可见扇区外缘与落点分别排除误触。滑回原处永远不会选中靠边扇区。
    static func index(point: CGPoint, origin: CGPoint, count: Int, previous: Int?) -> Int? {
        let dx = point.x - origin.x, dy = point.y - origin.y
        guard count > 0, dx.isFinite, dy.isFinite, (45...126).contains(hypot(dx, dy)) else { return nil }
        return sector(dx: dx, dy: dy, count: count, previous: previous)
    }

    static func index(point: CGPoint, anchor: CGPoint, wheelCenter: CGPoint, count: Int,
                      previous: Int?, hasLeftOrigin: Bool) -> Int? {
        guard hasLeftOrigin, hypot(point.x - anchor.x, point.y - anchor.y) >= 24 else { return nil }
        return index(point: point, origin: wheelCenter, count: count, previous: previous)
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
        if !point.x.isFinite || !point.y.isFinite || hypot(point.x - anchor.x, point.y - anchor.y) >= 24 {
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
        guard pinnedForTap, !committed else { return false }
        committed = true
        return true
    }
}

@MainActor
private final class RadialDragTracker: ObservableObject {
    @Published private(set) var activeIndex: Int?
    @Published private(set) var pinnedForTap = false
    private var press = WheelPress()
    private let selectGen = UISelectionFeedbackGenerator()
    private let confirmGen = UIImpactFeedbackGenerator(style: .rigid)
    private let cancelGen = UIImpactFeedbackGenerator(style: .soft)

    func begin() {
        press = WheelPress()
        pinnedForTap = false
        activeIndex = nil
        guard GameFeel.shared.haptics else { return }
        selectGen.prepare()
        confirmGen.prepare()
        cancelGen.prepare()
    }
    func update(point: CGPoint, anchor: CGPoint, wheelCenter: CGPoint, count: Int) {
        press.update(point: point, anchor: anchor, wheelCenter: wheelCenter, count: count)
        if activeIndex != press.activeIndex {
            activeIndex = press.activeIndex
            if GameFeel.shared.haptics { selectGen.selectionChanged() }
        }
    }
    func end(cancelled: Bool) -> WheelPress.Outcome {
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
                .accessibilityHint("轻点执行")
                .accessibilityIdentifier("quick.wheel." + actions[i].rawValue)
            }

            // 仅扇区变化时更新指示点，不把每个触摸采样传给 SwiftUI，也不穿过文字。
            if let activeIndex, open {
                let angle = -Double.pi / 2 + Double(activeIndex) * step
                Circle().fill(Theme.goldDeep).frame(width: 7, height: 7)
                    .offset(x: CGFloat(cos(angle)) * 41, y: CGFloat(sin(angle)) * 41)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            Button { onCenterAction?() } label: {
                Text("取消").font(Theme.kai(15)).foregroundStyle(Theme.ink)
                    .frame(width: 62, height: 62)
                    .background(GiltTokens.Palette.bar, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.hairline, lineWidth: 1))
                    .frame(width: 88, height: 88).contentShape(Circle())
            }
            .buttonStyle(.giltSubtle)
            .accessibilityLabel("收起指令")
        }
        .frame(width: 242, height: 242)
        .allowsHitTesting(open)
    }
}

/// 长按时封存一次目标和菜单。推演可继续，松手时只按稳定身份找回该单位。
struct MapRadialQuickOverlay: View {
    let model: GameModel
    let controller: MapController
    let press: MapQuickPress
    let canvasSize: CGSize
    let actions: GamePanelActions
    let show: (Panel) -> Void
    let onDismiss: () -> Void

    @State private var open = false
    @State private var writingLabel = false
    @State private var arranging = false
    @StateObject private var tracker = RadialDragTracker()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    private struct UnitReading {
        let name: String
        let nation: Int
        let index: Int
        let commands: [WheelCommand]
    }

    private struct Snapshot {
        let epoch: Int
        let name: String
        let nation: Int
        let target: QuickTarget?
        let unit: NearbyUnits.Member?
        let roster: QuickRoster?
        let port: HarbourAnchor?
        var commands: [WheelCommand]

        var preferenceKey: String {
            let kind: String
            if let unit { kind = unit.fleet ? "fleet" : "army" }
            else if commands.contains(.units) { kind = "group" }
            else if target == nil { kind = "sea" }
            else { kind = nation >= 0 ? "province" : "vacant" }
            return "map.quick.favorite." + kind
        }

        func arranged(anchor: CGPoint, center: CGPoint) -> Self {
            let choice = UserDefaults.standard.string(forKey: preferenceKey)
            let preferred = commands.firstIndex { $0.rawValue == choice }
            let order = QuickWheelReach.indices(count: commands.count, anchor: anchor, center: center, favorite: preferred)
            var copy = self
            copy.commands = order.map { commands[$0] }
            return copy
        }
    }
    @State private var snapshot: Snapshot?

    private func unitReading(_ member: NearbyUnits.Member) -> UnitReading? {
        guard !member.key.isEmpty, let state = model.state, let map = model.map else { return nil }
        if member.fleet {
            guard let current = model.resolveFleet(id: member.key, fallback: nil) else { return nil }
            let f = current.fleet
            guard state.nations.indices.contains(f.nation), map.meta.nations.indices.contains(f.nation) else { return nil }
            // 这里只决定能否进入选港。通行权、交战关系和海路均由选定目标后的舰队军令核验。
            let hasPort = state.ports?.contains { map.meta.provinces.indices.contains($0.province) } == true
            let commands = WheelCommand.fleetChoices(watched: f.watched == true, crew: f.crew,
                                                     decision: f.decision, travel: f.travel, hasPort: hasPort)
            return UnitReading(name: f.name.isEmpty ? "舰队" : f.name, nation: f.nation,
                               index: current.index, commands: commands)
        }
        guard let current = model.resolveArmy(id: member.key, fallback: nil) else { return nil }
        let a = current.army
        guard state.nations.indices.contains(a.nation), map.meta.nations.indices.contains(a.nation) else { return nil }
        let ashore = a.embarked != true && a.status != "embarked" && a.province >= 0
        let move = ashore && a.status != "fighting"
        let commands = WheelCommand.unit(fleet: false, watched: a.watched == true, move: move,
                                         halt: move && (a.travel == "moving" || a.travel == "blocked"),
                                         retreat: ashore, ground: press.province != nil)
        return UnitReading(name: a.name.isEmpty ? "军团" : a.name, nation: a.nation,
                           index: current.index, commands: commands)
    }

    private func nearestPort() -> HarbourAnchor? {
        guard let map = model.map else { return nil }
        var closest: HarbourAnchor?
        var distance = Double.infinity
        for port in controller.seaPorts where map.meta.provinces.indices.contains(port.province) {
            let x = Double(port.point.x) - press.world.x, y = Double(port.point.y) - press.world.y
            let d = x * x + y * y
            if d < distance { closest = port; distance = d }
        }
        return closest
    }

    private func makeSnapshot() -> Snapshot? {
        guard press.worldID == model.worldID, !controller.replayLocked, let map = model.map,
              let state = model.state else { return nil }
        var target: QuickTarget?
        var name = press.water ? "水域" : "未设州郡"
        if let p = press.province {
            guard map.meta.provinces.indices.contains(p), state.owners.indices.contains(p) else { return nil }
            target = QuickTarget(model: model, province: p, owner: state.owners[p], world: press.world)
            name = map.meta.provinces[p].name
            if press.harbour != nil { name += " · 港口" }
        }
        if let nearby = press.nearby, nearby.members.count == 1, nearby.harbour == nil,
           let member = nearby.members.first {
            guard let reading = unitReading(member) else { return nil }
            let country = map.meta.nations[reading.nation].name
            return Snapshot(epoch: model.worldEpoch, name: country + " · " + reading.name, nation: reading.nation,
                            target: target, unit: member, roster: nil, port: nil, commands: reading.commands)
        }
        if let target, press.nearby == nil, press.harbour == nil {
            let owner = target.owner
            let alive = state.nations.indices.contains(owner) && state.nations[owner].alive &&
                        map.meta.nations.indices.contains(owner)
            let roster = alive ? QuickRoster(state, owner: owner) : nil
            let commands = WheelCommand.choices(owner: alive ? owner : -1, canDeploy: press.canDeploy,
                                                hasForces: roster != nil)
            return Snapshot(epoch: model.worldEpoch, name: name, nation: owner, target: target,
                            unit: nil, roster: roster, port: nil, commands: commands)
        }
        let port = press.harbour ?? (press.water && target == nil ? nearestPort() : nil)
        if let group = press.nearby {
            name += " · \(group.members.count) 支部队"
        } else if let port, target == nil {
            name += " · 近港 \(map.meta.provinces[port.province].name)"
        }
        let commands = WheelCommand.surroundings(ground: target != nil, water: press.water,
                                                 group: press.nearby != nil, port: port != nil)
        return Snapshot(epoch: model.worldEpoch, name: name, nation: target?.owner ?? -1, target: target,
                        unit: nil, roster: nil, port: port, commands: commands)
    }

    private func current(_ snap: Snapshot) -> Bool {
        press.worldID == model.worldID && press.worldID == controller.activeWorldID &&
            snap.epoch == model.worldEpoch && !controller.replayLocked && !model.replayActive
    }

    private func close() {
        guard open else { return }
        controller.onLongPressDrag = nil
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.11)) {
            open = false
            onDismiss()
        }
    }

    private func report(_ error: String?, _ success: String) {
        GameFeel.shared.notify(error == nil ? .success : .error)
        let message = error ?? success
        actions.say(message.isEmpty ? (error == nil ? "指令已执行。" : "指令未能执行。") : message)
    }

    private func fail(_ reason: String) {
        close()
        report(reason, "")
    }

    private func issue(_ command: WheelCommand, _ snap: Snapshot) async {
        guard current(snap), let state = model.state else { return }
        let error: String?
        let message: String
        switch command {
        case .rally, .defend, .muster:
            guard let target = snap.target, target.matches(model) else {
                report("州郡归属已变化，请重新长按。", "")
                return
            }
            if command == .muster {
                error = await model.addArmy(target.owner, province: target.province, count: 3, at: target.world)
                message = "已在\(snap.name)集结 3 支新军"
                if error == nil && target.matches(model) {
                    model.playMuster(nation: target.owner, province: target.province, count: 3, at: target.world)
                }
            } else {
                guard let indices = snap.roster?.resolve(state) else {
                    report("军团名册已变化，请重新核对。", "")
                    return
                }
                let result = await model.rts(armies: indices, to: target.province, defend: command == .defend)
                error = result.ok ? nil : result.reason
                message = result.reason
            }
        case .halt, .anchor, .watch, .unwatch:
            guard let member = snap.unit, let unit = unitReading(member), unit.nation == snap.nation,
                  unit.commands.contains(command) else {
                report("这支部队的状态已变化，请重新长按。", "")
                return
            }
            if command == .halt {
                error = await model.order(army: unit.index, to: nil)
                message = "\(unit.name)已停止行军"
            } else if command == .anchor {
                error = await model.fleetOrder(id: member.key, province: nil)
                message = "\(unit.name)已下锚待命"
            } else {
                let result = await model.armyAction(member.fleet ? "watchFleet" : "watchArmy",
                                                    armyId: member.key, flag: command == .watch)
                error = result.ok ? nil : result.message
                message = result.message.isEmpty ? (command == .watch ? "已关注" : "已取消关注") + unit.name : result.message
            }
        default: return
        }
        guard current(snap) else { return }
        report(error, message)
    }

    private func execute(_ command: WheelCommand, _ snap: Snapshot) {
        guard open, !writingLabel else { return }
        guard current(snap) else { fail("对局已变化，请重新长按。"); return }
        controller.onLongPressDrag = nil
        switch command {
        case .army, .march, .retreat, .fleet, .sail:
            guard let member = snap.unit, let unit = unitReading(member), unit.nation == snap.nation,
                  unit.commands.contains(command) else {
                fail("这支部队的状态已变化，请重新长按。")
                return
            }
            close()
            if member.fleet {
                controller.selectedFleetId = member.key
                controller.selectedFleet = unit.index
                if command == .sail { actions.orderFleet(unit.index) }
                else { show(.fleet(unit.index)) }
            } else {
                controller.selectedArmyId = member.key
                controller.selectedArmy = unit.index
                if command == .army { show(.army(unit.index)) }
                else { actions.orderMarch(unit.index, command == .retreat) }
            }
        case .units:
            guard let group = press.nearby, group.world == model.worldID else {
                fail("部队已变化，请重新长按。")
                return
            }
            close()
            controller.nearbyUnits = group
        case .province, .more:
            guard let target = snap.target, target.matches(model) else {
                fail("州郡归属已变化，请重新长按。")
                return
            }
            close()
            if command == .province { show(.province(target.province)) }
            else { show(.quick(target.province, target.world, canDeploy: press.canDeploy)) }
        case .nation:
            if let member = snap.unit {
                guard unitReading(member)?.nation == snap.nation else { fail("部队归属已变化。"); return }
            } else if snap.target?.matches(model) != true { fail("州郡归属已变化。"); return }
            close()
            show(.nation(snap.nation))
        case .mark:
            writingLabel = true
        case .port:
            guard let port = snap.port, controller.seaPorts.contains(port) else {
                fail("附近港口已变化，请重新长按。")
                return
            }
            close()
            controller.showPlace(x: Double(port.point.x), y: Double(port.point.y))
            show(.province(port.province))
        case .focus:
            close()
            controller.showPlace(x: press.world.x, y: press.world.y)
        case .overview:
            close()
            controller.unrollRequest = UUID()
        case .military, .navy:
            close()
            MilitarySheet.openOn = command == .navy ? "navy" : "overview"
            show(.military)
        case .editor:
            close()
            show(.editor)
        case .nations:
            close()
            show(.nations)
        case .rally, .defend, .muster, .halt, .anchor, .watch, .unwatch:
            close()
            Task { @MainActor in await issue(command, snap) }
        }
    }

    private func select(_ index: Int, _ snap: Snapshot) {
        guard open, snap.commands.indices.contains(index), tracker.markCommittedByTap() else { return }
        execute(snap.commands[index], snap)
    }

    private func arm(_ snap: Snapshot, origin: CGPoint, anchor: CGPoint, center: CGPoint, list: Bool) {
        guard !open else { return }
        snapshot = snap
        tracker.begin()
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { open = true }
        controller.onLongPressDrag = { phase, raw in
            guard open, !writingLabel, !arranging else { return }
            if phase == .cancelled {
                _ = tracker.end(cancelled: true)
                close()
                return
            }
            if phase == .began { tracker.begin(); return }
            if !list {
                let point = CGPoint(x: raw.x - origin.x, y: raw.y - origin.y)
                tracker.update(point: point, anchor: anchor, wheelCenter: center, count: snap.commands.count)
            }
            guard phase == .ended else { return }
            switch tracker.end(cancelled: false) {
            case .execute(let index):
                guard snap.commands.indices.contains(index) else { close(); return }
                execute(snap.commands[index], snap)
            case .pinForTap, .ignore: break
            case .cancel: close()
            }
        }
        controller.flushWheelGesture()
    }

    private func openPreferences(_ snap: Snapshot) {
        guard open, !writingLabel, !arranging, tracker.pinnedForTap, current(snap) else { return }
        controller.onLongPressDrag = nil
        arranging = true
    }

    private func menuList(_ snap: Snapshot, size: CGSize, safe: EdgeInsets) -> some View {
        let width = max(1, min(370, size.width - safe.leading - safe.trailing - 28))
        let height = max(1, min(textSize.isAccessibilitySize ? 600 : 458, size.height - safe.top - safe.bottom - 24))
        return VStack(spacing: 6) {
            HStack(spacing: 8) {
                Text(snap.name).font(Theme.section).foregroundStyle(Theme.ink)
                    .lineLimit(2).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button { close() } label: {
                    PhosphorIcon(glyph: .close, size: 18).foregroundStyle(Theme.ink2)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.giltSubtle).accessibilityLabel("关闭快捷指令")
            }
            ScrollView {
                VStack(spacing: 6) {
                    Button { openPreferences(snap) } label: {
                        Text("常用指令与收藏").font(Theme.body).foregroundStyle(Theme.tealInk)
                            .frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.giltRow).accessibilityIdentifier("quick.list.preferences")
                    ForEach(snap.commands.indices, id: \.self) { i in
                        let command = snap.commands[i]
                        Button { select(i, snap) } label: {
                            HStack(spacing: 12) {
                                PhosphorIcon(glyph: command.label.glyph, size: 20)
                                    .foregroundStyle(Theme.tealInk).accessibilityHidden(true)
                                Text(command.label.full).font(Theme.body).foregroundStyle(Theme.ink)
                                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12).padding(.vertical, 9).frame(minHeight: 48)
                            .background(Theme.wash, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.giltRow).accessibilityIdentifier("quick.list." + command.rawValue)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(14).frame(width: width, height: height)
        .background(Theme.folioSurface, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous))
        .shadow(color: GiltTokens.Palette.shadowLift, radius: 14, y: 5)
        .position(x: (size.width + safe.leading - safe.trailing) / 2,
                  y: (size.height + safe.top - safe.bottom) / 2)
    }

    private func dial(_ snap: Snapshot, frame: QuickWheelFrame) -> some View {
        let selected = tracker.activeIndex.flatMap { snap.commands.indices.contains($0) ? snap.commands[$0] : nil }
        let compact = frame.captionWidth < 182
        let hint = selected.map { compact ? $0.label.full : "\($0.label.full) · \($0.hint)" }
            ?? (tracker.pinnedForTap ? "常用指令与收藏" : (compact ? "松手执行，回中取消" : "滑向指令松手，回到中心取消"))
        return ZStack {
            Button { openPreferences(snap) } label: {
                VStack(spacing: 1) {
                    Text(snap.name).font(Theme.kai(15)).foregroundStyle(Theme.ink)
                    HStack(spacing: 4) {
                        if tracker.pinnedForTap {
                            PhosphorIcon(glyph: .star, size: 14).accessibilityHidden(true)
                        }
                        Text(hint).font(Theme.kai(13))
                    }
                    .foregroundStyle(selected == nil && !tracker.pinnedForTap ? Theme.ink2 : Theme.tealInk)
                }
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.giltSubtle).accessibilityIdentifier("quick.wheel.preferences")
            .lineLimit(1).minimumScaleFactor(0.78).dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .padding(.horizontal, 10).frame(width: frame.captionWidth, height: 48)
            .background(Theme.folioSurface, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous)
                .strokeBorder(selected == nil ? Theme.hairline : Theme.goldRim, lineWidth: 0.9))
            .shadow(color: GiltTokens.Palette.shadowLift, radius: 10, y: 4)
            .position(frame.caption).allowsHitTesting(tracker.pinnedForTap)
            RadialActionWheel(actions: snap.commands, open: $open, activeIndex: tracker.activeIndex,
                              onSelectAction: { select($0, snap) }, onCenterAction: close)
                .position(frame.center)
        }
    }

    private func content(_ snap: Snapshot, geometry: GeometryProxy, safe: EdgeInsets) -> some View {
        let origin = geometry.frame(in: .global).origin
        let anchor = CGPoint(x: press.point.x - origin.x, y: press.point.y - origin.y)
        let size = geometry.size.width > 1 && geometry.size.height > 1 ? geometry.size : canvasSize
        let frame = QuickWheelFrame(anchor: anchor, size: size, top: safe.top, bottom: safe.bottom,
                                    leading: safe.leading, trailing: safe.trailing)
        let list = press.listOnly || voiceOver || textSize.isAccessibilitySize || frame.captionWidth < 116 ||
                   size.width - safe.leading - safe.trailing < 248 || size.height - safe.top - safe.bottom < 244
        // Freeze both visual order and gesture dispatch on first display.
        let menu = snapshot ?? snap.arranged(anchor: anchor, center: list ? anchor : frame.center)
        return ZStack {
            Rectangle().fill(GiltTokens.Palette.mapScrim.opacity(list ? 0.27 : 0.12))
                .contentShape(Rectangle()).onTapGesture { close() }.accessibilityHidden(true)
            if list { menuList(menu, size: size, safe: safe) }
            else { dial(menu, frame: frame) }
        }
        .opacity(open ? 1 : 0)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close() }
        .onAppear { arm(menu, origin: origin, anchor: anchor, center: frame.center, list: list) }
        // 旋转、分屏或辅助功能切换后，旧拖动不应映射到新扇区。
        .onChange(of: frame.center) { _, _ in if !writingLabel && !arranging { close() } }
        .onChange(of: list) { _, _ in if !writingLabel && !arranging { close() } }
    }

    var body: some View {
        if let snap = snapshot ?? makeSnapshot() {
            GeometryReader { outer in
                GeometryReader { full in content(snap, geometry: full, safe: outer.safeAreaInsets) }
                    .ignoresSafeArea()
            }
            .sheet(isPresented: $arranging, onDismiss: close) {
                QuickWheelPreferences(model: model, worldID: press.worldID, point: press.world, epoch: snap.epoch, name: snap.name,
                                      province: press.province, water: press.water, unit: snap.unit,
                                      commands: snap.commands, preferenceKey: snap.preferenceKey)
                    .presentationDetents([.medium, .fraction(0.89)])
                    .presentationCornerRadius(Theme.Control.cornerSheet)
                    .presentationBackground { MemorialPaper() }
                    .presentationDragIndicator(.hidden)
            }
            .sheet(isPresented: $writingLabel, onDismiss: close) {
                QuickMapLabelEditor(model: model, worldID: press.worldID, epoch: snap.epoch,
                                    point: press.world, name: snap.name) { label in
                    actions.say("已在长按处标注“\(label)”")
                }
                .presentationDetents([.medium, .fraction(0.89)])
                .presentationCornerRadius(Theme.Control.cornerSheet)
                .presentationBackground { MemorialPaper() }
                .presentationDragIndicator(.hidden)
            }
            .onDisappear { controller.onLongPressDrag = nil }
        } else {
            Rectangle().fill(Theme.ink.opacity(0)).onAppear {
                controller.onLongPressDrag = nil
                onDismiss()
                if press.worldID == model.worldID { actions.say("长按目标已变化，请重新选择。") }
            }
        }
    }
}

/// The direct province sheet remains available when the wheel is disabled.
struct ProvincePlaceButton: View {
    let model: GameModel
    let target: QuickTarget
    let name: String
    let canDeploy: Bool
    @State private var showing = false

    var body: some View {
        EditorialTactileButton(title: "常用与收藏", icon: .star, compact: true, fullWidth: true) {
            if target.matches(model) { showing = true }
        }
        .accessibilityLabel("常用指令与收藏")
        .sheet(isPresented: $showing) {
            if let state = model.state, target.matches(model) {
                let owner = target.owner
                let alive = state.nations.indices.contains(owner) && state.nations[owner].alive
                let choices = WheelCommand.choices(owner: alive ? owner : -1, canDeploy: canDeploy,
                    hasForces: alive && QuickRoster(state, owner: owner) != nil)
                QuickWheelPreferences(model: model, worldID: target.worldID, point: target.world,
                                      epoch: target.epoch, name: name, province: target.province,
                                      water: false, unit: nil, commands: choices,
                                      preferenceKey: alive ? "map.quick.favorite.province" : "map.quick.favorite.vacant")
                    .presentationDetents([.medium, .fraction(0.89)])
                    .presentationCornerRadius(Theme.Control.cornerSheet)
                    .presentationBackground { MemorialPaper() }
                    .presentationDragIndicator(.hidden)
            }
        }
    }
}

/// Preferences never issue an order. The next long press reads its saved
/// choice once, after the target has supplied the legal command set.
private struct QuickWheelPreferences: View {
    @ObservedObject var model: GameModel
    let worldID: UUID
    let point: SIMD2<Double>
    let epoch: Int
    let name: String
    let province: Int?
    let water: Bool
    let unit: NearbyUnits.Member?
    let commands: [WheelCommand]
    let preferenceKey: String
    @Environment(\.dismiss) private var dismiss
    @State private var favorite: String?
    @State private var placeName = ""
    @State private var warning: String?

    private var kind: QuickWheelReach.BookmarkKind {
        if let unit { return unit.fleet ? .fleet : .army }
        return water ? .waterPlace : .landPlace
    }

    private var saveTitle: String {
        switch kind {
        case .army: return "收藏此军团"
        case .fleet: return "收藏此舰队"
        case .landPlace: return "收藏长按地点"
        case .waterPlace: return "收藏此水域"
        }
    }

    private var current: Bool {
        model.worldID == worldID && model.worldEpoch == epoch &&
            model.controller.activeWorldID == worldID && !model.controller.replayLocked && !model.replayActive
    }

    private func save(_ slot: Int) {
        guard current, model.bookmarks.slots[slot] == nil,
              let scale = model.controller.cameraScale?().scale, scale.isFinite, scale > 0 else { return }
        let input = placeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = input.isEmpty ? name : input
        let entry = TheaterBookmarkStore.Slot(index: slot, label: String(title.prefix(24)), x: point.x, y: point.y,
                                             scale: scale, kind: kind, unitID: unit?.key,
                                             province: kind == .landPlace ? province : nil)
        if case let .unavailable(reason) = resolve(entry) { warning = reason; return }
        model.bookmarks.save(slot: slot, kind: kind, label: entry.label, x: point.x, y: point.y,
                             scale: scale, unitID: entry.unitID, province: entry.province)
        model.syncBookmarks()
        warning = nil
        placeName = ""
        GameFeel.shared.notify(.success)
    }

    private func resolve(_ slot: TheaterBookmarkStore.Slot) -> QuickWheelReach.BookmarkResolution {
        guard current, let map = model.map, let state = model.state else {
            return .unavailable(reason: "对局已变化，请重新长按。")
        }
        let army = slot.kind == .army ? model.resolveArmy(id: slot.unitID, fallback: nil)?.army : nil
        let fleet = slot.kind == .fleet ? model.resolveFleet(id: slot.unitID, fallback: nil)?.fleet : nil
        let result = QuickWheelReach.resolveBookmark(slot.record, mapWidth: Double(map.width), mapHeight: Double(map.height),
            provinceCount: min(map.meta.provinces.count, state.owners.count),
            liveArmyIDs: army.map { [$0.id] } ?? [], liveFleetIDs: fleet.map { [$0.id] } ?? [])
        if let longitude = army?.x ?? fleet?.x, let latitude = army?.y ?? fleet?.y,
           !longitude.isFinite || !latitude.isFinite || longitude < 0 || latitude < 0 || longitude > map.width || latitude > map.height {
            return .unavailable(reason: "该部队当前位置超出地图范围，无法定位。")
        }
        return result
    }

    private func focusUnit(at position: (Double, Double)) -> Bool {
        guard let map = model.map, position.0.isFinite, position.1.isFinite,
              position.0 >= 0, position.0 <= Double(map.width), position.1 >= 0, position.1 <= Double(map.height) else {
            warning = "该部队当前位置超出地图范围，无法定位。"
            return false
        }
        let controller = model.controller
        controller.clearGroupSelection()
        controller.marchingArmy = nil
        controller.marchingFleet = nil
        controller.selectedProvince = nil
        controller.fly(x: position.0, y: position.1)
        return true
    }

    private func revisit(_ slot: TheaterBookmarkStore.Slot) {
        guard model.bookmarks.slots[slot.index] == slot else { return }
        let controller = model.controller
        switch resolve(slot) {
        case let .unavailable(reason):
            warning = reason
            GameFeel.shared.notify(.error)
            return
        case let .place(x, y, scale):
            controller.revisitPlace(x: x, y: y, scale: scale, world: worldID)
        case let .army(id):
            guard let live = model.resolveArmy(id: id, fallback: nil) else { return }
            let carrier = model.state.flatMap { PassageManifest($0).carrier(for: id) }
            let drawn = carrier.flatMap { model.visibleFleetPoint(id: $0) } ?? controller.placed?(id)
            guard focusUnit(at: drawn ?? (Double(live.army.x), Double(live.army.y))) else { return }
            controller.selectedFleetId = nil; controller.selectedFleet = nil
            controller.selectedArmyId = id; controller.selectedArmy = live.index
            model.refreshArmies()
        case let .fleet(id):
            guard let live = model.resolveFleet(id: id, fallback: nil),
                  let position = model.visibleFleetPoint(id: id), focusUnit(at: position) else { return }
            controller.selectedArmyId = nil; controller.selectedArmy = nil
            controller.selectedFleetId = id; controller.selectedFleet = live.index
            model.refreshArmies()
        }
        dismiss()
    }

    private func placeRow(_ slot: TheaterBookmarkStore.Slot) -> some View {
        let result = resolve(slot)
        return HStack(spacing: 8) {
            Button {
                revisit(slot)
            } label: {
                HStack(spacing: 10) {
                    PhosphorIcon(glyph: .flag, size: 18).foregroundStyle(Theme.tealInk).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(slot.label).font(Theme.body).foregroundStyle(Theme.ink)
                        if case let .unavailable(reason) = result {
                            Text("已失效 · " + reason).font(Theme.body).foregroundStyle(Theme.seal)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }.multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    if slot.kind == .army || slot.kind == .fleet {
                        Text(slot.kind == .army ? "军团" : "舰队").font(Theme.body).foregroundStyle(Theme.ink2)
                    } else {
                        Text(String(format: "%.1f×", slot.scale)).font(Theme.numeral(15)).foregroundStyle(Theme.ink2)
                    }
                }
                .frame(minHeight: 48).contentShape(Rectangle())
            }
            Button {
                guard current, model.bookmarks.slots[slot.index] == slot else { return }
                model.bookmarks.clear(slot: slot.index)
                model.syncBookmarks()
                warning = nil
            } label: {
                PhosphorIcon(glyph: .trash, size: 18).foregroundStyle(Theme.ink2)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("移除收藏" + slot.label)
        }
        .buttonStyle(.giltSubtle)
    }

    private func commandRow(_ command: WheelCommand) -> some View {
        let chosen = favorite == command.rawValue
        return Button {
            guard current else { dismiss(); return }
            favorite = chosen ? nil : command.rawValue
            if let favorite { UserDefaults.standard.set(favorite, forKey: preferenceKey) }
            else { UserDefaults.standard.removeObject(forKey: preferenceKey) }
        } label: {
            HStack(spacing: 10) {
                PhosphorIcon(glyph: command.label.glyph, size: 19).foregroundStyle(Theme.tealInk).accessibilityHidden(true)
                Text(command.label.full).font(Theme.body).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                PhosphorIcon(glyph: .star, size: 19, weight: chosen ? .fill : .light)
                    .foregroundStyle(chosen ? Theme.goldDeep : Theme.ink2).accessibilityHidden(true)
            }
            .frame(minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
        .accessibilityValue(chosen ? "已设为常用" : "未设为常用")
        .accessibilityHint(chosen ? "轻点恢复原顺序" : "轻点设为常用，不会下达指令")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SheetHeader(title: "常用指令与收藏", subtitle: name, seal: "记")
                SectionLabel("本档收藏")
                Group2 {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("随本存档保留，重开此档可找回；切换世界自动隔离。")
                            .font(Theme.caption).foregroundStyle(Theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                        let slots = model.bookmarks.slots.values.sorted { $0.index < $1.index }
                        ForEach(Array(slots.enumerated()), id: \.element.id) { idx, slot in
                            if idx > 0 { Divider2() }
                            placeRow(slot)
                        }
                        if let free = (0..<QuickWheelReach.maxBookmarkSlots).first(where: { model.bookmarks.slots[$0] == nil }) {
                            if !slots.isEmpty { Divider2() }
                            TextField("收藏名称（可选）", text: $placeName)
                                .paperField().submitLabel(.done).onSubmit { save(free) }
                            Button { save(free) } label: {
                                PrimaryLabel(title: saveTitle, symbol: "bookmark")
                            }
                            .buttonStyle(.giltStandard).accessibilityIdentifier("quick.place.save")
                        } else {
                            Text("已有四项收藏。移除一项后可以继续收藏。").font(Theme.caption).foregroundStyle(Theme.ink2)
                        }
                    }
                    .padding(14)
                }
                .padding(.horizontal, Theme.Layout.pageInset)

                SectionLabel("常用指令")
                Group2 {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("选一项，下次长按同类目标时放在顺手的位置。再点一次恢复原顺序。")
                            .font(Theme.caption).foregroundStyle(Theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 8)
                        ForEach(Array(commands.enumerated()), id: \.element.rawValue) { idx, command in
                            if idx > 0 { Divider2() }
                            commandRow(command)
                        }
                    }
                    .padding(14)
                }
                .padding(.horizontal, Theme.Layout.pageInset)

                Button { dismiss() } label: { SecondaryLabel(title: "完成", symbol: "checkmark") }
                    .buttonStyle(.giltStandard)
                    .padding(.horizontal, Theme.Layout.pageInset)
            }
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { favorite = UserDefaults.standard.string(forKey: preferenceKey) }
        .gameDialog(isPresented: Binding(get: { warning != nil }, set: { if !$0 { warning = nil } }),
                    title: "无法定位", message: warning, seal: "记", cancelTitle: "知道了") { [] }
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

                        // 年份锚点（纯轨迹刻度，点选统一走下方易点年份胶囊）
                        ForEach(Array(shown.enumerated()), id: \.offset) { idx, _ in
                            let frac = CGFloat(idx) / CGFloat(denom)
                            let px = startX + w * frac
                            let py = midY - CGFloat(sin(Double(frac) * Double.pi * 2.0) * 3.5)
                            let isCur = idx == clampedIdx
                            Circle()
                                .fill(isCur ? Theme.tealInk : Theme.ink2.opacity(0.35))
                                .frame(width: isCur ? 6 : 4, height: isCur ? 6 : 4)
                                .position(x: px, y: py)
                                .allowsHitTesting(false)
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
                    HStack(spacing: 6) {
                        ForEach(Array(shown.enumerated()), id: \.offset) { idx, yr in
                            let on = (idx == clampedIdx)
                            Button {
                                jump(to: yr, idx: idx)
                            } label: {
                                Text(formatYear(yr))
                                    .font(Theme.numeral(12))
                                    .foregroundStyle(on ? Theme.tealInk : Theme.ink2)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .frame(minWidth: 44, minHeight: 34)
                                    .background(
                                        on ? Theme.tealInk.opacity(0.10) : Theme.wash.opacity(0.48),
                                        in: Capsule(style: .continuous)
                                    )
                                    .overlay(
                                        Capsule(style: .continuous).strokeBorder(on ? Theme.tealInk.opacity(0.45) : Theme.hairline, lineWidth: 0.65)
                                    )
                                    .contentShape(Capsule(style: .continuous))
                            }
                            .buttonStyle(.giltSubtle)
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
