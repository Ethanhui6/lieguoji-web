import SwiftUI
import CoreText
import ImageIO
import UniformTypeIdentifiers
import LieguojiCore

/// 由同一帧的军团位置与目的地判断进度。接到任务、渡海中与实际到岸分开显示。
struct HarbourActivity {
    private struct Key: Hashable {
        let nation: Int
        let province: Int
    }
    private var movement: [Key: Int] = [:]
    private var crews = Set<Int>()
    private var openPorts = Set<Int>()

    init(_ state: GameState?) {
        guard let state, let ports = state.ports, ports.contains(where: { $0.owner != $0.occupier }) else { return }
        for port in ports where port.owner == port.occupier && port.blockaded != true {
            openPorts.insert(port.owner)
        }
        for a in state.armies where a.troops > 0 && a.status != "destroyed" {
            if a.province >= 0 && a.embarked != true {
                movement[Key(nation: a.nation, province: a.province)] = 3
            }
            if let dst = a.destination, dst >= 0, a.travel == "moving" {
                let k = Key(nation: a.nation, province: dst)
                movement[k] = max(movement[k] ?? 0, a.embarked == true ? 2 : 1)
            } else if !a.manual && a.status == "idle" && a.embarked != true {
                crews.insert(a.nation)
            }
        }
    }

    func status(_ port: GameState.Port) -> String? {
        guard port.occupier >= 0, port.owner != port.occupier else { return nil }
        switch movement[Key(nation: port.occupier, province: port.province)] {
        case 3: return "已有军团在岸"
        case 2: return "军团正在渡海"
        case 1: return "军团正在前往"
        default: break
        }
        if port.value < 15 { return "港口控制尚未稳定" }
        if let status = port.landingStatus { return status }
        if !openPorts.contains(port.occupier) { return "暂无本国出发港" }
        if !crews.contains(port.occupier) { return "等待可派军团" }
        return "尚未收到登陆指令"
    }
}

struct ArmyRow: View {
    let map: WorldMap; let army: GameState.Army
    var liveTint: Color? = nil
    static let duties = ["attacking": "主攻", "supporting": "回援", "guarding": "把守", "staging": "集结", "converging": "汇合"]
    static func dest(_ map: WorldMap, _ a: GameState.Army) -> String {
        guard let d = a.destination, d >= 0, d < map.meta.provinces.count else { return "" }
        return " → " + map.meta.provinces[d].name
    }
    /// Who commands the army: a player order, an AI expedition (voyages mission phase), or army AI.
    static func command(_ a: GameState.Army) -> String {
        if a.manual { return "玩家军令" }
        let phases = ["assembling": "集结", "outbound": "出航", "returning": "返航"]
        if let m = a.mission, !m.isEmpty { return "AI 远征 · \(phases[m] ?? m)" }
        return "AI 自主调度"
    }
    var body: some View {
        let tint = liveTint ?? (map.meta.nations.indices.contains(army.nation) ? Names.color(map.meta.nations[army.nation].color) : Theme.ink2)
        HStack(spacing: 10) {
            UnitMark(unit: army.embarked == true ? "Transport" : army.unit, color: tint)
                .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(army.name)
                        .font(Theme.serif(15.5))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)
                        .layoutPriority(2)
                    if let br = army.branchLabel, !br.isEmpty {
                        PaperTag(text: br, color: Theme.ink2, size: 10.5).fixedSize()
                    } else {
                        PaperTag(text: Echelon.name(troops: army.troops, culture: map.meta.nations.indices.contains(army.nation) ? map.meta.nations[army.nation].culture : ""), color: Theme.ink2, size: 10.5).fixedSize()
                    }
                    if let duty = army.duty.flatMap({ Self.duties[$0] }) {
                        PaperTag(text: duty, color: Theme.tealInk, size: 10.5).fixedSize()
                    }
                    if let tier = army.equipTier, tier >= 1 {
                        PaperTag(text: "T\(tier)", color: tier >= 5 ? Theme.goldDeep : Theme.jade, size: 10.0).fixedSize()
                    }
                    if let tactic = army.tacticTag, !tactic.isEmpty {
                        PaperTag(text: tactic, color: Theme.jade, size: 10.0).fixedSize()
                    }
                }
                let grpPrefix = army.armyGroup.map { "\($0) · " } ?? ""
                let cmdPrefix = army.commander.flatMap { $0.isEmpty ? nil : "\($0)统率 · " } ?? ""
                Text("\(cmdPrefix)\(grpPrefix)\(Names.unit[army.unit] ?? army.unit) · \(map.meta.provinces.indices.contains(army.province) ? map.meta.provinces[army.province].name : "途中") · \(Names.status(army.status))\(Self.dest(map, army))")
                    .font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                EditorialValueText(Names.wan(army.troops), size: 15.5, color: Theme.ink)
                if let eff = army.effectivePower, eff > 0, army.troops > 0 {
                    let mult = eff / Double(army.troops)
                    if abs(mult - 1.0) >= 0.15 {
                        Text("战力 \(Names.wan(Int(eff.rounded())))")
                            .font(Theme.sans(10))
                            .foregroundStyle(mult >= 1.2 ? Theme.goldDeep : Theme.ink2)
                            .monospacedDigit()
                    }
                }
            }
            PhosphorIcon(glyph: .chevronRight, size: 13, weight: .light)
                .foregroundStyle(Theme.ink2.opacity(0.68))
        }
        .padding(.horizontal, 4).padding(.vertical, 12).contentShape(Rectangle())
    }
}

/// 当时的地名直接来自签发记录。后来改名或更换地图都不能改变这两项。
struct ArmyOrderReceipt: Decodable, Equatable {
    let day: Int?
    let tick: Int?
    let source: String?
    let action: String?
    let from: String?
    let to: String?
    let reason: String?
    let targetId: String?

    private func text(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }

    func recorded(by currentDay: Int) -> Bool {
        if let day, day < 0 || day > currentDay { return false }
        return [source, action, from, to, reason].contains { text($0) != nil }
    }

    var stamp: String {
        day.map { "第 \($0) 日" } ?? "日期未记载"
    }

    var title: String {
        let sources = ["player": "玩家亲令", "coordination": "协同调度", "auto": "自主调度",
                       "merge": "整编调度", "retreat": "撤退调度"]
        let actions = ["move": "行军", "retreat": "撤退", "hold": "停止行军", "merge": "向友军靠拢"]
        if source == "retreat", action == "retreat" { return "撤退调度" }
        return (source.flatMap { sources[$0] } ?? "来源未记载") + " · "
            + (action.flatMap { actions[$0] } ?? "指令未记载")
    }

    func targets(proposal: Bool) -> String {
        let original = "原目标　" + (text(from) ?? "未记载")
        if action == "hold" { return original }
        return original + "\n" + (proposal ? "拟前往　" : "新目标　") + (text(to) ?? "未记载")
    }

    var explanation: String { text(reason) ?? "缘由未记载" }
}

/// 仅取同一份回执的末六道，按签发顺序倒排。同日同刻仍保留引擎顺序。
private struct ArmyOrderBook {
    let orders: [ArmyOrderReceipt]
    let rejection: ArmyOrderReceipt?
    let observationNotice: String?
    /// 服务返回空（仍在当前世界与军团内）即加载失败，与旧档未附记录分开。
    let failed: Bool
    /// 与 orders 一一对应。同日多道才标“同日第几道”，序号按签发先后，不用推演刻数。
    let marks: [String?]
    let hidden: Int

    init(_ service: ArmyService?, day: Int) {
        let all = (service?.orders ?? []).reversed().filter { $0.recorded(by: day) }
        orders = all.prefix(UnitOrderLedger.maxChanges).map { $0 }
        hidden = all.count - orders.count
        marks = orders.indices.map { index in
            guard let date = all[index].day else { return nil }
            let same = all.filter { $0.day == date }.count
            guard same > 1 else { return nil }
            return "同日第 \(all[index...].filter { $0.day == date }.count) 道，共 \(same) 道"
        }
        rejection = service?.lastRejection.flatMap { $0.recorded(by: day) ? $0 : nil }
        failed = service == nil
        observationNotice = service != nil && service?.orders == nil ? "这个存档没有保存军令履历。" : nil
    }
}

/// 同名军团或同一剧本重开，均隔离上次展开、加载和履历。不得按数组位置回退。
struct ArmyRecordScope: Hashable {
    let world: UUID
    let epoch: Int
    let id: String
    let active: Bool

    @MainActor init(_ model: GameModel, _ id: String) {
        world = model.worldID
        epoch = model.worldEpoch
        self.id = id
        active = model.phase == .playing && !model.replayActive
    }

    @MainActor private func valid(_ model: GameModel) -> Bool {
        !Task.isCancelled && active && !id.isEmpty && self == Self(model, id)
            && model.resolveArmy(id: id, fallback: nil) != nil
    }

    @MainActor func load(_ model: GameModel, receive: (ArmyService?) -> Void) async {
        guard valid(model) else { return }
        let record = await model.armyRecord(id)
        guard valid(model) else { return }
        receive(record)
    }
}

/// 收起时只读当前说明。军团展开后查真实军令，未携带军令的旧档和舰队只列出观察。
@MainActor private struct OrderExplanation: View {
    private struct Observation: Equatable {
        let session: UnitOrderLedger.Session
        let reading: UnitOrderReading
        let active: Bool
    }
    let model: GameModel
    private let observed: Observation
    private let receiveDay: Int
    private let receiveDate: String
    private let summaryTitle: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false
    @State private var rows: [UnitOrderLedger.Change] = []
    @State private var book: ArmyOrderBook?
    @State private var attempt = 0

    private struct Refresh: Equatable {
        let observation: Observation
        let period: Int
        let attempt: Int
    }

    init(model: GameModel, reading: UnitOrderReading, summaryTitle: String? = nil) {
        self.model = model
        self.summaryTitle = summaryTitle
        receiveDay = model.state?.day ?? 0
        receiveDate = model.state?.pureDateText ?? ""
        observed = Observation(
            session: .init(world: model.worldID, epoch: model.worldEpoch),
            reading: reading, active: model.phase == .playing && !model.replayActive
        )
    }

