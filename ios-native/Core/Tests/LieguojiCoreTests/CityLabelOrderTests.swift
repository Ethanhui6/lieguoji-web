import XCTest
@testable import LieguojiCore

final class CityLabelOrderTests: XCTestCase {
    func testReuseOnlyChangesSortingCostDuringZoom() {
        var order = MapLODLayout.CityLabelOrder()
        var sticky = Set<Int>(), anchors: [Int:Int] = [:]
        for frame in 0..<240 {
            var list = [MapLODLayout.CityCandidate]()
            for i in 0..<(frame == 70 ? 0 : 88) {
                let id = (frame / 42 + i) % 88
                let x = 20 + Float((id * 43) % 355) + Float(frame) * 0.1
                let y = 20 + Float((id * 127) % 782) - Float(frame) * 0.08
                let tier: MapLODLayout.CityTier = (id + frame / 40) % 7 == 0 ? .capital : .provinceSeat
                let priority = Float((id + frame / 50) % 9)
                list.append(.init(id: id, screenX: x, screenY: y, textWidthPx: 40, textHeightPx: 12,
                                  emblemRadiusPx: 4, tier: tier, priority: priority, forceShow: id == frame / 30))
            }
            let reserved = [MapLODLayout.ScreenRect(minX: 18, maxX: 100, minY: 40, maxY: 100)]
            let fresh = MapLODLayout.placeLabels(candidates: list, preoccupied: reserved, viewportWidth: 390,
                                                viewportHeight: 844, lod: .l4Tactical, preferredAnchors: anchors, stickyIds: sticky)
            let reused = MapLODLayout.placeLabels(candidates: list, preoccupied: reserved, viewportWidth: 390,
                                                 viewportHeight: 844, lod: .l4Tactical, preferredAnchors: anchors,
                                                 stickyIds: sticky, order: &order)
            XCTAssertEqual(fresh, reused, "frame \(frame)")
            sticky = Set(reused.map(\.id))
            for label in reused { anchors[label.id] = label.anchorIndex }
        }
    }

    func testPriorityTieSelectionAndStickinessOnSameSpot() {
        var order = MapLODLayout.CityLabelOrder()
        func first(_ force: Bool, _ sticky: Set<Int>, _ priority: Float) -> Int? {
            let items = [8, 5, 2].map { id in
                MapLODLayout.CityCandidate(id: id, screenX: 130, screenY: 140,
                                            textWidthPx: 40, textHeightPx: 12, emblemRadiusPx: 3,
                                            tier: .county, priority: id == 8 ? priority : 0,
                                            forceShow: force && id == 5)
            }
            return MapLODLayout.placeLabels(candidates: items, preoccupied: [], viewportWidth: 390,
                                            viewportHeight: 844, lod: .l4Tactical, stickyIds: sticky,
                                            order: &order).first?.id
        }
        XCTAssertEqual(first(false, [], 0), 2)
        XCTAssertEqual(first(false, [5], 349), 5)
        XCTAssertEqual(first(false, [5], 351), 8)
        XCTAssertEqual(first(true, [8], 351), 5)
        XCTAssertEqual(first(false, [], 0), 2)
    }
}
