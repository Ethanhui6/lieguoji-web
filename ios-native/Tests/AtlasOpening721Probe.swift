// Link App/AtlasOpeningSites.swift and App/AtlasSiteLabels.swift with LieguojiCore.
// Pass the path of Resources/HistoricalAtlas. Text rectangles are fixed fixtures,
// not measurements of the system font or rendered screenshots.
import Foundation
import LieguojiCore

@main enum AtlasOpening721Probe {
    static func main() {
        let atlas = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        guard let db = HistoricalGazetteer.load(atlas: atlas) else { fatalError("missing bundled places.lgp") }
        let japan = HistoricalScenarios.scenario(id: "sengoku_1560")!
        let source = AtlasOpeningSites(japan)
        precondition(source.belligerents.isSuperset(of: ["oda", "imagawa"]))
        precondition(source.name("东京", lon: 139.75, lat: 35.69, gazetteer: { db }) == "江户")
        precondition(source.name("东京", lon: 139.75, lat: 35.69, gazetteer: { nil }) == "东京")
        precondition(source.name("东京", lon: 114.3, lat: 34.8, gazetteer: { db }) == "东京")
        let china = AtlasOpeningSites(HistoricalScenarios.scenario(id: "china_1931")!)
        precondition(china.name("北京市", lon: 116.4, lat: 39.9, gazetteer: { db }) == "北平")
        var other = japan
        other.year = 1931
        precondition(source != AtlasOpeningSites(other))
        precondition(AtlasOpeningSites(other).name("东京", lon: 139.75, lat: 35.69, gazetteer: { db }) == "东京")
        other = japan
        other.nations[0].capitalLon += 0.25
        precondition(source != AtlasOpeningSites(other))
        other = japan
        other.region = .world
        precondition(source != AtlasOpeningSites(other))
        other.year = 100
        let world = AtlasOpeningSites(other)
        let londons = db.search("伦敦").filter { $0.name == "伦敦" && $0.kind == .city }
        precondition(londons.count == 3)
        for place in londons {
            let name = world.name(place.name, lon: place.lon, lat: place.lat, gazetteer: { db })
            precondition(name == (place.countryCode == "GB" ? "伦迪尼姆" : "伦敦"))
        }
        other = japan
        other.isOfficial = false
        precondition(AtlasOpeningSites(other).name("东京", lon: 139.75, lat: 35.69, gazetteer: { db }) == "东京")
        for id in ["sengoku_1560", "ww2_europe_1939", "coldwar_1950"] {
            let input = AtlasOpeningSites(HistoricalScenarios.scenario(id: id)!)
            for size in [CGSize(width: 320, height: 540), CGSize(width: 390, height: 692),
                         CGSize(width: 844, height: 290), CGSize(width: 1024, height: 1194)] {
                overview(input, size, db)
            }
        }
        print("PASS years, geographic aliases, source replacement and three projected opening maps")
    }

    private static func overview(_ input: AtlasOpeningSites, _ size: CGSize, _ db: HistoricalGazetteer) {
        let projection = RegionalProjection(region: input.region)!
        let view = CGRect(origin: .zero, size: size)
        let aspect = CGFloat(projection.aspect)
        let frame = AtlasSiteLabels.FeatureFrame(width: 1600, height: 900, aspect: aspect)
        let scale = min(size.width / aspect, size.height)
        let x0 = (size.width - scale * aspect) / 2, y0 = (size.height - scale) / 2
        let active = input.belligerents
        var dots = [CGPoint](), extents = [CGSize](), priority = [Bool]()
        var occupied = [CGRect(x: 7, y: 7, width: 249, height: 51),
                        CGRect(x: 7, y: view.maxY - 58, width: 85, height: 51),
                        CGRect(x: view.maxX - 207, y: view.maxY - 58, width: 200, height: 51)]
        var oldBoxes = occupied
        for nation in input.nations {
            let lon = nation.capitalLon, lat = nation.capitalLat
            guard let point = projection.project(lon: lon, lat: lat) else { continue }
            let inGame = projection.point(lon: lon, lat: lat, width: 1600, height: 900)!
            let preview = frame.point(x: CGFloat(inGame.x), y: CGFloat(inGame.y))
            precondition(abs(Double(preview.x) - point.x) < 0.000001 && abs(Double(preview.y) - point.y) < 0.000001)
            let label = input.name(nation.capitalName, lon: lon, lat: lat, gazetteer: { db })
            precondition(!label.isEmpty)
            let dot = CGPoint(x: x0 + CGFloat(point.x) * scale, y: y0 + CGFloat(point.y) * scale)
            precondition(view.contains(dot))
            dots.append(dot)
            extents.append(CGSize(width: CGFloat(label.count * 12), height: 15))
            priority.append(active.contains(nation.id))
            occupied.append(CGRect(x: dot.x - 4.15, y: dot.y - 4.15, width: 8.3, height: 8.3))
            oldBoxes.append(CGRect(x: dot.x - 3.5, y: dot.y - 3.5, width: 7, height: 7))
        }
        var oldVisible = 0, oldLeading = 0
        for i in dots.indices {
            guard let text = AtlasSiteLabels.placement(at: dots[i], extent: extents[i], in: view, occupied: oldBoxes) else { continue }
            oldBoxes.append(text.insetBy(dx: -2, dy: -1))
            oldVisible += 1
            if priority[i] { oldLeading += 1 }
        }
        var layout = AtlasSiteLabels.Layout(in: view)
        for box in occupied { layout.reserve(box) }
        var visible = 0, leading = 0
        let order = dots.indices.sorted { priority[$0] == priority[$1] ? $0 < $1 : priority[$0] }
        for i in order {
            guard let text = layout.place(at: dots[i], extent: extents[i]) else { continue }
            let pad = text.insetBy(dx: -2, dy: -1)
            precondition(view.contains(pad) && !occupied.contains { $0.intersects(pad) })
            occupied.append(pad)
            visible += 1
            if priority[i] { leading += 1 }
        }
        precondition(visible > 0)
        print(input.id, size, "projected", dots.count, "labels", oldVisible, "→", visible,
              "opening belligerents", oldLeading, "→", leading)
    }
}
