import Foundation
@testable import LieguojiCore

@main enum HistoryCoast649Probe {
    static func write(_ s: String) { FileHandle.standardOutput.write(Data((s + "\n").utf8)) }
    static func fail(_ msg: String) -> NSError { NSError(domain: "HistoryCoast649Probe", code: 1, userInfo: [NSLocalizedDescriptionKey: msg]) }
    // Compile separately with a testable LieguojiCore. Compare the JSON and
    // byte maps from the same inputs, scenario list, tier and seed before/after.
    static func run(_ sc: HistoricalScenario, _ tier: MapResolutionTier, _ inputs: CreationMap.Inputs, _ atlas: URL, _ out: URL) throws {
        Session.releaseWorldGlobals()
        let t = Date()
        let pts = inputs.document.points.count
        guard let field = RegionalPlayfield.prepare(sc, document: inputs.document, atlas: atlas) else { throw fail("missing regional map") }
        var opt = NativeCreation.Options(seed: "real-\(sc.id)", template: "continents", count: sc.nations.count,
                                         cityCount: sc.provinceCount, relations: "historical")
        opt.historicalScenario = sc
        opt.realisticGeography = true
        opt.organicBorders = true
        opt.historicalRoute = "historical"
        opt.eventControl = "historical"
        opt.provinceGranularity = .ultraFine
        let built = try field.withMap {
            try NativeCreation.generate(opt, inputs: inputs, worldId: sc.id, runId: "regional",
                topologyProvider: EmptyScenarioTopologyProvider(), deferStaticsEncoding: true)
        }
        let sec = Date().timeIntervalSince(t)
        guard let map = built.directWorldMap, let bytes = built.rawMapBinary, let metadata = built.rawMapMeta else { throw fail("missing direct map or serialisation") }
        let m = try WorldMap(binary: bytes, meta: JSONDecoder().decode(WorldMeta.self, from: Data(metadata.json.utf8)))
        let roundTrip = m.elevation == map.elevation && m.province == map.province &&
            map.elevation.indices.allSatisfy { m.nation(ofCell: $0) == map.nation(ofCell: $0) }
        let regionMatches = m.meta.regionalMapRegion == sc.region && map.meta.regionalMapRegion == sc.region && field.projection.region == sc.region
        let picker = CellPicker(map: m)
        let screens: [(width: Double, height: Double)] = [(390,844), (844,390), (1024,1366)]
        let cams = screens.map { MapCamera.opening(for:m, viewport:$0) }
        var capitalRows = [[String:Any]](), problems = [String]()
        guard m.meta.nations.count == sc.nations.count else { throw fail("nation count changed") }
        guard let graph = built.travelGraph else { throw fail("missing travel") }
        var controls = [[String:Any]]()
        func area(_ name:String,_ lon:Double,_ lat:Double,_ expected:String) {
            guard let target=field.projection.point(lon:lon,lat:lat,width:Double(m.width),height:Double(m.height)),
                let i=picker.cell(atX:Float(target.x),y:Float(target.y)) else {problems.append("absent \(name)");return}
            let owner=m.nation(ofCell:i).map{sc.nations[$0].id} ?? (m.isLand(i) ? "unowned":"water")
            let layer=field.geography?.ownerMask[i] ?? -127
            let raw=sc.nations.indices.contains(Int(layer)) ? sc.nations[Int(layer)].id : (layer == -2 ? "unowned" : "water")
            controls.append(["name":name,"lon":lon,"lat":lat,"owner":owner,"source":raw,"expected":expected,"cell":i])
            if owner != expected || raw != expected { problems.append("\(name) \(owner), expected \(expected), raw=\(raw)") }
        }
        if sc.id == "europe_1944" {
            area("维斯岛",16.18698,43.05315,"yugoslav_part")
            area("萨拉热窝",18.41,43.86,"germany")
            area("贝尔格莱德",20.45,44.79,"germany")
            area("波德戈里察",19.26,42.44,"germany")
        }
        if sc.id == "modern_2025" {
            area("平壤",125.76,39.02,"unowned")
            area("首尔",126.98,37.57,"south_korea")
        }
        if sc.id == "ww2_asia_1941" || sc.id == "pacific_1941" {
            if let t=sc.nations.first(where:{$0.id=="japan"})?.anchors.first(where:{$0.provinceName=="台北"}) {
                area("台北",t.lon,t.lat,"japan")
            }
        }
        for (spec, n) in zip(sc.nations, m.meta.nations) {
            guard m.meta.cities.indices.contains(n.capital) else { problems.append("missing capital \(spec.id)"); continue }
            let c = m.meta.cities[n.capital]
            let ll = field.projection.coordinates(x:Double(c.x),y:Double(c.y),width:Double(m.width),height:Double(m.height))
            let rad = Double.pi / 180
            let shift = ll.map { p -> Double in
                let a = sin((p.lat-spec.capitalLat)*rad/2), b = sin((p.lon-spec.capitalLon)*rad/2)
                let h = a*a + cos(p.lat*rad)*cos(spec.capitalLat*rad)*b*b
                return 12742*asin(sqrt(max(0,min(1,h))))
            } ?? -1
            let pick = picker.cell(atX:c.x,y:c.y)
            let picked = pick.map { Int(m.province[$0]) == c.province } ?? false
            let owner = pick.flatMap { m.nation(ofCell:$0) }.map { sc.nations[$0].id } ?? ""
            let home = field.projection.point(lon:spec.capitalLon,lat:spec.capitalLat,width:Double(m.width),height:Double(m.height))
                .flatMap { picker.cell(atX:Float($0.x),y:Float($0.y)) }
            let origin = home.map { i in m.isLand(i) ? m.nation(ofCell:i).map {sc.nations[$0].id} ?? "unowned" : "water" } ?? "outside"
            var misses = [String]()
            for (v,cam) in zip(screens,cams) {
                let p = cam.toScreen(x:Double(c.x),y:Double(c.y),viewport:v)
                let w = cam.toWorld(x:p.x,y:p.y,viewport:v)
                let ok = picker.cell(atX:Float(w.x),y:Float(w.y)).map { Int(m.province[$0]) == c.province } ?? false
                if !(0..<v.width).contains(p.x) || !(0..<v.height).contains(p.y) || !ok { misses.append("\(Int(v.width))x\(Int(v.height))") }
            }
            if !picked || owner != spec.id || !misses.isEmpty || ll == nil { problems.append("capital \(spec.id) owner=\(owner) picked=\(picked) frames=\(misses)") }
            var route = false, dry = false
            if let node = graph.targetCell(province:c.province) {
                let end = graph.targets[c.province]
                dry = !graph.isLakePoint(end) && !graph.isSea(node) && Int(graph.provinces[node]) == c.province
                for k in graph.linkStart[node]..<graph.linkStart[node+1] {
                    let adjacent=graph.linkTo[k]
                    guard !graph.isSea(adjacent),let path=graph.path(from:adjacent,to:node,allowSea:false,canEnterProvince:{_ in true}),
                          path.nodes.count > 1, path.cost.isFinite,
                          graph.landRouteIsDry(path.nodes,origin:graph.centers[adjacent],destination:end) else {continue}
                    route=true;break
                }
            }
            if shift < 0 || shift > 50 || !dry || !route { problems.append("capital \(spec.id) dry=\(dry) km=\(shift)") }
            let drawn = ll.flatMap { field.coast.surface(lon:$0.lon, lat:$0.lat) }?.rawValue ?? "none"
            let source = field.coast.surface(lon:spec.capitalLon,lat:spec.capitalLat)?.rawValue ?? "none"
            if drawn != "land" {problems.append("coast \(spec.id) \(drawn)")}
            capitalRows.append(["vector":drawn,"source":source,"dry":dry,"route":route,"id":spec.id,"name":spec.capitalName,"actualName":c.name,"owner":owner,"origin":origin,
                "picked":picked,"misses":misses,"shiftKm":shift,"lon":spec.capitalLon,"lat":spec.capitalLat,"placedLon":ll?.lon ?? -999,
                "placedLat":ll?.lat ?? -999,"sameProvince":home.map { Int(m.province[$0]) == c.province } ?? false])
        }

        // Preserve individual failures in legacy, non-capital towns so that a
        // run cannot hide a regression by improving an unrelated province.
        var missedTowns = [Int](), unreachableTowns = [Int]()
        for city in m.meta.cities {
            if picker.cell(atX: city.x, y: city.y).map({ m.isLand($0) && Int(m.province[$0]) == city.province }) != true {
                missedTowns.append(city.province)
            }
            if graph.targetCell(province: city.province).map({ !graph.isSea($0) && Int(graph.provinces[$0]) == city.province }) != true {
                unreachableTowns.append(city.province)
            }
        }
        if sc.id == "hanwu_133bce", tier.rawValue == "60k" {
            // This singleton formerly prevented the entire 60k opening.
            // The grid ID is from this tier's document. The generated name
            // and internal province number may vary when districts are sorted.
            let site = 28457
            guard m.province.indices.contains(site), m.province[site] >= 0,
                  let city = m.meta.cities.first(where: { $0.province == Int(m.province[site]) }),
                  let node = graph.targetCell(province: city.province),
                  picker.cell(atX: city.x, y: city.y) == site,
                  let ll = field.projection.coordinates(x: Double(city.x), y: Double(city.y),
                                                         width: Double(m.width), height: Double(m.height)),
                  field.coast.surface(lon: ll.lon, lat: ll.lat) == .land else { throw fail("Han lake district") }
            let target = graph.targets[city.province]
            let reachable = (graph.linkStart[node]..<graph.linkStart[node + 1]).contains { edge in
                let next = graph.linkTo[edge]
                guard !graph.isSea(next), let path = graph.path(from: next, to: node, allowSea: false,
                                                              canEnterProvince: { _ in true }) else { return false }
                return path.cost.isFinite && path.nodes.count > 1 &&
                    graph.landRouteIsDry(path.nodes, origin: graph.centers[next], destination: target)
            }
            let game = try built.prebuiltEngine ?? NativeEngine(created: built)
            let loaded = try NativeEngine(world: game.save())
            if graph.isSea(node) || graph.isLakePoint(target) || !reachable ||
                loaded.travelGraph?.targetCell(province: city.province) != node ||
                loaded.travelGraph?.targets[city.province] != target { problems.append("Han lake route or reload") }
        }
        let prefix = out.appendingPathComponent("\(sc.id)-\(tier.rawValue)")
        // IDs can be renumbered when polygon areas change. These maps let
        // reviewers match districts by geometry before comparing neighbours.
        try m.province.withUnsafeBytes { try Data($0).write(to: prefix.appendingPathExtension("districts")) }
        try graph.provinces.withUnsafeBytes { try Data($0).write(to: prefix.appendingPathExtension("faces")) }
        try Data(field.heights).write(to: prefix.appendingPathExtension("heights"))
        if let geo = field.geography {
            try Data(geo.ownerMask.map { UInt8(bitPattern: $0) }).write(to: prefix.appendingPathExtension("mask"))
        }
        var area=[Int](repeating:0,count:sc.nations.count)
        var owner=Data(),land=Data()
        for i in m.elevation.indices {
            let n=m.isLand(i) ? (m.nation(ofCell:i) ?? -2) : -1
            if area.indices.contains(n){area[n]+=1}
            owner.append(UInt8(bitPattern:Int8(n)))
            land.append(n == -1 ? 0 : 1)
        }
        try owner.write(to:out.appendingPathComponent("\(sc.id)-\(tier.rawValue).owners"))
        try land.write(to:out.appendingPathComponent("\(sc.id)-\(tier.rawValue).land"))
        var links = 0, landLinks = 0, shoreLinks = 0, hash:UInt64 = 14695981039346656037
        for i in graph.centers.indices {
            let landNode = !graph.isSea(i)
            for j in graph.linkStart[i]..<graph.linkStart[i+1] {
                let n = graph.linkTo[j]
                links += 1
                if landNode && !graph.isSea(n) { landLinks += 1 }
                if landNode && graph.isSea(n) { shoreLinks += 1 }
                hash = (hash ^ UInt64(i)) &* 1099511628211
                hash = (hash ^ UInt64(n)) &* 1099511628211
                hash = (hash ^ (landNode ? 1 : 0)) &* 1099511628211
            }
        }
        if !roundTrip || !regionMatches || m.cellCount != pts { problems.append("round trip or region") }
        let row: [String: Any] = [
            "nodeLinks": links, "landLinks": landLinks, "shoreLinks": shoreLinks, "linkHash": String(hash),
            "area": area, "controls": controls, "id": sc.id, "title": sc.title, "tier": tier.rawValue,
            "region": sc.region.rawValue, "cells": pts, "nations": sc.nations.count, "provinces": m.meta.cities.count,
            "capitals": capitalRows, "missedTowns": missedTowns, "unreachableTowns": unreachableTowns,
            "provinceNeighbors": graph.provinceNeighbors.map { $0.sorted() },
            "issues": problems, "roundTrip": roundTrip, "regionMatches": regionMatches,
            "createSec": sec, "wallSec": Date().timeIntervalSince(t)
        ]
        try JSONSerialization.data(withJSONObject:row,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("\(sc.id)-\(tier.rawValue).json"),options:.atomic)
        write("DONE \(tier.rawValue) \(sc.id) cells=\(pts) sec=\(Int(Date().timeIntervalSince(t))) issues=\(problems)")
    }

