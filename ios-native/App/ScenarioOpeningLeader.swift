import Foundation
import LieguojiCore

/// 开局先套用剧本声明，再由名册写入人物、称谓和能力。图鉴按同一顺序取值。
struct ScenarioOpeningLeader: Equatable, Sendable {
    let name: String
    let title: String
    let military: Int
    let administrative: Int
    let secondary: String?

    init?(nation: HistoricalNationSpec, index: Int, rosters: [HistoricalNationRoster]) {
        guard index >= 0 else { return nil }
        var matched: HistoricalNationRoster?
        for row in rosters where row.nationIndex == index {
            guard matched == nil else { return nil }
            matched = row
        }
        let founder = matched?.founder
        name = founder?.name ?? nation.rulerName
        title = founder?.title ?? nation.rulerTitle
        military = founder?.military ?? nation.rulerMilitary
        administrative = founder?.administrative ?? nation.rulerAdmin
        // 不把异译名、别称或两份数据中的不同人选自动解释为联合执政。
        if nation.rulerName != name,
           let officer = matched?.notables.first(where: { $0.name == nation.rulerName && !$0.name.isEmpty }) {
            secondary = [officer.title, officer.name].filter { !$0.isEmpty }.joined(separator: " ")
        } else {
            secondary = nil
        }
    }
}
