import Foundation

@main struct HistoryDecisionTextProbe {
    static func main() {
        let long = "第10日 · 约翰·肯尼迪在任 · 两国停战 · 时令已到10月"
        let lines = EventEvidenceFormatter.detailLines(for: .init(title: "触发依据", detail: long))
        precondition(lines == ["第10日", "约翰·肯尼迪在任", "两国停战", "时令已到10月"])
        precondition(EventEvidenceFormatter.detailLines(for: .init(title: "恢复经过", detail: long)) == [long])
        let brief = "开局 · 两国停战 · 时令已到10月"
        precondition(EventEvidenceFormatter.detailLines(for: .init(title: "触发依据", detail: brief)) == [brief])

        let player = HistoryDecisionText.lines(title: " 另议 ", historical: false, manual: true,
            day: 0, awaiting: false, changes: [" 甲离任，乙接任 ", "甲离任，乙接任", ""],
            reason: "此前未达成协议", delayedDay: nil)
        precondition(player.count == 3 && player[0] == "开局当日玩家亲选「另议」，改写史实")
        precondition(player[1].contains("此前未达成协议") && player[2] == "甲离任，乙接任")
        let old = HistoryDecisionText.lines(title: nil, historical: nil, manual: nil, day: nil,
            awaiting: false, changes: [], reason: nil, delayedDay: nil)
        precondition(old.isEmpty)
        let pending = HistoryDecisionText.lines(title: nil, historical: nil, manual: nil, day: nil,
            awaiting: true, changes: [], reason: nil, delayedDay: nil)
        precondition(pending == ["尚待玩家决定"])
        let auto = HistoryDecisionText.lines(title: "「受命」", historical: true, manual: false, day: 16,
            awaiting: false, changes: [], reason: "条件未满足", delayedDay: 10)
        precondition(auto[0].contains("开局第16日自动选定「受命」") && auto[1].contains("第10日"))
        let evidence = EventEvidenceFormatter.lines(trigger: "  两国已恢复交战  ", firstDelay: "停战",
            latestBlock: "新都易主", recovery: " 等待 66 日后恢复 ")
        precondition(evidence.map(\.title) == ["最近一次暂缓", "恢复经过", "触发依据"])
        precondition(evidence.map(\.detail) == ["新都易主", "等待 66 日后恢复", "两国已恢复交战"])
        let duplicate = EventEvidenceFormatter.lines(trigger: " 复议", firstDelay: "旧都易主 ",
            latestBlock: " 旧都易主", recovery: "复议 ")
        precondition(duplicate == [.init(title: "恢复经过", detail: "复议")])
        precondition(EventEvidenceFormatter.lines(trigger: "\n", firstDelay: nil, latestBlock: nil, recovery: nil).isEmpty)
        print("PASS 史册开局、亲选、自动、待定、旧档、恢复经过和人物交接去重")
    }
}
