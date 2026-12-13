import Foundation
import LieguojiCore

/// Standalone native client. Link Core and Render/{RiverBankIndex,RiverCrossings,
/// SettlementGrade,SettlementLayout,SettlementRoads,SettlementMarch}.swift.
/// With no arguments this checks the street paths and transitions. To replay the
/// frozen 412 Sui/Tang scene, pass Resources and a directory of capital-<day>.lgj
/// snapshots (seed S02-414-sui-tang-618, 20K, historical route, days listed below).
@main enum SettlementMarchProbe {
    typealias Point = SIMD2<Float>
    typealias Site = SettlementLayout.Instance
    typealias Walk = SettlementMarch
    typealias Street = SettlementMarch.Street

    static func near(_ p: Point, _ q: Point, tolerance: Float = 0.0002) -> Bool {
        hypot(p.x-q.x,p.y-q.y) <= tolerance
    }

    static func checkStreets() {
        let directions: [(CityGate, Point)] = [
            (.north, Point(0,-1)), (.east, Point(1,0)), (.south, Point(0,1)), (.west, Point(-1,0))
        ]
        for (palace, medium) in [(false,false),(false,true),(true,false)] {
            let site = Site(city: 41, province: 17, anchor: Point(64,20), center: Point(64.4,20.2),
                            factor: 0.74, shape: palace ? 3 : 4, detailed: true, medium: medium)
            for (gate,axis) in directions {
                let street = Street(gate: gate, palace: palace, medium: medium)
                if !palace { precondition(street.apron == axis * (medium ? 4.16 : 2.96)) }
                let apron = site.center + street.apron*site.factor
                let post = site.center + street.post*site.factor
                precondition(near(street.local(0),street.apron) && near(street.local(1),street.post))
                precondition(street.apron.x*axis.x + street.apron.y*axis.y > 2.9)
                var last = street.apron
                for i in 1...256 {
                    let p = street.local(Float(i)/256)
                    precondition(near(last,p,tolerance: street.length/256+0.0001))
                    if palace && gate == .north {
                        // The central hall occupies the middle of the northern court.
                        precondition(p.y <= -3.249 || p.x >= 2.149 || p.y >= 0.409)
                    }
                    last = p
                }
                func frame(_ prior: Walk?, _ travel: String, _ raw: Point,
                           port: CityGate? = gate, province: Int? = 17, visible: Bool = true,
                           nation: Int = 6, reduced: Bool = false, waypoints: [Point] = [],
                           fighting: Bool = false) -> Walk? {
                    Walk.project(previous: prior, sites: visible ? [17:site] : [:], nation: nation,
                                 province: province, gate: port, travel: travel, raw: raw, waypoints: waypoints,
                                 closingTail: false, now: 1, playing: true, reduced: reduced, fighting: fighting)
                }
                let far = apron + axis*2.2
                let approach = frame(nil,"moving",far)!
                precondition(near(approach.position,far))
                let outside = frame(approach,"moving",site.center)!
                precondition(near(outside.position,apron) && outside.progress == 0 && !outside.pending)
                let lateral = site.center + Point(-axis.y,axis.x) * 6
                precondition(near(frame(nil,"moving",lateral)!.position,lateral))
                for i in 0..<4 {
                    let lens = MapCamera(centerX: 0,centerY: 0,scale: 34)
                        .oriented(heading: Double(i) * .pi/2, pitch: 0.46)
                    let expected = lens.screenDelta(Double(axis.x),Double(axis.y))
                    let v = outside.trailingDirection(site: site,camera: lens)
                    precondition(near(v, Point(Float(expected.x),Float(expected.y))/Float(hypot(expected.x,expected.y))))
                }
                precondition(frame(outside,"moving",site.anchor,port: nil) == nil)
                precondition(frame(outside,"arrived",site.anchor,province: 18) == nil)
                precondition(frame(nil,"arrived",site.anchor,port: nil) == nil)
                precondition(frame(nil,"moving",site.center+axis*10) == nil)
                let settled = frame(outside,"arrived",site.anchor,reduced: true)!
                precondition(settled.progress == 1 && near(settled.position,post))
                precondition(frame(settled,"arrived",site.anchor,visible: false) == nil)
                precondition(frame(settled,"arrived",site.anchor,port: nil) == nil)
                precondition(frame(settled,"blocked",site.anchor) == nil)
                precondition(frame(settled,"halted",site.anchor) == nil)
                precondition(frame(settled,"moving",site.anchor,port: nil,nation: 7) == nil)
                // Exiting must use the next route, even when it differs from the entrance.
                let opposite = frame(nil,"arrived",site.anchor,port: gate == .east ? .west : .east)!
                let waypoints = [site.anchor,site.anchor+axis*3]
                let exit = frame(opposite,"moving",site.anchor,port: nil,waypoints: waypoints)!
                precondition(exit.exiting && exit.gate == gate && near(exit.position,post))
                let partial = frame(exit,"moving",site.anchor+axis*site.factor,port: nil)!
                precondition(partial.progress > 0 && partial.progress < exit.progress)
                let stop = site.anchor + axis*site.factor
                let held = frame(partial,"moving",stop,port: nil,fighting: true)!
                precondition(held.exiting && held.position == partial.position && !held.pending)
                precondition(frame(held,"moving",stop,port: nil)!.position == held.position)
                precondition(frame(held,"moving",stop,port: nil,nation: 7,fighting: true) == nil)
                precondition(frame(held,"moving",stop,port: nil,visible: false,fighting: true) == nil)
                precondition(frame(held,"halted",stop,port: nil,fighting: true) == nil)
                precondition(frame(held,"arrived",stop,port: nil,fighting: true) == nil)
                precondition(frame(settled,"arrived",site.anchor,fighting: true)!.position == settled.position)
                precondition(frame(partial,"moving",site.anchor+axis*7,port: nil) == nil)
            }
        }
        print("Twelve entrance and departure paths, 3072 street samples and cancellation checks passed")
    }

