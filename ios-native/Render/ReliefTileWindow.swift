import Foundation

/// Visible LGTR cells, independent of the Metal device. The camera's half extents already
/// include rotation and tilt. Visit the focal point first, including at a map edge.
struct ReliefTileWindow {
    struct Cell: Hashable {
        let z: Int, x: Int, y: Int
        static let root = Cell(z: 0, x: 0, y: 0)
        var key: UInt64 { (UInt64(z) << 32) | (UInt64(x) << 16) | UInt64(y) }
        var parent: Cell? { z > 0 ? Cell(z: z - 1, x: x >> 1, y: y >> 1) : nil }

        /// Restrict an ancestor texture to the exact unfinished child. Drawing a whole
        /// translucent parent would also darken its already-loaded siblings.
        func uvRect(in source: Cell) -> SIMD4<Float> {
            let span = 1 << (z - source.z)
            let unit = 1 / Float(span)
            return SIMD4(Float(x - source.x * span) * unit, Float(y - source.y * span) * unit, unit, unit)
        }
    }

    let width: Double, height: Double
    let cells: [Cell]

    init?(mapWidth: Double, mapHeight: Double, centerX: Double, centerY: Double,
          halfWidth: Double, halfHeight: Double, scale: Double, tileSize: Int, maxZoom: Int) {
        guard mapWidth.isFinite, mapHeight.isFinite, mapWidth > 1, mapHeight > 1,
              centerX.isFinite, centerY.isFinite, halfWidth.isFinite, halfHeight.isFinite,
              halfWidth > 0, halfHeight > 0, scale.isFinite, scale > 1e-4 else { return nil }
        let x0 = max(0, centerX - halfWidth), x1 = min(mapWidth, centerX + halfWidth)
        let y0 = max(0, centerY - halfHeight), y1 = min(mapHeight, centerY + halfHeight)
        guard x1 > x0, y1 > y0 else { return nil }
        let desired = max(1, min(1024, mapWidth * scale / Double(max(128, tileSize))))
        let z = max(0, min(10, maxZoom, Int(ceil(log2(desired)))))
        let grid = 1 << z
        let w = mapWidth / Double(grid), h = mapHeight / Double(grid)
        let xs = Int(floor(x0 / w))..<min(grid, Int(ceil(x1 / w)))
        let ys = Int(floor(y0 / h))..<min(grid, Int(ceil(y1 / h)))
        // Leave the built-in ground visible on malformed or extreme archive geometry.
        guard !xs.isEmpty, !ys.isEmpty, xs.count * ys.count <= 1024 else { return nil }
        var order = [Cell]()
        order.reserveCapacity(xs.count * ys.count)
        for y in ys {
            for x in xs { order.append(Cell(z: z, x: x, y: y)) }
        }
        func distance(_ c: Cell) -> Double {
            let dx = (Double(c.x) + 0.5) * w - centerX, dy = (Double(c.y) + 0.5) * h - centerY
            return dx * dx + dy * dy
        }
        order.sort { distance($0) < distance($1) }
        width = w
        height = h
        cells = order
    }
}

/// One serial decoder. Each frame replaces all queued requests, including on reversal.
/// The active JPEG can finish only if the same mounted archive still needs its tile.
struct ReliefTileDemand {
    struct Ticket: Equatable {
        let generation: UInt64
        let key: UInt64
    }
    private(set) var generation: UInt64 = 0
    private var pending = [UInt64]()
    private var active: Ticket?
    private var activeWanted = false
    private var draining = false

    /// Input is unique and ordered from first to last. Return true to start a worker.
    mutating func replace(with keys: [UInt64]) -> Bool {
        pending.removeAll(keepingCapacity: true)
        activeWanted = false
        for key in keys.reversed() {
            if active?.key == key { activeWanted = true }
            else { pending.append(key) }
        }
        guard !draining, !pending.isEmpty else { return false }
        draining = true
        return true
    }

    mutating func next() -> Ticket? {
        guard let key = pending.popLast() else { draining = false; return nil }
        let ticket = Ticket(generation: generation, key: key)
        active = ticket
        activeWanted = true
        return ticket
    }

    func needs(_ ticket: Ticket) -> Bool { active == ticket && activeWanted }

    mutating func finish(_ ticket: Ticket) -> Bool {
        guard active == ticket else { return false }
        active = nil
        return activeWanted
    }

    mutating func invalidate() {
        generation &+= 1
        pending.removeAll(keepingCapacity: true)
        active = nil
        activeWanted = false
        // A scheduled worker owns the drain until next() sees an empty queue.
    }
}
