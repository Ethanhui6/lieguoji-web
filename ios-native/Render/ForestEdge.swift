import Foundation
import LieguojiCore

/// One off-thread pass shares city reserves, approach lanes and the exact
/// river/lake footprint across the small near-view landscape batches.
struct LandscapePlots {
    typealias P = SIMD2<Float>
    typealias Site = SIMD4<Float>   // centre, scale, bearing
    var trees = [Site]()
    var banks = [Site]()
    var fields = [Site]()

    static func prepare(_ map: WorldMap) -> Self {
        let n = map.cellCount
        guard n > 0, n <= 90_000, map.sites.count == 2*n, map.biome.count == n,
              map.province.count == n, map.offsets.count == n+1,
              map.rivers.count <= 1_200_000, map.width > 0, map.height > 0 else { return Self() }
        let seed = map.meta.seed.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
        // Exclude whole blocks, including bridgeheads and the bends from a
        // province road into the actual gate. Over-exclusion is harmless.
        var blocked = Set<SIMD2<Int>>()
        func bin(_ v: Float) -> Int { Int(floor(v / 8)) }
        func reserve(_ a: P, _ b: P, margin: Float) -> Bool {
            guard abs(a.x) < 65_536, abs(a.y) < 65_536, abs(b.x) < 65_536, abs(b.y) < 65_536 else { return false }
            let xs = bin(min(a.x,b.x)-margin)...bin(max(a.x,b.x)+margin)
            let ys = bin(min(a.y,b.y)-margin)...bin(max(a.y,b.y)+margin)
            guard xs.count * ys.count < 4096 else { return false }
            for x in xs { for y in ys { blocked.insert(SIMD2(x,y)) } }
            return blocked.count <= 65_536
        }
        for city in map.meta.cities {
            let p = P(city.x,city.y)
            guard reserve(p,p,margin:15) else { return Self() }
        }
        for road in map.cityRoads {
            guard reserve(road.start,road.end,margin:2), reserve(road.start,road.crossing,margin:2),
                  reserve(road.crossing,road.end,margin:2) else { return Self() }
        }
        // Follow the local contour instead of lining fields up on a screen grid.
        // Use settled lowland plains and grassland. This marks no economic land use.
        let settled = Set(map.meta.cities.map(\.province))
        func plain(_ i: Int) -> Bool {
            let province = Int(map.province[i])
            guard (21...34).contains(map.elevation[i]), (3...8).contains(map.biome[i]),
                  map.meta.provinces.indices.contains(province), settled.contains(province) else { return false }
            // Historic rice-growing plains may have humid forest climate.
            // Preserve tree and shore placements before considering any plots.
            return map.biome[i] <= 4 || map.meta.provinces[province].terrain == "plain"
        }
        var grades = [P](repeating:.zero,count:n)
        var unsuitable = Set<Int>()
        for edge in map.edges {
            let a = Int(edge.a), b = Int(edge.b)
            guard a >= 0, a < n, b >= 0, b < n else { continue }
            if map.elevation[a] < 20 || map.elevation[a] >= 40 { unsuitable.insert(b) }
            if map.elevation[b] < 20 || map.elevation[b] >= 40 { unsuitable.insert(a) }
            let rise = Float(map.elevation[b]) - Float(map.elevation[a])
            guard rise != 0 && (plain(a) || plain(b)) else { continue }
            let d = P(map.sites[b*2]-map.sites[a*2],map.sites[b*2+1]-map.sites[a*2+1])
            let slope = d * (rise / max(1,d.x*d.x+d.y*d.y))
            grades[a] += slope
            grades[b] += slope
        }
        let water = RiverBankIndex(map.rivers)
        var result = Self()
        func inside(_ p: P, _ cell: Int, radius: Float = 1) -> Bool {
            let start = Int(map.offsets[cell]), end = Int(map.offsets[cell+1])
            guard end-start >= 3, end <= map.vertices.count/2 else { return false }
            var odd = false, j = end-1
            for i in start..<end {
                let a = P(map.vertices[i*2],map.vertices[i*2+1])
                let b = P(map.vertices[j*2],map.vertices[j*2+1])
                let d = b-a, u = p-a
                let t = min(1,max(0,(u.x*d.x+u.y*d.y) / max(1e-8,d.x*d.x+d.y*d.y)))
                let r = u-d*t
                guard r.x*r.x+r.y*r.y > radius*radius else { return false }
                if (a.y > p.y) != (b.y > p.y), p.x < d.x*u.y/d.y + a.x { odd.toggle() }
                j = i
            }
            return odd
        }
        for i in 0..<n where map.province[i] >= 0 && (5...9).contains(map.biome[i]) &&
            (22...36).contains(map.elevation[i]) && !unsuitable.contains(i) {
            var h = seed ^ (UInt32(i) &* 2_654_435_761)
            h = (h ^ (h >> 16)) &* 2_246_822_519
            guard h & 3 == 0 else { continue }
            let angle = Float((h >> 2) & 255) * (2 * Float.pi / 256)
            let p = P(map.sites[i*2],map.sites[i*2+1]) + P(cos(angle),sin(angle)) * 1.3
            guard p.x > 1, p.y > 1, p.x < map.width-1, p.y < map.height-1,
                  !blocked.contains(SIMD2(bin(p.x),bin(p.y))), inside(p,i),
                  water.nearest(to:p,within:1.1) == nil else { continue }
            result.trees.append(Site(p.x,p.y,0.68 + Float((h >> 10) & 63)*0.005,angle))
            if result.trees.count == 2048 { break }
        }
        func ordered(_ a: Site, _ b: Site) -> Bool { a.x == b.x ? a.y < b.y : a.x < b.x }
        result.trees.sort(by:ordered)
        // Discard the neighbourhood of an existing cluster. A two-unit bin
        // and its neighbours leave ample room for both meshes at full scale.
        var claimed = Set<SIMD2<Int>>()
        func block(_ p: P) -> SIMD2<Int> { SIMD2(Int(p.x/2),Int(p.y/2)) }
        func claim(_ p: P) {
            let k = block(p)
            for x in -1...1 { for y in -1...1 { claimed.insert(SIMD2(k.x+x,k.y+y)) } }
        }
        for site in result.trees { claim(P(site.x,site.y)) }

        let lakes = Set(InlandWater.lakeCells(map))
        func hash(_ i: Int) -> UInt32 {
            var h = seed ^ (UInt32(truncatingIfNeeded:i) &* 2_654_435_761)
            h = (h ^ (h >> 16)) &* 2_246_822_519
            return h ^ (h >> 13)
        }
        func canGrow(_ i: Int) -> Bool {
            map.province[i] >= 0 && (20...37).contains(map.elevation[i]) &&
                ((3...9).contains(map.biome[i]) || map.biome[i] == 12)
        }
        func bank(_ boundary: P, _ inland: P, _ i: Int, _ h: UInt32) {
            let d = hypot(inland.x,inland.y)
            guard d > 0.001, d.isFinite else { return }
            let normal = inland/d
            let p = boundary + normal * (0.61 + Float(h & 31)*0.005)
            guard p.x > 0.6, p.y > 0.6, p.x < map.width-0.6, p.y < map.height-0.6,
                  !blocked.contains(SIMD2(bin(p.x),bin(p.y))), !claimed.contains(block(p)),
                  inside(p,i,radius:0.52), water.nearest(to:p,within:0.52) == nil else { return }
            // Local +y points toward the water. The whole base stays on land.
            let angle = atan2(normal.x,-normal.y)
            result.banks.append(Site(p.x,p.y,0.67 + Float((h >> 8) & 63)*0.005,angle))
            claim(p)
        }
        if !lakes.isEmpty {
            for (j,edge) in map.edges.enumerated() {
                let a = Int(edge.a), b = Int(edge.b)
                guard a >= 0, a < n, b >= 0, b < n else { continue }
                let i = lakes.contains(a) ? b : (lakes.contains(b) ? a : -1)
                guard i >= 0, canGrow(i) else { continue }
                let h = hash(j), from = P(edge.x1,edge.y1), to = P(edge.x2,edge.y2)
                let boundary = from + (to-from)*(0.31+Float((h>>16)&63)*0.006)
                var normal = P(from.y-to.y,to.x-from.x)
                let dry = P(map.sites[i*2],map.sites[i*2+1])-boundary
                if normal.x*dry.x+normal.y*dry.y < 0 { normal = -normal }
                bank(boundary,normal,i,h)
                if result.banks.count == 384 { break }
            }
        }
        // Vector bays and channels use the nearest point on the saved water
        // triangles. A bend or second arm inside the footprint rejects a site.
        if !map.rivers.isEmpty {
            let stride = max(1,(n+11_999)/12_000)
            for i in Swift.stride(from:Int(seed % UInt32(stride)),to:n,by:stride) where canGrow(i) {
                let center = P(map.sites[i*2],map.sites[i*2+1])
                guard center.x > 0, center.y > 0, center.x < map.width, center.y < map.height,
                      let edge = water.nearest(to:center,within:5.5) else { continue }
                bank(edge,center-edge,i,hash(i))
                if result.banks.count == 1024 { break }
            }
        }
        result.banks.sort(by:ordered)

        // Keep all vertices inside one dry cell. A field needs more room
        // than reeds, so the adjacent two-unit bins must be vacant as well.
        func spaceForField(_ p: P) -> Bool {
            let k = block(p)
            for x in -1...1 {
                for y in -1...1 where claimed.contains(SIMD2(k.x+x,k.y+y)) { return false }
            }
            return true
        }
        for i in 0..<n where plain(i) && !unsuitable.contains(i) {
            let h = hash(i)
            guard h & 3 != 0 else { continue }
            let p = P(map.sites[2*i],map.sites[2*i+1])
            let scale = 0.76 + 0.004*Float((h >> 8) & 63)
            let radius = 1.51 * scale
            guard p.x > radius, p.y > radius, p.x < map.width-radius, p.y < map.height-radius,
                  !blocked.contains(SIMD2(bin(p.x),bin(p.y))), spaceForField(p),
                  inside(p,i,radius:radius), water.nearest(to:p,within:radius+0.12) == nil else { continue }
            let g = grades[i]
            let inclination = hypot(g.x,g.y)
            guard inclination < 2.9 else { continue }
            let jitter = Float((h >> 16) & 255)/255 - 0.5
            let turn = inclination > 0.035 ? atan2(-g.x,g.y) + jitter*0.16 : jitter*Float.pi
            result.fields.append(Site(p.x,p.y,scale,turn))
            claim(p)
            if result.fields.count == 1024 { break }
        }
        result.fields.sort(by:ordered)
        return result
    }
}

