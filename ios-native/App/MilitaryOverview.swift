import SwiftUI
import LieguojiCore

/// 军情: the war room at a glance, the military page's first tab. What is happening now (armies
/// fighting, besieging, marching, resting), who is strong (the six largest hosts), where to look
/// (sieges and battles: tap to go there), what the armies are made of, the largest armies and the
/// ones in trouble (tap to open). Everything is read from the state already on the phone.
struct MilitaryOverview: View {
    let map: WorldMap
    let state: GameState
    let select: (Int) -> Void
    let flyTo: (Double, Double) -> Void
    /// 名将谱: the commanders who earned a rank in their states' wars.
    var generals: [GeneralEntry] = []
    /// 可选接入 GameModel 以展示时代军制、动员法令与战略核威慑指挥台。
    var model: GameModel? = nil
    var onToast: ((String) -> Void)? = nil
    var onFocusProvince: ((Int) -> Void)? = nil
    var onBattle: ((Int, ProvinceBattleFocus) -> Void)? = nil

    @State private var strategicNation: Int = -1
    @State private var expandedPowerId: Int? = nil
    @State private var visibleSieges = 6
    @State private var siegeNation: Int? = nil
    @State private var visibleContacts = 5
    @State private var visibleBlocked = 5
    @State private var blockedScope: BlockedScope = .all
    @State private var blockedNation: Int? = nil
    @State private var clashNation: Int? = nil

    @Environment(\.drawerSettled) private var drawerSettled
    @State private var openedDetails = false
    @State private var highlights = PanelReading<[GameState.Army], ArmyHighlights>()
    @State private var groupsByArmy = PanelReading<[GameState.Army], [ArmyGroupRow]>()
    @State private var powerRanking = PanelReading<NationRosterSource, [Int]>()
    @State private var clashReport = PanelReading<ClashKey, ClashSummary>()
    @State private var blockedReport = PanelReading<BlockedKey, BlockedSummary>()
    @State private var siegeReport = PanelReading<SiegeKey, SiegeSummary>()

    private struct ClashKey: Equatable {
        let armies: [GameState.Army]
        let contacts: [[Int]]?
        let nationCount: Int
        let nation: Int?
    }
    private struct BlockedKey: Equatable {
        let armies: [GameState.Army]
        let nationCount: Int
        let nation: Int?
        let scope: BlockedScope
    }
    private struct SiegeKey: Equatable {
        let sieges: [GameState.Siege]
        let owners: [Int]
        let provinceCount: Int
        let nationCount: Int
        let nation: Int?
    }

    struct Clash: Identifiable, Equatable {
        let id: String
        let first: Int
        let second: Int
        let x: Double
        let y: Double
    }
    struct ClashParticipant: Identifiable, Equatable {
        let id: Int
        let clashes: Int
        let armies: Int
        let troops: Int
    }
    struct ClashSummary: Equatable {
        let activeNation: Int?
        let participants: [ClashParticipant]
        let clashes: [Clash]
        let totalClashes: Int
        let armyCount: Int
        let troops: Int
    }
    struct SiegeItem: Identifiable, Equatable {
        let province: Int
        let holder: Int
        let remaining: Double
        var id: Int { province }
    }
    struct SiegeSummary {
        let allCount: Int
        let defenders: [Int]
        let counts: [Int: Int]
        let activeNation: Int?
        let items: [SiegeItem]
    }
    struct BlockedArmy: Identifiable, Equatable {
        let id: String
        let index: Int
        let nation: Int
        let province: Int
        let destination: Int?
        let manual: Bool
        let retreating: Bool
        let troops: Int
        let x: Double
        let y: Double
        let note: String?
    }
    enum BlockedScope: Equatable {
        case all, manual, retreat
    }
    struct BlockedNation: Identifiable, Equatable {
        let id: Int
        let count: Int
        let troops: Int
    }
    struct BlockedSummary: Equatable {
        let nations: [BlockedNation]
        let activeNation: Int?
        let total: Int
        let inCountry: Int
        let manualCount: Int
        let retreatCount: Int
        let armies: [BlockedArmy]
        let troops: Int
    }
    struct ArmyListItem: Identifiable, Equatable {
        let id: String
        let armyID: String
        let index: Int
        let nation: Int
    }
    struct ArmyGroupRow: Identifiable { let id: String; let nation: Int; let name: String; let count: Int; let troops: Int; let bonus: Int; let composition: String; let synergy: String }

    private var activeGroups: [ArmyGroupRow] {
        var acc = [String: (nation: Int, name: String, count: Int, troops: Int, bonus: Int, composition: String, synergy: String)]()
        for a in state.armies {
            guard let g = a.armyGroup, !g.isEmpty else { continue }
            let k = "\(a.nation)|\(g)"
            var cur = acc[k] ?? (a.nation, g, 0, 0, a.groupBonus ?? 6, a.groupComposition ?? "", a.groupSynergy ?? "")
            cur.count += 1; cur.troops += a.troops; cur.bonus = max(cur.bonus, a.groupBonus ?? 6)
            if cur.composition.isEmpty, let comp = a.groupComposition { cur.composition = comp }
            if cur.synergy.isEmpty, let syn = a.groupSynergy { cur.synergy = syn }
            acc[k] = cur
        }
        return Array(acc.map { ArmyGroupRow(id: $0.key, nation: $0.value.nation, name: $0.value.name, count: $0.value.count, troops: $0.value.troops, bonus: $0.value.bonus, composition: $0.value.composition, synergy: $0.value.synergy) }
            .sorted { $0.troops != $1.troops ? $0.troops > $1.troops : $0.id < $1.id }.prefix(6))
    }

    static func resolvedNationName(_ n: Int, state: GameState, map: WorldMap) -> String? {
        if state.nations.indices.contains(n),
           let live = state.nations[n].name?.trimmingCharacters(in: .whitespacesAndNewlines),
           !live.isEmpty {
            return live
        }
        if map.meta.nations.indices.contains(n) {
            let fallback = map.meta.nations[n].name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !fallback.isEmpty { return fallback }
        }
        return nil
    }

    static func resolvedNationShortName(_ n: Int, state: GameState, map: WorldMap) -> String {
        guard let full = resolvedNationName(n, state: state, map: map) else { return "无主" }
        let short = MapLayers.stateLabel(full, full: false).trimmingCharacters(in: .whitespacesAndNewlines)
        return short.isEmpty ? full : short
    }

    static func resolvedNationColor(_ n: Int, state: GameState, map: WorldMap) -> Color {
        if state.nations.indices.contains(n),
           let css = state.nations[n].color?.trimmingCharacters(in: .whitespacesAndNewlines),
           !css.isEmpty {
            return Names.color(css)
        }
        if map.meta.nations.indices.contains(n) {
            let css = map.meta.nations[n].color.trimmingCharacters(in: .whitespacesAndNewlines)
            if !css.isEmpty { return Names.color(css) }
        }
        return Theme.ink2
    }

    static func resolveArmyItems(indices: [Int], in armies: [GameState.Army]) -> [ArmyListItem] {
        var out = [ArmyListItem]()
        out.reserveCapacity(indices.count)
        var seen = Set<String>()
        var anonCounter = 0
        for index in indices {
            guard armies.indices.contains(index) else { continue }
            let army = armies[index]
            let trimmed = army.id.trimmingCharacters(in: .whitespacesAndNewlines)
            let key: String
            if !trimmed.isEmpty {
                guard seen.insert(trimmed).inserted else { continue }
                key = trimmed
            } else {
                key = "anon:\(army.nation):\(army.name)#\(anonCounter)"
                anonCounter += 1
            }
            out.append(ArmyListItem(id: key, armyID: trimmed, index: index, nation: army.nation))
        }
        return out
    }

