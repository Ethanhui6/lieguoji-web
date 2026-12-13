import Foundation
import LieguojiCore

@main enum MountainReliefProbe {
    static func main() throws {
        // A dry channel needs facing shoulders, not just one downhill slope.
        var ring = MountainRelief.CrossSection()
        ring.include(SIMD2(1,0),14)
        ring.include(SIMD2(0,1),-8)
        precondition(ring.hollow == 0)
        ring.include(SIMD2(-1,0),10)
        let valley = ring.hollow
        ring.include(SIMD2(0,-1),-7)
        precondition(valley > 0 && valley < ring.hollow && ring.hollow == 1)
        var closed = MountainRelief.CrossSection()
        closed.include(SIMD2(-1,1),12)
        closed.include(SIMD2(1,-1),15)
        precondition(closed.hollow == 0)
        let args = CommandLine.arguments
        let root = URL(fileURLWithPath:args[1])
        func read(_ p: String) throws -> Data { try Data(contentsOf:root.appendingPathComponent(p)) }
        try NativeEngine.loadCatalogs(traits:read("Catalog/traits.json"), nobleCultures:read("Catalog/noble-cultures.json"),
                                      cultures:read("World/cultures.json"))
        for file in args.dropFirst(3) {
            let game = try NativeEngine(world: Data(contentsOf:URL(fileURLWithPath:file)),requirePlayableMap:true)
            let map = game.directMap!
            let start = Date()
            let mesh = MountainRelief(map)
            let ms = -start.timeIntervalSinceNow*1000
            let again = MountainRelief(map)
            precondition(mesh.summit != nil && mesh.indices.count > 120 && mesh.indices == again.indices)
            let coarse = 12*mesh.grades.reduce(0,+)
            precondition(mesh.indices.count == coarse || mesh.indices.count == 4*coarse)
            var last = 0
            for tile in mesh.tiles {
                precondition(tile.range.lowerBound == last && tile.range.count%12 == 0)
                for i in tile.range {
                    let v = mesh.vertices[Int(mesh.indices[i])]
                    precondition(tile.bounds.contains(CGPoint(x:Double(v.site.x),y:Double(v.site.y))))
                }
                last = tile.range.upperBound
            }
            precondition(last == mesh.indices.count)
            var sites = [SIMD2<Float>:Float]()
            for (v,other) in zip(mesh.vertices,again.vertices) {
                precondition(v.site == other.site && v.paint == other.paint)
                let n = v.paint
                precondition(n.z > 0 && n.w >= 0 && n.w <= 1.001 && v.site.z >= 0 && v.site.w >= 20)
                let p = SIMD2(v.site.x,v.site.y)
                if let h = sites[p] { precondition(abs(v.site.z-h)<0.001) }
                sites[p] = v.site.z
            }
            var flooded = map
            flooded.elevation = [Int16](repeating:19,count:map.cellCount)
            precondition(MountainRelief(flooded).indices.isEmpty)
            let top = mesh.summit!
            let nearby = mesh.tiles.filter { $0.bounds.intersects(CGRect(x:Double(top.x)-21,y:Double(top.y)-36,width:42,height:72)) }
            let bytes = mesh.vertices.count*MemoryLayout<PalaceMesh.Vertex>.stride+mesh.indices.count*4
            print(URL(fileURLWithPath:file).lastPathComponent,map.width,map.height,"sites",map.cellCount,"edges",map.edges.count,
                  "ms",ms,"grade",mesh.grades,"vertices",mesh.vertices.count,"tris",mesh.indices.count/3,"tiles",mesh.tiles.count,
                  "localDraws",nearby.count,"bytes",bytes,"crest",top,"highest",mesh.vertices.map{$0.site.w}.max()!)
            if args[2] != "-" && file == args[3] {
                var sample = [PalaceMesh.Vertex]()
                for i in stride(from:0,to:mesh.indices.count,by:3) {
                    let a = mesh.vertices[Int(mesh.indices[i])].site
                    if abs(a.x-top.x)>39 || abs(a.y-top.y)>39 { continue }
                    for j in i...i+2 { sample.append(mesh.vertices[Int(mesh.indices[j])]) }
                }
                try sample.withUnsafeBytes { try Data($0).write(to:URL(fileURLWithPath:args[2])) }
            }
        }
    }
}
