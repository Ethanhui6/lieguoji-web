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
        precondition(FieldBanks.growth(at:12) == 1 && FieldBanks.growth(at:10.5) == 0.5)
        precondition(town.contains { $0.site.z > 0.10 } && town.contains { $0.paint.w == 1 })
        let canal = town.filter { $0.paint.w == 0 }
        precondition(canal.count == 36 && canal.allSatisfy { sample in
            mesh.contains { $0.site == sample.site && $0.paint == sample.paint }
        })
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
            let historical = file.contains("sui_tang_618") || file.contains("china_1931")
            func build() -> LandscapePlots {
                relief.vertices.withUnsafeBufferPointer { LandscapePlots.prepare(map,relief:$0,lots:lots,historical:historical) }
            }
            let plots = build()
            precondition(plots.fields == build().fields && plots.fields.count <= 1024 && plots.supports.count <= 2048)
            var benches = 0
            if let nation = map.meta.nations.first(where: { $0.culture == "chinese" && map.meta.cities.indices.contains($0.capital) }) {
                let city = map.meta.cities[nation.capital]
                // MapCamera.scale measures screen points, not pixels. Use
                // the actual gate and daylight headings from the phone tour.
                for (scale,heading) in [(12.0,0.0),(34.0,-0.43)] {
                    let camera = MapCamera(centerX:Double(city.x),centerY:Double(city.y),scale:scale)
                        .oriented(heading:heading,pitch:MapCamera.tabletopPitch(at:scale))
                    let visible = plots.fields.filter { site in
                        let p = camera.toScreen(x:Double(site.x),y:Double(site.y),viewport:(402,874))
                        let height = Double(plots.supports[SIMD2(site.x,site.y)]?.z ?? 0)
                        let f = min(1,max(0,(scale-8)/12))
                        let y = p.y - height*f*f*(3-2*f)*camera.basis.w*scale
                        return p.x >= 0 && p.x < 402 && y >= 0 && y < 874
                    }
                    if file.hasSuffix("sui_tang_618.lgj"), city.name == "长安" { precondition(!visible.isEmpty) }
                    print("capital",city.name,"fields in 402x874 pt at scale",scale,min(32,visible.count))
                }
            }
            let settled = Set(map.meta.cities.map(\.province))
            for site in plots.fields {
                let p = SIMD2(site.x,site.y), cell = picker.cell(atX:site.x,y:site.y)!
                let onBench = map.elevation[cell] >= 44
                if onBench {
                    benches += 1
                    let anchor = plots.supports[p]!
                    precondition((3...8).contains(map.biome[cell]) || (10...11).contains(map.biome[cell]))
                    precondition(anchor.z > 0 && anchor.w >= 44 && hypot(anchor.x,anchor.y) < 0.15)
                    if map.elevation[cell] > 60 || map.biome[cell] > 4 {
                        precondition(historical)
                        precondition(lots.contains { $0.z > 0 && hypot($0.x-p.x,$0.y-p.y) <= 18 })
                        precondition(water.nearest(to:p,within:8.5) != nil)
                    }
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
                    precondition(hypot(city.x-p.x,city.y-p.y) > (lot.z > 0 ? 2 : 15))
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
