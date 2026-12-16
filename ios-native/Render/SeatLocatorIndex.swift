import Foundation
import LieguojiCore

struct SeatLocatorIndex: Sendable {
    private static let markerMinScale: Double = 2.6

    private let alternativesByHost: [Int: [Int]]
    private let markerProvinces: Set<Int>

    init(map: WorldMap, picker: CellPicker) {
        let provinces = map.meta.provinces
        let provinceCount = provinces.count
        let cellCount = min(map.cellCount, map.province.count)
        guard provinceCount > 0, cellCount > 0,
              map.width.isFinite, map.height.isFinite, map.width > 0, map.height > 0 else {
            alternativesByHost = [:]
            markerProvinces = []
            return
        }

        var hasLandCell = [Bool](repeating: false, count: provinceCount)
        for cell in 0..<cellCount where map.isLand(cell) {
            let owner = Int(map.province[cell])
            if owner >= 0, owner < provinceCount { hasLandCell[owner] = true }
        }

        var byHost: [Int: [Int]] = [:]
        var markers: Set<Int> = []
        for index in 0..<provinceCount where !hasLandCell[index] {
            let p = provinces[index]
            guard Self.isValidID(p.id), p.x.isFinite, p.y.isFinite,
                  p.x >= 0, p.x < map.width, p.y >= 0, p.y < map.height,
                  let cell = picker.cell(atX: p.x, y: p.y),
                  cell >= 0, cell < cellCount, map.isLand(cell) else { continue }
            let host = Int(map.province[cell])
            guard host >= 0, host < provinceCount, host != index,
                  Self.isValidID(provinces[host].id) else { continue }
            byHost[host, default: []].append(index)
            markers.insert(index)
        }

        alternativesByHost = byHost
        markerProvinces = markers
    }

    func alternatives(in province: Int) -> [Int] { alternativesByHost[province] ?? [] }

    func needsMarker(_ province: Int) -> Bool { markerProvinces.contains(province) }

    func focusScale(_ province: Int, current: Double, bounds: ClosedRange<Double>) -> Double {
        let safeCurrent = current.isNaN ? bounds.lowerBound : current
        let base = max(safeCurrent, bounds.lowerBound * 4)
        let target = needsMarker(province) ? max(base, Self.markerMinScale) : base
        return min(max(target, bounds.lowerBound), bounds.upperBound)
    }

    private static func isValidID(_ id: String) -> Bool { id.contains { !$0.isWhitespace } }
}
