import Foundation
import LieguojiCore

@main enum FieldBanksProbe {
    static func main() throws {
        let root = URL(fileURLWithPath:CommandLine.arguments[1])
        func read(_ p: String) throws -> Data { try Data(contentsOf:root.appendingPathComponent(p)) }
        try NativeEngine.loadCatalogs(traits:read("Catalog/traits.json"),
            nobleCultures:read("Catalog/noble-cultures.json"),cultures:read("World/cultures.json"))
        let mesh = FieldBanks.mesh()
        precondition(mesh.count == 120 && mesh.count * MemoryLayout<PalaceMesh.Vertex>.stride <= 4096)
        precondition(mesh.allSatisfy { hypot($0.site.x,$0.site.y) < 1.51 && $0.site.z >= 0 })
        precondition(mesh.contains { $0.site.z > 0.07 } && mesh.contains { $0.paint.w == 1 })
        var count = 0
        for file in CommandLine.arguments.dropFirst(2) {
            let game = try NativeEngine(world:Data(contentsOf:URL(fileURLWithPath:file)),requirePlayableMap:true)
            let map = game.directMap!
            let plots = LandscapePlots.prepare(map)
            precondition(plots.fields == LandscapePlots.prepare(map).fields && plots.fields.count <= 1024)
            let picker = CellPicker(map:map), water = RiverBankIndex(map.rivers)
            let settled = Set(map.meta.cities.map(\.province))
            for site in plots.fields {
                let p = SIMD2(site.x,site.y), cell = picker.cell(atX:site.x,y:site.y)!
                precondition((3...8).contains(map.biome[cell]) && (21...34).contains(map.elevation[cell]))
                precondition(map.biome[cell] <= 4 || map.meta.provinces[Int(map.province[cell])].terrain == "plain")
                precondition(settled.contains(Int(map.province[cell])) && site.w.isFinite)
                precondition(water.nearest(to:p,within:site.z*1.51) == nil)
                precondition(map.meta.cities.allSatisfy { hypot($0.x-site.x,$0.y-site.y) > 15 })
                let dx = SIMD2(cos(site.w),sin(site.w))*site.z
                let dy = SIMD2(-dx.y,dx.x)
                for vertex in mesh {
                    let q = p + dx*vertex.site.x + dy*vertex.site.y
                    precondition(picker.cell(atX:q.x,y:q.y) == cell)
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
            print(file,"groves",plots.trees.count,"banks",plots.banks.count,"fields",plots.fields.count)
            count += plots.fields.count
        }
        precondition(count > 0)
    }
}
