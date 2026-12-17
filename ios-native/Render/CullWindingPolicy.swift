import Foundation

/// Shared front-facing winding and chunking rules for close-up Metal meshes
/// (sanctuaries, study buildings, mountain relief, farmland supports, and
/// double-sided fine foliage/trims).
enum CullWindingPolicy {
    enum Facing: Equatable, Sendable {
        case clockwise
        case counterClockwise
        case doubleSided
    }

    /// Maximum placements per inline `setVertexBytes` call (`64 * 48 = 3072 B <= 4096 B`).
    static let maxInlineInstances = 64

    /// Closed solid volumes project to clockwise NDC front faces after Metal's
    /// Y-flip; negative-X mirroring flips handedness to counter-clockwise.
    /// Thin or open geometry (trims, eaves, foliage, banners) must stay double-sided.
    static func facing(closedSolid: Bool, mirrored: Bool) -> Facing {
        guard closedSolid else { return .doubleSided }
        return mirrored ? .counterClockwise : .clockwise
    }

    /// Given placements sorted descending by `basis.z` (non-negative first,
    /// negative mirrored last), return the count of non-mirrored leading items.
    static func positivePrefixCount(mirrors: [Float]) -> Int {
        var count = 0
        while count < mirrors.count && mirrors[count] >= 0 {
            count += 1
        }
        return count
    }

    /// Split an instance range `[start, end)` into safe Metal inline chunks.
    static func chunkRanges(from start: Int, to end: Int, chunkSize: Int = maxInlineInstances) -> [Range<Int>] {
        let step = max(1, chunkSize)
        guard start < end else { return [] }
        var out = [Range<Int>]()
        var cursor = start
        while cursor < end {
            let next = min(cursor + step, end)
            out.append(cursor..<next)
            cursor = next
        }
        return out
    }

    /// Returns `true` when `(a, b, c)` has negative world-space `normal.z`
    /// and therefore needs `(b, c)` swapped so upward-facing terrain/farmland
    /// surfaces wind consistently clockwise in Metal NDC.
    static func needsSwapForUpwardWinding(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) -> Bool {
        let u = b - a
        let v = c - a
        let nz = u.x * v.y - u.y * v.x
        return nz < 0
    }

    /// Evaluate projected screen-space signed determinant matching `palaceVertex`
    /// (`screen.x = (c*x - s*y)`, `screen.y = (s*x + c*y)*cosP - z*sinP`),
    /// then flip Y into Metal NDC (`ndcDet = -screenDet`).
    /// Negative `ndcDet` means clockwise in Metal NDC; positive means counter-clockwise.
    static func ndcDeterminant(
        _ a: SIMD3<Float>,
        _ b: SIMD3<Float>,
        _ c: SIMD3<Float>,
        heading: Float,
        pitch: Float
    ) -> Float {
        let ch = cos(heading), sh = sin(heading)
        let cp = cos(pitch), sp = sin(pitch)
        func proj(_ p: SIMD3<Float>) -> SIMD2<Float> {
            let sx = ch * p.x - sh * p.y
            let sy = (sh * p.x + ch * p.y) * cp - p.z * sp
            return SIMD2<Float>(sx, -sy) // Metal NDC flips Y relative to screen Y-down
        }
        let pa = proj(a), pb = proj(b), pc = proj(c)
        let e1 = pb - pa, e2 = pc - pa
        return e1.x * e2.y - e1.y * e2.x
    }
}