/// Two saplings share a small mesh. Their whole footprint must fit the same
/// dry forest polygon, clear of the surveyed road, river and city reserves.
enum ForestEdge {
    typealias V = SIMD3<Float>
    typealias Site = LandscapePlots.Site
    static func sites(_ map: WorldMap) -> [Site] { LandscapePlots.prepare(map).trees }

    static func mesh() -> [PalaceMesh.Vertex] {
        var out = [PalaceMesh.Vertex]()
        func crown(_ center: V, _ r: Float, _ h: Float, _ dye: V) {
            let ring = [V(-r,0,0),V(0,-r,0),V(r,0,0),V(0,r,0)]
            let top = center + V(-0.04*r,0,h)
            for i in 0..<4 {
                let color = dye * ([1.19,0.96,0.69,0.84] as [Float])[i]
                for v in [center + ring[i],center + ring[(i+1)%4],top] {
                    out.append(PalaceMesh.Vertex(site:SIMD4(v,0),paint:SIMD4(color,0)))
                }
            }
        }
        for (x,y,k) in [(-0.23,0.11,1),(0.23,-0.17,0.74)] as [(Float,Float,Float)] {
            crown(V(x,y,0),0.085*k,0.47*k,V(0.39,0.29,0.19))
            crown(V(x,y,0.13*k),0.29*k,0.55*k,V(0.21,0.39,0.26))
            crown(V(x,y,0.38*k),0.22*k,0.53*k,V(0.34,0.52,0.31))
        }
        return out
    }
}
