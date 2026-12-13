import Foundation
import LieguojiCore

/// Standalone client of the production Core. Pass the bundled Resources/World directory.
/// Compile with Render/SettlementLayout.swift. No SwiftUI, simulator or Metal required.
@main enum SettlementProbe {
    static func main() throws {
        precondition(CommandLine.arguments.count == 2)
        let path = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let map = try WorldMap.load(directory: path)
        let picker = CellPicker(map: map)
        let layout = SettlementLayout(map, picker: picker)
        var capitals: [Int: Bool] = [:]
        for n in map.meta.nations where map.meta.cities.indices.contains(n.capital) {
            capitals[n.capital] = n.culture == "chinese"
        }
        let vp = (width: 390.0, height: 844.0)
        let sites = layout.tourSites(excluding: Set(capitals.keys))
        var matches = 0, adjusted = 0, samples = 0
        for (i, city) in map.meta.cities.enumerated() {
            var previous: [SettlementLayout.Instance] = []
            let base = MapCamera(centerX: Double(city.x), centerY: Double(city.y), scale: 23)
            for k in 0..<8 {
                let camera = base.oriented(heading: Double(k) * .pi / 4, pitch: MapCamera.tabletopPitch(at: 23))
                let items = layout.visible(camera: camera, viewport: vp, modern: false, capitals: capitals, previous: previous)
                precondition(items == layout.visible(camera: camera, viewport: vp, modern: false, capitals: capitals, previous: items))
                previous = items
                guard let item = items.first(where: { $0.city == i }) else { continue }
                precondition(item.province == city.province && item.anchor == SIMD2(city.x, city.y))
                let pixel = camera.toScreen(x: Double(item.center.x), y: Double(item.center.y), viewport: vp)
                let ground = camera.toWorld(x: pixel.x, y: pixel.y, viewport: vp)
                precondition(item.contains(SIMD2(Float(ground.x), Float(ground.y))))
                if i == sites.town || i == sites.shore {
                    precondition(item.shape != 3 && capitals[i] == nil)
                    precondition((item.center != item.anchor) == (i == sites.shore))
                }
                guard k == 0 else { continue }
                matches += 1
                if item.anchor != item.center { adjusted += 1 }
                for x: Float in [-1,0,1] {
                    for y: Float in [-1,0,1] {
                        let p = item.center + SIMD2(x,y)*item.half
                        guard let cell = picker.cell(atX: p.x, y: p.y) else { preconditionFailure("Outside map") }
                        precondition(map.isLand(cell))
                        samples += 1
                    }
                }
            }
        }
        precondition(matches == map.meta.cities.count && adjusted > 0 && sites.town != nil && sites.shore != nil)
        print("Cities", matches, "adjusted", adjusted, "dry points", samples,
              "tour sites", sites.town!, sites.shore!)
    }
}
