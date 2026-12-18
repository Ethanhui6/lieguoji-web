import Foundation

/// 同一份国书用于总览、遣使台和最终确认。确认前不向推演发送任何指令。
struct EnvoyTerms: Identifiable, Equatable {
    let id = UUID()
    let world: UUID
    let epoch: Int
    let source: Int
    let target: Int
    let kind: String
    var sourceID: String? = nil
    var targetID: String? = nil
    var years = 10
    var gold = 200.0
    var demand = "tribute"
    var covert = "fundRebels"

    struct Relations {
        let treasury: Double
        let atWar: Bool
        let allied: Bool
        let subject: Bool
        let ownsTarget: Bool
        let remainingMonths: Int
    }

    var title: String {
        switch kind {
        case "trade": return "通商"
        case "defense": return "共同防御"
        case "pact": return "互不侵犯"
        case "access": return "军事通行"
        case "marriage": return "王室联姻"
        case "alliance": return "结盟"
        case "gift": return "赠金"
        case "ultimatum": return "最后通牒"
        case "covert": return covert == "fundRebels" ? "资助叛军" : "离间世家"
        case "peace": return "议和"
        default: return "未识别的国书"
        }
    }

    var isTreaty: Bool { ["trade", "defense", "pact", "access", "marriage"].contains(kind) }
    var duration: Int { kind == "marriage" ? 10 : years }
    var dangerous: Bool { kind == "ultimatum" || kind == "covert" || (kind == "gift" && gold >= 500) }
    var operationCost: Double { covert == "fundRebels" ? 120 : 80 }

    /// Only an immediately payable order can have a projected balance.
    /// No future tribute, diplomatic outcome or refund is assumed here.
    func projectedTreasury(_ r: Relations) -> Double? {
        guard r.treasury.isFinite, unavailable(r) == nil else { return nil }
        switch kind {
        case "gift": return r.treasury - gold
        case "covert": return r.treasury - operationCost
        case "marriage": return r.treasury >= 150 ? r.treasury - 150 : r.treasury
        default: return nil
        }
    }

    func unavailable(_ r: Relations) -> String? {
        if source == target || source < 0 || target < 0 { return "请选两个不同的国家。" }
        if r.atWar && isTreaty { return "双方仍在交战，议和后才能签约。" }
        switch kind {
        case "gift":
            guard gold.isFinite, gold > 0 else { return "请输入大于零的赠金数额。" }
            guard r.treasury >= gold else { return "赠金超过国库存金，请调低金额。" }
        case "covert":
            guard r.treasury >= operationCost else { return "国库不足，密使需要 \(Int(operationCost)) 金。" }
        case "ultimatum":
            if r.atWar { return "已在交战，不能再次发出通牒。" }
            if r.subject { return "附庸国不能自行发出通牒。" }
            if r.ownsTarget { return "对方已是本国附庸。" }
        case "alliance":
            if r.allied { return "双方已在同一联盟。" }
        case "peace":
            if !r.atWar { return "双方已不再交战。" }
        default:
            if !isTreaty { return "请重新选择外交行动。" }
        }
        return nil
    }

    func conditions(_ r: Relations) -> String {
        if isTreaty {
            let term = r.remainingMonths > 0
                ? "原约余 \(r.remainingMonths) 月，本次签 \(duration) 年，取较长者。"
                : "约期 \(duration) 年。"
            if kind == "marriage" {
                return term + (r.treasury >= 150 ? "从发起国拨礼金 150 金。" : "国库不足 150 金，免收礼金。")
            }
            return term
        }
        switch kind {
        case "gift":
            guard gold.isFinite && gold > 0 else { return "待填写赠金。" }
            return "由发起国一次拨付 \(gold.formatted()) 金。"
        case "covert": return "密使耗费 \(Int(operationCost)) 金。败露风险随对方谍防变化。"
        case "ultimatum":
            switch demand {
            case "vassal": return "要求对方称臣，成为发起国的附庸。"
            case "province": return "索取一州，优先边境，不含首都。"
            default: return "索取十年岁币，每月收取对方岁入的 8%。"
            }
        case "alliance": return r.atWar ? "先结束双方敌对战事，再缔结同盟。" : "缔结军事同盟。"
        case "peace": return "结束一场双方对立的战争。"
        default: return ""
        }
    }

    var effect: String {
        switch kind {
        case "trade": return "每月双方财政各增收 6%，关系升温。开战后协定失效。"
        case "defense": return "关系升温。一方遭第三国宣战，另一方将出兵协防。"
        case "pact": return "缓和两国关系，约期内互不兴兵。"
        case "access": return "双方军队可以借道通行，增进互信。"
        case "marriage": return "十年免战，增进邦交。双方各保留二十五年王位宣称。"
        case "gift": return "改善两国关系，赠金越多，增幅越大，达到上限后不再增加。"
        case "ultimatum": return "无论是否屈服，双方关系都会恶化。对方拒绝时可能立即开战。"
        case "covert":
            return (covert == "fundRebels" ? "削弱对方国运，可能引发叛乱。" : "挑拨世家与王室的关系。") + "一旦败露，两国交恶。"
        case "alliance": return "今后按盟约参战，不追加入盟前的战争。已有的联盟可能合并。"
        case "peace": return "按现有疆界停战，不割地、不赔款。签订后不能撤回。"
        default: return ""
        }
    }
}
