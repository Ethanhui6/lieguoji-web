import Foundation
import LieguojiCore

/// A removable footbridge for an active boarding or landing order. Its points
/// use map coordinates. Neither the port marker nor the city centre is a berth.
struct HarbourGangway: Equatable {
    typealias Point = SIMD2<Float>
    let ship: Point
    let shore: Point
    let land: Point       // end of the gangway, just inside the verified dry leg

    init?(ship: Point, land: Point, province: Int, picker: CellPicker, map: WorldMap) {
        let delta = land - ship
        let length = hypot(delta.x, delta.y)
        guard length.isFinite, length >= 0.25, length <= 6,
              map.meta.provinces.indices.contains(province), map.province.count == map.cellCount,
              map.offsets.count == map.cellCount+1,
              let wet = picker.cell(atX: ship.x, y: ship.y),
              let dry = picker.cell(atX: land.x, y: land.y),
              map.elevation.indices.contains(wet), map.elevation.indices.contains(dry),
              !map.isLand(wet), map.isLand(dry), Int(map.province[dry]) == province else { return nil }

        // Walk only the polygons touched by the actual order. Require both
        // neighbours to agree on each cut. Skipping a thin island, a gap in
        // the mesh or a sliver below the picker's precision must fail closed.
        let ray = SIMD2<Double>(delta)
        let start = SIMD2<Double>(ship)
        func cross(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { a.x*b.y - a.y*b.x }
        func boundary(_ cell: Int, after entry: Double) -> Double? {
            let first = Int(map.offsets[cell]), end = Int(map.offsets[cell+1])
            guard end-first >= 3, end <= map.vertices.count/2 else { return nil }
            func vertex(_ i: Int) -> SIMD2<Double> {
                SIMD2(Double(map.vertices[i*2]), Double(map.vertices[i*2+1])) - start
            }
            let epsilon = 1e-8
            var a = vertex(end-1), shared = entry == 0, exit = 1.0
            for i in first..<end {
                let b = vertex(i), edge = b-a
                let determinant = cross(ray, edge)
                if abs(determinant) > 1e-12 {
                    let along = cross(a, ray)/determinant
                    if along >= -epsilon && along <= 1+epsilon {
                        let t = cross(a, edge)/determinant
                        // A corner touch is not a navigable shared edge.
                        if t >= -epsilon && t <= 1+epsilon && (along <= epsilon || along >= 1-epsilon) { return nil }
                        if abs(t-entry) <= epsilon { shared = true }
                        if t > entry+epsilon && t < exit { exit = t }
                    }
                } else if abs(cross(a, ray)) <= 1e-12 {
                    // An edge running exactly along the ramp has no unique bank.
                    return nil
                }
                a = b
            }
            return shared ? exit : nil
        }

        var cell = wet, entry = 0.0, coast: Double?
        for _ in 0..<12 {
            guard map.elevation.indices.contains(cell), let exit = boundary(cell, after: entry) else { return nil }
            if map.isLand(cell) {
                guard Int(map.province[cell]) == province else { return nil }
                if coast == nil { coast = entry }
            } else if coast != nil { return nil }
            if exit >= 1 {
                guard cell == dry, let coast, coast * Double(length) >= 0.2 else { return nil }
                let bank = ship + delta * Float(coast)
                let inset = min(0.09, length * (1-Float(coast)))
                let foot = bank + delta * (inset / length)
                guard let landing = picker.cell(atX: foot.x, y: foot.y),
                      map.elevation.indices.contains(landing), map.isLand(landing),
                      Int(map.province[landing]) == province else { return nil }
                self.ship = ship
                self.shore = bank
                self.land = foot
                return
            }
            let step = min(0.002 / Double(length), (1-exit)*0.5)
            let sample = ship + delta * Float(exit+step)
            guard let next = picker.cell(atX: sample.x, y: sample.y), next != cell else { return nil }
            cell = next
            entry = exit
        }
        return nil
    }

    /// MapRenderer's coloured triangle stream. Warm cross-planks lie on dark
    /// stringers, with linen lashings at the piles and stone shoes at the bank.
    func append(to vertices: inout [Float]) {
        typealias RGB = SIMD3<Float>
        let wood = RGB(0.48,0.315,0.195), linen = RGB(0.91,0.84,0.66)
        let stone = RGB(0.66,0.59,0.48), slate = RGB(0.235,0.32,0.35)
        let vector = land - ship, length = hypot(vector.x,vector.y)
        let along = vector / length, across = Point(-along.y,along.x)
        let boards = min(48,max(3,Int((length/0.105).rounded())))
        let pitch = length/Float(boards)
        func point(_ p: Point, _ tint: RGB) {
            vertices.append(p.x); vertices.append(p.y)
            vertices.append(tint.x); vertices.append(tint.y); vertices.append(tint.z); vertices.append(1)
        }
        func strip(_ a: Float, _ b: Float, _ l: Float, _ r: Float, _ tint: RGB) {
            let p = ship + along*a, q = ship + along*b
            let left = across*l, right = across*r
            point(p+left,tint); point(q+left,tint); point(q+right,tint)
            point(p+left,tint); point(q+right,tint); point(p+right,tint)
        }
        strip(0,length,-0.154,0.154,wood*0.57)
        for i in 0..<boards {
            let a = Float(i)*pitch, b = a+pitch
            let light: Float = 1.17 + Float((i*7)%5)*0.045
            strip(a+pitch*0.08,b,-0.136,0.136,wood*light)
            strip(a+pitch*0.08,a+pitch*0.22,-0.136,0.136,wood*(light+0.24))
        }
        for side in [-1 as Float,1] {
            let mid = side*0.139
            strip(0,length,mid-0.019,mid+0.019,wood*0.84)
            strip(0,length,mid-0.016,mid-0.005,wood*1.57)
            let spans = max(1,Int((length/0.76).rounded(.up)))
            for i in 0...spans {
                let t = 0.042 + (length-0.084)*Float(i)/Float(spans)
                if i == spans {
                    strip(length-0.115,length,mid-0.073,mid+0.073,slate*0.88)
                    strip(length-0.100,length,mid-0.067,mid+0.061,stone*1.13)
                }
                strip(t-0.04,t+0.04,mid-0.041,mid+0.041,wood*0.55)
                strip(t-0.031,t+0.031,mid-0.032,mid+0.032,linen*0.87)
                strip(t-0.019,t+0.019,mid-0.020,mid+0.020,wood*0.99)
            }
        }
    }
}

/// Bring a near-view *label* along the verified wet leg, never a berth or
/// a naval route. Retain the real point if there is no unique matching pier.
enum HarbourPin {
    typealias Point = SIMD2<Float>
    static func offset(port: Point, province: Int, shore: Point, outward: Point,
                       picker: CellPicker, map: WorldMap) -> Point? {
        let foot = shore - outward * 0.12
        guard let walk = HarbourGangway(ship: port,land: foot,province: province,picker: picker,map: map),
              hypot(walk.shore.x-shore.x,walk.shore.y-shore.y) < 0.25 else { return nil }
        let delta = walk.shore - port
        let distance = hypot(delta.x,delta.y)
        guard distance > 1.15 else { return nil }
        return delta * (1 - 1.05 / distance)
    }

    static func blend(_ scale: Float) -> Float {
        let t = min(1, max(0, (scale-13)/10))
        return t*t*(3-2*t)
    }
}
