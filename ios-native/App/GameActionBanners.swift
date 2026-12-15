import SwiftUI
import CoreText
import UniformTypeIdentifiers
import LieguojiCore

struct GameWeatherOverflowBar: View {
    @ObservedObject var model: GameModel
    @ObservedObject var controller: MapController
    @Binding var weatherDrawerOpen: Bool
    let say: (String) -> Void

    private var sortedZones: [GameState.WeatherZone] {
        guard let zones = model.state?.weatherZones, !zones.isEmpty else { return [] }
        let prio: (String) -> Int = { $0 == "snow" ? 0 : ($0 == "drought" || $0 == "famine") ? 1 : $0 == "flood" ? 2 : $0 == "plague" ? 3 : 4 }
        return zones.sorted { a, b in
            let pa = prio(a.kind), pb = prio(b.kind)
            return pa != pb ? pa < pb : a.province < b.province
        }
    }

    private func weatherMeta(_ kind: String) -> (label: String, color: Color) {
        switch kind {
        case "snow": return ("暴雪", GiltTokens.Palette.tealInk)
        case "drought", "famine": return ("大旱", GiltTokens.Palette.cinnabar)
        case "flood": return ("洪涝", GiltTokens.Palette.tealInk)
        case "plague": return ("大疫", GiltTokens.Palette.cinnabar)
        default: return ("丰年", GiltTokens.Palette.goldDeep)
        }
    }

    var body: some View {
        let sorted = sortedZones
        if let top = sorted.first {
            let meta = weatherMeta(top.kind)
            VStack(alignment: .leading, spacing: 5) {
                Button {
                    GameFeel.shared.tap()
                    if sorted.count == 1 {
                        controller.fly(to: top.province)
                        if let map = model.map, map.meta.provinces.indices.contains(top.province) {
                            say("\(map.meta.provinces[top.province].name)正逢\(meta.label)")
                        }
                    } else {
                        withAnimation(Motion.panel) { weatherDrawerOpen.toggle() }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Circle().fill(meta.color).frame(width: 6, height: 6)
                        Text(meta.label).font(Theme.kai(11.5)).foregroundStyle(meta.color)
                        if sorted.count > 1 {
                            Text("等\(sorted.count)处").font(Theme.kai(10.5)).foregroundStyle(Theme.ink2).monospacedDigit()
                            InkIcon(glyph: .chevronDown, size: 9, weight: 1.8)
                                .foregroundStyle(Theme.ink2)
                                .rotationEffect(.degrees(weatherDrawerOpen ? 180 : 0))
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 9).frame(height: 30)
                    .background(GiltTokens.Palette.hudSurface, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).strokeBorder(meta.color.opacity(0.42), lineWidth: 0.8))
                }
                .buttonStyle(.giltStandard)

                if weatherDrawerOpen && sorted.count > 1 {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(sorted.prefix(6).enumerated()), id: \.offset) { _, z in
                            let zm = weatherMeta(z.kind)
                            let pname = model.map.flatMap { $0.meta.provinces.indices.contains(z.province) ? $0.meta.provinces[z.province].name : nil } ?? "州郡"
                            Button {
                                withAnimation(GiltMotion.popoverClose) { weatherDrawerOpen = false }
                                controller.fly(to: z.province)
                                say("\(pname)正逢\(zm.label)")
                            } label: {
                                HStack(spacing: 7) {
                                    Circle().fill(zm.color).frame(width: 6, height: 6)
                                    Text(pname).font(GiltTokens.Typography.kai(12.5)).foregroundStyle(GiltTokens.Palette.ink)
                                    Spacer(minLength: 10)
                                    Text(zm.label).font(GiltTokens.Typography.kai(11)).foregroundStyle(zm.color)
                                    PhosphorIcon(glyph: .locate, size: 12, weight: .light).foregroundStyle(GiltTokens.Palette.tealInk)
                                }
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(GiltTokens.Palette.canvas.opacity(0.78), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).strokeBorder(GiltTokens.Palette.hairline, lineWidth: 0.7))
                            }
                            .buttonStyle(.giltRow)
                        }
                    }
                    .frame(maxWidth: 214)
                    .padding(7)
                    .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))
                    .transition(GiltTransitions.popover(anchor: .topLeading))
                }
            }
            .animation(GameView.hudSpring, value: weatherDrawerOpen)
        }
    }
}

