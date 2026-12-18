import Foundation
import LieguojiCore

/// A province can host several unrelated wars. Only count confirmed exchanges
/// between formations that still belong to opposite sides of this local front.
struct ProvinceExchangeReport: Decodable {
    struct Pair: Decodable {
        let first, second, firstNation, secondNation: String
        let firstLoss, secondLoss: Int
    }
    let start, day: Int
    let pairs: [Pair]

    struct Losses {
        let start, day, left, right, contacts: Int
        let byArmy: [String: Int]
    }

    func losses(for front: ProvinceBattleSnapshot.Front, in state: GameState) -> Losses? {
        // The register closes after three days without contact. An older
        // monthly report cannot prove that this is still the same campaign.
        guard start >= 0, start <= day, day <= state.day, state.day - day < 3,
              front.war.map({ $0.startDay <= start }) ?? true else { return nil }
        var members = [String: (left: Bool, nation: String)]()
        for (side, isLeft) in [(front.left, true), (front.right, false)] {
            for army in side.present where state.nations.indices.contains(army.nation) {
                if let nation = state.nations[army.nation].id, !nation.isEmpty {
                    members[army.id] = (isLeft, nation)
                }
            }
        }
        var seen = Set<[String]>()
        var totals = [String: Int]()
        var left = 0, right = 0
        for pair in pairs {
            guard let a = members[pair.first], let b = members[pair.second], a.left != b.left,
                  a.nation == pair.firstNation, b.nation == pair.secondNation,
                  pair.firstLoss >= 0, pair.secondLoss >= 0,
                  seen.insert([pair.first, pair.second].sorted()).inserted else { continue }
            let l = left.addingReportingOverflow(a.left ? pair.firstLoss : pair.secondLoss)
            let r = right.addingReportingOverflow(a.left ? pair.secondLoss : pair.firstLoss)
            guard !l.overflow, !r.overflow else { return nil }
            left = l.partialValue
            right = r.partialValue
            totals[pair.first, default: 0] += pair.firstLoss
            totals[pair.second, default: 0] += pair.secondLoss
        }
        guard !seen.isEmpty else { return nil }
        return Losses(start: start, day: day, left: left, right: right, contacts: seen.count, byArmy: totals)
    }

    static func command(of army: GameState.Army) -> String? {
        guard let name = army.commander?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        let role = army.commanderRole?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = army.banner == "ruler" ? "亲征主帅" : (role.isEmpty ? "主将" : role)
        return "\(title) \(name)"
    }
}
