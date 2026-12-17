import Foundation

/// Mark only sampled towns with documented control. Do not extrapolate an
/// occupation line across the surrounding province.
enum HistoricalBoundarySites {
    private static let sites = [(18.41, 43.86), (20.45, 44.79), (19.26, 42.44)]

    /// Only reviewed control points, never the entire surrounding territory.
    /// A coarse grid can miss a peninsula concession or end just before a
    /// protectorate. Use the same explicit scenario site in each map tier.
    private struct Seat {
        let id: String
        let region: HistoricalRegion
        let date: (Int, Int, Int)
        let nation, name: String
        let lon, lat: Double
        let unassignedOnly: Bool
    }
    private static let coastSeats = [
        Seat(id: "china_1931", region: .china, date: (1931,9,18), nation: "japan",
             name: "大连", lon: 121.6, lat: 38.9, unassignedOnly: false),
    ] + [("ww2_eve_1936", (1936,1,1)), ("ww2_europe_1939", (1939,9,1))].flatMap { id, date in
        [Seat(id: id, region: .europe, date: date, nation: "france",
              name: "拉巴特", lon: -6.8, lat: 34.0, unassignedOnly: true),
         Seat(id: id, region: .europe, date: date, nation: "france",
              name: "阿尔及尔", lon: 3.0, lat: 36.7, unassignedOnly: true),
         Seat(id: id, region: .europe, date: date, nation: "france",
              name: "突尼斯", lon: 10.2, lat: 36.8, unassignedOnly: true)]
    }

    static func coastalSites(_ scenario: HistoricalScenario, projection: RegionalProjection,
                             document: TerrainDocument, heights: inout [UInt8], owners: inout [Int8],
                             capitals: Set<Int>, coast: RegionalCoastline,
                             drySeats: inout [Int: SIMD2<Double>]) -> [Int: Int] {
        var result = [Int: Int]()
        guard scenario.isOfficial, heights.count == document.points.count, owners.count == heights.count else { return result }
        let pitch2 = document.width * document.height / Double(max(1, heights.count))
        for seat in coastSeats where scenario.id == seat.id && scenario.region == seat.region
            && (scenario.year, scenario.startMonth, scenario.startDay) == seat.date {
            guard let owner = scenario.nations.firstIndex(where: { $0.id == seat.nation }),
                  let code = Int8(exactly: owner), scenario.nations[owner].anchors.contains(where: {
                      $0.provinceName == seat.name && $0.lon == seat.lon && $0.lat == seat.lat
                  }), let target = projection.point(lon: seat.lon, lat: seat.lat,
                                                    width: document.width, height: document.height) else { continue }
            // Stay on an existing dry site within one mesh spacing. When a
            // narrow cape falls entirely between grid samples, preserve only
            // the cell containing the surveyed town, as for coastal capitals.
            var selected: Int?, best = pitch2
            var submerged: Int?, nearestWater = pitch2 * 0.25
            for (site, point) in document.points.enumerated() {
                let x = point.0 - target.x, y = point.1 - target.y
                let d = x*x + y*y
                if heights[site] >= 20 {
                    if d < best { selected = site; best = d }
                } else if d < nearestWater { submerged = site; nearestWater = d }
            }
            if selected == nil, let cell = submerged, !seat.unassignedOnly,
               coast.surface(lon: seat.lon, lat: seat.lat) == .land, !capitals.contains(cell) {
                selected = cell
                heights[cell] = 23
                drySeats[cell] = SIMD2(target.x, target.y)
            }
            guard let site = selected, !capitals.contains(site),
                  !seat.unassignedOnly || owners[site] == -2 || owners[site] == code else { continue }
            owners[site] = code
            result[site] = owner
        }
        return result
    }

    private static func nearest(to q: (x: Double, y: Double), in document: TerrainDocument) -> Int? {
        var index: Int?, distance = Double.infinity
        for (i, p) in document.points.enumerated() {
            let dx = p.0 - q.x, dy = p.1 - q.y
            let d = dx * dx + dy * dy
            if d < distance { index = i; distance = d }
        }
        return index
    }

    // A single town surrounded by other forces disappears under a triangle
    // majority. Preserve just the fan of land faces touching its reviewed cell.
    static func preserveTowns(_ document: TerrainDocument, anchors: [AuthoredProvinceTopology.AuthoredProvinceAnchor],
                              mask: [Int8], faces: [Regions.Face], owners: inout [Int]) {
        guard let field = RegionalPlayfield.current else { return }
        var occupied = field.coastalCells
        for (lon, lat) in sites where field.scenarioID == "europe_1944" {
            guard let anchor = anchors.first(where: { $0.lon == lon && $0.lat == lat && $0.tier == .strategicHub }),
                  let i = nearest(to: (anchor.x, anchor.y), in: document),
                  mask.indices.contains(i), anchor.ownerIndex >= 0, Int(mask[i]) == anchor.ownerIndex else { continue }
            occupied[i] = anchor.ownerIndex
        }
        guard !occupied.isEmpty else { return }
        for (fi, face) in faces.enumerated() {
            for i in face.source {
                if let owner = occupied[i] {
                    // One reviewed coastal point cannot claim a neighbour's
                    // capital. Leave mixed triangles at the capital intact.
                    if !field.coastalCells.isEmpty && face.source.contains(where: { field.capitalCells.values.contains($0) }) { continue }
                    owners[fi] = owner
                    break
                }
            }
        }
    }

    static func apply(_ scenario: HistoricalScenario, projection: RegionalProjection,
                      document: TerrainDocument, heights: [UInt8], owners: inout [Int8]) {
        guard scenario.isOfficial, scenario.id == "europe_1944", scenario.region == .europe,
              scenario.year == 1944, scenario.startMonth == 6, scenario.startDay == 6,
              let partisan = scenario.nations.firstIndex(where: { $0.id == "yugoslav_part" }),
              let occupying = scenario.nations.firstIndex(where: { $0.id == "germany" }),
              let replacement = Int8(exactly: occupying),
              heights.count == document.points.count, owners.count == heights.count else { return }

        // This roster represents Axis occupation through the German faction.
        // Sarajevo was in the NDH. This represents control, not annexation.
        for (lon, lat) in sites {
            guard let q = projection.point(lon: lon, lat: lat, width: document.width, height: document.height)
            else { continue }
            if let index = nearest(to: q, in: document), heights[index] >= 20, Int(owners[index]) == partisan {
                owners[index] = replacement
            }
        }
    }
}
