import Foundation
#if canImport(LieguojiCore)
import LieguojiCore
#endif

/// Keep the label priority order from setCities, including when zoomed out.
struct CityViewport {
    private var viewport: LandmarkViewport?
    private let order: [Int]

    init(points: [(Double,Double)], width: Double, height: Double) {
        order = Array(points.indices)
        viewport = LandmarkViewport(points: points, width: width, height: height)
    }

    mutating func candidates(x: Float, y: Float, halfWidth: Float, halfHeight: Float) -> [Int] {
        viewport?.candidates(x: x, y: y, halfWidth: halfWidth, halfHeight: halfHeight) ?? order
    }
}

/// A broad phase for label obstacles. The actual projected symbol still
/// decides visibility, and candidates stay in the original upload order.
struct LandmarkViewport {
    private let grid: UniformGrid2D
    private let width: Double
    private let height: Double
    private let reach: SIMD2<Float>
    private var covered: (left: Double, top: Double, right: Double, bottom: Double)?
    private var nearby = [Int]()

    init?(points: [(Double, Double)], width: Double, height: Double,
          minimumCount: Int = 384, reach: SIMD2<Float> = .zero) {
        guard points.count >= minimumCount, width.isFinite, height.isFinite, width > 0, height > 0,
              points.allSatisfy({ $0.0 >= 0 && $0.0 <= width && $0.1 >= 0 && $0.1 <= height }) else { return nil }
        self.width = width
        self.height = height
        self.reach = reach
        grid = UniformGrid2D(points: points, minX: 0, minY: 0, maxX: width, maxY: height)
    }

    /// Called on batch upload, never on camera motion. Ports can move from
    /// their anchor to a verified pier as the player zooms in.
    init?<Feature>(_ batch: [Feature], width: Float, height: Float,
                   geometry: (Feature) -> (SIMD2<Float>, SIMD2<Float>)) {
        guard batch.count >= 128 else { return nil }
        var points = [(Double, Double)]()
        points.reserveCapacity(batch.count)
        var extent = SIMD2<Float>.zero
        for feature in batch {
            let (p, offset) = geometry(feature)
            guard offset.x.isFinite, offset.y.isFinite else { return nil }
            extent.x = max(extent.x, abs(offset.x))
            extent.y = max(extent.y, abs(offset.y))
            points.append((Double(p.x), Double(p.y)))
        }
        self.init(points: points, width: Double(width), height: Double(height), minimumCount: 128, reach: extent)
    }

    /// nil keeps the original linear path for wide views and invalid input.
    /// A small overscan lets adjacent pan/zoom frames reuse the sorted list.
    mutating func candidates(x: Float, y: Float, halfWidth: Float, halfHeight: Float,
                             blend: Float = 0) -> [Int]? {
        let w = Double(halfWidth) + Double(reach.x * abs(blend))
        let h = Double(halfHeight) + Double(reach.y * abs(blend))
        guard x.isFinite, y.isFinite, halfWidth >= 0, halfHeight >= 0, w.isFinite, h.isFinite,
              4 * w * h < width * height * 0.075 else { return nil }
        let cx = Double(x), cy = Double(y)
        if let c = covered, cx - w >= c.left, cx + w <= c.right, cy - h >= c.top, cy + h <= c.bottom,
           c.right - c.left <= 4 * w, c.bottom - c.top <= 4 * h {
            return nearby
        }

        let dx = w + min(grid.cellW * 0.5, w * 0.2)
        let dy = h + min(grid.cellH * 0.5, h * 0.2)
        covered = (cx - dx, cy - dy, cx + dx, cy + dy)
        nearby.removeAll(keepingCapacity: true)
        // Account for rounding in Float anchor + pier - camera. Clip the
        // query before the grid converts map coordinates to integer cells.
        let pad = max(0.01, Double(max(Float(width).ulp, Float(height).ulp)) * 4)
        let left = max(0, cx - dx - pad), right = min(width, cx + dx + pad)
        let top = max(0, cy - dy - pad), bottom = min(height, cy + dy + pad)
        if left <= right, top <= bottom {
            grid.forEachInBox(minX: left, minY: top, maxX: right, maxY: bottom) { nearby.append($0) }
            nearby.sort()
        }
        return nearby
    }
}
