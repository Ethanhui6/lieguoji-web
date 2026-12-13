import Foundation
import LieguojiCore

@main enum ForestEdgeProbe {
    static func main() throws {
        // Each diagonal used to cover over 4096 bins and remove all scenery.
        typealias P = SIMD2<Float>
        let a = P(16,16), b = P(2000,1200)
        var corridor = LandscapeClearance(width:2048,height:2048)
        corridor.reserve(b,a,margin:2)
        for k in 0...2000 {
            let p = a + (b-a)*(Float(k)/2000)
            precondition(corridor.contains(p+P(0,2)) && corridor.contains(p-P(0,2)))
        }
        precondition(!corridor.contains(P(400,1100)) && !corridor.contains(P(1700,120)))
        let bend = CityRoad(city:0,province:0,fromID:0,toID:1,
                            start:P(128,100),crossing:P(128,1300),end:P(1856,1300))
        var turns = LandscapeClearance(width:2048,height:2048)
        turns.reserve(bend)
        precondition(turns.contains(P(130,800)) && turns.contains(P(750,1298)))
        precondition(!turns.contains(P(992,700)))
        var large = LandscapeClearance(width:65_536,height:65_536)
        large.reserve(P(64,65_500),P(50_000,64),margin:2)
        precondition(large.contains(P(25_032,32_782)) && !large.contains(P(100,100)))
        // A north-to-south source list, including many rejected candidates.
        // Every eligible region should still get a turn at every layer budget.
        let order = LandscapeOrder(width:256,height:256,seed:57,count:65_536) { i in
            P(Float(i % 256),Float(i / 256))
        }
        for limit in [384,1024,2048] {
            func select() -> [Int] {
                var picks = [Int]()
                order.take(limit) { i in
                    guard i % 16 == 0 else { return false }
                    picks.append(i)
                    return true
                }
                return picks
            }
            let indices = select()
            precondition(indices == select() && Set(indices).count == limit)
            var coverage = [Int](repeating:0,count:256)
            for i in indices { coverage[(i/4096)*16 + (i%256)/16] += 1 }
            precondition(coverage.min()! >= limit/256 && coverage.max()! <= (limit+255)/256)
        }
        let root = URL(fileURLWithPath:CommandLine.arguments[1])
        func read(_ p: String) throws -> Data { try Data(contentsOf:root.appendingPathComponent(p)) }
        try NativeEngine.loadCatalogs(traits:read("Catalog/traits.json"),
            nobleCultures:read("Catalog/noble-cultures.json"),cultures:read("World/cultures.json"))
        let mesh = ForestEdge.mesh()
        precondition(mesh.count == 72 && mesh.allSatisfy { hypot($0.site.x,$0.site.y) < 0.65 && $0.site.z <= 1 })
        for file in CommandLine.arguments.dropFirst(2) {
            let game = try NativeEngine(world: Data(contentsOf:URL(fileURLWithPath:file)),requirePlayableMap:true)
            let map = game.directMap!
            let sites = ForestEdge.sites(map)
            precondition(sites == ForestEdge.sites(map) && sites.count <= 2048)
            let picker = CellPicker(map: map), water = RiverBankIndex(map.rivers)
            for site in sites {
                let p = SIMD2(site.x,site.y)
                let cell = picker.cell(atX:site.x,y:site.y)!
                precondition(map.isLand(cell) && (5...9).contains(map.biome[cell]))
                precondition(water.nearest(to:p,within:1) == nil)
                precondition(map.meta.cities.allSatisfy { hypot($0.x-site.x,$0.y-site.y) > 15 })
            }
            print(file,"groves",sites.count,"cells",map.cellCount)
        }
    }
}
