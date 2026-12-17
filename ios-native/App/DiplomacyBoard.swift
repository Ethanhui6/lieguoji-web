import SwiftUI
import LieguojiCore

/// 深度邦交总览：集成切换视角的鸿胪态势卡、关系筛选条、双边好感仪（-100…+100）、逐项原因拆解、全套快捷外交互动与反霸包围网。
struct DiplomacyBoard: View {
    @ObservedObject var model: GameModel
    let map: WorldMap
    let state: GameState
    let nation: Int
    let fly: (Int) -> Void
    let openNation: (Int) -> Void
    let openWars: () -> Void
    let openChronicle: (Int) -> Void
    var onSwitchNation: (() -> Void)? = nil

    private enum RelationFilter: String, CaseIterable {
        case all = "全部"
        case wars = "交战"
        case treaties = "盟约"
        case neighbors = "接壤"
    }

    private struct WorldKey: Equatable {
        let world: UUID
        let epoch: Int
    }

    private struct BoardScope: Equatable {
        let world: UUID
        let epoch: Int
        let nation: Int
        var worldKey: WorldKey { WorldKey(world: world, epoch: epoch) }
    }

    private struct PendingAction: Equatable {
        let scope: BoardScope
        let token: UUID
    }

    private struct LoadKey: Equatable {
        let scope: BoardScope
        let alive: Bool
        let refresh: AllianceRead
    }

    private struct AllianceRead: Equatable {
        let world: WorldKey
        let period: Int
        let attempt: Int
        let edit: UInt64
    }

    private struct RelationKey: Equatable {
        let scope: BoardScope
        let report: UInt64
        let nations: [GameState.Nation]
    }

    @Environment(\.drawerSettled) private var drawerSettled
    @State private var info: DiplomacyOverview?
    @State private var infoScope: BoardScope?
    @State private var infoRevision: UInt64 = 0
    @State private var relationRows = PanelReading<RelationKey, [Relation]>()
    @State private var failed = false
    @State private var attempt = 0
    @State private var alliances: [GameModel.AllianceRow] = []
    @State private var alliancesWorld: WorldKey?
    @State private var expandedNation: Int? = nil
    @State private var filter: RelationFilter = .all
    @State private var syncedScope: BoardScope?
    @State private var pendingAction: PendingAction?
    @State private var flash: String?
    @State private var warConfirmTarget: Int? = nil
    @Environment(\.dynamicTypeSize) private var typeSize

    struct Relation: Identifiable {
        struct Tag: Identifiable { let id: String; let text: String; let color: Color }
        let id: Int
        var tags: [Tag] = []
        var note = ""
        var rank = 9
        var atWar = false
        var hasTreaty = false
        var isNeighbor = false
        var opinion: DiplomacyOverview.OpinionEntry? = nil
    }

    private func name(_ n: Int) -> String { MilitaryOverview.resolvedNationShortName(n, state: state, map: map) }
    private func fullName(_ n: Int) -> String { MilitaryOverview.resolvedNationName(n, state: state, map: map) ?? "无主" }
    private func color(_ n: Int) -> Color { MilitaryOverview.resolvedNationColor(n, state: state, map: map) }

    private func isAliveOther(_ n: Int) -> Bool {
        n != nation && state.nations.indices.contains(n) && state.nations[n].alive
    }

    private func isScopeCurrent(_ scope: BoardScope) -> Bool {
        model.worldID == scope.world
            && model.worldEpoch == scope.epoch
            && (syncedScope == nil || syncedScope == scope)
    }

    private func isBusy(for scope: BoardScope) -> Bool {
        pendingAction?.scope == scope
    }

    private func targetsAlive(_ targets: [Int], in scope: BoardScope) -> Bool {
        guard isScopeCurrent(scope),
              let live = model.state,
              live.nations.indices.contains(scope.nation),
              live.nations[scope.nation].alive else { return false }
        return targets.allSatisfy { id in
            id != scope.nation && live.nations.indices.contains(id) && live.nations[id].alive
        }
    }

