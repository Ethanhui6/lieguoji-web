import Foundation

/// A single immutable ground layer. The vertex stream supplies world positions
/// and coordinates along/across the local contour. Parcel boundaries and
/// furrows are evaluated over this same support at every camera scale.
enum FieldBanks {
    typealias P = SIMD2<Float>
    typealias Site = SIMD4<Float>
    typealias Vertex = PalaceMesh.Vertex

    struct Patch {
        let site: Site
        let intake: P?
        let onRidge: Bool
        var center: P { P(site.x, site.y) }
    }

    struct Tile {
        let bounds: CGRect
        let range: Range<Int>
    }

    struct Surface {
        var vertices = [Vertex]()
        var tiles = [Tile]()
    }

    /// Place the two exits on the outer halves of the planted banks.
    /// Invert the same contour warp used by palaceFragment, so a path
    /// ends on the ridge between parcels, never in the middle of a crop.
    static func exits(_ plots: LandscapePlots) -> [Site] {
        var ends = [Site]()
        ends.reserveCapacity(plots.fields.count*2)
        for site in plots.fields {
            let p = P(site.x,site.y)
            guard plots.supports[p] == nil, plots.fieldIntakes[p] == nil else { continue }
            let bend = LandscapePlots.soilSeed(p)-0.5
            let axis = P(cos(site.w),sin(site.w))*site.z
            for sign: Float in [-1,1] {
                let x = sign*0.46
                let y: Float = sign < 0 ? 0.24+0.23*bend-0.096*x : -0.20+0.20*bend+0.105*x
                var u = x, v = y
                for _ in 0..<3 {
                    v = y + (0.12+0.30*bend)*u*u - 0.14*bend*u
                    u = x - (0.09+0.23*bend)*v - 0.09*v*v
                }
                let d = axis*u + P(-axis.y,axis.x)*v
                ends.append(Site(p.x+d.x,p.y+d.y,d.x,d.y))
            }
        }
        return ends.sorted { $0.x < $1.x }
    }

    /// The painted flatland is inside the surveyed radius of 1.51.
    /// No visible rectangle is drawn. Its transparent margin accommodates
    /// staggered end parcels. The feeder is a narrow extension of the same
    /// surface which terminates exactly on a verified bank.
    static func plain(_ patch: Patch, into vertices: inout [Vertex]) {
        let p = patch.center, s = patch.site
        let along = P(cos(s.w), sin(s.w))*s.z
        let across = P(-along.y, along.x)
        let tone = LandscapePlots.soilSeed(p)
        let end = patch.intake.map { hypot($0.x-p.x,$0.y-p.y) / s.z } ?? 0
        func point(_ u: Float, _ v: Float) -> Vertex {
            let q = p + along*u + across*v
            return Vertex(site: SIMD4(q.x,q.y,0,0), paint: SIMD4(u,v,tone,end))
        }
        func strip(_ half: Float, _ start: Float, _ stop: Float) {
            let a = point(-half,start), b = point(half,start)
            let c = point(half,stop), d = point(-half,stop)
            vertices.append(contentsOf:[a,b,c,a,c,d])
        }
        // The fragment footprint is clipped to a 1.44-radius dry disk. The
        // extra room outside the beds carries an eroded grass/earth verge.
        // The second strip contains the whole surveyed S-bend and berms.
        strip(1.45,-1.45,1.45)
        if end > 1.45 { strip(0.39,1.45,end) }
    }

