/// 攻守分列城门两侧。槽位只依赖同侧稳定次序，选军、旋转和阵亡补位
/// 都不改变另一侧的次序。单位为普通军标宽度。
enum SiegeFormationLayout {
    static func slot(attacking: Bool, rank: Int, icon: Float, clearance: Float) -> SIMD2<Float> {
        guard rank >= 0, icon.isFinite, icon > 0, clearance.isFinite, clearance >= 0,
              6 * icon <= Float.greatestFiniteMagnitude - clearance else { return .zero }
        let p = center(rank)
        let x = clearance + p.x * icon
        return SIMD2(attacking ? x : -x, p.y * icon)
    }

    private static func center(_ rank: Int) -> SIMD2<Float> {
        // A selected icon is 1.30 wide. Reserve its half width at the inner
        // edge and > (1.30 + 1) / 2 between slots, without moving its centre.
        // The seventh regiment extends the flank instead of squeezing into
        // the 0.79-wide gap beside the middle of the second column.
        switch rank {
        case 0: return SIMD2(0.76, 0)
        case 1: return SIMD2(0.76, -1.16)
        case 2: return SIMD2(0.76, 1.16)
        case 3: return SIMD2(1.92, 0)
        case 4: return SIMD2(1.92, -1.16)
        case 5: return SIMD2(1.92, 1.16)
        case 6: return SIMD2(0.76, -2.32)
        case 7: return SIMD2(0.76, 2.32)
        case 8: return SIMD2(1.91, -2.31)
        case 9: return SIMD2(1.91, 2.31)
        case 10: return SIMD2(2.93, -0.58)
        case 11: return SIMD2(2.93, 0.58)
        default: break
        }

        // Grow the flanks parallel to the wall. The centre lane, the first
        // twelve ranks and the three-icon horizontal limit stay put.
        if rank < 32 {
            let sign: Float = rank.isMultiple(of: 2) ? -1 : 1
            if rank < 14 { return SIMD2(2.93, sign * 1.74) }
            let pair = (rank - 14) / 2
            let row = Float(pair / 3) * 1.16
            switch pair % 3 {
            case 0: return SIMD2(2.93, sign * (2.90 + row))
            case 1: return SIMD2(0.76, sign * (3.48 + row))
            default: return SIMD2(1.91, sign * (3.47 + row))
            }
        }

        // Beyond five rows either side of the gate there is no more room
        // without detaching markers from the city. Interleave excess ranks
        // throughout the formation rather than piling them on the first row.
        let extra = rank - 32
        let row = (extra / 7) % 28
        let column = (extra % 7 + row * 3) % 7
        let layer = extra / (7 * 28)
        let x = 0.89 + Float(column) * 0.31 + Float(layer % 5) * 0.02
        let y = (Float((row * 13) % 28) - 13.5) * 0.40 + Float(layer % 7) * 0.02
        return SIMD2(x, y)
    }
}
