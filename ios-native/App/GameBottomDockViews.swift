import SwiftUI
import CoreText
import UniformTypeIdentifiers
import LieguojiCore

struct GameBottomChrome: View {
    @ObservedObject var model: GameModel
    @ObservedObject var controller: MapController
    let landscape: Bool
    let panel: Panel?
    let hudVisible: Bool
    let hiddenByMode: Bool
    let totalWidth: CGFloat
    let leadSafe: CGFloat
    let trailSafe: CGFloat
    @Binding var marchRetreat: Bool
    let tabMarker: Namespace.ID
    let show: (Panel) -> Void
    let say: (String) -> Void
    let onEntered: () -> Void
    var onOpenArmyWheel: (() -> Void)? = nil

    private var showMicroDock: Bool {
        panel == nil && !model.replayActive && !hiddenByMode && (controller.selectedArmy != nil || controller.selectedFleet != nil)
    }

    var body: some View {
        VStack(spacing: 8) {
            if let undo = model.recentUndoOrder, panel == nil, !model.replayActive, !hiddenByMode {
                HStack(spacing: 10) {
                    InkIcon(glyph: .rewind, size: 13.5, weight: 1.85)
                        .foregroundStyle(Theme.seal)
                    Text("已下达：\(undo.summary)")
                        .font(Theme.label)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Button {
                        GameFeel.shared.tap()
                        Task { await model.undoRecentMilitaryOrder() }
                    } label: {
                        Text("撤回军令")
                            .font(Theme.kai(13))
                            .foregroundStyle(Theme.paperLight)
                            .padding(.horizontal, 11)
                            .frame(minHeight: 32)
                            .background(Theme.seal, in: Capsule())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                }
                .padding(.leading, 14)
                .padding(.trailing, 8)
                .frame(minHeight: 44)
                .glass(Capsule())
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if showMicroDock {
                GameTacticalMicroDock(
                    model: model,
                    controller: controller,
                    landscape: landscape,
                    leadSafe: leadSafe,
                    trailSafe: trailSafe,
                    marchRetreat: $marchRetreat,
                    show: show,
                    say: say,
                    onOpenArmyWheel: onOpenArmyWheel
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if !landscape {
                GamePortraitBottomBar(model: model, activeTab: panel?.tab, tabMarker: tabMarker, show: show)
            }
        }
        .animation(GameView.hudSpring, value: showMicroDock)
        .animation(Motion.panel, value: controller.selectedArmy)
        .animation(Motion.panel, value: controller.selectedFleet)
        .offset(y: (hudVisible || showMicroDock) ? 0 : 96)
        .scaleEffect((hudVisible || showMicroDock) ? 1 : 0.96, anchor: .bottom)
        .opacity((hudVisible || showMicroDock) ? 1 : 0)
        .animation(GameView.hudSpring, value: hudVisible)
        .opacity(hiddenByMode ? 0 : 1)
        .allowsHitTesting((hudVisible || showMicroDock) && !hiddenByMode)
        .task {
            try? await Task.sleep(nanoseconds: 60_000_000)
            onEntered()
        }
    }
}

/// v24.0.0 地图级即时微操指挥条（选军/选舰不弹全屏抽屉遮挡战区，支持 1 键行军、撤退、止步、急行军/扎营、同省框选、分兵与水师一键破封锁）。
struct GameTacticalMicroDock: View {
    @ObservedObject var model: GameModel
    @ObservedObject var controller: MapController
    let landscape: Bool
    let leadSafe: CGFloat
    let trailSafe: CGFloat
    @Binding var marchRetreat: Bool
    let show: (Panel) -> Void
    let say: (String) -> Void
    var onOpenArmyWheel: (() -> Void)? = nil

    @State private var busy = false

    private func clearSelection() {
        controller.selectedArmy = nil
        controller.selectedArmyId = nil
        controller.marchingArmy = nil
        controller.selectedFleet = nil
        controller.selectedFleetId = nil
        controller.marchingFleet = nil
        marchRetreat = false
        model.refreshArmies()
    }

    var body: some View {
        Group {
            if let map = model.map,
               controller.selectedArmy != nil,
               let resolved = model.resolveArmy(id: controller.selectedArmyId, fallback: controller.selectedArmy) {
                armyDock(map: map, armyIndex: resolved.index, army: resolved.army)
            } else if let map = model.map,
                      controller.selectedFleet != nil,
                      let resolved = model.resolveFleet(id: controller.selectedFleetId, fallback: controller.selectedFleet) {
                fleetDock(map: map, fleetIndex: resolved.index, fleet: resolved.fleet)
            }
        }
        .frame(maxWidth: landscape ? 560 : .infinity)
        .padding(.leading, landscape ? max(leadSafe, 12) : 12)
        .padding(.trailing, landscape ? max(trailSafe, 12) : 12)
        .padding(.bottom, landscape ? 8 : 0)
    }

    private func fieldOrderLabel(_ raw: String?) -> String {
        switch raw {
        case "forcedMarch": return "急行军"
        case "entrench": return "扎营"
        case "scorched": return "焦土"
        default: return "常备"
        }
    }

    private func nextFieldOrder(_ raw: String?) -> (key: String, label: String) {
        switch raw {
        case "forcedMarch": return ("entrench", "扎营坚壁")
        case "entrench": return ("normal", "常备军令")
        default: return ("forcedMarch", "急行军")
        }
    }

    private func fleetMissionLabel(_ raw: String?) -> String {
        switch raw {
        case "escort": return "护航"
        case "blockade": return "封锁"
        case "raid": return "破交"
        case "refit": return "休整"
        default: return "巡弋"
        }
    }

    @ViewBuilder
    private func armyDock(map: WorldMap, armyIndex: Int, army a: GameState.Army) -> some View {
        let nation = map.meta.nations.indices.contains(a.nation) ? map.meta.nations[a.nation] : nil
        let tint = nation.map { Names.color($0.color) } ?? Theme.ink2
        let fighting = a.status == "fighting"
        let marchingThis = controller.marchingArmy == armyIndex && !marchRetreat
        let retreatingThis = controller.marchingArmy == armyIndex && marchRetreat
        let sameProvCount = (model.state?.armies ?? []).filter {
            $0.troops > 0 && $0.status != "destroyed" && $0.nation == a.nation && $0.province == a.province
        }.count
        let destName: String? = a.destination.flatMap { d in
            map.meta.provinces.indices.contains(d) ? map.meta.provinces[d].name : nil
        }

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(tint)
                    .frame(width: 9, height: 18)
                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 6) {
                        Text(a.name)
                            .font(Theme.kai(14.5))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text(Names.wan(a.troops))
                            .font(Theme.numeral(12))
                            .foregroundStyle(Theme.seal)
                            .fixedSize()
                        Text("士\(a.morale)")
                            .font(Theme.numeral(11.2))
                            .foregroundStyle(a.morale < 35 ? Theme.seal : Theme.ink2)
                            .fixedSize()
                        Text("粮\(a.supplies)")
                            .font(Theme.numeral(11.2))
                            .foregroundStyle(a.supplies < 25 ? Theme.seal : Theme.jade)
                            .fixedSize()
                    }
                    HStack(spacing: 5) {
                        Text(fighting ? "交战中" : (a.travel == "moving" ? "行军中" : (a.manual ? "亲控待命" : "军议自动")))
                            .font(Theme.kai(10.5))
                            .foregroundStyle(fighting ? Theme.seal : Theme.ink2)
                        if let destName {
                            Text("→ \(destName)")
                                .font(Theme.kai(10.5))
                                .foregroundStyle(Theme.seal)
                                .lineLimit(1)
                        }
                        if a.seaSupplyCut == true {
                            Text("海运受阻")
                                .font(Theme.kai(10.5))
                                .foregroundStyle(Theme.seal)
                        }
                        if a.encircled == true {
                            Text("被围")
                                .font(Theme.kai(10.5))
                                .foregroundStyle(Theme.seal)
                        }
                    }
                }
                Spacer(minLength: 4)
                if let onOpenArmyWheel {
                    Button {
                        GameFeel.shared.tap()
                        onOpenArmyWheel()
                    } label: {
                        InkIcon(glyph: .compass, size: 13.5, weight: 1.75)
                            .foregroundStyle(Theme.seal)
                            .frame(width: 28, height: 28)
                            .background(Theme.seal.opacity(0.10), in: Circle())
                            .overlay(Circle().stroke(Theme.seal.opacity(0.35), lineWidth: 0.7))
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("快捷军令轮盘")
                }

                Button {
                    GameFeel.shared.tap()
                    controller.marchingArmy = nil
                    marchRetreat = false
                    show(.army(armyIndex))
                } label: {
                    Text("详览")
                        .font(Theme.kai(12))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 9)
                        .frame(height: 28)
                        .background(Theme.wash, in: Capsule())
                        .overlay(Capsule().stroke(Theme.hairline, lineWidth: 0.7))
                }
                .buttonStyle(PressStyle())

                Button {
                    GameFeel.shared.tap()
                    clearSelection()
                } label: {
                    InkIcon(glyph: .close, size: 13, weight: 1.9)
                        .foregroundStyle(Theme.ink2)
                        .frame(width: 28, height: 28)
                        .background(Theme.wash.opacity(0.8), in: Circle())
                }
                .buttonStyle(PressStyle())
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    microPill(
                        title: marchingThis ? "点地图进军" : "行军",
                        glyph: .march,
                        accent: marchingThis,
                        disabled: fighting || busy
                    ) {
                        if marchingThis {
                            controller.marchingArmy = nil
                        } else {
                            marchRetreat = false
                            controller.marchingArmy = armyIndex
                            say("点选地图州郡即刻调兵")
                        }
                        model.refreshArmies()
                    }

                    microPill(
                        title: retreatingThis ? "点地图撤退" : "撤退",
                        glyph: .retreat,
                        accent: retreatingThis,
                        disabled: busy
                    ) {
                        if retreatingThis {
                            controller.marchingArmy = nil
                            marchRetreat = false
                        } else {
                            marchRetreat = true
                            controller.marchingArmy = armyIndex
                            say("点选撤退目标州郡（途中避战）")
                        }
                        model.refreshArmies()
                    }

                    microPill(
                        title: a.travel == "moving" ? "止步" : "驻守",
                        glyph: .fortress,
                        accent: false,
                        disabled: busy
                    ) {
                        busy = true
                        Task {
                            if a.travel == "moving" {
                                if let err = await model.order(army: armyIndex, to: nil) { say(err) }
                                else { say("\(a.name)已原地止步待命") }
                            } else {
                                let out = await model.armyAction("holdArmy", armyId: a.id)
                                say(out.message)
                            }
                            controller.marchingArmy = nil
                            marchRetreat = false
                            model.refreshArmies()
                            busy = false
                        }
                    }

                    microPill(
                        title: fieldOrderLabel(a.fieldOrder),
                        glyph: .speed,
                        accent: a.fieldOrder == "forcedMarch" || a.fieldOrder == "entrench",
                        disabled: busy
                    ) {
                        let nxt = nextFieldOrder(a.fieldOrder)
                        busy = true
                        Task {
                            let out = await model.setArmyFieldOrder(armyId: a.id, order: nxt.key)
                            say(out.message.isEmpty ? "已切为\(nxt.label)" : out.message)
                            busy = false
                        }
                    }

                    microPill(
                        title: sameProvCount > 1 ? "选同省(\(sameProvCount))" : "框选协同",
                        glyph: .command,
                        accent: false,
                        disabled: busy
                    ) {
                        let count = model.selectSameProvinceArmiesForRTS(province: a.province, nation: a.nation)
                        if count > 0 {
                            controller.marchingArmy = nil
                            say("已选中本州 \(count) 支友军，点选目标州郡协同进军")
                        } else {
                            controller.boxSelecting = true
                            say("在地图拖出方框选择多支军团")
                        }
                    }

                    if a.troops >= 4000 && !fighting {
                        microPill(title: "分兵", glyph: .mergeArmy, accent: false, disabled: busy) {
                            busy = true
                            Task {
                                let out = await model.armyAction("splitArmy", armyId: a.id)
                                say(out.message)
                                model.refreshArmies()
                                busy = false
                            }
                        }
                    }

                    microPill(
                        title: a.manual ? "交AI" : "亲控",
                        glyph: .computer,
                        accent: a.manual,
                        tint: a.manual ? Theme.jade : Theme.ink,
                        disabled: busy
                    ) {
                        busy = true
                        Task {
                            let out = await model.armyAction("armyManual", armyId: a.id, flag: !a.manual)
                            say(out.message)
                            model.refreshArmies()
                            busy = false
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .glass(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private func fleetDock(map: WorldMap, fleetIndex: Int, fleet f: GameState.Fleet) -> some View {
        let nation = map.meta.nations.indices.contains(f.nation) ? map.meta.nations[f.nation] : nil
        let tint = nation.map { Names.color($0.color) } ?? Theme.ink2
        let sailingThis = controller.marchingFleet == fleetIndex
        let hullPct = Int((f.hull * 100).rounded())
        let curMission = f.mission ?? "patrol"
        let lost = f.status == "lost"

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(tint)
                    .frame(width: 9, height: 18)
                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 6) {
                        Text(f.name)
                            .font(Theme.kai(14.5))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text("\(f.ships)舰")
                            .font(Theme.sans(11.5, weight: .semibold))
                            .foregroundStyle(Theme.seal)
                            .monospacedDigit()
                            .fixedSize()
                        Text("舰体\(hullPct)%")
                            .font(Theme.sans(11))
                            .foregroundStyle(hullPct < 35 ? Theme.seal : Theme.jade)
                            .monospacedDigit()
                            .fixedSize()
                    }
                    HStack(spacing: 5) {
                        Text("任务：\(fleetMissionLabel(curMission))")
                            .font(Theme.kai(10.5))
                            .foregroundStyle(Theme.ink2)
                        if f.blockading == true {
                            Text("正在封锁")
                                .font(Theme.kai(10.5))
                                .foregroundStyle(Theme.seal)
                        } else if f.escorting == true {
                            Text("护航中")
                                .font(Theme.kai(10.5))
                                .foregroundStyle(Theme.jade)
                        }
                        if f.manual {
                            Text("亲控")
                                .font(Theme.kai(10.5))
                                .foregroundStyle(Theme.gold)
                        }
                    }
                }
                Spacer(minLength: 4)
                Button {
                    GameFeel.shared.tap()
                    controller.marchingFleet = nil
                    show(.fleet(fleetIndex))
                } label: {
                    Text("详览")
                        .font(Theme.kai(12))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 9)
                        .frame(height: 28)
                        .background(Theme.wash, in: Capsule())
                        .overlay(Capsule().stroke(Theme.hairline, lineWidth: 0.7))
                }
                .buttonStyle(PressStyle())

                Button {
                    GameFeel.shared.tap()
                    clearSelection()
                } label: {
                    InkIcon(glyph: .close, size: 13, weight: 1.9)
                        .foregroundStyle(Theme.ink2)
                        .frame(width: 28, height: 28)
                        .background(Theme.wash.opacity(0.8), in: Circle())
                }
                .buttonStyle(PressStyle())
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    microPill(
                        title: sailingThis ? "点地图起航" : "出航",
                        glyph: .anchor,
                        accent: sailingThis,
                        disabled: lost || busy
                    ) {
                        if sailingThis {
                            controller.marchingFleet = nil
                        } else {
                            controller.marchingFleet = fleetIndex
                            say("点选目标港口或海域调度舰队")
                        }
                        model.refreshArmies()
                    }

                    microPill(
                        title: "一键破封锁",
                        glyph: .war,
                        accent: true,
                        tint: Theme.seal,
                        disabled: lost || busy
                    ) {
                        busy = true
                        Task {
                            let out = await model.fleetBreakBlockade(id: f.id)
                            say(out.reason)
                            GameFeel.shared.notify(out.ok ? .success : .error)
                            if out.ok { controller.marchingFleet = nil }
                            busy = false
                        }
                    }

                    microPill(
                        title: "护航",
                        glyph: .waterway,
                        accent: curMission == "escort",
                        disabled: lost || busy
                    ) {
                        busy = true
                        Task {
                            let out = await model.armyAction("fleetMission", armyId: f.id, text: "escort")
                            say(out.message)
                            busy = false
                        }
                    }

                    microPill(
                        title: "封锁",
                        glyph: .military,
                        accent: curMission == "blockade",
                        disabled: lost || busy
                    ) {
                        busy = true
                        Task {
                            let out = await model.armyAction("fleetMission", armyId: f.id, text: "blockade")
                            say(out.message)
                            busy = false
                        }
                    }

                    microPill(
                        title: "巡弋",
                        glyph: .compass,
                        accent: curMission == "patrol",
                        disabled: lost || busy
                    ) {
                        busy = true
                        Task {
                            let out = await model.armyAction("fleetMission", armyId: f.id, text: "patrol")
                            say(out.message)
                            busy = false
                        }
                    }

                    microPill(
                        title: "抢修",
                        glyph: .refresh,
                        accent: f.repairActive == true,
                        tint: Theme.jade,
                        disabled: lost || busy
                    ) {
                        busy = true
                        Task {
                            let out = await model.armyAction("fleetRepair", armyId: f.id)
                            say(out.message)
                            busy = false
                        }
                    }

                    microPill(
                        title: f.manual ? "交AI" : "亲控",
                        glyph: .computer,
                        accent: f.manual,
                        tint: f.manual ? Theme.jade : Theme.ink,
                        disabled: lost || busy
                    ) {
                        busy = true
                        Task {
                            let out = await model.armyAction("fleetManual", armyId: f.id, flag: !f.manual)
                            say(out.message)
                            model.refreshArmies()
                            busy = false
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .glass(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func microPill(
        title: String,
        glyph: InkGlyph,
        accent: Bool,
        tint: Color = Theme.seal,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            GameFeel.shared.tap()
            action()
        } label: {
            HStack(spacing: 4) {
                InkIcon(glyph: glyph, size: 12.5, weight: accent ? 1.9 : 1.65)
                    .foregroundStyle(accent ? Theme.paperLight : tint)
                Text(title)
                    .font(Theme.kai(12))
                    .foregroundStyle(accent ? Theme.paperLight : Theme.ink)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(accent ? tint : Theme.paperLight.opacity(0.92), in: Capsule())
            .overlay(Capsule().stroke(accent ? tint.opacity(0.55) : Theme.hairline, lineWidth: 0.75))
        }
        .buttonStyle(PressStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.48 : 1)
    }
}

struct GamePortraitBottomBar: View {
    @ObservedObject var model: GameModel
    let activeTab: String?
    let tabMarker: Namespace.ID
    let show: (Panel) -> Void

    var body: some View {
        VStack(spacing: Theme.Control.gap) {
            HStack(spacing: Theme.Control.gap) {
                HStack(spacing: 0) {
                    TabButton(symbol: "building.columns", title: "国家", glyph: .nation, active: activeTab == "nations", marker: tabMarker, flexible: true, compact: false) { show(.nations) }
                    TabButton(symbol: "shield", title: "军事", glyph: .military, active: activeTab == "military", marker: tabMarker, flexible: true, compact: false) { show(.military) }
                    TabButton(symbol: "scroll", title: "外交", glyph: .diplomacy, active: activeTab == "diplomacy", marker: tabMarker, flexible: true, compact: false) { show(.diplomacy) }
                    TabButton(symbol: "book", title: "纪事", glyph: .chronicle, active: activeTab == "chronicle", marker: tabMarker, flexible: true, compact: false) { show(.chronicle) }
                    TabButton(symbol: "chart.bar.xaxis", title: "排行", glyph: .ranking, active: activeTab == "statistics", marker: tabMarker, flexible: true, compact: false) { show(.statistics) }
                }
                .animation(Motion.tap, value: activeTab)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity)
                .frame(height: Theme.Control.dockHeight)
                .glass(Capsule())

                GameTransportPill(model: model, landscape: false)
                    .padding(.horizontal, 5)
                    .frame(height: Theme.Control.dockHeight)
                    .glass(Capsule())
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 6)
    }
}

/// v38.6.3 横屏左侧极窄 44pt 竖轨 + 单胶囊流体提示气泡（切换时沿 Y 轴 `expo.out` 连续滑移，1.1 秒自动隐去还海）。
struct GameLandscapeRail: View {
    let activeTab: String?
    let hudVisible: Bool
    let hiddenByMode: Bool
    let show: (Panel) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var railNS
    @State private var tipIndex: Int? = nil
    @State private var tipVisible = false
    @State private var hideTask: Task<Void, Never>? = nil

    private struct RailItem: Identifiable {
        let id: String
        let title: String
        let glyph: InkGlyph
        let panel: Panel
    }

    private static let items: [RailItem] = [
        RailItem(id: "nations", title: "列国", glyph: .nation, panel: .nations),
        RailItem(id: "military", title: "军事", glyph: .military, panel: .military),
        RailItem(id: "diplomacy", title: "外交", glyph: .diplomacy, panel: .diplomacy),
        RailItem(id: "chronicle", title: "纪事", glyph: .chronicle, panel: .chronicle),
        RailItem(id: "statistics", title: "排行", glyph: .ranking, panel: .statistics)
    ]

    private let rowHeight: CGFloat = 32
    private let rowGap: CGFloat = 4

    private func flashTip(index: Int) {
        hideTask?.cancel()
        if !tipVisible {
            tipIndex = index
            withAnimation(reduceMotion ? nil : Motion.fade) { tipVisible = true }
        } else {
            withAnimation(reduceMotion ? nil : Motion.tooltipGlide) { tipIndex = index }
        }
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(reduceMotion ? nil : Motion.fade) { tipVisible = false }
            }
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(spacing: rowGap) {
                ForEach(Array(Self.items.enumerated()), id: \.element.id) { idx, item in
                    let active = activeTab == item.id
                    Button {
                        GameFeel.shared.tap()
                        flashTip(index: idx)
                        show(item.panel)
                    } label: {
                        InkIcon(glyph: item.glyph, size: 16.5, weight: active ? 2.0 : 1.65, filled: active,
                                accent: active ? Theme.seal.opacity(0.28) : Theme.seal.opacity(0.12))
                            .foregroundStyle(active ? Theme.seal : Theme.ink)
                            .frame(width: 34, height: rowHeight)
                            .background {
                                if active {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Theme.seal.opacity(0.13))
                                        .matchedGeometryEffect(id: "railActive", in: railNS)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(item.title)
                }
            }
            .padding(.vertical, 5).padding(.horizontal, 4)
            .glass(Capsule())

            if let idx = tipIndex, Self.items.indices.contains(idx) {
                let yOff = 5 + CGFloat(idx) * (rowHeight + rowGap) + (rowHeight - 26) * 0.5
                Text(Self.items[idx].title)
                    .font(Theme.label)
                    .foregroundStyle(Theme.paperLight)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(Theme.ink.opacity(0.92), in: Capsule())
                    .offset(y: yOff)
                    .opacity(tipVisible ? 1 : 0)
                    .allowsHitTesting(false)
            }
        }
        .padding(.leading, 10)
        .padding(.top, 52)
        .animation(reduceMotion ? nil : Motion.tap, value: activeTab)
        .offset(x: hudVisible ? 0 : -76)
        .scaleEffect(hudVisible ? 1 : 0.94, anchor: .leading)
        .opacity(hudVisible ? 1 : 0)
        .animation(GameView.hudSpring, value: hudVisible)
        .opacity(hiddenByMode ? 0 : 1)
        .allowsHitTesting(hudVisible && !hiddenByMode)
    }
}
