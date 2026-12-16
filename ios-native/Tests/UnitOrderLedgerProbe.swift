import Foundation

/// 编译本文件、ArmyOrderExplanationModel.swift、ArmyCommandPhrase.swift 和 UnitOrderLedger.swift，导入同版 LieguojiCore。
#if canImport(LieguojiCore)
import LieguojiCore
#endif

@main struct UnitOrderLedgerProbe {
    static func army(_ target: Int?, id: String = "same", travel: String = "moving", status: String = "idle",
                     note: String? = nil, dispatch: String? = nil, manual: Bool = false, watched: Bool = false) -> UnitOrderReading {
        var fields: [String: Any] = [
            "id": id, "name": "第七军", "nation": 2, "troops": 1234, "unit": "Infantry",
            "status": status, "travel": travel, "province": 3, "supplies": 81,
            "morale": 12, "x": 20, "y": 30, "manual": manual
        ]
        if let target { fields["destination"] = target }
        if let note { fields["routeNote"] = note }
        if let dispatch { fields["dispatchNote"] = dispatch }
        if watched { fields["watched"] = true }
        let data = try! JSONSerialization.data(withJSONObject: fields)
        let a = try! JSONDecoder().decode(GameState.Army.self, from: data)
        return UnitOrderReading(army: a)
    }

    static func fleet(_ port: Int, reason: String, decision: String = "waiting", escort: Bool = false) -> UnitOrderReading {
        let fields: [String: Any] = [
            "id": "same", "name": "东海", "nation": 2, "ships": 3, "crew": 180,
            "food": 44, "hull": 0.92, "status": "sailing", "travel": "moving",
            "x": 10, "y": 18, "manual": false, "patrol": true,
            "decision": decision, "port": port, "reason": reason, "escorting": escort
        ]
        let data = try! JSONSerialization.data(withJSONObject: fields)
        let f = try! JSONDecoder().decode(GameState.Fleet.self, from: data)
        return UnitOrderReading(fleet: f)
    }

