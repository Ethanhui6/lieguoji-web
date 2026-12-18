import Foundation
import Dispatch
import LieguojiCore

@main enum FieldBanksProbe {
    typealias P = SIMD2<Float>
    typealias Patch = FieldBanks.Patch
    typealias Vertex = PalaceMesh.Vertex

    static func geometry() {
        let dry = Patch(site:SIMD4(50,60,1,0), intake:nil, onRidge:false)
        let wet = Patch(site:SIMD4(150,60,1,-Float.pi/2), intake:P(153,60), onRidge:false)
        let plains = FieldBanks.surface([wet,dry])
        var plots = LandscapePlots()
        plots.fields = [dry.site,wet.site,SIMD4(42,60,1,0)]
        plots.fieldIntakes[wet.center] = wet.intake
        plots.supports[P(42,60)] = SIMD4(0,0,1,51)
        let exits = FieldBanks.exits(plots)
        precondition(exits.count == 2 && exits[0].x < dry.center.x && exits[1].x > dry.center.x)
        for e in exits {
            let u = e.z, v = e.w, bend = LandscapePlots.soilSeed(dry.center)-0.5
            let x = u+(0.09+0.23*bend)*v+0.09*v*v
            let y = v-(0.12+0.30*bend)*u*u+0.14*bend*u
            let seam = x < 0 ? y-0.24-0.23*bend+0.096*x : y+0.20-0.20*bend-0.105*x
            precondition(abs(seam) < 0.001)
        }
        precondition(plains.tiles.map(\.range) == [0..<6,6..<18])
        precondition(plains.vertices.prefix(6).allSatisfy { $0.paint.w == 0 && $0.site.z == 0 })
        precondition(plains.vertices.suffix(12).allSatisfy { $0.paint.w == 3 && $0.site.z == 0 })
        let tip = plains.vertices.filter { $0.paint.y == 3 }
        let ends = Set(tip.map { P($0.site.x,$0.site.y) })
        precondition(ends.count == 2 && ends.reduce(P.zero,+)/2 == wet.intake!)
        for seed: Float in [0,0.25,0.5,0.75,1] {
            let route = (0...64).map { LandscapePlots.feederOffset(at:Float($0)/64,soil:seed) }
            precondition(route.first == 0 && route.last == 0)
            precondition(abs(route[16]) > 0.09 && route[16]*route[48] < 0)
            precondition(route.allSatisfy { abs($0)+0.12 <= 0.39 })
        }
        let visible = ViewportBackingCachePlanner(tiles:plains.tiles.map { ($0.bounds,$0.range) })
        let left = CGRect(x:30,y:30,width:50,height:50)
        precondition(visible.visibleRanges(in:left) == [0..<6])
        precondition(visible.visibleRanges(in:left.offsetBy(dx:97,dy:0)) == [6..<18])
        precondition(visible.visibleRanges(in:left) == [0..<6])

        let bench = Patch(site:dry.site, intake:nil, onRidge:true)
        let corners: [SIMD4<Float>] = [SIMD4(50,60,1,49), SIMD4(48,58,0.94,47),
            SIMD4(52,58,1.06,51), SIMD4(52,62,0.93,48), SIMD4(48,62,1.09,52)]
        let rocks = corners.map { Vertex(site:$0,paint:.zero) }
        let ring: [UInt32] = [0,1,2,0,2,3,0,3,4,0,4,1]
        func terrace(_ indices: [UInt32]) -> [Vertex] {
            rocks.withUnsafeBufferPointer { v in
                indices.withUnsafeBufferPointer { FieldBanks.surface([bench],relief:v,indices:$0).vertices }
            }
        }
        precondition(FieldBanks.surface([bench]).vertices.isEmpty && terrace(Array(ring.dropLast(3))).isEmpty)
        let terraced = terrace(ring)
        precondition(terraced.count == ring.count)
        for (i,v) in terraced.enumerated() {
            // If even one height or raw elevation differs, the two projections
            // can separate during a continuous pitch/relief transition.
            precondition(v.site == corners[Int(ring[i])] && v.paint.w == 0)
        }
        print("FIELD734 plain, intake, tile visibility, open and closed ridge fans PASS")
    }

