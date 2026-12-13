import Foundation
import LieguojiCore

/// Standalone. Link LieguojiCore and Render/HarbourGangway.swift. Optional
/// arguments are Resources and the same 412 islands-2 snapshots as PassageManifestProbe.
@main enum HarbourGangwayProbe {
    typealias Point = SIMD2<Float>
    typealias Bridge = HarbourGangway

    static func distance(_ a: Point, _ b: Point) -> Float { hypot(a.x-b.x,a.y-b.y) }

    static func check(_ bridge: Bridge, on map: WorldMap, picker: CellPicker, province: Int) {
        let v = bridge.land-bridge.ship, length = distance(bridge.ship,bridge.land)
        let axis = v/length, normal = Point(-axis.y,axis.x)
        let wet = distance(bridge.ship,bridge.shore)
        precondition(length > wet && length-wet <= 0.091)
        for step in 0...256 {
            let d = length*Float(step)/256
            let p = bridge.ship + axis*d
            guard let cell = picker.cell(atX:p.x,y:p.y) else { preconditionFailure("off the map") }
            if abs(d-wet) > 0.001 { precondition(map.isLand(cell) == (d > wet)) }
            if map.isLand(cell) { precondition(Int(map.province[cell]) == province) }
        }
        var vertices = [Float](), repeated = [Float]()
        bridge.append(to: &vertices)
        bridge.append(to: &repeated)
        precondition(vertices == repeated && vertices.count.isMultiple(of: 18))
        precondition(vertices.count/18 <= 320 && !vertices.isEmpty)
        var colours = Set<SIMD3<Float>>()
        func local(_ index: Int) -> Point {
            let p = Point(vertices[index],vertices[index+1])-bridge.ship
            return Point(p.x*axis.x+p.y*axis.y,p.x*normal.x+p.y*normal.y)
        }
        for i in stride(from: 0, to: vertices.count, by: 6) {
            let p = local(i)
            precondition(p.x >= -0.001 && p.x <= length+0.001 && abs(p.y) <= 0.215)
            precondition(vertices[(i+2)...(i+5)].allSatisfy { (0...1).contains($0) })
            colours.insert(SIMD3(vertices[i+2],vertices[i+3],vertices[i+4]))
            if i.isMultiple(of: 18) {
                let u = local(i+6)-p, v = local(i+12)-p
                precondition(u.x*v.y-u.y*v.x > 0.00001)
            }
        }
        precondition(colours.count >= 12)
        print("shore",bridge.shore,"wet",wet,"total",length,"triangles",vertices.count/18)
    }

    /// Small vertical strips in the public WorldMap v2 format. Narrow strips
    /// catch regressions that an evenly spaced point sampler would miss.
    static func fixture(_ limits: [Float], _ province: [Int], gap: Float = 0) throws -> WorldMap {
        let count = province.count
        precondition(limits.count == count+1)
        let meta = WorldMeta(format:"test", version:2, seed:"pier", template:"custom", grid:"test",
                             provinces: (0...1).map {
                                 .init(id:"p-\($0)", name:"Shore", x:4, y:4, nation:0, terrain:"plain")
                             }, nations:[], cities:[], labels:[], events:[],
                             parchment:.init(x:0,y:0,width:12,height:10))
        var bytes = Data()
        func word(_ x: UInt32) { withUnsafeBytes(of:x.littleEndian) { bytes.append(contentsOf:$0) } }
        func point(_ x: Float, _ y: Float) { word(x.bitPattern); word(y.bitPattern) }
        func align() { while !bytes.count.isMultiple(of:4) { bytes.append(0) } }
        word(0x574A474C); word(2); point(12,10)
        word(UInt32(count)); word(UInt32(count*4)); word(0)
        for i in 0...count { word(UInt32(i*4)) }
        for i in 0..<count {
            let x = limits[i]+(i == 0 ? 0 : gap), right = limits[i+1]
            point(x,0); point(right,0); point(right,10); point(x,10)
        }
        for p in province { bytes.append(p < 0 ? 8 : 41); bytes.append(0) }
        bytes.append(Data(count:count)); align()
        for p in province { word(UInt32(bitPattern:Int32(p))) }
        bytes.append(Data(count:count*3)); align()
        for i in 0..<count { point((limits[i]+limits[i+1])/2,5) }
        word(0); word(0); word(0); word(0)
        return try WorldMap(binary:bytes,meta:meta)
    }

