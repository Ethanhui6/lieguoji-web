/// Explain only facts in this snapshot. A travel estimate alone says
/// nothing about the last order, so it never enters the order history.
enum ArmyCommandPhrase {
    static func current(manual: Bool, state: String, travel: String, hasTarget: Bool,
                        embarked: Bool, duty: String?) -> String? {
        if state == "fighting" { return "正在交战，当前以接战位置为准。" }
        if travel == "blocked" { return manual ? "玩家指挥中，当前路段受阻。" : nil }
        if manual {
            if embarked { return "玩家指挥中，部队正在船上。" }
            if travel == "moving" {
                return hasTarget ? "正按玩家军令前往本段终点。" : "玩家指挥中，部队正在行进。"
            }
            if travel == "halted" { return "玩家指挥中，部队已停步。" }
            return "由玩家直接指挥。"
        }
        guard duty == "converging" else { return nil }
        return travel == "moving" ? "正在向友军靠拢，抵达后再检查能否合编。" : "等待与友军汇合。"
    }
}
