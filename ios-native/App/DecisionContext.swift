import Foundation
import LieguojiCore

struct DecisionContext: Equatable {
    private let id: String
    public let first: String
    public let second: String

    public init?(id: String, eventTitle: String) {
        switch (id, eventTitle) {
        case ("v39_vc_01_queen_victoria", "维多利亚即位"):
            self.id = id
            self.first = "英国国王威廉四世没有在世的婚生子女。"
            self.second = "侄女维多利亚已满十八岁，无须摄政。加冕典礼在次年举行。"
        case ("v642_vc_alexander", "俄国皇位交接"):
            self.id = id
            self.first = "1855 年 3 月 2 日，俄国旧历二月十八日，沙皇尼古拉一世去世。"
            self.second = "其子亚历山大继位，解放农奴的改革尚未颁布。"
        case ("cb1962_sino_indian_border", "中印边境冲突扩大"):
            self.id = id
            self.first = "中方不承认东段的麦克马洪线。"
            self.second = "印方将这条线视为东段边界。西段另有争议。"
        default:
            return nil
        }
    }

    /// PendingModal drops the AI weight when it serializes an option. Compare
    /// the authored fields the player actually receives, including their order.
    static func preview(_ modal: HistoricalEvents.PendingModal) -> Self? {
        guard modal.resolved != true, modal.choices.count == 2,
              let context = Self(id: modal.id, eventTitle: modal.title),
              let spec = HistoricalEvents.eventById[modal.id], spec.body == modal.body,
              spec.choices.count == modal.choices.count,
              modal.choices[0].effectCode != modal.choices[1].effectCode else { return nil }
        for (a, b) in zip(spec.choices, modal.choices) {
            guard a.title == b.title, a.subtitle == b.subtitle, a.isHistorical == b.isHistorical,
                  a.effectCode == b.effectCode, context.consequence(effect: b.effectCode) != nil else { return nil }
        }
        return context
    }

    public func consequence(effect: String) -> String? {
        switch (id, effect) {
        case ("v39_vc_01_queen_victoria", "stability:britain:4"):
            return "维多利亚接任，王位交接写入本局记录。"
        case ("v39_vc_01_queen_victoria", "stability:britain:-5"):
            return "暂不交接王位，保留本局当前在位者。"
        case ("v642_vc_alexander", "stability:russia:1"):
            return "完成皇位交接，新君在位后才有后续改革机会。"
        case ("v642_vc_alexander", "stability:russia:-4"):
            return "此次不交接皇位，原定改革不再自动发生。"
        case ("cb1962_sino_indian_border", "war:prc_1962:india_1962|tension:4"):
            return "双方进入交战状态，边界争议仍未解决。"
        case ("cb1962_sino_indian_border", "tension:-2"):
            return "继续交涉，不因这次事件开战。"
        default:
            return nil
        }
    }
}
