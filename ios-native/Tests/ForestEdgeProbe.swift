import Foundation
import LieguojiCore

@main enum ForestEdgeProbe {
    static func main() throws {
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
