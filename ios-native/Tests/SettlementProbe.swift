import Foundation
import LieguojiCore

/// Standalone client of the production Core. Pass the bundled Resources/World directory.
/// Compile with Render/{RiverBankIndex,RiverCrossings,SettlementGrade,SettlementLayout,
/// SettlementRoads,SettlementMarch}.swift. No SwiftUI, simulator or Metal required.
@main enum SettlementProbe {
    typealias Point = SIMD2<Float>
    typealias Item = SettlementLayout.Instance
    static let vp = (width: 390.0, height: 844.0)

    @discardableResult
    static func verifyBank(_ item: Item, map: WorldMap, picker: CellPicker, river: RiverBankIndex) -> Int {
        guard let bank = item.bank else { return 0 }
        let n = bank.outward, t = Point(n.y, -n.x)
        let delta = bank.point - item.center
        precondition(abs(hypot(n.x, n.y) - 1) < 0.001 && abs(hypot(delta.x,delta.y)-bank.distance) < 0.001)
        let quay = item.factor * bank.quayScale
        precondition(quay > 0 && quay <= item.factor && (!bank.sea || quay == item.factor))
        if item.shape != 3 {
            let turn = item.quarterTurn
            let facing = Point(-turn.y, turn.x)
            precondition(facing.x*n.x + facing.y*n.y >= 0.707)
        }
        func dry(_ p: Point) -> Bool {
            guard let cell = picker.cell(atX: p.x, y: p.y) else { preconditionFailure("Bank outside map") }
            return map.isLand(cell) && river.nearest(to: p, within: 0) == nil
        }
        for x: Float in [-1, -0.5, 0, 0.5, 1] {
            let dock = bank.point + (t * x - n * 0.2) * quay
            precondition(dry(dock) && item.contains(dock), "Quay \(item.city) at \(dock)")
        }
        let outer = bank.point + n * 0.04
        precondition(dry(bank.point - n * 0.04))
        if bank.sea {
            let tip = bank.point + n * (1.05 * item.factor)
            for p in [outer, tip] {
                guard let c = picker.cell(atX: p.x, y: p.y) else { preconditionFailure("Pier outside map") }
                precondition(!map.isLand(c) && item.contains(p), "Pier \(item.city) at \(p)")
            }
        } else {
            precondition(river.nearest(to: outer, within: 0) == outer, "River \(item.city) at \(outer)")
            precondition(!item.contains(bank.point + n * item.factor))
        }
        let lane = item.quayLane(to: bank)
        precondition(item.contains(lane.start) && item.contains(lane.end))
        let arrival = bank.point - lane.end
        precondition(abs(arrival.x * t.x + arrival.y * t.y) < 0.001)
        precondition(abs(arrival.x * n.x + arrival.y * n.y - 1.18*quay) < 0.001)
        var tested = 0
        let walk = item.quayWalk(to: bank)
        precondition(walk.start == lane.start && walk.end == lane.end)
        let path = [walk.start,walk.near,walk.mid,walk.far,walk.end]
        precondition(path.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        let straight = [(lane.start,lane.bend),(lane.bend,lane.end)]
        for (a, b) in straight + Array(zip(path,path.dropFirst())) where a != b {
            for step in 0...32 {
                let p = a + (b - a) * (Float(step) / 32)
                precondition(dry(p), "Submerged street \(item.city) near \(p)")
                tested += 1
            }
        }
        precondition(tested > 0)
        return tested
    }

    /// By 13× the model has reached its physical size. Screen-space culling and detail
    /// may change further in, but the street, origin, berth and town class must not.
    static func verifyZooms(_ baseline: Item, layout: SettlementLayout, capitals: [Int: Bool]) -> (Int, Int) {
        let anchor = baseline.anchor
        var counts = [0,0]
        for (slot, zoom) in [13.0, 34.0].enumerated() {
            let lens = MapCamera(centerX: Double(anchor.x), centerY: Double(anchor.y), scale: zoom)
            for k in 0..<8 {
                let camera = lens.oriented(heading: Double(k) * .pi / 4, pitch: MapCamera.tabletopPitch(at: zoom))
                let items = layout.visible(camera: camera, viewport: vp, modern: false, capitals: capitals, previous: [])
                let threshold: Float = baseline.shape == 3 ? 0.82 : 1.9
                guard let item = items.first(where: { $0.city == baseline.city }) else {
                    precondition(zoom == 13 && baseline.factor * 13 < threshold,
                                 "Missing city \(baseline.city) at \(zoom)× heading \(k)")
                    continue
                }
                precondition(item.shape == baseline.shape && item.medium == baseline.medium)
                precondition(item.anchor == anchor && item.center == baseline.center && item.province == baseline.province)
                precondition(item.factor == baseline.factor && item.variation == baseline.variation)
                precondition(item.bank == baseline.bank && item.quarterTurn == baseline.quarterTurn)
                precondition(zoom == 13 ? !item.detailed : (!baseline.detailed || item.detailed))
                counts[slot] += 1
            }
        }
        return (counts[0], counts[1])
    }

    static func main() throws {
        precondition(CommandLine.arguments.count == 2)
        let path = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let map = try WorldMap.load(directory: path)
        let picker = CellPicker(map: map)
        let layout = SettlementLayout(map, picker: picker)
        let rebuilt = SettlementLayout(map)
        let river = RiverBankIndex(map.rivers)
        // In the late view every province has changed hands before the first zoom.
        // Choose an owner from a different art family, retaining the same geography.
        let opening = SettlementLayout.openingStyles(map)
        var conquered = map
        for i in conquered.meta.provinces.indices {
            guard let owner = map.meta.nations.firstIndex(where: {
                SettlementLayout.style(for: $0.culture) != opening[i]
            }) else { preconditionFailure("Need two distinct opening cultures") }
            conquered.meta.provinces[i].nation = owner
        }
        let changed = SettlementLayout.openingStyles(conquered)
        precondition(zip(opening, changed).allSatisfy { $0 != $1 })
        let late = SettlementLayout(conquered, picker: picker, openingStyles: opening)
        var capitals: [Int: Bool] = [:]
        for n in map.meta.nations where map.meta.cities.indices.contains(n.capital) {
            capitals[n.capital] = n.culture == "chinese"
        }
        let sites = layout.tourSites(excluding: Set(capitals.keys))
        var matches = 0, adjusted = 0, samples = 0, views = 0
        var coasts = [Int](), rivers = [Int](), styles = Set<Int>()
        var medium = Set<Int>(), towns = Set<Int>(), palaces = Set<Int>()
        var views13 = 0, views34 = 0, laneSamples = 0, lateChecks = 0
        for (i, city) in map.meta.cities.enumerated() {
            var previous: [SettlementLayout.Instance] = []
            var first: Item?
            let base = MapCamera(centerX: Double(city.x), centerY: Double(city.y), scale: 23)
            for k in 0..<8 {
                let camera = base.oriented(heading: Double(k) * .pi / 4, pitch: MapCamera.tabletopPitch(at: 23))
                let items = layout.visible(camera: camera, viewport: vp, modern: false, capitals: capitals, previous: previous)
                precondition(items == layout.visible(camera: camera, viewport: vp, modern: false, capitals: capitals, previous: items))
                precondition(items == rebuilt.visible(camera: camera, viewport: vp, modern: false, capitals: capitals, previous: previous))
                precondition(items == late.visible(camera: camera, viewport: vp, modern: false, capitals: capitals, previous: previous))
                lateChecks += 1
                previous = items
                guard let item = items.first(where: { $0.city == i }) else { preconditionFailure("Missing city \(i) at heading \(k)") }
                views += 1
                if let first { precondition(item == first) } else { first = item }
                precondition(item.province == city.province && item.anchor == SIMD2(city.x, city.y))
                let pixel = camera.toScreen(x: Double(item.center.x), y: Double(item.center.y), viewport: vp)
                let ground = camera.toWorld(x: pixel.x, y: pixel.y, viewport: vp)
                precondition(item.contains(SIMD2(Float(ground.x), Float(ground.y))))
                if i == sites.town || i == sites.shore {
                    precondition(item.shape != 3 && capitals[i] == nil)
                    precondition((item.center != item.anchor) == (i == sites.shore))
                }
                if i == sites.town { precondition(!item.medium && item.bank == nil) }
                if i == sites.medium { precondition(item.medium && item.bank == nil && item.center == item.anchor && capitals[i] == nil) }
                if i == sites.shore { precondition(item.bank?.sea == true) }
                if i == sites.river { precondition(item.bank?.sea == false && capitals[i] == nil) }
                guard k == 0 else { continue }
                matches += 1
                styles.insert(item.shape)
                if item.shape == 3 {
                    precondition(!item.medium)
                    palaces.insert(i)
                } else if item.medium {
                    medium.insert(i)
                } else {
                    towns.insert(i)
                }
                let counts = verifyZooms(item, layout: layout, capitals: capitals)
                views13 += counts.0
                views34 += counts.1
                laneSamples += verifyBank(item, map: map, picker: picker, river: river)
                if let bank = item.bank {
                    if bank.sea { coasts.append(i) } else { rivers.append(i) }
                }
                if item.anchor != item.center { adjusted += 1 }
                for x: Float in [-1,0,1] {
                    for y: Float in [-1,0,1] {
                        let p = item.center + SIMD2(x,y)*item.half
                        guard let cell = picker.cell(atX: p.x, y: p.y) else { preconditionFailure("Outside map") }
                        precondition(map.isLand(cell))
                        precondition(river.nearest(to: p, within: 0) == nil, "Submerged base \(i)")
                        samples += 1
                    }
                }
            }
        }
        precondition(matches == map.meta.cities.count && adjusted > 0 && sites.town != nil && sites.shore != nil)
        precondition(matches == 80 && views == 640 && samples == 720)
        precondition(lateChecks == views && laneSamples >= 33 * (coasts.count + rivers.count))
        precondition(!coasts.isEmpty && !rivers.isEmpty && sites.river != nil && styles.count >= 4)
        precondition(views13 >= 79 * 8 && views34 == 80 * 8)
        precondition(palaces.count == 2 && !medium.isEmpty && !towns.isEmpty && sites.medium != nil)
        precondition(medium.count + towns.count + palaces.count == matches)
        for group in [medium, towns] {
            precondition(!group.isDisjoint(with: coasts) && !group.isDisjoint(with: rivers))
        }
        // ShotTour presents all four at 34×, with the high-detail kit selected.
        for index in [sites.town!, sites.shore!, sites.river!, sites.medium!] {
            let city = map.meta.cities[index]
            let camera = MapCamera(centerX: Double(city.x), centerY: Double(city.y), scale: 34)
                .oriented(heading: 0, pitch: MapCamera.tabletopPitch(at: 34))
            let items = layout.visible(camera: camera, viewport: vp, modern: false, capitals: capitals, previous: [])
            guard let item = items.first(where: { $0.city == index }) else { preconditionFailure("Missing tour site") }
            precondition(item.detailed && item.shape != 3 && item.anchor == Point(city.x,city.y))
            if index == sites.town || index == sites.medium {
                precondition(item.medium == (index == sites.medium) && item.bank == nil)
            } else {
                precondition(item.bank?.sea == (index == sites.shore))
            }
        }
        print("Cities", matches, "adjusted", adjusted, "dry points", samples,
              "tour sites (town, coast, river, medium)", sites.town!, sites.shore!, sites.river!, sites.medium!)
        print("Stable views", views, "coast", coasts, "river", rivers, "styles", styles.sorted())
        print("Model views at 13x, 23x, 34x", views13, views, views34, "palaces", palaces.sorted())
        print("Dry quay lane samples", laneSamples, "across", coasts.count + rivers.count,
              "landings, stable late views after ownership changes", lateChecks)
        print("Medium", medium.count, "coast", coasts.filter(medium.contains), "river", rivers.filter(medium.contains))
        print("Small", towns.count, "coast", coasts.filter(towns.contains), "river", rivers.filter(towns.contains))
        try syntheticCases(map.meta)
    }

    /// A square island surrounded by eight sea cells. Switch the neighboring elevations
    /// to dry land to test the same four streets against a river or no water at all.
    private static func island(_ meta: WorldMeta) throws -> WorldMap {
        var data = Data()
        func word(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        func point(_ p: Point) { word(p.x.bitPattern); word(p.y.bitPattern) }
        func align() { while !data.count.isMultiple(of: 4) { data.append(0) } }
        let directions = [Point(1,0), Point(0,1), Point(-1,0), Point(0,-1)]
        let centers = (0..<9).map { Point(Float(10 + ($0 % 3) * 20), Float(10 + ($0 / 3) * 20)) }
        word(0x574A_474C); word(2); point(Point(60,60)); word(9); word(36); word(4)
        for i in 0...9 { word(UInt32(i * 4)) }
        for p in centers {
            for offset in [Point(-10,-10), Point(10,-10), Point(10,10), Point(-10,10)] { point(p + offset) }
        }
        for i in 0..<9 { data.append(i == 4 ? 44 : 8); data.append(0) }
        data.append(Data(count: 9)); align()
        for i in 0..<9 { word(i == 4 ? 0 : UInt32.max) }
        data.append(Data(count: 27)); align()
        for (n, neighbor) in zip(directions, [5,7,3,1]) {
            let edge = centers[4] + n * 10, t = Point(n.y, -n.x) * 10
            word(4); word(UInt32(neighbor)); point(edge - t); point(edge + t)
        }
        centers.forEach(point)
        word(0); word(0); word(0); word(0) // Sea texture dimensions, fallback shore lines, river vertices.
        return try WorldMap(binary: data, meta: meta)
    }

    private static func syntheticCases(_ meta: WorldMeta) throws {
        let island = try island(meta)
        let picker = CellPicker(map: island)
        let center = Point(30, 30)
        var land = island
        land.elevation = [Int16](repeating: 44, count: 9)
        func town(_ ground: WorldMap, _ p: Point, culture: String = "japanese") -> WorldMap {
            var m = ground
            m.meta.cities = [.init(id: "town", name: "Town", x: p.x, y: p.y, province: 0)]
            m.meta.provinces = [.init(id: "p", name: "P", x: p.x, y: p.y, nation: 0, terrain: "plain")]
            m.meta.nations = [.init(id: "n", name: "N", color: "#aaee66", line: "#123456",
                                    capital: -1, culture: culture, polity: "", religion: "")]
            return m
        }
        func visible(_ m: WorldMap, modern: Bool = false, zoom: Double = 23, previous: [Item] = []) -> [Item] {
            let camera = MapCamera(centerX: 30, centerY: 30, scale: zoom)
                .oriented(heading: 0, pitch: MapCamera.tabletopPitch(at: zoom))
            return SettlementLayout(m, picker: picker).visible(camera: camera, viewport: vp, modern: modern,
                                                               capitals: [:], previous: previous)
        }
        let groups: [([String], Int)] = [
            (["chinese"], 0), (["japanese"], 4), (["arab","persian","egyptian"], 5),
            (["roman","greek"], 6), (["norse","slavic"], 7), (["mongol","turkic"], 8), (["indian"], 9),
            (["inca"], 10), (["aztec"], 11),
            (["tibetan"], 12), (["vietnamese"], 13), (["dutch"], 14), (["korean"], 15),
            (["english","german","french","spanish","italian","hungarian","polish","portuguese","unknown"], 1)
        ]
        var cases = 0
        for (cultures, expected) in groups {
            for culture in cultures {
                let m = town(land, center, culture: culture)
                let historical = visible(m), modern = visible(m, modern: true, previous: historical)
                precondition(historical.count == 1 && historical[0].shape == expected && historical[0].bank == nil)
                precondition(modern.count == 1 && modern[0].shape == 2 && modern[0].center == center)
                precondition(visible(m, previous: modern) == historical)
                cases += 1
            }
        }
        for n in [Point(1,0), Point(0,1), Point(-1,0), Point(0,-1)] {
            let q = center + n * 10, t = Point(n.y, -n.x) * 10
            let anchor = q - n * 1.5
            var stream = town(land, anchor)
            let a = q - t, b = a + n * 2, c = q + t, d = c + n * 2
            stream.rivers = [a,b,c,b,d,c].flatMap { [$0.x, $0.y] }
            for (m, sea) in [(town(island, anchor), true), (stream, false)] {
                let items = visible(m)
                guard items.count == 1, let item = items.first, let bank = item.bank else {
                    preconditionFailure("Missing waterfront \(n), sea \(sea)")
                }
                precondition(item.anchor == anchor && item.center != anchor && bank.sea == sea)
                precondition(bank.outward == n && bank.point == q)
                verifyBank(item, map: m, picker: picker, river: RiverBankIndex(m.rivers))
                precondition(visible(m, previous: items) == items)
            }
        }
        let inland = town(land, center)
        let high = visible(inland, zoom: 18)
        let mid = visible(inland, zoom: 17, previous: high)
        let low = visible(inland, zoom: 16.4, previous: mid)
        let back = visible(inland, zoom: 17, previous: low)
        precondition([high,mid,low,back].map { $0.first?.detailed } == [true,true,false,false])
        precondition(visible(inland, zoom: 8).isEmpty)
        precondition(visible(town(island, Point(10,30))).isEmpty)
        precondition(visible(town(island, Point(20.003,30))).isEmpty)

        // City 0 is the first in world order, even though city 1 is further west and sorted first.
        var pair = town(land, Point(36,30))
        pair.meta.cities.append(.init(id: "west", name: "West", x: 24, y: 30, province: 0))
        let both = visible(pair)
        precondition(Set(both.map(\.city)) == [0,1] && SettlementLayout(pair).firstCity[0] == 0)
        precondition(both[0].variation != both[1].variation && visible(pair, previous: both) == both)

        var crossing = inland
        crossing.rivers = [29,20,31,20,29,40,31,20,31,40,29,40]
        let displaced = visible(crossing)
        guard let moved = displaced.first else { preconditionFailure("No dry bank for river crossing") }
        precondition(moved.anchor == center && moved.center != center && moved.bank?.sea == false)
        verifyBank(moved, map: crossing, picker: picker, river: RiverBankIndex(crossing.rivers))
        precondition(visible(inland, previous: displaced) == high)
        print("Historical / modern / restored", cases, "coasts 4, rivers 4, wet and narrow fallbacks 2,",
              "zoom hysteresis, shared province and river crossing OK")
    }
}
