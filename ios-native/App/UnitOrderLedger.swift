import Foundation
import LieguojiCore

/// 只摘录详情实际收到的字段。绝不从相邻两帧推断下令者、取消原因或中途经过的地点。
struct UnitOrderReading: Equatable {
    enum Kind: Hashable { case army, fleet }
    struct Key: Hashable {
        let kind: Kind
        let id: String
    }

    let key: Key
    let manual: Bool
    let target: Int?
    let state: String
    let travel: String
    let activity: String?
    let assignment: String?
    let note: String?
    let embarked: Bool
    let escorting: Bool
    let blockading: Bool
    let repairing: Bool

    // 历史不持有网络包、地图、原始长文本或行军折点。超长 ID 不截短后复用。
    static func bounded(_ value: String?, bytes: Int = 320) -> String? {
        guard let value, !value.isEmpty else { return nil }
        let prefix = value.utf8.prefix(bytes + 1)
        var short = value
        if prefix.count > bytes {
            var cut = prefix.prefix(max(0, bytes - 3))
            while !cut.isEmpty, String(bytes: cut, encoding: .utf8) == nil { cut = cut.dropLast() }
            short = String(decoding: cut, as: UTF8.self) + "…"
        }
        let clean = short.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

    private static func isBlockedRouteNote(_ note: String) -> Bool {
        note.hasPrefix("前方湖面阻隔")
            || note.hasPrefix("受阻停步")
            || note.hasPrefix("前方受阻")
            || note.hasPrefix("回撤受阻 · ")
    }

    // Shorten only known engine phrases. A rejected coast doesn't tell us
    // whether any other port exists, or which diplomatic boundary blocks it.
    private static func armyExplanation(_ source: String?) -> String? {
        guard let note = bounded(source) else { return nil }
        switch note {
        case "陆军无法从无港海岸直接踏海，需经己方海港登船。":
            return "这段海岸不能登船，需经己方港口出发。"
        case "按原目标优先级选定真实陆地，并通过当前外交通行和海陆路径校验。":
            return "按原定顺序选定目标，出发时路线可通行。"
        default:
            let prefix = "军机调度："
            return note.hasPrefix(prefix) ? bounded(String(note.dropFirst(prefix.count))) : note
        }
    }

    static func withdrawalIssue(_ a: GameState.Army) -> String? {
        guard a.status == "retreating", a.province >= 0 else { return nil }
        return ArmyOrderExplanationModel.stalledWithdrawal(
            status: a.status, travel: a.travel, manual: a.manual, destination: a.destination,
            embarked: a.embarked == true, note: bounded(a.routeNote))
    }

    init(army a: GameState.Army) {
        key = Key(kind: .army, id: a.id)
        manual = a.manual
        target = a.destination.flatMap { $0 >= 0 ? $0 : nil }
        state = Self.bounded(a.status, bytes: 48) ?? ""
        travel = Self.bounded(a.travel, bytes: 48) ?? ""
        // 旧帧可能在撤退、交锋或接管后仍携带前一道自动命令。先隔离旧字段，
        // 避免它们既盖过当前状态，又被写进本次变化的“当时说明”。
        let interrupted = manual || state == "fighting" || state == "retreating"
        activity = interrupted ? nil : Self.bounded(a.duty, bytes: 48)
        let priorOrder = interrupted || activity == "converging"
        assignment = priorOrder ? nil : Self.bounded(a.mission, bytes: 48)
        // 行进中的 routeNote 描述地形和动态 ETA，不是触发改道的原因；
        // 非交战态下 travel == "blocked" 复用 Core 的实时 routeNote（含手动指挥与撤退受阻），
        // 非 blocked 状态不沿用旧受阻原因，缺明确原因时置空不猜测。
        let blocked = travel == "blocked"
        let rawNote: String?
        if blocked && state != "fighting" {
            rawNote = a.routeNote
        } else if let issue = Self.withdrawalIssue(a) {
            rawNote = issue
        } else if !manual, state == "retreating", travel == "moving", target != nil,
                  let dispatch = a.dispatchNote, dispatch.hasPrefix("回撤 · ") {
            // Only the engine's verified withdrawal receipt may explain a retreat.
            rawNote = dispatch
        } else if priorOrder {
            rawNote = nil
        } else if travel == "moving" {
            rawNote = a.dispatchNote
        } else {
            let candidate = Self.bounded(a.routeNote)
            rawNote = candidate.flatMap { Self.isBlockedRouteNote($0) ? nil : $0 }
        }
        note = Self.armyExplanation(rawNote)
        embarked = a.embarked == true
        escorting = false
        blockading = false
        repairing = false
    }

    init(fleet f: GameState.Fleet) {
        key = Key(kind: .fleet, id: f.id)
        manual = f.manual
        // NativeView 的 port 来自 assignedPortId，不能当成当前停泊港或已经抵达。
        target = f.port >= 0 ? f.port : nil
        state = Self.bounded(f.status, bytes: 48) ?? ""
        travel = Self.bounded(f.travel, bytes: 48) ?? ""
        // 海战中的 busy 来自接触判定，原自动调度行的 reason 可能仍是旧任务。
        let busy = f.decision == "busy"
        let interrupted = manual || state == "fighting" || state == "retreating" || busy
        activity = interrupted && !busy ? nil : Self.bounded(f.decision, bytes: 48)
        assignment = interrupted ? nil : Self.bounded(f.mission, bytes: 48)
        note = interrupted ? nil : Self.bounded(f.reason)
        embarked = false
        escorting = f.escorting == true
        blockading = f.blockading == true
        repairing = f.repairActive == true
    }

    var targetTitle: String { key.kind == .army ? "本段终点" : "指派港" }
    var command: String { manual ? "玩家指挥" : "未手动接管" }

    private static let labels = [
        "idle": "待命", "moving": "行进", "fighting": "交战", "sieging": "围城",
        "retreating": "撤退", "garrison": "驻守", "reorganizing": "整编", "destroyed": "离场",
        "embarked": "在船上", "arrived": "抵达", "halted": "停止", "blocked": "受阻",
        "land": "陆上", "sea": "海上", "embarking": "登船", "disembarking": "下船",
        "docked": "停泊", "anchored": "下锚", "sailing": "航行", "lost": "已损失",
        "patrol": "巡弋", "escorting": "护航", "blockading": "封锁", "repairing": "修整",
        "attacking": "进攻", "supporting": "驰援", "guarding": "驻防", "staging": "集结",
        "assembling": "远征集结", "outbound": "远征出航", "returning": "返航",
        "resupply": "回港补给", "manual": "玩家指挥", "no-route": "暂时无路可通", "converging": "向友军靠拢",
        "busy": "交战", "waiting": "待命", "escort": "护航", "raid": "破交",
        "blockade": "封锁", "refit": "归港修整"
    ]

    var headline: String {
        if let note { return note }
        if key.kind == .army, let current = ArmyCommandPhrase.current(
            manual: manual, state: state, travel: travel, hasTarget: target != nil,
            embarked: embarked, duty: activity
        ) { return current }
        let fact: String
        if state == "fighting" || activity == "busy" { fact = "正在交战" }
        else if state == "retreating" {
            if travel == "blocked" { fact = "撤退受阻" }
            else if key.kind == .army && (travel == "arrived" || travel == "halted") { fact = "回撤停驻" }
            else { fact = "正在撤退" }
        }
        else if manual { fact = travel == "blocked" ? "玩家指挥中，行程受阻" : "玩家指挥中" }
        else if activity == "converging" && travel == "blocked" { fact = "汇合途中受阻" }
        else if travel == "blocked" { fact = "行程受阻" }
        else if repairing { fact = "正在修整" }
        else if blockading { fact = "正在封锁" }
        else if escorting { fact = "正在护航" }
        else if let activity, let label = Self.labels[activity] { fact = label }
        else if let assignment, let label = Self.labels[assignment] { fact = label }
        else { fact = Self.labels[travel] ?? Self.labels[state] ?? "当前任务" }
        return "\(fact)，具体缘由未记录。"
    }

    func targetName(_ lookup: (Int) -> String?) -> String {
        guard let target else { return "未标明" }
        return Self.bounded(lookup(target), bytes: 120) ?? "地点不可用"
    }

    // A countdown to the next check is useful on the live card, but its
    // passage alone must not create a fresh entry in the command history.
    private static func orderReason(_ note: String) -> String {
        guard note.hasPrefix("回撤受阻 · "), let split = note.range(of: " · ", options: .backwards) else { return note }
        let tail = note[split.upperBound...]
        guard tail == "一日内复查" || (tail.hasSuffix(" 日内复查") && Int(tail.dropLast(5)) != nil) else { return note }
        return String(note[..<split.lowerBound])
    }

    /// 不把精简帧中缺失的 mission、decision、duty、reason 当成取消或改令。
    func changes(from old: Self, lookup: (Int) -> String?) -> [String] {
        guard key == old.key else { return [] }
        var result: [String] = []
        if old.manual != manual { result.append("\(old.command) → \(command)") }
        if let target, let previous = old.target, target != previous {
            let from = old.targetName(lookup), to = targetName(lookup)
            result.append(from == to ? "\(targetTitle)已变更，地名无法区分" : "\(targetTitle)　\(from) → \(to)")
        }
        func code(_ title: String, _ before: String?, _ after: String?) {
            guard let before, let after, before != after,
                  let a = Self.labels[before], let b = Self.labels[after], a != b else { return }
            result.append("\(title)　\(a) → \(b)")
        }
        code("状态", old.state, state)
        code("行程", old.travel, travel)
        code("调度", old.activity, activity)
        code("任务", old.assignment, assignment)
        if old.embarked != embarked { result.append(embarked ? "转为乘船" : "结束乘船") }
        if old.escorting != escorting { result.append(escorting ? "开始护航" : "结束护航") }
        if old.blockading != blockading { result.append(blockading ? "开始封锁" : "结束封锁") }
        if old.repairing != repairing { result.append(repairing ? "开始修整" : "结束修整") }
        if result.isEmpty, let note, let previous = old.note, previous != note,
           Self.orderReason(note) != Self.orderReason(previous) { result.append("调度说明有变") }
        return result
    }
}

/// 随 GameModel 存活，不进存档、不写引擎；只观察详情里已解析出的单个单位。
final class UnitOrderLedger {
    struct Session: Equatable {
        let world: UUID
        let epoch: Int
    }
    struct Change: Identifiable {
        let id: UInt64
        let day: Int
        let date: String
        let differences: [String]
        let note: String?
        /// 仅当说明文字确有改动且此前有说明时保存，已按 bounded 限长，不推断缘由。
        var previousNote: String? = nil
    }
    private struct Page {
        var reading: UnitOrderReading
        var rows: [Change] = []
        var touched: UInt64 = 0
    }
    static let maxUnits = 32
    static let maxChanges = 6
    private var pages: [UnitOrderReading.Key: Page] = [:]
    private var sequence: UInt64 = 0
    private var lastDay: Int?
    private var session: Session?
    var unitCount: Int { pages.count }

