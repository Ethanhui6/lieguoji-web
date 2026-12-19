import SwiftUI
import CoreText
import UniformTypeIdentifiers
import LieguojiCore

/// 州郡详情（重置版）：顶部置顶所属国家主权大卡（一点直达国家详情）、四格核心数值与三页签清爽分区。
struct ProvinceSheet: View {
    /// Optional only for the in-app screenshot tour. It never creates combatants.
    @MainActor static var tourBattle: Bool?
    @ObservedObject var model: GameModel
    let province: Int
    let openNearbySeat: (Int) -> Void
    var openNation: (Int) -> Void = { _ in }
    var openArmy: (Int) -> Void = { _ in }
    var openFleet: (String) -> Void = { _ in }
    var lower: () -> Void = {}
    var battleDetent: (Int, PresentationDetent?) -> PresentationDetent? = { _, _ in nil }
    var battleFocus: ProvinceBattleFocus? = nil
    @State private var battleVisit: BattleMapVisit?

    private enum Tab: String, CaseIterable {
        case overview = "概览"
        case military = "地利战况"
        case admin = "政区编辑"
    }

    @State private var tab: Tab = .overview
    @State private var granting = false
    @State private var grantTarget = -1
    @State private var transferringOcc = false
    @State private var transferOccTarget = -1
    private struct Header {
        let report: ProvinceAnnexRead<ProvinceInfo>?
        let region: RegionInfo?
    }
    @State private var header: ProvinceAnnexRead<Header>?
    @State private var pickingGood = false
    @State private var pickingCulture = false
    @State private var regionActions = false
    private enum RenameTarget: String, Identifiable {
        case province = "州郡"
        case region = "区域"
        var id: String { rawValue }
    }
    @State private var renameTarget: RenameTarget?
    @State private var nameDraft = ""
    @State private var nameFailure: String?
    @State private var nameRequest: UUID?
    @State private var flash: String?
    @State private var pressMenu: PressMenu?
    @State private var decreeRequest: UUID?
    private enum Decree {
        case found(war: Bool)
        case holy
        case grant(to: Int)
        case transferOccupation(to: Int)
    }

    private struct SovereignInfo {
        let nation: Int
        let name: String
        let color: Color
        let polity: String?
        let culture: String?
        let capitalCity: Int?
        let alive: Bool
    }
    @State private var showingBreakdown = false
    @State private var refreshNonce = 0
    @State private var infraBusyEpoch: Int? = nil
    @State private var policyBusyEpoch: Int? = nil
    @State private var editingLivelihood = false
    @State private var editPopulation = 0.0
    @State private var editGrain = 0.0
    @State private var editingDefense = false
    @State private var editDefenseLevel = 1
    @State private var pickingRename = false
    @State private var pickingCapitalRole = false
    private typealias AnnexRows = [(nation: Int, nukes: Int)]
    @State private var annexReport: ProvinceAnnexRead<AnnexRows>?
    @State private var confirmingNuke = false
    @Environment(\.drawerSettled) private var drawerSettled
    private var bodyReady: Bool { drawerSettled || tab != .overview || battleFocus != nil }
    @State private var battleReading = PanelReading<ProvinceReadingKey, ProvinceBattleSnapshot>()
    @Environment(\.dynamicTypeSize) private var typeSize

    private var isInfraBusy: Bool { infraBusyEpoch == model.worldEpoch }
    private var isPolicyBusy: Bool { policyBusyEpoch == model.worldEpoch }

    private var reportKey: ProvinceAnnexReadKey? {
        guard let map = model.map, map.meta.provinces.indices.contains(province) else { return nil }
        let owner = (model.state?.owners).flatMap { $0.indices.contains(province) ? $0[province] : nil }
            ?? map.meta.provinces[province].nation
        return ProvinceAnnexReadKey(world: model.worldID, epoch: model.worldEpoch,
                                    revision: model.controller.worldRevision, province: province,
                                    owner: owner, publishedDay: model.panelReadDay, refresh: refreshNonce,
                                    editRevision: model.panelEditRevision)
    }

    private var info: ProvinceInfo? { header?.value.report?.header(for: reportKey) }
    private var region: RegionInfo? { header?.header(for: reportKey)?.region }
    private var reportNotice: String? {
        ProvinceAnnexReadKey.notice(reportDay: info?.reportDay, currentDay: model.state?.day)
    }

    private var annexKey: ProvinceAnnexReadKey? {
        guard let year = model.state?.displayYear else { return nil }
        return reportKey?.annex(ready: header?.key, visible: bodyReady && tab != .military,
                                era: model.controller.activeHistoricalEra, year: year)
    }

    private var nukeAttackers: AnnexRows { annexReport?.result(for: annexKey) ?? [] }

    private func report(_ e: String?, _ ok: String) {
        flash = e ?? ok
        GameFeel.shared.notify(e == nil ? .success : .error)
    }

