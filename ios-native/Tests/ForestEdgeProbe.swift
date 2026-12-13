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
        let crowns = GroundPatch.broadleaf.mesh()
        precondition(crowns.map(\.site) != mesh.map(\.site))
        func density(_ biome: UInt8, _ neighbours: UInt8, ridge: Bool = false) -> Int {
            (0..<256).compactMap { i in
                GroundPatch(biome:biome)!.placement(.zero,biome:biome,roll:UInt32(i)<<8,
                    phase:0,cover:SIMD2(neighbours,6),onRidge:ridge)
            }.count
        }
        precondition(density(6,1) < density(6,3) && density(6,3) < density(6,6))
        precondition(density(6,6) < density(8,6) && density(9,6,ridge:true) < density(9,6))
        print("dry edge/half/inside, wet inside, high pine",density(6,1),density(6,3),density(6,6),
              density(8,6),density(9,6,ridge:true))
        for file in CommandLine.arguments.dropFirst(2) {
            let game = try NativeEngine(world: Data(contentsOf:URL(fileURLWithPath:file)),requirePlayableMap:true)
            let map = game.directMap!
            let picker = CellPicker(map:map)
            let towns = SettlementLayout(map,picker:picker)
            var lots = [SIMD3<Float>](repeating:.zero,count:map.meta.cities.count)
            towns.forEachTownFootprint { city, center, radius in
                lots[city] = SIMD3(center.x,center.y,radius)
            }
            let relief = MountainRelief(map)
            let plots = relief.vertices.withUnsafeBufferPointer { LandscapePlots.prepare(map,relief:$0,lots:lots) }
            let again = relief.vertices.withUnsafeBufferPointer { LandscapePlots.prepare(map,relief:$0,lots:lots) }
            precondition(plots.supports == again.supports)
            let sites = plots.trees
            precondition(sites == again.trees && plots.ground == again.ground)
            precondition(plots.ground.reduce(sites.count) { $0 + $1.count } <= 2048)
            let water = RiverBankIndex(map.rivers)
            var highTrees = 0, townTrees = 0
            func checkTown(_ p: P, tree: Bool) {
                var reclaimed = false
                for (i,city) in map.meta.cities.enumerated() {
                    let distance = hypot(city.x-p.x,city.y-p.y), lot = lots[i]
                    guard tree, lot.z > 0 else { precondition(distance > 15); continue }
                    precondition(distance > 2 && hypot(lot.x-p.x,lot.y-p.y) > lot.z+1.55)
                    if distance <= 15 { reclaimed = true }
                }
                if reclaimed { townTrees += 1 }
            }
            func clearRoads(_ p: P) -> Bool {
                for road in map.cityRoads {
                    var segments = [(road.start,road.crossing),(road.crossing,road.end)]
                    if let upstream = road.upstream {
                        segments.append((upstream.start,upstream.crossing))
                        segments.append((upstream.crossing,road.start))
                    }
                    for (a,b) in segments {
                        let d = b-a, u = p-a
                        let t = min(1,max(0,(u.x*d.x+u.y*d.y)/max(1e-7,d.x*d.x+d.y*d.y)))
                        let r = u-d*t
                        if r.x*r.x+r.y*r.y <= 4 { return false }
                    }
                }
                return true
            }
            for kind in GroundPatch.allCases {
                let mesh = kind.mesh()
                precondition(!mesh.isEmpty && mesh.count <= 72 && mesh.count.isMultiple(of:3))
                precondition(mesh.allSatisfy { hypot($0.site.x,$0.site.y) <= kind.radius && $0.site.z >= 0 })
                precondition(mesh.contains { $0.site.z >= 0.16 })
                if kind == .tundra || kind == .snowfield {
                    precondition(mesh.contains { $0.site.z > 0.18 && $0.paint.z > 0.8 })
                    precondition(mesh.contains { $0.site.z == 0 && $0.paint.z < 0.7 })
                }
                var lastX = -Float.infinity
                for site in plots.ground[kind.rawValue] {
                    let p = SIMD2(site.x,site.y), cell = picker.cell(atX:site.x,y:site.y)!
                    precondition(site.x >= lastX && site.w.isFinite && site.z > 0)
                    lastX = site.x
                    precondition(map.isLand(cell) && GroundPatch(map,cell:cell) == kind)
                    precondition(water.nearest(to:p,within:kind.radius*site.z) == nil)
                    if kind.forest { precondition(clearRoads(p)) }
                    if map.elevation[cell] >= 44 {
                        if kind.forest { highTrees += 1 }
                        let support = plots.supports[p]!
                        precondition(support.z > 0 && support.w == Float(map.elevation[cell]))
                        precondition(p == P(map.sites[cell*2],map.sites[cell*2+1]))
                    }
                    checkTown(p,tree:kind.forest)
                    let dx = SIMD2(cos(site.w),sin(site.w))*site.z, dy = SIMD2(-dx.y,dx.x)
                    for vertex in mesh {
                        let q = p + dx*vertex.site.x + dy*vertex.site.y
                        precondition(picker.cell(atX:q.x,y:q.y) == cell)
                    }
                }
                print(file,kind,plots.ground[kind.rawValue].count)
            }
            for site in sites {
                let p = SIMD2(site.x,site.y)
                let cell = picker.cell(atX:site.x,y:site.y)!
                precondition(map.isLand(cell) && GroundPatch(map,cell:cell) == .pine && clearRoads(p))
                precondition(water.nearest(to:p,within:1) == nil)
                checkTown(p,tree:true)
            }
            print(file,"town trees",townTrees,"upstream",map.cityRoads.filter { $0.upstream != nil }.count)
            print(file,"flat pine",sites.count,"slope groves",highTrees,"raised",plots.supports.count,
                  "total",plots.ground.reduce(sites.count) { $0 + $1.count },"cells",map.cellCount)
        }
    }
}