    static func main() {
        let ledger = UnitOrderLedger()
        var session = UnitOrderLedger.Session(world: UUID(), epoch: 1)
        var dateReads = 0, nameReads = 0, tests = 0
        func check(_ ok: Bool, _ what: String) {
            precondition(ok, what)
            tests += 1
        }
        func date(_ day: Int) -> String { dateReads += 1; return "观察日 \(day)" }
        func receive(_ r: UnitOrderReading, day: Int = 1) -> [UnitOrderLedger.Change] {
            ledger.receive(r, session: session, day: day, date: date(day)) {
                nameReads += 1
                return [1: "江陵", 2: "建业", 3: "广州"][$0]
            }
        }
        let issue = "回撤受阻 · 暂时没有可走的返程路线。"
        for travel in ["arrived", "halted"] {
            let stopped = army(-1, travel: travel, status: "retreating", note: issue)
            check(stopped.note == issue && stopped.headline == issue, "失城后无路回撤保留真实原因")
            check(army(nil, travel: travel, status: "retreating", note: issue, manual: true).note == nil, "手动接管")
            check(army(3, travel: travel, status: "retreating", note: issue).note == nil, "已有目标")
            check(army(nil, travel: travel, status: "retreating", note: "领守旧地").note == nil, "旧指令")
            check(army(nil, travel: travel, status: "idle", note: issue).note == nil, "已结束的撤退")
        }
        check(ArmyOrderExplanationModel.stalledWithdrawal(status: "retreating", travel: "arrived", manual: false,
              destination: nil, embarked: true, note: issue) == nil, "渡海由承运记录说明")
        check(army(nil, travel: "arrived", status: "retreating", note: "回撤受阻 ·   ").note == nil, "无原因")
        check(army(3, travel: "moving", status: "retreating", note: issue).note == nil, "恢复行军")
        for (remaining, text) in [(0,"断粮"),(1,"粮草告急"),(15,"粮草告急"),(16,"粮草偏紧"),(45,"粮草偏紧"),(46,"粮草充足")] {
            check(ArmyOrderExplanationModel.supplyLabel(remaining, encircled:false) == text, "粮草独立判断")
            check(ArmyOrderExplanationModel.supplyLabel(remaining, encircled:true) == text + " · 被围", "确有合围")
        }
        let due = army(-1, travel: "arrived", status: "retreating", note: issue + " · 3 日内复查")
        for suffix in [" · 2 日内复查", " · 一日内复查", ""] {
            let later = army(-1, travel: "arrived", status: "retreating", note: issue + suffix)
            check(later.changes(from: due) { _ in nil }.isEmpty, "复查倒计时不算改令")
        }
        let updated = army(-1, travel: "arrived", status: "retreating", note: "回撤受阻 · 另一条原因")
        check(!updated.changes(from: due) { _ in nil }.isEmpty, "实际受阻原因变化")
        let a = army(1, note: "山路，预计十二日抵达")
        let f = fleet(1, reason: "港口补给不足")
        check(receive(a).isEmpty && receive(f).isEmpty, "首帧不能捏造历史")
        check(a != f && ledger.unitCount == 2, "海陆同 ID 隔离")
        check(a.note == nil && a.headline.contains("未记录"), "ETA 不是调度原因")
        let manualMove = army(2, note: "预计明日抵达", dispatch: "旧调度", manual: true)
        check(manualMove.note == nil && !manualMove.headline.contains("旧调度")
            && !manualMove.headline.contains("未记录"), "玩家接手后只显示当前命令")
        let inCombat = army(1, status: "fighting", dispatch: "旧调度", manual: true)
        check(inCombat.note == nil && inCombat.headline.contains("交战")
            && !inCombat.headline.contains("未记录"), "交战中不复用旧令")
        check(army(1, travel: "blocked", note: "渡口已封", manual: true).headline == "渡口已封", "手令受阻优先实际理由")
        let withdrawal = "回撤 · 原撤退终点已失去通行权，改走核准的返乡路线。"
        check(army(1, status: "retreating", dispatch: withdrawal).headline == withdrawal, "核对过的撤回原因")
        check(army(1, status: "retreating", dispatch: "旧调度").note == nil, "撤回不沿用进攻理由")
        check(army(1, status: "retreating", dispatch: withdrawal, manual: true).note == nil, "接管不沿用撤回令")
        check(army(nil, status: "retreating", dispatch: withdrawal).note == nil, "丢失目的地不得沿用撤回令")
        check(army(1, travel: "blocked", status: "retreating", note: "前方受阻", dispatch: withdrawal).note == "前方受阻", "受阻优先")
        let received = army(1, note: "山路，预计十二日抵达", dispatch: "前往边境集结")
        check(received.headline == "前往边境集结", "移动时收到的原因独立显示")
        check(received == army(1, note: "山路，预计九日抵达", dispatch: "前往边境集结"), "预计用时不影响军令")
        check(army(2, dispatch: "军机调度：分兵把守边境。").headline == "分兵把守边境。", "去掉重复标题")
        check(army(nil, travel: "halted", note: "陆军无法从无港海岸直接踏海，需经己方海港登船。").headline == "这段海岸不能登船，需经己方港口出发。", "不能把一处登船点误报成全国无港")
        check(army(2, dispatch: "按原目标优先级选定真实陆地，并通过当前外交通行和海陆路径校验。").headline.contains("出发时"), "出发时可通行不等于永久许可")
        check(f.headline == "港口补给不足", "原始调度说明")
        check(army(nil, travel: "blocked", note: "渡口封闭").headline == "渡口封闭", "实际受阻说明")
        check(receive(army(1, note: "山路，预计九日抵达", watched: true)).isEmpty, "关注和 ETA 不写历史")
        check(receive(fleet(1, reason: "", decision: "")).isEmpty, "精简帧不虚构取消")
        check(receive(f).isEmpty, "完整字段恢复不虚构改道")
        check(receive(army(nil)).isEmpty && receive(a).isEmpty, "缺地点不猜目标")
        check(dateReads == 0 && nameReads == 0, "相同快照不做日期和地点格式化")
        let redirected = receive(army(2))
        check(redirected.count == 1 && redirected[0].differences == ["本段终点　江陵 → 建业"], "只标路径末州")
        check(redirected[0].note == nil, "不能从改道结果倒推原因")
        let rerouted = receive(fleet(3, reason: "港口封闭", escort: true))
        check(rerouted.count == 1 && rerouted[0].differences == ["指派港　江陵 → 广州", "开始护航"], "港口和护航变化同帧归一")
        check(rerouted[0].note == "港口封闭" && rerouted[0].date == "观察日 1", "原因与日期保存")
        let changed = receive(fleet(3, reason: "等待补给", escort: true))
        check(changed.count == 2 && changed[0].differences == ["调度说明有变"], "同日两次变化")
        check(changed[0].id != changed[1].id, "同日变化独立 ID")
        check(changed[0].previousNote == "港口封闭" && changed[0].note == "等待补给", "只展示真实记录的说明变化")
        check(redirected[0].previousNote == nil, "没有说明时不构造此前说明")
        let manual = receive(army(2, manual: true))
        check(manual.first?.differences == ["未手动接管 → 玩家指挥"], "手令与关注分开")
        for day in 2...10 { _ = receive(army(day % 2 + 1), day: day) }
        let capped = receive(army(1), day: 10)
        check(capped.count == 6 && capped.first?.day == 10 && capped.last?.day == 5, "每队六条，最近在前")
        check(receive(army(2), day: 4).isEmpty && ledger.unitCount == 1, "倒退日序清空")
        for i in 0..<45 { _ = receive(army(2, id: "unit\(i)"), day: 4) }
        check(ledger.unitCount == 32 && receive(army(1), day: 4).isEmpty, "按最近接触淘汰整页")
        check(receive(army(1, id: String(repeating: "队", count: 500)), day: 4).isEmpty, "过长 ID 不截短复用")
        let text = String(repeating: "远", count: 9000)
        let bounded = fleet(1, reason: text).headline
        check(bounded.utf8.count <= 320 && !bounded.contains("�"), "说明限长不损坏中文")
        check(fleet(2, reason: "原命令巡航", decision: "busy").headline.hasPrefix("正在交战"), "交战时区分原指令")
        check(fleet(2, reason: "", decision: "").headline.contains("未记录"), "空原因不捏造巡航动机")
        check(army(1).changes(from: army(2), lookup: { _ in nil }) == ["本段终点已变更，地名无法区分"], "地图缺地点时不越界")
        check(army(1).changes(from: fleet(1, reason: "任务"), lookup: { _ in nil }).isEmpty, "不同类型不能互相比对")
        session = .init(world: session.world, epoch: 2)
        check(receive(army(3), day: 4).isEmpty && ledger.unitCount == 1, "读档后同 ID 无旧历史")
        session = .init(world: UUID(), epoch: 2)
        check(receive(army(1), day: 4).isEmpty && ledger.unitCount == 1, "切世界清空")
        ledger.reset()
        check(ledger.unitCount == 0, "回标题明确重置")
        print("PASS UnitOrderLedger \(tests) checks")
    }
}
