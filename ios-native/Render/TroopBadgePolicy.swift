import Foundation

/// 普通舆图只标选中的单位和交战重点。军事图可查看每支部队，
/// 远景同驻守军仍共用可展开的总数牌。设置关闭兵牌时两种图都服从。
struct TroopBadgePolicy: Equatable, Sendable {
    let valid: Bool
    let showSingles: Bool
    let showPriority: Bool
    let allowGroups: Bool
    let combatLimit: Int

    init(width: Double, height: Double, scale: Double, compact: Bool, iconPixels: Float,
         military: Bool = false) {
        valid = width.isFinite && width > 0 && height.isFinite && height > 0
            && scale.isFinite && scale > 0 && iconPixels.isFinite && iconPixels > 0
        showSingles = valid && military
        showPriority = valid
        allowGroups = showSingles
        combatLimit = military ? .max : (compact ? 3 : 6)
    }

    func priority(selected: Bool, fighting: Bool, retreating: Bool) -> Int {
        if selected { return 2 }
        return fighting || (showSingles && retreating) ? 1 : 0
    }

    func accepts(priority: Int, grouped: Bool) -> Bool {
        valid && priority >= 0 && (showSingles || priority > 0 || (grouped && allowGroups))
    }
}
