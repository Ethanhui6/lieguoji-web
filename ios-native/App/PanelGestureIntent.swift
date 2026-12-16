import Foundation

/// 可取消侧栏与页边回退手势交互数学（纯计算，不依赖 SwiftUI）
enum PanelGestureIntent {
    /// 左缘触发回退的最大起手坐标（点）
    private static let backEdgeWidth: CGFloat = 44
    /// 水平位移相对纵向位移的最小倍数，避免斜向滚列表误触（约 33.7° 内）
    private static let horizontalDominance: CGFloat = 1.5
    /// 抬指微抖容差；预测终点相对当前位移回缩超出此值即判定反向取消
    private static let reverseTolerance: CGFloat = 8

    // 页边回退阈值：按屏宽比例计算并限制上下限，确保极短滑动不可仅凭预测触发
    private static let backCommitRatio: CGFloat = 0.28
    private static let backCommitBounds: ClosedRange<CGFloat> = 84...160
    private static let backMinDistanceRatio: CGFloat = 0.08
    private static let backMinDistanceBounds: ClosedRange<CGFloat> = 24...44
    private static let backPredictedRatio: CGFloat = 0.50
    private static let backPredictedBounds: ClosedRange<CGFloat> = 150...250

    // 右侧栏关闭阈值：参考标准宽度旧值 110 / 210 点，按宽度自适应并设上下限
    private static let sidebarCloseRatio: CGFloat = 0.30
    private static let sidebarCloseBounds: ClosedRange<CGFloat> = 90...160
    private static let sidebarMinDistanceRatio: CGFloat = 0.08
    private static let sidebarMinDistanceBounds: ClosedRange<CGFloat> = 24...44
    private static let sidebarPredictedRatio: CGFloat = 0.56
    private static let sidebarPredictedBounds: ClosedRange<CGFloat> = 168...260

    /// 计算页边回退实时偏移；左缘 44 点内起手、明显右向且不干扰纵向滚动，限幅且允许拖回零
    static func backOffset(startX: CGFloat, dx: CGFloat, dy: CGFloat, width: CGFloat) -> CGFloat {
        guard startX.isFinite, dx.isFinite, dy.isFinite, width.isFinite,
              width > 0, startX >= 0, startX <= backEdgeWidth,
              isHorizontalRight(dx: dx, dy: dy) else {
            return 0
        }
        return min(dx, width)
    }

    /// 判断松手时是否完成页边回退；反向撤销优先，极短滑动不可只凭预测回退
    static func shouldGoBack(
        startX: CGFloat,
        dx: CGFloat,
        dy: CGFloat,
        predictedX: CGFloat,
        width: CGFloat
    ) -> Bool {
        guard startX.isFinite, dx.isFinite, dy.isFinite, predictedX.isFinite, width.isFinite,
              width > 0, startX >= 0, startX <= backEdgeWidth,
              isHorizontalRight(dx: dx, dy: dy) else {
            return false
        }
        if isReversed(dx: dx, predictedX: predictedX) {
            return false
        }
        let minDistance = clamp(width * backMinDistanceRatio, to: backMinDistanceBounds)
        guard dx >= minDistance else {
            return false
        }
        let commitThreshold = clamp(width * backCommitRatio, to: backCommitBounds)
        let predictedThreshold = clamp(width * backPredictedRatio, to: backPredictedBounds)
        let reachedCommit = dx >= commitThreshold && predictedX >= commitThreshold
        return reachedCommit || predictedX >= predictedThreshold
    }

    enum SidebarResult: Equatable {
        case cancel
        case resize(CGFloat)
        case close
    }

    static func canResize(dx: CGFloat, dy: CGFloat) -> Bool {
        dx.isFinite && dy.isFinite && abs(dx) > abs(dy) * horizontalDominance
    }

    /// A cancelled close must not silently persist the width reached mid-drag.
    static func sidebarResult(dx: CGFloat, dy: CGFloat, predictedX: CGFloat, width: CGFloat) -> SidebarResult {
        guard width.isFinite, width > 0, predictedX.isFinite, abs(dx) >= 3,
              canResize(dx: dx, dy: dy) else { return .cancel }
        let forward = dx > 0 ? predictedX : -predictedX
        guard !isReversed(dx: abs(dx), predictedX: forward) else { return .cancel }
        if closeSidebar(dx: dx, dy: dy, predictedX: predictedX, width: width) { return .close }
        return .resize(width - dx)
    }

    /// 判断松手时是否关闭右侧栏；右拖足够距离或快速抛动关闭，左拖调宽不关，反向回收取消
    static func closeSidebar(
        dx: CGFloat,
        dy: CGFloat,
        predictedX: CGFloat,
        width: CGFloat
    ) -> Bool {
        guard dx.isFinite, dy.isFinite, predictedX.isFinite, width.isFinite,
              width > 0, isHorizontalRight(dx: dx, dy: dy) else {
            return false
        }
        if isReversed(dx: dx, predictedX: predictedX) {
            return false
        }
        let minDistance = clamp(width * sidebarMinDistanceRatio, to: sidebarMinDistanceBounds)
        guard dx >= minDistance else {
            return false
        }
        let closeThreshold = clamp(width * sidebarCloseRatio, to: sidebarCloseBounds)
        let predictedThreshold = clamp(width * sidebarPredictedRatio, to: sidebarPredictedBounds)
        let reachedDistance = dx >= closeThreshold && predictedX >= closeThreshold
        return reachedDistance || predictedX >= predictedThreshold
    }

    // Keep the camera and physical sidebar on the same width, including
    // after a size-class change while the user has a custom width.
    static func sidebarWidth(viewport: CGFloat, custom: CGFloat?) -> CGFloat {
        guard viewport.isFinite, viewport > 0 else { return 0 }
        let limit = min(max(0, viewport - 16), max(320, min(460, viewport * 0.54)))
        if let custom, custom.isFinite { return min(limit, max(308, custom)) }
        return min(limit, min(430, max(320, viewport * 0.44)))
    }

    static func trailingFraction(viewport: CGFloat, custom: CGFloat?) -> Double {
        let width = sidebarWidth(viewport: viewport, custom: custom)
        guard width > 0 else { return 0.44 }
        return Double(min(1, (width + 8) / viewport))
    }

    /// 将数值钳制到闭合区间
    private static func clamp(_ value: CGFloat, to bounds: ClosedRange<CGFloat>) -> CGFloat {
        min(max(value, bounds.lowerBound), bounds.upperBound)
    }

    /// 判定明显右向且不干扰纵向列表滚动
    private static func isHorizontalRight(dx: CGFloat, dy: CGFloat) -> Bool {
        dx > 0 && dx > abs(dy) * horizontalDominance
    }

    /// 判定松手前是否存在反向回拉动作
    private static func isReversed(dx: CGFloat, predictedX: CGFloat) -> Bool {
        predictedX < dx - reverseTolerance
    }
}
