/// 攻城战局军标相对城心的纯几何槽位布局。
///
/// 仅依赖 Swift 标准库，无堆分配、无随机、纯确定性计算。
/// 坐标系为相对城心的屏幕点偏移：攻方 `x > 0`、守方 `x < 0`；
/// 前两列每列 3 队，6 队后在紧凑备援弧内确定性错开，并保证不超过 `3 * icon + clearance`。
enum SiegeFormationLayout {
    private static let firstColumnIconFactor: Float = 0.6
    private static let gridStepIconFactor: Float = 1.13
    private static let maxReachIconFactor: Float = 3.0
    private static let primarySlotCount = 6
    private static let rowsPerColumn = 3
    private static let overflowAnchorCount = 7
    private static let overflowRingCount = 7

    static func slot(
        attacking: Bool,
        rank: Int,
        icon: Float,
        clearance: Float
    ) -> SIMD2<Float> {
        guard rank >= 0,
              icon.isFinite, icon > 0,
              clearance.isFinite, clearance >= 0 else {
            return .zero
        }

        let safeClearance: Float = clearance == 0 ? 0 : clearance
        let maxIconSpan = maxReachIconFactor * icon
        guard maxIconSpan.isFinite,
              maxIconSpan <= Float.greatestFiniteMagnitude - safeClearance else {
            return .zero
        }
        let maxReach = safeClearance + maxIconSpan
        guard maxReach.isFinite else {
            return .zero
        }

        let direction: Float = attacking ? 1 : -1

        if rank < primarySlotCount {
            let column = rank / rowsPerColumn
            let row = rank % rowsPerColumn
            let rowStep = gridStepIconFactor * icon
            let firstColumnDistance = safeClearance + firstColumnIconFactor * icon
            let distance = column == 0 ? firstColumnDistance : firstColumnDistance + rowStep
            let y: Float
            switch row {
            case 0:
                y = 0
            case 1:
                y = -rowStep
            default:
                y = rowStep
            }

            let x = direction * distance
            guard x.isFinite, y.isFinite else {
                return .zero
            }
            return SIMD2<Float>(x, y == 0 ? 0 : y)
        }

        let overflowIndex = rank - primarySlotCount
        let anchorIndex = overflowIndex % overflowAnchorCount
        let ringIndex = (overflowIndex / overflowAnchorCount) % overflowRingCount

        let anchor = overflowAnchor(at: anchorIndex)
        let ring = overflowRingOffset(at: ringIndex)

        let xIconFactor = anchor.x + ring.x
        let yIconFactor = anchor.y + ring.y
        let distance = safeClearance + xIconFactor * icon
        let rawY = yIconFactor * icon
        let x = direction * distance
        let y: Float = rawY == 0 ? 0 : rawY

        guard x.isFinite, y.isFinite else {
            return .zero
        }
        return SIMD2<Float>(x, y)
    }

    /// 6 队后备援弧的 7 个基础锚点（单位：icon 倍数）。
    /// 所有锚点均位于第二列外侧（x > 1.73），叠加任意微错位后仍严格满足：
    /// x ∈ [2.10, 2.85]，|y| ≤ 1.67，且 hypot(x, y) ≤ 2.93 < 3.0，
    /// 因而对任意 clearance ≥ 0、icon > 0 均有 |x|、|y| 与欧氏距离 ≤ 3 * icon + clearance。
    private static func overflowAnchor(at index: Int) -> (x: Float, y: Float) {
        switch index {
        case 0:
            return (2.52, 0.0)
        case 1:
            return (2.52, -1.13)
        case 2:
            return (2.52, 1.13)
        case 3:
            return (2.74, -0.565)
        case 4:
            return (2.74, 0.565)
        case 5:
            return (2.22, -1.52)
        default:
            return (2.22, 1.52)
        }
    }

    /// 围绕各锚点的 7 档确定性微错位（半径 ≤ 0.15 * icon），与 7 个锚点组合形成 49 个不同中心点，密集时图标仍会相交。
    private static func overflowRingOffset(at index: Int) -> (x: Float, y: Float) {
        switch index {
        case 0:
            return (0.0, 0.0)
        case 1:
            return (-0.12, -0.08)
        case 2:
            return (-0.12, 0.08)
        case 3:
            return (0.11, -0.09)
        case 4:
            return (0.11, 0.09)
        case 5:
            return (0.0, -0.15)
        default:
            return (0.0, 0.15)
        }
    }
}
