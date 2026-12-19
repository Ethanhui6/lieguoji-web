import SwiftUI
import CoreText
import UniformTypeIdentifiers
import LieguojiCore

/// One state's standing (engine diplomacyInfo).
struct DiplomacyOverview: Decodable {
    struct Pact: Decodable { let nation: Int; let kind: String; let months: Int }
    struct Truce: Decodable { let nation: Int; let days: Int; let summary: String? }
    struct Neighbor: Decodable { let nation: Int; let troops: Int }
    struct Reason: Decodable, Identifiable { let label: String; let delta: Int; var id: String { "\(label)-\(delta)" } }
    struct TreatyTag: Decodable, Identifiable { let kind: String; let label: String; let months: Int; var id: String { "\(kind)-\(months)" } }
    struct OpinionEntry: Decodable, Identifiable {
        let nation: Int; let score: Int; let stance: String; let hegemonThreat: Int; let troops: Int
        let neighbor: Bool; let claim: Bool; let claimedBy: Bool
        let treaties: [TreatyTag]; let reasons: [Reason]
        var id: Int { nation }
    }
    struct Hegemon: Decodable, Identifiable { let nation: Int; let threat: Int; var id: Int { nation } }
    struct MediatableWar: Decodable, Identifiable { let a: Int; let b: Int; var id: String { "\(a)-\(b)" } }
    let allies: [Int]; let overlord: Int?; let vassals: [Int]; let pacts: [Pact]; let truces: [Truce]; let enemies: [Int]; let neighbors: [Neighbor]; let troops: Int
    struct HistoryLink: Decodable, Identifiable {
        let partnerId, partnerName, kind, note: String
        var id: String { partnerId }
    }
    var historicalLinks: [HistoryLink]? = nil
    var opinions: [OpinionEntry]? = nil
    var hegemons: [Hegemon]? = nil
    var mediatableWars: [MediatableWar]? = nil

    static func treatyLabel(_ kind: String) -> String {
        switch kind {
        case "marriage": return "联姻"
        case "trade": return "通商"
        case "defense": return "共防"
        case "access": return "通行"
        case "tribute": return "岁币"
        default: return "互不侵犯"
        }
    }
}