    static func main() throws {
        let args = CommandLine.arguments
        guard args.count >= 6 else {
            throw fail("HistoryCoast649Probe Resources output 20k|60k|120k hotPackRoot|- all|id,id,...")
        }
        let root = URL(fileURLWithPath:args[1],isDirectory:true)
        let out = URL(fileURLWithPath:args[2],isDirectory:true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let atlas = root.appendingPathComponent("HistoricalAtlas")
        ContentPackRuntime.registerDirectory(root.appendingPathComponent("ContentPacks"))
        let all = HistoricalScenarios.allScenarios.filter(\.isOfficial)
        guard let tier = MapResolutionTier(rawValue: args[3]) else { throw fail("invalid map tier") }
        let hp = args[4] == "-" ? nil : URL(fileURLWithPath:args[4],isDirectory:true)
        HistoricalBasemaps.registerDefaultAtlasDirectory(atlas)
        HistoricalBasemaps.loadAtlasDirectory(atlas)
        _ = AdminContourAtlas.register(url:atlas.appendingPathComponent("admin_atlas_v1.lga1"))
        func read(_ p:String) throws -> Data { try Data(contentsOf:root.appendingPathComponent(p)) }
        try NativeEngine.loadCatalogs(traits:read("Catalog/traits.json"),nobleCultures:read("Catalog/noble-cultures.json"),cultures:read("World/cultures.json"))
        try OpeningGovernment.loadResources(read("Catalog/biome-resources.json"))
        if let hp { HistoricalBasemaps.loadAtlasDirectory(hp.appendingPathComponent("HDMeshes"),forTier:tier) }
        let loaded = try MeshCatalog.loadInputs(tier:tier,hotPackRoot:hp,bundleWorldURL:root.appendingPathComponent("World"))
        guard loaded.actualTier == tier else { throw fail("tier fallback \(loaded.actualTier)") }
        write("INPUTS \(tier.rawValue) \(loaded.inputs.document.points.count) \(all.count)")
        let selected = args[5] == "all" ? all.map(\.id) : args[5].split(separator: ",").map(String.init)
        guard !selected.isEmpty else { throw fail("no scenarios selected") }
        for id in selected {
            guard let sc = all.first(where: { $0.id == id }) else { throw fail("invalid scenario \(id)") }
            write("START \(tier.rawValue) \(id)")
            try run(sc, tier, loaded.inputs, atlas, out)
        }
    }
}
