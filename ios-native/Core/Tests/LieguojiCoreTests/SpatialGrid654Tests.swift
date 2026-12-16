import Foundation
#if !GRID_654_PROBE
import XCTest
@testable import LieguojiCore

final class SpatialGrid654Tests: XCTestCase {
    typealias L = MapLODLayout

    func testMatchesRectangleScanInBothOrdersAcrossClears() {
        for cell: Float in [16, 36, 64] {
            var grid = L.SpatialGrid(cellSize: cell)
            var items = [(L.ScreenRect, Int)]()
            for n in 0..<120 {
                let x = Float(n * 127 % 419 - 160)
                let y = Float(n * 43 % 319 - 120)
                let rect = L.ScreenRect(minX: x, maxX: x + Float(n % 81 + 1), minY: y, maxY: y + Float(n % 38 + 1))
                items.append((rect, n % 7 - 1))
            }
            for _ in 0..<3 {
                for (rect, id) in items { grid.insert(rect, ownerId: id) }
                for n in 0..<400 {
                    let x = Float(n * 73 % 511 - 196)
                    let y = Float(n * 97 % 397 - 162)
                    let r = L.ScreenRect(minX: x, maxX: x + 12, minY: y, maxY: y + 6)
                    for owner: Int? in [nil, -1, n % 6] {
                        let expected = items.contains { owner != $0.1 && r.intersects($0.0) }
                        XCTAssertEqual(grid.overlaps(r, ignoringOwner: owner), expected)
                    }
                }
                let copy = grid
                grid.clear()
                XCTAssertFalse(grid.overlaps(items[0].0))
                XCTAssertTrue(copy.overlaps(items[0].0))
                items.reverse()
            }
        }
    }

    func testTouchingEdgesOwnerAndIndependentCopies() {
        let a = L.ScreenRect(minX: -64, maxX: 0, minY: -36, maxY: 36)
        let b = L.ScreenRect(minX: 0, maxX: 10, minY: -36, maxY: 36)
        var grid = L.SpatialGrid(cellSize: 36)
        grid.insert(a, ownerId: 12)
        XCTAssertFalse(grid.overlaps(b))
        XCTAssertFalse(grid.overlaps(a, ignoringOwner: 12))
        var snapshot = grid
        snapshot.insert(a)
        XCTAssertTrue(snapshot.overlaps(a, ignoringOwner: 12))
        XCTAssertFalse(grid.overlaps(a, ignoringOwner: 12))
        grid.clear()
        grid.insert(b)
        XCTAssertFalse(grid.overlaps(a))
        XCTAssertTrue(snapshot.overlaps(a))
        XCTAssertFalse(snapshot.overlaps(b))
    }

    func testLargeFrameIsNotTruncatedOrInherited() {
        var grid = L.SpatialGrid(cellSize: 16)
        let large = L.ScreenRect(minX: -1024, maxX: 1024, minY: -1024, maxY: 1024)
        let corner = L.ScreenRect(minX: 1020, maxX: 1023, minY: 1020, maxY: 1023)
        grid.insert(large)
        XCTAssertTrue(grid.overlaps(corner))
        grid.clear()
        XCTAssertFalse(grid.overlaps(corner))
        grid.insert(corner)
        XCTAssertTrue(grid.overlaps(corner))
    }

    func testAlternatingViewsDoNotReuseOccupancy() {
        var order = L.CityLabelOrder()
        for i in 0..<90 {
            let frame = Grid654Trace.frame(i, count: i % 3 == 0 ? 0 : 96)
            var fresh = L.CityLabelOrder()
            let expected = Grid654Trace.place(frame, order: &fresh, sticky: [], anchors: [:])
            XCTAssertEqual(Grid654Trace.place(frame, order: &order, sticky: [], anchors: [:]), expected)
        }
    }
}
#endif

private enum Grid654Trace {
    typealias L = MapLODLayout
    struct Frame {
        let items: [L.CityCandidate]
        let reserved: [L.ScreenRect]
        let lod: L.ZoomLOD
        let density: L.LegendDensity
    }

    static func frame(_ k: Int, count: Int) -> Frame {
        var items = [L.CityCandidate]()
        let slide = Float(k % 40) * 0.12
        let scale = 2 + Float(k % 90) * 0.09
        for i in 0..<count {
            let x = Float((i * 47) % 412 - 11) + slide
            let y = Float((i * 137) % 860 - 8) - slide
            let tier: L.CityTier = i % 9 == 0 ? .capital : (i % 3 == 0 ? .county : .provinceSeat)
            let landmark: L.ScreenRect? = i % 13 != 0 ? nil :
                .init(minX: x - 6, maxX: x + 10, minY: y - 12, maxY: y + 10)
            let site: L.SettlementFootprint? = scale < 8 || i % 8 != 2 ? nil :
                .init(center: SIMD2(x, y), half: SIMD2(1.2, 1), turn: SIMD2(1, 0),
                      grade: .zero, height: 1, scale: scale, basis: SIMD4(1, 0, 0.85, 0.45))
            items.append(.init(id: i, screenX: x, screenY: y, textWidthPx: 36, textHeightPx: 12,
                               emblemRadiusPx: 4, tier: tier, priority: Float(i % 7), forceShow: i == k / 40,
                               landmarkBounds: landmark, settlement: site))
        }
        let reserved = k % 5 == 0 ? [] : [L.ScreenRect(minX: -4, maxX: 68, minY: 24, maxY: 110)]
        return Frame(items: items, reserved: reserved, lod: L.ZoomLOD.resolve(scale: scale),
                     density: [.minimal, .standard, .detailed][k / 30 % 3])
    }

