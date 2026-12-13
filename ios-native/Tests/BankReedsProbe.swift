import Foundation
import LieguojiCore

@main enum BankReedsProbe {
    static func main() throws {
        let root = URL(fileURLWithPath:CommandLine.arguments[1])
        func read(_ p: String) throws -> Data { try Data(contentsOf:root.appendingPathComponent(p)) }
        try NativeEngine.loadCatalogs(traits:read("Catalog/traits.json"),
            nobleCultures:read("Catalog/noble-cultures.json"),cultures:read("World/cultures.json"))
        let mesh = BankReeds.mesh()
        precondition(!mesh.isEmpty && mesh.count.isMultiple(of:3))
        precondition(mesh.count * MemoryLayout<PalaceMesh.Vertex>.stride <= 4096)
        precondition(mesh.allSatisfy { hypot($0.site.x,$0.site.y) < 0.51 && $0.site.z >= 0 })
        let base = LandscapeClearance(width:2048,height:1024)
        var shore = base.bankGrid(width:2048,height:1024)!
        let town = SIMD2<Float>(100,100)
        shore.reserveTown(town,radius:15)
        precondition(shore.contains(town+SIMD2(15,0)))
        precondition(shore.contains(town+SIMD2(9,12)))
        precondition(!shore.contains(town+SIMD2(13,13)))
        let road = CityRoad(city:0,province:0,fromID:1,toID:2,
                            start:SIMD2(20,20),crossing:SIMD2(60,20),end:town)
        shore.reserve(road)
        precondition(shore.contains(SIMD2(36,22)) && !shore.contains(SIMD2(36,25)))
        let large = LandscapeClearance(width:16_384,height:8192)
        precondition(large.bankGrid(width:16_384,height:8192) == nil)
        var count = 0
        for file in CommandLine.arguments.dropFirst(2) {
            let game = try NativeEngine(world:Data(contentsOf:URL(fileURLWithPath:file)),requirePlayableMap:true)
            let map = game.directMap!
            let plots = LandscapePlots.prepare(map)
            precondition(plots.banks == LandscapePlots.prepare(map).banks && plots.banks.count <= 1024)
            let picker = CellPicker(map:map), water = RiverBankIndex(map.rivers)
            let lakes = Set(InlandWater.lakeCells(map))
            let lakeEdges = map.edges.filter { lakes.contains(Int($0.a)) || lakes.contains(Int($0.b)) }
            var basin = 0, nearCity = 0
            for site in plots.banks {
                let p = SIMD2(site.x,site.y), cell = picker.cell(atX:site.x,y:site.y)!
                precondition(map.isLand(cell) && map.province[cell] >= 0 && site.z <= 1)
                precondition(water.nearest(to:p,within:0.51) == nil)
                precondition(map.meta.cities.allSatisfy { hypot($0.x-site.x,$0.y-site.y) > 15 })
                if map.meta.cities.contains(where: { hypot($0.x-site.x,$0.y-site.y) < 22 }) { nearCity += 1 }
                if water.nearest(to:p,within:0.81) == nil {
                    precondition(lakeEdges.contains { edge in
                        let u = p-SIMD2(edge.x1,edge.y1), d = SIMD2(edge.x2-edge.x1,edge.y2-edge.y1)
                        let t = min(1,max(0,(u.x*d.x+u.y*d.y)/max(1e-7,d.x*d.x+d.y*d.y)))
                        let v = u-d*t
                        return v.x*v.x+v.y*v.y < 0.81*0.81
                    })
                    basin += 1
                }
                for road in map.cityRoads {
                    for (a,b) in [(road.start,road.crossing),(road.crossing,road.end)] {
                        let u = p-a, d = b-a
                        let t = min(1,max(0,(u.x*d.x+u.y*d.y)/max(1e-7,d.x*d.x+d.y*d.y)))
                        let r = u-d*t
                        precondition(r.x*r.x+r.y*r.y > 4)
                    }
                }
            }
            print(file,"groves",plots.trees.count,"banks",plots.banks.count,"closed cell lakes",basin,"near city",nearCity)
            count += plots.banks.count
        }
        precondition(count > 0)
    }
}