    static func roads(_ plots: LandscapePlots, _ layout: SettlementLayout, map: WorldMap,
                      picker: CellPicker) -> Int {
        guard var roads = layout.roads else { return 0 }
        let exits = FieldBanks.exits(plots)
        roads.fieldExits = SettlementRoads.FieldExits(exits)
        let camera = MapCamera(centerX:Double(map.width)*0.5,centerY:Double(map.height)*0.5,scale:34)
            .oriented(heading:0,pitch:MapCamera.tabletopPitch(at:34))
        let viewport = ((Double(map.width)+32)*34,(Double(map.height)+32)*34)
        var capitals = [Int:Bool]()
        for n in map.meta.nations { capitals[n.capital] = n.culture == "chinese" }
        let sites = layout.visible(camera:camera,viewport:viewport,modern:false,capitals:capitals,previous:[])
        var paths = 0, candidates = 0
        let begin = DispatchTime.now().uptimeNanoseconds
        var checks: UInt64 = 0
        for site in sites {
            for road in roads.links[site.city] ?? [] {
                guard let lane = roads.approach(road,site:site) else { continue }
                candidates += 1
                let end = roads.countryEnd(lane,at:site)
                let start = DispatchTime.now().uptimeNanoseconds
                let connection = roads.fieldPath(lane,at:site,end:end)
                checks += DispatchTime.now().uptimeNanoseconds-start
                guard let path = connection else { continue }
                precondition(lane.bridges.isEmpty && !lane.finalLegOnly)
                precondition(exits.contains { $0.x == path.bank.x && $0.y == path.bank.y })
                for step in 0...24 {
                    let point = path.bank+(path.road-path.bank)*(Float(step)/24)
                    precondition(picker.cell(atX:point.x,y:point.y).map { map.isLand($0) } == true)
                }
                paths += 1
                if paths > 1 { continue }
                let base = SettlementRoutes([site],roads:layout.roads!)
                let linked = SettlementRoutes([site],roads:roads,previous:base)
                let restored = SettlementRoutes([site],roads:layout.roads!,previous:linked)
                precondition(linked.mesh(for:[site]).count >= base.mesh(for:[site]).count+12*7)
                precondition(restored.mesh(for:[site]) == base.mesh(for:[site]))
                for scale in [5.0,12.0,34.0] {
                    let view = MapCamera(centerX:Double(site.center.x),centerY:Double(site.center.y),scale:scale)
                        .oriented(heading:0.32,pitch:MapCamera.tabletopPitch(at:scale))
                    for point in [road.start,road.crossing,road.end] {
                        let before = base.position(city:site.city,gate:lane.gate,confirmed:point,display:point,camera:view)
                        let after = linked.position(city:site.city,gate:lane.gate,confirmed:point,display:point,camera:view)
                        precondition(before == after)
                    }
                }
            }
        }
        print("FIELD802",sites.count,"towns",exits.count,"bank ends",paths,"dry paths",
              candidates,"lanes",Double(checks)/1e6,"ms in path queries",
              Double(DispatchTime.now().uptimeNanoseconds-begin)/1e6,"ms with lane setup and checks")
        return paths
    }

    static func main() throws {
        geometry()
        if CommandLine.arguments.count == 1 { return }
        let root = URL(fileURLWithPath:CommandLine.arguments[1])
        func read(_ p: String) throws -> Data { try Data(contentsOf:root.appendingPathComponent(p)) }
        try NativeEngine.loadCatalogs(traits:read("Catalog/traits.json"),
            nobleCultures:read("Catalog/noble-cultures.json"),cultures:read("World/cultures.json"))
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
            let historical = ["sui_tang_618","china_1931","zhanguo_260bce","modern_2025"].contains { file.contains($0) }
            func build() -> LandscapePlots {
                relief.vertices.withUnsafeBufferPointer { LandscapePlots.prepare(map,relief:$0,lots:lots,historical:historical) }
            }
            let plots = build(), replay = build()
            precondition(plots.fields == replay.fields && plots.fieldIntakes == replay.fieldIntakes)
            let paths = roads(plots,towns,map:map,picker:picker)
            if file.hasSuffix("sui_tang_618.lgj") { precondition(paths > 0) }
            precondition(plots.fields.count <= 1024 && plots.supports.count <= 2048)
            let ground = relief.vertices.withUnsafeBufferPointer { v in
                relief.indices.withUnsafeBufferPointer { FieldBanks.surface(plots,relief:v,indices:$0) }
            }
            precondition(ground.tiles.flatMap { $0.range } == Array(ground.vertices.indices))
            precondition(ground.vertices.allSatisfy { $0.site.x.isFinite && $0.site.y.isFinite &&
                $0.site.z.isFinite && $0.paint.x.isFinite && $0.paint.y.isFinite && $0.paint.w.isFinite })
            precondition(ground.vertices.filter { $0.paint.w > 0 }.count == plots.fieldIntakes.count*12)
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
                    print("capital",city.name,city.x,city.y,"seed",map.meta.seed,
                          "fields in 402x874 pt at scale",scale,visible.count,"first",visible.first as Any)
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
                for i in 0..<16 {
                    let a = Float(i)*Float.pi/8
                    let q = p + dx*(1.44*cos(a)) + dy*(1.44*sin(a))
                    precondition(picker.cell(atX:q.x,y:q.y) == cell)
                }
                if let intake = plots.fieldIntakes[p] {
                    let direction = intake-p, reach = hypot(direction.x,direction.y)
                    precondition(!onBench && reach <= site.z*3.6 && reach > site.z*1.51)
                    precondition(water.nearest(to:p,within:8) == intake)
                    let tip = p + dy*(reach/site.z)
                    precondition(hypot(tip.x-intake.x,tip.y-intake.y) < 0.001)
                    precondition(picker.cell(atX:intake.x,y:intake.y) == cell)
                    for j in 1..<16 {
                        let t = Float(j)/16
                        let q = p + direction*t + dx*LandscapePlots.feederOffset(at:t,soil:LandscapePlots.soilSeed(p))
                        precondition(picker.cell(atX:q.x,y:q.y) == cell)
                    }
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
            let plains = plots.fields.count - benches
            let countOnSlope = ground.vertices.filter { $0.site.w > 0 }.count
            precondition(ground.vertices.count == 6*(plains+plots.fieldIntakes.count) + countOnSlope)
            print(file,"fields",plots.fields.count,"irrigated",plots.fieldIntakes.count,"bench candidates",benches,
                  "supported triangles",countOnSlope/3,"tiles",ground.tiles.count,"vertices",ground.vertices.count)
            count += plots.fields.count
        }
        precondition(count > 0)
    }
}
