// Link with RegionalFeatureLabels.swift and LieguojiCore. Keep the shipped
// HistoricalAtlas/Gazetteer/places.lgp next to the executable in its original tree.
import Foundation
import LieguojiCore

@main enum RegionalPass655Probe {
    typealias Labels = RegionalFeatureLabels
    typealias Place = HistoricalGazetteer.Place

    private static func read(_ key: Labels.RequestKey) async -> Labels.PreparedSet? {
        await withCheckedContinuation { continuation in
            Labels.prepareAsync(key: key) { continuation.resume(returning: $0) }
        }
    }

    // Rebuild the epoch index from every eligible kind, independently of the UI.
    // Add an explicit break whenever a future non-city label gains an era name.
    private static func verifyEpochs(_ places: [Place]) -> [Int] {
        let eligible = places.filter {
            switch $0.kind {
            case .city, .administration, .port: return false
            case .landform, .river, .lake, .sea, .strait, .pass: return true
            }
        }
        var breaks = Set<Int>()
        for place in eligible {
            if let start = place.fromYear { breaks.insert(start) }
            if let end = place.throughYear { breaks.insert(end + 1) }
        }
        let starts = breaks.sorted()
        precondition(Labels.labelYear(nil) == nil && starts.count == 9)
        for year in -800...2500 {
            let expected = starts.last { $0 <= year } ?? (starts[0] - 1)
            precondition(Labels.labelYear(year) == expected, "Unexpected label year \(year)")
        }
        let years = Set(starts.flatMap { [$0 - 1, $0] } + [-632, 1560, 1812, 1914, 2025]).sorted()
        for year in years {
            let keyYear = Labels.labelYear(year)!
            precondition(eligible.allSatisfy {
                $0.isRelevant(in: year) == $0.isRelevant(in: keyYear) && $0.name(in: year) == $0.name(in: keyYear)
            })
        }
        print("Checked", eligible.count, "eligible places, breaks", starts)
        return years
    }

    private static func verify(_ region: HistoricalRegion, _ year: Int?, _ passes: [Place],
                               width: Int = 1600, height: Int = 900) async -> Labels.PreparedSet {
        let key = Labels.RequestKey(region: region, width: width, height: height, year: Labels.labelYear(year))
        guard let result = await read(key), let projection = RegionalProjection(region: region) else {
            fatalError("Unable to prepare \(key)")
        }
        precondition(result.key == key && Labels.cached(for: key) == result)
        let all = result.macro + result.detail
        precondition(Set(all.map(\.text)).count == all.count && Set(all.map(\.id)).count == all.count)
        precondition(!all.contains { $0.kind == .port || $0.kind == .city || $0.kind == .administration })
        precondition(!result.macro.contains { $0.kind == .pass })
        let entries = result.detail.filter { $0.kind == .pass }
        let normalCount = result.detail.count - entries.count
        precondition(normalCount <= 96 && Array(result.detail.suffix(entries.count)) == entries)
        let positions = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
        var projected = Set<String>()
        for place in passes where place.isRelevant(in: year) {
            guard let p = projection.point(lon: place.lon, lat: place.lat, width: Double(width), height: Double(height)),
                  (0.035...0.965).contains(p.x / Double(width)), (0.045...0.955).contains(p.y / Double(height))
            else { continue }
            projected.insert(place.id)
            guard let entry = positions[place.id] else { fatalError("Dropped \(place.name) from \(key)") }
            precondition(entry.text == place.name && entry.rank == place.rank && !entry.isMacro && !entry.hasPath)
            precondition(hypot(p.x - Double(entry.x), p.y - Double(entry.y)) < 0.002)
            precondition(entry.spine.span > 0 && entry.spine.angle == 0)
            precondition(entry.minScale == (region == .world ? 6.0 : 3.4) && entry.minScale > 3 && entry.minScale < 8)
        }
        precondition(Set(positions.keys) == projected, "Out-of-region or out-of-year label \(key)")
        return result
    }

    static func main() async {
        guard let db = HistoricalGazetteer.shared else { fatalError("Missing HistoricalAtlas/Gazetteer/places.lgp") }
        let passes = db.places.filter { $0.kind == .pass }
        precondition(passes.count == 35 && passes.filter { $0.isRelevant(in: nil) }.count == 28)
        let years = verifyEpochs(db.places)
        let custom = await read(.init(region: .custom, width: 1600, height: 900, year: 1619))
        precondition(custom == nil)
        for region in HistoricalRegion.allCases where region != .custom {
            let cold = await verify(region, nil, passes)
            let terrain = cold.detail.filter { $0.kind != .pass }
            var counts: [Int] = []
            for year in [1560, 1619, 1870] {
                let result = await verify(region, year, passes)
                precondition(result.macro == cold.macro && result.detail.filter { $0.kind != .pass } == terrain)
                counts.append(result.detail.count - terrain.count)
            }
            print(region.rawValue, "unknown", cold.detail.count - terrain.count, "1560/1619/1870", counts)
        }
        for year in years {
            let world = await verify(.world, year, passes)
            let names = world.detail.filter { $0.kind == .pass }.map(\.text)
            precondition(names.contains("剑门关") == (year >= 234))
            precondition(names.contains("居庸关") == (year >= 1345))
            precondition(names.contains("嘉峪关关城") == (year >= 1372))
            precondition(names.contains("山海关") == (year >= 1381))
            precondition(names.contains("八达岭关城") == (year >= 1505))
            precondition(names.contains("不破关") == (701...789).contains(year))
            precondition(names.contains("箱根关所") == (1619...1869).contains(year))
            precondition(names.contains("箱根山口") && names.contains("布伦纳山口"))
        }
        for year in [1618, 1619, 1869, 1870, 1560] {
            let japan = await verify(.japanDetail, year, passes, width: 1024, height: 768)
            let names = japan.detail.map(\.text)
            let pass = names.firstIndex(of: "箱根山口")!
            if (1619...1869).contains(year) {
                precondition(names.firstIndex(of: "箱根关所")! < pass)
            } else {
                precondition(!names.contains("箱根关所"))
            }
        }
        print("PASS 35 sites, 7 regions, 2 sizes, 9 date boundaries, unknown year, reverse time and no terrain loss")
    }
}