    static func checkArchive(resources: URL, fixtures: URL) throws {
        func read(_ path: String) throws -> Data { try Data(contentsOf: resources.appendingPathComponent(path)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"),
                                      nobleCultures: read("Catalog/noble-cultures.json"),
                                      cultures: read("World/cultures.json"))
        func force(_ state: GameState) -> GameState.Army {
            let rows = state.armies.filter { $0.id == "force-4" }
            precondition(rows.count == 1 && rows[0].nation == 0)
            return rows[0]
        }
        let vp = (width: 390.0, height: 844.0)
        var sites: [Int: Site] = [:]
        var samples: [Int: GameState.Army] = [:]
        var lastState: GameState?
        for day in [31,34,35,36,105,106] {
            let bytes = try Data(contentsOf: fixtures.appendingPathComponent("capital-\(day).lgj"))
            let engine = try NativeEngine(world: bytes, requirePlayableMap: true)
            engine.enableAppRules()
            let state = engine.gameState(includeLabels: false)
            let a = force(state)
            precondition(state.day == day && a.troops == (day <= 36 ? 1700 : 1636))
            precondition(a.travel == (day == 36 || day == 105 ? "arrived" : "moving"))
            precondition(a.cityGate == (day == 31 || day == 106 ? nil : .north))
            precondition(a.province == 85 && state.owners[85] == a.nation)
            if day == 106 { precondition(a.destination == 137) }
            let slim = force(engine.gameState(includeLabels: false,slim: true))
            precondition(slim.cityGate == a.cityGate && slim.troops == a.troops)
            let wire = force(BinaryStateWire.decode(BinaryStateWire.encode(state))!)
            precondition(wire.cityGate == a.cityGate && wire.travel == a.travel && wire.troops == a.troops)
            precondition(wire.province == a.province && wire.destination == a.destination)
            precondition(near(Point(wire.x,wire.y),Point(a.x,a.y),tolerance: 0.045))
            if let lastState {
                let delta = BinaryStateWire.encodeLGB4Delta(previous: lastState,current: state)!
                let restored = force(BinaryStateWire.decodeLGB4Delta(base: lastState,delta: delta)!)
                precondition(restored.cityGate == a.cityGate && restored.travel == a.travel && restored.troops == a.troops)
            }
            lastState = state
            samples[day] = a
            if day == 34 {
                let map = engine.directMap!, layout = SettlementLayout(map)
                let city = map.meta.cities[85]
                precondition(city.id == "c-85" && city.name == "长安" && layout.firstCity[85] == 85)
                var capitals: [Int: Bool] = [:]
                for n in map.meta.nations where map.meta.cities.indices.contains(n.capital) {
                    capitals[n.capital] = n.culture == "chinese"
                }
                func visible(_ scale: Double, _ heading: Double, previous: [Site]) -> [Site] {
                    let top = MapCamera(centerX: Double(city.x),centerY: Double(city.y),scale: scale)
                    let camera = top.oriented(heading: heading,pitch: MapCamera.tabletopPitch(at: scale))
                    return layout.visible(camera: camera, viewport: vp, modern: false,
                                          capitals: capitals, previous: previous)
                }
                let results = visible(34,0,previous: [])
                for site in results where layout.firstCity[site.province] == site.city {
                    sites[site.province] = site
                }
                let palace = sites[85]!
                precondition(palace.city == 85 && palace.shape == 3 && palace.anchor == Point(city.x,city.y))
                for turn in 0..<4 {
                    let h = Double(turn)*Double.pi/2
                    let overview = visible(8,h,previous: results)
                    precondition(overview.isEmpty)
                    let restored = visible(34,h,previous: overview)
                    precondition(restored.first(where: { $0.city == 85 }) == palace)
                }
                print("Chang'an anchor",palace.anchor,"display",palace.center,"scale",palace.factor)
            }
            print(day,a.id,a.troops,a.travel,"gate",a.cityGate?.rawValue ?? 0,"at",a.x,a.y)
        }
        let site = sites[85]!
        let street = Street(gate: .north,palace: true)
        let post = site.center + street.post*site.factor
        let apron = site.center + street.apron*site.factor
        var now: Double = 0
        func show(_ day: Int, _ prior: Walk?, playing: Bool = true, tail: Bool = false, fighting: Bool = false) -> Walk? {
            let a = samples[day]!
            let coordinates = a.pathPoints ?? []
            let points = stride(from: 0,to: coordinates.count-1,by: 2).map { Point(coordinates[$0],coordinates[$0+1]) }
            now += 1.0/60
            return Walk.project(previous: prior, sites: sites, nation: a.nation,
                                province: a.travel == "moving" ? a.destination : a.province,
                                gate: a.cityGate, travel: a.travel, raw: Point(a.x,a.y), waypoints: points,
                                closingTail: tail, now: now, playing: playing, reduced: false, fighting: fighting)
        }
        precondition(show(31,nil) == nil, "Travel inside the province is not enough")
        let approaching = show(34,nil)!
        let gate = show(35,approaching)!
        precondition(approaching.progress == 0 && gate.progress == 0 && near(gate.position,apron))
        var walk = show(36,gate,tail: true)!
        precondition(walk.pending && near(walk.position,apron))
        for _ in 0..<8 { walk = show(36,walk)! }
        let frozen = walk
        precondition(frozen.pending && frozen.progress > 0 && frozen.progress < 1)
        for _ in 0..<60 { walk = show(36,walk,fighting: true)! }
        precondition(!walk.pending && walk.progress == frozen.progress && walk.position == frozen.position)
        let freshTail = show(36,nil,tail: true,fighting: true)!
        precondition(!freshTail.pending && freshTail.progress == 0 && near(freshTail.position,apron))
        for _ in 0..<60 { walk = show(36,walk,playing: false)! }
        precondition(walk.progress == frozen.progress && walk.position == frozen.position)
        for _ in 0..<60 {
            let next = show(36,walk)!
            precondition(next.progress >= walk.progress && next.city == 85 && next.gate == .north)
            precondition(near(next.position,walk.position,tolerance: site.factor*13/60+0.0002))
            walk = next
        }
        precondition(walk.progress == 1 && !walk.pending && near(walk.position,post))
        let reloaded = show(36,nil,playing: false)!
        precondition(!reloaded.pending && reloaded.position == walk.position)
        let home = show(105,reloaded)!
        precondition(home.position == walk.position && home.progress == 1)
        let exit = show(106,home)!
        precondition(exit.exiting && exit.gate == .north && near(exit.position,post))
        print("Six 412 saves, full/slim projections, LGB3, five LGB4 deltas, four camera headings, pause, contact, release, restore and departure passed")
    }

    static func main() throws {
        checkStreets()
        let paths = CommandLine.arguments.dropFirst()
        guard !paths.isEmpty else { return }
        precondition(paths.count == 2, "Expected Resources and a directory of frozen Sui/Tang snapshots")
        try checkArchive(resources: URL(fileURLWithPath: paths.first!,isDirectory: true),
                         fixtures: URL(fileURLWithPath: paths.last!,isDirectory: true))
    }
}
