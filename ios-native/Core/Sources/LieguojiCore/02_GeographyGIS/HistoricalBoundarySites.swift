import Foundation

/// Mark only sampled towns with documented control. Do not extrapolate an
/// occupation line across the surrounding province or create new land.
enum HistoricalBoundarySites {
    private static let sites = [(18.41, 43.86), (20.45, 44.79), (19.26, 42.44)]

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
        guard RegionalPlayfield.current?.scenarioID == "europe_1944" else { return }
        var occupied = [Int: Int]()
        for (lon, lat) in sites {
            guard let anchor = anchors.first(where: { $0.lon == lon && $0.lat == lat && $0.tier == .strategicHub }),
                  let i = nearest(to: (anchor.x, anchor.y), in: document),
                  mask.indices.contains(i), anchor.ownerIndex >= 0, Int(mask[i]) == anchor.ownerIndex else { continue }
            occupied[i] = anchor.ownerIndex
        }
        guard !occupied.isEmpty else { return }
        for (fi, face) in faces.enumerated() {
            for i in face.source {
                if let owner = occupied[i] { owners[fi] = owner; break }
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