    private func cleanText(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    private func liveNationName(_ index: Int, map: WorldMap) -> String? {
        if let live = model.state?.nations, live.indices.contains(index),
           let name = cleanText(live[index].name) {
            return name
        }
        guard map.meta.nations.indices.contains(index) else { return nil }
        return cleanText(map.meta.nations[index].name)
    }

    private func liveNationColor(_ index: Int, map: WorldMap) -> Color? {
        if let live = model.state?.nations, live.indices.contains(index),
           let css = cleanText(live[index].color) {
            return Names.color(css)
        }
        guard map.meta.nations.indices.contains(index),
              let fallback = cleanText(map.meta.nations[index].color) else { return nil }
        return Names.color(fallback)
    }

    private func resolveSovereign(_ owner: Int, map: WorldMap) -> SovereignInfo? {
        guard owner >= 0 else { return nil }
        let live = (model.state?.nations.indices.contains(owner) == true) ? model.state?.nations[owner] : nil
        let opening = map.meta.nations.indices.contains(owner) ? map.meta.nations[owner] : nil
        guard live != nil || opening != nil else { return nil }
        let name = liveNationName(owner, map: map) ?? "国名待定"
        return SovereignInfo(
            nation: owner,
            name: name,
            color: liveNationColor(owner, map: map) ?? Theme.ink2,
            polity: cleanText(live?.polity) ?? cleanText(opening?.polity),
            culture: cleanText(live?.culture) ?? cleanText(opening?.culture),
            capitalCity: live?.capital ?? opening?.capital,
            alive: live?.alive ?? true
        )
    }

    private func grantCandidates(in state: GameState, map: WorldMap, owner: Int) -> [Int] {
        state.nations.indices.filter { idx in
            state.nations[idx].alive && idx != owner && MilitaryOverview.resolvedNationName(idx, state: state, map: map) != nil
        }
    }

    private func transferOccupationCandidates(in state: GameState, map: WorldMap, owner: Int) -> [Int] {
        let enemies: Set<Int> = (owner >= 0 && state.nations.indices.contains(owner))
            ? Set(state.nations[owner].enemies)
            : []
        return state.nations.indices.filter { idx in
            state.nations[idx].alive
                && idx != owner
                && !enemies.contains(idx)
                && MilitaryOverview.resolvedNationName(idx, state: state, map: map) != nil
        }
    }

    private func startRename(_ target: RenameTarget, current: String) {
        guard nameRequest == nil else { return }
        nameFailure = nil
        nameDraft = current
        renameTarget = target
    }

    private func submitName(_ target: RenameTarget, random: Bool = false) {
        let title = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard nameRequest == nil, random || (1...10).contains(title.count) else { return }
        let request = UUID(), world = model.worldID, epoch = model.worldEpoch
        nameRequest = request
        nameFailure = nil
        Task { @MainActor in
            @MainActor func active() -> Bool {
                nameRequest == request && model.worldID == world && model.worldEpoch == epoch
            }
            guard active() else { return }
            let error: String?
            if target == .region {
                error = await model.renameRegion(province, title)
            } else {
                let command = random ? "randomProvinceName" : "renameProvince"
                error = await model.edit(command, ["province": province, "name": title])
                if active(), error == nil { await model.refreshPlaceNames() }
            }
            guard active() else { return }
            nameRequest = nil
            if let error {
                if random { report(error, "") }
                else {
                    nameFailure = error.isEmpty ? "未能更名，请重试。" : error
                    GameFeel.shared.notify(.error)
                }
                return
            }
            renameTarget = nil
            report(nil, random ? "地名已焕新" : "\(target.rawValue)已更名为\(title)")
            await reloadNow()
        }
    }

    private func nameEditor(_ target: RenameTarget, provinceName: String) -> some View {
        let title = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let current = target == .region ? region?.name : provinceName
        let saving = nameRequest != nil
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SheetHeader(title: "\(target.rawValue)更名", subtitle: current.map { "现名 " + $0 }, seal: "改")
                VStack(alignment: .leading, spacing: 10) {
                    TextField("输入\(target.rawValue)名", text: $nameDraft).paperField()
                        .disabled(saving)
                        .onChange(of: nameDraft) { _, _ in nameFailure = nil }
                    Text("1 至 10 个字 · 已输入 \(title.count) 个字").font(Theme.caption)
                        .foregroundStyle(title.count > 10 ? Theme.seal : Theme.ink2)
                    if target == .province {
                        Text("同名城池会一同更名，原本不同名的城池保留原名。")
                            .font(Theme.caption).foregroundStyle(Theme.ink2)
                    }
                    if let nameFailure {
                        Text(nameFailure).font(Theme.body).foregroundStyle(Theme.seal)
                    }
                    SealButton(title: saving ? "正在更名" : "颁行",
                               disabled: saving || !(1...10).contains(title.count)) {
                        submitName(target)
                    }
                    Button { renameTarget = nil } label: {
                        Text("取消").font(Theme.body).foregroundStyle(Theme.ink2)
                            .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                            .contentShape(Rectangle())
                    }.buttonStyle(.giltRow).disabled(saving)
                }.padding(.horizontal, Theme.Layout.pageInset)
            }
            .padding(.bottom, 16)
        }
        .interactiveDismissDisabled(saving)
        .presentationDetents([.medium, .fraction(0.89)])
        .presentationBackground { MemorialPaper() }
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(Theme.Control.cornerSheet)
    }

    private func enact(_ decree: Decree) {
        guard decreeRequest == nil else { return }
        let request = UUID(), world = model.worldID, epoch = model.worldEpoch, targetProvince = province
        decreeRequest = request
        Task { @MainActor in
            @MainActor func active() -> Bool {
                decreeRequest == request
                    && model.worldID == world
                    && model.worldEpoch == epoch
                    && province == targetProvince
            }
            guard active() else { return }
            defer { if decreeRequest == request { decreeRequest = nil } }
            let error: String?, success: String
            switch decree {
            case let .found(war):
                error = await model.foundNation(targetProvince, war: war)
                success = war ? "已举兵" : "新国已立"
            case .holy:
                error = await model.setHolyProvince(targetProvince)
                success = "已定为圣地"
            case let .grant(nation):
                guard let state = model.state, let map = model.map,
                      state.owners.indices.contains(targetProvince),
                      grantCandidates(in: state, map: map, owner: state.owners[targetProvince]).contains(nation) else {
                    report("所选国家已变更，请重新选择。", "")
                    return
                }
                error = await model.grant(province: targetProvince, to: nation)
                success = "已划入所选国家"
            case let .transferOccupation(nation):
                guard let state = model.state, let map = model.map, state.owners.indices.contains(targetProvince) else {
                    report("当前状态已变更，请重试。", "")
                    return
                }
                let liveOwner = state.owners[targetProvince]
                guard let liveInfo = info, liveInfo.owner != liveInfo.controller,
                      liveInfo.controller == liveOwner,
                      transferOccupationCandidates(in: state, map: map, owner: liveOwner).contains(nation) else {
                    report("所选国家或占领状态已变更，请重新选择。", "")
                    return
                }
                error = await model.edit("transferOccupation", ["province": targetProvince, "to": nation])
                success = "已移交占领权"
            }
            guard active() else { return }
            report(error, success)
            if error == nil { await reloadNow() }
        }
    }

    private func showFoundingMenu(_ name: String, owner: Int) {
        guard decreeRequest == nil, pressMenu == nil else { return }
        let world = model.worldID, epoch = model.worldEpoch
        @MainActor func found(war: Bool) {
            guard world == model.worldID, epoch == model.worldEpoch else { return }
            if let state = model.state, state.owners.indices.contains(province), state.owners[province] != owner {
                report("此地归属已变，请重新选择。", "")
                return
            }
            enact(.found(war: war))
        }
        pressMenu = PressMenu(title: "在\(name)建立新国家", subtitle: "按本地文化生成国号、执政者与氏族", items: [
            PressMenuItem(title: "和平独立", symbol: "leaf") { found(war: false) },
            PressMenuItem(title: "举兵独立（与原主开战）", symbol: "flag.2.crossed", destructive: true) { found(war: true) },
        ])
    }

    private func reloadNow() async {
        // Each section owns its reads. An edit invalidates both, including an in-flight reply.
        refreshNonce &+= 1
    }

    private func visitBattle(_ world: UUID, _ epoch: Int) {
        guard battleVisit == nil else { return }
        battleVisit = BattleMapVisit(model: model, world: world, epoch: epoch, province: province, detent: battleDetent)
        if battleVisit == nil { flash = "当前无法定位战场，请稍后重试。" }
    }

    private func returnFromBattle(_ visit: BattleMapVisit) {
        guard battleVisit?.id == visit.id else { return }
        battleVisit = nil
        if !visit.restore(model, detent: battleDetent) { flash = "视图已变更，保留当前观察点。" }
    }

    private func revealArmy(_ army: GameState.Army, in world: UUID, epoch: Int) {
        // Stable ID only. A unit may have left since this row was drawn.
        guard world == model.worldID, epoch == model.worldEpoch else { return }
        guard !army.id.isEmpty, let live = model.resolveArmy(id: army.id, fallback: nil),
              live.army.nation == army.nation else {
            flash = "这支军团已离场，战况已更新"
            return
        }
        openArmy(live.index)
    }

    private func revealFleet(_ id: String, world: UUID, epoch: Int, port: GameState.Port) {
        guard world == model.worldID, epoch == model.worldEpoch else { return }
        guard let state = model.state, !id.isEmpty,
              let current = state.ports?.first(where: { ProvinceHarbours.key($0) == ProvinceHarbours.key(port) }),
              let live = current.traffic, live.day == state.day,
              live.berthed.contains(id) || live.queue.contains(id) || HarbourTrafficView.inbound(state, port: current).contains(id),
              model.resolveFleet(id: id, fallback: nil) != nil else {
            flash = "港务已变更，请查看最新名册"
            return
        }
        openFleet(id)
    }

    /// 核时代查询可向当前州郡实施核打击的敌国/有核大国（v16.0.0：古典/中世纪/火药/一战时代零 RPC 直接返回！）。
    private func refreshNuclearAttackers(for key: ProvinceAnnexReadKey) async {
        guard key.accepts(annexKey), annexReport?.key != key,
              let state = model.state, let map = model.map else { return }
        let owner = state.owners.indices.contains(province) ? state.owners[province] : -1
        let enemySet: Set<Int> = (owner >= 0 && state.nations.indices.contains(owner)) ? Set(state.nations[owner].enemies) : []
        let candidates = state.nations.indices
            .filter { idx in
                idx != owner && state.nations[idx].alive && idx < map.meta.nations.count
            }
            .sorted { a, b in
                let ea = enemySet.contains(a) ? 1 : 0
                let eb = enemySet.contains(b) ? 1 : 0
                if ea != eb { return ea > eb }
                let pa = state.nations[a].troops + state.nations[a].provinces * 600
                let pb = state.nations[b].troops + state.nations[b].provinces * 600
                return pa > pb
            }
            .prefix(6)

        var found: [(nation: Int, nukes: Int)] = []
        for cand in candidates {
            guard key.accepts(annexKey) else { return }
            let raw = await model.nuclearInfo(nation: cand)
            guard key.accepts(annexKey) else { return }
            guard let decoded = NuclearStrategicInfo.decode(from: raw) else { continue }
            if !decoded.nuclearUnlocked { break }
            if decoded.nukes > 0 {
                found.append((nation: cand, nukes: decoded.nukes))
                if found.count >= 4 { break }
            }
        }
        guard key.accepts(annexKey) else { return }
        annexReport = ProvinceAnnexRead(key: key, value: found)
    }

    private func loadHeader(_ key: ProvinceAnnexReadKey) async {
        guard key.accepts(reportKey), header?.key != key else { return }
        let next = await model.provinceInfo(province)
        guard key.accepts(reportKey) else { return }
        // Retain a dated report on a failed monthly refresh, never across an edit.
        var report = header?.header(for: key)?.report
        if let next, next.controller == key.owner {
            report = ProvinceAnnexRead(key: key, value: next)
        }
        var name = region
        if name == nil { name = await model.regionInfo(province) }
        guard key.accepts(reportKey) else { return }
        // Publish the heading and its completion together, including a missing report.
        header = ProvinceAnnexRead(key: key, value: Header(report: report, region: name))
    }

    private func battleBoard(_ state: GameState, reading: ProvinceBattleSnapshot,
                             map: WorldMap, request: ProvinceAnnexReadKey) -> some View {
        let report = info
        let visit: (() -> Void)? = battleVisit == nil ? { visitBattle(request.world, request.epoch) } : nil
        let refresh: (() -> Void)? = (report?.reportDay ?? state.day) < state.day ? {
            guard request.accepts(reportKey) else { return }
            refreshNonce &+= 1
        } : nil
        return BattleBoard(province: province, state: state, map: map,
                           openArmy: { revealArmy($0, in: request.world, epoch: request.epoch) },
                           reading: reading, locate: visit, showEmpty: tab == .military,
                           battleFocus: battleFocus, report: report?.activeBattle, refreshReport: refresh)
            .id("\(request.world)/\(request.epoch)/\(province)")
    }

    var body: some View {
        if let map = model.map, let request = reportKey {
            let p = map.meta.provinces[province]
            let owner = request.owner
            let sovereign = resolveSovereign(owner, map: map)
            let world = model.worldID
            let reading: ProvinceBattleSnapshot? = bodyReady ? model.state.map { state in
                let attacker = ProvinceSiegeReport(state: state, province: province, info: info)?.siege.attacker
                return battleReading.read(ProvinceReadingKey(world: world, province: province, state: state, siegeAttacker: attacker)) {
                    ProvinceBattleSnapshot(state: state, province: province, reportedAttacker: attacker)
                }
            } : nil
            let armies = reading?.local ?? []
            let siege = reading?.siege
            let port = model.state?.ports?.first(where: { $0.province == province })
            let holyOf = model.state?.holy?.first(where: { $0.province == province })
            let isCapital = sovereign?.capitalCity.map {
                map.meta.cities.indices.contains($0) && map.meta.cities[$0].province == province
            } ?? false

            let lex = LocalizationEngine.lexicon(culture: sovereign?.culture, polity: sovereign?.polity, style: nil)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    SheetHeader(
                        title: p.name,
                        subtitle: [Self.terrainLine(info, p.terrain, port: port != nil), region?.name, reportNotice].compactMap { $0 }.joined(separator: " · "),
                        color: sovereign?.color ?? (owner >= 0 ? liveNationColor(owner, map: map) : nil),
                        seal: lex.adminUnit
                    )

                    SeatLocatorRow(model: model, province: province, open: openNearbySeat)

                    // 1. 置顶主权国家大卡：第 0 帧即呈现，点击任意处直达「国家详情」
                    ViewBoundary { sovereignHeroCard(map: map, provinceName: p.name, owner: owner, sovereign: sovereign, info: info) }
                        .padding(.horizontal, Theme.Layout.pageInset)

                    // 2. 三页签清晰分层：概览与快捷 / 地利战况 / 政区编辑
                    ChipPicker(items: Tab.allCases.map { ($0, $0.rawValue) }, selection: $tab)
                        .padding(.horizontal, Theme.Layout.pageInset)

                    if header?.key == request, header?.value.report?.key != request {
                        Button { refreshNonce &+= 1 } label: {
                            Text("州报未更新，点按重试")
                                .font(Theme.body).foregroundStyle(Theme.tealInk)
                                .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.giltRow)
                        .padding(.horizontal, Theme.Layout.pageInset)
                    }

                    // 州名、主权与页签先显示。直达战场或主动切页无需等待抽屉入场。
                    if bodyReady {
                        if tab == .overview, port != nil, let state = model.state {
                            let epoch = model.worldEpoch
                            ProvinceHarbours(province: province, state: state, map: map) { id, harbour in
                                revealFleet(id, world: world, epoch: epoch, port: harbour)
                            }
                            .id("\(world)/\(epoch)/harbours/\(province)")
                        }
                        // B09.4 航次簿。交通快照缺席时仍保留经核实的旧泊位记录。
                        if tab == .overview, let state = model.state {
                            let berths = PassageLedger.portIDs(state, province: province)
                            if !berths.isEmpty {
                                PassageLedger(model: model, scope: .ports(berths), openArmy: openArmy, openFleet: openFleet)
                            }
                        }
                        if tab != .military, let info {
                            provinceKpiGrid(info: info, armiesCount: armies.count, siege: siege)
                                .padding(.horizontal, Theme.Layout.pageInset)
                        }

                        if let s = model.state, let reading {
                            battleBoard(s, reading: reading, map: map, request: request)
                                .id("province-battle")
                            if tab == .military || !reading.fronts.isEmpty || !reading.borderContacts.isEmpty {
                                ProvinceBattleRecords(reading: reading, records: info?.recentCampaigns ?? [],
                                                      model: model, world: world, epoch: model.worldEpoch,
                                                      openArmy: openArmy, locate: visitBattle, visiting: battleVisit != nil)
                                    .id("province-record")
                            }
                        }
                        // 地利战况先呈现攻守双方。人口和税率在同一页继续向下可查。
                        if tab == .military, let info {
                            provinceKpiGrid(info: info, armiesCount: armies.count, siege: siege)
                                .padding(.horizontal, Theme.Layout.pageInset)
                        }
                        if let port, port.blockaded == true, tab != .overview || port.traffic == nil {
                            Group2 {
                                HStack(spacing: 8) {
                                    InkIcon(glyph: .anchor, size: 16, weight: 1.85).foregroundStyle(Theme.seal)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(port.occupier == port.owner ? "海港遭封锁" : "港口与陆地分属两方")
                                            .font(Theme.body).foregroundStyle(Theme.goldDeep)
                                        Text(HarbourActivity(model.state).status(port) ?? "本地船运受阻，暂时无法从此港登船。")
                                            .font(Theme.caption).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer(minLength: 4)
                                }
                                .padding(.horizontal, 14).padding(.vertical, 10)
                            }
                            .padding(.horizontal, Theme.Layout.pageInset)
                        }
                        if let siege {
                            Group2 {
                                HStack(spacing: 8) {
                                    PhosphorIcon(glyph: .fire, size: 17, weight: .fill)
                                        .foregroundStyle(Theme.seal)
                                    Text("城防剩余").font(Theme.body).foregroundStyle(Theme.ink)
                                    Spacer()
                                    if owner >= 0 { NationChip(map: map, nation: owner, state: model.state) }
                                    let pct = Int((min(1.0, max(0.0, siege.progress)) * 100).rounded())
                                    Text("\(pct)%").font(Theme.label).foregroundStyle(Theme.seal).monospacedDigit()
                                }
                                .padding(.horizontal, 14).padding(.top, 11)
                                GiltRuledProgress(progress: min(1.0, max(0.0, siege.progress)), tint: Theme.seal)
                                    .padding(.horizontal, 14).padding(.top, 7).padding(.bottom, 12)
                            }
                            .padding(.horizontal, Theme.Layout.pageInset)
                        }

                        if tab == .military {
                            ViewBoundary { militarySection(map: map, owner: owner) }
                        } else {
                            // One lazy task shared by both consumers. Switching between
                            // them keeps an in-flight read; leaving the section cancels it.
                            let annex = annexKey
                            ViewBoundary {
                                if tab == .overview {
                                    overviewSection(map: map, p: p, owner: owner, sovereign: sovereign, lex: lex, armies: armies, world: world, port: port, holyOf: holyOf, isCapital: isCapital)
                                } else {
                                    adminSection(map: map, p: p, owner: owner, sovereign: sovereign, port: port, isCapital: isCapital, holyOf: holyOf)
                                }
                            }
                            .task(id: annex) {
                                if let annex { await refreshNuclearAttackers(for: annex) }
                            }
                        }
                    }
                }
                .padding(.bottom, 36)
            }
            .scrollContentBackground(.hidden)
            .safeAreaInset(edge: .top, spacing: 0) {
                if let visit = battleVisit {
                    Button { returnFromBattle(visit) } label: {
                        HStack(spacing: 8) {
                            InkIcon(glyph: .locate, size: 17)
                            Text("返回原观察点").font(Theme.body)
                            Spacer(minLength: 0)
                            Text("当前地图").font(Theme.label).foregroundStyle(Theme.ink2)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(Theme.tealInk).padding(.horizontal, Theme.Layout.pageInset)
                        .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltRow)
                    .accessibilityIdentifier("battle.returnToView")
                }
            }
            .modifier(ProvinceBattleTour(enabled: ShotTour.on && (Self.tourBattle != nil || ShotTour.inspectingPlace),
                                         ledgerKey: "place-\(world)-\(province)",
                                         ready: bodyReady, reportDay: info?.reportDay))
            .ignoresSafeArea(.container, edges: .bottom)
            .pressMenuHost($pressMenu)
            .paperToast($flash)
            .sheet(isPresented: $showingBreakdown) {
                ProvinceBreakdownSheet(model: model, province: province, provinceName: p.name)
                    .presentationDetents([.medium, .fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden).font(Theme.section)
            }
            .onAppear {
                if battleFocus != nil || (ShotTour.on && Self.tourBattle != nil) { tab = .military }
            }
            .task(id: bodyReady && model.state != nil ? request : nil) {
                guard bodyReady, model.state != nil else { return }
                await loadHeader(request)
            }
            .onChange(of: annexKey) { _, _ in confirmingNuke = false }
            .gameChoiceDialog(
                isPresented: $pickingGood,
                title: "更改本\(lex.adminUnit)特产",
                seal: "货",
                actions: {
                    var list: [GameDialogAction] = Trade.goods.enumerated().map { i, n in
                        .normal(n) {
                            Task { report(await model.setSpecialty(province, i), "特产改为" + n); await reloadNow() }
                        }
                    }
                    list.append(.normal("恢复本地特产") {
                        Task { report(await model.setSpecialty(province, nil), "已恢复本地特产"); await reloadNow() }
                    })
                    return list
                }
            )
            .gameChoiceDialog(
                isPresented: $pickingCulture,
                title: "更改本地文化",
                seal: "文",
                actions: {
                    Names.culture.keys.sorted().map { k in
                        .normal(Names.culture[k] ?? k) {
                            Task { report(await model.setCityCulture(province, k), "本地文化已更改"); await reloadNow() }
                        }
                    }
                }
            )
            .gameChoiceDialog(
                isPresented: $pickingRename,
                title: "州郡改名",
                seal: "名",
                actions: {
                    var list: [GameDialogAction] = [
                        .normal("手动修改州郡名") { startRename(.province, current: p.name) },
                        .normal("按本地文化随机新地名") { submitName(.province, random: true) },
                    ]
                    if let g = region {
                        list.append(.normal("修改所属区域名（\(g.name)）") { startRename(.region, current: g.name) })
                    }
                    return list
                }
            )
            .gameChoiceDialog(
                isPresented: $pickingCapitalRole,
                title: "都城与州治调整",
                seal: "都",
                actions: {
                    var list: [GameDialogAction] = []
                    if owner >= 0 && !isCapital && map.meta.cities.contains(where: { $0.province == province }) {
                        list.append(.primary("迁都至\(p.name)") {
                            Task { report(await model.setCapital(owner, province: province), "已迁都\(p.name)"); await reloadNow() }
                        })
                    }
                    if let g = region, g.center != province {
                        list.append(.normal("设为「\(g.name)」区域中心") {
                            Task { report(await model.setRegionCenter(province), "已设为区域中心"); await reloadNow() }
                        })
                    }
                    return list
                }
            )
            .gameChoiceDialog(
                isPresented: $confirmingNuke,
                title: "实施战略核打击",
                message: "将消耗发起国 1 枚战略核弹打击「\(p.name)」，重创守军与城防、遗留核辐射并推升世界紧张度。",
                seal: "核",
                actions: {
                    let dialogKey = annexKey
                    return nukeAttackers.map { item in
                        let attackerName = map.meta.nations.indices.contains(item.nation) ? map.meta.nations[item.nation].name : "有核国家"
                        return .destructive("由\(attackerName)向\(p.name)核打击（余 \(item.nukes) 枚）") {
                            Task {
                                guard let dialogKey, dialogKey.accepts(annexKey) else { return }
                                let err = await model.nuclearStrike(attacker: item.nation, province: province)
                                report(err, "战略核打击已命中「\(p.name)」！")
                                await reloadNow()
                            }
                        }
                    }
                }
            )
            .sheet(item: $renameTarget) { target in
                nameEditor(target, provinceName: p.name)
            }
            .onChange(of: "\(world)-\(model.worldEpoch)-\(province)") { _, _ in
                battleVisit = nil
                nameRequest = nil
                decreeRequest = nil
                pressMenu = nil
                granting = false
                grantTarget = -1
                transferringOcc = false
                transferOccTarget = -1
                renameTarget = nil
                nameDraft = ""
                nameFailure = nil
                pickingRename = false
                regionActions = false
                flash = nil
            }
            .sheet(isPresented: $editingDefense) {
                VStack(alignment: .leading, spacing: 14) {
                    SheetHeader(title: "城防修缮", subtitle: "\(p.name) · 调节城防等级或修筑要塞", seal: "城")
                    Group2 {
                        VStack(spacing: 12) {
                            PaperStepper(title: "城防等级", value: $editDefenseLevel, range: 1...10, unit: "级")
                            Divider2()
                            HStack(spacing: 8) {
                                EditorialTactileButton(title: "锁定该级", icon: .fortress, accent: true, solid: true, fullWidth: true) {
                                    let lv = editDefenseLevel
                                    editingDefense = false
                                    Task { report(await model.edit("setProvinceDefense", ["province": province, "level": lv]), "城防已修缮为 \(lv) 级"); await reloadNow() }
                                }
                                EditorialTactileButton(title: "恢复自动", icon: .refresh, fullWidth: true) {
                                    editingDefense = false
                                    Task { report(await model.edit("setProvinceDefense", ["province": province, "level": NSNull()]), "城防已恢复自动"); await reloadNow() }
                                }
                            }
                            HStack(spacing: 8) {
                                EditorialTactileButton(title: "修筑要塞", icon: .fortress, fullWidth: true) {
                                    editingDefense = false
                                    Task { report(await model.editProvince(province, population: nil, fortress: true), "要塞已筑成"); await reloadNow() }
                                }
                                EditorialTactileButton(title: "拆除要塞", icon: .trash, accent: true, fullWidth: true) {
                                    editingDefense = false
                                    Task { report(await model.editProvince(province, population: nil, fortress: false), "要塞已拆除"); await reloadNow() }
                                }
                            }
                        }
                        .padding(14)
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
                .padding(.bottom, 18)
                .presentationDetents([.height(370)]).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden).presentationCornerRadius(Theme.Control.cornerSheet)
            }
            .sheet(isPresented: $editingLivelihood) {
                VStack(alignment: .leading, spacing: 14) {
                    SheetHeader(title: "补给与民生调整", subtitle: "\(p.name) · 调整州郡人口与仓廪存粮", seal: "民")
                    Group2 {
                        VStack(spacing: 12) {
                            PaperSlider(title: "人口", value: $editPopulation, range: 10_000...20_000_000, step: 10_000) { Names.wan(Int($0)) }
                            Divider2()
                            PaperSlider(title: "存粮", value: $editGrain, range: 0...20_000_000, step: 10_000) { Names.wan(Int($0)) }
                        }
                        .padding(14)
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                    SealButton(title: "颁行调整") {
                        let nextPop = editPopulation, nextGrain = editGrain
                        editingLivelihood = false
                        Task {
                            let e1 = await model.editProvince(province, population: nextPop, fortress: nil)
                            let e2 = e1 == nil ? await model.setProvinceGrain(province, grain: nextGrain) : e1
                            report(e2, "民生与存粮已更新")
                            await reloadNow()
                        }
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
                .padding(.bottom, 18)
                .presentationDetents([.height(340)]).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden).presentationCornerRadius(Theme.Control.cornerSheet)
            }
            .sheet(isPresented: $granting) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        SheetHeader(title: "划入他国", subtitle: "\(p.name)划入所选国家，法理与实控同时转移", seal: "绘")
                        if let state = model.state {
                            let candidates = grantCandidates(in: state, map: map, owner: owner)
                            let validTarget = candidates.contains(grantTarget)
                            Group2 {
                                liveNationGrid(map: map, state: state, nations: candidates, selection: $grantTarget)
                                Divider2()
                                Button {
                                    guard validTarget, decreeRequest == nil else { return }
                                    let target = grantTarget
                                    granting = false
                                    enact(.grant(to: target))
                                } label: {
                                    HStack(spacing: 6) {
                                        InkIcon(glyph: .brush, size: 15, weight: 1.8)
                                        Text("确认划入")
                                    }
                                    .font(Theme.section)
                                    .frame(maxWidth: .infinity).padding(.vertical, 13)
                                    .foregroundStyle(!validTarget || decreeRequest != nil ? Theme.ink2 : Theme.seal)
                                }
                                .buttonStyle(.giltPrimary).disabled(!validTarget || decreeRequest != nil)
                            }
                            .padding(.horizontal, Theme.Layout.pageInset)
                        }
                    }
                    .padding(.bottom, 24)
                }
                .presentationDetents([.medium]).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden).presentationCornerRadius(Theme.Control.cornerSheet).font(Theme.section)
            }
            .sheet(isPresented: $transferringOcc) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        SheetHeader(title: "移交占领权", subtitle: "仅移交\(p.name)战时实控权，法理归属保留至和约裁定", seal: "交")
                        if let state = model.state {
                            let candidates = transferOccupationCandidates(in: state, map: map, owner: owner)
                            let validTarget = candidates.contains(transferOccTarget)
                            Group2 {
                                liveNationGrid(map: map, state: state, nations: candidates, selection: $transferOccTarget)
                                Divider2()
                                Button {
                                    guard validTarget, decreeRequest == nil else { return }
                                    let t = transferOccTarget
                                    transferringOcc = false
                                    enact(.transferOccupation(to: t))
                                } label: {
                                    HStack(spacing: 6) {
                                        InkIcon(glyph: .brush, size: 15, weight: 1.8)
                                        Text("确认移交占领权")
                                    }
                                    .font(Theme.section)
                                    .frame(maxWidth: .infinity).padding(.vertical, 13)
                                    .foregroundStyle(!validTarget || decreeRequest != nil ? Theme.ink2 : Theme.seal)
                                }
                                .buttonStyle(.giltPrimary).disabled(!validTarget || decreeRequest != nil)
                            }
                            .padding(.horizontal, Theme.Layout.pageInset)
                        }
                    }
                    .padding(.bottom, 24)
                }
                .presentationDetents([.medium]).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden).presentationCornerRadius(Theme.Control.cornerSheet).font(Theme.section)
            }
        }
    }

    // MARK: - 2×2 宋版宣纸核心 KPI 宫格

    @ViewBuilder
    private func provinceKpiGrid(info: ProvinceInfo, armiesCount: Int, siege: GameState.Siege?) -> some View {
        let popFrac = info.capacity > 0 ? min(1, Double(info.population) / Double(info.capacity)) : nil
        let defLv = Int((info.defense ?? 1).rounded())
        let taxMul = (info.income ?? 1.0) * (info.terrainTax ?? 1.0)
        let taxPct = Int((taxMul * 100).rounded())
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9),
                                 count: typeSize >= .xxLarge ? 1 : 2), spacing: 9) {
            kpiCard(
                icon: .person,
                label: "人口",
                value: Names.wan(info.population),
                sub: "上限 \(Names.wan(info.capacity))",
                fraction: popFrac,
                warn: false
            ) {
                GameFeel.shared.scrollOpen(); showingBreakdown = true
            }
            let grainDays = info.population > 0 ? Int((info.grain / Double(max(1, info.population))).rounded()) : 0
            let grainHeadline = info.population > 0 ? (grainDays >= 999 ? "999+天" : "\(grainDays)天") : Names.wan(Int(info.grain))
            kpiCard(
                icon: .goods,
                label: "余粮",
                value: grainHeadline,
                sub: "仓\(Names.wan(Int(info.grain))) · 补\(Int(info.supply.rounded()))",
                fraction: info.population > 0 ? min(1, Double(grainDays) / 120.0) : nil,
                warn: info.population > 0 ? grainDays < 15 : info.grain < 100
            ) {
                GameFeel.shared.scrollOpen(); showingBreakdown = true
            }
            let garrisonSub: String = {
                if let s = siege {
                    let pct = Int((min(1, max(0, s.progress)) * 100).rounded())
                    return "余 \(pct)%"
                }
                if let cd = info.consolidationDays, cd > 0 {
                    return "巩固 \(cd) 天"
                }
                if let g = info.garrison, let gMax = info.garrisonMax, gMax > 0 {
                    return "守军 \(g)/\(gMax)"
                }
                return armiesCount > 0 ? "境内 \(armiesCount) 军" : "未见野战军"
            }()
            kpiCard(
                icon: .fortress,
                label: "城防",
                value: "\(defLv) 级",
                sub: garrisonSub,
                fraction: min(1, Double(defLv) / 10.0),
                warn: siege != nil
            ) {
                GameFeel.shared.scrollOpen(); showingBreakdown = true
            }
            kpiCard(
                icon: .economy,
                label: "税赋",
                value: "\(taxPct)%",
                sub: info.specialty.map { "特产 · \($0)" } ?? "常产赋税",
                fraction: min(1.0, max(0.08, Double(taxPct) / 150.0)),
                warn: taxPct < 85
            ) {
                if info.specialty != nil {
                    GameFeel.shared.tap(); pickingGood = true
                } else {
                    GameFeel.shared.scrollOpen(); showingBreakdown = true
                }
            }
        }
    }

    private func kpiCard(icon: InkGlyph, label: String, value: String, sub: String, fraction: Double?, warn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    InkIcon(glyph: icon, size: 13.5, weight: 1.7)
                        .foregroundStyle(warn ? Theme.seal : Theme.ink2)
                        .frame(width: 16, height: 16)
                    Text(label)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2)
                    Spacer(minLength: 0)
                }
                EditorialValueText(value, size: 19, color: Theme.ink)
                    .contentTransition(.numericText())
                Text(sub)
                    .font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit()
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                if let fraction {
                    GiltRuledProgress(progress: fraction, tint: warn ? Theme.seal : Theme.goldDeep)
                } else {
                    Rectangle().fill(Color.clear).frame(height: 4)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: 92)
            .background(GiltTokens.Palette.surfaceRaised, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
            .overlay {
                let shape = RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                if warn {
                    shape.strokeBorder(Theme.seal.opacity(0.45), lineWidth: 0.85)
                } else {
                    shape.strokeBorder(GiltTokens.Palette.cardTopRim, lineWidth: 0.85)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
        }
        .buttonStyle(.giltStandard)
    }

    @ViewBuilder
    private func liveNationGrid(map: WorldMap, state: GameState, nations: [Int], selection: Binding<Int>) -> some View {
        if nations.isEmpty {
            Text("当前无可选择的存世国家")
                .font(Theme.body)
                .foregroundStyle(Theme.ink2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
        } else {
            let columns = Array(
                repeating: GridItem(.flexible(), spacing: 8),
                count: typeSize >= .xxLarge ? 1 : 2
            )
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(nations, id: \.self) { idx in
                    let on = selection.wrappedValue == idx
                    let title = MilitaryOverview.resolvedNationName(idx, state: state, map: map) ?? "未明"
                    let tint = MilitaryOverview.resolvedNationColor(idx, state: state, map: map)
                    Button {
                        GameFeel.shared.tap()
                        selection.wrappedValue = idx
                    } label: {
                        HStack(spacing: 7) {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(tint)
                                .frame(width: 6, height: 18)
                                .accessibilityHidden(true)
                            Text(title)
                                .font(Theme.body)
                                .foregroundStyle(on ? Theme.tealInk : Theme.ink)
                                .lineLimit(typeSize >= .xxLarge ? 2 : 1)
                                .minimumScaleFactor(0.8)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            if on {
                                PhosphorIcon(glyph: .check, size: 13, weight: .fill)
                                    .foregroundStyle(Theme.tealInk)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                        .background(
                            on ? Theme.mark : Theme.folioSurface,
                            in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                                .stroke(on ? Theme.goldRim : Theme.hairline, lineWidth: on ? 0.95 : 0.75)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltRow)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(14)
        }
    }

    // MARK: - 置顶所属国家主权大卡

    @ViewBuilder
    private func sovereignHeroCard(map: WorldMap, provinceName: String, owner: Int, sovereign: SovereignInfo?, info: ProvinceInfo?) -> some View {
        if let sovereign {
            let metaParts = [
                sovereign.polity.map { Names.polity[$0] ?? $0 },
                sovereign.culture.map { Names.culture[$0] ?? $0 }
            ].compactMap { $0 }.filter { !$0.isEmpty }
            let baseMeta = metaParts.isEmpty ? (sovereign.alive ? "当前存世政权" : "已亡政权") : metaParts.joined(separator: " · ")
            Button { [world = model.worldID, epoch = model.worldEpoch] in
                guard model.worldID == world, model.worldEpoch == epoch else { return }
                GameFeel.shared.tap()
                openNation(sovereign.nation)
            } label: {
                GiltOutlinedCard(padding: 13) {
                    HStack(spacing: 12) {
                        Rectangle()
                            .fill(sovereign.color)
                            .frame(width: 3, height: 38)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 7) {
                                Text(sovereign.name).font(Theme.serif(18.5)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.75)
                                if !sovereign.alive {
                                    PaperTag(text: "已亡", color: Theme.ink2, size: 10.5)
                                }
                                if let info, info.core == true {
                                    Text("核心")
                                        .font(Theme.sans(10.8))
                                        .foregroundStyle(Theme.ink2)
                                        .giltMarkHighlight()
                                }
                            }
                            let legalNote: String = {
                                if let info, info.owner != info.controller, let legalName = liveNationName(info.owner, map: map) {
                                    return " · 法理属\(legalName)"
                                }
                                return ""
                            }()
                            Text("\(baseMeta)\(legalNote)")
                                .font(Theme.caption).foregroundStyle(Theme.ink2)
                                .lineLimit(typeSize >= .xxLarge ? 3 : 2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 6)
                        HStack(spacing: 3) {
                            Text("国家详情")
                                .font(Theme.sans(12.8))
                                .foregroundStyle(Theme.tealInk)
                            PhosphorIcon(glyph: .chevronRight, size: 11, weight: .light)
                                .foregroundStyle(Theme.teal)
                        }
                        .fixedSize()
                    }
                    .contentShape(Rectangle())
                }
            }
            .buttonStyle(.giltStandard)
            if sovereign.alive, let info, info.owner != info.controller {
                HStack(spacing: 8) {
                    Text("战时占领")
                        .font(Theme.sans(11))
                        .foregroundStyle(Theme.goldDeep)
                        .giltMarkHighlight()
                    Spacer(minLength: 4)
                    EditorialTactileButton(title: "移交占领权", icon: .crown, compact: true) {
                        let eligible = model.state.map { transferOccupationCandidates(in: $0, map: map, owner: owner) } ?? []
                        transferOccTarget = eligible.contains(info.owner) ? info.owner : -1
                        transferringOcc = true
                    }
                    .disabled(decreeRequest != nil)
                }
                .padding(.top, 2)
            }
        } else {
            GiltOutlinedCard(padding: 13) {
                HStack(spacing: 12) {
                    FrontispieceShieldEmblem(width: 24, height: 33, mini: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(owner < 0 ? "无主之地" : (liveNationName(owner, map: map) ?? "所属政权")).font(Theme.serif(16)).foregroundStyle(Theme.ink)
                        Text(owner < 0 ? "立国前须先将此地划入一国" : "可选择和平独立或举兵独立").font(Theme.caption).foregroundStyle(Theme.ink2)
                    }
                    Spacer()
                    Button {
                        GameFeel.shared.tap()
                        if owner < 0 {
                            grantTarget = -1
                            granting = true
                        } else {
                            showFoundingMenu(provinceName, owner: owner)
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text(owner < 0 ? "选择国家" : "在此立国").font(Theme.sans(13)).foregroundStyle(Theme.tealInk)
                            PhosphorIcon(glyph: .chevronRight, size: 11, weight: .light).foregroundStyle(Theme.teal)
                        }
                    }
                    .buttonStyle(.giltStandard)
                    .disabled(decreeRequest != nil)
                }
            }
        }
    }

    // MARK: - 概览与驻军

    @ViewBuilder
    private func overviewSection(map: WorldMap, p: WorldMeta.Province, owner: Int, sovereign: SovereignInfo?, lex: LocalizationEngine.Lexicon, armies: [GameState.Army], world: UUID, port: GameState.Port?, holyOf: GameState.Holy?, isCapital: Bool) -> some View {
        // 一屏直达的 4 项触感快捷按钮
        if sovereign?.alive == true {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(spacing: 8) {
                        overviewQuickTiles(p: p, owner: owner, holyOf: holyOf, fixedText: false)
                    }
                } else if typeSize >= .xxLarge {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        overviewQuickTiles(p: p, owner: owner, holyOf: holyOf, fixedText: false)
                    }
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            overviewQuickTiles(p: p, owner: owner, holyOf: holyOf, fixedText: true)
                        }
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            overviewQuickTiles(p: p, owner: owner, holyOf: holyOf, fixedText: false)
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }


        PlaceLedgerCard(model:model, world:world, province:province, name:p.name, owner:owner >= 0 ? liveNationName(owner, map: map) : nil,
                        landmark:info?.landmark?.title, religion:holyOf?.religion, visiting:battleVisit != nil) {
            visitBattle(world, model.worldEpoch)
        }
        .id("place-\(world)-\(province)")
        .padding(.horizontal, Theme.Layout.pageInset)

        let provinceCity = model.cityByProvCache[province] ?? map.meta.cities.first(where: { $0.province == province })
        let gazetteerCoords = ProvinceGazetteerCoordinates.resolve(map: map, province: p, city: provinceCity)
        let currentYear = model.state?.displayYear
        let legalOwnerName: String? = (info?.owner).flatMap { legalIdx in
            (legalIdx != owner && legalIdx >= 0) ? liveNationName(legalIdx, map: map) : nil
        }
        ProvinceGazetteerView(
            worldID: world,
            worldEpoch: model.worldEpoch,
            province: province,
            provinceName: p.name,
            year: currentYear,
            controllerName: owner >= 0 ? liveNationName(owner, map: map) : nil,
            legalOwnerName: legalOwnerName,
            isCapital: isCapital,
            coordinates: gazetteerCoords
        )
        .id("gazetteer-\(world)-\(model.worldEpoch)-\(province)")

        if !nukeAttackers.isEmpty {
            let totalWarheads = nukeAttackers.reduce(0) { $0 + $1.nukes }
            Group2 {
                HStack(spacing: 10) {
                    InkIcon(glyph: .fire, size: 16, weight: 1.85, filled: true)
                        .foregroundStyle(Theme.seal)
                        .frame(width: Theme.Layout.iconGutter, alignment: .center)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("战略核威慑就绪").font(Theme.body).foregroundStyle(Theme.seal).lineLimit(1)
                        Text("\(nukeAttackers.count) 个外国拥核大国备弹 \(totalWarheads) 枚，可直击本州")
                            .font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 6)
                    Button {
                        GameFeel.shared.tap()
                        confirmingNuke = true
                    } label: {
                        Text("实施战略核打击")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.onSemanticFill)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .background(Theme.seal, in: Capsule(style: .continuous))
                    }
                    .buttonStyle(PressStyle())
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }

        // Includes neutral and withdrawing units. This is a roll of local
        // formations, not the controller's total or a second city garrison.
        if !armies.isEmpty {
            FoldSection("境内军团（\(armies.count) 军）", expanded: false) {
                Text("包括交战各方、过境和撤离的军团。城防守军另计。")
                    .font(Theme.label).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Theme.Layout.pageInset)
                Group2 {
                    ForEach(armies) { army in
                        Button { [epoch = model.worldEpoch] in revealArmy(army, in: world, epoch: epoch) } label: {
                            ArmyRow(map: map, army: army, liveTint: liveNationColor(army.nation, map: map))
                        }
                        .buttonStyle(.giltRow)
                        if army.id != armies.last?.id { Divider2() }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
        }

        // 五槽州郡基建（水利 / 商埠 / 关隘 / 船坞 / 学院）与特产战略实效
        if let info {
            if let lm = info.landmark {
                SectionLabel("历史名城战略地标")
                Group2 {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            InkIcon(glyph: .crown, size: 15, weight: 1.7).foregroundStyle(Theme.gold)
                            Text(lm.title).font(Theme.serif(16)).foregroundStyle(Theme.ink)
                            Spacer()
                            PaperTag(text: "守城 +\(lm.defensePct)%", color: Theme.seal, size: 11)
                        }
                        Text(lm.lore).font(Theme.caption).foregroundStyle(Theme.ink2).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 10) {
                            PaperTag(text: "商税 +\(lm.taxPct)%", color: Theme.gold, size: 11)
                            PaperTag(text: "补给 +\(lm.supplyPct)%", color: Theme.jade, size: 11)
                        }
                    }
                    .padding(.horizontal, 4).padding(.vertical, 12)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            if let demo = info.demographics, !demo.shares.isEmpty {
                SectionLabel("民族构成与治边方略")
                Group2 {
                    VStack(alignment: .leading, spacing: 10) {
                        // 分段民族比例条（宣纸三色克制系）
                        GeometryReader { geo in
                            let w = max(1, geo.size.width)
                            HStack(spacing: 1.5) {
                                ForEach(Array(demo.shares.enumerated()), id: \.element.id) { idx, row in
                                    let segColor: Color = row.isRuler ? Theme.jade : (idx == 0 ? Theme.seal : (idx == 1 ? Theme.gold : Theme.ink2.opacity(0.55)))
                                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                                        .fill(segColor)
                                        .frame(width: max(4, w * CGFloat(row.percent) / 100.0))
                                }
                            }
                        }
                        .frame(height: 8)

                        // 图例明细（窄屏或大字号自动换列/换行）
                        if typeSize.isAccessibilitySize {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(demo.shares) { row in
                                    HStack(spacing: 4) {
                                        Circle()
                                            .fill(row.isRuler ? Theme.jade : Theme.gold)
                                            .frame(width: 6, height: 6)
                                        Text("\(row.label) \(row.percent)%")
                                            .font(Theme.caption)
                                            .foregroundStyle(row.isRuler ? Theme.ink : Theme.ink2)
                                            .monospacedDigit()
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                        } else {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 10) {
                                    ForEach(demo.shares) { row in
                                        HStack(spacing: 4) {
                                            Circle()
                                                .fill(row.isRuler ? Theme.jade : Theme.gold)
                                                .frame(width: 6, height: 6)
                                            Text("\(row.label) \(row.percent)%")
                                                .font(Theme.caption)
                                                .foregroundStyle(row.isRuler ? Theme.ink : Theme.ink2)
                                                .monospacedDigit()
                                                .fixedSize(horizontal: true, vertical: false)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }
                                LazyVGrid(
                                    columns: [
                                        GridItem(.flexible(), spacing: 10, alignment: .leading),
                                        GridItem(.flexible(), spacing: 10, alignment: .leading)
                                    ],
                                    alignment: .leading,
                                    spacing: 6
                                ) {
                                    ForEach(demo.shares) { row in
                                        HStack(spacing: 4) {
                                            Circle()
                                                .fill(row.isRuler ? Theme.jade : Theme.gold)
                                                .frame(width: 6, height: 6)
                                            Text("\(row.label) \(row.percent)%")
                                                .font(Theme.caption)
                                                .foregroundStyle(row.isRuler ? Theme.ink : Theme.ink2)
                                                .monospacedDigit()
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                }
                            }
                        }

                        Text("税赋 \(demo.taxPct >= 0 ? "+" : "")\(demo.taxPct)% · 兵源 \(demo.manpowerPct >= 0 ? "+" : "")\(demo.manpowerPct)% · 民怨 \(demo.unrestDelta >= 0 ? "+" : "")\(demo.unrestDelta)")
                            .font(Theme.caption)
                            .foregroundStyle(demo.taxPct < -8 ? Theme.seal : Theme.ink2)
                            .monospacedDigit()
                            .fixedSize(horizontal: false, vertical: true)

                        Divider2()
                        if typeSize.isAccessibilitySize {
                            VStack(spacing: 8) {
                                ForEach(Demographics.EthnicPolicy.allCases, id: \.rawValue) { pol in
                                    ethnicPolicyButton(pol, active: demo.policy == pol.rawValue, fixedText: false)
                                }
                            }
                        } else {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 8) {
                                    ForEach(Demographics.EthnicPolicy.allCases, id: \.rawValue) { pol in
                                        ethnicPolicyButton(pol, active: demo.policy == pol.rawValue, fixedText: true)
                                    }
                                }
                                LazyVGrid(
                                    columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                                    spacing: 8
                                ) {
                                    ForEach(Demographics.EthnicPolicy.allCases, id: \.rawValue) { pol in
                                        ethnicPolicyButton(pol, active: demo.policy == pol.rawValue, fixedText: false)
                                    }
                                }
                            }
                        }
                        Text(demo.policySummary)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 4).padding(.vertical, 12)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            alignedInfraSection(info: info)
        }

        // 繁盛度与战略定位
        if let info, let prosp = info.prosperity {
            SectionLabel("\(lex.adminUnit)治况与战略价值")
            Group2 {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        if let role = info.strategicRole {
                            PaperTag(text: role, color: role == "咽喉雄关" || role == "边荒险地" ? Theme.seal : Theme.ink2, size: 11)
                        }
                        Text("繁盛度").font(Theme.label).foregroundStyle(Theme.ink2)
                        Text(info.prosperityLabel ?? "").font(Theme.body).foregroundStyle(prosp < 40 ? Theme.seal : Theme.ink)
                        Spacer()
                        EditorialValueText("\(prosp)/100", size: 15, color: Theme.ink)
                    }
                    InkBar(fraction: Double(prosp) / 100.0, color: prosp < 40 ? Theme.seal : Theme.ink.opacity(0.68), height: 4)
                    if !info.kinds.isEmpty {
                        Divider2()
                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .leading), count: typeSize >= .xxLarge ? 1 : 2),
                            alignment: .leading,
                            spacing: 8
                        ) {
                            ForEach(Array(info.kinds.enumerated()), id: \.offset) { _, k in
                                HStack(alignment: .top, spacing: 6) {
                                    PaperTag(
                                        text: k.0,
                                        color: (k.0 == "封锁" || k.0 == "民变" || k.0 == "瘟疫" || k.0 == "饥荒") ? Theme.seal : Theme.ink2,
                                        size: 11
                                    )
                                    Text(k.1).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 4).padding(.vertical, 14)
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        } else if let info, !info.kinds.isEmpty {
            SectionLabel("\(lex.adminUnit)风物与治况")
            Group2 {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .leading), count: typeSize >= .xxLarge ? 1 : 2),
                    alignment: .leading,
                    spacing: 9
                ) {
                    ForEach(Array(info.kinds.enumerated()), id: \.offset) { _, k in
                        HStack(alignment: .top, spacing: 6) {
                            PaperTag(
                                text: k.0,
                                color: k.0 == "边地" ? Theme.ink2 : (k.0 == "封锁" || k.0 == "民变" || k.0 == "瘟疫" || k.0 == "饥荒") ? Theme.seal : (k.0 == "核心" || k.0 == "善治" || k.0 == "粮仓") ? Theme.jade : Theme.seal,
                                size: 11
                            )
                            Text(k.1).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(14)
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }

        if let port {
            let isEnemyOccupied = port.occupier != port.owner
            let isBlocked = port.blockaded == true
            let stateLabel = isEnemyOccupied ? "港陆分治" : (isBlocked ? "海上封锁" : "畅通完好")
            let stateColor = isEnemyOccupied ? Theme.goldDeep : (isBlocked ? Theme.gold : Theme.jade)
            SectionLabel(port.traffic == nil ? "海港与船运" : "船运与补给")
            Group2 {
                if port.traffic == nil {
                    AlignedMetaRow(label: "海港状态", value: stateLabel, icon: .anchor, valueColor: stateColor)
                    Divider2()
                }
                if let state = model.state, let id = port.id {
                    let slips = (state.fleets ?? []).compactMap(\.rations).filter { $0.day == state.day && $0.portID == id }
                    if !slips.isEmpty {
                        let grain = slips.reduce(0.0) { $0 + $1.portGrain }
                        AlignedMetaRow(
                            label: "今日例补",
                            value: "\(slips.count) 支舰队实领 \(grain.formatted(.number.precision(.fractionLength(0...2)))) 份",
                            icon: .goods, valueColor: Theme.ink2
                        )
                        Divider2()
                    }
                }
                if let occupierName = liveNationName(port.occupier, map: map) {
                    AlignedMetaRow(label: "港口实控", value: "\(occupierName) · 控制度 \(Int(port.value))%", icon: .nation)
                    Divider2()
                }
                AlignedMetaRow(
                    label: "登陆进度",
                    value: HarbourActivity(model.state).status(port) ?? "港口与陆地归属一致",
                    icon: .command,
                    valueColor: isEnemyOccupied ? Theme.tealInk : Theme.ink2
                )
                Divider2()
                AlignedMetaRow(
                    label: "原属方补给",
                    value: (isEnemyOccupied || isBlocked) ? "中断（孤军攻防 −16%）" : "畅通（维系跨海粮道）",
                    icon: .goods,
                    valueColor: (isEnemyOccupied || isBlocked) ? Theme.seal : Theme.jade
                )
                Divider2()
                AlignedMetaRow(
                    label: "海贸与税赋",
                    value: (isEnemyOccupied || isBlocked) ? "关税 −80% · 沿岸产出 −35%" : "全额征缴海贸关税",
                    icon: .economy,
                    valueColor: (isEnemyOccupied || isBlocked) ? Theme.seal : Theme.ink2
                )
                Divider2()
                AlignedMetaRow(
                    label: "舰队修整",
                    value: isEnemyOccupied ? (port.value >= 15 ? "供占领舰队抢修补粮（守备慢衰）" : "守备薄弱，亟待稳固") : (isBlocked ? "封锁中无法安全修整" : "可停泊修舰与补员"),
                    icon: .fortress,
                    valueColor: isEnemyOccupied ? Theme.gold : Theme.ink2
                )
                Divider2()
                AlignedMetaRow(
                    label: "本地造舰与登船",
                    value: (isEnemyOccupied || isBlocked) ? "原属方暂不可用" : "正常造舰、扩编与启航",
                    icon: .anchor,
                    valueColor: (isEnemyOccupied || isBlocked) ? Theme.seal : Theme.jade
                )
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    // MARK: - 地利与战况

    @ViewBuilder
    private func militarySection(map: WorldMap, owner: Int) -> some View {
        if let info {
            // 地形实际玩法影响卡片：一目了然展示行军速度、税赋丰瘠、天然守险与敌军补给损耗
            SectionLabel("山川地利影响")
            Group2 {
                VStack(alignment: .leading, spacing: 10) {
                    if let summary = info.terrainSummary, !summary.isEmpty {
                        Text(summary).font(Theme.body).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 0) {
                        let pacePct = Int(((info.pace ?? 1.0) * 100).rounded())
                        let taxDelta = Int((((info.terrainTax ?? 1.0) - 1.0) * 100).rounded())
                        let defDelta = Int((((info.terrainDefense ?? 1.0) - 1.0) * 100).rounded())
                        let attrText = info.terrainAttrition ?? "无"
                        terrainCell(label: "行军速", value: "\(pacePct)%", tone: pacePct >= 100 ? Theme.jade : pacePct <= 70 ? Theme.seal : Theme.ink)
                        Rectangle().fill(Theme.ink.opacity(0.10)).frame(width: 0.8, height: 32)
                        terrainCell(label: "赋税产出", value: taxDelta == 0 ? "标准" : (taxDelta > 0 ? "+\(taxDelta)%" : "\(taxDelta)%"), tone: taxDelta > 0 ? Theme.jade : taxDelta < 0 ? Theme.seal : Theme.ink)
                        Rectangle().fill(Theme.ink.opacity(0.10)).frame(width: 0.8, height: 32)
                        terrainCell(label: "天然守险", value: defDelta == 0 ? "平地" : (defDelta > 0 ? "+\(defDelta)%" : "\(defDelta)%"), tone: defDelta > 0 ? Theme.jade : Theme.ink2)
                        Rectangle().fill(Theme.ink.opacity(0.10)).frame(width: 0.8, height: 32)
                        terrainCell(label: "客军损耗", value: attrText.replacingOccurrences(of: "无额外损耗", with: "无"), tone: attrText.contains("极") || attrText.contains("严") || attrText.contains("瘴") ? Theme.seal : attrText.contains("无") ? Theme.ink2 : Theme.gold)
                    }
                    if let sName = info.seasonName, let sNote = info.seasonNote, !sNote.isEmpty {
                        Divider2()
                        HStack(alignment: .top, spacing: 6) {
                            PaperTag(text: sName, color: sName.contains("冬") ? Theme.tealInk : sName.contains("秋") ? Theme.goldDeep : Theme.jade, size: 11)
                            Text(sNote).font(Theme.caption).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            if let arms = info.combat, !arms.isEmpty {
                SectionLabel("地利 · 各兵种攻防修正")
                Group2 {
                    HStack {
                        Text("兵种").font(Theme.label).foregroundStyle(Theme.ink2)
                        Spacer()
                        Text("进攻").font(Theme.label).foregroundStyle(Theme.ink2).frame(width: 62, alignment: .trailing)
                        Text("防守").font(Theme.label).foregroundStyle(Theme.ink2).frame(width: 62, alignment: .trailing)
                    }
                    .padding(.horizontal, 14).padding(.top, 11).padding(.bottom, 5)
                    Divider2()
                    ForEach(arms.indices, id: \.self) { i in
                        HStack {
                            Text(arms[i].unit).font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.8)
                            Spacer()
                            Self.percent(arms[i].attack).frame(width: 62, alignment: .trailing)
                            Self.percent(arms[i].defense).frame(width: 62, alignment: .trailing)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        if i < arms.count - 1 { Divider2() }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            ProvinceWarView(info: info, owner: owner, state: model.state, map: map, province: province)
        } else {
            Text("正在勘察地利战况……").font(Theme.body).foregroundStyle(Theme.ink2).padding(.horizontal, Theme.Layout.sectionInset)
        }
    }

    // MARK: - 对齐五槽州郡基建（水利 / 商埠 / 关隘 / 船坞 / 学院）

    private func infraGlyph(for id: String) -> InkGlyph {
        switch id {
        case "irrigation": return .lake
        case "market": return .economy
        case "fortress": return .fortress
        case "shipyard": return .anchor
        case "academy": return .culture
        default: return .region
        }
    }

    private func infraTitleAndEffect(_ row: ProvinceInfo.InfraRow, maxLv: Int, fixedTitle: Bool) -> some View {
        HStack(alignment: .center, spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                    .fill(row.level > 0 ? Theme.seal.opacity(0.08) : Theme.wash.opacity(0.6))
                    .overlay(
                        RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                            .stroke(row.level > 0 ? Theme.seal.opacity(0.28) : Theme.hairline, lineWidth: 0.7)
                    )
                InkIcon(glyph: infraGlyph(for: row.id), size: 15, weight: 1.7)
                    .foregroundStyle(row.level > 0 ? Theme.seal : Theme.ink2)
            }
            .frame(width: 30, height: 30)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(row.label)
                        .font(Theme.body)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .fixedSize(horizontal: fixedTitle, vertical: false)
                    HStack(spacing: 3) {
                        ForEach(1...maxLv, id: \.self) { lv in
                            Circle()
                                .fill(lv <= row.level ? Theme.seal : Theme.ink.opacity(0.14))
                                .frame(width: 5.5, height: 5.5)
                        }
                    }
                    Text("Lv.\(row.level)")
                        .font(Theme.caption)
                        .foregroundStyle(row.level > 0 ? Theme.seal : Theme.ink2)
                        .monospacedDigit()
                        .fixedSize(horizontal: true, vertical: false)
                }
                Text(row.effect)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(
                        minWidth: fixedTitle ? 110 : nil,
                        idealWidth: fixedTitle ? 130 : nil,
                        maxWidth: .infinity,
                        alignment: .leading
                    )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func infraActionControl(_ row: ProvinceInfo.InfraRow, isMax: Bool, fullWidth: Bool) -> some View {
        Group {
            if isMax {
                Text("已满级")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.jade)
                    .lineLimit(1)
                    .fixedSize(horizontal: !fullWidth, vertical: false)
                    .padding(.horizontal, 12)
                    .frame(minWidth: 88, maxWidth: fullWidth ? .infinity : nil, minHeight: 32)
                    .background(Theme.jade.opacity(0.09), in: Capsule(style: .continuous))
                    .overlay(Capsule(style: .continuous).stroke(Theme.jade.opacity(0.32), lineWidth: 0.7))
            } else if row.available {
                Button {
                    guard !isInfraBusy else { return }
                    GameFeel.shared.tap()
                    let reqWorld = model.worldID
                    let reqEpoch = model.worldEpoch
                    let slotID = row.id
                    let nextLv = row.level + 1
                    let actionWord = row.level == 0 ? "兴建" : "升级"
                    let slotLabel = row.label
                    infraBusyEpoch = reqEpoch
                    Task { @MainActor in
                        defer {
                            if infraBusyEpoch == reqEpoch { infraBusyEpoch = nil }
                        }
                        let err = await model.buildProvinceInfra(province: province, slot: slotID)
                        guard reqWorld == model.worldID, reqEpoch == model.worldEpoch else { return }
                        report(err, err == nil ? "已\(actionWord) \(nextLv) 级\(slotLabel)" : "")
                        await reloadNow()
                    }
                } label: {
                    Text("\(row.level == 0 ? "兴建" : "升级") · \(row.cost)金")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.seal)
                        .monospacedDigit()
                        .lineLimit(fullWidth ? 2 : 1)
                        .fixedSize(horizontal: !fullWidth, vertical: fullWidth)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(minWidth: 88, maxWidth: fullWidth ? .infinity : nil, minHeight: GiltTokens.Space.minTouch)
                        .background(Theme.seal.opacity(0.08), in: Capsule(style: .continuous))
                        .overlay(Capsule(style: .continuous).stroke(Theme.seal.opacity(0.32), lineWidth: 0.75))
                        .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(PressStyle())
                .disabled(isInfraBusy)
                .opacity(isInfraBusy ? 0.5 : 1)
            } else {
                Text("需沿海港")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                    .lineLimit(1)
                    .fixedSize(horizontal: !fullWidth, vertical: false)
                    .padding(.horizontal, 10)
                    .frame(minWidth: 88, maxWidth: fullWidth ? .infinity : nil, minHeight: 32)
            }
        }
    }

    @ViewBuilder
    private func alignedInfraSection(info: ProvinceInfo) -> some View {
        if let effect = info.specialtyEffect, !effect.isEmpty {
            Group2 {
                HStack(spacing: 8) {
                    PaperTag(text: info.specialtyTier ?? "战略特产", color: Theme.gold, size: 11)
                    Text("\(info.specialty ?? "物产")：\(effect)")
                        .font(Theme.caption).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }

        if let slots = info.infra, !slots.isEmpty {
            SectionLabel("州郡基建")
            Group2 {
                VStack(spacing: 0) {
                    ForEach(Array(slots.enumerated()), id: \.element.id) { idx, row in
                        let maxLv = max(3, min(5, row.level > 3 ? 5 : 3))
                        let isMax = row.level >= maxLv
                        Group {
                            if typeSize >= .xxLarge {
                                VStack(alignment: .leading, spacing: 8) {
                                    infraTitleAndEffect(row, maxLv: maxLv, fixedTitle: false)
                                    infraActionControl(row, isMax: isMax, fullWidth: true)
                                }
                            } else {
                                ViewThatFits(in: .horizontal) {
                                    HStack(alignment: .center, spacing: 10) {
                                        infraTitleAndEffect(row, maxLv: maxLv, fixedTitle: true)
                                        infraActionControl(row, isMax: isMax, fullWidth: false)
                                    }
                                    VStack(alignment: .leading, spacing: 8) {
                                        infraTitleAndEffect(row, maxLv: maxLv, fixedTitle: false)
                                        infraActionControl(row, isMax: isMax, fullWidth: true)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        if idx < slots.count - 1 { Divider2() }
                    }
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    // MARK: - 政区与编辑（全对齐 AlignedMetaRow）

    @ViewBuilder
    private func adminSection(map: WorldMap, p: WorldMeta.Province, owner: Int, sovereign: SovereignInfo?, port: GameState.Port?, isCapital: Bool, holyOf: GameState.Holy?) -> some View {
        let legalOwnerIndex = (info?.owner).flatMap { $0 >= 0 ? $0 : nil } ?? owner
        let legalNationName = legalOwnerIndex >= 0 ? liveNationName(legalOwnerIndex, map: map) : nil
        let ownerName = sovereign?.name ?? (owner >= 0 ? liveNationName(owner, map: map) : nil)
        let capitalStatus = isCapital ? "国都" : (region?.center == province ? "区域中心" : "普通州郡")
        let canAdjustCapitalRole = (owner >= 0 && !isCapital && map.meta.cities.contains(where: { $0.province == province })) || (region != nil && region?.center != province)

        SectionLabel("民生与政区总览")
        Group2 {
            AlignedMetaRow(
                label: "所属国（法理）",
                value: legalNationName ?? "无主之地",
                icon: .nation,
                trailingGlyph: .chevronRight,
                action: legalNationName != nil ? { openNation(legalOwnerIndex) } : nil
            )
            Divider2()
            AlignedMetaRow(
                label: "实控国",
                value: ownerName ?? "无主之地",
                icon: .command,
                valueColor: (info.map { $0.owner != $0.controller } ?? false) ? Theme.seal : Theme.ink,
                trailingGlyph: .chevronRight,
                action: ownerName != nil ? { openNation(owner) } : nil
            )
            Divider2()
            AlignedMetaRow(
                label: "政区地形",
                value: Self.terrainLine(info, p.terrain, port: port != nil),
                icon: .mountain
            )
            Divider2()
            AlignedMetaRow(
                label: "都城 / 州治",
                value: capitalStatus,
                icon: .crown,
                valueColor: isCapital ? Theme.seal : Theme.ink,
                trailingGlyph: .brush,
                action: canAdjustCapitalRole ? { pickingCapitalRole = true } : nil
            )
            if let g = region {
                Divider2()
                AlignedMetaRow(
                    label: "所属区域",
                    value: "\(g.name) · \(g.provinces.count)州 · \(Names.wan(Int(g.population)))人",
                    icon: .region,
                    trailingGlyph: .brush,
                    action: { regionActions = true }
                )
                .gameChoiceDialog(
                    isPresented: $regionActions,
                    title: g.name,
                    seal: "域",
                    actions: {
                        var list: [GameDialogAction] = [
                            .normal("区域更名") { startRename(.region, current: g.name) }
                        ]
                        if g.center != province {
                            list.append(.normal("设为区域中心") {
                                Task { report(await model.setRegionCenter(province), "已设为区域中心"); await reloadNow() }
                            })
                        }
                        return list
                    }
                )
            }
            if let h = holyOf {
                Divider2()
                AlignedMetaRow(label: "圣地归属", value: (Names.religion[h.religion] ?? h.religion) + "圣地", icon: .religion, valueColor: Theme.seal)
            }
            if let sovereign {
                if let polityKey = sovereign.polity {
                    Divider2()
                    AlignedMetaRow(label: "所属政体", value: Names.polity[polityKey] ?? polityKey, icon: .polity)
                }
                if let cultureKey = sovereign.culture {
                    Divider2()
                    AlignedMetaRow(label: "主体文化", value: Names.culture[cultureKey] ?? cultureKey, icon: .culture)
                }
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        SectionLabel("政区编辑（点按即时修改）")
        Group2 {
            AlignedMetaRow(
                label: "州郡改名",
                value: p.name,
                icon: .brush,
                trailingGlyph: .brush,
                action: nameRequest == nil ? { pickingRename = true } : nil
            )
            Divider2()
            AlignedMetaRow(
                label: "疆土划归",
                value: ownerName ?? "无主之地",
                icon: .nation,
                trailingGlyph: .brush,
                action: decreeRequest == nil ? { grantTarget = -1; granting = true } : nil
            )
            if let info {
                Divider2()
                AlignedMetaRow(
                    label: "城防修缮",
                    value: "\(Int((info.defense ?? 1).rounded())) 级",
                    icon: .fortress,
                    trailingGlyph: .brush,
                    action: {
                        editDefenseLevel = max(1, min(10, Int((info.defense ?? 1).rounded())))
                        editingDefense = true
                    }
                )
                Divider2()
                AlignedMetaRow(
                    label: "补给 / 民生",
                    value: "\(Names.wan(info.population))人 · \(Names.wan(Int(info.grain)))粮",
                    icon: .goods,
                    trailingGlyph: .brush,
                    action: {
                        editPopulation = Double(info.population)
                        editGrain = info.grain
                        editingLivelihood = true
                    }
                )
                if let good = info.specialty {
                    Divider2()
                    AlignedMetaRow(
                        label: "州郡特产",
                        value: good,
                        icon: .goods,
                        trailingGlyph: .brush,
                        action: { pickingGood = true }
                    )
                }
                Divider2()
                AlignedMetaRow(
                    label: "本地文化",
                    value: Names.culture[info.cityCulture ?? ""] ?? info.cityCulture ?? "—",
                    icon: .culture,
                    trailingGlyph: .brush,
                    action: { pickingCulture = true }
                )
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        if !nukeAttackers.isEmpty {
            let totalWarheads = nukeAttackers.reduce(0) { $0 + $1.nukes }
            SectionLabel("战略核威慑 · 战术打击")
            Group2 {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        InkIcon(glyph: .fire, size: 15, weight: 1.85, filled: true)
                            .foregroundStyle(Theme.seal)
                            .frame(width: Theme.Layout.iconGutter, alignment: .center)
                        Text("可用核打击方：\(nukeAttackers.count) 国（共 \(totalWarheads) 枚核弹）")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 4)
                    }
                    Button {
                        GameFeel.shared.tap()
                        confirmingNuke = true
                    } label: {
                        HStack(spacing: 6) {
                            InkIcon(glyph: .fire, size: 14, weight: 1.85, filled: true)
                            Text("实施战略核打击")
                                .font(Theme.label)
                                .lineLimit(1)
                        }
                        .foregroundStyle(Theme.onSemanticFill)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(Theme.seal, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                    }
                    .buttonStyle(PressStyle())
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    private func terrainCell(label: String, value: String, tone: Color) -> some View {
        VStack(spacing: 3) {
            Text(label).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1)
            Text(value).font(Theme.body).foregroundStyle(tone).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func overviewQuickTiles(p: WorldMeta.Province, owner: Int, holyOf: GameState.Holy?, fixedText: Bool) -> some View {
        quickTile(title: "国家详情", glyph: .nation, tint: Theme.ink, fixedText: fixedText) { openNation(owner) }
        quickTile(title: "划入他国", glyph: .brush, tint: Theme.ink, disabled: decreeRequest != nil, fixedText: fixedText) {
            grantTarget = -1
            granting = true
        }
        quickTile(title: "在此立国", glyph: .fire, tint: Theme.tealInk, disabled: decreeRequest != nil, fixedText: fixedText) {
            showFoundingMenu(p.name, owner: owner)
        }
        quickTile(title: holyOf == nil ? "定为圣地" : "本教圣地", glyph: .religion, tint: Theme.ink,
                  disabled: holyOf != nil || decreeRequest != nil, fixedText: fixedText) {
            enact(.holy)
        }
    }

    private func ethnicPolicyButton(_ pol: Demographics.EthnicPolicy, active: Bool, fixedText: Bool) -> some View {
        Button {
            guard !isPolicyBusy else { return }
            GameFeel.shared.tap()
            let reqWorld = model.worldID
            let reqEpoch = model.worldEpoch
            let policyRaw = pol.rawValue
            let policyLabel = pol.label
            policyBusyEpoch = reqEpoch
            Task { @MainActor in
                defer {
                    if policyBusyEpoch == reqEpoch { policyBusyEpoch = nil }
                }
                let err = await model.setEthnicPolicy(province: province, policy: policyRaw)
                guard reqWorld == model.worldID, reqEpoch == model.worldEpoch else { return }
                await reloadNow()
                guard reqWorld == model.worldID, reqEpoch == model.worldEpoch else { return }
                report(err, "已改行「\(policyLabel)」")
            }
        } label: {
            Text(pol.label)
                .font(Theme.label)
                .foregroundStyle(active ? Theme.tealInk : Theme.ink)
                .lineLimit(fixedText ? 1 : 2)
                .fixedSize(horizontal: fixedText, vertical: !fixedText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                .background(active ? Theme.mark : Theme.folioSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(active ? Theme.goldRim : Theme.hairline, lineWidth: active ? 1.0 : 0.75))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .disabled(isPolicyBusy)
        .opacity(isPolicyBusy && !active ? 0.65 : 1)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func quickTile(title: String, glyph: InkGlyph, tint: Color, disabled: Bool = false, fixedText: Bool = false, action: @escaping () -> Void) -> some View {
        let isDanger = (tint == Theme.seal)
        let isInteractive = (tint == Theme.tealInk || tint == Theme.teal)
        let fg: Color = isDanger ? Theme.seal : (isInteractive ? Theme.tealInk : Theme.ink)
        let bg: Color = isDanger ? Theme.seal.opacity(0.06) : (isInteractive ? Theme.mark.opacity(0.55) : Theme.folioSurface)
        let stroke: Color = isDanger ? Theme.seal.opacity(0.32) : (isInteractive ? Theme.goldRim : Theme.hairline)
        return Button {
            GameFeel.shared.tap()
            action()
        } label: {
            VStack(spacing: 5) {
                InkIcon(glyph: glyph, size: 17, weight: 1.7)
                    .foregroundStyle(fg)
                    .frame(height: 20)
                Text(title)
                    .font(Theme.caption)
                    .foregroundStyle(fg)
                    .lineLimit(fixedText ? 1 : 2)
                    .fixedSize(horizontal: fixedText, vertical: !fixedText)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(bg, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(stroke, lineWidth: isInteractive ? 0.9 : 0.75))
            .contentShape(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .disabled(disabled).opacity(disabled ? 0.42 : 1)
    }
}

extension ProvinceSheet {
    /// Subtitle uses the same land name as the tags. The coarse plain/forest/mountain field can
    /// disagree with the biome (平原 beside 热带雨林); the tag wins once the province is loaded.
    static func terrainLine(_ info: ProvinceInfo?, _ stored: String, port: Bool = false) -> String {
        let base: String
        if info?.mountain == true { base = "山地" }
        else if let name = info?.terrain, !name.isEmpty { base = name }
        else { base = Names.terrain[stored] ?? stored }
        if port { return "\(base) · 良港要冲" }
        if info?.mountain == true { return "\(base) · 山隘险地" }
        if base.contains("林") { return "\(base) · 林莽之地" }
        if base.contains("草原") || base.contains("平") { return "\(base) · 沃野平畴" }
        return base
    }
    /// A terrain multiplier as a signed percent: jade when it helps, seal when it hurts.
    static func percent(_ v: Double) -> some View {
        let p = Int(((v - 1) * 100).rounded())
        return Text(p == 0 ? "—" : (p > 0 ? "+\(p)%" : "\(p)%")).font(Theme.body).monospacedDigit()
            .foregroundStyle(p > 0 ? Theme.jade : p < 0 ? Theme.seal : Theme.ink2)
    }
}

/// Scroll the real page only in LGJ_SHOT mode, after both the deferred content
/// and any later province report have been laid out.
private struct ProvinceBattleTour: ViewModifier {
    let enabled: Bool
    let ledgerKey: String
    let ready: Bool
    let reportDay: Int?

    @ViewBuilder func body(content: Content) -> some View {
        if enabled {
            ScrollViewReader { reader in
                content.task(id: "\(ready)/\(reportDay ?? -1)") {
                    guard ready else { return }
                    do { try await Task.sleep(nanoseconds: 170_000_000) } catch { return }
                    if ShotTour.inspectingPlace {
                        reader.scrollTo(ledgerKey, anchor:.top)
                        do { try await Task.sleep(nanoseconds: 450_000_000) } catch { return }
                        reader.scrollTo(ledgerKey, anchor:.top)
                        return
                    }
                    reader.scrollTo("province-battle", anchor: .top)
                    if ShotTour.inspectingRecord {
                        do { try await Task.sleep(nanoseconds: 360_000_000) } catch { return }
                        reader.scrollTo("province-record", anchor: .top)
                    } else if ProvinceSheet.tourBattle == true {
                        // Mount the lazy battle card before seeking its nested roster.
                        do { try await Task.sleep(nanoseconds: 360_000_000) } catch { return }
                        reader.scrollTo("province-roster", anchor: .top)
                    }
                }
            }
        } else {
            content
        }
    }
}