/// 邦交总览: the chosen state's allies, overlord and vassals, treaties, truces, wars and neighbours.
struct DiplomacyOverviewView: View {
    @ObservedObject var model: GameModel
    let map: WorldMap; let nation: Int; let day: Int; let troops: Int
    @State private var info: DiplomacyOverview?
    @State private var failed = false
    @State private var attempt = 0
    var body: some View {
        Group2 {
            if let info {
                if let links = info.historicalLinks {
                    ForEach(links.filter { $0.kind != "同盟" && $0.kind != "交战" }) { link in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(link.partnerName) · \(link.kind)")
                                .font(Theme.body).foregroundStyle(Theme.ink)
                            Text(link.note).font(Theme.sans(13)).foregroundStyle(Theme.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                        Divider2()
                    }
                }
                row("盟友", info.allies, empty: "无同盟")
                Divider2()
                if let lord = info.overlord { row("宗主", [lord], empty: ""); Divider2() }
                row("附庸", info.vassals, empty: "无附庸")
                Divider2()
                row("交战", info.enemies, empty: "无战事", warn: true)
                Divider2()
                labeled("条约", info.pacts.isEmpty ? [] : info.pacts.map { ($0.nation, DiplomacyOverview.treatyLabel($0.kind) + " · 余 \($0.months) 月") }, empty: "无条约")
                Divider2()
                labeled("停战", info.truces.map { ($0.nation, "余 \($0.days) 日") }, empty: "无停战期")
                Divider2()
                labeled("接壤", info.neighbors.sorted { $0.troops > $1.troops }.map { n in
                    let ratio = troops > 0 ? Double(n.troops) / Double(troops) : 0
                    return (n.nation, "\(Names.wan(n.troops)) 兵" + (troops > 0 ? (ratio > 1.5 ? " · 强于我" : ratio < 0.67 ? " · 弱于我" : " · 相当") : ""))
                }, empty: "无接壤国")
            } else {
                PanelPending(failed: failed) { attempt += 1 }
            }
        }
        .task(id: "\(model.worldID)-\(model.worldEpoch)-\(nation)-\(day)-\(attempt)") {
            let epoch = model.worldEpoch
            let updated = await model.diplomacyInfo(nation)
            guard !Task.isCancelled, epoch == model.worldEpoch else { return }
            info = updated
            failed = updated == nil
        }
    }
    private func name(_ n: Int) -> String { n >= 0 && n < map.meta.nations.count ? map.meta.nations[n].name : "无主" }
    private func color(_ n: Int) -> Color { n >= 0 && n < map.meta.nations.count ? Names.color(map.meta.nations[n].color) : Theme.ink2 }
    private func row(_ title: String, _ nations: [Int], empty: String, warn: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).font(Theme.body).foregroundStyle(Theme.ink2).frame(width: 44, alignment: .leading)
            if nations.isEmpty { Text(empty).font(Theme.body).foregroundStyle(Theme.ink2.opacity(0.7)) }
            else {
                Text(nations.map(name).joined(separator: "、")).font(Theme.body).foregroundStyle(warn ? Theme.seal : Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }
    private func labeled(_ title: String, _ items: [(Int, String)], empty: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(title).font(Theme.body).foregroundStyle(Theme.ink2).frame(width: 44, alignment: .leading)
            if items.isEmpty { Text(empty).font(Theme.body).foregroundStyle(Theme.ink2.opacity(0.7)) }
            else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(items.indices, id: \.self) { i in
                        HStack(spacing: 6) {
                            Circle().fill(color(items[i].0)).frame(width: 10, height: 10)
                            Text(name(items[i].0)).font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1)
                            Text(items[i].1).font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }
}

struct DiplomacySheet: View {
    @ObservedObject var model: GameModel
    @Environment(\.drawerSettled) private var drawerSettled
    @State private var livingRoster = PanelReading<NationRosterSource, [Int]>()
    let say: (String) -> Void
    /// 联动: the camera to a state's capital, its page, the wars (军事 › 战局) and its records (纪事).
    var fly: (Int) -> Void = { _ in }
    var openNation: (Int) -> Void = { _ in }
    var openWars: () -> Void = {}
    var openChronicle: (Int) -> Void = { _ in }
    @State private var tab = "board"
    @State private var attacker = 0
    @State private var defender = 1
    @State private var pickingRole: PickRole? = nil
    @State private var pairInfo: DiplomacyOverview? = nil
    @State private var pairInfoKey: PairInfoKey? = nil
    @State private var pairRefreshNonce = 0
    @State private var pendingAction: UUID?
    @State private var draft: EnvoyTerms?
    @State private var warReview: EnvoyTerms?

    private struct WorldKey: Equatable {
        let id: UUID
        let epoch: Int
    }

    private struct PairInfoKey: Equatable {
        let world: UUID
        let epoch: Int
        let nation: Int
    }

    private struct PairRead: Equatable {
        let key: PairInfoKey
        let month: Int
        let attempt: Int
        let edit: UInt64
    }

    private struct EnvoyPair: Equatable {
        let source: Int
        let target: Int
    }

    private enum PickRole: String, Identifiable {
        case board, source, target
        var id: String { rawValue }
        var title: String {
            switch self {
            case .board: return "切换观察国家"
            case .source: return "选择发起国"
            case .target: return "选择目标国"
            }
        }
    }

    private func aliveNations(in state: GameState, map: WorldMap) -> [Int] {
        let source = NationRosterSource(nations: state.nations, metadata: map.meta.nations)
        return livingRoster.read(source) {
            state.nations.indices
                .filter {
                    state.nations[$0].alive
                        && MilitaryOverview.resolvedNationName($0, state: state, map: map) != nil
                }
                .sorted { state.nations[$0].provinces != state.nations[$1].provinces ? state.nations[$0].provinces > state.nations[$1].provinces : $0 < $1 }
        }
    }

    private static func areOpposed(_ a: Int, _ b: Int, in state: GameState) -> Bool {
        guard a != b,
              state.nations.indices.contains(a),
              state.nations.indices.contains(b),
              state.nations[a].alive,
              state.nations[b].alive else { return false }
        return state.wars.contains { w in
            WarParticipants(w, nationCount: state.nations.count).opposed(a, b)
        }
    }

    private func resolvedPair(in alive: [Int]) -> EnvoyPair {
        let src = alive.contains(attacker) ? attacker : (alive.first ?? -1)
        let dst = (alive.contains(defender) && defender != src) ? defender : (alive.first { $0 != src } ?? -1)
        return EnvoyPair(source: src, target: dst)
    }

    private func syncSeats(with alive: [Int]) {
        let pair = resolvedPair(in: alive)
        if attacker != pair.source { attacker = pair.source }
        if defender != pair.target { defender = pair.target }
    }

    private func resetForWorldChange(alive: [Int]) {
        pendingAction = nil
        draft = nil
        warReview = nil
        pickingRole = nil
        pairInfo = nil
        pairInfoKey = nil
        let first = alive.first ?? -1
        let second = alive.first { $0 != first } ?? -1
        attacker = first
        defender = second
    }

    /// A tap carries the world and the seats the player actually saw.
    /// Recheck them on the main actor before dispatch and before reporting.
    private func runWarAction(_ pair: EnvoyPair, in world: WorldKey, declareWar: Bool, war: GameState.War? = nil) {
        guard pendingAction == nil, model.worldID == world.id, model.worldEpoch == world.epoch else { return }
        let token = UUID()
        pendingAction = token
        GameFeel.shared.tap()
        Task { @MainActor in
            defer { if pendingAction == token { pendingAction = nil } }
            @MainActor func stillSelected() -> Bool {
                guard pendingAction == token, model.worldID == world.id, model.worldEpoch == world.epoch,
                      let live = model.state, let map = model.map else { return false }
                if war != nil { return tab == "wars" }
                return tab == "actions" && resolvedPair(in: aliveNations(in: live, map: map)) == pair
            }
            guard stillSelected(), let state = model.state else { return }
            let source = pair.source, target = pair.target
            if let war, !state.wars.contains(where: {
                $0.id == war.id && $0.startDay == war.startDay && $0.attacker == source && $0.defender == target
            }) {
                say("这场战争已经结束")
                return
            }
            guard source != target, state.nations.indices.contains(source), state.nations.indices.contains(target),
                  state.nations[source].alive, state.nations[target].alive else { return }
            guard Self.areOpposed(source, target, in: state) != declareWar else {
                say(declareWar ? "两国已在交战" : "两国已不再交战")
                return
            }
            let error: String?
            if declareWar { error = await model.declareWar(source, on: target) }
            else { error = await model.makePeace(source, target) }
            guard stillSelected() else { return }
            if let error {
                say(error)
                GameFeel.shared.notify(.error)
            } else {
                say(declareWar ? "两国已宣战" : "两国已缔结停战和约")
                GameFeel.shared.notify(.success)
                pairRefreshNonce &+= 1
            }
        }
    }

    var body: some View {
        if let map = model.map, let state = model.state {
            let alive = aliveNations(in: state, map: map)
            let pair = resolvedPair(in: alive)
            let worldKey = WorldKey(id: model.worldID, epoch: model.worldEpoch)
            let read = drawerSettled && tab == "actions" && pair.source >= 0 && pair.target >= 0 && pendingAction == nil
                ? PairRead(key: PairInfoKey(world: worldKey.id, epoch: worldKey.epoch, nation: pair.source),
                           month: model.panelReadDay / 30, attempt: pairRefreshNonce, edit: model.panelEditRevision)
                : nil
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    SheetHeader(title: "外交", subtitle: state.wars.isEmpty ? "四海承平 · 邦交纵横" : "\(state.wars.count) 场战争进行中 · \(alive.count) 国存世", seal: "盟")
                    ChipPicker(items: [("board", "邦交总览"), ("actions", "遣使缔约"), ("wars", "列国战局")], selection: $tab)
                        .padding(.horizontal, Theme.Layout.pageInset)

                    if pair.source < 0 {
                        Group2 { Row(label: "外交", value: "暂无存世国家") }
                            .padding(.horizontal, Theme.Layout.pageInset)
                    } else if tab == "board" {
                        DiplomacyBoard(
                            model: model, map: map, state: state, nation: pair.source,
                            fly: fly, openNation: openNation, openWars: openWars, openChronicle: openChronicle,
                            review: { draft = $0 },
                            onSwitchNation: alive.count > 1 ? { pickingRole = .board } : nil
                        )
                    } else if tab == "actions" {
                        envoyPanel(map: map, state: state, pair: pair)
                    } else {
                        warsPanel(map: map, state: state, aliveCount: alive.count)
                    }
                }
                .padding(.bottom, 24)
                .onAppear {
                    syncSeats(with: alive)
                }
                .onChange(of: attacker) { _, _ in
                    syncSeats(with: alive)
                }
                .onChange(of: alive) { _, next in
                    syncSeats(with: next)
                }
                .onChange(of: pair) { _, next in
                    pendingAction = nil
                    draft = nil
                    warReview = nil
                    if pairInfoKey?.nation != next.source {
                        pairInfo = nil
                        pairInfoKey = nil
                    }
                }
                .onChange(of: tab) { _, _ in
                    pendingAction = nil
                    draft = nil
                    warReview = nil
                }
                .onChange(of: worldKey) { _, _ in
                    resetForWorldChange(alive: alive)
                }
            }
            .task(id: read) {
                guard let read, !Task.isCancelled, tab == "actions", pendingAction == nil,
                      model.worldID == read.key.world, model.worldEpoch == read.key.epoch else { return }
                let key = read.key
                let fetched = await model.diplomacyInfo(key.nation)
                guard !Task.isCancelled,
                      model.worldID == key.world,
                      model.worldEpoch == key.epoch,
                      tab == "actions", pendingAction == nil, pairRefreshNonce == read.attempt,
                      model.panelReadDay / 30 == read.month, model.panelEditRevision == read.edit,
                      let liveState = model.state,
                      let liveMap = model.map else { return }
                let livePair = resolvedPair(in: aliveNations(in: liveState, map: liveMap))
                guard livePair.source == key.nation else { return }
                pairInfo = fetched
                pairInfoKey = fetched == nil ? nil : key
            }
            .sheet(item: $draft) { terms in
                EnvoyReview(model: model, terms: terms, selected: $draft, say: { message in
                    pairRefreshNonce &+= 1
                    say(message)
                })
                .presentationDetents([.medium, .fraction(0.89)])
                .presentationBackground { MemorialPaper() }
                .presentationCornerRadius(Theme.Control.cornerSheet)
                .presentationDragIndicator(.hidden)
            }
            .onReceive(NotificationCenter.default.publisher(for: ShotTour.inspectEnvoy)) { event in
                guard ShotTour.on, event.object as? GameModel === model, tab == "board",
                      draft == nil, warReview == nil, pair.source >= 0, pair.target >= 0 else { return }
                draft = EnvoyTerms(world: worldKey.id, epoch: worldKey.epoch, source: pair.source,
                                   target: pair.target, kind: "gift", sourceID: state.nations[pair.source].id,
                                   targetID: state.nations[pair.target].id)
            }
            .sheet(item: $warReview) { terms in
                WarCompareSheet(model: model, attacker: terms.source, defender: terms.target, onConfirm: {
                    guard warReview?.id == terms.id, terms.world == model.worldID,
                          terms.epoch == model.worldEpoch, let live = model.state,
                          live.nations.indices.contains(terms.source), live.nations.indices.contains(terms.target),
                          live.nations[terms.source].id == terms.sourceID,
                          live.nations[terms.target].id == terms.targetID else { return }
                    warReview = nil
                    runWarAction(EnvoyPair(source: terms.source, target: terms.target),
                                 in: WorldKey(id: terms.world, epoch: terms.epoch), declareWar: true)
                }, onCancel: { warReview = nil })
                .presentationDetents([.medium, .fraction(0.89)])
                .presentationBackground { MemorialPaper() }
                .presentationCornerRadius(Theme.Control.cornerSheet)
                .presentationDragIndicator(.hidden)
            }
            .sheet(item: $pickingRole) { role in
                nationPickerSheet(role: role, map: map, state: state, alive: alive, pair: pair)
                    .presentationDetents([.medium, .fraction(0.89)])
                    .presentationBackground { MemorialPaper() }
                    .presentationDragIndicator(.hidden)
                    .presentationCornerRadius(Theme.Control.cornerSheet)
                    .font(Theme.section)
            }
        }
    }

    // MARK: - 遣使缔约：双边对席卡片 + 实时好感态势 + 宣战/议和 + 深度条约台

    @ViewBuilder
    private func envoyPanel(map: WorldMap, state: GameState, pair: EnvoyPair) -> some View {
        let src = pair.source
        let dst = pair.target
        let validPair = src != dst && state.nations.indices.contains(src) && state.nations.indices.contains(dst)
            && state.nations[src].alive && state.nations[dst].alive
        let atWar = validPair && Self.areOpposed(src, dst, in: state)
        let activeInfo = (pairInfoKey == PairInfoKey(world: model.worldID, epoch: model.worldEpoch, nation: src)) ? pairInfo : nil
        let opinion = activeInfo?.opinions?.first(where: { $0.nation == dst })
        let busy = pendingAction != nil
        let world = WorldKey(id: model.worldID, epoch: model.worldEpoch)

        SectionLabel("往来对席（轻点切换双方）")
        Group2 {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    envoySeat(roleLabel: "发起国", nation: src, map: map, state: state) { pickingRole = .source }
                    Button {
                        guard validPair else { return }
                        GameFeel.shared.tap()
                        withAnimation(Motion.tap) {
                            attacker = dst
                            defender = src
                        }
                    } label: {
                        InkIcon(glyph: .swap, size: 15, weight: 1.85)
                            .foregroundStyle(Theme.seal)
                            .padding(9.5)
                            .background(Theme.seal.opacity(0.10), in: Circle())
                            .overlay(Circle().strokeBorder(Theme.seal.opacity(0.28), lineWidth: 0.8))
                            .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch).contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    envoySeat(roleLabel: "目标国", nation: dst, map: map, state: state) { pickingRole = .target }
                }

                if validPair {
                    Divider2()
                    HStack(spacing: 10) {
                        if let opinion {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text("双边好感").font(Theme.caption).foregroundStyle(Theme.ink2)
                                    PaperTag(
                                        text: "\(opinion.stance) \(opinion.score > 0 ? "+" : "")\(opinion.score)",
                                        color: atWar || opinion.score <= -22 ? Theme.seal : opinion.score >= 25 ? Theme.jade : Theme.ink2,
                                        size: 11
                                    )
                                }
                                OpinionGauge(score: opinion.score, height: 5)
                            }
                        } else {
                            Text(atWar ? "两国正处于交战状态" : "两国当前处于和平状态")
                                .font(Theme.label).foregroundStyle(atWar ? Theme.seal : Theme.ink2)
                            Spacer()
                        }
                        Button {
                            let request = EnvoyTerms(world: world.id, epoch: world.epoch,
                                                     source: src, target: dst, kind: atWar ? "peace" : "war",
                                                     sourceID: state.nations[src].id, targetID: state.nations[dst].id)
                            if atWar { draft = request } else { warReview = request }
                        } label: {
                            HStack(spacing: 5) {
                                InkIcon(glyph: atWar ? .peace : .war, size: 14, weight: 1.85)
                                Text(busy ? "正在遣使" : atWar ? "议和条件" : "战前评估")
                            }
                            .font(Theme.label).foregroundStyle(busy ? Theme.ink2 : Theme.onSemanticFill)
                            .padding(.horizontal, 14).frame(minHeight: 36)
                            .background(busy ? Theme.wash : (atWar ? Theme.jade : Theme.seal), in: Capsule())
                            .overlay(Capsule().strokeBorder(busy ? Theme.hairline : Color.clear))
                            .frame(minHeight: GiltTokens.Space.minTouch).contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                        .disabled(busy)
                    }
                }
            }
            .padding(14)
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        if validPair {
            SectionLabel("条约、联姻与博弈")
            DiplomaticActions(model: model, source: src, target: dst, info: activeInfo,
                              atWar: atWar, busy: busy, review: { draft = $0 })
                .id("\(model.worldID)-\(model.worldEpoch)-\(src)-\(dst)")
                .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    private func envoySeat(roleLabel: String, nation: Int, map: WorldMap, state: GameState, action: @escaping () -> Void) -> some View {
        let valid = state.nations.indices.contains(nation)
            && state.nations[nation].alive
            && MilitaryOverview.resolvedNationName(nation, state: state, map: map) != nil
        let color = valid ? MilitaryOverview.resolvedNationColor(nation, state: state, map: map) : Theme.ink2
        let title = valid ? MilitaryOverview.resolvedNationShortName(nation, state: state, map: map) : "请选择"
        let provs = valid ? state.nations[nation].provinces : 0
        return Button {
            GameFeel.shared.tap()
            action()
        } label: {
            HStack(spacing: 8) {
                Capsule(style: .continuous).fill(color).frame(width: 6, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(roleLabel).font(Theme.kai(11)).foregroundStyle(Theme.ink2)
                    Text(title).font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.75)
                    if valid { Text("\(provs) 州").font(Theme.kai(10)).foregroundStyle(Theme.ink2).monospacedDigit() }
                }
                Spacer(minLength: 2)
                InkIcon(glyph: .chevronDown, size: 12, weight: 1.8).foregroundStyle(Theme.ink2)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(Theme.paper.opacity(0.65), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).strokeBorder(Theme.ink.opacity(0.14), lineWidth: 0.85))
            .contentShape(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }

    // MARK: - 列国战局

    @ViewBuilder
    private func warsPanel(map: WorldMap, state: GameState, aliveCount: Int) -> some View {
        let belligerents = Set(state.wars.flatMap { [$0.attacker, $0.defender] + $0.participants.map(\.nation) }).count
        let besieged = MilitaryOverview.sieges(in: state, provinceCount: map.meta.provinces.count, nation: nil).allCount
        let busy = pendingAction != nil
        let world = WorldKey(id: model.worldID, epoch: model.worldEpoch)
        StatStrip(tiles: [
            StatTile(label: "进行战事", value: "\(state.wars.count)", warn: !state.wars.isEmpty),
            StatTile(label: "参战列国", value: "\(belligerents)"),
            StatTile(label: "围城战场", value: "\(besieged)", warn: besieged > 0),
            StatTile(label: "天下存国", value: "\(aliveCount)"),
        ])

        SectionLabel(state.wars.isEmpty ? "当前战事" : "列国战事（\(state.wars.count) 场）")
        if state.wars.isEmpty {
            Group2 { Row(label: "战事", value: "天下太平，暂无交战") }
                .padding(.horizontal, Theme.Layout.pageInset)
        } else {
            LazyVStack(spacing: 10) {
                ForEach(state.wars) { war in
                    Group2 {
                        VStack(alignment: .leading, spacing: 9) {
                            HStack(spacing: 6) {
                                Button {
                                    GameFeel.shared.tap()
                                    openNation(war.attacker)
                                } label: { NationChip(map: map, nation: war.attacker, state: state) }
                                .buttonStyle(PressStyle())
                                InkIcon(glyph: .war, size: 14, weight: 1.9).foregroundStyle(Theme.seal)
                                Button {
                                    GameFeel.shared.tap()
                                    openNation(war.defender)
                                } label: { NationChip(map: map, nation: war.defender, state: state) }
                                .buttonStyle(PressStyle())
                                Spacer(minLength: 4)
                                LinkSeal(mark: "都", color: Theme.ink2) { fly(war.defender) }
                                Button {
                                    runWarAction(EnvoyPair(source: war.attacker, target: war.defender), in: world, declareWar: false, war: war)
                                } label: {
                                    Text("议和").font(Theme.label).foregroundStyle(busy ? Theme.ink2 : Theme.jade)
                                        .padding(.horizontal, 12).padding(.vertical, 6)
                                        .background(busy ? Theme.wash : Theme.jadeWash, in: Capsule(style: .continuous))
                                        .overlay(Capsule(style: .continuous).strokeBorder(busy ? Theme.hairline : Theme.jade.opacity(0.38), lineWidth: 0.8))
                                        .frame(minHeight: GiltTokens.Space.minTouch).contentShape(Rectangle())
                                }
                                .buttonStyle(PressStyle())
                                .disabled(busy)
                            }
                            let meta = [war.casusBelli, war.goal].filter { !$0.isEmpty }.joined(separator: " · ")
                            if !meta.isEmpty { Text(meta).font(Theme.label).foregroundStyle(Theme.ink2) }
                            if war.participants.count > 2 {
                                let names = war.participants.compactMap { p in
                                    MilitaryOverview.resolvedNationName(p.nation, state: state, map: map)
                                }
                                if !names.isEmpty {
                                    Text("参战：" + names.joined(separator: "、"))
                                        .font(Theme.caption).foregroundStyle(Theme.ink2)
                                }
                            }
                            WarBalance(map: map, state: state, war: war)
                        }
                        .padding(GiltTokens.Space.cardPadding)
                    }
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    // MARK: - 选国弹窗

    @ViewBuilder
    private func nationPickerSheet(role: PickRole, map: WorldMap, state: GameState, alive: [Int], pair: EnvoyPair) -> some View {
        let excluded = role == .target ? pair.source : -1
        let list = alive.filter { $0 != excluded }
        let selected = role == .target ? pair.target : pair.source
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                SheetHeader(title: role.title, subtitle: "按疆域规模排序，轻点即选", seal: "选")
                Group2 {
                    ForEach(Array(list.enumerated()), id: \.element) { idx, n in
                        let on = n == selected
                        let troops = state.armies.reduce(0) { $1.nation == n && $1.troops > 0 && $1.status != "destroyed" ? $0 + $1.troops : $0 }
                        let color = MilitaryOverview.resolvedNationColor(n, state: state, map: map)
                        let title = MilitaryOverview.resolvedNationName(n, state: state, map: map) ?? "未明"
                        Button {
                            GameFeel.shared.tap()
                            if role == .target { defender = n } else { attacker = n }
                            pickingRole = nil
                        } label: {
                            HStack(spacing: 10) {
                                Capsule(style: .continuous).fill(color).frame(width: 8, height: 30)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(title).font(Theme.section).foregroundStyle(on ? Theme.tealInk : Theme.ink)
                                    Text("\(state.nations[n].provinces) 州 · \(Names.wan(troops)) 兵").font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit()
                                }
                                Spacer()
                                if on {
                                    PhosphorIcon(glyph: .check, size: 15, weight: .fill).foregroundStyle(Theme.seal)
                                }
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(on ? Theme.tealInk.opacity(0.06) : Color.clear)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.giltRow)
                        if idx < list.count - 1 { Divider2() }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            .padding(.bottom, 24)
        }
    }
}
