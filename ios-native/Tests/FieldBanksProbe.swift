import Foundation
import LieguojiCore

@main enum FieldBanksProbe {
    static func main() throws {
        let root = URL(fileURLWithPath:CommandLine.arguments[1])
        func read(_ p: String) throws -> Data { try Data(contentsOf:root.appendingPathComponent(p)) }
        try NativeEngine.loadCatalogs(traits:read("Catalog/traits.json"),
            nobleCultures:read("Catalog/noble-cultures.json"),cultures:read("World/cultures.json"))
        let mesh = FieldBanks.mesh(), town = FieldBanks.mesh(overview:true)
        precondition(town.count == 60 && town.allSatisfy { hypot($0.site.x,$0.site.y) < 1.51 })
        precondition(FieldBanks.growth(at:9) == 0 && FieldBanks.growth(at:12) > 0.50 && FieldBanks.growth(at:14) == 1)
        precondition(town.allSatisfy { v in mesh.contains { $0.site == v.site } })
        precondition(mesh.count == 120 && mesh.count * MemoryLayout<PalaceMesh.Vertex>.stride <= 4096)
        precondition(mesh.allSatisfy { hypot($0.site.x,$0.site.y) < 1.51 && $0.site.z >= 0 })
        precondition(mesh.contains { $0.site.z > 0.07 } && mesh.contains { $0.paint.w == 1 })
        var count = 0
        for file in CommandLine.arguments.dropFirst(2) {
            let game = try NativeEngine(world:Data(contentsOf:URL(fileURLWithPath:file)),requirePlayableMap:true)
            let map = game.directMap!
            let picker = CellPicker(map:map), water = RiverBankIndex(map.rivers)
            let towns = SettlementLayout(map,picker:picker)
            var lots = [SIMD3<Float>](repeating:.zero,count:map.meta.cities.count)
            towns.forEachTownFootprint { city, center, radius in
                lots[city] = SIMD3(center.x,center.y,radius)
            }
            let relief = MountainRelief(map)
            func build() -> LandscapePlots {
                relief.vertices.withUnsafeBufferPointer { LandscapePlots.prepare(map,relief:$0,lots:lots) }
            }
            let plots = build()
            precondition(plots.fields == build().fields && plots.fields.count <= 1024 && plots.supports.count <= 2048)
            var benches = 0
            if let nation = map.meta.nations.first(where: { $0.culture == "chinese" && map.meta.cities.indices.contains($0.capital) }) {
                let city = map.meta.cities[nation.capital]
                let halfHeight = Float(2622/24.0 / cos(MapCamera.tabletopPitch(at:12)))
                let visible = plots.fields.filter { abs($0.x-city.x) <= 1206/24.0 && abs($0.y-city.y) <= halfHeight }
                print("capital",city.name,"fields in 1206x2622 at scale 12",min(32,visible.count))
            }
            let settled = Set(map.meta.cities.map(\.province))
            for site in plots.fields {
                let p = SIMD2(site.x,site.y), cell = picker.cell(atX:site.x,y:site.y)!
                let onBench = map.elevation[cell] >= 44
                if onBench {
                    benches += 1
                    let anchor = plots.supports[p]!
                    precondition((3...4).contains(map.biome[cell]) && (44...60).contains(map.elevation[cell]))
                    precondition(anchor.z > 0 && anchor.w == Float(map.elevation[cell]) && hypot(anchor.x,anchor.y) < 0.15)
                    precondition(water.nearest(to:p,within:9.5) != nil)
                } else {
                    precondition((3...8).contains(map.biome[cell]) && (21...34).contains(map.elevation[cell]))
                    precondition(map.biome[cell] <= 4 || map.meta.provinces[Int(map.province[cell])].terrain == "plain")
                }
                precondition(settled.contains(Int(map.province[cell])) && site.w.isFinite)
                precondition(water.nearest(to:p,within:site.z*1.51) == nil)
                for (i,city) in map.meta.cities.enumerated() {
                    let lot = lots[i]
                    if lot.z > 0 { precondition(hypot(lot.x-p.x,lot.y-p.y) > lot.z+1.55) }
                    precondition(hypot(city.x-p.x,city.y-p.y) > (onBench && lot.z > 0 ? 2 : 15))
                }
                let dx = SIMD2(cos(site.w),sin(site.w))*site.z
                let dy = SIMD2(-dx.y,dx.x)
                for vertex in mesh {
                    let q = p + dx*vertex.site.x + dy*vertex.site.y
                    precondition(picker.cell(atX:q.x,y:q.y) == cell)
                }
                for road in map.cityRoads {
                    var links = [(road.start,road.crossing),(road.crossing,road.end)]
                    if let upstream = road.upstream { links += [(upstream.start,upstream.crossing),(upstream.crossing,road.start)] }
                    for (a,b) in links {
                        let u = p-a, d = b-a
                        let t = min(1,max(0,(u.x*d.x+u.y*d.y)/max(1e-7,d.x*d.x+d.y*d.y)))
                        let r = u-d*t
                        precondition(r.x*r.x+r.y*r.y > 4)
                    }
                }
            }
            print(file,"groves",plots.trees.count,"banks",plots.banks.count,"fields",plots.fields.count,"terraces",benches)
            count += plots.fields.count
        }
        precondition(count > 0)
    }
}
