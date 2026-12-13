import Foundation
import LieguojiCore

/// Compile with the same Render sources as SettlementProbe. Pass Resources/World.
/// Checks layout instances before Metal projection, including zooms where a
/// waterfront lot is visible but its quay is still too small to draw.
@main enum SettlementContinuityProbe {
    typealias Item = SettlementLayout.Instance
    typealias Point = SIMD2<Float>
    static let viewport = (width: 390.0, height: 844.0)
    static let zooms = Array(9...34) + Array((9...33).reversed())

    static func camera(_ p: Point, _ zoom: Int, _ k: Int) -> MapCamera {
        let z = Double(zoom)
        return MapCamera(centerX: Double(p.x),centerY: Double(p.y),scale: z)
            .oriented(heading: Double(k) * .pi / 4, pitch: MapCamera.tabletopPitch(at: z))
    }

    static func checkIdentity(_ item: Item, _ full: Item) {
        precondition(item.city == full.city && item.province == full.province)
        precondition(item.anchor == full.anchor && item.center == full.center && item.grade == full.grade)
        precondition(item.variation == full.variation && item.alternateWard == full.alternateWard)
        precondition(item.alternateQuay == full.alternateQuay && item.medium == full.medium)
        precondition(item.quarterTurn == full.quarterTurn, "turn on zoom \(item.city)")
        precondition(item.frontageDirection == full.bank?.outward, "lost frontage \(item.city)")
        precondition(item.bank == nil || item.bank == full.bank, "temporary quay \(item.city)")
    }

    static func world(_ map: WorldMap) {
        let layout = SettlementLayout(map)
        var capitals: [Int:Bool] = [:]
        for n in map.meta.nations where map.meta.cities.indices.contains(n.capital) {
            capitals[n.capital] = n.culture == "chinese"
        }
        guard let (a,b) = layout.tourPair() else { preconditionFailure("No adjacent tour sites") }
        let left = map.meta.cities[a], right = map.meta.cities[b]
        var pan = 0
        for modern in [false,true] {
            for k in 0..<8 {
                var previous = [Item]()
                for step in 0...60 {
                    let t = Float(step)/60
                    let p = Point(left.x,left.y)*(1-t) + Point(right.x,right.y)*t
                    let lens = camera(p,13,k)
                    let items = layout.visible(camera: lens, viewport: viewport, modern: modern,
                                               capitals: capitals, previous: previous)
                    for index in [a,b] {
                        guard let item = items.first(where: { $0.city == index }) else {
                            preconditionFailure("Lost adjacent city during pan")
                        }
                        if let old = previous.first(where: { $0.city == index }) { precondition(item == old) }
                    }
                    previous = items
                    pan += 1
                }
            }
        }
        print("continuous pan",a,b,pan,"frames")
        let opening = SettlementLayout.openingStyles(map)
        var wards = Set<Bool>(), coasts = Set<Bool>(), rivers = Set<Bool>()
        var views = 0, transitions = 0, modernViews = 0
        for (i,city) in map.meta.cities.enumerated() {
            let anchor = Point(city.x,city.y)
            func visible(_ camera: MapCamera, _ modern: Bool, _ previous: [Item]) -> [Item] {
                layout.visible(camera: camera, viewport: viewport, modern: modern,
                               capitals: capitals, previous: previous)
            }
            let reference = visible(camera(anchor,34,0),false,[])
            guard let full = reference.first(where: { $0.city == i }) else { preconditionFailure("Missing \(i)") }
            precondition(full.shape == (capitals[i] == true ? 3 : opening[city.province]))
            if full.medium { wards.insert(full.alternateWard) }
            if let edge = full.bank, !edge.lake {
                if edge.sea { coasts.insert(full.alternateQuay) } else { rivers.insert(full.alternateQuay) }
            }
            for k in 0..<8 {
                var previous = [Item]()
                for (step,zoom) in zooms.enumerated() {
                    let lens = camera(anchor,zoom,k)
                    let next = visible(lens,false,previous)
                    let old = previous.first { $0.city == i }
                    previous = next
                    guard let item = next.first(where: { $0.city == i }) else {
                        precondition(zoom < 13 || full.factor*Float(zoom) < 1.9, "lost \(i) at \(zoom)")
                        if step > 0 && zoom > zooms[step-1] {
                            precondition(old == nil, "lost town while zooming in")
                        }
                        continue
                    }
                    checkIdentity(item,full)
                    precondition(item.shape == full.shape)
                    if zoom >= 13 { precondition(item.bank == full.bank && item.factor == full.factor) }
                    if let old, (old.bank == nil) != (item.bank == nil) { transitions += 1 }
                    views += 1
                    let modern = visible(lens,true,next)
                    guard let now = modern.first(where: { $0.city == i }) else {
                        precondition(full.shape == 3 && full.factor*Float(zoom) < 1.9)
                        continue
                    }
                    precondition(now.shape == 2 && now.anchor == anchor && now.center == full.center)
                    if full.shape != 3 { checkIdentity(now,full) }
                    precondition(visible(lens,false,modern) == next, "era restore \(i) at \(zoom)")
                    modernViews += 1
                }
            }
        }
        precondition(wards.count == 2 && coasts.count == 2 && rivers.count == 2 && transitions > 0)
        print("world cities",map.meta.cities.count,"historical views",views,
              "modern and back",modernViews,"quay transitions",transitions)
    }