struct GameActionBanners: View {
    @ObservedObject var model: GameModel
    @ObservedObject var controller: MapController
    let barHeight: CGFloat
    let leadInset: CGFloat
    let trailInset: CGFloat
    let marchRetreat: Bool
    @Binding var rtsDefend: Bool
    let say: (String) -> Void

    var body: some View {
        VStack(spacing: 6) {
            if controller.marchingArmy != nil {
                GameMarchBanner(model: model, controller: controller, barHeight: barHeight, retreat: marchRetreat)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            if controller.marchingFleet != nil {
                GameFleetBanner(model: model, controller: controller, barHeight: barHeight)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            if controller.paintNation != nil {
                GamePaintBanner(model: model, controller: controller)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            if let prompt = controller.pickPrompt {
                GamePickPromptBanner(controller: controller, prompt: prompt, barHeight: barHeight)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            if !controller.groupArmies.isEmpty {
                GameRtsBanner(model: model, controller: controller, barHeight: barHeight, rtsDefend: $rtsDefend, say: say)
                    .transition(.move(edge: .top).combined(with: .opacity))
            } else if model.hasAnyControlGroup {
                GameSquadQuickStrip(model: model, say: say)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(.leading, leadInset)
        .padding(.trailing, trailInset)
        .animation(Motion.panel, value: controller.marchingArmy)
        .animation(Motion.panel, value: controller.marchingFleet)
        .animation(Motion.panel, value: controller.paintNation)
        .animation(Motion.panel, value: controller.pickPrompt)
        .animation(Motion.panel, value: controller.groupArmies.count)
    }
}

struct GameMarchBanner: View {
    @ObservedObject var model: GameModel
    @ObservedObject var controller: MapController
    let barHeight: CGFloat
    let retreat: Bool
    var body: some View {
        HStack(spacing: 8) {
            InkIcon(glyph: .march, size: 15, weight: 1.65).foregroundStyle(retreat ? Theme.seal : Theme.tealInk)
            Text(retreat ? "撤退：点选目的地" : "调兵：点选目的地").font(Theme.kai(13.5)).foregroundStyle(Theme.ink).lineLimit(1)
            Button {
                controller.marchingArmy = nil
                model.refreshArmies()
            } label: {
                Text("取消")
                    .font(GiltTokens.Typography.kai(13))
                    .foregroundStyle(GiltTokens.Palette.tealInk)
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Theme.folioSurface, in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.75))
                    .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.giltStandard)
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(minHeight: max(barHeight, GiltTokens.Space.minTouch))
        .glass(Capsule())
    }
}

struct GameFleetBanner: View {
    @ObservedObject var model: GameModel
    @ObservedObject var controller: MapController
    let barHeight: CGFloat
    var body: some View {
        HStack(spacing: 8) {
            InkIcon(glyph: .anchor, size: 15, weight: 1.65).foregroundStyle(GiltTokens.Palette.tealInk)
            Text("舰队：点选目标海港").font(GiltTokens.Typography.kai(13.5)).foregroundStyle(GiltTokens.Palette.ink).lineLimit(1)
            Button {
                controller.marchingFleet = nil
                model.refreshArmies()
            } label: {
                Text("取消")
                    .font(GiltTokens.Typography.kai(13))
                    .foregroundStyle(GiltTokens.Palette.tealInk)
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Theme.folioSurface, in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.75))
                    .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.giltStandard)
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(minHeight: max(barHeight, GiltTokens.Space.minTouch))
        .glass(Capsule())
    }
}

struct GamePaintBanner: View {
    @ObservedObject var model: GameModel
    @ObservedObject var controller: MapController
    var body: some View {
        let n = controller.paintNation ?? -1
        let nation = model.map.flatMap { $0.meta.nations.indices.contains(n) ? $0.meta.nations[n] : nil }
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(nation.map { Names.color($0.color) } ?? Theme.ink2)
                    .frame(width: 13, height: 13)
                Text(controller.brushName ?? (controller.placingArmy ? "点按或划过州郡放置" : "绘制\(nation?.name ?? "")疆域"))
                    .font(Theme.kai(13.5)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.75)
                Button {
                    controller.paintNation = nil
                    controller.placingArmy = false
                    controller.placeCount = 1
                    controller.brushName = nil
                    controller.brushAction = nil
                } label: {
                    Text("完成")
                        .font(Theme.kai(13))
                        .foregroundStyle(Theme.tealInk)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Theme.folioSurface, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.75))
                        .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.giltStandard)
            }
            if controller.placingArmy {
                HStack(spacing: 8) {
                    InkIcon(glyph: .military, size: 15, weight: 1.75).foregroundStyle(Theme.tealInk)
                    PaperTrack(value: Binding(get: { Double(controller.placeCount) }, set: { v in
                        let k = Int(v.rounded())
                        if k != controller.placeCount { controller.placeCount = k; GameFeel.shared.tap() }
                    }), range: 1...30, step: 1, onEditingChanged: nil)
                    Text("\(controller.placeCount) 军")
                        .font(Theme.kai(13)).foregroundStyle(Theme.ink).monospacedDigit()
                        .frame(width: 44, alignment: .trailing).contentTransition(.numericText())
                }
                .frame(maxWidth: 260)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 5).glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))
    }
}

