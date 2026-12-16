import Foundation

enum ArmyOrderExplanationModel {
    enum Supply: Equatable {
        case empty, critical, limited, healthy
    }

    private static let stalledPrefix = "回撤受阻 · "

    static func stalledWithdrawal(
        status: String, travel: String, manual: Bool,
        destination: Int?, embarked: Bool, note: String?
    ) -> String? {
        guard status == "retreating",
              travel == "arrived" || travel == "halted",
              !manual, (destination ?? -1) < 0, !embarked,
              let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines),
              trimmed.hasPrefix(stalledPrefix),
              !trimmed.dropFirst(stalledPrefix.count)
                  .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return trimmed
    }

    static func supply(_ remaining: Int) -> Supply {
        switch remaining {
        case ...0: .empty
        case 1...15: .critical
        case 16...45: .limited
        default: .healthy
        }
    }

    static func supplyLabel(_ remaining: Int, encircled: Bool) -> String {
        let base: String = switch supply(remaining) {
        case .empty: "断粮"
        case .critical: "粮草告急"
        case .limited: "粮草偏紧"
        case .healthy: "粮草充足"
        }
        return encircled ? "\(base) · 被围" : base
    }
}
