import Foundation

/// Policy governing single, priority, and grouped troop badges on the map.
/// Enables real same-country, same-state grouped summaries in compact portrait views
/// while preserving legacy compact landscape behavior.
struct TroopBadgePolicy: Equatable, Sendable {
    let valid: Bool
    let showSingles: Bool
    let showPriority: Bool
    let allowGroups: Bool

    init(width: Double, height: Double, scale: Double, compact: Bool, iconPixels: Float) {
        let isValid = width.isFinite && width > 0
            && height.isFinite && height > 0
            && scale.isFinite && scale > 0
            && iconPixels.isFinite && iconPixels > 0
        let isPortrait = height > width
        let allowSummary = isValid && (!compact || isPortrait)

        self.valid = isValid
        self.showSingles = isValid && !compact && iconPixels >= 15.8 && scale >= 1.15
        self.showPriority = allowSummary
        self.allowGroups = allowSummary
    }

    func priority(selected: Bool, fighting: Bool, retreating: Bool) -> Int {
        if selected {
            return 2
        }
        if fighting || retreating {
            return 1
        }
        return 0
    }

    func accepts(priority: Int, grouped: Bool) -> Bool {
        guard valid, priority >= 0 else {
            return false
        }
        return showSingles || (priority > 0 && showPriority) || (grouped && allowGroups)
    }
}
