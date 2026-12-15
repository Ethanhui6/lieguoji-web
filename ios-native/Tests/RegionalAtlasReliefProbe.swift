import Foundation
import LieguojiCore

/// Standalone Core client. Pass the path to Resources/HistoricalAtlas.
@main enum RegionalAtlasReliefProbe {
    private static func verify(_ region: HistoricalRegion, atlas: URL) {
        let start = Date()
        guard let relief = RegionalAtlasRelief.build(region: region, atlas: atlas),
              let projection = RegionalProjection(region: region) else {
            fatalError("No atlas relief for \(region)")
        }
        let elapsed = Int(Date().timeIntervalSince(start) * 1000)
        let w = relief.width, h = relief.height, bytes = relief.grayAlpha
        precondition(bytes.count == w * h * 2 && bytes.count <= 1_200_000)
        precondition(abs(Double(w) - projection.aspect * Double(h)) <= 1.1)
        var land = 0, levels = Set<UInt8>()
        for i in 0..<(w * h) {
            let alpha = bytes[2 * i + 1]
            precondition(alpha == bytes[2 * i])
            if i < w || i >= w * (h - 1) || i % w == 0 || i % w == w - 1 {
                precondition(alpha == 0)
            }
            if alpha > 0 {
                land += 1
                levels.insert(alpha)
            }
        }
        precondition(land > w * h / 20 && land < w * h && levels.count > 80)
        print("\(region.rawValue): \(w)x\(h), \(bytes.count) B, \(land) land, \(levels.count) shades, \(elapsed) ms")

        func mean(_ lon: Double, _ lat: Double) -> Int {
            let point = projection.project(lon: lon, lat: lat)!
            let x = Int(point.x / projection.aspect * Double(w)), y = Int(point.y * Double(h))
            var total = 0
            for j in (y - 3)...(y + 3) {
                for i in (x - 3)...(x + 3) { total += Int(bytes[(j * w + i) * 2 + 1]) }
            }
            return total / 49
        }
        let high, low, sea: Int
        switch region {
        case .japanDetail:
            high = mean(137.65, 36.4) // Hida Mountains
            low = mean(139.7, 36.0) // Kanto Plain
            sea = mean(143, 34)
        case .europe:
            high = mean(10.5, 46.8) // Alps
            low = mean(12, 52.5) // North German Plain
            sea = mean(-15, 49)
        case .world:
            high = mean(87, 32) // Tibetan Plateau
            low = mean(-61, -3) // Amazon Basin
            sea = mean(-140, 0)
        case .eastAsiaJapan:
            precondition(mean(-178, 40) == 0 && mean(178, 40) == 0)
            precondition(mean(-155.5, 19.5) > 0) // Hawaii across the date line
            return
        default: return
        }
        print("  projected highland / plain / open water: \(high) / \(low) / \(sea)")
        precondition(high > low + 12 && low > 0 && sea == 0)
    }

    static func main() {
        let atlas = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        for region in HistoricalRegion.allCases where region != .custom {
            verify(region, atlas: atlas)
        }
        precondition(RegionalAtlasRelief.build(region: .custom, atlas: atlas) == nil)
        precondition(RegionalAtlasRelief.build(region: .japanDetail, atlas: nil) == nil)
        precondition(RegionalAtlasRelief.build(region: .world, atlas: atlas.appendingPathComponent("missing")) == nil)
        let reference = RegionalAtlasRelief.build(region: .japanDetail, atlas: atlas)!
        for limit in [1, reference.height / 2, reference.height + 20] {
            var checks = 0
            let result = RegionalAtlasRelief.build(region: .japanDetail, atlas: atlas) {
                checks += 1
                return checks >= limit
            }
            precondition(result == nil && checks == limit)
        }
        let again = RegionalAtlasRelief.build(region: .japanDetail, atlas: atlas)!
        precondition(again.grayAlpha == reference.grayAlpha)
        print("PASS projection, premultiplication, DEM coverage, fallback, cancellation and repeatability")
    }
}
