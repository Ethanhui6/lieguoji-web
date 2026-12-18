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

    private var showUndo: Bool {
        panel == nil && !model.replayActive && !hiddenByMode && model.recentUndoOrder != nil
    }

    private var showMicroDock: Bool {
        hudVisible && panel == nil && !model.replayActive && !hiddenByMode && (controller.selectedArmy != nil || controller.selectedFleet != nil)
    }

    private var showPortraitBar: Bool {
        !landscape && hudVisible && !hiddenByMode
    }

    private func undoBar(_ undo: GameModel.RecentMilitaryOrder) -> some View {
        HStack(spacing: 10) {
            InkIcon(glyph: .rewind, size: 13.5, weight: 1.85)
                .foregroundStyle(Theme.tealInk)
            Text("已下达：\(undo.summary)")
                .font(Theme.label)
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                GameFeel.shared.tap()
                let orderID = undo.id
                Task { await model.undoRecentMilitaryOrder(id: orderID) }
            } label: {
                Text("撤回军令")
                    .font(Theme.kai(13))
                    .foregroundStyle(Theme.onAccent)
                    .fixedSize()
                    .padding(.horizontal, 12)
                    .frame(minHeight: 32)
                    .background(Theme.commandSurface, in: Capsule(style: .continuous))
                    .frame(minHeight: GiltTokens.Space.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.giltPrimary)
        }
        .padding(.leading, 16)
        .padding(.trailing, 7)
        .frame(minHeight: GiltTokens.Space.minTouch)
        .glass(Capsule(style: .continuous))
        .frame(maxWidth: landscape ? 560 : .infinity)
        .padding(.leading, landscape ? max(leadSafe, 12) : 12)
        .padding(.trailing, landscape ? max(trailSafe, 12) : 12)
    }

    var body: some View {
        VStack(spacing: 8) {
            if showUndo || showMicroDock {
                // These two controls travel together. Keep the tab bar and time
                // controls anchored even when a selected regiment is near them.
                VStack(spacing: 8) {
                    if let undo = model.recentUndoOrder, showUndo {
                        undoBar(undo)
                            .padding(.bottom, (!showMicroDock && !showPortraitBar) ? 8 : 0)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    if showMicroDock {
                        GameTacticalMicroDock(
                            model: model,
                            controller: controller,
                            landscape: landscape,
                            totalWidth: totalWidth,
                            leadSafe: leadSafe,
                            trailSafe: trailSafe,
                            marchRetreat: $marchRetreat,
                            show: show,
                            say: say
                        )
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .modifier(GameMapNotice(controller: controller, kind: .dock))
            }
            if showPortraitBar {
                GamePortraitBottomBar(model: model, activeTab: panel?.tab, totalWidth: totalWidth, tabMarker: tabMarker, show: show)
                    .allowsHitTesting(showPortraitBar)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(GameView.hudSpring, value: showUndo)
        .animation(GameView.hudSpring, value: showMicroDock)
        .animation(GameView.hudSpring, value: showPortraitBar)
        .animation(Motion.panel, value: controller.selectedArmy)
        .animation(Motion.panel, value: controller.selectedFleet)
        .allowsHitTesting(showUndo || showMicroDock || showPortraitBar)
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
    var totalWidth: CGFloat = 390
    let leadSafe: CGFloat
    let trailSafe: CGFloat
    @Binding var marchRetreat: Bool
    let show: (Panel) -> Void
    let say: (String) -> Void

    private enum UnitKind: Hashable { case army, fleet }
    private struct UnitToken: Hashable {
        let world: UUID
        let epoch: Int
        let kind: UnitKind
        let id: String
        let nation: Int
    }

    @State private var busyRequests: [UnitToken: UUID] = [:]
    @State private var pendingTargetUnit: UnitToken?

    private var isNarrowPortrait: Bool {
        !landscape && totalWidth > 0 && totalWidth < 370
    }

    private var currentSelection: (token: UnitToken, index: Int)? {
        guard model.map != nil else { return nil }
        if controller.selectedArmy != nil,
           let resolved = model.resolveArmy(id: controller.selectedArmyId, fallback: controller.selectedArmy) {
            let stableID = resolved.army.id.isEmpty ? "#\(resolved.index):\(resolved.army.name)" : resolved.army.id
            return (
                UnitToken(world: model.worldID, epoch: model.worldEpoch, kind: .army, id: stableID, nation: resolved.army.nation),
                resolved.index
            )
        }
        if controller.selectedFleet != nil,
           let resolved = model.resolveFleet(id: controller.selectedFleetId, fallback: controller.selectedFleet) {
            let stableID = resolved.fleet.id.isEmpty ? "#\(resolved.index):\(resolved.fleet.name)" : resolved.fleet.id
            return (
                UnitToken(world: model.worldID, epoch: model.worldEpoch, kind: .fleet, id: stableID, nation: resolved.fleet.nation),
                resolved.index
            )
        }
        return nil
    }

    private var currentUnit: UnitToken? { currentSelection?.token }

    private func isBusy(for unit: UnitToken) -> Bool {
        busyRequests[unit] != nil
    }

    private func adoptPendingTarget(for unit: UnitToken?) -> Bool {
        guard let unit else { return false }
        var cleared = false
        switch unit.kind {
        case .army:
            if controller.marchingFleet != nil {
                controller.marchingFleet = nil
                cleared = true
            }
            if controller.marchingArmy != nil {
                pendingTargetUnit = unit
            }
        case .fleet:
            if controller.marchingArmy != nil || marchRetreat {
                controller.marchingArmy = nil
                marchRetreat = false
                cleared = true
            }
            if controller.marchingFleet != nil {
                pendingTargetUnit = unit
            }
        }
        return cleared
    }

    private func resetForWorldSwitch() {
        busyRequests.removeAll()
        pendingTargetUnit = nil
        var cleared = false
        if controller.marchingArmy != nil || marchRetreat {
            controller.marchingArmy = nil
            marchRetreat = false
            cleared = true
        }
        if controller.marchingFleet != nil {
            controller.marchingFleet = nil
            cleared = true
        }
        if cleared { model.refreshArmies() }
    }

    private func handleUnitChange(from old: UnitToken?, to now: UnitToken?) {
        if let old, let now, old.world != now.world || old.epoch != now.epoch {
            resetForWorldSwitch()
            return
        }
        var cleared = false
        if let old, pendingTargetUnit == old {
            if old.kind == .army && (controller.marchingArmy != nil || marchRetreat) {
                controller.marchingArmy = nil
                marchRetreat = false
                cleared = true
            } else if old.kind == .fleet && controller.marchingFleet != nil {
                controller.marchingFleet = nil
                cleared = true
            }
            pendingTargetUnit = nil
        } else if now == nil {
            if controller.marchingArmy != nil || marchRetreat || controller.marchingFleet != nil {
                controller.marchingArmy = nil
                controller.marchingFleet = nil
                marchRetreat = false
                cleared = true
            }
            pendingTargetUnit = nil
        }
        if adoptPendingTarget(for: now) {
            cleared = true
        }
        if cleared { model.refreshArmies() }
    }

    private func runArmyAction(
        unit: UnitToken,
        army a: GameState.Army,
        work: @escaping @MainActor (Int, GameState.Army) async -> (message: String?, clearTarget: Bool, refresh: Bool)
    ) {
        guard !isBusy(for: unit) else { return }
        let requestID = UUID()
        busyRequests[unit] = requestID
        Task { @MainActor in
            defer {
                if busyRequests[unit] == requestID {
                    busyRequests.removeValue(forKey: unit)
                }
            }
            guard unit.world == model.worldID,
                  unit.epoch == model.worldEpoch,
                  currentUnit == unit,
                  (controller.selectedArmyId == nil || controller.selectedArmyId == a.id),
                  let active = model.resolveArmy(id: a.id, fallback: nil),
                  active.army.nation == a.nation else {
                if unit.world == model.worldID, unit.epoch == model.worldEpoch, currentUnit == unit {
                    say("军团已变动，请核对去向。")
                }
                return
            }
            let outcome = await work(active.index, active.army)
            guard unit.world == model.worldID, unit.epoch == model.worldEpoch else { return }
            if outcome.clearTarget, pendingTargetUnit == unit || (pendingTargetUnit == nil && currentUnit == unit) {
                controller.marchingArmy = nil
                marchRetreat = false
                if pendingTargetUnit == unit { pendingTargetUnit = nil }
            }
            if outcome.refresh {
                model.refreshArmies()
            }
            if currentUnit == unit, let message = outcome.message, !message.isEmpty {
                say(message)
            }
        }
    }

    private func runFleetAction(
        unit: UnitToken,
        fleet f: GameState.Fleet,
        work: @escaping @MainActor (Int, GameState.Fleet) async -> (message: String?, notify: Bool?, clearTarget: Bool, refresh: Bool)
    ) {
        guard !isBusy(for: unit) else { return }
        let requestID = UUID()
        busyRequests[unit] = requestID
        Task { @MainActor in
            defer {
                if busyRequests[unit] == requestID {
                    busyRequests.removeValue(forKey: unit)
                }
            }
            guard unit.world == model.worldID,
                  unit.epoch == model.worldEpoch,
                  currentUnit == unit,
                  (controller.selectedFleetId == nil || controller.selectedFleetId == f.id),
                  let active = model.resolveFleet(id: f.id, fallback: nil),
                  active.fleet.nation == f.nation else {
                if unit.world == model.worldID, unit.epoch == model.worldEpoch, currentUnit == unit {
                    say("舰队已变动，请核对去向。")
                }
                return
            }
            let outcome = await work(active.index, active.fleet)
            guard unit.world == model.worldID, unit.epoch == model.worldEpoch else { return }
            if outcome.clearTarget, pendingTargetUnit == unit || (pendingTargetUnit == nil && currentUnit == unit) {
                controller.marchingFleet = nil
                if pendingTargetUnit == unit { pendingTargetUnit = nil }
            }
            if outcome.refresh {
                model.refreshArmies()
            }
            if currentUnit == unit {
                if let message = outcome.message, !message.isEmpty {
                    say(message)
                }
                if let ok = outcome.notify {
                    GameFeel.shared.notify(ok ? .success : .error)
                }
            }
        }
    }

    private func clearSelection() {
        controller.selectedArmy = nil
        controller.selectedArmyId = nil
        controller.marchingArmy = nil
        controller.selectedFleet = nil
        controller.selectedFleetId = nil
        controller.marchingFleet = nil
        marchRetreat = false
        pendingTargetUnit = nil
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
            } else if controller.selectedArmy != nil, let id = controller.selectedArmyId {
                UnitTransferNotice(model: model, source: id, fleet: false, compact: true, close: clearSelection)
            } else if controller.selectedFleet != nil, let id = controller.selectedFleetId {
                UnitTransferNotice(model: model, source: id, fleet: true, compact: true, close: clearSelection)
            }
        }
        .frame(maxWidth: landscape ? 560 : .infinity)
        .padding(.leading, landscape ? max(leadSafe, 12) : 12)
        .padding(.trailing, landscape ? max(trailSafe, 12) : 12)
        .padding(.bottom, landscape ? 8 : 0)
        .onAppear {
            if adoptPendingTarget(for: currentUnit) {
                model.refreshArmies()
            }
        }
        .onChange(of: currentUnit) { old, now in
            handleUnitChange(from: old, to: now)
        }
        .onChange(of: currentSelection?.index) { _, newIndex in
            guard let newIndex, let unit = currentUnit, pendingTargetUnit == unit else { return }
            switch unit.kind {
            case .army:
                if controller.marchingArmy != nil && controller.marchingArmy != newIndex {
                    controller.marchingArmy = newIndex
                }
            case .fleet:
                if controller.marchingFleet != nil && controller.marchingFleet != newIndex {
                    controller.marchingFleet = newIndex
                }
            }
        }
        .onChange(of: controller.marchingArmy) { _, target in
            if target == nil {
                if pendingTargetUnit?.kind == .army { pendingTargetUnit = nil }
                if marchRetreat { marchRetreat = false }
            } else if pendingTargetUnit == nil, let unit = currentUnit, unit.kind == .army {
                pendingTargetUnit = unit
            }
        }
        .onChange(of: controller.marchingFleet) { _, target in
            if target == nil {
                if pendingTargetUnit?.kind == .fleet { pendingTargetUnit = nil }
            } else if pendingTargetUnit == nil, let unit = currentUnit, unit.kind == .fleet {
                pendingTargetUnit = unit
            }
        }
        .onChange(of: model.worldEpoch) { _, _ in resetForWorldSwitch() }
        .onChange(of: model.worldID) { _, _ in resetForWorldSwitch() }
    }

    private func nationName(_ n: Int, map: WorldMap) -> String? {
        if let state = model.state, state.nations.indices.contains(n),
           let raw = state.nations[n].name?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            let short = MapLayers.stateLabel(raw, full: false).trimmingCharacters(in: .whitespacesAndNewlines)
            if !short.isEmpty { return short }
        }
        if map.meta.nations.indices.contains(n) {
            let raw = map.meta.nations[n].name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !raw.isEmpty {
                let short = MapLayers.stateLabel(raw, full: false).trimmingCharacters(in: .whitespacesAndNewlines)
                if !short.isEmpty { return short }
            }
        }
        return nil
    }

    private func unitTitle(nation n: Int, name: String, map: WorldMap) -> String {
        let unitName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let nationLabel = nationName(n, map: map) else { return unitName }
        return unitName.isEmpty ? nationLabel : "\(nationLabel) · \(unitName)"
    }

    private func nationColor(_ n: Int, map: WorldMap) -> Color {
        if let state = model.state, state.nations.indices.contains(n),
           let css = state.nations[n].color?.trimmingCharacters(in: .whitespacesAndNewlines), !css.isEmpty {
            return Names.color(css)
        }
        if map.meta.nations.indices.contains(n) {
            let css = map.meta.nations[n].color.trimmingCharacters(in: .whitespacesAndNewlines)
            if !css.isEmpty { return Names.color(css) }
        }
        return Theme.ink2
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
        let stableID = a.id.isEmpty ? "#\(armyIndex):\(a.name)" : a.id
        let unit = UnitToken(world: model.worldID, epoch: model.worldEpoch, kind: .army, id: stableID, nation: a.nation)
        let unitBusy = isBusy(for: unit)
        let titleText = unitTitle(nation: a.nation, name: a.name, map: map)
        let tint = nationColor(a.nation, map: map)
        let fighting = a.status == "fighting"
        let blocked = !fighting && a.travel == "blocked"
        let canHalt = a.travel == "moving" || a.travel == "blocked"
        let blockedNote: String? = blocked ? UnitOrderReading(army: a).note.flatMap {
            let trimmed = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        } : nil
        let statusLabel: String = fighting
            ? "交战中"
            : (blocked
                ? (a.status == "retreating" ? "撤退受阻" : (a.manual ? "亲控受阻" : "行程受阻"))
                : (a.travel == "moving" ? "行军中" : (a.manual ? "亲控待命" : "军议自动")))
        let armyTargetActive = controller.marchingArmy != nil && (
            pendingTargetUnit == unit
                || (pendingTargetUnit == nil && controller.marchingArmy == armyIndex)
        )
        let marchingThis = armyTargetActive && !marchRetreat
        let retreatingThis = armyTargetActive && marchRetreat
        let canSelectSameProvince = (a.embarked != true) && map.meta.provinces.indices.contains(a.province)
        let sameProvCount = canSelectSameProvince
            ? model.sameProvinceArmyIndices(province: a.province, nation: a.nation).count
            : 0
        let destName: String? = a.destination.flatMap { d in
            map.meta.provinces.indices.contains(d) ? map.meta.provinces[d].name : nil
        }

        let armyMetrics = HStack(spacing: 6) {
            EditorialValueText(Names.wan(a.troops), size: 12.5, color: Theme.ink)
            Text("士\(a.morale)")
                .font(Theme.numeral(11.2))
                .foregroundStyle(a.morale < 35 ? Theme.seal : Theme.ink2)
                .fixedSize()
            Text("粮\(a.supplies)")
                .font(Theme.numeral(11.2))
                .foregroundStyle(a.supplies < 25 ? Theme.seal : Theme.tealInk)
                .fixedSize()
        }
        let hasArmyAlerts = (a.seaSupplyCut == true) || (a.encircled == true)
        let armyAlerts = HStack(spacing: 4) {
            if a.seaSupplyCut == true {
                Text("海运受阻")
                    .font(Theme.kai(10.5))
                    .foregroundStyle(Theme.seal)
                    .fixedSize()
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Theme.folioSurface, in: Capsule())
            }
            if a.encircled == true {
                Text("被围")
                    .font(Theme.kai(10.5))
                    .foregroundStyle(Theme.seal)
                    .fixedSize()
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Theme.folioSurface, in: Capsule())
            }
        }
        let armyStatusBadge = Group {
            if blocked {
                Text(statusLabel)
                    .font(Theme.kai(10.5))
                    .foregroundStyle(Theme.seal)
                    .fixedSize()
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Theme.folioSurface, in: Capsule())
            } else {
                Text(statusLabel)
                    .font(Theme.kai(10.5))
                    .foregroundStyle(fighting ? Theme.seal : Theme.ink2)
                    .fixedSize()
            }
        }
        let armyPrimaryStatus = HStack(spacing: 5) {
            armyStatusBadge
            if let destName {
                Text("→ \(destName)")
                    .font(Theme.kai(10.5))
                    .foregroundStyle(Theme.tealInk)
                    .lineLimit(1)
            }
        }
        let armyStatusView = ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) {
                armyStatusBadge
                if let destName {
                    Text("→ \(destName)")
                        .font(Theme.kai(10.5))
                        .foregroundStyle(Theme.tealInk)
                        .fixedSize()
                }
                if hasArmyAlerts {
                    armyAlerts
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                armyPrimaryStatus
                if hasArmyAlerts {
                    armyAlerts
                }
            }
        }

        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 6) {
                Capsule(style: .continuous)
                    .fill(tint)
                    .frame(width: 9, height: 18)
                VStack(alignment: .leading, spacing: 2) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            Text(titleText)
                                .font(Theme.kai(14.5))
                                .foregroundStyle(Theme.ink)
                                .fixedSize(horizontal: true, vertical: false)
                            armyMetrics
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(titleText)
                                .font(Theme.kai(14.5))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                            armyMetrics
                        }
                    }
                    if !isNarrowPortrait {
                        armyStatusView
                    }
                }
                Spacer(minLength: 2)
                HStack(spacing: 2) {
                    Button {
                        GameFeel.shared.tap()
                        controller.marchingArmy = nil
                        marchRetreat = false
                        pendingTargetUnit = nil
                        show(.army(armyIndex))
                    } label: {
                        Text("详览")
                            .font(Theme.kai(12))
                            .foregroundStyle(Theme.tealInk)
                            .fixedSize()
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Theme.folioSurface, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(Theme.goldRim, lineWidth: 0.8))
                            .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltStandard)

                    Button {
                        clearSelection()
                    } label: {
                        InkIcon(glyph: .close, size: 13, weight: 1.9)
                            .foregroundStyle(Theme.ink2)
                            .padding(8.5)
                            .background(Theme.folioSurface, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
                            .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltSubtle)
                    .accessibilityLabel("关闭军团指挥条")
                }
            }

            if isNarrowPortrait {
                armyStatusView
            }

            if let blockedNote {
                Text(blockedNote)
                    .font(Theme.kai(11))
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.wash, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                            .strokeBorder(Theme.seal.opacity(0.35), lineWidth: 0.7)
                    )
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    microPill(
                        title: marchingThis ? "点地图进军" : "行军",
                        glyph: .march,
                        accent: marchingThis,
                        disabled: fighting || unitBusy
                    ) {
                        if marchingThis {
                            controller.marchingArmy = nil
                            pendingTargetUnit = nil
                        } else {
                            if !a.id.isEmpty { controller.selectedArmyId = a.id }
                            controller.marchingFleet = nil
                            marchRetreat = false
                            controller.marchingArmy = armyIndex
                            pendingTargetUnit = unit
                            say("点选地图州郡即刻调兵")
                        }
                        model.refreshArmies()
                    }

                    microPill(
                        title: retreatingThis ? "点地图撤退" : "撤退",
                        glyph: .retreat,
                        accent: retreatingThis,
                        tint: Theme.seal,
                        disabled: unitBusy
                    ) {
                        if retreatingThis {
                            controller.marchingArmy = nil
                            marchRetreat = false
                            pendingTargetUnit = nil
                        } else {
                            if !a.id.isEmpty { controller.selectedArmyId = a.id }
                            controller.marchingFleet = nil
                            marchRetreat = true
                            controller.marchingArmy = armyIndex
                            pendingTargetUnit = unit
                            say("点选撤退目标州郡（途中避战）")
                        }
                        model.refreshArmies()
                    }

                    microPill(
                        title: canHalt ? "止步" : "驻守",
                        glyph: .fortress,
                        accent: false,
                        disabled: unitBusy
                    ) {
                        runArmyAction(unit: unit, army: a) { activeIndex, activeArmy in
                            if activeArmy.travel == "moving" || activeArmy.travel == "blocked" {
                                let err = await model.order(army: activeIndex, to: nil)
                                return (err ?? "\(activeArmy.name)已原地止步待命", true, true)
                            } else {
                                let out = await model.armyAction("holdArmy", armyId: activeArmy.id)
                                return (out.message, true, true)
                            }
                        }
                    }

                    microPill(
                        title: fieldOrderLabel(a.fieldOrder),
                        glyph: .speed,
                        accent: a.fieldOrder == "forcedMarch" || a.fieldOrder == "entrench",
                        disabled: unitBusy
                    ) {
                        let nxt = nextFieldOrder(a.fieldOrder)
                        runArmyAction(unit: unit, army: a) { _, activeArmy in
                            let out = await model.setArmyFieldOrder(armyId: activeArmy.id, order: nxt.key)
                            return (out.message.isEmpty ? "已切为\(nxt.label)" : out.message, false, false)
                        }
                    }

                    microPill(
                        title: sameProvCount > 1 ? "选同省(\(sameProvCount))" : "框选协同",
                        glyph: .command,
                        accent: false,
                        disabled: unitBusy
                    ) {
                        if canSelectSameProvince && sameProvCount > 1,
                           let active = model.resolveArmy(id: a.id, fallback: nil),
                           active.army.nation == a.nation,
                           active.army.embarked != true,
                           map.meta.provinces.indices.contains(active.army.province) {
                            let count = model.selectSameProvinceArmiesForRTS(province: active.army.province, nation: active.army.nation)
                            if count > 0 {
                                controller.marchingArmy = nil
                                marchRetreat = false
                                pendingTargetUnit = nil
                                say("已选中本州 \(count) 支友军，点选目标州郡协同进军")
                                return
                            }
                        }
                        controller.marchingArmy = nil
                        marchRetreat = false
                        pendingTargetUnit = nil
                        controller.boxSelecting = true
                        say("在地图拖出方框选择多支军团")
                    }

                    if a.troops >= 4000 && !fighting {
                        microPill(title: "分兵", glyph: .mergeArmy, accent: false, disabled: unitBusy) {
                            runArmyAction(unit: unit, army: a) { _, activeArmy in
                                let out = await model.armyAction("splitArmy", armyId: activeArmy.id)
                                return (out.message, false, true)
                            }
                        }
                    }

                    microPill(
                        title: a.manual ? "交AI" : "亲控",
                        glyph: .computer,
                        accent: a.manual,
                        tint: a.manual ? Theme.jade : Theme.ink,
                        disabled: unitBusy
                    ) {
                        runArmyAction(unit: unit, army: a) { _, activeArmy in
                            let out = await model.armyAction("armyManual", armyId: activeArmy.id, flag: !activeArmy.manual)
                            return (out.message, false, true)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud + 2, style: .continuous))
    }

    @ViewBuilder
    private func fleetDock(map: WorldMap, fleetIndex: Int, fleet f: GameState.Fleet) -> some View {
        let stableID = f.id.isEmpty ? "#\(fleetIndex):\(f.name)" : f.id
        let unit = UnitToken(world: model.worldID, epoch: model.worldEpoch, kind: .fleet, id: stableID, nation: f.nation)
        let unitBusy = isBusy(for: unit)
        let titleText = unitTitle(nation: f.nation, name: f.name, map: map)
        let tint = nationColor(f.nation, map: map)
        let sailingThis = controller.marchingFleet != nil && (
            pendingTargetUnit == unit
                || (pendingTargetUnit == nil && controller.marchingFleet == fleetIndex)
        )
        let hullPct = Int((f.hull * 100).rounded())
        let curMission = f.mission ?? "patrol"
        let lost = f.status == "lost"
        let fleetMetrics = HStack(spacing: 6) {
            Text("\(f.ships)舰")
                .font(Theme.sans(11.5, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .monospacedDigit()
                .fixedSize()
            Text("舰体\(hullPct)%")
                .font(Theme.sans(11))
                .foregroundStyle(hullPct < 35 ? Theme.seal : Theme.jade)
                .monospacedDigit()
                .fixedSize()
        }
        let fleetBadges = HStack(spacing: 5) {
            if f.blockading == true {
                Text("正在封锁")
                    .font(Theme.kai(10.5))
                    .foregroundStyle(Theme.seal)
                    .fixedSize()
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Theme.folioSurface, in: Capsule())
            } else if f.escorting == true {
                Text("护航中")
                    .font(Theme.kai(10.5))
                    .foregroundStyle(Theme.jade)
                    .fixedSize()
            }
            if f.manual {
                Text("亲控")
                    .font(Theme.kai(10.5))
                    .foregroundStyle(Theme.tealInk)
                    .fixedSize()
            }
        }
        let hasFleetBadges = (f.blockading == true) || (f.escorting == true) || f.manual
        let fleetStatusView = ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) {
                Text("任务：\(fleetMissionLabel(curMission))")
                    .font(Theme.kai(10.5))
                    .foregroundStyle(Theme.ink2)
                    .fixedSize()
                if hasFleetBadges {
                    fleetBadges
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("任务：\(fleetMissionLabel(curMission))")
                    .font(Theme.kai(10.5))
                    .foregroundStyle(Theme.ink2)
                    .fixedSize()
                if hasFleetBadges {
                    fleetBadges
                }
            }
        }

        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 6) {
                Capsule(style: .continuous)
                    .fill(tint)
                    .frame(width: 9, height: 18)
                VStack(alignment: .leading, spacing: 2) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            Text(titleText)
                                .font(Theme.kai(14.5))
                                .foregroundStyle(Theme.ink)
                                .fixedSize(horizontal: true, vertical: false)
                            fleetMetrics
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(titleText)
                                .font(Theme.kai(14.5))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                            fleetMetrics
                        }
                    }
                    if !isNarrowPortrait {
                        fleetStatusView
                    }
                }
                Spacer(minLength: 2)
                HStack(spacing: 2) {
                    Button {
                        GameFeel.shared.tap()
                        controller.marchingFleet = nil
                        pendingTargetUnit = nil
                        show(.fleet(fleetIndex))
                    } label: {
                        Text("详览")
                            .font(Theme.kai(12))
                            .foregroundStyle(Theme.tealInk)
                            .fixedSize()
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Theme.folioSurface, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(Theme.goldRim, lineWidth: 0.8))
                            .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltStandard)

                    Button {
                        clearSelection()
                    } label: {
                        InkIcon(glyph: .close, size: 13, weight: 1.9)
                            .foregroundStyle(Theme.ink2)
                            .padding(8.5)
                            .background(Theme.folioSurface, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
                            .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltSubtle)
                    .accessibilityLabel("关闭舰队指挥条")
                }
            }

            if isNarrowPortrait {
                fleetStatusView
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    microPill(
                        title: sailingThis ? "点地图起航" : "出航",
                        glyph: .anchor,
                        accent: sailingThis,
                        disabled: lost || unitBusy
                    ) {
                        if sailingThis {
                            controller.marchingFleet = nil
                            pendingTargetUnit = nil
                        } else {
                            if !f.id.isEmpty { controller.selectedFleetId = f.id }
                            controller.marchingArmy = nil
                            marchRetreat = false
                            controller.marchingFleet = fleetIndex
                            pendingTargetUnit = unit
                            say("点选目标港口或海域调度舰队")
                        }
                        model.refreshArmies()
                    }

                    microPill(
                        title: "一键破封锁",
                        glyph: .war,
                        accent: true,
                        tint: Theme.seal,
                        disabled: lost || unitBusy
                    ) {
                        runFleetAction(unit: unit, fleet: f) { _, activeFleet in
                            let out = await model.fleetBreakBlockade(id: activeFleet.id)
                            return (out.reason, out.ok, out.ok, false)
                        }
                    }

                    microPill(
                        title: "护航",
                        glyph: .waterway,
                        accent: curMission == "escort",
                        disabled: lost || unitBusy
                    ) {
                        runFleetAction(unit: unit, fleet: f) { _, activeFleet in
                            let out = await model.armyAction("fleetMission", armyId: activeFleet.id, text: "escort")
                            return (out.message, nil, false, false)
                        }
                    }

                    microPill(
                        title: "封锁",
                        glyph: .military,
                        accent: curMission == "blockade",
                        disabled: lost || unitBusy
                    ) {
                        runFleetAction(unit: unit, fleet: f) { _, activeFleet in
                            let out = await model.armyAction("fleetMission", armyId: activeFleet.id, text: "blockade")
                            return (out.message, nil, false, false)
                        }
                    }

                    microPill(
                        title: "巡弋",
                        glyph: .compass,
                        accent: curMission == "patrol",
                        disabled: lost || unitBusy
                    ) {
                        runFleetAction(unit: unit, fleet: f) { _, activeFleet in
                            let out = await model.armyAction("fleetMission", armyId: activeFleet.id, text: "patrol")
                            return (out.message, nil, false, false)
                        }
                    }

                    microPill(
                        title: "抢修 100 金",
                        glyph: .refresh,
                        accent: f.repairActive == true,
                        tint: Theme.jade,
                        disabled: lost || unitBusy
                    ) {
                        runFleetAction(unit: unit, fleet: f) { _, activeFleet in
                            let out = await model.armyAction("fleetRepair", armyId: activeFleet.id)
                            return (out.message, nil, false, false)
                        }
                    }

                    microPill(
                        title: f.manual ? "交AI" : "亲控",
                        glyph: .computer,
                        accent: f.manual,
                        tint: f.manual ? Theme.jade : Theme.ink,
                        disabled: lost || unitBusy
                    ) {
                        runFleetAction(unit: unit, fleet: f) { _, activeFleet in
                            let out = await model.armyAction("fleetManual", armyId: activeFleet.id, flag: !activeFleet.manual)
                            return (out.message, nil, false, true)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud + 2, style: .continuous))
    }

    private func microPill(
        title: String,
        glyph: InkGlyph,
        accent: Bool,
        tint: Color = Theme.tealInk,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let isDanger = (tint == Theme.seal)
        let bg: Color
        let fg: Color
        let iconFg: Color
        let stroke: Color
        if disabled {
            bg = Theme.wash
            fg = Theme.ink2
            iconFg = Theme.ink2
            stroke = Theme.hairline
        } else if accent && isDanger {
            bg = Theme.seal
            fg = Theme.onSemanticFill
            iconFg = Theme.onSemanticFill
            stroke = Theme.seal.opacity(0.6)
        } else if accent {
            bg = GiltTokens.Palette.amber
            fg = GiltTokens.Palette.amberInk
            iconFg = GiltTokens.Palette.amberInk
            stroke = Color.clear
        } else {
            bg = Theme.wash
            fg = Theme.ink
            iconFg = tint
            stroke = Theme.hairline
        }
        return Button {
            GameFeel.shared.tap()
            action()
        } label: {
            HStack(spacing: 4) {
                InkIcon(glyph: glyph, size: 12.5, weight: (!disabled && accent) ? 1.85 : 1.55)
                    .foregroundStyle(iconFg)
                Text(title)
                    .font(Theme.kai(12))
                    .foregroundStyle(fg)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(bg, in: Capsule())
            .overlay(Capsule().strokeBorder(stroke, lineWidth: 0.9))
            .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
            .contentShape(Rectangle())
        }
        .buttonStyle(.giltStandard)
        .disabled(disabled)
    }
}

