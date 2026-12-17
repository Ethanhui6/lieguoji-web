import Foundation

/// Immutable inputs for one synchronous creation or preview. Parallel preview
/// jobs, legacy imports, the editor and pre-existing saves retain their frames.
public struct RegionalPlayfield: Sendable {
    public let projection: RegionalProjection
    let coast: RegionalCoastline
    let capitalCells: [Int: Int]
    let coastalCells: [Int: Int]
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
        let extensionMap = RegionalHistoricalExtent(scenario, atlas: atlas)
        let relief = RegionalElevationRaster(atlas: atlas, region: region)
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
                } else if grid != nil, let owner = extensionMap?.owner(lon: ll.lon, lat: ll.lat) {
                    // The source gives political control only. No population estimate.
                    owners[i] = owner
                }
            }
        }
        // Small islands may lie entirely between cell centres. Keep a cell
        // only if the point itself is verified dry by the coastline dataset.
        let pitch = sqrt(doc.width * doc.height / Double(n))
        var reserved = Set<Int>()
        var capitalCells = [Int: Int]()
        var drySeats = [Int: SIMD2<Double>]()
        func pin(_ lon: Double, _ lat: Double, owner: Int?, isCapital: Bool = false,
                 preserveSite: Bool = false) {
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
            // Preserve a verified island or coastal seat in the cell that actually
            // contains it, even if the next cell happens to be mainland. Never use
            // a water sample as evidence for reclaiming a cell.
            let preferSeat = (isCapital || preserveSite) && dry && waterD < landD && water != nil
            guard let i = preferSeat ? water : (land ?? water) else { return }
            if elevation[i] < 20 { elevation[i] = max(23, relief.sample(lon, lat)); owners[i] = -2 }
            if let owner, grid != nil, let index = Int8(exactly: owner), isCapital || owners[i] == -2 {
                owners[i] = index
                density[i] = max(10, density[i])
                reserved.insert(i)
                if isCapital {
                    capitalCells[owner] = i
                    if dry { drySeats[i] = SIMD2(point.x, point.y) }
                }
            }
        }
        RegionalHistoricalExtent.excludeDPRK(scenario, atlas: atlas, projection: p, document: doc, owners: &owners)
        HistoricalBoundarySites.apply(scenario, projection: p, document: doc, heights: elevation, owners: &owners)
        for (index, nation) in scenario.nations.enumerated() {
            pin(nation.capitalLon, nation.capitalLat, owner: index, isCapital: true)
        }
        if region == .eastAsiaJapan {
            let us = scenario.nations.firstIndex { $0.id == "usa_pacific" || $0.id == "usa" }
            pin(-157.86, 21.32, owner: us)
            pin(-155.5, 19.6, owner: us)
            // Both 1941 sheets contain a verified Taipei anchor. Its standard
            // mesh site samples the sea even though the city lies on dry land.
            if scenario.isOfficial, scenario.year == 1941,
               scenario.id == "ww2_asia_1941" || scenario.id == "pacific_1941",
               let jp = scenario.nations.firstIndex(where: { $0.id == "japan" }),
               let town = scenario.nations[jp].anchors.first(where: { $0.provinceName == "台北" }),
               coast.surface(lon: town.lon, lat: town.lat) == .land {
                pin(town.lon, town.lat, owner: jp, preserveSite: true)
            }
        }
        let coastalCells = grid == nil ? [:] : HistoricalBoundarySites.coastalSites(
            scenario, projection: p, document: doc, heights: &elevation, owners: &owners,
            capitals: Set(capitalCells.values), coast: coast, drySeats: &drySeats)
        fitCoastalSeats(drySeats, document: doc, heights: &elevation)
        let gis = grid == nil ? nil : HistoricalBasemaps.BakedScenarioGIS(
            id: scenario.id, region: region.rawValue, nationCount: scenario.nations.count,
            ownerMask: owners, popDensity: density)
        return Self(projection: p, coast: coast, capitalCells: capitalCells, coastalCells: coastalCells, heights: elevation, geography: gis, scenarioID: scenario.id)
    }

    /// Clip mixed triangles against a verified dry capital. The scalar shoreline uses
    /// height 20. Deep offshore samples can push its intersection inland, even across
    /// the sole dry point of a small island. Adjust only the submerged side, keeping
    /// every wet vertex below 20 and preserving both the land and sea edge topology.
    private static func fitCoastalSeats(_ seats: [Int: SIMD2<Double>], document: TerrainDocument,
                                        heights: inout [UInt8]) {
        guard !seats.isEmpty else { return }
        let triangles = document.triangles, points = document.points
        for k in stride(from: 0, to: triangles.count - 2, by: 3) {
            let a = triangles[k], b = triangles[k+1], c = triangles[k+2]
            let ha = heights[a], hb = heights[b], hc = heights[c]
            guard min(ha,hb,hc) < 20, max(ha,hb,hc) > 20,
                  let seat = seats[a] ?? seats[b] ?? seats[c] else { continue }
            let x = seat.x - points[a].0, y = seat.y - points[a].1
            let ux = points[b].0 - points[a].0, uy = points[b].1 - points[a].1
            let vx = points[c].0 - points[a].0, vy = points[c].1 - points[a].1
            let det = ux * vy - uy * vx
            guard det != 0 else { continue }
            let wb = (x * vy - y * vx) / det, wc = (y * ux - x * uy) / det
            let wa = 1 - wb - wc
            guard min(wa,wb,wc) > 0 else { continue }
            let h = wa * Double(ha) + wb * Double(hb) + wc * Double(hc)
            guard h < 20 else { continue }
            let room = wa * max(0,19 - Double(ha)) + wb * max(0,19 - Double(hb)) + wc * max(0,19 - Double(hc))
            // Leave an interior margin for Float32 map storage. If even the shallowest
            // water could not preserve this seat, keep the original shoreline.
            guard room > 0, h + room >= 20.01 else { continue }
            let fraction = min(1, (20.01 - h) / room)
            for i in [a,b,c] where heights[i] < 19 {
                heights[i] += UInt8(ceil(Double(19 - heights[i]) * fraction))
            }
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
        func decode(_ x: Double, _ y: Double) -> (lon: Double, lat: Double)? {
            unproject(SIMD2((x - width * 0.5) / k + aspect * 0.5, (y - height * 0.5) / k + 0.5))
        }
        if let exact = decode(x, y) { return exact }
        // Saved sites use Float32. Only retry within the quantization bin
        // of a stored value. Do not clamp an out-of-frame Double or expand
        // the geographic tolerance of the projection itself.
        let fx = Float(x), fy = Float(y)
        guard fx.isFinite, fy.isFinite, Double(fx) == x, Double(fy) == y else { return nil }
        let xLo = (Double(fx.nextDown) + x) * 0.5, xHi = (Double(fx.nextUp) + x) * 0.5
        let yLo = (Double(fy.nextDown) + y) * 0.5, yHi = (Double(fy.nextUp) + y) * 0.5
        return decode(x, yLo) ?? decode(x, yHi) ?? decode(xLo, y) ?? decode(xHi, y)
            ?? decode(xLo, yLo) ?? decode(xLo, yHi) ?? decode(xHi, yLo) ?? decode(xHi, yHi)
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