    private func syncScope(_ next: BoardScope) {
        guard syncedScope != next else { return }
        syncedScope = next
        if pendingAction?.scope != next { pendingAction = nil }
        warConfirmTarget = nil
        flash = nil
        expandedNation = nil
        if infoScope != next {
            info = nil
            infoScope = nil
            failed = false
        }
        if alliancesWorld != next.worldKey {
            alliances = []
            alliancesWorld = nil
        }
    }

    private func posturePill(label: String, count: Int?, tint: Color) -> some View {
        let isUrgent = (tint == Theme.seal || tint == Theme.danger) && (count ?? 0) > 0
        return HStack(spacing: 5) {
            Text(label).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.85)
            EditorialValueText(count.map { String($0) } ?? "—", size: 15, color: isUrgent ? Theme.seal : Theme.ink)
        }
        .frame(maxWidth: .infinity).frame(minHeight: 36)
        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(isUrgent ? Theme.seal.opacity(0.42) : Theme.hairline, lineWidth: 0.8))
    }

    private func relations(_ info: DiplomacyOverview) -> [Relation] {
        var rows = [Int: Relation]()
        let warmGold = Theme.gold
        @MainActor func add(_ n: Int, _ text: String, _ color: Color, rank: Int, note: String = "", war: Bool = false, treaty: Bool = false) {
            guard isAliveOther(n) else { return }
            var r = rows[n] ?? Relation(id: n)
            if !r.tags.contains(where: { $0.text == text }) {
                r.tags.append(Relation.Tag(id: "\(n)-\(text)", text: text, color: color))
            }
            r.rank = min(r.rank, rank)
            if !note.isEmpty { r.note = r.note.isEmpty ? note : r.note + " · " + note }
            if war { r.atWar = true }
            if treaty { r.hasTreaty = true }
            rows[n] = r
        }
        for n in info.enemies { add(n, "交战", Theme.seal, rank: 0, war: true) }
        for n in info.allies { add(n, "同盟", Theme.jade, rank: 1, treaty: true) }
        if let lord = info.overlord { add(lord, "宗主", warmGold, rank: 2, treaty: true) }
        for n in info.vassals { add(n, "附庸", warmGold, rank: 2, treaty: true) }
        for p in info.pacts {
            let lbl = DiplomacyOverview.treatyLabel(p.kind)
            let tone: Color = (p.kind == "defense" || p.kind == "trade" || p.kind == "marriage") ? Theme.jade : warmGold
            add(p.nation, lbl, tone, rank: 3, note: "余 \(max(1, p.months)) 月", treaty: true)
        }
        for t in info.truces { add(t.nation, "停战", Theme.ink2, rank: 4, note: "余 \(max(1, t.days / 30)) 月", treaty: true) }
        for op in info.opinions ?? [] {
            guard isAliveOther(op.nation) else { continue }
            var r = rows[op.nation] ?? Relation(id: op.nation)
            r.opinion = op
            r.isNeighbor = op.neighbor
            if op.claim { add(op.nation, "王位宣称", warmGold, rank: 3) }
            if op.neighbor && r.note.isEmpty {
                let ratio = info.troops > 0 ? Double(op.troops) / Double(info.troops) : 0
                let relStr = info.troops > 0 ? (ratio > 1.5 ? "强于我" : ratio < 0.67 ? "弱于我" : "势均") : ""
                r.note = "接壤 · \(Names.wan(op.troops))兵" + (relStr.isEmpty ? "" : "（\(relStr)）")
            }
            if r.rank == 9 { r.rank = op.neighbor ? 5 : 6 }
            rows[op.nation] = r
        }
        for nb in info.neighbors {
            if var r = rows[nb.nation] { r.isNeighbor = true; rows[nb.nation] = r }
        }
        return rows.values.sorted { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            let sa = a.opinion?.score ?? 0, sb = b.opinion?.score ?? 0
            if abs(sa) != abs(sb) { return abs(sa) > abs(sb) }
            return a.id < b.id
        }
    }

    private func filteredRelations(_ all: [Relation]) -> [Relation] {
        switch filter {
        case .all: return all
        case .wars: return all.filter(\.atWar)
        case .treaties: return all.filter(\.hasTreaty)
        case .neighbors: return all.filter(\.isNeighbor)
        }
    }

    private func canPublish(_ request: AllianceRead) -> Bool {
        !Task.isCancelled && request.world == WorldKey(world: model.worldID, epoch: model.worldEpoch)
            && request.period == model.panelReadDay / 30 && request.attempt == attempt
            && request.edit == model.panelEditRevision
    }

    var body: some View {
        let warmGold = Theme.gold
        let scope = BoardScope(world: model.worldID, epoch: model.worldEpoch, nation: nation)
        let observedAlive = state.nations.indices.contains(nation) && state.nations[nation].alive
        let busy = isBusy(for: scope)
        let refresh = AllianceRead(world: scope.worldKey, period: model.panelReadDay / 30,
                                   attempt: attempt, edit: model.panelEditRevision)
        let load = drawerSettled && !busy ? LoadKey(scope: scope, alive: observedAlive, refresh: refresh) : nil
        let allianceRead = drawerSettled && !busy && observedAlive ? refresh : nil
        let currentInfo = infoScope == scope ? info : nil
        let currentAlliances = alliancesWorld == scope.worldKey ? alliances : []
        let livingNeighbors = currentInfo?.neighbors.lazy.filter { isAliveOther($0.nation) }.count
        let livingEnemies = currentInfo?.enemies.lazy.filter(isAliveOther).count
        let livingAllies = currentInfo?.allies.lazy.filter(isAliveOther).count
        let livingPacts = currentInfo?.pacts.lazy.filter { isAliveOther($0.nation) }.count
        let livingVassals = currentInfo?.vassals.lazy.filter(isAliveOther).count
        let warText = state.wars.isEmpty ? "四海承平" : "天下 \(state.wars.count) 场战事"
        LazyVStack(alignment: .leading, spacing: 14) {
            // 1. 集成「切换观察国」的鸿胪邦交态势卡（统一 Group2 卡片语言与手绘图标）
            Group2 {
                VStack(alignment: .leading, spacing: 11) {
                    HStack(alignment: .top, spacing: 10) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous).fill(color(nation)).frame(width: 6, height: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 6) {
                                    Text(fullName(nation)).font(Theme.kai(20)).foregroundStyle(Theme.ink).fixedSize()
                                    if let onSwitchNation { switchNationButton(onSwitchNation) }
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(fullName(nation))
                                        .font(Theme.kai(20)).foregroundStyle(Theme.ink)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                    if let onSwitchNation { switchNationButton(onSwitchNation) }
                                }
                            }
                            Text(warText + (livingNeighbors.map { " · 接壤 \($0) 邦" } ?? ""))
                                .font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        Spacer(minLength: 4)
                        HStack(spacing: 0) {
                            LinkSeal(mark: "都", color: Theme.ink2) { fly(nation) }
                            LinkSeal(mark: "国", color: Theme.jade) { openNation(nation) }
                        }
                    }
                    if typeSize.isAccessibilitySize {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                            posturePill(label: "敌国", count: livingEnemies, tint: Theme.seal)
                            posturePill(label: "同盟", count: livingAllies, tint: Theme.jade)
                            posturePill(label: "条约", count: livingPacts, tint: warmGold)
                            posturePill(label: "附庸", count: livingVassals, tint: Theme.ink2)
                        }
                    } else {
                        HStack(spacing: 7) {
                            posturePill(label: "敌国", count: livingEnemies, tint: Theme.seal)
                            posturePill(label: "同盟", count: livingAllies, tint: Theme.jade)
                            posturePill(label: "条约", count: livingPacts, tint: warmGold)
                            posturePill(label: "附庸", count: livingVassals, tint: Theme.ink2)
                        }
                    }
                }
                .padding(14)
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            coalitions(currentInfo, scope: scope, busy: busy)

            // 3. 同盟一览
            if !currentAlliances.isEmpty {
                SectionLabel("同盟一览（\(currentAlliances.count)）")
                LazyVStack(spacing: 8) {
                    ForEach(currentAlliances) { a in AllianceCard(alliance: a, name: name, color: color, fly: fly) }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }

            mediation(currentInfo, scope: scope, busy: busy)

            relationsSection(currentInfo, scope: scope, busy: busy)

        }
        .paperToast($flash)
        .onAppear {
            syncScope(scope)
        }
        .onChange(of: scope) { _, next in
            syncScope(next)
        }
        .sheet(isPresented: Binding(get: { syncedScope == scope && warConfirmTarget != nil }, set: { if !$0 { warConfirmTarget = nil } })) {
            if let target = warConfirmTarget, syncedScope == scope {
                WarCompareSheet(
                    model: model,
                    attacker: scope.nation,
                    defender: target,
                    onConfirm: {
                        guard syncedScope == scope, warConfirmTarget == target else { return }
                        warConfirmTarget = nil
                        runQuick(scope: scope, targets: [target], fallback: "已向\(name(target))宣战") {
                            await model.declareWar(scope.nation, on: target)
                        }
                    },
                    onCancel: {
                        warConfirmTarget = nil
                    }
                )
                .presentationDetents([.medium, .fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden).font(Theme.section)
            }
        }
        .task(id: load) {
            guard let load, canPublish(load.refresh) else { return }
            guard observedAlive else {
                if isScopeCurrent(scope) {
                    info = nil
                    infoScope = nil
                    failed = false
                }
                return
            }
            let fetchedInfo = await model.diplomacyInfo(scope.nation)
            guard canPublish(load.refresh), targetsAlive([], in: scope), !isBusy(for: scope) else { return }
            info = fetchedInfo
            infoScope = fetchedInfo == nil ? nil : scope
            infoRevision &+= 1
            failed = fetchedInfo == nil
        }
        // 同盟名单属于整个世界。切换观察国只换该国报告，不重启尚在途的同盟读取。
        .task(id: allianceRead) {
            guard let allianceRead, canPublish(allianceRead) else { return }
            let fetchedAlliances = await model.allianceList()
            guard canPublish(allianceRead) else { return }
            alliances = fetchedAlliances
            alliancesWorld = allianceRead.world
        }
    }

    @ViewBuilder
    private func coalitions(_ currentInfo: DiplomacyOverview?, scope: BoardScope, busy: Bool) -> some View {
        // 2. 霸权威胁警示与反霸包围网
        if let hegemons = currentInfo?.hegemons?.filter({ isAliveOther($0.nation) }), !hegemons.isEmpty {
            SectionLabel("天下霸主 · 合纵遏霸")
            VStack(spacing: 8) {
                ForEach(hegemons) { h in
                    let coalitionButton = Button {
                        runQuick(scope: scope, targets: [h.nation], fallback: "已发起反\(name(h.nation))包围网") {
                            await model.formCoalition(scope.nation, against: h.nation)
                        }
                    } label: {
                        Text("结包围网").font(Theme.label).foregroundStyle(busy ? Theme.ink2 : Theme.onSemanticFill)
                            .lineLimit(1).fixedSize()
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(busy ? Theme.wash : Theme.seal, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(busy ? Theme.hairline : Color.clear, lineWidth: 0.8))
                            .frame(minHeight: GiltTokens.Space.minTouch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle()).disabled(busy)
                    let header = HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(color(h.nation)).frame(width: 8, height: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(name(h.nation)).font(Theme.section).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.78)
                                PaperTag(text: "霸权威胁 \(h.threat)", color: Theme.seal, size: 11).fixedSize()
                            }
                            Text("疆域炽盛、震慑四邻，可号召诸邦结成共同防御包围网").font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(2)
                        }
                    }
                    Group2 {
                        Group {
                            if typeSize >= .xxLarge {
                                VStack(alignment: .leading, spacing: 8) {
                                    header
                                    coalitionButton
                                }
                            } else {
                                HStack(spacing: 10) {
                                    header
                                    Spacer(minLength: 4)
                                    coalitionButton
                                }
                            }
                        }
                        .padding(GiltTokens.Space.cardPadding)
                    }
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    @ViewBuilder
    private func mediation(_ currentInfo: DiplomacyOverview?, scope: BoardScope, busy: Bool) -> some View {
        // 4. 第三方大国斡旋停战
        if let wars = currentInfo?.mediatableWars?.filter({ isAliveOther($0.a) && isAliveOther($0.b) }), !wars.isEmpty {
            SectionLabel("大国斡旋停战")
            Group2 {
                ForEach(Array(wars.prefix(4).enumerated()), id: \.element.id) { idx, w in
                    let mediateButton = Button {
                        runQuick(scope: scope, targets: [w.a, w.b], fallback: "已斡旋\(name(w.a))与\(name(w.b))停火") {
                            await model.mediatePeace(scope.nation, between: w.a, and: w.b)
                        }
                    } label: {
                        Text("出面调停").font(Theme.label).foregroundStyle(busy ? Theme.ink2 : Theme.jade)
                            .lineLimit(1).fixedSize()
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(busy ? Theme.wash : Theme.jadeWash, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(busy ? Theme.hairline : Theme.jade.opacity(0.38), lineWidth: 0.8))
                            .frame(minHeight: GiltTokens.Space.minTouch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle()).disabled(busy)
                    Group {
                        if typeSize >= .xxLarge {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(name(w.a)) ⚔ \(name(w.b))").font(Theme.body).foregroundStyle(Theme.ink)
                                mediateButton
                            }
                        } else {
                            HStack(spacing: 8) {
                                Text("\(name(w.a)) ⚔ \(name(w.b))").font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.76)
                                Spacer(minLength: 6)
                                mediateButton
                            }
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    if idx < min(wars.count, 4) - 1 { Divider2() }
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    @ViewBuilder
    private func relationsSection(_ currentInfo: DiplomacyOverview?, scope: BoardScope, busy: Bool) -> some View {
        // 5. 双边邦交明细 + 快速筛选胶囊
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                SectionLabel(name(nation) + "双边邦交", inset: false).fixedSize()
                Spacer(minLength: 4)
                filterPills(compact: true)
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(name(nation) + "双边邦交", inset: false)
                filterPills(compact: false)
            }
        }
        .padding(.horizontal, Theme.Layout.sectionInset)

        Group2 {
            if let currentInfo {
                let key = RelationKey(scope: scope, report: infoRevision, nations: state.nations)
                let all = relationRows.read(key) { relations(currentInfo) }
                let rows = filteredRelations(all)
                if rows.isEmpty {
                    Text(filter == .all ? "与各国素无往来" : "此分类下暂无相关国家")
                        .font(Theme.body).foregroundStyle(Theme.ink2)
                        .frame(maxWidth: .infinity).padding(.vertical, 18)
                }
                LazyVStack(spacing: 0) {
                    ForEach(rows) { r in
                        RelationRow(
                            relation: r,
                            name: name(r.id),
                            color: color(r.id),
                            expanded: expandedNation == r.id,
                            busy: busy,
                            toggleExpand: {
                                GameFeel.shared.tap()
                                withAnimation(Motion.panel) { expandedNation = expandedNation == r.id ? nil : r.id }
                            },
                            fly: { fly(r.id) },
                            openNation: { openNation(r.id) },
                            openWars: openWars,
                            openChronicle: { openChronicle(r.id) },
                            onAction: { actionKind in
                                switch actionKind {
                                case "peace": runQuick(scope: scope, targets: [r.id], fallback: "已与\(name(r.id))议和停战") { await model.makePeace(scope.nation, r.id) }
                                case "war":
                                    guard !busy else { return }
                                    guard targetsAlive([r.id], in: scope) else {
                                        if isScopeCurrent(scope) {
                                            flash = "所选国家状态已变动，请核对最新邦交"
                                            GameFeel.shared.notify(.error)
                                        }
                                        return
                                    }
                                    warConfirmTarget = r.id
                                case "alliance": runQuick(scope: scope, targets: [r.id], fallback: "已邀\(name(r.id))缔结同盟") { await model.alliance(scope.nation, with: r.id) }
                                case "marriage": runQuick(scope: scope, targets: [r.id], fallback: "已与\(name(r.id))缔结王室联姻") { await model.treaty(scope.nation, r.id, years: 10, kind: "marriage") }
                                case "gift": runQuick(scope: scope, targets: [r.id], fallback: "已遣使赠予\(name(r.id)) 200 金") { await model.gift(scope.nation, to: r.id, gold: 200) }
                                case "trade": runQuick(scope: scope, targets: [r.id], fallback: "已与\(name(r.id))签署通商协定") { await model.treaty(scope.nation, r.id, years: 10, kind: "trade") }
                                case "defense": runQuick(scope: scope, targets: [r.id], fallback: "已与\(name(r.id))缔结共同防御条约") { await model.treaty(scope.nation, r.id, years: 10, kind: "defense") }
                                case "ultimatum": runQuick(scope: scope, targets: [r.id], fallback: "已向\(name(r.id))发出最后通牒") { await model.sendUltimatum(scope.nation, to: r.id, demand: "tribute") }
                                case "covert": runQuick(scope: scope, targets: [r.id], fallback: "已派密使资助\(name(r.id))反对派") { await model.covertAction(scope.nation, target: r.id, kind: "fundRebels") }
                                default: break
                                }
                            }
                        )
                        .overlay(alignment: .bottom) {
                            if r.id != rows.last?.id { Divider2().allowsHitTesting(false) }
                        }
                    }
                }
            } else {
                PanelPending(failed: failed) { attempt &+= 1 }
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    private func switchNationButton(_ action: @escaping () -> Void) -> some View {
        Button {
            GameFeel.shared.tap()
            action()
        } label: {
            HStack(spacing: 3) {
                Text("切换").font(Theme.caption)
                InkIcon(glyph: .chevronDown, size: 11, weight: 1.8)
            }
            .foregroundStyle(Theme.tealInk)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Theme.mark, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(Theme.goldRim, lineWidth: 0.7))
            .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("切换观察国家")
    }

    @ViewBuilder
    private func filterPills(compact: Bool) -> some View {
        if compact && !typeSize.isAccessibilitySize {
            HStack(spacing: 4) {
                ForEach(RelationFilter.allCases, id: \.self) { f in
                    filterPillButton(f, fullWidth: false)
                }
            }
        } else {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: typeSize.isAccessibilitySize ? 2 : 4),
                spacing: 6
            ) {
                ForEach(RelationFilter.allCases, id: \.self) { f in
                    filterPillButton(f, fullWidth: true)
                }
            }
        }
    }

    private func filterPillButton(_ f: RelationFilter, fullWidth: Bool) -> some View {
        let on = filter == f
        return Button {
            GameFeel.shared.tap()
            withAnimation(Motion.tap) { filter = f }
        } label: {
            Text(f.rawValue)
                .font(Theme.kai(11.5))
                .foregroundStyle(on ? Theme.tealInk : Theme.ink2)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 9)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .frame(height: 30)
                .background(on ? Theme.mark : Theme.folioSurface, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(on ? Theme.goldRim : Theme.hairline, lineWidth: 0.8))
                .frame(minWidth: GiltTokens.Space.minTouch, maxWidth: fullWidth ? .infinity : nil, minHeight: GiltTokens.Space.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func runQuick(
        scope: BoardScope,
        targets: [Int],
        fallback: String,
        _ op: @escaping @MainActor () async -> String?
    ) {
        guard !isBusy(for: scope) else { return }
        guard targetsAlive(targets, in: scope) else {
            if isScopeCurrent(scope) {
                flash = "所选国家状态已变动，请核对最新邦交"
                GameFeel.shared.notify(.error)
            }
            return
        }
        GameFeel.shared.tap()
        let pending = PendingAction(scope: scope, token: UUID())
        pendingAction = pending
        Task { @MainActor in
            defer {
                if pendingAction == pending { pendingAction = nil }
            }
            guard pendingAction == pending, targetsAlive(targets, in: scope) else { return }
            let err = await op()
            guard pendingAction == pending, isScopeCurrent(scope) else { return }
            flash = err ?? fallback
            GameFeel.shared.notify(err == nil ? .success : .error)
            attempt &+= 1
        }
    }
}

private struct AllianceCard: View {
    let alliance: GameModel.AllianceRow
    let name: (Int) -> String
    let color: (Int) -> Color
    let fly: (Int) -> Void
    var body: some View {
        Group2 {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Names.color(alliance.color)).frame(width: 10, height: 10)
                    Text(alliance.name).font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1)
                    if alliance.unbreakable { PaperTag(text: "铁盟", color: Theme.jade, size: 11) }
                    Spacer(minLength: 4)
                    Text("\(alliance.members.count) 国").font(Theme.label).foregroundStyle(Theme.ink2)
                }
                FlowChips(items: alliance.members.map { n -> (Int, String, Color, String?) in (n, name(n), color(n), nil) }) { n in fly(n) }
            }
            .padding(GiltTokens.Space.cardPadding).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// 渐进披露式双边关系行：首层一眼看国名、好感分值、立场与条约；点击展开第二层看逐项原因拆解条与完整外交博弈操作。
private struct RelationRow: View {
    let relation: DiplomacyBoard.Relation
    let name: String
    let color: Color
    let expanded: Bool
    let busy: Bool
    let toggleExpand: () -> Void
    let fly: () -> Void
    let openNation: () -> Void
    let openWars: () -> Void
    let openChronicle: () -> Void
    let onAction: (String) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var stanceColor: Color {
        guard let op = relation.opinion else { return Theme.ink2 }
        if relation.atWar || op.score <= -22 { return Theme.seal }
        if op.score >= 25 { return Theme.jade }
        return Theme.ink2
    }

    private var quickSeals: some View {
        HStack(spacing: 0) {
            if relation.atWar { LinkSeal(mark: "战", color: Theme.seal, action: openWars) }
            LinkSeal(mark: "都", color: Theme.ink2, action: fly)
            LinkSeal(mark: "国", color: Theme.jade, action: openNation)
        }
    }

    var body: some View {
        let warmGold = Theme.gold
        let stanceText = relation.opinion?.stance
        let dedupTags = Array(relation.tags.filter { $0.text != stanceText }.prefix(2))
        VStack(alignment: .leading, spacing: 8) {
            let summaryButton = Button(action: toggleExpand) {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(color).frame(width: 8, height: 34)
                    VStack(alignment: .leading, spacing: 3) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 5) {
                                Text(name).font(Theme.section).foregroundStyle(Theme.ink).fixedSize()
                                if let op = relation.opinion {
                                    PaperTag(text: "\(op.stance) \(op.score > 0 ? "+" : "")\(op.score)", color: stanceColor, size: 11).fixedSize()
                                }
                                ForEach(dedupTags) { t in PaperTag(text: t.text, color: t.color, size: 11).fixedSize() }
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 5) {
                                    Text(name).font(Theme.section).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.8)
                                    if let op = relation.opinion {
                                        PaperTag(text: "\(op.stance) \(op.score > 0 ? "+" : "")\(op.score)", color: stanceColor, size: 11).fixedSize()
                                    }
                                }
                                if !dedupTags.isEmpty {
                                    HStack(spacing: 4) {
                                        ForEach(dedupTags) { t in PaperTag(text: t.text, color: t.color, size: 11).fixedSize() }
                                    }
                                }
                            }
                        }
                        if let op = relation.opinion {
                            OpinionGauge(score: op.score, height: 5).frame(maxWidth: 165)
                        } else if !relation.note.isEmpty {
                            Text(relation.note).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                }
                .frame(minHeight: GiltTokens.Space.minTouch)
                .contentShape(Rectangle())
            }
            .buttonStyle(.giltRow)

            if typeSize >= .xxLarge {
                VStack(alignment: .leading, spacing: 4) {
                    summaryButton
                    quickSeals
                }
            } else {
                HStack(spacing: 4) {
                    summaryButton
                    quickSeals
                }
            }

            if expanded {
                VStack(alignment: .leading, spacing: 8) {
                    if !relation.note.isEmpty {
                        Text(relation.note).font(Theme.caption).foregroundStyle(Theme.ink2)
                    }
                    if let reasons = relation.opinion?.reasons, !reasons.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(reasons.prefix(6)) { r in
                                HStack {
                                    Text(r.label).font(Theme.caption).foregroundStyle(Theme.ink2)
                                    Spacer()
                                    Text("\(r.delta > 0 ? "+" : "")\(r.delta)").font(Theme.caption)
                                        .foregroundStyle(r.delta > 0 ? Theme.jade : Theme.seal).monospacedDigit()
                                }
                            }
                        }
                        .padding(10)
                        .background(Theme.paper.opacity(0.68), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                    }
                    if relation.atWar {
                        if typeSize >= .xxLarge {
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 6) {
                                quickDipBtn("立即议和", color: Theme.jade) { onAction("peace") }
                                quickDipBtn("查看战局", color: Theme.seal) { openWars() }
                                quickDipBtn("本国纪事", color: Theme.ink2) { openChronicle() }
                            }
                        } else {
                            HStack(spacing: 7) {
                                quickDipBtn("立即议和", color: Theme.jade) { onAction("peace") }
                                quickDipBtn("查看战局", color: Theme.seal) { openWars() }
                                quickDipBtn("本国纪事", color: Theme.ink2) { openChronicle() }
                            }
                        }
                    } else {
                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: typeSize >= .xxLarge ? 2 : 4),
                            spacing: 6
                        ) {
                            quickDipBtn("通商", color: Theme.jade) { onAction("trade") }
                            quickDipBtn("共防", color: Theme.jade) { onAction("defense") }
                            quickDipBtn("结盟", color: Theme.jade) { onAction("alliance") }
                            quickDipBtn("联姻", color: warmGold) { onAction("marriage") }
                            quickDipBtn("赠金", color: warmGold) { onAction("gift") }
                            quickDipBtn("通牒", color: Theme.seal) { onAction("ultimatum") }
                            quickDipBtn("资敌", color: Theme.ink2) { onAction("covert") }
                            quickDipBtn("宣战", color: Theme.seal, filled: true) { onAction("war") }
                        }
                    }
                }
                .padding(.leading, typeSize >= .xxLarge ? 8 : 18)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
    }

    private func quickDipBtn(_ title: String, color: Color, filled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Theme.label)
                .foregroundStyle(busy ? Theme.ink2 : filled ? Theme.onSemanticFill : color)
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity).frame(height: 34)
                .background(busy ? Theme.wash : filled ? color : color.opacity(0.09), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(busy ? Theme.hairline : filled ? Color.clear : color.opacity(0.34), lineWidth: 0.8))
                .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle()).disabled(busy)
    }
}

/// 列表行末的快捷直达徽标（战 / 都 / 国）：以纯 AI 无圆框手绘微标取代单字方框印章，点按直达。
struct LinkSeal: View {
    let mark: String
    var color: Color = Theme.seal
    let action: () -> Void
    private var emblem: UIImage? {
        switch mark {
        case "战": return BundleArt.heraldWar
        case "都": return BundleArt.compassRose
        default: return BundleArt.heraldEdict
        }
    }
    private var fallback: InkGlyph {
        switch mark {
        case "战": return .war
        case "都": return .locate
        default: return .crown
        }
    }
    private var accessibilityTitle: String {
        switch mark {
        case "战": return "查看战局"
        case "都": return "定位国都"
        default: return "查看国家详情"
        }
    }
    var body: some View {
        Button {
            GameFeel.shared.tap()
            action()
        } label: {
            ArtEmblem(image: emblem, size: 20, fallback: fallback)
                .frame(width: 28, height: 28)
                .background(color.opacity(0.09), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(color.opacity(0.26), lineWidth: 0.7))
                .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(accessibilityTitle)
    }
}