struct GamePickPromptBanner: View {
    @ObservedObject var controller: MapController
    let prompt: String
    let barHeight: CGFloat
    var body: some View {
        HStack(spacing: 10) {
            InkIcon(glyph: .locate, size: 15, weight: 1.8).foregroundStyle(GiltTokens.Palette.tealInk)
            Text(prompt).font(GiltTokens.Typography.body).foregroundStyle(GiltTokens.Palette.ink).lineLimit(1).minimumScaleFactor(0.72)
            Button {
                controller.pickPrompt = nil
                controller.onPick = nil
                if controller.onTerrainStrokeEnd != nil && controller.brushName == nil && controller.terrainBrush {
                    controller.terrainBrush = false
                    controller.onTerrainStroke = nil
                    controller.onTerrainStrokeEnd = nil
                }
            } label: {
                Text("取消")
                    .font(GiltTokens.Typography.kai(13))
                    .foregroundStyle(GiltTokens.Palette.tealInk)
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Theme.folioSurface, in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.75))
                    .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.giltStandard)
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(minHeight: max(barHeight, GiltTokens.Space.minTouch))
        .glass(Capsule())
    }
}

struct GameSquadQuickStrip: View {
    @ObservedObject var model: GameModel
    let say: (String) -> Void

    private static func slotLabel(_ slot: Int) -> String {
        slot == 1 ? "一" : (slot == 2 ? "二" : "三")
    }

    var body: some View {
        HStack(spacing: 4) {
            InkIcon(glyph: .command, size: 12.5, weight: 1.75)
                .foregroundStyle(Theme.tealInk)
            ForEach([1, 2, 3], id: \.self) { slot in
                let cnt = model.rtsControlGroupLiveIndices(slot).count
                if cnt > 0 {
                    Button {
                        GameFeel.shared.tap()
                        let n = model.recallControlGroup(slot)
                        if n > 0 { say("已召回第\(Self.slotLabel(slot))集团军（\(n) 军），点地图即刻调遣") }
                    } label: {
                        HStack(spacing: 3) {
                            Text(Self.slotLabel(slot))
                                .font(Theme.kai(12.2))
                                .foregroundStyle(Theme.onAccent)
                                .frame(width: 18, height: 18)
                                .background(Theme.commandSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                            Text("\(cnt)军")
                                .font(Theme.caption)
                                .monospacedDigit()
                                .foregroundStyle(Theme.ink)
                                .fixedSize()
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .background(GiltTokens.Palette.canvas, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).strokeBorder(GiltTokens.Palette.hairline, lineWidth: 0.7))
                        .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltStandard)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 2)
        .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))
    }
}

struct GameRtsBanner: View {
    @ObservedObject var model: GameModel
    @ObservedObject var controller: MapController
    let barHeight: CGFloat
    @Binding var rtsDefend: Bool
    let say: (String) -> Void

    private static func slotLabel(_ slot: Int) -> String {
        slot == 1 ? "一" : (slot == 2 ? "二" : "三")
    }