    enum Frontage: CaseIterable { case sea, lake, river }

    /// Two seats share a culture and stand 8.7 units apart. Their nearest dry
    /// shore is 3.375 units north. Opening the central cell to the northern edge
    /// turns an enclosed lake into sea without moving either town or shore.
    static func pairMap(_ source: WorldMeta, _ kind: Frontage) throws -> WorldMap {
        var meta = source
        meta.economy = nil
        meta.nations = [.init(id: "n",name: "N",color: "#456345",line: "#345345",capital: -1,
                              culture: "dutch",polity: "",religion: "")]
        meta.cities = [Float(25.65),34.35].enumerated().map { i,x in
            .init(id: "town-\(i)",name: "Town",x: x,y: 43.375,province: i)
        }
        meta.provinces = meta.cities.map {
            .init(id: "p\($0.province)",name: "P",x: $0.x,y: $0.y,nation: 0,terrain: "plain")
        }
        var data = Data()
        func word(_ u: UInt32) { withUnsafeBytes(of: u.littleEndian) { data.append(contentsOf: $0) } }
        func point(_ p: Point) { word(p.x.bitPattern); word(p.y.bitPattern) }
        func pad() { while !data.count.isMultiple(of: 4) { data.append(0) } }
        let centers = (0..<9).map { Point(Float(10+($0%3)*20),Float(10+($0/3)*20)) }
        let wet = kind == .sea ? [1,4] : (kind == .lake ? [4] : [])
        word(0x574A_474C); word(2); point(Point(60,60)); word(9); word(36); word(4)
        for i in 0...9 { word(UInt32(i*4)) }
        for center in centers {
            for v in [Point(-10,-10),Point(10,-10),Point(10,10),Point(-10,10)] { point(center+v) }
        }
        for i in 0..<9 { data.append(wet.contains(i) ? 8 : 44); data.append(0) }
        data.append(Data(count: 9)); pad()
        for i in 0..<9 { word(wet.contains(i) ? UInt32.max : 0) }
        data.append(Data(count: 27)); pad()
        for n in [1,3,5,7] {
            let delta = (centers[n]-centers[4])/2
            let mid = centers[4]+delta, t = Point(delta.y,-delta.x)
            word(4); word(UInt32(n)); point(mid-t); point(mid+t)
        }
        centers.forEach(point)
        word(0); word(0); word(0); word(0)
        var map = try WorldMap(binary: data,meta: meta)
        if kind == .river {
            map.rivers = [20,38,40,38,20,40, 40,38,40,40,20,40]
        }
        return map
    }

    static func pair(_ map: WorldMap, _ kind: Frontage) {
        let layout = SettlementLayout(map)
        let middle = Point(30,43.375)
        var checks = 0, transitions = 0, projectedOverlap = 0
        for modern in [false,true] {
            func visible(_ lens: MapCamera, _ previous: [Item]) -> [Item] {
                layout.visible(camera: lens, viewport: viewport, modern: modern, capitals: [:], previous: previous)
            }
            let full = visible(camera(middle,34,0),[])
            precondition(full.count == 2 && full[0].alternateWard != full[1].alternateWard)
            if kind != .lake { precondition(full[0].alternateQuay != full[1].alternateQuay, "quays \(kind): \(full)") }
            for item in full {
                precondition(item.bank?.lake == (kind == .lake) && item.bank?.sea == (kind != .river))
                precondition(item.medium && item.detailed && item.shape == (modern ? 2 : 14))
                precondition(item.quarterTurn == Point(-1,0))
            }
            for k in 0..<8 {
                var previous = [Item]()
                for zoom in zooms {
                    let lens = camera(middle,zoom,k)
                    let next = visible(lens,previous)
                    precondition(next.count == 2, "pair \(kind) zoom \(zoom) heading \(k)")
                    for i in 0..<2 {
                        let item = next[i]
                        checkIdentity(item,full[i])
                        precondition(item.shape == full[i].shape)
                        if zoom == 9 { precondition(item.bank == nil && !item.detailed) }
                        if zoom >= 13 { precondition(item.bank == full[i].bank) }
                        if !previous.isEmpty && (previous[i].bank == nil) != (item.bank == nil) { transitions += 1 }
                    }
                    let dx = next[1].center.x-next[0].center.x
                    precondition(next[0].half.x+next[1].half.x < dx)
                    if let bank = next[0].bank {
                        let screen = lens.screenDelta(Double(dx),0)
                        let reach = Double(bank.distance+1.3*next[0].factor)*lens.scale
                        if hypot(screen.x,screen.y) < 2*reach { projectedOverlap += 1 }
                    }
                    previous = next
                    checks += 1
                }
            }
        }
        precondition(transitions == 64 && projectedOverlap > 0)
        print("pair",kind,"views",checks,"projected overlaps",projectedOverlap,"quay transitions",transitions)
    }

    static func main() throws {
        precondition(CommandLine.arguments.count == 2)
        let path = URL(fileURLWithPath: CommandLine.arguments[1],isDirectory: true)
        let map = try WorldMap.load(directory: path)
        world(map)
        for kind in Frontage.allCases { try pair(pairMap(map.meta,kind),kind) }
    }
}
