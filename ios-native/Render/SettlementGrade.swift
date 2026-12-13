import Foundation
import LieguojiCore

/// Static, compact-support interpolation over real cell sites. This is only a
/// rendering coordinate transform. Land, ownership and travel never use it.
struct SettlementGrade: Sendable {
    typealias Point = SIMD2<Float>
    private let span: Float
    private let sites: [Float]
    private let elevations: [Int16]
    private let index: UniformGrid2D
    private let width: Float
    private let height: Float

    init(_ map: WorldMap) {
        width = map.width
        height = map.height
        sites = map.sites
        elevations = map.elevation
        span = min(96, max(3, sqrt(map.width * map.height / Float(max(map.cellCount,1))) * 2.6))
        let samples = (0..<map.cellCount).map { (Double(map.sites[2*$0]),Double(map.sites[2*$0+1])) }
        index = UniformGrid2D(points: samples, minX: 0, minY: 0,
                              maxX: max(1, Double(map.width)), maxY: max(1, Double(map.height)))
    }

    /// All plots use the same field in world coordinates. The weight and its
    /// derivative go to zero at the support boundary. Sea contributes its
    /// surface altitude, not the depth of the sea floor or an ownership flag.
    func elevation(at p: Point) -> Float? {
        guard p.x >= 0, p.y >= 0, p.x <= width, p.y <= height else { return nil }
        let inv = 1 / (span * span)
        var weighted = 0.0, sum = 0.0
        index.forEachInBox(minX: Double(p.x-span), minY: Double(p.y-span),
                           maxX: Double(p.x+span), maxY: Double(p.y+span)) { i in
            let x = sites[i*2] - p.x, y = sites[i*2+1] - p.y
            let t = Double(1 - (x*x + y*y)*inv)
            guard t > 0 else { return }
            let w = t*t*t
            weighted += w * Double(max(WorldMap.seaLevel,elevations[i]))
            sum += w
        }
        return sum > 1e-12 ? Float(weighted / sum) : nil
    }

    /// One tangent plane per plot keeps slabs and façades in contact. A single
    /// slope cap preserves a level city on flat land and avoids shearing towers.
    /// Slope units are map units of relief per unit of horizontal distance.
    func slope(at center: Point) -> Point {
        guard let z = elevation(at: center) else { return .zero }
        let d = min(3, max(0.8, span * 0.17))
        func direction(_ step: Point) -> Float {
            let a = elevation(at: center - step), b = elevation(at: center + step)
            let length = a != nil && b != nil ? 2*d : d
            return ((b ?? z) - (a ?? z)) / length
        }
        let s = Point(direction(Point(d,0)), direction(Point(0,d))) * 0.043
        let magnitude = sqrt(s.x*s.x + s.y*s.y)
        guard magnitude.isFinite && magnitude > 0.00001 else { return .zero }
        return s * min(1, 0.058 / magnitude)
    }

    /// Inverse of the Metal tabletop projection at the local ground surface.
    /// Used only for city inspection. A march still targets its real map point.
    static func unproject(_ p: Point, around center: Point, slope: Point, camera: MapCamera) -> Point {
        let b = SIMD4<Float>(camera.basis)
        guard b.w != 0, b.z > 0, slope != .zero else { return p }
        let along = Point(b.y,b.x) * (b.w / b.z)
        let denominator = 1 - (slope.x*along.x + slope.y*along.y)
        guard denominator > 0.5 else { return p }
        let local = p - center
        let z = (slope.x*local.x + slope.y*local.y) / denominator
        return p + along * z
    }
}
