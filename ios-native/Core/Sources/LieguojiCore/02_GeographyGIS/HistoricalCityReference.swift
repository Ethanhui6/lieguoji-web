import Foundation

/// The opening marker is a reference from the script, separate from the playable city.
public struct HistoricalCityReference: Equatable, Sendable {
    public let longitude: Double
    public let latitude: Double
    public let distanceKm: Double
}

public extension WorldMeta {
    func openingReference(province: Province, longitude: Double, latitude: Double) -> HistoricalCityReference? {
        guard let scenarioId = source?["openingScenarioV1"],
              let scenario = HistoricalScenarios.scenario(id: scenarioId), scenario.isOfficial,
              scenario.region == regionalMapRegion, scenario.region != .custom,
              (-180...180).contains(longitude), (-90...90).contains(latitude) else { return nil }
        func canonical(_ s: String) -> String {
            EraCityNameResolver.resolve(NamingCatalog.sanitizeMapCityName(s), year: scenario.year)
        }
        let name = canonical(province.name)
        guard !name.isEmpty else { return nil }
        var points = [(Double, Double)]()
        for nation in scenario.nations {
            if canonical(nation.capitalName) == name { points.append((nation.capitalLon, nation.capitalLat)) }
            for anchor in nation.anchors where canonical(anchor.provinceName) == name {
                points.append((anchor.lon, anchor.lat))
            }
        }
        guard let (lon, lat) = points.first, (-180...180).contains(lon), (-90...90).contains(lat),
              points.allSatisfy({ abs($0.0 - lon) < 0.02 && abs($0.1 - lat) < 0.02 }) else { return nil }
        let rad = Double.pi / 180
        let dy = sin((lat - latitude) * rad / 2), dx = sin((lon - longitude) * rad / 2)
        let a = dy * dy + cos(lat * rad) * cos(latitude * rad) * dx * dx
        let d = 12742 * asin(sqrt(min(1, max(0, a))))
        // A similarly named province far away may refer to a different place.
        guard d < 200 else { return nil }
        return HistoricalCityReference(longitude: lon, latitude: lat, distanceKm: d)
    }
}
