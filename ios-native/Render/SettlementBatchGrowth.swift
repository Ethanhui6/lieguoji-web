import Foundation

/// A renderer owns this lookup. The immutable meshes may be shared by several renderers.
/// Never round the growth factor: picking, labels and the depth pass use the same city.
struct SettlementBatchGrowth {
    typealias City = SettlementLayout.Instance

    // Match the three float4s read by the palace and study shaders, 64 * 48 <= 4096.
    struct Placement: Equatable {
        var scene: SIMD4<Float>
        let basis: SIMD4<Float> // cosine, sine, signed mirror, height scale
        // w >= 1 for buildings (xy = world slope), 0 for waterfront (xy = translation).
        var offset = SIMD4<Float>(0, 0, 1, 0)
    }

    private struct Row {
        let city: Int
        let slot: Int
        let index: Int
    }
    private var buildings = [Row]()
    private var precincts = [Row]()
    private var quays = [Row]()
    private var laneRows = [SIMD4<Int>]()
    private var indexed = false

    mutating func invalidate() {
        indexed = false
        buildings.removeAll(keepingCapacity: true)
        precincts.removeAll(keepingCapacity: true)
        quays.removeAll(keepingCapacity: true)
        laneRows.removeAll(keepingCapacity: true)
    }

    // Capture the actual row order after the mirror sort, only when growth first needs it.
    // Coincident centres cannot be disambiguated and retain the full path.
    private mutating func index(_ items: [City], batches: [[Placement]], slots: [Int],
                                districts: [[Placement]], districtSlots: [Int], firstLane: Int) -> Bool {
        var byCenter = [SIMD2<Float>: Int](minimumCapacity: items.count)
        for (i, item) in items.enumerated() {
            guard byCenter.updateValue(i, forKey: item.center) == nil else { return false }
        }
        for slot in slots {
            for (j, p) in batches[slot].enumerated() {
                guard let i = byCenter[SIMD2(p.scene.x, p.scene.y)] else { return false }
                let row = Row(city: i, slot: slot, index: j)
                if p.offset.w != 0 {
                    buildings.append(row)
                } else if slot < firstLane {
                    quays.append(row)
                } else {
                    if laneRows.isEmpty { laneRows = Array(repeating: SIMD4(repeating: -1), count: items.count) }
                    let part = slot - firstLane - (items[i].shape == 2 ? 4 : 0)
                    guard (0..<4).contains(part), laneRows[i][part] == -1 else { return false }
                    laneRows[i][part] = j
                }
            }
        }
        for slot in districtSlots {
            for (j, p) in districts[slot].enumerated() {
                guard let i = byCenter[SIMD2(p.scene.x, p.scene.y)] else { return false }
                precincts.append(Row(city: i, slot: slot, index: j))
            }
        }
        indexed = true
        return true
    }

    /// Called for a changed list with unchanged era and no market entrances.
    /// A false return must immediately rebuild all rows, including any changed lane topology.
    mutating func refresh(from previous: [City], to items: [City],
                          batches: inout [[Placement]], slots: [Int],
                          districts: inout [[Placement]], districtSlots: [Int], firstLane: Int) -> Bool {
        guard !previous.isEmpty, previous.count == items.count, items.count <= 64 else { return false }
        var changed: UInt64 = 0
        for i in items.indices {
            let a = previous[i], b = items[i]
            guard a.city == b.city, a.province == b.province, a.anchor == b.anchor, a.center == b.center,
                  a.shape == b.shape, a.detailed == b.detailed, a.bank == b.bank, a.variation == b.variation,
                  a.grade == b.grade, a.medium == b.medium, a.alternateWard == b.alternateWard,
                  a.alternateQuay == b.alternateQuay, a.frontageDirection == b.frontageDirection,
                  a.frontageKind == b.frontageKind, a.displayOnly == b.displayOnly, a.mainStreet == b.mainStreet
            else { return false }
            if a.factor != b.factor { changed |= 1 << i }
        }
        guard indexed || index(items, batches: batches, slots: slots,
                               districts: districts, districtSlots: districtSlots, firstLane: firstLane)
        else { return false }

        for row in quays where changed & (1 << row.city) != 0 {
            let item = items[row.city]
            guard let bank = item.bank else { return false }
            let size = item.factor * bank.quayScale
            batches[row.slot][row.index].scene.w = size
            let old = laneRows.isEmpty ? SIMD4<Int>(repeating: -1) : laneRows[row.city]
            let base = firstLane + (item.shape == 2 ? 4 : 0)
            var remaining = old
            var inserted = false
            Self.walk(item, bank: bank, size: size) { part, placement in
                guard old[part] >= 0 else { inserted = true; return }
                batches[base + part][old[part]] = placement
                remaining[part] = -1
            }
            if inserted || remaining != SIMD4(repeating: -1) { return false }
        }
        for row in buildings where changed & (1 << row.city) != 0 {
            batches[row.slot][row.index].scene.w = items[row.city].factor
        }
        for row in precincts where changed & (1 << row.city) != 0 {
            districts[row.slot][row.index].scene.w = items[row.city].factor
        }
        return true
    }

    /// Both paths move the walk to the current street and pier. Turns can appear or vanish.
    static func walk(_ item: City, bank: SettlementLayout.Bank, size: Float,
                     emit: (Int, Placement) -> Void) {
        let lane = item.quayWalk(to: bank)
        func pave(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ part: Int) {
            let vector = b-a, length = hypot(vector.x, vector.y)
            guard length > 0.001 else { return }
            let along = vector / length, start = a-item.center-along*(size*0.09)
            emit(part, Placement(scene: SIMD4(item.center.x, item.center.y, 0, size),
                                 basis: SIMD4(along.y, -along.x, 1, 1),
                                 offset: SIMD4(start.x, start.y, length/size+0.18, 0)))
        }
        pave(lane.start, lane.near, 0)
        pave(lane.near, lane.mid, 1)
        pave(lane.mid, lane.far, 2)
        pave(lane.far, lane.end, 3)
    }
}
