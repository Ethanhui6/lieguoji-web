import Foundation

/// Port geometry only. Occupation, berth and queue updates never change this key or move the pier.
struct HarbourAnchor: Equatable {
    let key: String
    let province: Int
    let point: SIMD2<Float>

    init?(id: String?, province: Int, x: Float, y: Float) {
        guard province >= 0, x.isFinite, y.isFinite else { return nil }
        self.province = province
        key = Self.key(id: id, province: province)
        point = SIMD2(x, y)
    }

    static func key(id: String?, province: Int) -> String {
        if let id, !id.isEmpty { return "port-id/" + id }
        return "port-\(province)"
    }

    /// Only invoked on tap. A crowded shore resolves by distance, then by stable identity.
    static func nearest(in anchors: [Self], tap: SIMD2<Double>, viewport: SIMD2<Double>, radius: Double,
                        project: (SIMD2<Float>) -> SIMD2<Double>) -> Self? {
        guard tap.x.isFinite, tap.y.isFinite, radius > 0, radius.isFinite else { return nil }
        var best: Self?
        var limit = radius * radius
        for anchor in anchors {
            let pixel = project(anchor.point)
            guard pixel.x >= 0, pixel.y >= 0, pixel.x <= viewport.x, pixel.y <= viewport.y else { continue }
            let offset = pixel - tap
            let distance = offset.x * offset.x + offset.y * offset.y
            if distance < limit || (distance == limit && (best == nil || anchor.key < (best?.key ?? ""))) {
                best = anchor
                limit = distance
            }
        }
        return best
    }
}

/// Ordered endpoints are also the indices used by merchant routes. Elevation shares the map's
/// copy-on-write storage until a terrain edit, and the immutable mesh belongs to one world.
struct HarbourLaneKey: Equatable {
    let world: UUID
    let anchors: [HarbourAnchor]
    let sourceCount: Int
    let elevation: [Int16]
}
