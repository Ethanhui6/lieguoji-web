import Foundation

enum ShoreCornerSmoother {
    private static let minEdgeLength: Float = 0.24
    private static let minSpanRatio: Float = 0.35
    private static let maxSpanRatio: Float = 0.94
    private static let minSpanSin: Float = 0.34117445 // sqrt(1 - 0.94^2)
    private static let maxSpanSin: Float = 0.9367497  // sqrt(1 - 0.35^2)
    private static let baseWeight: Float = 0.5
    private static let maxBulgeWeight: Float = 0.12

    /// 计算岸线扇形的内侧弧形中点（相对尖端）。
    /// `a`、`b` 为从尖端指向内侧两邻点的相对向量；返回与二者等权、左右对称的饱满弧中点。
    static func midpoint(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> SIMD2<Float>? {
        guard a.x.isFinite, a.y.isFinite, b.x.isFinite, b.y.isFinite else {
            return nil
        }

        let lenA: Float = hypot(a.x, a.y)
        let lenB: Float = hypot(b.x, b.y)
        guard lenA.isFinite, lenB.isFinite else {
            return nil
        }

        let minLen = min(lenA, lenB)
        let maxLen = max(lenA, lenB)
        guard minLen > minEdgeLength else {
            return nil
        }

        let sumX = a.x + b.x
        let sumY = a.y + b.y
        let lenSum = lenA + lenB
        guard sumX.isFinite, sumY.isFinite, lenSum.isFinite, lenSum > 0 else {
            return nil
        }

        let sumLen: Float = hypot(sumX, sumY)
        guard sumLen.isFinite else {
            return nil
        }

        let ratio = sumLen / lenSum
        guard ratio > minSpanRatio, ratio < maxSpanRatio else {
            return nil
        }

        // 随扇形夹角张开平滑增大权重（窄尖角趋近 0.5 避免过冲，宽钝角趋近 0.62 保持饱满弧度）。
        let spanSin = max(0 as Float, 1 - ratio * ratio).squareRoot()
        let rawAngleFactor: Float = (spanSin - minSpanSin) / (maxSpanSin - minSpanSin)
        let angleFactor = min(1, max(0, rawAngleFactor))

        // 两边长度悬殊时按 sqrt(minLen / maxLen) 适度削弱凸起，保持严格左右对称。
        let balanceFactor = (minLen / maxLen).squareRoot()
        let weight = baseWeight + maxBulgeWeight * angleFactor * balanceFactor

        let midX = sumX * weight
        let midY = sumY * weight
        guard midX.isFinite, midY.isFinite else {
            return nil
        }

        return SIMD2<Float>(midX, midY)
    }
}
