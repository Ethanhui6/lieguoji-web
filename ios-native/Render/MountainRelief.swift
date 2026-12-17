import Foundation
import LieguojiCore

/// The three sites meeting at a Voronoi corner form a face in the travel mesh.
/// Build each dry face once; share every original site and edge midpoint, even
/// when their triangles go into different draw ranges.
struct MountainRelief {
    typealias XY = SIMD2<Float>
    typealias V = SIMD3<Float>
    typealias Vertex = PalaceMesh.Vertex
    private static func ease(_ value: Float) -> Float {
        let progress = min(1,max(0,value))
        return progress*progress*(3-2*progress)
    }
    struct Tile {
        let bounds: CGRect
        let range: Range<Int>
    }
    private struct Corner {
        var a: Int
        var b: Int
        var c: Int = -1
        mutating func include(_ cell: Int) {
            guard cell != a && cell != b && cell != c else { return }
            // Ambiguous junctions at the frame don't define a unique triangle.
            c = c == -1 ? cell : -2
        }
    }
    /// Sample the travel grid around an actual site. Keep one signed rise per
    /// compass octant, so a long boundary cannot outvote another direction.
    struct CrossSection {
        private var rise = SIMD8<Int8>.zero

        mutating func include(_ d: XY, _ delta: Int) {
            guard abs(delta) >= 2, d.x != 0 || d.y != 0 else { return }
            let x = abs(d.x), y = abs(d.y)
            let bin: Int
            if y < x*0.414214 { bin = d.x > 0 ? 0 : 4 }
            else if x < y*0.414214 { bin = d.y > 0 ? 2 : 6 }
            else if d.y > 0 { bin = d.x > 0 ? 1 : 3 }
            else { bin = d.x > 0 ? 7 : 5 }
            let last = Int(rise[bin])
            if abs(delta) > abs(last) || (abs(delta) == abs(last) && delta < last) {
                rise[bin] = Int8(clamping:max(-127,delta))
            }
        }

        var hollow: Float {
            var best: Float = 0
            for i in 0..<8 where rise[i] > 1 {
                // A single hillside is not a pass. Allow a 45-degree bend in
                // the opposite ridge and either of the two downhill channels.
                let far = max(rise[(i+3)&7],rise[(i+4)&7],rise[(i+5)&7])
                let sides = min(rise[i],far)
                guard sides > 1 else { continue }
                let left = min(rise[(i+1)&7],rise[(i+2)&7],rise[(i+3)&7])
                let right = min(rise[(i+5)&7],rise[(i+6)&7],rise[(i+7)&7])
                guard min(left,right) < -1 else { continue }
                let saddle = 0.74 + 0.26*MountainRelief.ease(Float(-max(left,right))/7)
                let depth = MountainRelief.ease(Float(-min(left,right))/7)
                let walls = MountainRelief.ease(Float(sides-1)/9)
                best = max(best,walls * (0.40 + 0.60*depth) * saddle)
            }
            return best
        }
    }

    private(set) var vertices = [Vertex]()
    private(set) var indices = [UInt32]()
    private(set) var tiles = [Tile]()
    private(set) var midIndices = [UInt32]()
    private(set) var midTiles = [Tile]()
    private(set) var summit: XY?
    private(set) var grades = [Int](repeating:0,count:4)