    private func rtsActionChip(_ title: String, color: Color) -> some View {
        Text(title)
            .font(GiltTokens.Typography.kai(12.5))
            .foregroundStyle(color)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Theme.folioSurface, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.75))
            .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
            .contentShape(Rectangle())
    }

    private var selectAllButton: some View {
        Button {
            GameFeel.shared.tap()
            let total = model.selectAllNationArmiesForRTS()
            if total > 0 { say("已全选本国全部 \(total) 支主力军团，点击州郡即刻协同进军") }
        } label: {
            rtsActionChip("全选", color: Theme.ink)
        }
        .buttonStyle(.giltStandard)
    }

    private var stanceSegment: some View {
        HStack(spacing: 2) {
            ForEach([false, true], id: \.self) { defend in
                let active = rtsDefend == defend
                Button { withAnimation(GiltMotion.segmentSlide) { rtsDefend = defend } } label: {
                    Text(defend ? "防御" : "进攻")
                        .font(GiltTokens.Typography.meta)
                        .foregroundStyle(active ? (defend ? GiltTokens.Palette.tealInk : GiltTokens.Palette.onSemanticFill) : GiltTokens.Palette.secondary)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background {
                            if active {
                                if defend {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                                            .fill(Theme.wash)
                                        RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                                            .fill(GiltTokens.Palette.mark)
                                    }
                                } else {
                                    RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                                        .fill(Theme.seal)
                                }
                            }
                        }
                        .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.giltStandard)
            }
        }
        .padding(.horizontal, 2)
        .background {
            RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                .fill(Theme.wash)
                .padding(.vertical, 5)
        }
    }

    private var chainButton: some View {
        Button {
            withAnimation(GiltMotion.segmentSlide) {
                controller.rtsChainMode.toggle()
            }
            say(controller.rtsChainMode ? "途经链模式已开：连续点选州郡编排多段迂回路线" : "已切回单点直达行军")
        } label: {
            Text("途经")
                .font(GiltTokens.Typography.meta)
                .foregroundStyle(controller.rtsChainMode ? GiltTokens.Palette.tealInk : GiltTokens.Palette.ink)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background {
                    if controller.rtsChainMode {
                        ZStack {
                            RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                                .fill(Theme.wash)
                            RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                                .fill(GiltTokens.Palette.mark)
                        }
                    } else {
                        RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                            .fill(Theme.wash)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                        .strokeBorder(controller.rtsChainMode ? GiltTokens.Palette.gold : Theme.hairline, lineWidth: 0.75)
                )
                .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.giltStandard)
    }

    private var frontlineButton: some View {
        Button {
            let armies = controller.groupArmies, defend = rtsDefend
            Task {
                let out = await model.rtsFrontline(armies: armies, defend: defend)
                say(out.reason)
                if out.ok { controller.clearGroupSelection() }
                model.refreshArmies()
            }
        } label: {
            rtsActionChip("前线", color: Theme.seal)
        }
        .buttonStyle(.giltStandard)
    }

    private var cancelButton: some View {
        Button {
            controller.clearGroupSelection()
            controller.route = []
            model.refreshArmies()
        } label: {
            rtsActionChip("取消", color: Theme.tealInk)
        }
        .buttonStyle(.giltStandard)
    }

    private var haltButton: some View {
        Button {
            let armies = controller.groupArmies
            Task {
                let out = await model.rtsHalt(armies: armies)
                say(out.reason)
                model.refreshArmies()
            }
        } label: {
            rtsActionChip("全停", color: Theme.ink)
        }
        .buttonStyle(.giltStandard)
    }

    private var releaseAIButton: some View {
        Button {
            let armies = controller.groupArmies
            Task {
                let out = await model.releaseToAI(armies: armies)
                say(out.reason)
                if out.ok { controller.clearGroupSelection() }
                model.refreshArmies()
            }
        } label: {
            rtsActionChip("交AI", color: Theme.jade)
        }
        .buttonStyle(.giltStandard)
    }

    @ViewBuilder
    private func controlGroupSlot(_ slot: Int) -> some View {
        let liveCnt = model.rtsControlGroupLiveIndices(slot).count
        let hasSlot = liveCnt > 0
        Text(hasSlot ? "\(Self.slotLabel(slot))·\(liveCnt)" : "\(Self.slotLabel(slot))·空")
            .font(Theme.caption)
            .monospacedDigit()
            .foregroundStyle(hasSlot ? Theme.onAccent : Theme.ink2)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(hasSlot ? Theme.commandSurface : Theme.wash, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(hasSlot ? Color.clear : Theme.hairline, lineWidth: 0.7))
            .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
            .contentShape(Rectangle())
            .onTapGesture {
                GameFeel.shared.tap()
                if hasSlot {
                    let n = model.recallControlGroup(slot)
                    if n > 0 { say("切至第\(Self.slotLabel(slot))集团军（\(n) 军）") }
                } else {
                    let n = model.bindControlGroup(slot)
                    if n > 0 { say("已编入第\(Self.slotLabel(slot))集团军（\(n) 军），长按可覆写") }
                }
            }
            .onLongPressGesture(minimumDuration: 0.35) {
                GameFeel.shared.tap()
                let n = model.bindControlGroup(slot)
                if n > 0 {
                    say("已将当前 \(n) 军覆写为第\(Self.slotLabel(slot))集团军")
                } else {
                    model.clearControlGroup(slot)
                    say("已清空第\(Self.slotLabel(slot))集团军编组")
                }
            }
    }

    var body: some View {
        VStack(spacing: 5) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 5) {
                    Text("已选\(controller.groupArmies.count)军")
                        .font(Theme.kai(13))
                        .foregroundStyle(Theme.ink)
                        .monospacedDigit()
                        .fixedSize(horizontal: true, vertical: false)
                    selectAllButton
                    stanceSegment
                    chainButton
                    frontlineButton
                    cancelButton
                }
                .padding(.horizontal, 10)
                .frame(minHeight: max(barHeight, GiltTokens.Space.minTouch))

                VStack(spacing: 2) {
                    HStack(spacing: 6) {
                        Text("已选\(controller.groupArmies.count)军")
                            .font(Theme.kai(13))
                            .foregroundStyle(Theme.ink)
                            .monospacedDigit()
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        selectAllButton
                        cancelButton
                    }
                    HStack(spacing: 6) {
                        stanceSegment
                        Spacer(minLength: 4)
                        chainButton
                        frontlineButton
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
            }
            .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))

            // v34.0.0 阶段 E2：钢铁雄心级编组与战区辅助条（点空槽建组 · 点已有槽秒切并飞镜 · 长按覆写/清空）
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 5) {
                    Text("编组")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: true, vertical: false)
                    ForEach([1, 2, 3], id: \.self) { slot in
                        controlGroupSlot(slot)
                    }
                    Rectangle()
                        .fill(Theme.hairline)
                        .frame(width: 1, height: 14)
                    haltButton
                    releaseAIButton
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 2)

                VStack(spacing: 2) {
                    HStack(spacing: 4) {
                        Text("编组")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: true, vertical: false)
                        ForEach([1, 2, 3], id: \.self) { slot in
                            controlGroupSlot(slot)
                        }
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 6) {
                        Spacer(minLength: 0)
                        haltButton
                        releaseAIButton
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
            }
            .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))
        }
    }
}