    func reset() {
        pages.removeAll(keepingCapacity: false)
        lastDay = nil
        session = nil
    }

    func receive(_ next: UnitOrderReading, session incoming: Session, day: Int,
                 date: @autoclosure () -> String, province: (Int) -> String?) -> [Change] {
        if session != incoming || (lastDay.map { day < $0 } ?? false) {
            reset()
            session = incoming
        }
        lastDay = day
        guard !next.key.id.isEmpty, next.key.id.utf8.prefix(161).count <= 160 else { return [] }
        sequence &+= 1
        if pages[next.key] == nil {
            if pages.count >= Self.maxUnits,
               let oldest = pages.min(by: { $0.value.touched < $1.value.touched })?.key {
                pages.removeValue(forKey: oldest)
            }
            pages[next.key] = Page(reading: next, touched: sequence)
            return []
        }
        guard var page = pages[next.key] else { return [] }
        page.touched = sequence
        if page.reading != next {
            let changes = next.changes(from: page.reading, lookup: province)
            if !changes.isEmpty {
                let row = Change(id: sequence, day: day, date: UnitOrderReading.bounded(date(), bytes: 120) ?? "第\(day)日",
                                 differences: changes, note: next.note,
                                 previousNote: next.note != nil && next.note != page.reading.note ? page.reading.note : nil)
                if page.rows.count >= Self.maxChanges { page.rows.removeLast() }
                page.rows.insert(row, at: 0)
            }
            page.reading = next
        }
        pages[next.key] = page
        return page.rows
    }
}
