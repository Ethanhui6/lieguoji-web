import Foundation

@main
enum ReliefTile678Probe {
    static func main() {
        typealias Cell = ReliefTileWindow.Cell
        for (scale, zoom) in [(1.6, 1), (4.8, 3), (13.0, 5)] {
            let view = ReliefTileWindow(mapWidth: 1600, mapHeight: 900, centerX: 805, centerY: 454,
                                        halfWidth: 195 / scale, halfHeight: 422 / scale,
                                        scale: scale, tileSize: 1280, maxZoom: 5)!
            let first = view.cells.first!
            precondition(first.z == zoom && first.x == 1 << (zoom - 1) && first.y == first.x)
            precondition(Set(view.cells).count == view.cells.count)
            for cell in view.cells {
                let uv = cell.uvRect(in: .root)
                precondition(uv.x == Float(cell.x) * uv.z && uv.y == Float(cell.y) * uv.w)
                precondition(cell.uvRect(in: cell) == SIMD4<Float>(0, 0, 1, 1))
            }
        }
        let child = Cell(z: 4, x: 11, y: 6)
        precondition(child.uvRect(in: child.parent!) == SIMD4<Float>(0.5, 0, 0.5, 0.5))
        var demand = ReliefTileDemand()
        precondition(demand.replace(with: [20, 21, 22]))
        let stale = demand.next()!
        precondition(!demand.replace(with: [4, 3]) && !demand.needs(stale))
        precondition(!demand.finish(stale))
        let old = demand.next()!
        precondition(old.key == 4 && !demand.replace(with: [4, 5]))
        demand.invalidate()
        precondition(!demand.replace(with: [4]) && !demand.finish(old))
        let fresh = demand.next()!
        precondition(fresh.key == old.key && fresh.generation != old.generation)
        precondition(demand.finish(fresh) && demand.next() == nil)
        print("ReliefTile678 PASS: 1.6/4.8/13x, center priority, UVs, reversal, remount")
    }
}
