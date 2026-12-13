import Foundation
import LieguojiCore

/// Coordinates used to draw a settlement never replace the city's simulation or route anchor.
struct SettlementLayout: Sendable {
    struct Instance: Equatable {
        let city: Int
        let province: Int
        let anchor: SIMD2<Float>
        let center: SIMD2<Float>
        let factor: Float
        let shape: Int                  // 0...2 town kits, 3 palace
        let detailed: Bool
        var half: SIMD2<Float> {
            (shape == 3 ? SIMD2<Float>(4.23, 3.73) : SIMD2<Float>(2.96, 2.96)) * factor
        }
        var labelRadius: Float {
            max(half.x + abs(center.x - anchor.x), half.y + abs(center.y - anchor.y)) + factor * 0.3
        }
        func contains(_ p: SIMD2<Float>) -> Bool {
            let d = center - p, r = half
            return abs(d.x) <= r.x && abs(d.y) <= r.y
        }
    }

    private struct Edge {
        let a: SIMD2<Float>
        let delta: SIMD2<Float>
        let inverse: Float
        func closest(_ p: SIMD2<Float>) -> SIMD2<Float> {
            let d = p - a
            let t = max(0, min(1, (d.x * delta.x + d.y * delta.y) * inverse))
            return a + delta * t
        }
    }

    private struct Plot: Sendable {
        let index: Int
        let province: Int
        let point: SIMD2<Float>
        let center: SIMD2<Float>
        let clearance: Float
        let neighbor: Float
        let isSeat: Bool
        let localStyle: Int
    }
    private let plots: [Plot]           // west to east, built once per city layout
    private static func square(_ d: SIMD2<Float>) -> Float { d.x*d.x + d.y*d.y }
    init(_ map: WorldMap, picker existing: CellPicker? = nil) {
        let picker = existing ?? CellPicker(map: map)
        let cities = map.meta.cities, marks = MapLayers.cityMarks(map)
        // Only nearby coasts can constrain a footprint. Never rescan all shore segments while panning.
        let span: Float = 16
        func bucket(_ x: Float) -> Int { Int(floor(x / span)) }
        var bins: [SIMD2<Int>: [Edge]] = [:]
        func add(_ x: Float, _ y: Float, _ x2: Float, _ y2: Float) {
            guard x.isFinite, y.isFinite, x2.isFinite, y2.isFinite,
                  min(x,x2) >= -span, min(y,y2) >= -span, max(x,x2) <= map.width+span, max(y,y2) <= map.height+span else { return }
            let v = SIMD2(x2 - x, y2 - y), s = Self.square(v)
            guard s > 1e-9 else { return }
            let edge = Edge(a: SIMD2(x,y), delta: v, inverse: 1/s)
            for i in bucket(min(x,x2))...bucket(max(x,x2)) {
                for j in bucket(min(y,y2))...bucket(max(y,y2)) {
                    bins[SIMD2(i,j),default: []].append(edge)
                }
            }
        }
        // Use the actual land mesh, not province ownership. Unclaimed land is still dry.
        for e in map.edges {
            guard e.a >= 0, e.b >= 0, Int(e.a) < map.cellCount, Int(e.b) < map.cellCount,
                  map.isLand(Int(e.a)) != map.isLand(Int(e.b)) else { continue }
            add(e.x1,e.y1,e.x2,e.y2)
        }
        if bins.isEmpty && map.coast.count >= 4 {
            for i in stride(from: 0, through: map.coast.count - 4, by: 4) {
                add(map.coast[i],map.coast[i+1],map.coast[i+2],map.coast[i+3])
            }
        }
        func clearance(_ p: SIMD2<Float>) -> (Float,SIMD2<Float>) {
            var best = min(8, max(0,min(min(p.x,map.width-p.x),min(p.y,map.height-p.y))))
            var direction = SIMD2<Float>.zero
            for x in bucket(p.x-8)...bucket(p.x+8) {
                for y in bucket(p.y-8)...bucket(p.y+8) {
                    guard let edges = bins[SIMD2(x,y)] else { continue }
                    for e in edges {
                        let v = p - e.closest(p), d = Self.square(v)
                        if d < best * best {
                            best = d.squareRoot()
                            direction = v / max(0.0001,best)
                        }
                    }
                }
            }
            return (best,direction)
        }
        let order = cities.indices.filter {
            let c = cities[$0]
            guard map.meta.provinces.indices.contains(c.province), c.x.isFinite, c.y.isFinite,
                  let cell = picker.cell(atX: c.x, y: c.y) else { return false }
            return map.isLand(cell)
        }.sorted { cities[$0].x == cities[$1].x ? $0 < $1 : cities[$0].x < cities[$1].x }
        var points = [Plot]()
        points.reserveCapacity(order.count)
        for (row,i) in order.enumerated() {
            let city = cities[i], p = SIMD2(city.x,city.y)
            var nearest2: Float = 169
            for sign in [-1,1] {
                var j = row + sign
                while order.indices.contains(j) {
                    let other = cities[order[j]]
                    let dx = other.x - p.x
                    if dx*dx >= nearest2 { break }
                    nearest2 = min(nearest2,Self.square(SIMD2(dx,other.y-p.y)))
                    j += sign
                }
            }
            let neighbor = nearest2.squareRoot() * 0.48
            let (d,normal) = clearance(p)
            var center = p, room = d
            if d < 5.8 && d > 0.01 && normal != .zero {
                // Never move further than the nearest boundary. Checking the endpoint too
                // protects narrow peninsulas where the other shore may be even closer.
                let step = min(min(d * 0.9,neighbor * 0.28),min(1.6,5.8-d))
                let inland = p + normal * step
                let better = min(clearance(inland).0,neighbor-step)
                if better > min(d,neighbor) + 0.01, let cell = picker.cell(atX: inland.x, y: inland.y),
                   map.isLand(cell) { center = inland; room = better }
            }
            let nation = map.meta.provinces[city.province].nation
            let style = map.meta.nations.indices.contains(nation) && map.meta.nations[nation].culture == "chinese" ? 0 : 1
            points.append(Plot(index: i,province: city.province,point: p,center: center,clearance: room,neighbor: neighbor,
                               isSeat: marks[i] != .city,localStyle: style))
        }
        plots = points
    }


