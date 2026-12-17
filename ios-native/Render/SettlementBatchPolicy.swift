import Foundation

/// 保存近景圣地可见性在当前布置下保持不变的缩放区间约束，
/// 用于判断近景批次是否需要刷新或能否增量扩展。
public struct SettlementBatchPolicy: Equatable, Sendable {
    /// 已显示圣地跌破该阈值时转为隐藏（`factor * Float(scale) < 5.6`）。
    public static let hideThreshold: Float = 5.6

    /// 未显示圣地达到或超过该阈值时转为显示（`factor * Float(scale) >= 6.5`）。
    public static let showThreshold: Float = 6.5

    /// 所有已显示项目的最小 factor（决定最紧的缩放下界约束）。
    public private(set) var minShownFactor: Float?

    /// 所有未显示项目的最大 factor（决定最紧的缩放上界约束）。
    public private(set) var maxHiddenFactor: Float?

    /// 一旦记录到非有限或非正 factor 即置位，保守触发刷新直到下次 `reset()`。
    public private(set) var isInvalidated: Bool = false

    public init() {}

    /// 清空已记录区间并恢复有效状态，使所有正常缩放均通过检查。
    public mutating func reset() {
        minShownFactor = nil
        maxHiddenFactor = nil
        isInvalidated = false
    }

    /// 记录一项圣地的缩放系数与显示状态，更新有效缩放区间约束。
    /// 非有限或非正的 factor 会保守标记失效直至调用 `reset()`。
    public mutating func record(factor: Float, shown: Bool) {
        guard factor.isFinite, factor > 0 else {
            isInvalidated = true
            return
        }
        if isInvalidated {
            return
        }

        if shown {
            if let current = minShownFactor {
                if factor < current {
                    minShownFactor = factor
                }
            } else {
                minShownFactor = factor
            }
        } else {
            if let current = maxHiddenFactor {
                if factor > current {
                    maxHiddenFactor = factor
                }
            } else {
                maxHiddenFactor = factor
            }
        }
    }

    /// 按 `Float(scale)` 完全复现原圣地可见性全量判定：
    /// 若至少一个已显示项满足 `factor * Float(scale) < 5.6`，
    /// 或至少一个未显示项满足 `factor * Float(scale) >= 6.5`，返回 `true`。
    /// 不存在任何项时正常缩放返回 `false`；非有限或非正输入一律保守返回 `true`。
    public func needsRefresh(scale: Double) -> Bool {
        if isInvalidated {
            return true
        }
        guard scale.isFinite, scale > 0 else {
            return true
        }

        let floatScale = Float(scale)
        guard floatScale.isFinite, floatScale > 0 else {
            return true
        }

        if let minShown = minShownFactor,
           minShown * floatScale < Self.hideThreshold {
            return true
        }
        if let maxHidden = maxHiddenFactor,
           maxHidden * floatScale >= Self.showThreshold {
            return true
        }
        return false
    }

    /// 判断当前近景批次是否允许增量更新：
    /// 需满足相同时代，且（不存在需对路网精确定位的市场，或上次与本次均关闭市场入口）。
    public static func canGrow(
        eraMatches: Bool,
        previousGates: Bool,
        gates: Bool,
        hadMarket: Bool
    ) -> Bool {
        eraMatches && (!hadMarket || (!previousGates && !gates))
    }
}
