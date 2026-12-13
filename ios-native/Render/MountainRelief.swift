import Foundation
import LieguojiCore

/// The three sites meeting at a Voronoi corner form a face in the travel mesh.
/// Build each dry face once; share every original site and edge midpoint, even
/// when their triangles go into different draw ranges.
struct MountainRelief {
    typealias XY = SIMD2<Float>
    typealias V = SIMD3<Float>
    typealias Vertex = PalaceMesh.Vertex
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
    private(set) var vertices = [Vertex]()
    private(set) var indices = [UInt32]()
    private(set) var tiles = [Tile]()
    private(set) var summit: XY?
    private(set) var grades = [Int](repeating:0,count:4)

    init(_ map: WorldMap) {
        let n = map.cellCount
        guard n > 2, map.sites.count == 2*n, map.province.count == n else { return }
        let h = map.elevation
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
            touch(XY(e.x1,e.y1),a,b)
            touch(XY(e.x2,e.y2),a,b)
        }
        lookup.removeAll(keepingCapacity:false)
        let spacing = sqrt(max(0.001,map.width*map.height/Float(n)))
        let amplitude = min(6.25,spacing*1.18)
        var points = [UInt64:UInt32](), groups = [Int:[UInt32]]()
        var mesh = [Vertex](), normals = [V](), gradeSum = [Float](), counts = [Float]()
        var peak: Float = 0
        func xy(_ i: Int) -> XY { XY(map.sites[2*i],map.sites[2*i+1]) }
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
            let base = max(0,min(1,(elevation-39)/48))
            // Saddle and spur lift is symmetric in both endpoints. Do not
            // create a random spike over an otherwise level tableland.
            let difference = min(1,abs(Float(h[a])-Float(h[b]))/16)
            let fold = sin(pos.x*0.79+pos.y*0.43)*cos(pos.y*0.39-pos.x*0.18)
            // Break a broad crown into spurs without lifting the low passes.
            let crest = abs(sin(pos.x*0.24+pos.y*0.16+sin(pos.y*0.32)))
            let shoulder = 0.99 - base*(0.30*crest + 0.07*cos(pos.y*0.69-pos.x*0.3))
            let lift = amplitude * base * (0.38 + 0.62*base + fold*difference*0.22)*shoulder
            let id = UInt32(mesh.count)
            points[key] = id
            mesh.append(Vertex(site:SIMD4(pos.x,pos.y,lift,elevation),paint:.zero))
            normals.append(.zero)
            gradeSum.append(grade)
            counts.append(1)
            return id
        }
        func face(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ tile: Int) {
            let p = mesh[Int(a)].site, u = mesh[Int(b)].site-p, v = mesh[Int(c)].site-p
            let normal = V(u.y*v.z-u.z*v.y,u.z*v.x-u.x*v.z,u.x*v.y-u.y*v.x)
            let up = normal.z < 0 ? -normal : normal
            normals[Int(a)] += up
            normals[Int(b)] += up
            normals[Int(c)] += up
            groups[tile, default:[]].append(a)
            groups[tile, default:[]].append(b)
            groups[tile, default:[]].append(c)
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
        if n <= 25_000 && mesh.count < 67_000 {
            var half = [UInt64:UInt32]()
            func split(_ i: UInt32, _ j: UInt32) -> UInt32 {
                let a = min(i,j), b = max(i,j), key = UInt64(a)<<32 | UInt64(b)
                if let id = half[key] { return id }
                let p = mesh[Int(a)].site, q = mesh[Int(b)].site
                var m = (p+q)*0.5
                let crossing = min(1,abs(q.z-p.z)*0.83)
                let capacity = min(min(m.z,6.52-m.z),0.64)
                let fold = sin(m.x*1.13+m.y*0.29+sin(m.y*0.58))*cos(m.y*1.29-m.x*0.33)
                m.z += max(0,capacity)*fold*(0.27+crossing*0.73)
                let id = UInt32(mesh.count)
                half[key] = id
                mesh.append(Vertex(site:m,paint:.zero))
                gradeSum.append(gradeSum[Int(a)]/counts[Int(a)] + gradeSum[Int(b)]/counts[Int(b)])
                counts.append(2)
                normals.append(.zero)
                return id
            }
            normals = [V](repeating:.zero,count:mesh.count)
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
            let n = normals[i]
            let len = max(0.00001,sqrt(n.x*n.x+n.y*n.y+n.z*n.z))
            mesh[i].paint = SIMD4(n/len,gradeSum[i]/counts[i])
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
            tiles.append(Tile(bounds:CGRect(x:Double(left),y:Double(top),width:Double(right-left),height:Double(bottom-top))
                .insetBy(dx:-10,dy:-10),range:start..<indices.count))
        }
    }
}
