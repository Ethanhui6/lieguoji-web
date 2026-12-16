import Foundation

/// One side of the current front. Count each participating army once.
/// Reject incomplete comparisons rather than attributing a roster change to combat.
struct FrontStrength {
    private var totalTroops = 0
    private var weightedMorale = 0
    private var totalPrevious = 0
    private var complete = true
    private var valid = true

    mutating func add(troops: Int, morale: Int, previous: Int?) {
        guard troops > 0, valid else { return }
        // This also bounds the weighted sum and rounding below.
        guard (0...100).contains(morale), troops <= Int.max / 101 - totalTroops else {
            valid = false
            return
        }
        totalTroops += troops
        weightedMorale += troops * morale
        guard complete, let previous, previous >= troops, previous <= Int.max - totalPrevious else {
            complete = false
            return
        }
        totalPrevious += previous
    }

    var morale: Int? {
        guard valid, totalTroops > 0 else { return nil }
        return (weightedMorale + totalTroops / 2) / totalTroops
    }

    var decrease: Int? {
        guard hasCompletePrevious, totalPrevious > totalTroops else { return nil }
        return totalPrevious - totalTroops
    }

    private var hasCompletePrevious: Bool { complete && valid && totalTroops > 0 }

    static func caption(
        left: FrontStrength,
        right: FrontStrength,
        leftName: String,
        rightName: String,
        showDecrease: Bool
    ) -> String? {
        guard let leftMorale = left.morale, let rightMorale = right.morale else {
            return nil
        }
        guard let (shortLeft, shortRight) = resolvedNames(left: leftName, right: rightName) else {
            return nil
        }

        var text = "士气 \(shortLeft)\(leftMorale) \(shortRight)\(rightMorale)"
        if showDecrease, left.hasCompletePrevious, right.hasCompletePrevious {
            let (change, overflow) = (left.decrease ?? 0).addingReportingOverflow(right.decrease ?? 0)
            if !overflow, change > 0 { text += " 兵减\(change)" }
        }
        return text
    }

    private static func resolvedNames(left: String, right: String) -> (String, String)? {
        let trimmedLeft = left.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedRight = right.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedLeft.isEmpty, !trimmedRight.isEmpty else {
            return nil
        }

        let left2 = trimmedPrefix(trimmedLeft, maxLength: 2)
        let right2 = trimmedPrefix(trimmedRight, maxLength: 2)
        guard !left2.isEmpty, !right2.isEmpty else {
            return nil
        }
        if left2 != right2 {
            return (left2, right2)
        }

        let left3 = trimmedPrefix(trimmedLeft, maxLength: 3)
        let right3 = trimmedPrefix(trimmedRight, maxLength: 3)
        guard !left3.isEmpty, !right3.isEmpty, left3 != right3 else {
            return nil
        }
        return (left3, right3)
    }

    private static func trimmedPrefix(_ text: String, maxLength: Int) -> String {
        String(text.prefix(maxLength)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