struct GamePortraitBottomBar: View {
    @ObservedObject var model: GameModel
    let activeTab: String?
    var totalWidth: CGFloat = 390
    let tabMarker: Namespace.ID
    let show: (Panel) -> Void

    private var stackTransport: Bool {
        FolioBarLayout.stackedTransport(width: totalWidth)
    }

    private var compactLeaves: Bool {
        FolioBarLayout.compactNavLeaves(width: totalWidth)
    }

    private var sideInset: CGFloat {
        FolioBarLayout.horizontalInset(width: totalWidth, landscape: false)
    }

    private var navLeaves: some View {
        HStack(spacing: 0) {
            TabButton(symbol: "building.columns", title: "国家", glyph: .nation, active: activeTab == "nations", marker: tabMarker, flexible: true, compact: compactLeaves) { show(.nations) }
            TabButton(symbol: "shield", title: "军事", glyph: .military, active: activeTab == "military", marker: tabMarker, flexible: true, compact: compactLeaves) { show(.military) }
            TabButton(symbol: "scroll", title: "外交", glyph: .diplomacy, active: activeTab == "diplomacy", marker: tabMarker, flexible: true, compact: compactLeaves) { show(.diplomacy) }
            TabButton(symbol: "book", title: "纪事", glyph: .chronicle, active: activeTab == "chronicle", marker: tabMarker, flexible: true, compact: compactLeaves) { show(.chronicle) }
            TabButton(symbol: "chart.bar.xaxis", title: "排行", glyph: .ranking, active: activeTab == "statistics", marker: tabMarker, flexible: true, compact: compactLeaves) { show(.statistics) }
        }
        .animation(GiltMotion.segmentSlide, value: activeTab)
        .padding(.horizontal, compactLeaves ? 3 : 5)
        .frame(maxWidth: .infinity)
        .frame(height: Theme.Control.dockHeight)
        .background { FolioPaper(columns: 5) }
    }