    // Screenshot tour only. Select real non-capitals with room for a full-size town.
    // The shore sample needs a measured shift and a coast visible at the target zoom.
    func tourSites(excluding capitals: Set<Int>) -> (town: Int?, shore: Int?) {
        var town: Int?, shore: Int?
        var best: Float = 0
        for plot in plots where !capitals.contains(plot.index) && min(plot.clearance,plot.neighbor) > 3.2 {
            let displacement = Self.square(plot.center - plot.point)
            if displacement > best { best = displacement; shore = plot.index }
            if town == nil && displacement == 0 { town = plot.index }
        }
        return (town, shore)
    }

    func visible(camera: MapCamera, viewport: (width: Double, height: Double), modern: Bool,
                 capitals: [Int: Bool], previous: [Instance]) -> [Instance] {
        guard camera.pitch > 0.02, camera.scale > 8, viewport.width > 0, viewport.height > 0 else { return [] }
        let e = camera.halfExtents(width: viewport.width, height: viewport.height)
        let lower = Float(camera.centerX - e.x) - 9, upper = Float(camera.centerX + e.x) + 9
        var lo = 0, hi = plots.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if plots[mid].point.x < lower { lo = mid + 1 } else { hi = mid }
        }
        var result: [Instance] = []
        let scale = Float(camera.scale)
        let t = min(1, (scale-8)/5)
        let growth = 0.26 + 0.74*t*t*(3-2*t)
        let old = Set(previous.lazy.filter { $0.detailed }.map { $0.city })
        // At most 64 visible models; keep the old emblem for any below the screen-space budget.
        // Depth comparisons are local to one mesh, so footprints also reserve their projected bounds.
        var seen: [(SIMD2<Double>,Double)] = []
        var candidates: [(Int,Instance,SIMD2<Double>,Double)] = []
        for plot in plots[lo...] {
            if plot.point.x > upper { break }
            if abs(Double(plot.point.y) - camera.centerY) > e.y + 9 { continue }
            let capital = capitals[plot.index]
            let palace = capital == true && !modern
            let target: Float = palace ? 1 : (capital != nil ? 0.96 : (plot.isSeat ? 0.74 : 0.55))
            let radius: Float = palace ? 5.83 : 4.22
            let room = min(plot.clearance,plot.neighbor)
            let factor = min(target * growth,room/radius)
            if factor*scale < (palace ? 0.82 : 1.9) { continue }
            let center = plot.center
            let p = camera.toScreen(x: Double(center.x),y: Double(center.y),viewport: viewport)
            let projected = SIMD2(p.x,p.y)
            let extent = Double(factor*radius*scale)
            if p.x < -extent || p.y < -extent || p.x > viewport.width+extent || p.y > viewport.height+extent { continue }
            let detailScale = scale * min(1, factor / target)
            let high = detailScale >= (old.contains(plot.index) ? 16.5 : 18)
            let instance = Instance(city: plot.index,province: plot.province,
                                    anchor: plot.point,center: center,factor: factor,
                                    shape: palace ? 3 : (modern ? 2 : plot.localStyle),detailed: high)
            let rank = palace ? 0 : (capital != nil ? 1 : (plot.isSeat ? 2 : 3))
            candidates.append((rank,instance,projected,extent))
        }
        candidates.sort { a,b in
            if a.0 != b.0 { return a.0 < b.0 }
            return a.1.city < b.1.city
        }
        var palaces = 0
        for (rank,instance,p,r) in candidates {
            guard result.count < 64 else { break }
            if rank == 0 && palaces >= 4 { continue }
            if seen.contains(where: { q,other in
                let delta = q - p
                return delta.x*delta.x + delta.y*delta.y < (r+other)*(r+other)
            }) { continue }
            if rank == 0 { palaces += 1 }
            seen.append((p,r))
            result.append(instance)
        }
        return result
    }
}

/// Keep the label priority order from setCities. A full view uses the original order directly.
/// A small viewport only sorts the indices of the intersecting buckets, never the entire map.
struct CityViewport {
    private let grid: UniformGrid2D?
    private let order: [Int]
    private let area: Double
    init(points: [(Double,Double)], width: Double, height: Double) {
        area = width * height
        order = Array(points.indices)
        grid = points.count >= 384 && width > 0 && height > 0
            ? UniformGrid2D(points: points, minX: 0, minY: 0, maxX: width, maxY: height) : nil
    }

    func candidates(x: Float, y: Float, halfWidth: Float, halfHeight: Float) -> [Int] {
        guard let grid, Double(halfWidth) * Double(halfHeight) * 4 < area * 0.075 else { return order }
        var result: [Int] = []
        result.reserveCapacity(96)
        // Leave an allowance for Float rounding. The renderer still performs its exact bounds test.
        grid.forEachInBox(minX: Double(x-halfWidth)-0.01, minY: Double(y-halfHeight)-0.01,
                          maxX: Double(x+halfWidth)+0.01, maxY: Double(y+halfHeight)+0.01) { result.append($0) }
        result.sort()
        return result
    }
}