    static func place(_ frame: Frame, order: inout L.CityLabelOrder, sticky: Set<Int>,
                      anchors: [Int: Int]) -> [L.PlacedLabel] {
        L.placeLabels(candidates: frame.items, preoccupied: frame.reserved, viewportWidth: 390,
                      viewportHeight: 844, lod: frame.lod, density: frame.density, clearancePx: 6.5,
                      preferredAnchors: anchors, stickyIds: sticky, order: &order)
    }
}

#if GRID_654_PROBE
/// Standalone paired benchmark. The optional file records every input and result outside the timed block.
@main private enum Grid654Probe {
    typealias L = MapLODLayout
    static func main() throws {
        var bytes = Data()
        let tracing = CommandLine.arguments.count == 2
        func add(_ n: Int) {
            var word = Int32(truncatingIfNeeded: n).littleEndian
            withUnsafeBytes(of: &word) { bytes.append(contentsOf: $0) }
        }
        func put(_ x: Float) { add(Int(x.bitPattern)) }
        func rect(_ r: L.ScreenRect?) {
            guard let r else { add(0); return }
            add(1)
            put(r.minX); put(r.maxX); put(r.minY); put(r.maxY)
        }
        for count in [24, 96, 240, 600] {
            let frames = (0..<180).map { Grid654Trace.frame($0, count: count) }
            var order = L.CityLabelOrder(), sticky = Set<Int>(), anchors: [Int: Int] = [:]
            var times = [UInt64](), total = 0
            for k in 0..<(tracing ? 180 : 900) {
                let frame = frames[k % frames.count]
                let start = DispatchTime.now().uptimeNanoseconds
                let placed = Grid654Trace.place(frame, order: &order, sticky: sticky, anchors: anchors)
                let elapsed = DispatchTime.now().uptimeNanoseconds - start
                if k >= 180 { times.append(elapsed) }
                if tracing {
                    add(count); add(frame.lod.rawValue)
                    add(frame.density == .minimal ? 0 : (frame.density == .standard ? 1 : 2))
                    add(frame.reserved.count)
                    for box in frame.reserved { rect(box) }
                    for c in frame.items {
                        add(c.id); put(c.screenX); put(c.screenY); put(c.textWidthPx); put(c.textHeightPx)
                        put(c.emblemRadiusPx); add(c.tier.rawValue); put(c.priority); add(c.forceShow ? 1 : 0)
                        rect(c.landmarkBounds); rect(c.settlement?.district); rect(c.settlement?.waterfront)
                        add(sticky.contains(c.id) ? 1 : 0); add(anchors[c.id] ?? -1)
                    }
                    add(placed.count)
                    for p in placed {
                        add(p.id); add(p.anchorIndex); put(p.offsetX); put(p.offsetY); rect(p.rect)
                    }
                }
                total += placed.count
                sticky.removeAll(keepingCapacity: true)
                for p in placed { sticky.insert(p.id); anchors[p.id] = p.anchorIndex }
            }
            if !times.isEmpty {
                times.sort()
                print("city", count, times[times.count / 2], times[(times.count * 95 - 1) / 100], total)
            }
        }
        var cities = L.SpatialGrid(cellSize: 64), badges = L.SpatialGrid(cellSize: 36)
        var times = [UInt64](), total = 0
        let boxes = (0..<52).map { i -> L.ScreenRect in
            let x = Float(i * 37 % 377 - 6), y = Float(i * 157 % 839 - 6)
            return .init(minX: x, maxX: x + 23, minY: y, maxY: y + 14)
        }
        for k in 0..<(tracing ? 180 : 900) {
            let drift = Float(k % 40) * 0.1
            let start = DispatchTime.now().uptimeNanoseconds
            cities.clear()
            badges.clear()
            for r in boxes { cities.insert(r) }
            for i in 0..<200 {
                let x = Float((i * 61) % 388) + drift
                let y = Float((i * 173) % 842) - drift
                let priority = i < 2 ? 2 : (i < 32 ? 1 : 0)
                let dy = L.placeTroopBadge(x: x, y: y, lift: 19, width: 43, height: 16,
                                          viewportWidth: 390, viewportHeight: 844,
                                          cities: cities, badges: &badges, extraTiers: priority)
                if dy != nil { total += 1 }
                if tracing { put(x); put(y); add(priority); put(dy ?? .infinity) }
            }
            let elapsed = DispatchTime.now().uptimeNanoseconds - start
            if k >= 180 { times.append(elapsed) }
        }
        if tracing {
            for box in boxes { rect(box) }
            try bytes.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
        } else {
            times.sort()
            print("badges", 200, times[times.count / 2], times[(times.count * 95 - 1) / 100], total)
        }
    }
}
#endif