    /// Reuse complete triangles adjoining each surveyed terrace vertex.
    /// Reprojecting the *original* three ridge heights in Metal matches
    /// even the moving high-zoom relief. A tangent plane would float above
    /// one side and disappear behind the other as the pitch changes.
    private static func slopes(_ patches: [Patch], _ vertices: UnsafeBufferPointer<Vertex>,
                               _ indices: UnsafeBufferPointer<UInt32>) -> [Int:[Vertex]] {
        var surveyed = [P:Int]()
        for i in patches.indices where patches[i].onRidge { surveyed[patches[i].center] = i }
        guard !surveyed.isEmpty, !vertices.isEmpty else { return [:] }
        var anchors = [Int:Int]()
        var marks = [Int32](repeating:-1,count:vertices.count)
        for (i,v) in vertices.enumerated() where v.site.w >= 44 {
            if let id = surveyed.removeValue(forKey:P(v.site.x,v.site.y)) {
                marks[i] = Int32(id)
                anchors[id] = i
                if surveyed.isEmpty { break }
            }
        }
        var rings = [Int:[Int]]()
        for i in stride(from:0,to:indices.count - indices.count%3,by:3) {
            let a = Int(indices[i]), b = Int(indices[i+1]), c = Int(indices[i+2])
            guard a < marks.count, b < marks.count, c < marks.count else { continue }
            if marks[a] >= 0 { rings[Int(marks[a]),default:[]].append(contentsOf:[b,c]) }
            if marks[b] >= 0 { rings[Int(marks[b]),default:[]].append(contentsOf:[c,a]) }
            if marks[c] >= 0 { rings[Int(marks[c]),default:[]].append(contentsOf:[a,b]) }
        }
        var result = [Int:[Vertex]]()
        for (id,ring) in rings where (6...32).contains(ring.count) {
            let patch = patches[id], p = patch.center
            func delta(_ i: Int) -> P { P(vertices[i].site.x,vertices[i].site.y) - p }
            // An open fan at the margin or a steep, narrow sliver has no
            // credible terrace. Do not force a model onto it.
            var spacious = 1.51 * patch.site.z
            var parity = Set<Int>()
            for i in stride(from:0,to:ring.count,by:2) {
                let a = delta(ring[i]), b = delta(ring[i+1])
                let d = b-a
                let height = abs(a.x*d.y - a.y*d.x) / max(0.0001,hypot(d.x,d.y))
                spacious = min(spacious,height)
                for index in [ring[i],ring[i+1]] {
                    if !parity.insert(index).inserted { parity.remove(index) }
                }
            }
            guard parity.isEmpty, spacious > 0.65 else { continue }
            let tangent = P(cos(patch.site.w),sin(patch.site.w)) * (1.51 / spacious)
            let tone = LandscapePlots.soilSeed(p)
            func drape(_ index: Int) -> Vertex {
                let d = delta(index)
                let u = d.x*tangent.x + d.y*tangent.y
                let v = d.y*tangent.x - d.x*tangent.y
                return Vertex(site:vertices[index].site, paint:SIMD4(u,v,tone,0))
            }
            var stream = [Vertex]()
            guard let anchor = anchors[id] else { continue }
            let middle = drape(anchor)
            for i in stride(from:0,to:ring.count,by:2) {
                stream.append(contentsOf:[middle,drape(ring[i]),drape(ring[i+1])])
            }
            result[id] = stream
        }
        return result
    }

    static func surface(_ sites: LandscapePlots, relief: UnsafeBufferPointer<Vertex>? = nil,
                        indices: UnsafeBufferPointer<UInt32>? = nil) -> Surface {
        let patches = sites.fields.map { site -> Patch in
            let p = P(site.x,site.y)
            return Patch(site:site, intake:sites.fieldIntakes[p], onRidge:sites.supports[p] != nil)
        }
        return surface(patches,relief:relief,indices:indices)
    }

    static func surface(_ patches: [Patch], relief: UnsafeBufferPointer<Vertex>? = nil,
                        indices: UnsafeBufferPointer<UInt32>? = nil) -> Surface {
        var terraces = [Int:[Vertex]]()
        if let relief, let indices { terraces = slopes(patches,relief,indices) }
        var groups = [Int:[Int]]()
        for (i,item) in patches.enumerated() {
            guard !item.onRidge || terraces[i] != nil else { continue }
            let p = item.center, size = item.site.z
            guard (0...65536).contains(p.x), (0...65536).contains(p.y),
                  size.isFinite, size > 0, size < 2, item.site.w.isFinite else { continue }
            groups[Int(p.y/96)*1024 + Int(p.x/96),default:[]].append(i)
        }
        var out = Surface()
        out.vertices.reserveCapacity(patches.count*8)
        for key in groups.keys.sorted() {
            guard let group = groups[key] else { continue }
            let start = out.vertices.count
            for i in group {
                if let hill = terraces[i] { out.vertices.append(contentsOf:hill) }
                else { plain(patches[i], into:&out.vertices) }
            }
            let bounds = CGRect(x:key%1024*96, y:key/1024*96, width:96, height:96)
            out.tiles.append(Tile(bounds:bounds, range:start..<out.vertices.count))
        }
        return out
    }
}