    private var transportSlip: some View {
        // Exact Apple concentricity: 52pt capsule (R=26) minus 7pt inset around 38pt PlaySealButton (R=19).
        GameTransportPill(model: model, landscape: false)
            .padding(.leading, 8)
            .padding(.trailing, 7)
            .frame(height: Theme.Control.dockHeight)
            .background { FolioPaper() }
    }

    var body: some View {
        VStack(spacing: 6) {
            if stackTransport {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    transportSlip
                }
                navLeaves
            } else {
                HStack(spacing: Theme.Control.gap) {
                    navLeaves
                    transportSlip
                }
            }
        }
        .padding(.horizontal, sideInset).padding(.bottom, 6)
    }
}

/// v38.6.9 横屏左侧竖轨（带清晰双字中文标签，自动避让灵动岛安全区，去除悬空遮挡气泡）。
struct GameLandscapeRail: View {
    let activeTab: String?
    let hudVisible: Bool
    let hiddenByMode: Bool
    var leadSafe: CGFloat = 10
    let show: (Panel) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var railNS

    private struct RailItem: Identifiable {
        let id: String
        let title: String
        let glyph: InkGlyph
        let panel: Panel
    }

    private static let items: [RailItem] = [
        RailItem(id: "nations", title: "国家", glyph: .nation, panel: .nations),
        RailItem(id: "military", title: "军事", glyph: .military, panel: .military),
        RailItem(id: "diplomacy", title: "外交", glyph: .diplomacy, panel: .diplomacy),
        RailItem(id: "chronicle", title: "纪事", glyph: .chronicle, panel: .chronicle),
        RailItem(id: "statistics", title: "排行", glyph: .ranking, panel: .statistics)
    ]