    static func synthetic() throws {
        let map = try fixture([0,1,2,3,4,5,12],[-1,-1,-1,0,0,0])
        let picker = CellPicker(map:map)
        let ship = Point(0.5,3.7), land = Point(5.1,5.6)
        func make(_ a: Point, _ b: Point, province: Int = 0) -> Bridge? {
            Bridge(ship:a,land:b,province:province,picker:picker,map:map)
        }
        let bridge = make(ship,land)!
        precondition(abs(bridge.shore.x-3) < 0.00001 && bridge == make(ship,land))
        check(bridge,on:map,picker:picker,province:0)
        precondition(make(ship,land,province:-1) == nil && make(ship,land,province:1) == nil)
        precondition(make(land,ship) == nil && make(ship,ship) == nil)
        precondition(make(Point(3.2,4),land) == nil && make(ship,Point(2,5)) == nil)
        precondition(make(ship,Point(7,5)) == nil && make(Point(2.98,4),Point(3.08,4)) == nil)
        precondition(make(Point(-1,4),land) == nil && make(ship,Point(.infinity,5)) == nil)
        precondition(make(Point(.nan,0),land) == nil && make(ship,Point(4,.nan)) == nil)

        let reversed = try fixture([0,4,12],[0,-1])
        let other = CellPicker(map:reversed)
        let reverse = Bridge(ship:Point(9.8,3),land:Point(3.65,3),province:0,picker:other,map:reversed)
        precondition(reverse == nil) // too long even with adjacent endpoints
        let longest = Bridge(ship:Point(9.875,3),land:Point(3.875,3),province:0,picker:other,map:reversed)!
        check(longest,on:reversed,picker:other,province:0)

        let a = Point(1,4), b = Point(4.2,4)
        for invalid in [
            try fixture([0,1.57,1.58,3,12],[-1,0,-1,0]),      // island
            try fixture([0,1.57,1.5701,3,12],[-1,0,-1,0]),    // narrower than the traversal step
            try fixture([0,2,2.93,2.95,12],[-1,0,-1,0]),      // thin channel
            try fixture([0,2,3,12],[-1,1,0]),                 // through a different province
            try fixture([0,2,12],[-1,0],gap:0.0001)           // disconnected cell boundaries
        ] {
            let grid = CellPicker(map:invalid)
            precondition(Bridge(ship:a,land:b,province:0,picker:grid,map:invalid) == nil)
        }
        print("Endpoint, province, disconnected mesh, island and narrow-channel checks passed")
    }

    static func archives(_ resources: URL, _ fixtures: URL) throws {
        func read(_ path: String) throws -> Data { try Data(contentsOf: resources.appendingPathComponent(path)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"),
                                      nobleCultures: read("Catalog/noble-cultures.json"),
                                      cultures: read("World/cultures.json"))
        var first: Bridge?
        for day in [481,482,625] {
            let data = try Data(contentsOf: fixtures.appendingPathComponent("ship-\(day).lgj"))
            let engine = try NativeEngine(world:data,requirePlayableMap:true)
            engine.enableAppRules()
            let map = engine.directMap!, picker = CellPicker(map:map)
            let state = engine.gameState(includeLabels:false)
            let a = state.armies.first { $0.id == "force-43" }!
            let f = state.fleets!.first { $0.id == "fleet-custom-0-6" }!
            let t = state.passages!.first { $0.id == "passage-9" }!
            precondition(state.day == day && t.loaded == false && t.fleetId == f.id)
            precondition(t.stage == (day == 625 ? "landing" : "boarding"))
            let ship = Point(f.x,f.y)
            let land = day == 625 ? Point(a.pathPoints![0],a.pathPoints![1]) : Point(a.x,a.y)
            let province = day == 625 ? 6 : 15
            let bridge = Bridge(ship:ship, land:land, province:province, picker:picker, map:map)!
            check(bridge, on:map, picker:picker, province:province)
            precondition(bridge.ship == ship)
            let edge = day == 625 ? Point(850.85583,340.49334) : Point(1020.81586,338.53594)
            precondition(distance(bridge.shore,edge) < 0.001)
            if day == 481 { first = bridge }
            if day == 482 {
                precondition(distance(first!.shore,bridge.shore) < 0.001)
                precondition(distance(first!.land,bridge.land) < 0.001)
            }
            precondition(Bridge(ship:ship,land:land,province:0,picker:picker,map:map) == nil)
        }
        print("islands-2 passage-9 boarding and landing checked")
    }

    static func main() throws {
        try synthetic()
        let args = CommandLine.arguments
        if args.count == 1 { return }
        precondition(args.count == 3, "Usage: HarbourGangwayProbe [Resources fixtures]")
        try archives(URL(fileURLWithPath:args[1]),URL(fileURLWithPath:args[2]))
    }
}
