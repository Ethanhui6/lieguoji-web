/// 攻守分列城门两侧。槽位只依赖同侧稳定次序，选军、旋转和阵亡补位
/// 都不改变另一侧的次序。单位为普通军标宽度。
enum SiegeFormationLayout {
    static func slot(attacking: Bool, rank: Int, icon: Float, clearance: Float) -> SIMD2<Float> {
        guard rank >= 0, icon.isFinite, icon > 0, clearance.isFinite, clearance >= 0,
              3 * icon <= Float.greatestFiniteMagnitude - clearance else { return .zero }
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

        // Within three icon widths, further ranks must overlap. Put their
        // centres in the gaps between rows. Coprime periods keep 7 × 19 × 23
        // distinct centres instead of repeating the first 49 tap targets.
        let extra = rank - 12
        let base: SIMD2<Float>
        switch extra % 7 {
        case 0: base = SIMD2(1.34, -0.58)
        case 1: base = SIMD2(1.34, 0.58)
        case 2: base = SIMD2(1.34, -1.74)
        case 3: base = SIMD2(1.34, 1.74)
        case 4: base = SIMD2(2.42, 0)
        case 5: base = SIMD2(2.42, -1.16)
        default: base = SIMD2(2.42, 1.16)
        }
        let layer = extra / 7
        let dx = Float((layer * 2 + 9) % 19 - 9) * 0.023
        let dy = Float((layer * 3 + 11) % 23 - 11) * 0.020
        return base + SIMD2(dx, dy)
    }
}
