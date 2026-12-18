import Foundation
import LieguojiCore

/// 军务首屏的本段行程。只读当前军令的地形与剩余日数，途经点以后的军令另算。
struct ArmyItinerary: Equatable, Sendable {
    let text: String
    let route: String?
    let days: Int?

    private init(_ text: String, route: String? = nil, days: Int? = nil) {
        self.text = text
        self.route = route
        self.days = days
    }

    init(army: GameState.Army, fighting: Bool, blocked: Bool, atSea: Bool,
         passageStage: String? = nil, hasTarget: Bool = true, paused: Bool = false,
         pending: Bool = false) {
        if fighting || army.status == "fighting" {
            self.init("交战中，暂不估时")
        } else if pending {
            self.init("等待军令确认")
        } else if atSea || army.embarked == true || army.status == "embarked" {
            // 舰队返航、停航或改港后，原陆军的目的地和日数都已失效。
            switch passageStage {
            case "paused": self.init("停航中")
            case "returning": self.init("返航时间待定")
            default: self.init("到港时间待定")
            }
        } else if blocked || army.travel == "blocked" {
            self.init("受阻，暂不估时")
        } else if army.travel == "halted" {
            self.init("已停步")
        } else if army.travel == "arrived" {
            self.init("已停驻")
        } else if army.travel != "moving" {
            self.init("尚未启程")
        } else if !hasTarget || (army.destination ?? -1) < 0 {
            self.init("本段终点待定")
        } else if army.province >= 0,
                  let estimate = MarchLine.text(moving: true, fighting: false, atSea: false,
                                                retreating: army.status == "retreating",
                                                destination: nil, estimate: army.routeNote, headline: ""),
                  let cut = estimate.range(of: "，约 "),
                  let days = Int(estimate[cut.upperBound...].prefix(while: { $0 != " " })), days > 0 {
            // MarchLine 校验了 Core 完整原文、行军方向和正整数日数。
            let route = String(estimate[..<cut.lowerBound])
            let resume = paused ? "恢复后" : ""
            self.init("\(resume)本段约 \(days) 日抵达", route: route, days: days)
        } else {
            // 精简帧或旧存档可能没有剩余路段的估时。不能依靠当前速度直线外推。
            self.init("抵达时间待定")
        }
    }
}
