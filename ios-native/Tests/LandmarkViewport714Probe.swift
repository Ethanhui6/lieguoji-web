// Compile with LandmarkViewport.swift, UniformGrid2D.swift and MapCamera.swift.
import Foundation

@main enum LandmarkViewport714Probe {
    typealias Point = SIMD2<Float>
    struct Feature {
        let anchor: Point
        let pier: Point
    }

    static func batch(_ items: [Feature]) -> LandmarkViewport? {
        LandmarkViewport(items, width: 1600, height: 900) { ($0.anchor, $0.pier) }
    }

    static func main() {
        var features = [Feature]()
        // Deliberately interleave distant cells. Array order matters to labels.
        for i in 0..<2048 {
            let anchor = Point(Float((i * 293) % 1600), Float((i * 157) % 900))
            let pier = i % 4 == 0 ? Point(Float(i % 23 - 11), Float(i % 41 - 20)) : .zero
            features.append(Feature(anchor: anchor, pier: pier))
        }
        let sameAnchor = Point(704, 410)
        features.append(Feature(anchor: sameAnchor, pier: .zero))
        features.append(Feature(anchor: sameAnchor, pier: Point(80, 40)))
        features.append(Feature(anchor: Point(896, 490), pier: Point(-80, -40)))
        features.append(Feature(anchor: Point(1600, 900), pier: .zero))
        let order = Array(features.indices)
        var index = batch(features)!
        precondition(index.candidates(x: 800, y: 450, halfWidth: 800, halfHeight: 450) == nil)
        precondition(index.candidates(x: .nan, y: 0, halfWidth: 10, halfHeight: 10) == nil)
        precondition(index.candidates(x: 0, y: 0, halfWidth: 10, halfHeight: 10, blend: .infinity) == nil)
        let piers = index.candidates(x: 800, y: 450, halfWidth: 16, halfHeight: 1, blend: 1)!
        precondition(piers.contains(2049) && piers.contains(2050))
        let points = features.map { (Double($0.anchor.x), Double($0.anchor.y)) }
        var cities = CityViewport(points: points, width: 1600, height: 900)
        precondition(cities.candidates(x: 800, y: 450, halfWidth: 800, halfHeight: 450) == order)
        var localQueries = 0, tested = 0, totalCandidates = 0
        for i in 0..<480 {
            let scale = [1.1, 4.8, 5.5, 13, 15, 18, 22, 23, 34, 54][(i / 6) % 10]
            let t = min(1, max(0, (Float(scale) - 13) / 10))
            let blend = t * t * (3 - 2*t)
            let cx = Float((i / 60) * 240 - 42) + Float(i % 60) * 0.8
            let cy = Float((i / 60) * 133 - 25) + Float(i % 60) * 0.4
            let angle = Double(i) * .pi / 46
            let camera = MapCamera(centerX: Double(cx), centerY: Double(cy), scale: scale)
                .oriented(heading: angle, pitch: i % 3 == 0 ? .pi / 4 : MapCamera.tabletopPitch(at: scale))
            let landscape = (i / 3) % 2 == 0
            let e = camera.halfExtents(width: landscape ? 844 : 390, height: landscape ? 390 : 844)
            let pad = min(64, max(16, 120 / Float(scale)))
            let w = Float(e.x) + pad, h = Float(e.y) + pad
            func inside(_ p: Point) -> Bool { abs(p.x - cx) <= w && abs(p.y - cy) <= h }
            func visible(_ k: Int) -> Bool {
                let item = features[k]
                return inside(item.anchor + item.pier * blend)
            }
            let local = index.candidates(x: cx, y: cy, halfWidth: w, halfHeight: h, blend: blend)
            let subset = local ?? order
            if local != nil { localQueries += 1 }
            totalCandidates += subset.count
            let before = order.filter(visible)
            // Equal order before projection implies equal screen rectangles,
            // shared-city unions and obstacle insertion after projection.
            precondition(subset.filter(visible) == before)
            let city = cities.candidates(x: cx, y: cy, halfWidth: w, halfHeight: h)
            precondition(city.filter { inside(features[$0].anchor) } == order.filter { inside(features[$0].anchor) })
            tested += 1
        }
        precondition(localQueries > 200 && totalCandidates < features.count * tested / 2)

        // Replacement with the same count and no ports must drop old cells.
        let newFeatures = Array(repeating: Feature(anchor: Point(120, 100), pier: .zero), count: features.count)
        var next = batch(newFeatures)
        precondition(next?.candidates(x: 800, y: 450, halfWidth: 16, halfHeight: 16, blend: 1) == [])
        precondition(next?.candidates(x: 120, y: 100, halfWidth: 2, halfHeight: 2) == order)
        next = batch([])
        precondition(next == nil && batch(Array(features.prefix(127))) == nil)
        features[0] = Feature(anchor: Point(.infinity, 2), pier: .zero)
        precondition(batch(features) == nil)
        print("PASS", tested, "rotated and pitched city/landmark views,", localQueries,
              "local queries,", totalCandidates, "candidates of", features.count * tested,
              "including pier limits, replacement, empty and invalid batches")
    }
}
