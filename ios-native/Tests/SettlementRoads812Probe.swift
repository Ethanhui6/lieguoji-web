import Foundation
import Dispatch
import LieguojiCore

/// Link with the FieldBanksProbe renderer sources and pass Resources plus 20K snapshots.
@main enum SettlementRoads812Probe {
    typealias P = SIMD2<Float>
    typealias Lot = (city:Int,center:P,radius:Float)
    static func clock() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
    static func ms(_ start: UInt64) -> Double { Double(clock()-start)/1e6 }

    static func verifyPicker(_ map: WorldMap, _ picker: CellPicker) {
        var samples = [(P,P)]()
        func check(_ p: P, _ n: P) {
            let expected = [p-n,p,p+n].allSatisfy { q in
                guard let i = picker.cell(atX:q.x,y:q.y) else { return false }
                return map.isLand(i)
            }
            precondition(picker.isDryCrossSection(at:p,normal:n) == expected)
            samples.append((p,n))
        }
        for edge in map.edges.prefix(25_000) {
            let a = P(edge.x1,edge.y1), b = P(edge.x2,edge.y2)
            check(a,P(0.16,-0.09))
            check((a+b)*0.5,P(0.072,0))
            check(b,.zero)
        }
        for x in stride(from:Float(0),through:map.width,by:16) {
            check(P(x,map.height*0.51),P(0.1,0.1))
        }
        check(P(-1,0),.zero)
        check(P(map.width,map.height),P(0.15,0.15))
        check(P(.nan,1),.zero)
        var timings = [Double](), verified = 0
        for _ in 0..<5 {
            let start = clock()
            var count = 0
            for (p,n) in samples where picker.isDryCrossSection(at:p,normal:n) { count += 1 }
            timings.append(ms(start))
            verified += count
        }
        print("PICKER",samples.count,"cross sections",verified/5,"dry, median",timings.sorted()[2],"ms")
    }

    static func benchmark(_ map: WorldMap, modern: Bool) {
        let picker = CellPicker(map:map)
        verifyPicker(map,picker)
        let layout = SettlementLayout(map,picker:picker)
        guard var roads = layout.roads else { preconditionFailure("missing roads") }
        var lots = [Lot]()
        var points = [SIMD3<Float>](repeating:.zero,count:map.meta.cities.count)
        layout.forEachTownFootprint { i,p,r in
            lots.append((i,p,r))
            points[i] = SIMD3(p.x,p.y,r)
        }
        let relief = MountainRelief(map)
        let plots = relief.vertices.withUnsafeBufferPointer {
            LandscapePlots.prepare(map,relief:$0,lots:points,historical:true)
        }
        let exits = FieldBanks.exits(plots)
        roads.fieldExits = SettlementRoads.FieldExits(exits)
        let camera = MapCamera(centerX:Double(map.width)*0.5,centerY:Double(map.height)*0.5,scale:34)
            .oriented(heading:0,pitch:MapCamera.tabletopPitch(at:34))
        var capitals = [Int:Bool]()
        for nation in map.meta.nations { capitals[nation.capital] = nation.culture == "chinese" }
        let sites = layout.visible(camera:camera,viewport:((Double(map.width)+32)*34,(Double(map.height)+32)*34),
                                   modern:modern,capitals:capitals,previous:[])
        let routes = SettlementRoutes.prepare(sites,roads:roads,isCancelled:{false})!
        var cold = [Double](), warm = [Double]()
        for _ in 0..<9 {
            let start = clock()
            let rebuilt = SettlementRoutes.prepare(sites,roads:roads,isCancelled:{false})!
            cold.append(ms(start))
            let next = clock()
            let cached = SettlementRoutes.prepare(sites,roads:roads,previous:routes.routes,isCancelled:{false})!
            warm.append(ms(next))
            precondition(!routes.mesh.isEmpty && routes.mesh == cached.mesh && routes.mesh == rebuilt.mesh)
        }
        let hash = routes.mesh.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1.bitPattern)) &* 1099511628211 }
        print("ROADS",map.meta.seed,sites.count,"visible",lots.count,"reserved",routes.mesh.count/7,
              "vertices",String(hash,radix:16),"cold",cold.sorted()[4],"warm",warm.sorted()[4],"ms")
        for site in sites {
            for road in roads.links[site.city] ?? [] {
                guard let lane = roads.approach(road,site:site) else { continue }
                let end = roads.countryEnd(lane,at:site)
                guard let path = roads.fieldPath(lane,at:site,end:end),
                      let exit = exits.first(where:{ $0.x == path.bank.x && $0.y == path.bank.y }) else { continue }
                roads.fieldExits = SettlementRoads.FieldExits([exit])
                let y: Float = path.bank.y < map.height*0.5 ? map.height-8 : 4
                // A long column of other towns lies off camera. All share
                // the road's longitude but only one can block this field.
                let distant = (0..<20_000).map { i -> Lot in
                    let point = P(path.bank.x+Float(i%4)*0.01,y+Float(i%128)*0.01)
                    return (map.meta.cities.count+i,point,0.32)
                }
                let reserveStart = clock()
                roads.reserveTowns(lots+distant)
                let prep = ms(reserveStart)
                var samples = [Double]()
                for _ in 0..<7 {
                    let batch = clock()
                    for _ in 0..<100 {
                        let match = roads.fieldPath(lane,at:site,end:end)
                        precondition(match?.bank == path.bank && match?.road == path.road)
                    }
                    samples.append(ms(batch))
                }
                let obstruction: Lot = (map.meta.cities.count+20_000,path.bank,0.3)
                roads.reserveTowns(lots+distant+[obstruction])
                precondition(roads.fieldPath(lane,at:site,end:end) == nil)
                print("TOWNS",distant.count,"offscreen, reserve",prep,
                      "100 checks median",samples.sorted()[3],"ms, blocker retained")
                return
            }
        }
        preconditionFailure("fixture must include a linked field")
    }

    static func main() throws {
        let root = URL(fileURLWithPath:CommandLine.arguments[1])
        func read(_ p: String) throws -> Data { try Data(contentsOf:root.appendingPathComponent(p)) }
        try NativeEngine.loadCatalogs(traits:read("Catalog/traits.json"),
            nobleCultures:read("Catalog/noble-cultures.json"),cultures:read("World/cultures.json"))
        for file in CommandLine.arguments.dropFirst(2) {
            let game = try NativeEngine(world:Data(contentsOf:URL(fileURLWithPath:file)),requirePlayableMap:true)
            benchmark(game.directMap!,modern:file.contains("modern"))
        }
    }
}