    static func resolveLiveArmyIndex(
        id armyID: String,
        nation: Int,
        fallbackIndex: Int,
        in armies: [GameState.Army]
    ) -> Int? {
        let trimmed = armyID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return armies.firstIndex(where: {
                $0.id == trimmed && $0.nation == nation && $0.troops > 0 && $0.status != "destroyed"
            })
        }
        guard armies.indices.contains(fallbackIndex) else { return nil }
        let candidate = armies[fallbackIndex]
        guard candidate.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              candidate.nation == nation, candidate.troops > 0, candidate.status != "destroyed" else { return nil }
        return fallbackIndex
    }

    private func name(_ n: Int) -> String { Self.resolvedNationShortName(n, state: state, map: map) }
    private func color(_ n: Int) -> Color { Self.resolvedNationColor(n, state: state, map: map) }
    private func place(_ p: Int) -> String { map.meta.provinces.indices.contains(p) ? map.meta.provinces[p].name : "途中" }
    private func destinationPlace(_ destination: Int?) -> String? {
        guard let destination, map.meta.provinces.indices.contains(destination) else { return nil }
        let label = map.meta.provinces[destination].name.trimmingCharacters(in: .whitespacesAndNewlines)
        return label.isEmpty ? nil : label
    }
    /// Native snapshots carry remaining resistance as a fraction. Older
    /// reports may give percentages. Reject records from a previous owner.
    static func sieges(in state: GameState, provinceCount: Int, nation: Int?) -> SiegeSummary {
        var seen = Set<Int>(), all = [SiegeItem]()
        var counts = [Int: Int]()
        for siege in state.sieges {
            guard let live = siege.current(in: state), live.province < provinceCount,
                  seen.insert(live.province).inserted else { continue }
            all.append(SiegeItem(province: live.province, holder: live.nation, remaining: live.progress))
            counts[live.nation, default: 0] += 1
        }
        let active = nation.flatMap { counts[$0] == nil ? nil : $0 }
        let items = all.filter { active == nil || $0.holder == active }.sorted { a, b in
            a.remaining == b.remaining ? a.province < b.province : a.remaining < b.remaining
        }
        let defenders = counts.keys.sorted { a, b in
            let x = counts[a] ?? 0, y = counts[b] ?? 0
            return x == y ? a < b : x > y
        }
        return SiegeSummary(allCount: all.count, defenders: defenders, counts: counts, activeNation: active, items: items)
    }

    static func stillUnderSiege(_ item: SiegeItem, in state: GameState) -> Bool {
        GameState.Siege.active(in: state, province: item.province)?.nation == item.holder
    }

    private func clashPlace(_ a: GameState.Army, _ b: GameState.Army) -> String {
        if a.province == b.province { return place(a.province) }
        let leftPlace = place(a.province), rightPlace = place(b.province)
        return leftPlace == rightPlace ? leftPlace : "\(leftPlace) · \(rightPlace)"
    }

    static func resolveClashes(in state: GameState, limit: Int? = nil) -> [Clash] {
        if let limit, limit <= 0 { return [] }
        guard let contacts = state.contacts, !contacts.isEmpty else { return [] }
        let armies = state.armies
        var out = [Clash]()
        if let limit { out.reserveCapacity(min(contacts.count, limit)) }
        var seen = Set<String>()
        for pair in contacts {
            guard pair.count == 2 else { continue }
            let i = pair[0], j = pair[1]
            guard i != j, armies.indices.contains(i), armies.indices.contains(j) else { continue }
            let rawA = armies[i], rawB = armies[j]
            guard isActiveClashArmy(rawA), isActiveClashArmy(rawB),
                  state.nations.indices.contains(rawA.nation),
                  state.nations.indices.contains(rawB.nation),
                  rawA.nation != rawB.nation, rawA.id != rawB.id else { continue }
            let firstIndex = rawA.nation < rawB.nation ? i : j
            let secondIndex = rawA.nation < rawB.nation ? j : i
            let left = armies[firstIndex], right = armies[secondIndex]
            let midX = Double(left.x) * 0.5 + Double(right.x) * 0.5
            let midY = Double(left.y) * 0.5 + Double(right.y) * 0.5
            guard midX.isFinite, midY.isFinite else { continue }
            let id = clashID(left.id, right.id)
            guard seen.insert(id).inserted else { continue }
            out.append(Clash(id: id, first: firstIndex, second: secondIndex, x: midX, y: midY))
            if let limit, out.count >= limit { break }
        }
        return out
    }

    private static func isActiveClashArmy(_ army: GameState.Army) -> Bool {
        !army.id.isEmpty
            && army.nation >= 0
            && army.troops > 0
            && army.embarked != true
            && army.status != "destroyed"
            && army.status != "retreating"
            && army.x.isFinite
            && army.y.isFinite
    }

    private static func clashID(_ a: String, _ b: String) -> String {
        if a <= b {
            return "\(a.utf8.count):\(a)|\(b)"
        }
        return "\(b.utf8.count):\(b)|\(a)"
    }

    static func summarizeClashes(in state: GameState, nation selectedNation: Int? = nil) -> ClashSummary {
        let allClashes = resolveClashes(in: state)
        guard !allClashes.isEmpty else {
            return ClashSummary(activeNation: nil, participants: [], clashes: [], totalClashes: 0, armyCount: 0, troops: 0)
        }
        let armies = state.armies
        var byNation = [Int: (clashes: Int, armies: Int, troops: Int)]()
        var seen = Set<String>()
        var total = 0
        func count(_ army: GameState.Army) {
            byNation[army.nation, default: (0, 0, 0)].clashes += 1
            guard seen.insert(army.id).inserted else { return }
            byNation[army.nation]?.armies += 1
            byNation[army.nation]?.troops += army.troops
            total += army.troops
        }
        for clash in allClashes {
            count(armies[clash.first])
            count(armies[clash.second])
        }

        let participants = byNation.map { nation, stat in
            ClashParticipant(id: nation, clashes: stat.clashes, armies: stat.armies, troops: stat.troops)
        }
        .sorted { a, b in
            if a.troops != b.troops { return a.troops > b.troops }
            if a.armies != b.armies { return a.armies > b.armies }
            return a.id < b.id
        }

        let activeNation: Int? = selectedNation.flatMap { byNation[$0] != nil ? $0 : nil }
        let filtered: [Clash]
        let armyCount: Int
        let troops: Int
        if let activeNation, let stat = byNation[activeNation] {
            filtered = allClashes.filter {
                armies[$0.first].nation == activeNation || armies[$0.second].nation == activeNation
            }
            armyCount = stat.armies
            troops = stat.troops
        } else {
            filtered = allClashes
            armyCount = seen.count
            troops = total
        }

        return ClashSummary(
            activeNation: activeNation,
            participants: participants,
            clashes: filtered,
            totalClashes: allClashes.count,
            armyCount: armyCount,
            troops: troops
        )
    }

    static func resolveBlockedArmies(in state: GameState) -> [BlockedArmy] {
        var out = [BlockedArmy]()
        var seen = Set<String>()
        for (index, army) in state.armies.enumerated() {
            guard isBlockedArmy(army, in: state) else { continue }
            let x = Double(army.x), y = Double(army.y)
            guard x.isFinite, y.isFinite else { continue }
            guard seen.insert(army.id).inserted else { continue }
            let rawNote = UnitOrderReading(army: army).note?.trimmingCharacters(in: .whitespacesAndNewlines)
            let note = (rawNote?.isEmpty == false) ? rawNote : nil
            out.append(BlockedArmy(
                id: army.id,
                index: index,
                nation: army.nation,
                province: army.province,
                destination: army.destination,
                manual: army.manual,
                retreating: army.status == "retreating",
                troops: army.troops,
                x: x,
                y: y,
                note: note
            ))
        }
        return out.sorted { a, b in
            if a.manual != b.manual { return a.manual && !b.manual }
            if a.troops != b.troops { return a.troops > b.troops }
            if a.nation != b.nation { return a.nation < b.nation }
            return a.id < b.id
        }
    }

    static func summarizeBlockedArmies(in state: GameState, nation: Int?, scope: BlockedScope) -> BlockedSummary {
        let all = resolveBlockedArmies(in: state)
        let groups = Dictionary(grouping: all, by: \.nation)
        let nations = groups.map { id, armies in
            BlockedNation(id: id, count: armies.count, troops: armies.reduce(0) { $0 + $1.troops })
        }.sorted { a, b in
            if a.count != b.count { return a.count > b.count }
            if a.troops != b.troops { return a.troops > b.troops }
            return a.id < b.id
        }
        let active = nation.flatMap { groups[$0] == nil ? nil : $0 }
        let selected = active.flatMap { groups[$0] } ?? all
        let manual = selected.filter(\.manual)
        let retreat = selected.filter(\.retreating)
        let visible: [BlockedArmy]
        switch scope {
        case .all: visible = selected
        case .manual: visible = manual
        case .retreat: visible = retreat
        }
        return BlockedSummary(
            nations: nations, activeNation: active, total: all.count, inCountry: selected.count,
            manualCount: manual.count, retreatCount: retreat.count, armies: visible,
            troops: visible.reduce(0) { $0 + $1.troops }
        )
    }

    private static func isBlockedArmy(_ army: GameState.Army, in state: GameState) -> Bool {
        army.travel == "blocked"
            && !army.id.isEmpty
            && state.nations.indices.contains(army.nation)
            && army.troops > 0
            && army.embarked != true
            && army.status != "fighting"
            && army.status != "destroyed"
            && army.x.isFinite
            && army.y.isFinite
    }
    private var strategicPowers: [Int] {
        state.nations.indices
            .filter { idx in
                state.nations[idx].alive && Self.resolvedNationName(idx, state: state, map: map) != nil
            }
            .sorted {
                let sa = state.nations[$0].compositePower ?? Double(state.nations[$0].troops + state.nations[$0].provinces * 600)
                let sb = state.nations[$1].compositePower ?? Double(state.nations[$1].troops + state.nations[$1].provinces * 600)
                return sa != sb ? sa > sb : $0 < $1
            }
            .prefix(6)
            .map { $0 }
    }

    private func readClashes() -> ClashSummary {
        let key = ClashKey(armies: state.armies, contacts: state.contacts,
                           nationCount: state.nations.count, nation: clashNation)
        return clashReport.read(key) { Self.summarizeClashes(in: state, nation: clashNation) }
    }

    private func readBlockedArmies() -> BlockedSummary {
        let key = BlockedKey(armies: state.armies, nationCount: state.nations.count,
                             nation: blockedNation, scope: blockedScope)
        return blockedReport.read(key) { Self.summarizeBlockedArmies(in: state, nation: blockedNation, scope: blockedScope) }
    }

    private func readSieges() -> SiegeSummary {
        let key = SiegeKey(sieges: state.sieges, owners: state.owners, provinceCount: map.meta.provinces.count,
                           nationCount: state.nations.count, nation: siegeNation)
        return siegeReport.read(key) { Self.sieges(in: state, provinceCount: key.provinceCount, nation: siegeNation) }
    }

    var body: some View {
        // 首屏的围城计数和方略控制直接可用。下方明细只延后首次入场，退场时保留原布局。
        let showDetails = drawerSettled || openedDetails
        let board = highlights.read(state.armies) { ArmyHighlights(state.armies, labels: Names.unit) }
        let powers = board.powers, kinds = board.kinds
        let clashSummary = showDetails ? readClashes() : nil
        let blockedSummary = showDetails ? readBlockedArmies() : nil
        let siegeSummary = readSieges()
        let strongest = board.strongest, troubled = board.troubled
        let counts = board.counts(besieged: siegeSummary.allCount)
        let roster = NationRosterSource(nations: state.nations, metadata: map.meta.nations)
        let stratList = powerRanking.read(roster) { strategicPowers }
        LazyVStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                ForEach(counts, id: \.0) { c in CountTile(title: c.title, value: c.value, hot: c.hot) }
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            if let model, let firstNation = stratList.first {
                let chosen = stratList.contains(strategicNation) ? strategicNation : firstNation
                if stratList.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(stratList, id: \.self) { nid in
                                let on = nid == chosen
                                let shortName = name(nid)
                                Button {
                                    GameFeel.shared.tap()
                                    withAnimation(Motion.tap) { strategicNation = nid }
                                } label: {
                                    HStack(spacing: 5) {
                                        Circle()
                                            .fill(color(nid))
                                            .frame(width: 7.5, height: 7.5)
                                            .overlay(
                                                Circle().stroke(on ? Theme.folioSurface : Color.clear, lineWidth: 1.0)
                                            )
                                        Text(shortName)
                                            .font(Theme.caption)
                                            .foregroundStyle(on ? Theme.tealInk : Theme.ink)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.82)
                                    }
                                    .padding(.horizontal, 10)
                                    .frame(minHeight: 32)
                                    .frame(maxWidth: 132)
                                    .background(on ? Theme.mark : Theme.folioSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(on ? Theme.goldRim : Theme.hairline, lineWidth: on ? 0.95 : 0.7))
                                    .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.giltRow)
                                .accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                        .padding(.horizontal, Theme.Layout.pageInset)
                    }
                }
                StrategicNuclearCard(
                    model: model,
                    map: map,
                    state: state,
                    nation: chosen,
                    alive: state.nations.indices.contains(chosen) && state.nations[chosen].alive,
                    onFocusProvince: { pIdx in
                        if let onFocusProvince {
                            onFocusProvince(pIdx)
                        } else {
                            go(province: pIdx)
                        }
                    },
                    onToast: { msg in onToast?(msg) }
                )
                let curDoc = state.nations.indices.contains(chosen) ? state.nations[chosen].doctrine : nil
                MilitaryDoctrineQuickCard(model: model, nation: chosen, eraRaw: state.historicalEra, currentDoctrine: curDoc, onToast: { msg in onToast?(msg) })
            }

            if !powers.isEmpty {
                let totalPowerTroops = max(1, powers.reduce(0) { $0 + $1.troops })
                SectionLabel("列国兵势")
                Group2 {
                    VStack(spacing: 10) {
                        GiltBarChart(
                            items: powers.enumerated().map { idx, p in
                                GiltBarChartItem(
                                    id: "\(p.id)",
                                    label: String(name(p.id).prefix(3)),
                                    value: Double(p.troops),
                                    displayValue: Names.wan(p.troops),
                                    highlighted: idx == 0
                                )
                            },
                            chartHeight: 78
                        ) { picked in
                            if let pid = Int(picked.id) {
                                withAnimation(GiltMotion.chartUI) {
                                    expandedPowerId = (expandedPowerId == pid) ? nil : pid
                                }
                            }
                        }
                        Divider2()
                        ForEach(powers) { p in
                            let pct = Int((Double(p.troops) * 100.0 / Double(totalPowerTroops)).rounded())
                            let avg = p.armies > 0 ? p.troops / p.armies : 0
                            ShareBar(
                                color: color(p.id),
                                title: name(p.id),
                                value: Names.wan(p.troops) + " · \(p.armies) 军",
                                share: Double(p.troops) / Double(max(1, powers[0].troops)),
                                tags: ["占比 \(pct)%", "\(p.armies) 支军团", "均编 \(Names.wan(avg))"],
                                expanded: expandedPowerId == p.id,
                                onTap: {
                                    GameFeel.shared.tap()
                                    withAnimation(Motion.metadataSpring) {
                                        expandedPowerId = (expandedPowerId == p.id) ? nil : p.id
                                    }
                                }
                            )
                        }
                    }
                    .padding(GiltTokens.Space.cardPadding)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }

            let groups = showDetails ? groupsByArmy.read(state.armies) { activeGroups } : []
            if !groups.isEmpty {
                SectionLabel("天下集团军群（同战区协同作战）")
                Group2 {
                    ForEach(Array(groups.enumerated()), id: \.element.id) { idx, grp in
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(color(grp.nation)).frame(width: 8, height: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text("\(name(grp.nation)) · \(grp.name)").font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.8)
                                    PaperTag(text: "总协同+\(grp.bonus)%", color: Theme.goldDeep, size: 10)
                                }
                                Text("\(grp.count) 支军团\(grp.composition.isEmpty ? "" : "（\(grp.composition)）")\(grp.synergy.isEmpty ? "" : " · \(grp.synergy)")")
                                    .font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit().lineLimit(2)
                            }
                            Spacer(minLength: 4)
                            Text(Names.wan(grp.troops)).font(Theme.section).foregroundStyle(Theme.ink).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        if idx < groups.count - 1 { Divider2() }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }

            if siegeSummary.allCount > 0 { siegeSection(siegeSummary) }

            if let clashSummary, !clashSummary.clashes.isEmpty {
                SectionLabel("两军交锋")
                Group2 {
                    clashControls(clashSummary)
                    Divider2()
                    let pageLimit = (clashNation != nil && clashSummary.activeNation == nil) ? 5 : visibleContacts
                    let shown = clashSummary.clashes.prefix(pageLimit)
                    ForEach(shown) { c in
                        clashRow(c)
                        if c.id != shown.last?.id { Divider2() }
                    }
                    if clashSummary.clashes.count > 5 {
                        let more = clashSummary.clashes.count > pageLimit
                        listControl(more ? "再看交锋 · 已列 \(shown.count) / \(clashSummary.clashes.count) 组" : "收起交锋名单") {
                            visibleContacts = more ? pageLimit + 5 : 5
                        }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }

            if let blockedSummary, blockedSummary.total > 0 {
                SectionLabel("行程受阻 · \(blockedSummary.armies.count) 支 · \(Names.wan(blockedSummary.troops)) 人")
                Group2 {
                    blockedControls(blockedSummary)
                    Divider2()
                    if blockedSummary.armies.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(blockedScope == .retreat ? "当前范围内没有撤退受阻的军团。" : "当前范围内没有亲控受阻的军团。")
                                .font(Theme.label)
                                .foregroundStyle(Theme.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                            Button {
                                GameFeel.shared.tap()
                                blockedNation = nil
                                blockedScope = .all
                                visibleBlocked = 5
                            } label: {
                                Text("恢复查看全部受阻")
                                    .font(Theme.label)
                                    .foregroundStyle(Theme.tealInk)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: GiltTokens.Space.minTouch)
                                    .background(
                                        Theme.folioSurface,
                                        in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                                            .stroke(Theme.goldRim, lineWidth: 0.85)
                                    )
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.giltRow)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        let shown = blockedSummary.armies.prefix(visibleBlocked)
                        ForEach(shown) { item in
                            blockedRow(item)
                            if item.id != shown.last?.id { Divider2() }
                        }
                        if blockedSummary.armies.count > 5 {
                            let more = blockedSummary.armies.count > visibleBlocked
                            listControl(more ? "再看受阻 · 已列 \(shown.count) / \(blockedSummary.armies.count) 支" : "收起受阻名单") {
                                visibleBlocked = more ? visibleBlocked + 5 : 5
                            }
                        }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }

            if !kinds.isEmpty {
                SectionLabel("天下兵种")
                Group2 {
                    VStack(spacing: 9) {
                        ForEach(kinds) { k in
                            ShareBar(color: Theme.ink2, title: k.id, value: Names.wan(k.troops), share: Double(k.troops) / Double(max(1, kinds[0].troops)))
                        }
                    }
                    .padding(GiltTokens.Space.cardPadding)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }

            if !generals.isEmpty {
                SectionLabel("战神谱（在阵活将实时加持全军）")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Array(generals.prefix(10))) { g in
                            let live = (g.active ?? !g.fallen) && !g.fallen
                            Group2 {
                                VStack(alignment: .leading, spacing: 7) {
                                    HStack(spacing: 7) {
                                        let gCul = (state.nations.indices.contains(g.nation) ? state.nations[g.nation].culture : nil)
                                            ?? (map.meta.nations.indices.contains(g.nation) ? map.meta.nations[g.nation].culture : nil)
                                        let gArt: UIImage? = g.fallen ? BundleArt.fallenBanner(for: gCul) : (live && (g.rank == "军神" || g.rank == "上将军") ? BundleArt.warCrest(for: gCul) : BundleArt.victoryBanner(for: gCul))
                                        ArtEmblem(image: gArt, size: 30, fallback: .military)
                                            .opacity(g.fallen ? 0.65 : 1.0)
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 4) {
                                                Text(g.name).font(Theme.body).foregroundStyle(g.fallen ? Theme.ink2 : Theme.ink).lineLimit(1)
                                                if let ep = g.epithet, !ep.isEmpty {
                                                    PaperTag(text: ep, color: live ? Theme.gold : Theme.ink2, size: 10)
                                                }
                                            }
                                            HStack(spacing: 4) {
                                                RoundedRectangle(cornerRadius: 2, style: .continuous).fill(color(g.nation)).frame(width: 7, height: 7)
                                                Text(name(g.nation)).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1)
                                                Text("· \(live ? "在阵加持" : g.fallen ? "将星已陨" : "解甲归田")")
                                                    .font(Theme.kai(10))
                                                    .foregroundStyle(live ? Theme.jade : Theme.ink2)
                                            }
                                        }
                                        Spacer(minLength: 2)
                                    }
                                    if let sk = g.skill, !sk.isEmpty {
                                        HStack(spacing: 5) {
                                            PaperTag(text: sk, color: live ? Theme.jade : Theme.ink2, size: 10)
                                            if let note = g.skillNote, !note.isEmpty {
                                                Text(note).font(Theme.kai(10)).foregroundStyle(Theme.ink2).lineLimit(1)
                                            }
                                        }
                                    }
                                    if let buff = g.buff, !buff.isEmpty {
                                        Text(buff)
                                            .font(Theme.kai(11))
                                            .foregroundStyle(live ? Theme.seal : Theme.ink2)
                                            .lineLimit(1)
                                            .padding(.horizontal, 8).padding(.vertical, 3.5)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background((live ? Theme.seal : Theme.ink2).opacity(0.08), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                                    }
                                    HStack(spacing: 6) {
                                        Text("战功 \(Int(g.merit))").font(Theme.caption).foregroundStyle(Theme.seal).monospacedDigit()
                                        Spacer()
                                        Text("拓 \(g.gained) 州 · \(g.months)月").font(Theme.kai(11)).foregroundStyle(Theme.ink2).monospacedDigit()
                                    }
                                }
                                .padding(14)
                                .frame(width: 220, alignment: .leading)
                            }
                        }
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
            }

            if !strongest.isEmpty {
                SectionLabel("最强之军")
                armyList(strongest)
            }
            if !troubled.isEmpty {
                SectionLabel("合围、断粮与溃退")
                armyList(troubled)
            }
            if state.armies.isEmpty {
                Text("天下无兵").font(Theme.body).foregroundStyle(Theme.ink2).padding(.horizontal, 22)
            }
        }
        .onChange(of: drawerSettled, initial: true) { _, ready in
            if ready { openedDetails = true }
        }
        .onChange(of: clashSummary?.activeNation) { _, live in
            if live == nil, clashNation != nil {
                clashNation = nil
                visibleContacts = 5
            }
        }
        .onChange(of: model?.worldEpoch) { _, _ in resetMilitarySelection() }
        .onChange(of: model?.worldID) { _, _ in resetMilitarySelection() }
        .onChange(of: siegeSummary.activeNation) { _, live in
            if live == nil { siegeNation = nil }
            visibleSieges = 6
        }
        .onChange(of: siegeSummary.items.count <= 6) { _, small in
            if small { visibleSieges = 6 }
        }
        .onChange(of: blockedSummary?.activeNation) { _, live in
            if live == nil { blockedNation = nil }
            visibleBlocked = 5
        }
        .onChange(of: blockedSummary?.total == 0) { _, empty in
            if empty {
                blockedNation = nil
                blockedScope = .all
                visibleBlocked = 5
            }
        }
        .onChange(of: (blockedSummary?.armies.count ?? 0) <= 5) { _, compact in
            if compact && visibleBlocked != 5 {
                visibleBlocked = 5
            }
        }
    }

    private func resetMilitarySelection() {
        strategicNation = -1
        expandedPowerId = nil
        siegeNation = nil
        visibleSieges = 6
        clashNation = nil
        visibleContacts = 5
        blockedNation = nil
        blockedScope = .all
        visibleBlocked = 5
    }

    @ViewBuilder
    private func siegeSection(_ summary: SiegeSummary) -> some View {
        SectionLabel("围城 \(summary.items.count) 处 · 城防由低到高")
        Group2 {
            if summary.defenders.count > 1 || summary.activeNation != nil {
                GameMenuButton(
                    title: "按守方筛选围城",
                    seal: "城",
                    rowStyle: true,
                    actions: {
                        var list: [GameDialogAction] = [
                            .normal("全部守方 · \(summary.allCount) 处", selected: siegeNation == nil) {
                                siegeNation = nil
                                visibleSieges = 6
                            }
                        ]
                        list.append(contentsOf: summary.defenders.map { nation in
                            .normal("\(country(nation)) · \(summary.counts[nation] ?? 0) 处", selected: siegeNation == nation) {
                                siegeNation = nation
                                visibleSieges = 6
                            }
                        })
                        return list
                    }
                ) {
                    HStack(spacing: 6) {
                        if let nation = summary.activeNation {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(color(nation)).frame(width: 7, height: 12)
                            Text(country(nation))
                        } else {
                            Text("全部守方 · \(summary.defenders.count) 国")
                        }
                        Spacer(minLength: 0)
                        Text("按守方查看")
                        InkIcon(glyph: .chevronDown, size: 13, weight: 1.7)
                    }
                    .font(Theme.label)
                    .foregroundStyle(Theme.tealInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                    .padding(.horizontal, 14)
                    .contentShape(Rectangle())
                }
                Divider2()
            }
            let shown = summary.items.prefix(visibleSieges)
            ForEach(shown) { item in
                siegeRow(item)
                if item.id != shown.last?.id { Divider2() }
            }
            if summary.items.count > 6 {
                let more = visibleSieges < summary.items.count
                listControl(more ? "再看围城 · 已列 \(shown.count) / \(summary.items.count) 处" : "收起围城名单") {
                    visibleSieges = more ? visibleSieges + 6 : 6
                }
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    private func siegeRow(_ item: SiegeItem) -> some View {
        let world = model?.worldID, epoch = model?.worldEpoch
        let visit: (Bool) -> Void = { showBattle in
            if let model {
                guard world == model.worldID, epoch == model.worldEpoch else { return }
                guard let latest = model.state, Self.stillUnderSiege(item, in: latest) else {
                    onToast?("围城已经解除或守方有变，请查看最新军情")
                    return
                }
            }
            if showBattle { onBattle?(item.province, .siege(holder: item.holder)) }
            else { go(province: item.province) }
        }
        return VStack(alignment: .leading, spacing: 0) {
            Button { visit(false) } label: {
                SiegeRow(place: place(item.province), holder: country(item.holder),
                         color: color(item.holder), share: item.remaining)
            }
            .buttonStyle(.giltRow)
            .accessibilityHint("在地图查看这座被围的城")
            if onBattle != nil {
                MilitaryBattleLink(place: place(item.province)) { visit(true) }
                    .padding(.horizontal, 14)
            }
        }
    }

    private func filterBlocked(_ scope: BlockedScope) {
        GameFeel.shared.tap()
        blockedScope = scope
        visibleBlocked = 5
    }

    @ViewBuilder
    private func blockedFilterChoices(_ summary: BlockedSummary, fixedText: Bool) -> some View {
        blockedFilterButton(title: "全部 \(summary.inCountry)", selected: blockedScope == .all, fixedText: fixedText) {
            filterBlocked(.all)
        }
        blockedFilterButton(title: "亲控 \(summary.manualCount)", selected: blockedScope == .manual, fixedText: fixedText) {
            filterBlocked(.manual)
        }
        blockedFilterButton(title: "撤退 \(summary.retreatCount)", selected: blockedScope == .retreat, fixedText: fixedText) {
            filterBlocked(.retreat)
        }
    }

    private func blockedControls(_ summary: BlockedSummary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if summary.nations.count > 1 || summary.activeNation != nil {
                GameMenuButton(
                    title: "按国家筛选滞留军团",
                    seal: "军",
                    rowStyle: true,
                    actions: {
                        var list: [GameDialogAction] = [
                            .normal("所有国家 · \(summary.total) 支", selected: blockedNation == nil) {
                                blockedNation = nil
                                visibleBlocked = 5
                            }
                        ]
                        list.append(contentsOf: summary.nations.map { entry in
                            .normal("\(country(entry.id)) · \(entry.count) 支 · \(entry.troops.formatted()) 人", selected: blockedNation == entry.id) {
                                blockedNation = entry.id
                                visibleBlocked = 5
                            }
                        })
                        return list
                    }
                ) {
                    HStack(spacing: 6) {
                        if let nation = summary.activeNation {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(color(nation)).frame(width: 7, height: 12)
                            Text(country(nation))
                        } else {
                            Text("所有国家 · \(summary.nations.count) 国")
                        }
                        Spacer(minLength: 0)
                        Text("按国查看")
                        InkIcon(glyph: .chevronDown, size: 13, weight: 1.7)
                    }
                    .font(Theme.label)
                    .foregroundStyle(Theme.tealInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                    .contentShape(Rectangle())
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { blockedFilterChoices(summary, fixedText: true) }
                VStack(spacing: 8) { blockedFilterChoices(summary, fixedText: false) }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func blockedFilterButton(
        title: String,
        selected: Bool,
        fixedText: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(Theme.label)
                .foregroundStyle(selected ? Theme.tealInk : Theme.ink)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .fixedSize(horizontal: fixedText, vertical: false)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                .background(
                    selected ? Theme.mark : Theme.folioSurface,
                    in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                        .stroke(selected ? Theme.goldRim : Theme.hairline, lineWidth: selected ? 0.95 : 0.7)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func clashControls(_ summary: ClashSummary) -> some View {
        let allSelected = summary.activeNation == nil
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    clashNation = nil
                    visibleContacts = 5
                } label: {
                    Text("全部")
                        .font(Theme.label)
                        .foregroundStyle(allSelected ? Theme.tealInk : Theme.ink)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(
                            allSelected ? Theme.mark : Theme.folioSurface,
                            in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                                .stroke(allSelected ? Theme.goldRim : Theme.hairline, lineWidth: allSelected ? 0.95 : 0.7)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.giltRow)
                .accessibilityAddTraits(allSelected ? .isSelected : [])

                GameMenuButton(
                    title: "按参战国筛选两军交锋",
                    seal: "战",
                    rowStyle: true,
                    actions: {
                        var list: [GameDialogAction] = [
                            .normal("全部交锋 · \(summary.totalClashes) 组", selected: clashNation == nil) {
                                clashNation = nil
                                visibleContacts = 5
                            }
                        ]
                        list.append(contentsOf: summary.participants.map { p in
                            .normal("\(country(p.id)) · \(p.clashes) 组 · \(p.armies) 军 · \(p.troops.formatted()) 人", selected: clashNation == p.id) {
                                clashNation = p.id
                                visibleContacts = 5
                            }
                        })
                        return list
                    }
                ) {
                    HStack(spacing: 6) {
                        if let nid = summary.activeNation {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(color(nid))
                                .frame(width: 7, height: 12)
                            Text(country(nid))
                                .font(Theme.label)
                                .foregroundStyle(Theme.tealInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        } else {
                            Text("参战国 · \(summary.participants.count) 国")
                                .font(Theme.label)
                                .foregroundStyle(Theme.ink)
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        Spacer(minLength: 4)
                        InkIcon(glyph: .chevronDown, size: 13, weight: 1.8)
                            .foregroundStyle(allSelected ? Theme.ink2 : Theme.tealInk)
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .background(
                        allSelected ? Theme.folioSurface : Theme.mark,
                        in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                            .stroke(allSelected ? Theme.hairline : Theme.goldRim, lineWidth: allSelected ? 0.7 : 0.95)
                    )
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("按参战国筛选两军交锋")
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if let nid = summary.activeNation {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(color(nid))
                            .frame(width: 5, height: 14)
                    }
                    Text(clashSummaryHeadline(summary))
                        .font(Theme.body)
                        .foregroundStyle(Theme.ink)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(clashSummaryDetail(summary))
                    .font(Theme.label)
                    .foregroundStyle(Theme.ink2)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func clashSummaryHeadline(_ summary: ClashSummary) -> String {
        if let nid = summary.activeNation {
            return "\(country(nid))本方 · \(summary.armyCount) 军 · \(summary.troops.formatted()) 人"
        }
        return "实际参战 \(summary.armyCount) 军 · \(summary.troops.formatted()) 人"
    }

    private func clashSummaryDetail(_ summary: ClashSummary) -> String {
        if summary.activeNation != nil {
            return "参与 \(summary.clashes.count) 组交锋 · 仅计所选国本方"
        }
        return "全部 \(summary.clashes.count) 组交锋 · 共 \(summary.participants.count) 国参战"
    }

    private func country(_ n: Int) -> String {
        Self.resolvedNationName(n, state: state, map: map) ?? "归属未明"
    }
    private func listControl(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Theme.body).foregroundStyle(Theme.tealInk)
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
    }
    private func go(province: Int) {
        guard map.meta.provinces.indices.contains(province) else { return }
        flyTo(Double(map.meta.provinces[province].x), Double(map.meta.provinces[province].y))
    }
    /// Re-resolve the two participants only on tap. The frame may have
    /// reordered the roster or replaced a nearby engagement since layout.
    static func liveClash(_ a: GameState.Army, _ b: GameState.Army, in state: GameState) -> Clash? {
        let key = clashID(a.id, b.id)
        guard let pair = resolveClashes(in: state).first(where: { $0.id == key }) else { return nil }
        let left = state.armies[pair.first], right = state.armies[pair.second]
        guard left.id == a.id, left.nation == a.nation, right.id == b.id, right.nation == b.nation else { return nil }
        return pair
    }

    private func clashRow(_ pair: Clash) -> some View {
        let a = state.armies[pair.first], b = state.armies[pair.second]
        let world = model?.worldID, epoch = model?.worldEpoch
        return ClashRow(left: a, leftNation: country(a.nation), leftColor: color(a.nation),
                        right: b, rightNation: country(b.nation), rightColor: color(b.nation),
                        place: clashPlace(a, b),
                        canReadBattle: onBattle != nil && map.meta.provinces.indices.contains(a.province)
                            && map.meta.provinces.indices.contains(b.province),
                        localPlace: place(a.province), farPlace: place(b.province)) { choice in
            let latest: GameState
            if let model {
                guard world == model.worldID, epoch == model.worldEpoch, let frame = model.state else { return }
                latest = frame
            } else {
                latest = state
            }
            guard let live = Self.liveClash(a, b, in: latest) else {
                onToast?("交锋已结束或参战军团有变化，请查看最新军情")
                return
            }
            switch choice {
            case .locate: flyTo(live.x, live.y)
            case .left: select(live.first)
            case .right: select(live.second)
            case .battle, .opposite:
                let p = choice == .opposite ? b.province : a.province
                guard latest.armies[live.first].province == a.province,
                      latest.armies[live.second].province == b.province,
                      latest.owners.indices.contains(a.province), latest.owners.indices.contains(b.province),
                      map.meta.provinces.indices.contains(p) else {
                    onToast?("交锋地点已有变化，请查看最新军情")
                    return
                }
                onBattle?(p, .contact(a.id, b.id))
            }
        }
    }

    enum BlockedChoice { case position, destination, detail }

    /// 日推进后只认同一支仍在受阻的军团。去向变化时，旧目的地入口随即失效。
    static func blockedIndex(_ item: BlockedArmy, choice: BlockedChoice, in state: GameState) -> Int? {
        var match: Int?
        for (index, army) in state.armies.enumerated() where army.id == item.id {
            guard match == nil, army.nation == item.nation, isBlockedArmy(army, in: state) else { return nil }
            if case .destination = choice {
                guard let destination = item.destination, army.destination == destination else { return nil }
            }
            match = index
        }
        return match
    }

    private func blockedRow(_ item: BlockedArmy) -> some View {
        let world = model?.worldID, epoch = model?.worldEpoch
        return BlockedArmyRow(
            army: state.armies[item.index], nation: country(item.nation), color: color(item.nation),
            place: place(item.province), destination: destinationPlace(item.destination),
            manual: item.manual, retreating: item.retreating, note: item.note
        ) { choice in
            let latest: GameState
            if let model {
                guard world == model.worldID, epoch == model.worldEpoch, let frame = model.state else { return }
                latest = frame
            } else {
                latest = state
            }
            guard let index = Self.blockedIndex(item, choice: choice, in: latest) else {
                onToast?("军团或行程已有变化，请查看最新军情")
                return
            }
            let army = latest.armies[index]
            switch choice {
            case .position:
                flyTo(Double(army.x), Double(army.y))
            case .detail:
                select(index)
            case .destination:
                guard let target = army.destination, map.meta.provinces.indices.contains(target) else { return }
                let province = map.meta.provinces[target]
                let x = Double(province.x), y = Double(province.y)
                guard x.isFinite, y.isFinite else { return }
                if let onFocusProvince { onFocusProvince(target) } else { flyTo(x, y) }
            }
        }
    }

    private func selectArmy(id armyID: String, nation: Int, fallbackIndex: Int) {
        let trimmed = armyID.trimmingCharacters(in: .whitespacesAndNewlines)
        if let model {
            if !trimmed.isEmpty {
                guard let live = model.resolveArmy(id: trimmed, fallback: nil),
                      live.army.nation == nation else {
                    onToast?("这支军团已变动或离场，名单正在更新")
                    return
                }
                select(live.index)
                return
            }
            guard let liveArmies = model.state?.armies, state.armies.indices.contains(fallbackIndex),
                  let idx = Self.resolveLiveArmyIndex(id: "", nation: nation, fallbackIndex: fallbackIndex, in: liveArmies),
                  liveArmies[idx].name == state.armies[fallbackIndex].name else {
                onToast?("这支军团已变动或离场，名单正在更新")
                return
            }
            select(idx)
            return
        }
        guard let idx = Self.resolveLiveArmyIndex(id: trimmed, nation: nation, fallbackIndex: fallbackIndex, in: state.armies) else {
            return
        }
        select(idx)
    }
    private func armyList(_ rows: [Int]) -> some View {
        let items = Self.resolveArmyItems(indices: rows, in: state.armies)
        let world = model?.worldID, epoch = model?.worldEpoch
        return Group2 {
            ForEach(items) { item in
                Button {
                    guard model?.worldID == world, model?.worldEpoch == epoch else { return }
                    selectArmy(id: item.armyID, nation: item.nation, fallbackIndex: item.index)
                } label: {
                    ArmyRow(map: map, army: state.armies[item.index], liveTint: color(item.nation))
                }
                .buttonStyle(.giltRow)
                if item.id != items.last?.id { Divider2() }
            }
        }
        .padding(.horizontal, 16)
    }
}

struct CountTile: View {
    let title: String
    let value: Int
    let hot: Bool
    var body: some View {
        Group2 {
            VStack(spacing: 3) {
                Text("\(value)").font(Theme.kai(22)).foregroundStyle(hot ? Theme.seal : Theme.ink).monospacedDigit().lineLimit(1)
                Text(title).font(Theme.label).foregroundStyle(Theme.ink2).lineLimit(1)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 12).padding(.horizontal, 8)
        }
    }
}

/// A named bar: the name and the figure on one line, the share as a bar under them.
/// v38.6.4 支持 `stacked-metadata` 欠阻尼弹簧标签展开（平时叠放不挤占国名，轻点展开兵力占比/军团/均编明细）。
private struct ShareBar: View {
    let color: Color
    let title: String
    let value: String
    let share: Double
    var tags: [String] = []
    var expanded: Bool = false
    var onTap: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 10, height: 10)
                Text(title).font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 6)
                if !tags.isEmpty && !expanded {
                    HStack(spacing: -5) {
                        ForEach(0..<min(3, tags.count), id: \.self) { i in
                            Circle()
                                .fill(i == 0 ? color.opacity(0.75) : Theme.ink2.opacity(0.28 + Double(i) * 0.12))
                                .frame(width: 7, height: 7)
                                .overlay(Circle().stroke(Theme.paperLight, lineWidth: 1))
                        }
                    }
                    .padding(.trailing, 2)
                }
                EditorialValueText(value, size: 13.5, color: Theme.ink2)
            }
            InkBar(fraction: share, color: color.opacity(0.9), track: Theme.ink.opacity(0.08), height: 6)
            if expanded && !tags.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(tags.enumerated()), id: \.offset) { idx, tag in
                        Text(tag)
                            .font(Theme.numeral(10.8))
                            .foregroundStyle(idx == 0 ? Theme.tealInk : Theme.ink2)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(
                                idx == 0 ? Theme.tealInk.opacity(0.09) : Theme.wash.opacity(0.65),
                                in: Capsule(style: .continuous)
                            )
                    }
                    Spacer(minLength: 0)
                }
                .padding(.top, 2)
                .transition(.opacity.combined(with: .move(edge: .trailing)))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onTap?() }
    }
}

private struct MilitaryBattleLink: View {
    let place: String
    var border = false
    let visit: () -> Void

    var body: some View {
        Button(action: visit) {
            HStack(spacing: 6) {
                InkIcon(glyph: .war, size: 15, weight: 1.75)
                Text(border ? "查看\(place)一侧的州界交锋" : "查看本州战况与战报")
                    .font(Theme.label)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                InkIcon(glyph: .chevronRight, size: 13, weight: 1.7)
            }
            .foregroundStyle(Theme.tealInk)
            .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
        .accessibilityLabel(border ? "查看\(place)一侧的州界交锋" : "查看\(place)战况与战报")
    }
}

private struct SiegeRow: View {
    let place: String
    let holder: String
    let color: Color
    let share: Double
    var body: some View {
        HStack(spacing: 10) {
            Capsule(style: .continuous).fill(color).frame(width: 8, height: 34)
            VStack(alignment: .leading, spacing: 5) {
                Text(place).font(Theme.section).foregroundStyle(Theme.ink)
                Text("\(holder)守城 · 城防剩余 \(Int((share * 100).rounded()))%")
                    .font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                InkBar(fraction: share, color: Theme.tealInk, track: Theme.hairline, height: 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            InkIcon(glyph: .locate, size: 16, weight: 1.75).foregroundStyle(Theme.tealInk)
        }
        .padding(.horizontal, 14).padding(.vertical, 10).contentShape(Rectangle())
    }
}

/// One of the roll: rank, name, state, months in command, provinces won, merit.
private struct GeneralRow: View {
    let entry: GeneralEntry
    let state: String
    let color: Color
    private var service: String {
        let months: String = "统兵 " + String(entry.months) + " 月"
        let land: String = "拓地 " + String(entry.gained) + " 州"
        return [state, months, land].joined(separator: " · ")
    }
    var body: some View {
        HStack(spacing: 10) {
            PaperTag(text: entry.rank, color: entry.fallen ? Theme.ink2 : Theme.seal)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.name).font(Theme.section).foregroundStyle(entry.fallen ? Theme.ink2 : Theme.ink).lineLimit(1)
                    if entry.fallen { Text("已故").font(Theme.caption).foregroundStyle(Theme.ink2) }
                }
                HStack(spacing: 5) {
                    Circle().fill(color).frame(width: 8, height: 8)
                    Text(service).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 1) {
                Text(String(Int(entry.merit))).font(Theme.section).foregroundStyle(Theme.ink).monospacedDigit()
                Text("战功").font(Theme.caption).foregroundStyle(Theme.ink2)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
    }
}

private struct ClashRow: View {
    let left: GameState.Army
    let leftNation: String
    let leftColor: Color
    let right: GameState.Army
    let rightNation: String
    let rightColor: Color
    let place: String

    let canReadBattle: Bool
    let localPlace: String
    let farPlace: String
    enum Choice: Equatable { case locate, left, right, battle, opposite }
    let activate: (Choice) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { activate(.locate) } label: {
                HStack(spacing: 8) {
                    InkIcon(glyph: .war, size: 16).foregroundStyle(Theme.goldDeep)
                    Text(place).font(Theme.section).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    InkIcon(glyph: .locate, size: 16, weight: 1.75).foregroundStyle(Theme.tealInk)
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.giltRow)
            .accessibilityLabel("定位交锋地点，\(place)")
            participant(left, nation: leftNation, color: leftColor, choice: .left)
            participant(right, nation: rightNation, color: rightColor, choice: .right)
            if canReadBattle {
                if left.province != right.province {
                    MilitaryBattleLink(place: localPlace, border: true) { activate(.battle) }
                    MilitaryBattleLink(place: farPlace, border: true) { activate(.opposite) }
                } else {
                    MilitaryBattleLink(place: place) { activate(.battle) }
                }
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 14).padding(.vertical, 4)
    }

    private func participant(_ army: GameState.Army, nation: String, color: Color, choice: Choice) -> some View {
        Button { activate(choice) } label: {
            HStack(alignment: .center, spacing: 8) {
                RoundedRectangle(cornerRadius: 2, style: .continuous).fill(color).frame(width: 5, height: 34)
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(nation) · \(army.name)").font(Theme.body).foregroundStyle(Theme.ink)
                    Text(measures(army)).font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit()
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                InkIcon(glyph: .chevronRight, size: 15, weight: 1.7).foregroundStyle(Theme.tealInk)
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
        .accessibilityHint("查看这支参战军团的详情")
    }

    private func measures(_ army: GameState.Army) -> String {
        var parts = ["\(army.troops.formatted()) 人"]
        if let tier = army.equipTier { parts.append("装备 \(tier) 阶") }
        if let power = army.effectivePower, power.isFinite, let value = Int(exactly: power.rounded()) {
            parts.append("战力 \(value.formatted())")
        }
        return parts.joined(separator: " · ")
    }
}

private struct BlockedArmyRow: View {
    let army: GameState.Army
    let nation: String
    let color: Color
    let place: String
    let destination: String?
    let manual: Bool
    let retreating: Bool
    let note: String?
    let activate: (MilitaryOverview.BlockedChoice) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    private var stackActions: Bool { typeSize >= .xxLarge }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            actions
            if let destination {
                Button { activate(.destination) } label: {
                    HStack(spacing: 6) {
                        InkIcon(glyph: .locate, size: 15, weight: 1.75)
                        Text("查看目的州郡 · \(destination)")
                            .font(Theme.label)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Theme.tealInk)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.giltRow)
                .accessibilityHint("定位原计划前往的州郡，不会更改军令")
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        if stackActions {
            VStack(alignment: .leading, spacing: 0) {
                locateButton
                Divider2()
                detailRowButton
            }
        } else {
            HStack(alignment: .center, spacing: 0) {
                locateButton
                Rectangle()
                    .fill(Theme.hairline)
                    .frame(width: 1, height: 36)
                detailTrailingButton
            }
        }
    }

    private var locateButton: some View {
        Button { activate(.position) } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    InkIcon(glyph: .locate, size: 15, weight: 1.75)
                        .foregroundStyle(Theme.tealInk)
                    Text(place)
                        .font(Theme.section)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                HStack(alignment: .top, spacing: 8) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(color)
                        .frame(width: 5, height: 32)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(nation) · \(army.name)")
                            .font(Theme.body)
                            .foregroundStyle(Theme.ink)
                        statusLine
                        if let note {
                            Text(note)
                                .font(Theme.label)
                                .foregroundStyle(Theme.ink2)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.leading, 14)
            .padding(.trailing, stackActions ? 14 : 10)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
        .accessibilityLabel("在地图定位\(nation)\(army.name)")
    }

    @ViewBuilder
    private var statusLine: some View {
        let troopsText = Text("\(army.troops.formatted()) 人")
            .font(Theme.label)
            .foregroundStyle(Theme.ink2)
            .monospacedDigit()
        if manual || retreating {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    troopsText.fixedSize()
                    if manual { PaperTag(text: "亲控", color: Theme.tealInk, size: 10) }
                    if retreating { PaperTag(text: "撤退受阻", color: Theme.seal, size: 10) }
                }
                VStack(alignment: .leading, spacing: 4) {
                    troopsText
                    HStack(spacing: 6) {
                        if manual { PaperTag(text: "亲控", color: Theme.tealInk, size: 10) }
                        if retreating { PaperTag(text: "撤退受阻", color: Theme.seal, size: 10) }
                    }
                }
            }
        } else {
            troopsText
        }
    }

    private var detailTrailingButton: some View {
        Button { activate(.detail) } label: {
            VStack(spacing: 4) {
                InkIcon(glyph: .command, size: 15, weight: 1.75)
                Text("军团详情")
                    .font(Theme.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(Theme.tealInk)
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .frame(minWidth: 68, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
        .accessibilityLabel("打开\(nation)\(army.name)军团详情")
        .accessibilityHint("进入军团页面修改命令")
    }

    private var detailRowButton: some View {
        Button { activate(.detail) } label: {
            HStack(spacing: 6) {
                InkIcon(glyph: .command, size: 15, weight: 1.75)
                Text("打开军团详情")
                    .font(Theme.body)
                Spacer(minLength: 0)
                InkIcon(glyph: .chevronRight, size: 13, weight: 1.8)
            }
            .foregroundStyle(Theme.tealInk)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
        .accessibilityLabel("打开\(nation)\(army.name)军团详情")
        .accessibilityHint("进入军团页面修改命令")
    }
}

/// v8.0.0 军务总览快捷「军事学说与战场战法」指挥卡：支持玩家即时切换闪电战/大纵深/持久游击/航母机动/狼群等八大学说。
private struct MilitaryDoctrineQuickCard: View {
    @ObservedObject var model: GameModel
    let nation: Int
    let eraRaw: String?
    var currentDoctrine: String? = nil
    var onToast: ((String) -> Void)? = nil

    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var selectedId: String = ""
    @State private var activeNation: Int? = nil
    @State private var activeEpoch: Int? = nil
    @State private var activeEra: HistoricalEra? = nil
    @State private var pendingDoctrineId: String? = nil
    @State private var requestGeneration: UInt64 = 0

    private var resolvedEra: HistoricalEra {
        HistoricalEra(rawValue: eraRaw ?? "") ?? .medieval
    }

    private var specs: [MilitaryDoctrines.Spec] {
        MilitaryDoctrines.allSpecs(for: resolvedEra)
    }

    private var eraSubtitle: String {
        switch resolvedEra {
        case .antiquity, .medieval: return "奇正·坚壁·游击·舟师"
        case .gunpowder: return "线列·炮群·奇袭·帆舰"
        case .ww1: return "堑壕·炮幕·风暴·潜艇"
        case .ww2, .modern: return "闪电战·大纵深·游击·海空"
        }
    }

    private var matchesContext: Bool {
        activeNation == nation && activeEpoch == model.worldEpoch && activeEra == resolvedEra
    }

    private var isSubmitting: Bool {
        pendingDoctrineId != nil && matchesContext
    }

    private var effectiveSelectedId: String {
        if matchesContext && !selectedId.isEmpty {
            return selectedId
        }
        return Self.resolveSelectedDoctrineId(doctrine: currentDoctrine, specs: specs)
    }

    private static func resolveSelectedDoctrineId(
        doctrine: String?,
        specs: [MilitaryDoctrines.Spec]
    ) -> String {
        if let doc = doctrine?.trimmingCharacters(in: .whitespacesAndNewlines), !doc.isEmpty {
            if let match = specs.first(where: { $0.id.rawValue == doc || $0.name == doc || $0.shortTag == doc }) {
                return match.id.rawValue
            }
            return doc
        }
        return specs.first?.id.rawValue ?? ""
    }

    private func liveDoctrine(for targetNation: Int) -> String? {
        if let live = model.state, live.nations.indices.contains(targetNation) {
            return live.nations[targetNation].doctrine
        }
        return targetNation == nation ? currentDoctrine : nil
    }

    private func syncActiveDoctrine(for targetNation: Int) {
        activeNation = targetNation
        activeEpoch = model.worldEpoch
        activeEra = resolvedEra
        selectedId = Self.resolveSelectedDoctrineId(
            doctrine: liveDoctrine(for: targetNation),
            specs: specs
        )
    }

    private func resetForContextChange(targetNation: Int) {
        requestGeneration &+= 1
        pendingDoctrineId = nil
        syncActiveDoctrine(for: targetNation)
    }

    private func selectDoctrine(_ sp: MilitaryDoctrines.Spec) {
        guard !isSubmitting else { return }
        GameFeel.shared.tap()
        let confirmedBefore = effectiveSelectedId
        let reqEpoch = model.worldEpoch
        let reqNation = nation
        let reqEra = resolvedEra
        let reqSpecs = specs
        let reqDoctrine = sp.id.rawValue
        let reqName = sp.name

        requestGeneration &+= 1
        let token = requestGeneration
        activeNation = reqNation
        activeEpoch = reqEpoch
        activeEra = reqEra
        selectedId = confirmedBefore
        pendingDoctrineId = reqDoctrine

        Task { @MainActor in
            guard reqEpoch == model.worldEpoch, requestGeneration == token else { return }
            let err = await model.setMilitaryDoctrine(nation: reqNation, doctrineId: reqDoctrine)
            guard reqEpoch == model.worldEpoch,
                  activeEpoch == reqEpoch,
                  activeNation == reqNation,
                  activeEra == reqEra,
                  requestGeneration == token else { return }
            pendingDoctrineId = nil
            if let err {
                selectedId = Self.resolveSelectedDoctrineId(
                    doctrine: liveDoctrine(for: reqNation),
                    specs: reqSpecs
                )
                onToast?(err)
            } else {
                selectedId = reqDoctrine
                onToast?("已切换军事学说：\(reqName)")
            }
        }
    }

    private func doctrineRows(columns: Int) -> [[MilitaryDoctrines.Spec]] {
        let step = max(1, columns)
        guard !specs.isEmpty else { return [] }
        return stride(from: 0, to: specs.count, by: step).map { start in
            Array(specs[start..<min(start + step, specs.count)])
        }
    }

    private func headerTitle(fixedText: Bool) -> some View {
        HStack(spacing: 6) {
            InkIcon(glyph: .military, size: 14, weight: 1.8).foregroundStyle(Theme.ink2)
            Text("军事学说 · 战术切换")
                .font(Theme.serif(14.5))
                .foregroundStyle(Theme.ink)
                .lineLimit(fixedText ? 1 : 2)
                .fixedSize(horizontal: fixedText, vertical: !fixedText)
        }
    }

    @ViewBuilder
    private func doctrineGrid(columns: Int, fixedText: Bool) -> some View {
        let rows = doctrineRows(columns: columns)
        let hSpacing: CGFloat = columns >= 3 ? 6 : 7
        VStack(spacing: 7) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: hSpacing) {
                    ForEach(row, id: \.id) { sp in
                        doctrineButton(sp, columns: columns, fixedText: fixedText)
                    }
                }
            }
        }
    }

    private func doctrineButton(_ sp: MilitaryDoctrines.Spec, columns: Int, fixedText: Bool) -> some View {
        let on = effectiveSelectedId == sp.id.rawValue
        let pending = isSubmitting && pendingDoctrineId == sp.id.rawValue
        let compact = columns >= 3
        let statsText = compact
            ? "×\(String(format: "%.2f", sp.marchSpeedMult)) 攻+\(Int(sp.attackBonusPct))%"
            : "速×\(String(format: "%.2f", sp.marchSpeedMult)) · 攻+\(Int(sp.attackBonusPct))%"
        let strokeColor: Color = on ? Theme.goldRim : (pending ? Theme.tealInk.opacity(0.65) : Theme.hairline)

        return Button {
            selectDoctrine(sp)
        } label: {
            HStack(spacing: compact ? 4 : 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(sp.shortTag)
                        .font(Theme.serif(compact ? 12.6 : 13))
                        .foregroundStyle(on || pending ? Theme.tealInk : Theme.ink)
                        .lineLimit(fixedText ? 1 : 2)
                        .fixedSize(horizontal: fixedText, vertical: !fixedText)
                    Text(statsText)
                        .font(Theme.numeral(compact ? 10.2 : 10.8))
                        .foregroundStyle(on ? Theme.ink : Theme.ink2)
                        .monospacedDigit()
                        .lineLimit(fixedText ? 1 : 2)
                        .fixedSize(horizontal: fixedText, vertical: !fixedText)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if pending {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(Theme.tealInk)
                } else if on {
                    Circle().fill(Theme.teal).frame(width: 4.5, height: 4.5)
                }
            }
            .padding(.horizontal, compact ? 8 : 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
            .background(
                on ? Theme.mark : Theme.folioSurface,
                in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                    .stroke(strokeColor, lineWidth: (on || pending) ? 1.0 : 0.7)
            )
            .contentShape(Rectangle())
            .opacity(isSubmitting && !pending && !on ? 0.68 : 1.0)
        }
        .buttonStyle(PressStyle())
        .disabled(isSubmitting)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityValue(pending ? "切换中" : (on ? "当前生效" : ""))
    }

    var body: some View {
        Group2 {
            VStack(alignment: .leading, spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        headerTitle(fixedText: true)
                        Spacer(minLength: 6)
                        Text(eraSubtitle)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        headerTitle(fixedText: false)
                        Text(eraSubtitle)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if typeSize.isAccessibilitySize {
                    doctrineGrid(columns: 1, fixedText: false)
                } else if typeSize >= .xxLarge {
                    ViewThatFits(in: .horizontal) {
                        doctrineGrid(columns: 2, fixedText: true)
                        doctrineGrid(columns: 1, fixedText: false)
                    }
                } else if specs.count == 3 {
                    ViewThatFits(in: .horizontal) {
                        doctrineGrid(columns: 3, fixedText: true)
                        doctrineGrid(columns: 2, fixedText: true)
                        doctrineGrid(columns: 1, fixedText: false)
                    }
                } else {
                    ViewThatFits(in: .horizontal) {
                        doctrineGrid(columns: 2, fixedText: true)
                        doctrineGrid(columns: 1, fixedText: false)
                    }
                }
            }
            .padding(GiltTokens.Space.cardPadding)
        }
        .padding(.horizontal, Theme.Layout.pageInset)
        .onAppear { syncActiveDoctrine(for: nation) }
        .onChange(of: nation) { _, newNation in resetForContextChange(targetNation: newNation) }
        .onChange(of: model.worldEpoch) { _, _ in resetForContextChange(targetNation: nation) }
        .onChange(of: resolvedEra) { _, _ in resetForContextChange(targetNation: nation) }
        .onChange(of: currentDoctrine) { _, _ in syncActiveDoctrine(for: nation) }
    }
}