struct GameHeraldHost: View {
    @ObservedObject var model: GameModel
    @ObservedObject var controller: MapController
    let hudVisible: Bool
    let panelOpen: Bool
    let viewsOpen: Bool
    let leadInset: CGFloat
    let trailInset: CGFloat

    var body: some View {
        let style = controller.play.heraldStyle
        let enabled = controller.play.showHeralds && (style != "off" || ShotTour.on)
        ZStack(alignment: .top) {
            if hudVisible, !panelOpen, !model.pageOpen, !viewsOpen, enabled, let h = model.herald, let map = model.map {
                let useScroll = ShotTour.on || style == "major" || (style == "dual" && h.isMajor)
                let flyAndDismiss: () -> Void = {
                    guard model.herald?.id == h.id else { return }
                    if let map = model.map, let n = h.nations.first, map.meta.nations.indices.contains(n) {
                        let cap = map.meta.nations[n].capital
                        if map.meta.cities.indices.contains(cap) {
                            let c = map.meta.cities[cap]
                            controller.fly(x: Double(c.x), y: Double(c.y))
                        }
                    }
                    model.dismissHerald()
                }
                let dismiss: () -> Void = {
                    if model.herald?.id == h.id { model.dismissHerald() }
                }
                if useScroll {
                    HeraldBanner(herald: h, map: map, playVideo: false, onTap: flyAndDismiss, onDismiss: dismiss)
                        .id(h.id)
                        .transition(.opacity)
                } else {
                    HeraldTickerBar(herald: h, map: map, onTap: flyAndDismiss, onDismiss: dismiss)
                        .id(h.id)
                        .transition(.opacity)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .padding(.leading, leadInset).padding(.trailing, trailInset)
        .animation(.easeOut(duration: 0.17), value: model.herald?.id)
        .animation(GameView.hudSpring, value: hudVisible)
    }
}

struct GameCleanMapChip: View {
    let visible: Bool
    let landscape: Bool
    let onExpand: () -> Void
    var body: some View {
        Group {
            if visible {
                Button {
                    GameFeel.shared.tap()
                    onExpand()
                } label: {
                    HStack(spacing: 5) {
                        InkIcon(glyph: .eye, size: 13.5, weight: 1.65).foregroundStyle(Theme.tealInk)
                        Text("展开").font(Theme.kai(12)).foregroundStyle(Theme.ink)
                    }
                    .padding(.horizontal, 11).frame(height: 34)
                    .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))
                }
                .buttonStyle(.giltStandard)
                .padding(.trailing, 12)
                .padding(.top, landscape ? 4 : 6)
                .transition(GiltTransitions.popover(anchor: .topTrailing))
            }
        }
        .animation(GameView.hudSpring, value: visible)
    }
}

struct GameTransportPill: View {
    /// v16.2.0：仅订阅 @Observable HUDClockStore 的 playing/speed，免受网络延迟与事件广播重绘。
    let model: GameModel
    let landscape: Bool
    private static let speedSteps = [1, 2, 4, 8, 16, 32, 64]
    @State private var pickingSpeed = false
    @State private var suppressSpeedTap = false

