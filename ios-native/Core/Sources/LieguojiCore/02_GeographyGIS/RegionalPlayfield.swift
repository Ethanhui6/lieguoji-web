import Foundation

/// Immutable inputs for one synchronous creation or preview. Parallel preview
/// jobs, legacy imports, the editor and pre-existing saves retain their frames.
public struct RegionalPlayfield: Sendable {
    public let projection: RegionalProjection
    public let heights: [UInt8]
    public let geography: HistoricalBasemaps.BakedScenarioGIS?
    let scenarioID: String
    @TaskLocal static var current: RegionalPlayfield?

    static func projection(for region: HistoricalRegion) -> RegionalProjection? {
        guard let map = current, map.projection.region == region else { return nil }
        return map.projection
    }

    public func withMap<T>(_ body: () throws -> T) rethrows -> T {
        try Self.$current.withValue(self, operation: body)
    }

    public static func prepare(_ scenario: HistoricalScenario, document doc: TerrainDocument,
                               atlas: URL? = Bundle.main.url(forResource: "HistoricalAtlas", withExtension: nil),
                               cancelFlag: CancellationFlag? = nil) -> Self? {
        guard current == nil, let atlas, !doc.points.isEmpty, doc.width > 0, doc.height > 0,
              let coast = RegionalCoastline.map(for: scenario, atlas: atlas) else { return nil }
        let p = coast.projection, region = p.region, n = doc.points.count
        let relief = Relief(atlas: atlas, region: region)
        let direct = HistoricalBasemaps.bakedScenarioGIS(id: scenario.id, expectedCount: n)
        let source = direct.flatMap { $0.nationCount == scenario.nations.count ? $0 : nil }
            ?? HistoricalBasemaps.bakedScenarioGIS(id: scenario.id, expectedCount: 19_928)
        let grid = HistoricalBasemaps.ownershipGrid(source, scenario: scenario, document: doc)
        var elevation = [UInt8](repeating: 0, count: n)
        var owners = [Int8](repeating: -1, count: n)
        var density = [UInt8](repeating: 0, count: n)
        for (i, xy) in doc.points.enumerated() {
            if i & 1023 == 0, cancelFlag?.isCancelled == true { return nil }
            guard let ll = p.coordinates(x: xy.0, y: xy.1, width: doc.width, height: doc.height),
                  let surface = coast.surface(lon: ll.lon, lat: ll.lat) else { continue }
            let sample = relief.sample(ll.lon, ll.lat)
            switch surface {
            case .sea:
                elevation[i] = sample < 20 ? sample : 18
            case .lake:
                elevation[i] = 16
            case .land:
                elevation[i] = sample >= 20 ? sample : 23
                // Never pull the last column of a historical country across a
                // newly exposed continent, open sea or the date line.
                owners[i] = -2
                if let source, let grid, (region.lonMin...region.lonMax).contains(ll.lon),
                   (region.latMin...region.latMax).contains(ll.lat) {
                    let q = HistoricalBasemaps.legacyProject(lon: ll.lon, lat: ll.lat, region: region,
                                                            width: grid.width, height: grid.height)
                    if let j = grid.nearest(x: q.x, y: q.y, mask: source.ownerMask) {
                        owners[i] = source.ownerMask[j]
                        density[i] = source.popDensity[j]
                    }
                }
            }
        }
        // Small islands may lie entirely between cell centres. Keep a cell
        // only if the point itself is verified dry by the coastline dataset.
        let pitch = sqrt(doc.width * doc.height / Double(n))
        var reserved = Set<Int>()
        func pin(_ lon: Double, _ lat: Double, owner: Int?, isCapital: Bool = false) {
            guard let point = p.point(lon: lon, lat: lat, width: doc.width, height: doc.height) else { return }
            let dry = coast.surface(lon: lon, lat: lat) == .land
            var land: Int?, water: Int?
            var landD = 2.25 * pitch * pitch, waterD = 1.21 * pitch * pitch
            for (j, xy) in doc.points.enumerated() {
                let dx = point.x - xy.0, dy = point.y - xy.1
                let d = dx * dx + dy * dy
                if elevation[j] >= 20 {
                    if d < landD && !reserved.contains(j) { land = j; landD = d }
                } else if dry && d < waterD {
                    water = j
                    waterD = d
                }
            }
            guard let i = land ?? water else { return }
            if elevation[i] < 20 { elevation[i] = max(23, relief.sample(lon, lat)); owners[i] = -2 }
            if let owner, grid != nil, let index = Int8(exactly: owner), isCapital || owners[i] == -2 {
                owners[i] = index
                density[i] = max(10, density[i])
                reserved.insert(i)
            }
        }
        for (index, nation) in scenario.nations.enumerated() {
            pin(nation.capitalLon, nation.capitalLat, owner: index, isCapital: true)
        }
        if region == .eastAsiaJapan {
            let us = scenario.nations.firstIndex { $0.id == "usa_pacific" || $0.id == "usa" }
            pin(-157.86, 21.32, owner: us)
            pin(-155.5, 19.6, owner: us)
        }
        let gis = grid == nil ? nil : HistoricalBasemaps.BakedScenarioGIS(
            id: scenario.id, region: region.rawValue, nationCount: scenario.nations.count,
            ownerMask: owners, popDensity: density)
        return Self(projection: p, heights: elevation, geography: gis, scenarioID: scenario.id)
    }