    var body: some View {
        VStack(spacing: 3) {
            ForEach(Self.items) { item in
                let active = activeTab == item.id
                Button {
                    GameFeel.shared.tap()
                    show(item.panel)
                } label: {
                    VStack(spacing: 3) {
                        InkIcon(glyph: item.glyph, size: 18, weight: active ? 1.95 : 1.55, filled: active,
                                accent: active ? Theme.tealInk.opacity(0.24) : Theme.ink2.opacity(0.14))
                            .scaleEffect(active && !reduceMotion ? 1.035 : 1.0)
                            .animation(GiltMotion.primarySpring, value: active)
                        Text(item.title)
                            .font(Theme.kai(11.5))
                            .lineLimit(1)
                    }
                    .foregroundStyle(active ? Theme.tealInk : Theme.ink)
                    .frame(width: 44, height: 44)
                    .background {
                        if active {
                            FolioSelection(vertical: true)
                                .matchedGeometryEffect(id: "railActive", in: railNS)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(.vertical, 4).padding(.horizontal, 4)
        .background { FolioPaper(columns: 5, vertical: true) }
        .padding(.leading, 8)
        .padding(.top, 50)
        .animation(reduceMotion ? nil : GiltMotion.segmentSlide, value: activeTab)
        .offset(x: hudVisible ? 0 : -80)
        .scaleEffect(hudVisible ? 1 : 0.94, anchor: .leading)
        .opacity(hudVisible ? 1 : 0)
        .animation(GameView.hudSpring, value: hudVisible)
        .opacity(hiddenByMode ? 0 : 1)
        .allowsHitTesting(hudVisible && !hiddenByMode)
    }
}