    private var headerText: String {
        summaryTitle ?? observed.reading.headline
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                if !expanded { book = nil }
                withAnimation(reduceMotion ? nil : Motion.fade) { expanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    PhosphorIcon(glyph: .chronicle, size: 17, weight: .light).foregroundStyle(Theme.tealInk)
                    Text(headerText)
                        .font(Theme.body).foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.leading)
                        .lineLimit(expanded ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    PhosphorIcon(glyph: .chevronDown, size: 15, weight: .light)
                        .rotationEffect(.degrees(expanded ? 180 : 0)).foregroundStyle(Theme.ink2)
                }
                .frame(minHeight: GiltTokens.Space.minTouch).contentShape(Rectangle())
            }
            .buttonStyle(.giltStandard)
            .accessibilityLabel(Text("调度说明，" + headerText))
            .accessibilityValue(Text(expanded ? "已展开" : "已收起"))
            .accessibilityHint(Text(expanded ? "收起调度记录" : "展开调度记录"))
            .accessibilityIdentifier(observed.reading.key.kind == .army ? "army.orderChanges" : "fleet.orderChanges")
            if expanded { details.transition(.opacity) }
        }
        .onAppear {
            if ShotTour.on, observed.reading.key.kind == .army, ShotTour.inspectionArmy == observed.reading.key.id {
                expanded = true
            }
        }
        .onChange(of: observed, initial: true) { old, now in
            if old.session != now.session || old.reading.key != now.reading.key || old.active != now.active {
                expanded = false
                book = nil
                attempt = 0
                rows = []
            }
            guard now.active, model.phase == .playing, !model.replayActive,
                  model.worldID == now.session.world, model.worldEpoch == now.session.epoch,
                  model.state != nil else {
                rows = []
                return
            }
            rows = model.unitOrderLedger.receive(now.reading, session: now.session, day: receiveDay,
                                                 date: receiveDate, province: province)
        }
    }

    private func province(_ index: Int) -> String? {
        guard let map = model.map, map.meta.provinces.indices.contains(index) else { return nil }
        return map.meta.provinces[index].name
    }

    private var details: some View {
        let reading = observed.reading
        return VStack(alignment: .leading, spacing: 8) {
            Text(reading.targetTitle + "　" + reading.targetName(province))
                .font(Theme.body).foregroundStyle(Theme.ink)
            if !observed.active {
                Text("只读回看，不计入本局调度变化。")
            } else if reading.key.kind == .army {
                let scope = ArmyRecordScope(model, reading.key.id)
                // 状态或目标变化立即重查，无变化沿用履历的半月刷新间隔。
                armyHistory
                    .task(id: Refresh(observation: observed, period: receiveDay / 15, attempt: attempt)) {
                        guard scope.world == observed.session.world, scope.epoch == observed.session.epoch else { return }
                        await scope.load(model) { service in
                            let result = ArmyOrderBook(service, day: model.state?.day ?? receiveDay)
                            book = result
                            if ShotTour.on, ShotTour.inspectionArmy == scope.id, service != nil {
                                ShotTour.receivedOrders = result.orders.count
                            }
                        }
                    }
            } else {
                observations
            }
        }
        .font(Theme.label).foregroundStyle(Theme.ink2)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var armyHistory: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let book {
                if book.failed {
                    Text("暂时无法读取军令记录。")
                    Button {
                        GameFeel.shared.tap()
                        self.book = nil
                        attempt &+= 1
                    } label: {
                        Text("重试读取").font(Theme.body).foregroundStyle(Theme.tealInk)
                            .frame(minWidth: GiltTokens.Space.minTouch, maxWidth: .infinity,
                                   minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltStandard)
                    .accessibilityIdentifier("army.orderHistory.retry")
                    observations
                } else if let notice = book.observationNotice {
                    Text(notice)
                    observations
                } else {
                    Text("最近生效的军令").font(Theme.section).foregroundStyle(Theme.ink)
                    if book.orders.isEmpty {
                        Text("尚无已生效的军令。")
                    } else {
                        Text("新令在前，按下令时的目标与缘由记载。" + (book.hidden > 0
                             ? "仅列最近 \(book.orders.count) 道，另有 \(book.hidden) 道较早记录未显示。" : ""))
                            .font(Theme.caption)
                        ForEach(book.orders.indices, id: \.self) { index in
                            Divider2()
                            receipt(book.orders[index], proposal: false, mark: book.marks[index])
                        }
                    }
                }
                if let proposal = book.rejection {
                    Divider2()
                    DisclosureGroup {
                        receipt(proposal, proposal: true)
                    } label: {
                        Text("最近未采纳的提案").font(Theme.body).foregroundStyle(Theme.ink)
                            .frame(minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                    }
                    .tint(Theme.tealInk)
                    .accessibilityIdentifier("army.lastRejection")
                }
            } else {
                Text("正在读取军令记录…")
            }
        }
        .accessibilityIdentifier("army.orderHistory")
    }

    private func receipt(_ order: ArmyOrderReceipt, proposal: Bool, mark: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(mark.map { order.stamp + " · " + $0 } ?? order.stamp)
                .font(Theme.label).foregroundStyle(Theme.tealInk)
            Text(order.title).font(Theme.body).foregroundStyle(Theme.ink)
            Text(order.targets(proposal: proposal)).font(Theme.body).foregroundStyle(Theme.ink)
            Text((proposal ? "未采纳原因　" : "当时缘由　") + order.explanation)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private var observations: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("本次观察").font(Theme.section).foregroundStyle(Theme.ink)
            Text("仅记查看详情时的变化，日期为观察日。重开或读档后清空。").font(Theme.caption)
            if rows.isEmpty { Text("暂未观察到变化。") }
            ForEach(rows) { row in
                Divider2()
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.date).font(Theme.label).foregroundStyle(Theme.tealInk)
                    Text(row.differences.joined(separator: "\n")).font(Theme.body).foregroundStyle(Theme.ink)
                    if let before = row.previousNote { Text("此前说明　" + before) }
                    Text(row.note.map { "当时说明　" + $0 } ?? "当时缘由未记录。")
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// 关注只保护本队建制。状态来自当前世界的命令回执，不在本地推断是否已整编。
private struct UnitWatchControl: View {
    let name: String
    let watched: Bool
    let send: @MainActor (Bool) async -> (ok: Bool, message: String)
    @State private var sending = false
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                guard !sending else { return }
                sending = true
                failure = nil
                GameFeel.shared.tap()
                Task { @MainActor in
                    defer { sending = false }
                    let result = await send(!watched)
                    if !result.ok {
                        failure = result.message.isEmpty ? "未能更改关注，请重试。" : result.message
                    }
                    GameFeel.shared.notify(result.ok ? .success : .error)
                }
            } label: {
                HStack(spacing: 10) {
                    PhosphorIcon(glyph: .star, size: 18, weight: watched ? .fill : .light)
                        .foregroundStyle(watched ? Theme.tealInk : Theme.ink2)
                    Text(sending ? "提交中" : (watched ? "已关注" : "关注本队"))
                        .font(Theme.body).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    Text("保留建制，不参与自动整编")
                        .font(Theme.label).foregroundStyle(Theme.ink2)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
                .frame(minHeight: GiltTokens.Space.minTouch)
                .background(watched ? Theme.mark : Theme.wash,
                            in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.giltStandard)
            .disabled(sending)
            .accessibilityLabel(Text((watched ? "取消关注" : "关注") + name))
            .accessibilityValue(Text(watched ? "已关注" : "未关注"))
            .accessibilityHint("关注可避免自动整编，不改变指挥权。")
            if let failure {
                Text(failure).font(Theme.label).foregroundStyle(Theme.ink)
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }
}

private struct InspectArmyOrders: ViewModifier {
    let enabled: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if enabled {
            ScrollViewReader { reader in
                content.task {
                    do { try await Task.sleep(nanoseconds: 350_000_000) } catch { return }
                    reader.scrollTo("army-dispatch", anchor: .top)
                }
            }
        } else {
            content
        }
    }
}

/// 优先读当前对局的实时国名、国色与文化，再回落开局地图资料，兼容新立国。
private enum LiveNationLookup {
    static func detail(_ name: String?, _ unit: String, _ status: String) -> String {
        [name ?? "", unit, status].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private static func clean(_ raw: String?) -> String? {
        guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    static func name(_ index: Int, state: GameState?, map: WorldMap) -> String? {
        if let nations = state?.nations, nations.indices.contains(index),
           let live = clean(nations[index].name) {
            return live
        }
        if map.meta.nations.indices.contains(index),
           let opening = clean(map.meta.nations[index].name) {
            return opening
        }
        return nil
    }

    static func color(_ index: Int, state: GameState?, map: WorldMap) -> Color {
        if let nations = state?.nations, nations.indices.contains(index),
           let live = clean(nations[index].color) {
            return Names.color(live)
        }
        if map.meta.nations.indices.contains(index),
           let opening = clean(map.meta.nations[index].color) {
            return Names.color(opening)
        }
        return Theme.ink2
    }

    static func culture(_ index: Int, state: GameState?, map: WorldMap) -> String? {
        if let nations = state?.nations, nations.indices.contains(index),
           let live = clean(nations[index].culture) {
            return live
        }
        if map.meta.nations.indices.contains(index),
           let opening = clean(map.meta.nations[index].culture) {
            return opening
        }
        return nil
    }
}

/// 军团详情（重做版）：军牌 + 四格核心指标 + 三页签（军令调度 / 整编队伍 / 履历战绩），整编队伍一触即达不再深埋底部。
struct ArmySheet: View {
    @ObservedObject var model: GameModel
    let army: Int
    var armyId: String? = nil
    var openCarrier: ((String) -> Void)? = nil
    var openBattleArmy: ((Int) -> Void)? = nil
    var say: (String) -> Void = { _ in }
    var locate: () -> Void = {}
    let onMarch: () -> Void
    let onHalt: () -> Void
    var onRetreat: () -> Void = {}
    var onClose: () -> Void = {}
    @Environment(\.drawerSettled) private var drawerSettled
    @Environment(\.inSidePanel) private var inSidePanel
    @Environment(\.hasBackBar) private var hasBackBar
    @Environment(\.sidePanelClose) private var sidePanelClose

    private enum Tab: String, CaseIterable {
        case orders = "军令调度"
        case reorganize = "整编队伍"
        case service = "履历战绩"
    }

    private struct ArmyScope: Hashable {
        let world: UUID
        let epoch: Int
        let id: String
        let nation: Int
        let anonymousIndex: Int?
    }

    private struct PendingCommand: Equatable {
        let scope: ArmyScope
        let token: UUID
        let removesArmy: Bool
    }

    private struct CommandResult {
        let ok: Bool
        let message: String?
    }

    @State private var tab: Tab = .orders
    private enum ArmyEditor: String, Identifiable {
        case merge, rename
        var id: String { rawValue }
    }
    @State private var armyEditor: ArmyEditor?
    @State private var disbanding = false
    @State private var newName = ""
    @State private var troopsText = ""
    @State private var unit = ""
    @State private var morale = 100.0
    @State private var syncedScope: ArmyScope?
    @State private var editorSyncedScope: ArmyScope?
    @State private var pendingCommand: PendingCommand?
    @State private var latestToken: UUID?
    @State private var autoRenameBranch = true

    static let units = UnitKinds.kinds.map { ($0.key, $0.name) }

    private struct RosterKey: Equatable {
        let scope: ArmyScope
        let index: Int
        let culture: String
        let stateRevision: UInt64
    }

    @State private var designation = PanelReading<RosterKey, String>()
    @State private var mergeAvailable = PanelReading<RosterKey, Bool>()
    @State private var battleReading = PanelReading<RosterKey, ProvinceBattleSnapshot>()

    /// 同一军团通常仍在原下标。重排时按稳定 ID 查找，已离场时不能继承旧下标的新部队。
    private func resolve(in armies: [GameState.Army]) -> Int? {
        if let armyId, !armyId.isEmpty {
            if armies.indices.contains(army), armies[army].id == armyId { return army }
            return armies.firstIndex { $0.id == armyId }
        }
        return armies.indices.contains(army) ? army : nil
    }

    private static func canMerge(_ other: GameState.Army, into army: GameState.Army) -> Bool {
        army.troops > 0 && army.status != "fighting" && army.status != "destroyed"
            && other.troops > 0 && other.status != "destroyed" && !other.id.isEmpty
            && other.province == army.province && other.province >= 0 && other.nation == army.nation
            && other.id != army.id && other.status != "fighting"
    }

    /// 按将领姓名从 HotPack v7 `GeneralPortraits/` 加载高清名将肖像徽章（无则自然回落至兵徽）。
    private static let portraitKeys: [(match: String, file: String)] = [
        ("古德里安", "guderian"), ("曼施坦因", "manstein"), ("隆美尔", "rommel"), ("邓尼茨", "donitz"),
        ("莫德尔", "model"), ("龙德施泰特", "rundstedt"), ("朱可夫", "zhukov"), ("罗科索夫斯基", "rokossovsky"),
        ("华西列夫斯基", "vasilevsky"), ("科涅夫", "konev"), ("斯大林", "stalin"), ("山本五十六", "yamamoto"),
        ("南云", "nagumo"), ("山下奉文", "yamashita"), ("裕仁", "hirohito"), ("东条英机", "tojo"),
        ("尼米兹", "nimitz"), ("麦克阿瑟", "macarthur"), ("艾森豪威尔", "eisenhower"), ("巴顿", "patton"),
        ("哈尔西", "halsey"), ("蒙哥马利", "montgomery"), ("丘吉尔", "churchill"), ("戴高乐", "degaulle"),
        ("薛岳", "xueyue"), ("彭德怀", "pengdehuai"), ("粟裕", "suyu"), ("林彪", "linbiao"),
        ("刘伯承", "liubocheng"), ("白崇禧", "baichongxi"), ("李宗仁", "lizongren"), ("孙立人", "sunliren"),
        ("张学良", "zhangxueliang"), ("蒋介石", "chiang"), ("毛泽东", "mao"), ("诸葛亮", "zhugeliang"),
        ("周瑜", "zhouyu"), ("曹操", "caocao"), ("关羽", "guanyu"), ("白起", "baiqi"),
        ("李靖", "lijing"), ("岳飞", "yuefei"), ("织田信长", "oda"), ("武田信玄", "takeda"),
        ("上杉谦信", "uesugi"), ("拿破仑", "napoleon"), ("威灵顿", "wellington"), ("库图佐夫", "kutuzov"),
    ]
    /// 48 点徽章先使用兵徽占位。读取及缩图不占用面板首帧。
    private struct CommanderBadge: View {
        let commander: String?
        let unit: String
        let tint: Color
        @AppStorage("hotpack.installedVersion") private var packVersion = 0
        @Environment(\.drawerSettled) private var drawerSettled
        @State private var loaded: (key: String, image: UIImage)?
        private static let cache: NSCache<NSString, UIImage> = {
            let c = NSCache<NSString, UIImage>()
            c.countLimit = 32
            c.totalCostLimit = 3 * 1024 * 1024
            return c
        }()

        var body: some View {
            let file = commander.flatMap { name in ArmySheet.portraitKeys.first { name.contains($0.match) }?.file }
            let key = "\(packVersion)/\(file ?? "")"
            // A warm badge belongs to the first frame. Read an uncached
            // portrait only once this sheet owns a settled presentation.
            let image = loaded?.key == key ? loaded?.image : Self.cache.object(forKey: key as NSString)
            Group {
                if let image {
                    Image(uiImage: image)
                        .resizable().interpolation(.high).scaledToFill()
                        .frame(width: 48, height: 48)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(tint, lineWidth: 2))
                } else {
                    UnitMark(unit: unit, color: tint)
                }
            }
            .frame(width: 48, height: 48)
            .task(id: drawerSettled ? key : nil) {
                guard drawerSettled, let file, image == nil, !Task.isCancelled else { return }
                let decode = Task.detached(priority: .utility) { () -> UIImage? in
                    guard !Task.isCancelled, let url = HotPackManager.resourceURL(name: "gen_\(file)", ext: "png", subdirectory: "GeneralPortraits"),
                          let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
                    let options: [CFString: Any] = [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: 160,
                        kCGImageSourceShouldCacheImmediately: true
                    ]
                    guard !Task.isCancelled,
                          let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
                    return UIImage(cgImage: cg)
                }
                let decoded = await withTaskCancellationHandler {
                    await decode.value
                } onCancel: {
                    decode.cancel()
                }
                guard let decoded, let cg = decoded.cgImage else { return }
                // A completed thumbnail is reusable even if the row has left.
                Self.cache.setObject(decoded, forKey: key as NSString, cost: cg.bytesPerRow * cg.height)
                guard !Task.isCancelled else { return }
                loaded = (key, decoded)
            }
        }
    }

    var body: some View {
        let resolved: (map: WorldMap, state: GameState, index: Int, army: GameState.Army)? = {
            guard let map = model.map, let state = model.state, let armyIndex = resolve(in: state.armies),
                  state.armies[armyIndex].troops > 0, state.armies[armyIndex].status != "destroyed" else {
                return nil
            }
            return (map: map, state: state, index: armyIndex, army: state.armies[armyIndex])
        }()
        let currentScope = resolved.map {
            ArmyScope(
                world: model.worldID,
                epoch: model.worldEpoch,
                id: $0.army.id,
                nation: $0.army.nation,
                anonymousIndex: $0.army.id.isEmpty ? $0.index : nil
            )
        }

        Group {
            if let resolved, let scope = currentScope {
                let map = resolved.map
                let state = resolved.state
                let armyIndex = resolved.index
                let armies = state.armies
                let a = resolved.army
                let sending = isSending(for: scope)
                let openingNation = map.meta.nations.indices.contains(a.nation) ? map.meta.nations[a.nation] : nil
                let livePolity = state.nations.indices.contains(a.nation) ? state.nations[a.nation].polity : nil
                let nationName = LiveNationLookup.name(a.nation, state: state, map: map)
                let nationCulture = LiveNationLookup.culture(a.nation, state: state, map: map)
                let tint = LiveNationLookup.color(a.nation, state: state, map: map)
                let fighting = a.status == "fighting"
                // 首屏只判断是否有合兵对象，实际打开合兵页时再生成名单。
                let roster = RosterKey(scope: scope, index: armyIndex, culture: nationCulture ?? "", stateRevision: model.stateRevision)
                let unitNumber = drawerSettled ? designation.read(roster) { Echelon.designation(state, map, army: armyIndex, culture: nationCulture) } : ""
                let canMerge = drawerSettled && tab == .orders && !fighting && a.province >= 0
                    && mergeAvailable.read(roster) { armies.contains { Self.canMerge($0, into: a) } }

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        SheetGrabber()

                        // 1. 军牌抬头：国色兵徽 + 史实名将肖像徽章（HotPack v7）+ 军号编制 + 主将徽记 + 定位圆钮
                        HStack(spacing: 12) {
                            CommanderBadge(commander: a.commander, unit: a.unit, tint: tint)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(a.name).font(Theme.kai(24)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.72)
                                    if a.banner == "ruler" {
                                        let lexArmy = LocalizationEngine.lexicon(culture: nationCulture, polity: livePolity ?? openingNation?.polity, style: nil)
                                        PaperTag(text: lexArmy.isRepublican ? "元首亲征" : "御驾亲征", color: Theme.goldDeep, size: 11)
                                    }
                                }
                                HStack(spacing: 6) {
                                    RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(tint).frame(width: 9, height: 9)
                                    Text(LiveNationLookup.detail(nationName, unitNumber, Names.unit[a.unit] ?? a.unit))
                                        .font(Theme.label).foregroundStyle(Theme.ink2).lineLimit(1)
                                }
                                if let c = a.commander {
                                    let role = a.banner == "ruler" ? "亲征主帅" : (a.commanderRole ?? "主将")
                                    let bonusStr: String = {
                                        guard let pct = a.commanderBonusPct else { return "" }
                                        return pct == 0 ? "" : " · 战力\(pct > 0 ? "+" : "−")\(abs(pct))%"
                                    }()
                                    let milStr = a.commanderMilitary.map { " · 武\($0)" } ?? ""
                                    let tacStr = a.tacticTag.flatMap { $0.isEmpty ? nil : " · \($0)" } ?? ""
                                    Text("\(role)：\(c)\(milStr)\(bonusStr)\(tacStr)")
                                        .font(Theme.caption)
                                        .foregroundStyle((a.commanderBonusPct ?? 0) < 0 ? Theme.seal : (a.banner == "ruler" ? Theme.goldDeep : Theme.ink2))
                                        .lineLimit(1)
                                } else if let tactic = a.tacticTag, !tactic.isEmpty {
                                    Text("战法学说：\(tactic)")
                                        .font(Theme.caption)
                                        .foregroundStyle(Theme.jade)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 4)
                            Button {
                                guard resolveLiveArmy(for: a, in: scope) != nil else { return }
                                locate()
                            } label: {
                                InkIcon(glyph: .locate, size: 17, weight: 1.75, accent: Theme.teal.opacity(0.22))
                                    .foregroundStyle(Theme.tealInk)
                                    .frame(width: 44, height: 44)
                                    .background(Theme.folioSurface, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous).stroke(Theme.goldRim, lineWidth: 0.9))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.giltStandard).accessibilityLabel("定位")
                            if inSidePanel, !hasBackBar, let close = sidePanelClose {
                                CardCloseButton(action: close)
                            }
                        }
                        .padding(.horizontal, Theme.Layout.sectionInset).padding(.top, inSidePanel && !hasBackBar ? 12 : 2)

                        // 2. 四格核心指标（严格截断至 0...1，且现代剧本称「补给」而非古代「粮草」）
                        let isModernEra = ["ww1", "ww2", "modern"].contains(model.state?.historicalEra ?? "")
                        let moraleClamped = max(0, min(100, a.morale))
                        let supplyClamped = max(0, min(100, a.supplies))
                        StatStrip(tiles: [
                            StatTile(label: "编制", value: Echelon.name(troops: a.troops, culture: nationCulture ?? "")),
                            StatTile(label: "兵力", value: Names.wan(a.troops)),
                            StatTile(label: "士气", value: "\(moraleClamped)", fraction: Double(moraleClamped) / 100.0, warn: moraleClamped < 30),
                            StatTile(label: isModernEra ? "补给" : "粮草", value: "\(supplyClamped)", fraction: Double(supplyClamped) / 100.0, warn: supplyClamped <= 10),
                        ], showBottomRule: false)

                        if a.troops > 0 {
                            if state.passages?.isEmpty == false {
                                PassageLedger(model: model, scope: .army(a.id), openFleet: openCarrier)
                            }
                            UnitWatchControl(name: a.name, watched: a.watched == true) { selected in
                                guard resolveLiveArmy(for: a, in: scope) != nil else {
                                    return (false, "该军团状态已变动，未能更新关注。")
                                }
                                return await model.armyAction("watchArmy", armyId: a.id, flag: selected)
                            }
                            .id(scope)
                            .accessibilityIdentifier("army.watch")
                            if state.mergeHistory?.isEmpty == false {
                                UnitTransferReceipts(state: state, id: a.id, nation: a.nation, fleet: false)
                            }
                        }

                        // 3. 顶置三页签：军令调度 / 整编队伍（一触直达！） / 履历战绩
                        ChipPicker(items: Tab.allCases.map { ($0, $0.rawValue) }, selection: Binding(
                            get: { tab },
                            set: { next in
                                guard next != tab else { return }
                                if next == .reorganize { syncEditor(for: a, scope: scope) }
                                tab = next
                            }
                        ))
                            .padding(.horizontal, Theme.Layout.pageInset)

                        switch tab {
                        case .orders:
                            ViewBoundary { ordersSection(scope: scope, map: map, state: state, a: a, fighting: fighting, canMerge: canMerge) }
                                .id("army-dispatch")
                            // Keep the offscreen battle report out of the order card's layout pass.
                            if (drawerSettled || fighting), a.province >= 0, a.embarked != true, a.status != "embarked" {
                                ViewBoundary { localBattle(roster: roster, map: map, state: state, a: a) }
                            }
                        case .reorganize:
                            ViewBoundary { reorganizeSection(scope: scope, a: a) }
                        case .service:
                            ViewBoundary { serviceSection(a: a) }
                        }
                    }
                    .padding(.bottom, 36)
                }
                .scrollContentBackground(.hidden)
                .ignoresSafeArea(.container, edges: .bottom)
                .modifier(InspectArmyOrders(enabled: ShotTour.on && ShotTour.inspectionArmy == a.id))
                .gameDialog(
                    isPresented: $disbanding,
                    title: "解散\(a.name)？",
                    message: "解散后 \(Names.wan(a.troops)) 名士卒将复员回乡。",
                    seal: "兵",
                    actions: {
                        [
                            .destructive("解散（\(Names.wan(a.troops)) 人复员回乡）", disabled: sending) {
                                act("disbandArmy", scope: scope, army: a)
                            }
                        ]
                    }
                )
                .sheet(item: $armyEditor) { choice in
                    ViewBoundary {
                        editorContent(choice, scope: scope, army: a, armies: armies, sending: sending)
                    }
                }
            } else {
                UnitTransferNotice(model: model, source: armyId ?? "", fleet: false, compact: false, close: onClose)
            }
        }
        .onAppear {
            syncScope(currentScope, army: resolved?.army)
        }
        .onChange(of: currentScope) { _, next in
            syncScope(next, army: resolved?.army)
        }
    }

    @ViewBuilder private func editorContent(_ choice: ArmyEditor, scope: ArmyScope, army a: GameState.Army,
                                            armies: [GameState.Army], sending: Bool) -> some View {
        switch choice {
        case .merge:
            let peers = armies.filter { Self.canMerge($0, into: a) }
            VStack(alignment: .leading, spacing: 12) {
                SheetHeader(title: "合兵", subtitle: "\(a.name)并入同州郡的本国军队", seal: "合")
                Group2 {
                    if peers.isEmpty {
                        Text("当前同州郡无可合编的本国军队")
                            .font(Theme.body).foregroundStyle(Theme.ink2)
                            .frame(maxWidth: .infinity).padding(.vertical, 16)
                    } else {
                        ForEach(peers, id: \.id) { p in
                            Button {
                                guard !sending else { return }
                                armyEditor = nil
                                act("mergeArmy", scope: scope, army: a, text: p.id, mergeTargetId: p.id)
                            } label: {
                                HStack {
                                    Text(p.name).font(Theme.section).foregroundStyle(Theme.ink)
                                    Spacer()
                                    Text("\(Names.wan(p.troops)) 兵").font(Theme.label).foregroundStyle(Theme.ink2)
                                }
                                .padding(.horizontal, 16).padding(.vertical, 11).contentShape(Rectangle())
                            }
                            .buttonStyle(.giltRow)
                            .disabled(sending)
                            if p.id != peers.last?.id { Divider2() }
                        }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
                Spacer(minLength: 0)
            }
            .presentationDetents([.medium]).background(MemorialPaper().ignoresSafeArea()).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden).presentationCornerRadius(Theme.Control.cornerSheet)
        case .rename:
            let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
            VStack(alignment: .leading, spacing: 14) {
                SheetHeader(title: "军队更名", subtitle: "现名 \(a.name)", seal: "改")
                TextField("", text: $newName).paperField().padding(.horizontal, Theme.Layout.pageInset)
                SealButton(title: "颁行", disabled: sending || trimmed.isEmpty || trimmed == a.name) {
                    guard !sending, !trimmed.isEmpty, trimmed != a.name else { return }
                    armyEditor = nil
                    act("renameArmy", scope: scope, army: a, text: trimmed)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            .padding(.bottom, 16)
            .presentationDetents([.height(280)]).background(MemorialPaper().ignoresSafeArea()).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden).presentationCornerRadius(Theme.Control.cornerSheet)
        }
    }

    // MARK: - 页签一：军令调度

    @ViewBuilder
    private func ordersSection(scope: ArmyScope, map: WorldMap, state: GameState, a: GameState.Army, fighting: Bool, canMerge: Bool) -> some View {
        let sending = isSending(for: scope)
        // 状态、行军路线、补给粮道与当令节气综合战备卡
        let curSeason = WorldSeason.of(month: state.date.month)
        let supplyState: (text: String, color: Color) = {
            let text = ArmyOrderExplanationModel.supplyLabel(a.supplies, encircled: a.encircled == true)
            switch ArmyOrderExplanationModel.supply(a.supplies) {
            case .empty, .critical: return (text, Theme.seal)
            case .limited: return (text, Theme.gold)
            case .healthy: return (text, a.encircled == true ? Theme.seal : Theme.jade)
            }
        }()
        let readiness: (text: String, color: Color) = {
            if a.morale >= 85 && a.supplies >= 70 && a.troops >= 4000 { return ("锐气鼎盛", Theme.jade) }
            if a.morale < 35 || a.supplies < 25 { return ("疲惫低迷", Theme.seal) }
            return ("战备齐整", Theme.ink)
        }()
        let reading = UnitOrderReading(army: a)
        let aboard = a.embarked == true || a.status == "embarked"
        let liveCarrier = (aboard || a.province < 0) ? verifiedCarrier(for: a, in: state) : nil
        let atSea = aboard || liveCarrier != nil
        let blocked = !fighting && !atSea && (a.travel == "blocked" || UnitOrderReading.withdrawalIssue(a) != nil)
        let blockedReason: String? = blocked ? reading.note.flatMap {
            let trimmed = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        } : nil
        let directDestName: String? = a.destination.flatMap { d in
            guard map.meta.provinces.indices.contains(d) else { return nil }
            let trimmed = map.meta.provinces[d].name.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        // A return passage no longer follows the original march order.
        let returning = liveCarrier?.trip?.stage == "returning"
        let paused = liveCarrier?.trip?.stage == "paused"
        let landing = activePassageDestination(for: liveCarrier?.trip, in: state, map: map)
        let seaDestName = paused ? nil : (returning ? landing : (directDestName ?? landing))
        Group2 {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    let statusText: String = {
                        if fighting { return "交战中" }
                        if blocked { return a.status == "retreating" ? "撤退受阻" : "行程受阻" }
                        if atSea {
                            if a.status == "retreating" { return "海上撤退" }
                            if paused { return "海上停航" }
                            if returning { return "随舰返航" }
                            if liveCarrier != nil { return "随舰渡海" }
                            if a.embarked == true || a.status == "embarked" { return "渡海中" }
                            return a.travel == "moving" ? "海上航行" : "海上待命"
                        }
                        if a.status == "retreating" { return a.travel == "moving" ? "撤退中" : "回撤停驻" }
                        return a.travel == "moving" ? "行军中" : Names.status(a.status)
                    }()
                    let statusColor: Color = {
                        if fighting || blocked || (atSea && a.status == "retreating") { return Theme.seal }
                        if atSea {
                            if liveCarrier != nil { return Theme.tealInk }
                            return (a.travel == "moving" || a.embarked == true || a.status == "embarked") ? Theme.jade : Theme.ink2
                        }
                        return a.travel == "moving" ? Theme.jade : Theme.ink2
                    }()
                    let locationText: String = atSea ? "海上" : (map.meta.provinces.indices.contains(a.province)
                        ? map.meta.provinces[a.province].name : "途中")
                    let headerDestination: String? = {
                        if atSea { return seaDestName }
                        if let d = a.destination, d != a.province, let directDestName { return directDestName }
                        return nil
                    }()
                    PaperTag(text: statusText, color: statusColor, size: 12)
                    Text(locationText)
                        .font(Theme.body).foregroundStyle(Theme.ink)
                    if let headerDestination {
                        InkIcon(glyph: .chevronRight, size: 11, weight: 1.7).foregroundStyle(Theme.ink2)
                        Text(headerDestination).font(Theme.body).foregroundStyle(Theme.tealInk)
                    } else if let d = a.destination, d == a.province, map.meta.provinces.indices.contains(d),
                              a.travel == "moving", !fighting, !atSea {
                        Text("本州调动").font(Theme.caption).foregroundStyle(Theme.ink2)
                    }
                    Spacer(minLength: 4)
                    Text(ArmyRow.command(a)).font(Theme.caption).foregroundStyle(Theme.ink2)
                }
                if blocked {
                    Text(blockedReason ?? (a.status == "retreating" ? "当前撤退受阻，可另选目的地或先停止。" : "当前行程受阻，可另选目的地或先停止。"))
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.wash, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                                .strokeBorder(Theme.seal.opacity(0.35), lineWidth: 0.75)
                        )
                        .accessibilityIdentifier("army.blockedReason")
                }
                OrderExplanation(model: model, reading: reading, summaryTitle: blocked ? "调度说明与军令记录" : nil)
                    .id(ArmyRecordScope(model, a.id))
                if !fighting, atSea {
                    let seaSummary: String = {
                        var parts: [String] = []
                        if let carrier = liveCarrier {
                            let vessel = carrier.fleet.name.isEmpty ? "舰队" : "「\(carrier.fleet.name)」"
                            parts.append("随" + vessel + (paused ? "停航" : (returning ? "返航" : "渡海")))
                        } else if a.embarked == true || a.status == "embarked" {
                            parts.append("已登船渡海")
                        } else {
                            parts.append(a.travel == "moving" ? "正在海上航行" : "当前位于海上")
                        }
                        if let dest = seaDestName {
                            parts.append((a.status == "retreating" ? "撤往" : "前往") + dest)
                        } else {
                            parts.append("暂未标明去向")
                        }
                        if a.seaSupplyCut == true {
                            parts.append("海上补给受阻")
                        }
                        return parts.joined(separator: " · ")
                    }()
                    HStack(alignment: .top, spacing: 5) {
                        InkIcon(glyph: .anchor, size: 12, weight: 1.7)
                            .foregroundStyle(a.seaSupplyCut == true ? Theme.seal : Theme.tealInk)
                            .padding(.top, 2)
                        Text(seaSummary)
                            .font(Theme.caption)
                            .foregroundStyle(a.seaSupplyCut == true ? Theme.seal : Theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityIdentifier("army.seaStatus")
                } else if let line = MarchLine.text(moving: a.travel == "moving", fighting: fighting,
                                                    atSea: atSea, retreating: a.status == "retreating",
                                                    destination: directDestName, estimate: a.routeNote,
                                                    headline: reading.headline) {
                    HStack(alignment: .top, spacing: 5) {
                        InkIcon(glyph: .march, size: 12, weight: 1.7).foregroundStyle(Theme.jade)
                            .padding(.top, 2).accessibilityHidden(true)
                        Text(line).font(Theme.caption).foregroundStyle(Theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityIdentifier("army.marchRoute")
                }
                Divider2()
                HStack(spacing: 8) {
                    PaperTag(text: readiness.text, color: readiness.color, size: 11)
                    Text(supplyState.text).font(Theme.caption).foregroundStyle(supplyState.color)
                    Spacer(minLength: 4)
                    PaperTag(text: curSeason.fullName, color: curSeason == .winter ? Theme.ink2 : curSeason == .autumn ? Theme.gold : Theme.jade, size: 11)
                }
                if let tier = a.equipTier, tier >= 1 {
                    let eff = a.effectivePower ?? Double(a.troops)
                    let ratio = a.troops > 0 ? eff / Double(a.troops) : 1.0
                    let eraObj = HistoricalEra(rawValue: model.state?.historicalEra ?? "") ?? .ww2
                    let tierLabel = WorldDepth.TechBranch.military.tierName(tier, era: eraObj)
                    Divider2()
                    HStack(spacing: 7) {
                        PaperTag(text: "装备 T\(tier)·\(tierLabel)", color: tier >= 5 ? Theme.goldDeep : Theme.jade, size: 11)
                        Text("综合战力 \(Names.wan(Int(eff.rounded())))（单兵 ×\(String(format: "%.2f", ratio))）")
                            .font(Theme.caption)
                            .foregroundStyle(ratio >= 1.35 ? Theme.goldDeep : Theme.ink2)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                    }
                }
                if let br = a.branchLabel, !br.isEmpty {
                    Divider2()
                    HStack(alignment: .top, spacing: 7) {
                        PaperTag(text: br, color: Theme.jade, size: 11)
                        Text(a.branchNote ?? "常备军分部编制").font(Theme.caption).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
                if let grp = a.armyGroup, !grp.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 7) {
                            PaperTag(text: "集团军", color: Theme.ink, size: 11)
                            Text("\(grp)\(a.groupBonus.map { " · 总协同攻防 +\($0)%" } ?? "")")
                                .font(Theme.caption).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        if let comp = a.groupComposition, !comp.isEmpty {
                            Text([comp, a.groupSynergy ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(Theme.caption).foregroundStyle(Theme.jade).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if let wg = a.warGodAura, !wg.isEmpty {
                    let armyCul = LiveNationLookup.culture(a.nation, state: model.state, map: map)
                    HStack(alignment: .center, spacing: 7) {
                        ArtEmblem(image: BundleArt.warCrest(for: armyCul), size: 22, fallback: .military)
                        Text(wg).font(Theme.caption).foregroundStyle(Theme.tealInk).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
                if let cName = a.commander, let mil = a.commanderMilitary, let pct = a.commanderBonusPct {
                    Divider2()
                    HStack(alignment: .center, spacing: 7) {
                        PaperTag(text: a.commanderRole ?? "统帅", color: pct < 0 ? Theme.seal : Theme.ink, size: 11)
                        let traitsLine = (a.commanderTraits ?? []).isEmpty ? "" : " · \((a.commanderTraits ?? []).joined(separator: "、"))"
                        Text("\(cName)（武略 \(mil)）· 攻防 \(pct >= 0 ? "+" : "−")\(abs(pct))%\(traitsLine)")
                            .font(Theme.caption)
                            .foregroundStyle(pct < 0 ? Theme.seal : Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        EditorialTactileButton(title: "换将", icon: .crown, accent: pct < 0, compact: true) {
                            act("appointBestCommander", scope: scope, army: a)
                        }
                        .disabled(sending)
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        // 深度战术体系：精锐勋阶 + 实时补给线 + 兵种克制 + 五阵型 + 四野战指令
        ArmyTacticsPanel(model: model, army: a, map: map) { msg in
            guard model.worldID == scope.world,
                  model.worldEpoch == scope.epoch,
                  syncedScope == scope else { return }
            say(msg)
        }
        .id(scope)

        // 主行军指令排：调兵 / 撤退 / 停止
        HStack(spacing: 10) {
            Button {
                guard !sending, resolveLiveArmy(for: a, in: scope) != nil else { return }
                onMarch()
            } label: { PrimaryLabel(title: "调兵", symbol: "arrow.triangle.turn.up.right.diamond") }
                .disabled(fighting || sending)
            Button {
                guard !sending, resolveLiveArmy(for: a, in: scope) != nil else { return }
                onRetreat()
            } label: { SecondaryLabel(title: "撤退", symbol: "arrow.uturn.backward") }
                .disabled(sending)
            if a.travel == "moving" || a.travel == "blocked" {
                Button {
                    guard !sending, resolveLiveArmy(for: a, in: scope) != nil else { return }
                    onHalt()
                } label: { SecondaryLabel(title: "停止", symbol: "stop.fill") }
                    .disabled(sending)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .buttonStyle(.giltStandard)
        .padding(.horizontal, Theme.Layout.pageInset)
        .animation(Motion.tap, value: a.travel)

        // 2×5 军机令格（含急补粮饷与军中演武精锐养成）
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 5), spacing: 8) {
            ArmyChip(title: a.manual ? "交AI" : "亲掌", symbol: a.manual ? "cpu" : "person.fill", disabled: sending) { act("armyManual", scope: scope, army: a, flag: !a.manual) }
            ArmyChip(title: "驻守", symbol: "flag.fill", disabled: sending) { act("holdArmy", scope: scope, army: a) }
            ArmyChip(title: "回师", symbol: "house.fill", disabled: sending) { act("returnHome", scope: scope, army: a) }
            ArmyChip(title: "补员", symbol: "person.3.fill", disabled: fighting || sending) { act("reinforceArmy", scope: scope, army: a) }
            ArmyChip(title: "急补粮", symbol: "shippingbox.fill", disabled: sending) { act("fieldResupply", scope: scope, army: a) }
            ArmyChip(title: "演武", symbol: "bolt.shield", disabled: fighting || sending) { act("fieldDrill", scope: scope, army: a) }
            ArmyChip(title: "分兵", symbol: "arrow.triangle.branch", disabled: fighting || a.troops < 400 || sending) { act("splitArmy", scope: scope, army: a) }
            ArmyChip(title: "合兵", symbol: "arrow.triangle.merge", disabled: !canMerge || sending) { armyEditor = .merge }
            ArmyChip(title: "改名", symbol: "pencil", disabled: sending) { newName = a.name; armyEditor = .rename }
            ArmyChip(title: "解散", symbol: "xmark.circle", disabled: fighting || sending, danger: true) { disbanding = true }
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    private func localBattle(roster: RosterKey, map: WorldMap, state: GameState, a: GameState.Army) -> some View {
        let scope = roster.scope
        let snapshot = battleReading.read(roster) {
            ProvinceBattleSnapshot(state: state, province: a.province, focusNation: a.nation)
        }
        let focus = snapshot.opponentID(for: a).map { ProvinceBattleFocus.contact(a.id, $0) }
        return BattleBoard(
            province: a.province,
            state: state,
            map: map,
            openArmy: openBattleArmy.map { openTarget in
                { target in
                    openBattleTarget(target, from: a, in: scope, open: openTarget)
                }
            },
            focusNation: a.nation,
            reading: snapshot,
            battleFocus: focus
        )
    }

    // MARK: - 页签二：整编队伍（置顶标签直达，可视化编辑兵力、兵种与士气）

    @ViewBuilder
    private func reorganizeSection(scope: ArmyScope, a: GameState.Army) -> some View {
        let sending = isSending(for: scope)
        SectionLabel("职能分部整编（五部军制）")
        Group2 {
            VStack(alignment: .leading, spacing: 8) {
                let currentBranch = a.branch ?? "field"
                ForEach(Regimes.ArmyBranch.allCases, id: \.rawValue) { br in
                    let active = currentBranch == br.rawValue
                    Button {
                        guard !active, !sending else { return }
                        GameFeel.shared.tap()
                        act("setArmyBranch", scope: scope, army: a, text: br.rawValue, flag: autoRenameBranch)
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            PaperTag(text: br.label, color: active ? Theme.tealInk : Theme.jade, size: 11)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(br.roleNote)
                                    .font(Theme.caption)
                                    .foregroundStyle(active ? Theme.ink : Theme.ink2)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 4)
                            if active {
                                PaperTag(text: "当前", color: Theme.tealInk, size: 10)
                            } else {
                                Text("改编").font(Theme.caption).foregroundStyle(Theme.tealInk)
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(active ? Theme.tealInk.opacity(0.08) : Theme.paper2.opacity(0.55), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous).stroke(active ? Theme.goldRim : Theme.hairline, lineWidth: active ? 1.0 : 0.8))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltRow)
                    .disabled(sending)
                }
                Divider2().padding(.horizontal, -14)
                PaperSwitch(title: "改编时同步换授本文化对应番号", on: $autoRenameBranch)
                    .padding(.horizontal, -14)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        SectionLabel("兵力编制")
        Group2 {
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    Text("兵力").font(Theme.body).foregroundStyle(Theme.ink2)
                    TextField("", text: $troopsText, prompt: Text("\(a.troops)").foregroundColor(Theme.ink2.opacity(0.6)))
                        .font(Theme.section).keyboardType(.numberPad).multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                        .background(Theme.paper2, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(Theme.ink.opacity(0.16), lineWidth: 0.85))
                }
                HStack(spacing: 7) {
                    ForEach([-5000, -1000, 1000, 5000], id: \.self) { delta in
                        stepButton(delta, a.troops)
                    }
                }
                // 一键常用规模快选
                HStack(spacing: 7) {
                    ForEach([(3000, "三千"), (10000, "一万"), (20000, "两万"), (50000, "五万")], id: \.0) { val, title in
                        let active = (Int(troopsText) ?? a.troops) == val
                        Button {
                            GameFeel.shared.tap()
                            troopsText = String(val)
                        } label: {
                            Text(title).font(Theme.caption)
                                .foregroundStyle(active ? Theme.tealInk : Theme.ink)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity)
                                .background(active ? Theme.mark : Theme.folioSurface, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(active ? Theme.goldRim : Theme.hairline, lineWidth: 0.8))
                                .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.giltStandard)
                    }
                }
            }
            .padding(14)
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        SectionLabel("兵种换装")
        Group2 {
            UnitGrid(selection: $unit)
                .padding(14)
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        SectionLabel("军心士气")
        Group2 {
            PaperSlider(title: "士气", value: $morale, range: 0...100, step: 1) { "\(Int($0))" }
                .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        SealButton(title: "颁行整编", disabled: sending) {
            let submittedTroopsText = troopsText
            let troops = Int(submittedTroopsText.trimmingCharacters(in: .whitespacesAndNewlines))
            let submittedUnit = unit
            let submittedMorale = morale
            let nextUnit: String? = (submittedUnit.isEmpty || submittedUnit == a.unit) ? nil : submittedUnit
            let armyName = a.name
            runArmyCommand(scope: scope, army: a, onSuccess: {
                if troopsText == submittedTroopsText {
                    troopsText = ""
                }
            }) { live in
                let error = await model.editArmy(live.id, troops: troops, unit: nextUnit, morale: submittedMorale)
                return CommandResult(ok: error == nil, message: error ?? "\(armyName)已整编")
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        if a.status != "fighting" {
            GiltHoldConfirmButton(
                title: "解散 \(a.name)",
                detail: "\(Names.wan(a.troops)) 名将士复员回乡，番号撤裁",
                destructive: true
            ) {
                act("disbandArmy", scope: scope, army: a)
            }
            .disabled(sending)
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    // MARK: - 页签三：履历战绩

    @ViewBuilder
    private func serviceSection(a: GameState.Army) -> some View {
        if let k = UnitKinds.byKey[a.unit] {
            Group2 {
                HStack(spacing: 10) {
                    Text(String(k.name.prefix(1)))
                        .font(Theme.serif(14))
                        .foregroundStyle(Theme.goldDeep)
                        .frame(width: 28, height: 28)
                        .background(Theme.mark, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).strokeBorder(Theme.goldRim, lineWidth: 0.9))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("兵种特性 · \(k.name)").font(Theme.body).foregroundStyle(Theme.ink)
                        Text(k.note).font(Theme.caption).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(GiltTokens.Space.cardPadding)
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
        ArmyServiceView(model: model, army: a)
            .id(ArmyRecordScope(model, a.id))
    }

    private func isSending(for scope: ArmyScope) -> Bool {
        pendingCommand?.scope == scope
    }

    private func isCurrent(_ scope: ArmyScope, pending: PendingCommand) -> Bool {
        model.worldID == scope.world
            && model.worldEpoch == scope.epoch
            && (syncedScope == nil || syncedScope == scope)
            && pendingCommand == pending
    }

    private func verifiedCarrier(for army: GameState.Army, in state: GameState) -> (fleet: GameState.Fleet, trip: GameState.Passage?)? {
        guard !army.id.isEmpty else { return nil }
        let manifest = PassageManifest(state)
        guard let carrierID = manifest.carrier(for: army.id),
              !carrierID.isEmpty,
              manifest.passenger(on: carrierID) == army.id,
              let fleet = state.fleets?.first(where: {
                  $0.id == carrierID && $0.nation == army.nation && $0.ships > 0 && $0.status != "lost"
              }) else {
            return nil
        }
        let trip = manifest.trip(for: army.id).flatMap { $0.stage != "closed" ? $0 : nil }
        return (fleet, trip)
    }

    private func activePassageDestination(for trip: GameState.Passage?, in state: GameState, map: WorldMap) -> String? {
        guard let trip, trip.stage != "closed", trip.stage != "paused", trip.stage != "missing" else { return nil }
        if let portID = trip.destinationPortId, !portID.isEmpty {
            let ports = state.ports?.filter { $0.id == portID } ?? []
            if ports.count == 1, let prov = ports.first?.province, map.meta.provinces.indices.contains(prov) {
                let name = map.meta.provinces[prov].name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { return name.hasSuffix("港") ? name : name + "港" }
            }
        }
        if trip.stage != "returning", let planned = trip.plannedProvince, map.meta.provinces.indices.contains(planned) {
            let name = map.meta.provinces[planned].name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { return name }
        }
        return nil
    }

    private func openBattleTarget(
        _ target: GameState.Army,
        from current: GameState.Army,
        in scope: ArmyScope,
        open: (Int) -> Void
    ) {
        guard model.worldID == scope.world,
              model.worldEpoch == scope.epoch,
              syncedScope == nil || syncedScope == scope,
              let liveSelf = resolveLiveArmy(for: current, in: scope) else {
            return
        }
        let targetID = target.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !targetID.isEmpty else {
            say("这支军团已变动或离场，请查看最新战况")
            GameFeel.shared.notify(.error)
            return
        }
        if !liveSelf.id.isEmpty, liveSelf.id == targetID, liveSelf.nation == target.nation {
            GameFeel.shared.tap()
            locate()
            return
        }
        guard let liveTarget = model.resolveArmy(id: targetID, fallback: nil),
              liveTarget.army.id == targetID,
              liveTarget.army.nation == target.nation,
              liveTarget.army.troops > 0,
              liveTarget.army.status != "destroyed" else {
            say("这支军团已变动或离场，请查看最新战况")
            GameFeel.shared.notify(.error)
            return
        }
        GameFeel.shared.tap()
        open(liveTarget.index)
    }

    private func resolveLiveArmy(for a: GameState.Army, in scope: ArmyScope) -> GameState.Army? {
        guard model.worldID == scope.world,
              model.worldEpoch == scope.epoch,
              let state = model.state,
              let idx = resolve(in: state.armies),
              state.armies.indices.contains(idx) else {
            return nil
        }
        let live = state.armies[idx]
        guard live.troops > 0, live.status != "destroyed", live.nation == scope.nation else {
            return nil
        }
        if !scope.id.isEmpty {
            guard live.id == scope.id, a.id == scope.id else { return nil }
            return live
        }
        guard idx == scope.anonymousIndex, live.id.isEmpty, live.name == a.name else { return nil }
        return live
    }

    private func syncScope(_ next: ArmyScope?, army: GameState.Army?) {
        guard syncedScope != next else { return }
        let removingPrevious = next == nil
            && pendingCommand?.removesArmy == true
            && pendingCommand?.scope == syncedScope
        syncedScope = next
        pendingCommand = nil
        if !removingPrevious {
            latestToken = nil
        }
        armyEditor = nil
        disbanding = false
        newName = ""
        troopsText = ""
        unit = ""
        morale = 100.0
        editorSyncedScope = nil
        if tab == .reorganize, let next, let a = army {
            syncEditor(for: a, scope: next)
        }
    }

    private func syncEditor(for a: GameState.Army, scope: ArmyScope) {
        if editorSyncedScope != scope {
            editorSyncedScope = scope
            troopsText = ""
            unit = a.unit
            morale = Double(a.morale)
        } else if unit.isEmpty {
            unit = a.unit
            morale = Double(a.morale)
        }
    }

    private func runArmyCommand(
        scope: ArmyScope,
        army a: GameState.Army,
        removesArmy: Bool = false,
        mergeTargetId: String? = nil,
        onSuccess: (@MainActor () -> Void)? = nil,
        action: @escaping @MainActor (GameState.Army) async -> CommandResult
    ) {
        guard model.worldID == scope.world,
              model.worldEpoch == scope.epoch,
              syncedScope == nil || syncedScope == scope,
              !isSending(for: scope) else {
            return
        }
        guard !scope.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            say("未能认出这支军团，请重新选择。")
            return
        }
        let token = UUID()
        let pending = PendingCommand(scope: scope, token: token, removesArmy: removesArmy)
        pendingCommand = pending
        latestToken = token
        Task { @MainActor in
            defer {
                if pendingCommand == pending {
                    pendingCommand = nil
                }
            }
            guard isCurrent(scope, pending: pending) else { return }
            guard let live = resolveLiveArmy(for: a, in: scope) else {
                say("该军团状态已变动，未能下达军令。")
                GameFeel.shared.notify(.error)
                return
            }
            if let mergeTargetId {
                let validPeer = model.state?.armies.contains {
                    $0.id == mergeTargetId && $0.troops > 0 && $0.status != "destroyed" && Self.canMerge($0, into: live)
                } ?? false
                guard validPeer else {
                    say("合兵目标已变动，请重新选择。")
                    GameFeel.shared.notify(.error)
                    return
                }
            }
            let out = await action(live)
            let stillCurrent = isCurrent(scope, pending: pending)
                && resolveLiveArmy(for: a, in: scope) != nil
            let removedAsExpected = pending.removesArmy
                && out.ok
                && model.worldID == scope.world
                && model.worldEpoch == scope.epoch
                && (syncedScope == nil || syncedScope == scope)
                && latestToken == token
            guard stillCurrent || removedAsExpected else { return }
            if latestToken == token {
                latestToken = nil
            }
            if out.ok && pending.removesArmy {
                armyEditor = nil
                disbanding = false
            }
            if let message = out.message, !message.isEmpty {
                say(message)
            }
            if out.ok, stillCurrent {
                onSuccess?()
            }
            GameFeel.shared.notify(out.ok ? .success : .error)
        }
    }

    /// Runs one army order and says what happened.
    private func act(
        _ action: String,
        scope: ArmyScope,
        army a: GameState.Army,
        text: String = "",
        flag: Bool = false,
        mergeTargetId: String? = nil
    ) {
        let removesArmy = action == "disbandArmy" || action == "mergeArmy"
        runArmyCommand(scope: scope, army: a, removesArmy: removesArmy, mergeTargetId: mergeTargetId) { live in
            let out = await model.armyAction(action, armyId: live.id, text: text, flag: flag)
            return CommandResult(ok: out.ok, message: out.message)
        }
    }

    private func stepButton(_ delta: Int, _ current: Int) -> some View {
        Button {
            GameFeel.shared.tap()
            let base = Int(troopsText) ?? current
            troopsText = String(max(1, base + delta))
        } label: {
            Text(delta > 0 ? "+\(delta / 1000)k" : "\(delta / 1000)k")
                .font(Theme.label).foregroundStyle(Theme.ink)
                .lineLimit(1).padding(.vertical, 6).frame(maxWidth: .infinity)
                .background(Theme.paper2, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(Theme.ink.opacity(0.15), lineWidth: 0.85))
                .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}

/// 只调整兵种图案的明度，描边和地图仍使用原国色。
enum UnitMarkInk {
    static func adjusted(_ color: SIMD3<Double>, on paper: SIMD3<Double>) -> SIMD3<Double> {
        func luminance(_ rgb: SIMD3<Double>) -> Double {
            func linear(_ n: Double) -> Double {
                n <= 0.04045 ? n / 12.92 : pow((n + 0.055) / 1.055, 2.4)
            }
            return linear(rgb.x) * 0.2126 + linear(rgb.y) * 0.7152 + linear(rgb.z) * 0.0722
        }
        let background = luminance(paper)
        let toward = SIMD3<Double>(repeating: background < 0.18 ? 1 : 0)
        for fraction in [0.0, 0.25, 0.45, 0.65, 0.85] {
            let candidate = color + (toward - color) * fraction
            let value = luminance(candidate)
            if max(value, background) + 0.05 >= 4.5 * (min(value, background) + 0.05) { return candidate }
        }
        return toward
    }
}

struct UnitMark: View {
    let unit: String
    let color: Color

    private var ink: Color {
        let original = UIColor(color)
        let surface = UIColor(Theme.paper2)
        return Color(uiColor: UIColor { traits in
            func components(_ paint: UIColor) -> SIMD3<Double> {
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
                paint.resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a)
                return SIMD3(Double(r), Double(g), Double(b))
            }
            let rgb = UnitMarkInk.adjusted(components(original), on: components(surface))
            return UIColor(red: CGFloat(rgb.x), green: CGFloat(rgb.y), blue: CGFloat(rgb.z),
                           alpha: original.resolvedColor(with: traits).cgColor.alpha)
        })
    }

    var body: some View {
        Group {
            if let cg = UnitArt.image(unit) {
                // 复用时代图集的底图。列表重排时无需逐行再建一张 96 点位图。
                Image(decorative: cg, scale: 1).resizable().scaledToFit().colorMultiply(ink)
            } else {
                InkIcon(glyph: .military).foregroundStyle(ink)
            }
        }
        .padding(6)
        .background(Theme.paper2, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(color.opacity(0.58), lineWidth: 1.15))
    }
}

enum FleetText {
    static func status(_ s: String) -> String { ["docked": "停泊", "sailing": "航行", "anchored": "下锚", "lost": "已损失"][s] ?? s }
    static func decision(_ d: String) -> String {
        ["waiting": "待命", "attacking": "进攻敌港", "guarding": "驻防", "resupply": "回港补给", "manual": "玩家指挥", "busy": "交战中", "lost": "已损失", "no-route": "无可达港口"][d] ?? d
    }
    static func mission(_ m: String?) -> String {
        ["patrol": "制海巡弋", "escort": "护航掩护", "blockade": "封锁敌港", "raid": "破交袭扰", "refit": "归港修整"][m ?? "patrol"] ?? "制海巡弋"
    }
    static func rankBadge(xp: Int?, ships: Int) -> (text: String, color: Color) {
        let v = xp ?? 0
        if v >= 120 { return ("无敌舰队", Theme.goldDeep) }
        if v >= 60 { return ("镇海主力", Theme.gold) }
        if v >= 25 || ships >= 5 { return ("精锐水师", Theme.jade) }
        return ("新编水师", Theme.ink2)
    }
    static func classes(_ f: GameState.Fleet) -> (h: Int, l: Int, g: Int) {
        let total = max(1, f.ships)
        if let h = f.heavy, let l = f.light, let g = f.gunboats, h + l + g > 0 {
            return (h, l, g)
        }
        let h = max(1, (total + 1) / 3)
        let l = max(0, (total - h + 1) / 2)
        let g = max(0, total - h - l)
        return (h, l, g)
    }
}

struct FleetRow: View {
    let map: WorldMap
    let fleet: GameState.Fleet
    var liveTint: Color? = nil
    var body: some View {
        let tint = liveTint ?? (map.meta.nations.indices.contains(fleet.nation) ? Names.color(map.meta.nations[fleet.nation].color) : Theme.ink2)
        let isFighting = fleet.decision == "busy"
        let isBlockading = fleet.blockading == true || fleet.decision == "attacking"
        let isEscorting = fleet.escorting == true
        let isRepairing = fleet.repairActive == true
        let badgeColor: Color = isFighting ? Theme.danger : isBlockading ? Theme.seal : isEscorting ? Theme.jade : fleet.manual ? Theme.gold : Theme.jade
        let cls = FleetText.classes(fleet)
        let portLabel = fleet.port >= 0 && map.meta.provinces.indices.contains(fleet.port) ? map.meta.provinces[fleet.port].name + "港" : "外海巡航"
        HStack(spacing: 12) {
            UnitMark(unit: "Fleet", color: tint).frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(fleet.name).font(Theme.section).foregroundStyle(Theme.ink).lineLimit(1)
                    PaperTag(
                        text: isFighting ? "海战交火" : isBlockading ? "封锁夺港" : isEscorting ? "护航掩护" : isRepairing ? "船坞修整" : FleetText.mission(fleet.mission),
                        color: badgeColor,
                        size: 10
                    )
                }
                Text("\(FleetText.status(fleet.status)) · \(portLabel) · 主\(cls.h)/快\(cls.l)/炮\(cls.g)" + ((fleet.admiral?.isEmpty == false) ? " · 提督\(fleet.admiral!)" : ""))
                    .font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 4) {
                Text("\(fleet.ships) 艘").font(Theme.section).foregroundStyle(Theme.ink).monospacedDigit()
                InkBar(fraction: fleet.hull, color: fleet.hull < 0.35 ? Theme.danger : tint, height: 4)
                    .frame(width: 44)
            }
            InkIcon(glyph: .chevronRight, size: 12, weight: 1.7).foregroundStyle(Theme.ink2)
        }
        .padding(.horizontal, 16).padding(.vertical, 10).contentShape(Rectangle())
    }
}

private struct PortSelectDot: View {
    let on: Bool
    let color: Color
    var body: some View {
        Circle()
            .fill(on ? color : Color.clear)
            .frame(width: 18, height: 18)
            .overlay(Circle().stroke(on ? color : Theme.ink.opacity(0.28), lineWidth: 1.4))
            .overlay {
                if on {
                    InkIcon(glyph: .peace, size: 10, weight: 2.2).foregroundStyle(Theme.onSemanticFill)
                }
            }
    }
}

struct FleetSheet: View {
    private enum Tab: String, CaseIterable {
        case orders = "水师军令"
        case reorganize = "舰种编制"
        case ports = "制海态势"
    }

    private struct FleetScope: Hashable {
        let world: UUID
        let epoch: Int
        let id: String
    }

    private struct PendingCommand: Equatable {
        let scope: FleetScope
        let token: UUID
        let isBreakBlockade: Bool
    }

    private struct CommandResult {
        let ok: Bool
        let message: String?
    }

    private struct EnemyPortItem {
        let port: GameState.Port
        let distance: Double
        let reclaim: Bool
        let provincePortCount: Int
    }

    private struct FriendlyPortItem {
        let port: GameState.Port
        let distance: Double
        let provincePortCount: Int
    }

    private struct PortStatusRowItem: Identifiable {
        let id: String
        let port: GameState.Port
        let provinceOrdinal: Int
        let provinceTotal: Int
    }

    @State private var tab: Tab = .orders
    @State private var target = -1
    @State private var draftHeavy = 1
    @State private var draftLight = 1
    @State private var draftGunboats = 1
    @State private var newName = ""
    @State private var syncedScope: FleetScope?
    @State private var pendingCommand: PendingCommand?
    @State private var feedback = ""
    @State private var allFriendlyPorts = false
    @State private var allEnemyPorts = false

    @ObservedObject var model: GameModel
    let fleet: Int
    var fleetId: String? = nil
    var openPassenger: ((Int) -> Void)? = nil
    /// Pick the port on the map instead of the list.
    var pickOnMap: () -> Void = {}
    var onClose: () -> Void = {}
    @Environment(\.inSidePanel) private var inSidePanel
    @Environment(\.hasBackBar) private var hasBackBar
    @Environment(\.sidePanelClose) private var sidePanelClose

    /// The engine accepts a province and selects its first sea port. Keep
    /// the same destination for display and distance, independent of which
    /// dock is closest to the selected fleet. The status tab lists all docks.
    private static func destinations(in ports: [GameState.Port], fleet f: GameState.Fleet, enemies: Set<Int>)
        -> (enemy: [EnemyPortItem], friendly: [FriendlyPortItem]) {
        let totals = Dictionary(grouping: ports, by: \.province).mapValues(\.count)
        var seen = Set<Int>(), enemy = [EnemyPortItem](), friendly = [FriendlyPortItem]()
        for port in ports where seen.insert(port.province).inserted {
            let distance = hypot(Double(port.x) - Double(f.x), Double(port.y) - Double(f.y))
            guard distance.isFinite, distance < Double(Int.max), port.value.isFinite else { continue }
            let count = totals[port.province] ?? 1
            if port.occupier == f.nation {
                friendly.append(FriendlyPortItem(port: port, distance: distance, provincePortCount: count))
            } else if port.owner == f.nation || enemies.contains(port.occupier) || enemies.contains(port.owner) {
                enemy.append(EnemyPortItem(port: port, distance: distance,
                                           reclaim: port.owner == f.nation, provincePortCount: count))
            }
        }
        enemy.sort { a, b in
            if a.reclaim != b.reclaim { return a.reclaim && !b.reclaim }
            if a.distance != b.distance { return a.distance < b.distance }
            return a.port.province < b.port.province
        }
        friendly.sort { a, b in
            a.distance == b.distance ? a.port.province < b.port.province : a.distance < b.distance
        }
        return (enemy, friendly)
    }

    var body: some View {
        let resolved: (map: WorldMap, fleet: GameState.Fleet)? = model.map.flatMap { map in
            model.resolveFleet(id: fleetId, fallback: fleetId?.isEmpty == false ? nil : fleet)
                .map { (map: map, fleet: $0.fleet) }
        }
        let currentScope = resolved.map { FleetScope(world: model.worldID, epoch: model.worldEpoch, id: $0.fleet.id) }

        Group {
            if let resolved, let scope = currentScope {
                let map = resolved.map
                let f = resolved.fleet
                let nationName = LiveNationLookup.name(f.nation, state: model.state, map: map)
                let tint = LiveNationLookup.color(f.nation, state: model.state, map: map)
                let busy = f.decision == "busy" || f.status == "lost"
                let rank = FleetText.rankBadge(xp: f.experience, ships: f.ships)
                let cls = FleetText.classes(f)
                let curMission = f.mission ?? "patrol"

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ViewBoundary { fleetTopSummary(scope: scope, f: f, nationName: nationName, tint: tint, rank: rank, cls: cls, curMission: curMission) }

                        switch tab {
                        case .orders:
                            ViewBoundary {
                                let enemies = Set(model.state.flatMap { $0.nations.indices.contains(f.nation) ? $0.nations[f.nation].enemies : nil } ?? [])
                                let allMapPorts = (model.state?.ports ?? []).filter { map.meta.provinces.indices.contains($0.province) }
                                let targets = Self.destinations(in: allMapPorts, fleet: f, enemies: enemies)
                                let enemyPorts = targets.enemy, friendlyPorts = targets.friendly
                                let shownEnemy = allEnemyPorts ? enemyPorts : Array(enemyPorts.prefix(5))
                                let shownFriendly = allFriendlyPorts ? friendlyPorts : Array(friendlyPorts.prefix(6))
                                let targetIsEnemy = target >= 0 && enemyPorts.contains { $0.port.province == target }
                                let targetIsFriendly = target >= 0 && friendlyPorts.contains { $0.port.province == target }
                                let canSailTarget = targetIsEnemy || targetIsFriendly
                                fleetOrdersSection(
                                    scope: scope,
                                    map: map,
                                    f: f,
                                    busy: busy,
                                    curMission: curMission,
                                    enemyPortsCount: enemyPorts.count,
                                    rawEnemyPortsCount: enemyPorts.reduce(0) { $0 + $1.provincePortCount },
                                    shownEnemy: shownEnemy,
                                    friendlyPortsCount: friendlyPorts.count,
                                    rawFriendlyPortsCount: friendlyPorts.reduce(0) { $0 + $1.provincePortCount },
                                    shownFriendly: shownFriendly,
                                    targetIsEnemy: targetIsEnemy,
                                    canSailTarget: canSailTarget
                                )
                            }
                        case .reorganize:
                            ViewBoundary { fleetReorganizeSection(scope: scope, f: f, cls: cls) }
                        case .ports:
                            ViewBoundary {
                                let enemies = Set(model.state.flatMap { $0.nations.indices.contains(f.nation) ? $0.nations[f.nation].enemies : nil } ?? [])
                                let allMapPorts = (model.state?.ports ?? []).filter { map.meta.provinces.indices.contains($0.province) }
                                fleetPortsSection(map: map, f: f, tint: tint, enemies: enemies, allMapPorts: allMapPorts)
                            }
                        }
                    }
                    .padding(.bottom, 24)
                    .animation(Motion.fade, value: feedback)
                }
            } else {
                UnitTransferNotice(model: model, source: fleetId ?? "", fleet: true, compact: false, close: onClose)
            }
        }
        .onAppear {
            syncScope(currentScope, fleet: resolved?.fleet)
        }
        .onChange(of: currentScope) { _, next in
            syncScope(next, fleet: resolved?.fleet)
        }
        .onDisappear { pendingCommand = nil }
    }

    @ViewBuilder
    private func fleetTopSummary(
        scope: FleetScope,
        f: GameState.Fleet,
        nationName: String?,
        tint: Color,
        rank: (text: String, color: Color),
        cls: (h: Int, l: Int, g: Int),
        curMission: String
    ) -> some View {
        let sending = isSending(for: scope)
        SheetGrabber()

        let missionColor: Color = f.decision == "busy" ? Theme.danger : f.blockading == true ? Theme.seal : Theme.jade
        let rankTag = PaperTag(text: rank.text, color: rank.color, size: 11).fixedSize()
        let missionTag = PaperTag(text: FleetText.mission(curMission), color: missionColor, size: 11).fixedSize()
        let fleetTags = ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                rankTag
                missionTag
            }
            VStack(alignment: .leading, spacing: 4) {
                rankTag
                missionTag
            }
        }

        HStack(spacing: 12) {
            UnitMark(unit: "Fleet", color: tint).frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 4) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        Text(f.name).font(Theme.kai(24)).foregroundStyle(Theme.ink).fixedSize()
                        rankTag
                        missionTag
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(f.name)
                            .font(Theme.kai(24))
                            .foregroundStyle(Theme.ink)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        fleetTags
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 6) {
                    let shipProf = MaritimeWarfare.shipClasses(for: HistoricalEra(rawValue: model.state?.historicalEra ?? "") ?? .medieval)
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(tint).frame(width: 9, height: 9)
                    Text(LiveNationLookup.detail(nationName, "\(shipProf.heavyShort)\(cls.h) / \(shipProf.lightShort)\(cls.l) / \(shipProf.supportShort)\(cls.g)", FleetText.status(f.status)))
                        .font(Theme.label).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.76)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)
            Button { [world = model.worldID, epoch = model.worldEpoch] in
                guard world == model.worldID, epoch == model.worldEpoch else { return }
                GameFeel.shared.tap()
                model.locateFleet(id: f.id)
            } label: {
                InkIcon(glyph: .locate, size: 18, weight: 1.8, accent: Theme.tealInk.opacity(0.24))
                    .foregroundStyle(Theme.tealInk)
                    .frame(width: GiltTokens.Space.minTouch, height: GiltTokens.Space.minTouch)
                    .background(Theme.paper2.opacity(0.92), in: Circle())
                    .overlay(Circle().stroke(Theme.tealInk.opacity(0.32), lineWidth: 0.9))
            }
            .buttonStyle(.giltStandard).accessibilityLabel("定位舰队")
            if inSidePanel, !hasBackBar, let close = sidePanelClose {
                CardCloseButton(action: close)
            }
        }
        .padding(.horizontal, Theme.Layout.sectionInset).padding(.top, inSidePanel && !hasBackBar ? 12 : 2)

        StatStrip(tiles: [
            StatTile(label: "战船", value: "\(f.ships)艘", edit: f.status == "lost" ? nil : { withAnimation(Motion.panel) { tab = .reorganize } }),
            StatTile(label: "水兵", value: Names.wan(f.crew)),
            StatTile(label: "舰体", value: "\(Int((f.hull * 100).rounded()))%", fraction: f.hull, warn: f.hull < 0.35),
            StatTile(label: "海粮", value: "\(f.food)", fraction: Double(min(100, max(0, f.food / max(1, f.crew / 2)))) / 100, warn: f.food <= f.crew * 15),
        ])

        Group2 {
            HStack(spacing: 10) {
                InkIcon(glyph: .military, size: 16, weight: 1.75).foregroundStyle(Theme.goldDeep)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("水师提督：\(f.admiral ?? "未委任")").font(Theme.section).foregroundStyle(Theme.ink)
                        if let skillLabel = f.admiralSkillLabel, !skillLabel.isEmpty {
                            PaperTag(text: skillLabel, color: Theme.gold, size: 10)
                        }
                        if let bonus = f.admiralBonus, bonus > 0 {
                            PaperTag(text: "海战火力 +\(bonus)%", color: Theme.goldDeep, size: 10)
                        }
                        if f.repairActive == true {
                            PaperTag(text: "船坞抢修中", color: Theme.jade, size: 10)
                        }
                    }
                    Text(([f.admiralSkillNote, "战功 \(f.experience ?? 0)"]
                        .compactMap { $0 }.filter { !$0.isEmpty }).joined(separator: " · "))
                        .font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(2)
                }
                Spacer(minLength: 4)
                Button {
                    GameFeel.shared.tap()
                    runFleetCommand(scope: scope, fleet: f) { id in
                        let out = await model.armyAction("fleetAdmiral", armyId: id)
                        return CommandResult(ok: out.ok, message: out.message)
                    }
                } label: {
                    Text(f.admiral == nil ? "委任提督" : "易帅").font(Theme.caption).foregroundStyle(Theme.tealInk)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Theme.mark, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(Theme.goldRim, lineWidth: 0.85))
                }
                .buttonStyle(.giltStandard).disabled(f.status == "lost" || sending)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            Divider2()
            OrderExplanation(model: model, reading: UnitOrderReading(fleet: f))
                .id(ArmyRecordScope(model, f.id))
                .padding(.horizontal, 14).padding(.vertical, 6)
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        if f.status != "lost", f.ships > 0 {
            if let slip = f.rations, slip.day == model.state?.day {
                FleetRationLine(slip: slip)
            }
            PassageLedger(model: model, scope: .fleet(f.id), openArmy: openPassenger)
            UnitWatchControl(name: f.name, watched: f.watched == true) { [world = scope.world, epoch = scope.epoch, id = scope.id, nation = f.nation] selected in
                guard model.worldID == world, model.worldEpoch == epoch,
                      let live = model.resolveFleet(id: id, fallback: nil),
                      live.fleet.nation == nation, live.fleet.status != "lost" else {
                    return (false, "该舰队状态已变动，未能更新关注。")
                }
                return await model.armyAction("watchFleet", armyId: id, flag: selected)
            }
            .id(scope)
            .accessibilityIdentifier("fleet.watch")
            if let state = model.state {
                UnitTransferReceipts(state: state, id: f.id, nation: f.nation, fleet: true)
            }
        }

        ChipPicker(items: Tab.allCases.map { ($0, $0.rawValue) }, selection: $tab)
            .padding(.horizontal, Theme.Layout.pageInset)

        if !feedback.isEmpty {
            HStack(spacing: 8) {
                InkIcon(glyph: .edict, size: 14, weight: 1.7).foregroundStyle(Theme.seal)
                Text(feedback).font(Theme.label).foregroundStyle(Theme.seal)
            }
            .padding(.horizontal, Theme.Layout.sectionInset)
            .transition(.opacity)
        }
    }

    @ViewBuilder
    private func fleetOrdersSection(
        scope: FleetScope,
        map: WorldMap,
        f: GameState.Fleet,
        busy: Bool,
        curMission: String,
        enemyPortsCount: Int,
        rawEnemyPortsCount: Int,
        shownEnemy: [EnemyPortItem],
        friendlyPortsCount: Int,
        rawFriendlyPortsCount: Int,
        shownFriendly: [FriendlyPortItem],
        targetIsEnemy: Bool,
        canSailTarget: Bool
    ) -> some View {
        let sending = isSending(for: scope)
        let breakingBlockade = sending && pendingCommand?.isBreakBlockade == true

        SectionLabel("水师战略任务指令（五略）")
        Button {
            GameFeel.shared.tap()
            runFleetCommand(scope: scope, fleet: f, breakBlockade: true) { id in
                let out = await model.fleetBreakBlockade(id: id)
                return CommandResult(ok: out.ok, message: out.reason)
            }
        } label: {
            PrimaryLabel(title: breakingBlockade ? "正在下达驰援军令…" : "一键驰援破封锁 · 解围孤岛", symbol: "bolt.shield.fill")
        }
        .buttonStyle(PressStyle())
        .disabled(busy || sending)
        .padding(.horizontal, Theme.Layout.pageInset)

        Group2 {
            VStack(spacing: 7) {
                ForEach(MaritimeWarfare.FleetMission.allCases, id: \.rawValue) { m in
                    fleetMissionRow(scope: scope, f: f, mission: m, active: curMission == m.rawValue, busy: busy, sending: sending)
                }
            }
            .padding(12)
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        // 船坞扩建（1-3级）与船台自建舰队面板
        FleetShipyardPanel(model: model, fleet: f, map: map) { msg in
            guard model.worldID == scope.world,
                  model.worldEpoch == scope.epoch,
                  syncedScope == scope else { return }
            feedback = msg
        }
        .id(scope)

        Text("本国安全港每日可抢修一次，实际修补或补给后扣 100 金。港外下令会先安排返航。")
            .font(Theme.caption).foregroundStyle(Theme.ink2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Theme.Layout.pageInset)

        HStack(spacing: 10) {
            Button {
                GameFeel.shared.tap()
                runFleetCommand(scope: scope, fleet: f) { id in
                    let out = await model.armyAction("fleetRepair", armyId: id)
                    return CommandResult(ok: out.ok, message: out.message)
                }
            } label: {
                SecondaryLabel(title: "申请抢修", symbol: "wrench.and.screwdriver")
            }
            .disabled(busy || sending)

            if f.status != "lost" {
                let mine = f.manual || !f.patrol
                Button {
                    GameFeel.shared.tap()
                    runFleetCommand(scope: scope, fleet: f) { id in
                        let out = await model.armyAction("fleetManual", armyId: id, flag: !mine)
                        return CommandResult(ok: out.ok, message: out.message)
                    }
                } label: {
                    SecondaryLabel(title: mine ? "交还都督巡防" : "亲自统帅航向", symbol: mine ? "cpu" : "person.fill")
                }
                .disabled(sending)
            }
        }
        .buttonStyle(.giltStandard).padding(.horizontal, Theme.Layout.pageInset)

        if enemyPortsCount > 0 {
            HStack {
                SectionLabel("敌港封锁 · 跨海夺港", inset: false)
                Spacer()
                PaperTag(
                    text: rawEnemyPortsCount > enemyPortsCount
                        ? "交战目标 \(enemyPortsCount) 处（\(rawEnemyPortsCount) 港）"
                        : "交战目标 \(enemyPortsCount) 港",
                    color: Theme.danger,
                    size: 10
                )
            }
            .padding(.horizontal, Theme.Layout.sectionInset)
            Group2 {
                ForEach(shownEnemy, id: \.port.province) { item in
                    enemyPortRow(map: map, item: item)
                    if item.port.province != shownEnemy.last?.port.province { Divider2() }
                }
                if enemyPortsCount > 5 {
                    Divider2()
                    Button { withAnimation(Motion.panel) { allEnemyPorts.toggle() } } label: {
                        Text(allEnemyPorts
                             ? "收起敌方海港"
                             : (rawEnemyPortsCount > enemyPortsCount
                                ? "展开全部 \(enemyPortsCount) 处交战目标（\(rawEnemyPortsCount) 港）"
                                : "展开全部 \(enemyPortsCount) 处交战海港"))
                            .font(Theme.body).foregroundStyle(Theme.tealInk).frame(maxWidth: .infinity).padding(.vertical, 10)
                    }
                    .buttonStyle(.giltRow)
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }

        HStack {
            SectionLabel("本国海港 · 驻泊补粮", inset: false)
            Spacer()
            Button(action: pickOnMap) {
                GameActionLabel(title: "地图选港", symbol: "hand.tap").font(Theme.label).foregroundStyle(Theme.tealInk)
            }
            .buttonStyle(PressStyle()).disabled(busy || sending)
        }
        .padding(.horizontal, Theme.Layout.sectionInset)
        Group2 {
            if friendlyPortsCount == 0 {
                Text("本国当前没有已控制的海港").font(Theme.body).foregroundStyle(Theme.ink2).frame(maxWidth: .infinity).padding(.vertical, 16)
            }
            ForEach(shownFriendly, id: \.port.province) { item in
                friendlyPortRow(map: map, f: f, item: item)
                if item.port.province != shownFriendly.last?.port.province { Divider2() }
            }
            if friendlyPortsCount > 6 {
                Divider2()
                Button { withAnimation(Motion.panel) { allFriendlyPorts.toggle() } } label: {
                    Text(allFriendlyPorts
                         ? "收起"
                         : (rawFriendlyPortsCount > friendlyPortsCount
                            ? "展开全部 \(friendlyPortsCount) 处（\(rawFriendlyPortsCount) 港）"
                            : "展开全部 \(friendlyPortsCount) 港"))
                        .font(Theme.body).foregroundStyle(Theme.tealInk).frame(maxWidth: .infinity).padding(.vertical, 10)
                }
                .buttonStyle(.giltRow)
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        HStack(spacing: 10) {
            Button {
                guard canSailTarget else { return }
                let chosenTarget = target
                let isEnemy = targetIsEnemy
                let pName = map.meta.provinces.indices.contains(chosenTarget) ? map.meta.provinces[chosenTarget].name : ""
                GameFeel.shared.tap()
                runFleetCommand(scope: scope, fleet: f, onSuccess: {
                    if target == chosenTarget { target = -1 }
                }) { id in
                    let err = await model.fleetOrder(id: id, province: chosenTarget)
                    return CommandResult(
                        ok: err == nil,
                        message: err ?? (isEnemy ? "战舰起航，跨海夺取\(pName)港" : "起航，驶往\(pName)港")
                    )
                }
            } label: { PrimaryLabel(title: targetIsEnemy ? "起航夺港" : "拔锚起航", symbol: targetIsEnemy ? "flame.fill" : "sailboat") }
            .disabled(sending || !canSailTarget || busy)

            Button {
                GameFeel.shared.tap()
                runFleetCommand(scope: scope, fleet: f) { id in
                    let err = await model.fleetOrder(id: id, province: nil)
                    return CommandResult(ok: err == nil, message: err ?? "舰队已在当前海面下锚")
                }
            } label: { SecondaryLabel(title: "下锚待命", symbol: "stop.fill") }
            .disabled(sending || busy)
        }
        .buttonStyle(.giltStandard).padding(.horizontal, Theme.Layout.pageInset)
        .animation(Motion.fade, value: target)
    }

    @ViewBuilder
    private func fleetMissionRow(
        scope: FleetScope,
        f: GameState.Fleet,
        mission: MaritimeWarfare.FleetMission,
        active: Bool,
        busy: Bool,
        sending: Bool
    ) -> some View {
        Button {
            GameFeel.shared.tap()
            runFleetCommand(scope: scope, fleet: f) { id in
                let out = await model.armyAction("fleetMission", armyId: id, text: mission.rawValue)
                return CommandResult(ok: out.ok, message: out.message)
            }
        } label: {
            HStack(spacing: 10) {
                PaperTag(text: mission.label, color: active ? Theme.tealInk : Theme.jade, size: 11)
                Text(mission.note)
                    .font(Theme.caption)
                    .foregroundStyle(active ? Theme.ink : Theme.ink2)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                if active {
                    PaperTag(text: "奉行中", color: Theme.tealInk, size: 10)
                } else {
                    Text("传令").font(Theme.caption).foregroundStyle(Theme.tealInk)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(active ? Theme.tealInk.opacity(0.08) : Theme.paper2.opacity(0.55), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous).stroke(active ? Theme.goldRim : Theme.hairline, lineWidth: active ? 1.0 : 0.8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.giltRow).disabled(busy || sending)
    }

    @ViewBuilder
    private func enemyPortRow(map: WorldMap, item: EnemyPortItem) -> some View {
        let on = target == item.port.province
        let pName = map.meta.provinces[item.port.province].name + "港"
        let holderName = LiveNationLookup.name(item.port.occupier, state: model.state, map: map) ?? "敌军"
        let tagLabel = item.reclaim ? "收复本港" : (item.port.blockaded == true ? "已封锁" : "夺港封锁")
        let tagColor = item.reclaim ? Theme.gold : Theme.danger
        Button {
            withAnimation(Motion.tap) { target = on ? -1 : item.port.province }
        } label: {
            HStack(spacing: 10) {
                InkIcon(glyph: .war, size: 15, weight: 1.7)
                    .foregroundStyle(on ? Theme.danger : Theme.tealInk)
                    .frame(width: Theme.Layout.iconGutter)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(pName).font(Theme.section).foregroundStyle(Theme.ink)
                        PaperTag(text: tagLabel, color: tagColor, size: 10)
                    }
                    Text("现由\(holderName)把持 · 港控 \(Int(item.port.value.rounded()))%"
                         + (item.provincePortCount > 1 ? " · 同州 \(item.provincePortCount) 港 · 驶往首港" : ""))
                        .font(Theme.caption).foregroundStyle(Theme.ink2)
                }
                Spacer()
                Text("\(Int(item.distance)) 里").font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit()
                PortSelectDot(on: on, color: Theme.danger)
            }
            .padding(.horizontal, 16).padding(.vertical, 10).contentShape(Rectangle())
            .background(on ? Theme.mark : .clear)
        }
        .buttonStyle(.giltRow)
    }

    @ViewBuilder
    private func friendlyPortRow(map: WorldMap, f: GameState.Fleet, item: FriendlyPortItem) -> some View {
        let on = target == item.port.province
        Button {
            withAnimation(Motion.tap) { target = on ? -1 : item.port.province }
        } label: {
            HStack(spacing: 10) {
                InkIcon(glyph: .anchor, size: 15, weight: 1.7)
                    .foregroundStyle(on ? Theme.tealInk : Theme.ink2)
                    .frame(width: Theme.Layout.iconGutter)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(map.meta.provinces[item.port.province].name + "港").font(Theme.section).foregroundStyle(Theme.ink)
                        if item.port.province == f.port {
                            PaperTag(text: "现泊", color: Theme.jade, size: 10)
                        }
                        if item.port.owner != f.nation {
                            PaperTag(text: "占领港", color: Theme.gold, size: 10)
                        }
                    }
                    if item.provincePortCount > 1 {
                        Text("同州 \(item.provincePortCount) 港 · 驶往首港")
                            .font(Theme.caption).foregroundStyle(Theme.ink2)
                    }
                }
                Spacer()
                Text("\(Int(item.distance)) 里").font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit()
                PortSelectDot(on: on, color: Theme.tealInk)
            }
            .padding(.horizontal, 16).padding(.vertical, 11).contentShape(Rectangle())
            .background(on ? Theme.mark : .clear)
        }
        .buttonStyle(.giltRow)
    }

    @ViewBuilder
    private func fleetReorganizeSection(scope: FleetScope, f: GameState.Fleet, cls: (h: Int, l: Int, g: Int)) -> some View {
        let sending = isSending(for: scope)
        let draftCount = draftHeavy + draftLight + draftGunboats
        let draftTotal = max(1, draftCount)
        let hShare = Int((Double(draftHeavy) / Double(draftTotal) * 100).rounded())
        let lShare = Int((Double(draftLight) / Double(draftTotal) * 100).rounded())
        let gShare = max(0, 100 - hShare - lShare)
        let shipProf = MaritimeWarfare.shipClasses(for: HistoricalEra(rawValue: model.state?.historicalEra ?? "") ?? .medieval)
        SectionLabel("三舰种协同编制（\(shipProf.heavyShort) / \(shipProf.lightShort) / \(shipProf.supportShort)）")
        Group2 {
            VStack(alignment: .leading, spacing: 12) {
                let title = Text(draftCount > 0 ? "编制 \(draftCount) 艘 · 满员 \(draftCount * 200) 人" : "至少保留一艘船")
                    .font(Theme.section).foregroundStyle(Theme.ink)
                if draftCount > 0 {
                    let share = Text("\(shipProf.heavyShort) \(hShare)% · \(shipProf.lightShort) \(lShare)% · \(shipProf.supportShort) \(gShare)%")
                        .font(Theme.caption).foregroundStyle(Theme.tealInk)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) {
                            title.fixedSize()
                            Spacer(minLength: 0)
                            share.fixedSize()
                        }
                        VStack(alignment: .leading, spacing: 5) {
                            title
                            share
                        }
                    }
                    GeometryReader { geo in
                        let kinds = [draftHeavy, draftLight, draftGunboats].filter { $0 > 0 }.count
                        let unit = max(0, geo.size.width - CGFloat(max(0, kinds - 1)) * 2) / CGFloat(draftTotal)
                        HStack(spacing: 2) {
                            if draftHeavy > 0 { Rectangle().fill(Theme.tealInk).frame(width: unit * CGFloat(draftHeavy)) }
                            if draftLight > 0 { Rectangle().fill(Theme.jade).frame(width: unit * CGFloat(draftLight)) }
                            if draftGunboats > 0 { Rectangle().fill(Theme.gold).frame(width: unit * CGFloat(draftGunboats)) }
                        }
                        .clipShape(Capsule(style: .continuous))
                    }
                    .frame(height: 8)
                    .accessibilityHidden(true)
                } else {
                    title
                }

                shipClassStepper(
                    title: shipProf.heavyName,
                    note: "正面决战火力 +\(Int((Double(draftHeavy) / Double(draftTotal) * 16).rounded()))%，近海岸轰压制敌岸防工事",
                    color: Theme.seal,
                    count: $draftHeavy,
                    otherSum: draftLight + draftGunboats
                )
                Divider2()
                shipClassStepper(
                    title: shipProf.lightName,
                    note: "护航反潜屏护与破交截杀半径 +\(Int((Double(draftLight) / Double(draftTotal) * 34).rounded())) 里（反潜克制敌潜艇群）",
                    color: Theme.jade,
                    count: $draftLight,
                    otherSum: draftHeavy + draftGunboats
                )
                Divider2()
                shipClassStepper(
                    title: shipProf.supportName,
                    note: "\(shipProf.supportRoleNote)（封锁/破交效率 +\(Int((Double(draftGunboats) / Double(draftTotal) * 45).rounded()))%）",
                    color: Theme.gold,
                    count: $draftGunboats,
                    otherSum: draftHeavy + draftLight
                )

                Text(draftTotal > f.ships
                     ? "增编须停靠本国安全港，按新增舰种收取造舰费。新船沿用现有人员与海粮。"
                     : draftTotal < f.ships
                     ? "缩编须停靠本国安全港。超出定额的水兵与海粮将交回本港。"
                     : "舰数不变时可免费调配舰种。现有船伤、人员与海粮保留。")
                    .font(Theme.caption).foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)

                SealButton(
                    title: "确认整编（共 \(draftCount) 艘）",
                    disabled: sending || f.status == "lost" || draftCount == 0 || (draftHeavy == cls.h && draftLight == cls.l && draftGunboats == cls.g && draftTotal == f.ships)
                ) {
                    let spec = "\(draftHeavy),\(draftLight),\(draftGunboats)"
                    runFleetCommand(scope: scope, fleet: f) { id in
                        let out = await model.armyAction("fleetComposition", armyId: id, text: spec)
                        return CommandResult(ok: out.ok, message: out.message)
                    }
                }
            }
            .padding(14)
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        SectionLabel("水师舰号更定")
        Group2 {
            VStack(alignment: .leading, spacing: 10) {
                let trimmedName = newName.trimmingCharacters(in: .whitespaces)
                TextField("输入新舰号", text: $newName).paperField()
                SealButton(
                    title: "更定舰号",
                    disabled: sending || f.status == "lost" || trimmedName.isEmpty || trimmedName == f.name
                ) {
                    let trimmed = newName.trimmingCharacters(in: .whitespaces)
                    guard !trimmed.isEmpty, trimmed != f.name else { return }
                    runFleetCommand(scope: scope, fleet: f, onSuccess: {
                        if newName.trimmingCharacters(in: .whitespaces) == trimmed {
                            newName = trimmed
                        }
                    }) { id in
                        let err = await model.editFleet(id, ships: nil, name: trimmed)
                        return CommandResult(ok: err == nil, message: err ?? "舰队已更名为「\(trimmed)」")
                    }
                }
            }
            .padding(14)
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    @ViewBuilder
    private func fleetPortsSection(
        map: WorldMap,
        f: GameState.Fleet,
        tint: Color,
        enemies: Set<Int>,
        allMapPorts: [GameState.Port]
    ) -> some View {
        let allFleets = (model.state?.fleets ?? []).filter { $0.status != "lost" }
        let myShips = allFleets.filter { $0.nation == f.nation }.reduce(0) { $0 + $1.ships }
        let enemyShips = allFleets.filter { enemies.contains($0.nation) }.reduce(0) { $0 + $1.ships }
        let provincePortTotals = Dictionary(grouping: allMapPorts, by: \.province).mapValues(\.count)
        let myPortRows: [PortStatusRowItem] = {
            var provinceOrdinals: [Int: Int] = [:]
            var seenKeys: [String: Int] = [:]
            return allMapPorts.compactMap { p in
                let ord = (provinceOrdinals[p.province] ?? 0) + 1
                provinceOrdinals[p.province] = ord
                guard p.owner == f.nation || p.occupier == f.nation else { return nil }
                let baseKey = ProvinceHarbours.key(p)
                let dup = (seenKeys[baseKey] ?? 0) + 1
                seenKeys[baseKey] = dup
                let rowId = dup == 1 ? baseKey : "\(baseKey)#\(dup)"
                return PortStatusRowItem(
                    id: rowId,
                    port: p,
                    provinceOrdinal: ord,
                    provinceTotal: provincePortTotals[p.province] ?? 1
                )
            }
        }()
        let myPorts = myPortRows.map(\.port)
        let blockedMyPorts = myPorts.filter { $0.owner == f.nation && ($0.blockaded == true || $0.occupier != f.nation) }.count
        let heldCount = myPorts.filter { $0.occupier == f.nation }.count
        let activity = HarbourActivity(model.state)

        SectionLabel("制海权与海运对比")
        Group2 {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("本国战船 \(myShips) 艘").font(Theme.section).foregroundStyle(Theme.jade)
                    Spacer()
                    Text("交战敌舰 \(enemyShips) 艘").font(Theme.section).foregroundStyle(enemyShips > 0 ? Theme.danger : Theme.ink2)
                }
                let totalS = max(1, myShips + enemyShips)
                InkBar(fraction: Double(myShips) / Double(totalS), color: tint, height: 6)
                Text("实控海港 \(heldCount) 处 · 本土受阻 \(blockedMyPorts) 处")
                    .font(Theme.caption).foregroundStyle(Theme.ink2)
            }
            .padding(14)
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        SectionLabel("本国海港与封锁态势（\(myPorts.count) 港）")
        Group2 {
            if myPortRows.isEmpty {
                Text("本国当前无沿海港口").font(Theme.body).foregroundStyle(Theme.ink2).frame(maxWidth: .infinity).padding(.vertical, 16)
            }
            ForEach(Array(myPortRows.enumerated()), id: \.element.id) { idx, row in
                myPortStatusRow(map: map, f: f, tint: tint, item: row, activity: activity)
                if idx < myPortRows.count - 1 { Divider2() }
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        let myYards = (model.state?.yards ?? []).filter { $0.nation == f.nation }
        if !myYards.isEmpty {
            SectionLabel("船坞建造队列")
            Group2 {
                ForEach(Array(myYards.enumerated()), id: \.offset) { idx, y in
                    HStack {
                        InkIcon(glyph: .settings, size: 15, weight: 1.7).foregroundStyle(Theme.seal).frame(width: Theme.Layout.iconGutter)
                        Text(y.name).font(Theme.section).foregroundStyle(Theme.ink)
                        Spacer()
                        PaperTag(text: "建造中 · 约 \(max(1, Int(y.months.rounded()))) 个月下水", color: Theme.gold, size: 10)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    if idx < myYards.count - 1 { Divider2() }
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    @ViewBuilder
    private func myPortStatusRow(map: WorldMap, f: GameState.Fleet, tint: Color, item: PortStatusRowItem, activity: HarbourActivity) -> some View {
        let p = item.port
        let baseName = map.meta.provinces.indices.contains(p.province) ? map.meta.provinces[p.province].name + "港" : "海港"
        let pName = item.provinceTotal > 1 ? "\(baseName) · 第\(item.provinceOrdinal)港" : baseName
        let occupiedEnemy = p.owner != f.nation && p.occupier == f.nation
        let blockaded = !occupiedEnemy && (p.blockaded == true || (p.owner == f.nation && p.occupier != f.nation))
        let contested = p.value < 99.5
        HStack(spacing: 10) {
            InkIcon(glyph: .anchor, size: 15, weight: 1.7)
                .foregroundStyle(blockaded ? Theme.danger : occupiedEnemy ? Theme.gold : Theme.jade)
                .frame(width: Theme.Layout.iconGutter)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(pName).font(Theme.section).foregroundStyle(Theme.ink)
                    if blockaded {
                        let occName = p.occupier != f.nation ? (LiveNationLookup.name(p.occupier, state: model.state, map: map) ?? "敌舰") : "敌舰"
                        PaperTag(text: "遭\(occName)封锁", color: Theme.danger, size: 10)
                    } else if occupiedEnemy {
                        PaperTag(text: "实控敌港", color: Theme.goldDeep, size: 10)
                    } else if contested {
                        PaperTag(text: "港湾交锋", color: Theme.seal, size: 10)
                    } else {
                        PaperTag(text: "海路畅通", color: Theme.jade, size: 10)
                    }
                }
                if occupiedEnemy, let status = activity.status(p) {
                    Text(status).font(Theme.kai(13)).foregroundStyle(Theme.tealInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    Text("港控度 \(Int(p.value.rounded()))%").font(Theme.kai(12)).foregroundStyle(Theme.ink2)
                    InkBar(fraction: p.value / 100.0, color: blockaded ? Theme.danger : tint, height: 4).frame(width: 68)
                }
            }
            Spacer()
            Button { [world = model.worldID, epoch = model.worldEpoch] in
                guard world == model.worldID, epoch == model.worldEpoch else { return }
                GameFeel.shared.tap()
                model.controller.fly(x: Double(p.x), y: Double(p.y))
            } label: {
                Text("查看").font(Theme.caption).foregroundStyle(Theme.tealInk)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Theme.mark, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(Theme.goldRim, lineWidth: 0.75))
            }
            .buttonStyle(.giltStandard)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }

    @ViewBuilder
    private func shipClassStepper(title: String, note: String, color: Color, count: Binding<Int>, otherSum: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Capsule(style: .continuous).fill(color).frame(width: 6, height: 32)
                Text(title).font(Theme.section).foregroundStyle(Theme.ink)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                HStack(spacing: 2) {
                    Button {
                        GameFeel.shared.tap()
                        if count.wrappedValue > 0 && (count.wrappedValue + otherSum) > 1 {
                            count.wrappedValue -= 1
                        }
                    } label: {
                        Text("−").font(Theme.section).foregroundStyle(Theme.ink)
                            .padding(.horizontal, 11).padding(.vertical, 4)
                            .background(Theme.paper2, in: Capsule(style: .continuous))
                            .overlay(Capsule(style: .continuous).stroke(Theme.ink.opacity(0.15), lineWidth: 0.8))
                            .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())

                    Text("\(count.wrappedValue)艘").font(Theme.section).foregroundStyle(Theme.ink).monospacedDigit().fixedSize().frame(minWidth: 38)

                    Button {
                        GameFeel.shared.tap()
                        if (count.wrappedValue + otherSum) < 12 {
                            count.wrappedValue += 1
                        }
                    } label: {
                        Text("+").font(Theme.section).foregroundStyle(Theme.ink)
                            .padding(.horizontal, 11).padding(.vertical, 4)
                            .background(Theme.paper2, in: Capsule(style: .continuous))
                            .overlay(Capsule(style: .continuous).stroke(Theme.ink.opacity(0.15), lineWidth: 0.8))
                            .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                }
            }
            Text(note).font(Theme.caption).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func isSending(for scope: FleetScope) -> Bool {
        pendingCommand?.scope == scope
    }

    private func isCurrent(_ scope: FleetScope, pending: PendingCommand) -> Bool {
        model.worldID == scope.world
            && model.worldEpoch == scope.epoch
            && syncedScope == scope
            && pendingCommand == pending
    }

    private func liveFleetMatches(_ f: GameState.Fleet, in scope: FleetScope) -> Bool {
        guard model.worldID == scope.world,
              model.worldEpoch == scope.epoch, scope.id == f.id, !scope.id.isEmpty,
              let live = model.resolveFleet(id: scope.id, fallback: nil) else {
            return false
        }
        return live.fleet.nation == f.nation && live.fleet.status != "lost"
    }

    private func runFleetCommand(
        scope: FleetScope,
        fleet f: GameState.Fleet,
        breakBlockade: Bool = false,
        onSuccess: (@MainActor () -> Void)? = nil,
        action: @escaping @MainActor (String) async -> CommandResult
    ) {
        guard model.worldID == scope.world,
              model.worldEpoch == scope.epoch,
              syncedScope == scope,
              !isSending(for: scope) else {
            return
        }
        guard liveFleetMatches(f, in: scope) else {
            feedback = "该舰队状态已变动，未能下达军令。"
            GameFeel.shared.notify(.error)
            return
        }
        let pending = PendingCommand(scope: scope, token: UUID(), isBreakBlockade: breakBlockade)
        pendingCommand = pending
        Task { @MainActor in
            defer {
                if pendingCommand == pending {
                    pendingCommand = nil
                }
            }
            guard isCurrent(scope, pending: pending) else { return }
            guard liveFleetMatches(f, in: scope) else {
                feedback = "该舰队状态已变动，未能下达军令。"
                GameFeel.shared.notify(.error)
                return
            }
            let out = await action(scope.id)
            guard isCurrent(scope, pending: pending), liveFleetMatches(f, in: scope) else { return }
            if let message = out.message, !message.isEmpty {
                feedback = message
            }
            if out.ok {
                onSuccess?()
            }
            GameFeel.shared.notify(out.ok ? .success : .error)
        }
    }

    private func syncScope(_ next: FleetScope?, fleet: GameState.Fleet?) {
        guard syncedScope != next else { return }
        syncedScope = next
        pendingCommand = nil
        target = -1
        feedback = ""
        allFriendlyPorts = false
        allEnemyPorts = false
        if let next, let f = model.resolveFleet(id: next.id, fallback: nil)?.fleet ?? fleet {
            let cls = FleetText.classes(f)
            draftHeavy = cls.h
            draftLight = cls.l
            draftGunboats = cls.g
            newName = f.name
        } else {
            draftHeavy = 1
            draftLight = 1
            draftGunboats = 1
            newName = ""
        }
    }
}

/// One army order as a small paper chip: symbol over a two-character name.
struct ArmyChip: View {
    let title: String; let symbol: String
    var disabled = false
    var danger = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Group {
                    if let g = GameActionLabel.glyph(for: symbol) {
                        InkIcon(glyph: g, size: 17, weight: 1.75)
                    } else {
                        InkIcon(glyph: .military, size: 17, weight: 1.75)
                    }
                }
                .frame(height: 19)
                Text(title).font(Theme.label).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(danger ? Theme.seal : Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(danger ? Theme.seal.opacity(0.055) : Theme.paperLight.opacity(0.88), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(danger ? Theme.seal.opacity(0.36) : Theme.hairline, lineWidth: 0.75))
            .contentShape(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .disabled(disabled).opacity(disabled ? 0.45 : 1)
    }
}

/// Every arm in a grid of paper chips, the chosen one's strengths beneath.
struct UnitGrid: View {
    @Binding var selection: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(UnitKinds.kinds, id: \.key) { k in
                    let on = k.key == selection
                    Button {
                        GameFeel.shared.tap()
                        withAnimation(Motion.tap) { selection = k.key }
                    } label: {
                        Text(k.name).font(Theme.label).foregroundStyle(on ? Theme.tealInk : Theme.ink).lineLimit(1).minimumScaleFactor(0.7)
                            .padding(.vertical, 9).frame(maxWidth: .infinity)
                            .background(on ? Theme.mark : Theme.paper2, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(on ? Color.clear : Theme.ink.opacity(0.15), lineWidth: 0.85))
                            .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                }
            }
            if let k = UnitKinds.byKey[selection] {
                Text(k.note).font(Theme.label).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