    init(_ map: WorldMap) {
        let n = map.cellCount
        guard n > 2, map.sites.count == 2*n, map.province.count == n else { return }
        let h = map.elevation
        func xy(_ i: Int) -> XY { XY(map.sites[2*i],map.sites[2*i+1]) }
        var sections = [CrossSection](repeating:CrossSection(),count:n)
        var lookup = [XY:Int](), junctions = [Corner]()
        func touch(_ pt: XY, _ a: Int, _ b: Int) {
            guard pt.x > 0 && pt.y > 0 && pt.x < map.width && pt.y < map.height else { return }
            if let j = lookup[pt] {
                junctions[j].include(a)
                junctions[j].include(b)
            } else {
                lookup[pt] = junctions.count
                junctions.append(Corner(a:a,b:b))
            }
        }
        // Two edges incident to a high site suffice, including at a pass.
        for e in map.edges {
            let a = Int(e.a), b = Int(e.b)
            guard a >= 0, b >= 0, a < n, b < n, a != b, max(h[a],h[b]) >= 44 else { continue }
            if min(h[a],h[b]) >= WorldMap.seaLevel, map.province[a] >= 0, map.province[b] >= 0 {
                let d = xy(b)-xy(a), rise = Int(h[b])-Int(h[a])
                if h[a] >= 44 { sections[a].include(d,rise) }
                if h[b] >= 44 { sections[b].include(-d,-rise) }
            }
            touch(XY(e.x1,e.y1),a,b)
            touch(XY(e.x2,e.y2),a,b)
        }
        lookup.removeAll(keepingCapacity:false)
        let hollows = h.indices.map { h[$0] >= 44 ? sections[$0].hollow : 0 }
        sections.removeAll(keepingCapacity:false)
        let spacing = sqrt(max(0.001,map.width*map.height/Float(n)))
        let amplitude = min(6.25,spacing*1.18)
        var points = [UInt64:UInt32](), groups = [Int:[UInt32]]()
        var coarseGroups = [Int:[UInt32]]()
        var mesh = [Vertex](), normals = [V](), gradeSum = [Float](), counts = [Float]()
        var peak: Float = 0
        func at(_ i: Int, _ j: Int, _ grade: Float) -> UInt32 {
            let a = min(i,j), b = max(i,j)
            let key = UInt64(a) << 32 | UInt64(b)
            if let id = points[key] {
                gradeSum[Int(id)] += grade
                counts[Int(id)] += 1
                return id
            }
            let pos = (xy(a)+xy(b))*0.5
            let elevation = Float(Int(h[a])+Int(h[b]))*0.5
            let base = Self.ease((elevation-39)/53)
            // Saddle and spur lift is symmetric in both endpoints. Do not
            // create a random spike over an otherwise level tableland.
            let difference = Self.ease(abs(Float(h[a])-Float(h[b]))/19)
            let fold = sin(pos.x*0.34+pos.y*0.19)*cos(pos.y*0.27-pos.x*0.11)
            // Break a broad crown into spurs without lifting the low passes.
            let crest = sin(pos.x*0.16+pos.y*0.11+sin(pos.y*0.21))
            let shoulder = 0.96 - base*(0.27*crest*crest + 0.038*cos(pos.y*0.37-pos.x*0.18))
            // A continuous low point between two flanks. Preserve the true
            // elevation for snow, slope supports and travel classification.
            let hollow = Self.ease((hollows[a]+hollows[b])*0.5)
            let ripple = fold*difference*0.085*(1-base)*(1-0.90*hollow)
            let lift = amplitude * base * (0.72 + 0.28*base + ripple)*shoulder*(1-0.25*hollow)
            let id = UInt32(mesh.count)
            points[key] = id
            // Temporary until the normal pass. No additional GPU attribute.
            mesh.append(Vertex(site:SIMD4(pos.x,pos.y,lift,elevation),paint:SIMD4(hollow,0,0,0)))
            normals.append(.zero)
            gradeSum.append(grade)
            counts.append(1)
            return id
        }
        func unit(_ vector: V) -> V {
            guard vector.z > 0 else { return V(0,0,1) }
            return vector / sqrt(vector.x*vector.x+vector.y*vector.y+vector.z*vector.z)
        }
        func face(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ tile: Int) {
            let p = mesh[Int(a)].site, u = mesh[Int(b)].site-p, v = mesh[Int(c)].site-p
            let normal = V(u.y*v.z-u.z*v.y,u.z*v.x-u.x*v.z,u.x*v.y-u.y*v.x)
            let up = normal.z < 0 ? -normal : normal
            let lengthSquared = up.x*up.x + up.y*up.y + up.z*up.z
            let weighted = up * sqrt(up.z/max(1e-12,lengthSquared))
            normals[Int(a)] += weighted
            normals[Int(b)] += weighted
            normals[Int(c)] += weighted
            groups[tile, default:[]].append(a)
            groups[tile, default:[]].append(normal.z < 0 ? c : b)
            groups[tile, default:[]].append(normal.z < 0 ? b : c)
        }
        for joint in junctions {
            let a = joint.a, b = joint.b, c = joint.c
            guard c >= 0, min(h[a],h[b],h[c]) >= WorldMap.seaLevel,
                  map.province[a] >= 0, map.province[b] >= 0, map.province[c] >= 0 else { continue }
            let p = xy(a), q = xy(b), r = xy(c)
            let u = q-p, v = r-p
            let span = max(max(abs(u.x),abs(u.y)),max(abs(v.x),abs(v.y)))
            guard span < 4*spacing, abs(u.x*v.y-u.y*v.x) > 0.0001 else { continue }
            let grade = Landform.grade(Int(h[a]),Int(h[b]),Int(h[c]))
            grades[Int(grade)] += 1
            let t = Float(grade)/3
            let x = at(a,a,t), y = at(b,b,t), z = at(c,c,t)
            let ab = at(a,b,t), bc = at(b,c,t), ca = at(c,a,t)
            let center = (p+q+r)/3
            let tile = Int(center.y/88)*65536 + Int(center.x/88)
            let reversed = u.x*v.y-u.y*v.x < 0
            coarseGroups[tile, default:[]].append(x)
            coarseGroups[tile, default:[]].append(reversed ? z : y)
            coarseGroups[tile, default:[]].append(reversed ? y : z)
            face(x,ab,ca,tile)
            face(ab,y,bc,tile)
            face(bc,z,ca,tile)
            face(ab,bc,ca,tile)
            let highest = Float(max(h[a],h[b],h[c])), lowest = Float(min(h[a],h[b],h[c]))
            let rank = highest - abs(41-lowest)*0.68 + t*13 - abs(85-highest)*0.35
            if rank > peak { peak = rank; summit = center }
        }
        // A second subdivision only for maps whose coarse grid would expose
        // large triangular facets up close. Large maps already sample densely.
        let refine = n <= 25_000 && mesh.count < 67_000
        if refine {
            coarseGroups = groups
            for index in mesh.indices {
                let guide = unit(normals[index])
                mesh[index].paint = SIMD4(mesh[index].paint.x,guide.x,guide.y,guide.z)
                normals[index] = .zero
            }
            var half = [UInt64:UInt32]()
            func split(_ i: UInt32, _ j: UInt32) -> UInt32 {
                let a = min(i,j), b = max(i,j), key = UInt64(a)<<32 | UInt64(b)
                if let id = half[key] { return id }
                let p = mesh[Int(a)].site, q = mesh[Int(b)].site
                var m = (p+q)*0.5
                let from = mesh[Int(a)].paint, to = mesh[Int(b)].paint
                let guide = (from+to)*0.5
                let delta = q-p
                func tangent(_ end: SIMD4<Float>) -> Float {
                    -(end.y*delta.x + end.z*delta.y) / max(0.18,end.w)
                }
                let correction = (tangent(from)-tangent(to))*0.125
                let limit = abs(delta.z)*0.24
                m.z += max(-limit,min(limit,correction))
                let id = UInt32(mesh.count)
                half[key] = id
                mesh.append(Vertex(site:m,paint:guide))
                gradeSum.append(gradeSum[Int(a)]/counts[Int(a)] + gradeSum[Int(b)]/counts[Int(b)])
                counts.append(2)
                normals.append(.zero)
                return id
            }
            for key in groups.keys.sorted() {
                guard let list = groups.removeValue(forKey:key) else { continue }
                groups[key] = []
                groups[key]?.reserveCapacity(list.count*4)
                for i in stride(from:0,to:list.count,by:3) {
                    let x = list[i], y = list[i+1], z = list[i+2]
                    let a = split(x,y), b = split(y,z), c = split(z,x)
                    face(x,a,c,key)
                    face(a,y,b,key)
                    face(b,z,c,key)
                    face(a,b,c,key)
                }
            }
        }
        for i in mesh.indices {
            let guide = mesh[i].paint
            var normal = unit(normals[i])
            if refine {
                let weight = 0.35 + 0.16*guide.x + 0.08*normal.z
                normal = unit(normal*(1-weight) + V(guide.y,guide.z,guide.w)*weight)
            }
            // Fewer exposed rock ledges in the sheltered bottom. The flanks
            // retain their own normals and the original route grade is intact.
            let roughness = gradeSum[i]/counts[i] * (1-0.65*guide.x)
            mesh[i].paint = SIMD4(normal,roughness)
        }
        vertices = mesh
        for tile in groups.keys.sorted() {
            guard let list = groups[tile], !list.isEmpty else { continue }
            let start = indices.count
            indices.append(contentsOf:list)
            var left = map.width, right: Float = 0, top = map.height, bottom: Float = 0
            for id in list {
                let p = mesh[Int(id)].site
                left = min(left,p.x)
                right = max(right,p.x)
                top = min(top,p.y)
                bottom = max(bottom,p.y)
            }
            let bounds = CGRect(x:Double(left),y:Double(top),width:Double(right-left),height:Double(bottom-top))
                .insetBy(dx:-10,dy:-10)
            tiles.append(Tile(bounds:bounds,range:start..<indices.count))
            if let coarse = coarseGroups.removeValue(forKey:tile) {
                let midStart = midIndices.count
                midIndices.append(contentsOf:coarse)
                midTiles.append(Tile(bounds:bounds,range:midStart..<midIndices.count))
            }
        }
    }
}