    private var speedPipCount: Int {
        switch model.hudClock.speed {
        case ..<2: return 1
        case 2..<4: return 2
        case 4..<8: return 3
        case 8..<16: return 4
        default: return 5
        }
    }

    var body: some View {
        let clock = model.hudClock
        let sealSize: CGFloat = landscape ? 34 : Theme.Control.sealButtonSize
        let isUltra = clock.speed >= 32
        let isBoosted = clock.speed > 1 && !isUltra
        let pips = speedPipCount
        HStack(spacing: 4) {
            Button {
                if suppressSpeedTap {
                    suppressSpeedTap = false
                    return
                }
                GameFeel.shared.tap()
                model.cycleSpeed()
            } label: {
                VStack(spacing: 1.5) {
                    Text("\(clock.speed)×")
                        .font(landscape ? Theme.kai(12) : Theme.kai(13))
                        .foregroundStyle(isUltra ? Theme.amberInk : (isBoosted ? Theme.tealInk : Theme.ink))
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .contentTransition(.numericText())
                    HStack(spacing: 2.0) {
                        ForEach(0..<5, id: \.self) { i in
                            let lit = i < pips
                            Capsule()
                                .fill(
                                    isUltra
                                        ? (lit ? Theme.amberInk : Theme.amberInk.opacity(0.28))
                                        : (lit ? Theme.tealInk : Theme.hairline)
                                )
                                .frame(width: 4.2, height: 2.2)
                        }
                    }
                }
                .padding(.horizontal, landscape ? 8 : 10)
                .padding(.vertical, landscape ? 4.5 : 5.5)
                .background {
                    if isUltra {
                        Capsule().fill(Theme.amber)
                    } else if isBoosted {
                        ZStack {
                            Capsule().fill(Theme.wash)
                            Capsule().fill(GiltTokens.Palette.mark)
                        }
                    } else {
                        Capsule().fill(Theme.wash)
                    }
                }
                .overlay(
                    Capsule()
                        .strokeBorder(
                            isUltra ? Color.clear : (isBoosted ? GiltTokens.Palette.gold.opacity(0.45) : Theme.hairline),
                            lineWidth: 0.8
                        )
                )
                .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                .contentShape(Rectangle())
                .animation(GiltMotion.stepperRoll, value: clock.speed)
            }
            .buttonStyle(.giltStandard)
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.34).onEnded { _ in
                    suppressSpeedTap = true
                    GameFeel.shared.tap()
                    pickingSpeed = true
                }
            )
            .gameChoiceDialog(
                isPresented: $pickingSpeed,
                title: "选择推演倍速",
                message: "轻点倍速胶囊可逐级切换，长按可一步直达目标倍速。",
                seal: "速",
                actions: {
                    Self.speedSteps.map { step in
                        let title = step == 64 ? "\(step)× 超高速看海" : (step == 32 ? "\(step)× 极速看海" : "\(step)× 倍速")
                        return .normal(title, selected: clock.speed == step) {
                            model.speed = step
                        }
                    }
                }
            )
            PlaySealButton(playing: clock.playing, size: sealSize) { model.togglePlay() }
                .sensoryFeedback(.impact(weight: .light), trigger: clock.playing)
        }
    }
}