    private struct Relief {
        let global, regional, japan: Data?
        init(atlas: URL, region: HistoricalRegion) {
            func read(_ name: String, _ size: Int) -> Data? {
                guard let data = try? Data(contentsOf: atlas.appendingPathComponent("Coasts/\(name).dem"),
                                           options: .mappedIfSafe), data.count == size else { return nil }
                return data
            }
            japan = region == .japanDetail ? read("jp", 571 * 541) : nil
            regional = region != .world && japan == nil ? read("eur", 1811 * 861) : nil
            global = region == .eastAsiaJapan || (japan == nil && regional == nil) ? read("global", 1801 * 901) : nil
        }

        func sample(_ lon: Double, _ lat: Double) -> UInt8 {
            if let japan, (128...147).contains(lon), (29...47).contains(lat) {
                return japan[Int(((lat - 29) * 30).rounded()) * 571 + Int(((lon - 128) * 30).rounded())]
            }
            if let regional, (-26...155).contains(lon), (-13...73).contains(lat) {
                return regional[Int(((lat + 13) * 10).rounded()) * 1811 + Int(((lon + 26) * 10).rounded())]
            }
            return global?[Int(((lat + 90) * 5).rounded()) * 1801 + Int(((lon + 180) * 5).rounded())] ?? 18
        }
    }
}

public extension RegionalProjection {
    func point(lon: Double, lat: Double, width: Double, height: Double) -> (x: Double, y: Double)? {
        guard let q = project(lon: lon, lat: lat) else { return nil }
        let k = min(width / aspect, height)
        return (width * 0.5 + (q.x - aspect * 0.5) * k, height * 0.5 + (q.y - 0.5) * k)
    }

    func coordinates(x: Double, y: Double, width: Double, height: Double) -> (lon: Double, lat: Double)? {
        let k = min(width / aspect, height)
        guard k > 0 else { return nil }
        return unproject(SIMD2((x - width * 0.5) / k + aspect * 0.5, (y - height * 0.5) / k + 0.5))
    }
}

extension HistoricalRegion {
    // Original frame bounds remain available for decoding the old GIS rasters.
    var playWest: Double { RegionalPlayfield.projection(for: self)?.west ?? lonMin }
    var playEast: Double { RegionalPlayfield.projection(for: self)?.east ?? lonMax }
    var playSouth: Double { RegionalPlayfield.projection(for: self)?.south ?? latMin }
    var playNorth: Double { RegionalPlayfield.projection(for: self)?.north ?? latMax }
}

public extension WorldMeta {
    var regionalMapRegion: HistoricalRegion? {
        guard let value = source?["regionalMapV1"] else { return nil }
        return HistoricalRegion(rawValue: value)
    }
}
