import Foundation

enum ScaleAdaptiveCombatBudget {
    enum Kind: Int { case breakthrough, siege, retreat, outcome, contact }

    struct Candidate {
        let index: Int
        let kind: Kind
        let point: CGPoint
    }

    private struct CellKey: Hashable { let col: Double; let row: Double }
    private struct CellKindKey: Hashable { let cell: CellKey; let kind: Kind }

    private static let nearScale = 1.75, cellKindCap = 2

    static func order(_ items: [Candidate], viewport: CGSize, scale: Double, highLoad: Bool) -> [Int] {
        let width = Double(viewport.width), height = Double(viewport.height)
        guard !items.isEmpty, width.isFinite, height.isFinite, width > 0, height > 0,
              scale.isFinite, scale > 0 else { return [] }

        func validPoint(_ p: CGPoint) -> (Double, Double)? {
            let x = Double(p.x), y = Double(p.y)
            return x.isFinite && y.isFinite && x >= 0 && x <= width && y >= 0 && y <= height ? (x, y) : nil
        }

        if scale >= nearScale { return items.compactMap { validPoint($0.point) == nil ? nil : $0.index } }

        let cellW = highLoad ? 124.0 : 96.0, cellH = highLoad ? 88.0 : 68.0
        let maxCol = max(0.0, (width / cellW).rounded(.up) - 1.0)
        let maxRow = max(0.0, (height / cellH).rounded(.up) - 1.0)
        var groups = Array(repeating: [(index: Int, cell: CellKey)](), count: 5)
        var cellKindCounts: [CellKindKey: Int] = [:]
        var keptCount = 0

        for item in items {
            guard let (x, y) = validPoint(item.point) else { continue }
            let col = min((x / cellW).rounded(.down), maxCol) + 0
            let row = min((y / cellH).rounded(.down), maxRow) + 0
            let cell = CellKey(col: col, row: row)
            if item.kind != .breakthrough {
                let key = CellKindKey(cell: cell, kind: item.kind)
                let count = cellKindCounts[key, default: 0]
                if count >= cellKindCap { continue }
                cellKindCounts[key] = count + 1
            }
            groups[item.kind.rawValue].append((item.index, cell))
            keptCount += 1
        }

        guard keptCount > 0 else { return [] }
        var ordered: [Int] = []
        ordered.reserveCapacity(keptCount)
        var occupied: Set<CellKey> = []
        var leftovers = Array(repeating: [Int](), count: 5)

        for kind in 0..<3 where !groups[kind].isEmpty {
            let first = groups[kind][0]
            ordered.append(first.index)
            occupied.insert(first.cell)
        }

        func spread(_ kinds: Range<Int>) {
            for kind in kinds {
                for entry in groups[kind].dropFirst(kind < 3 ? 1 : 0) {
                    if occupied.insert(entry.cell).inserted { ordered.append(entry.index) }
                    else { leftovers[kind].append(entry.index) }
                }
            }
        }

        spread(0..<3)
        ordered.append(contentsOf: leftovers[0])
        spread(3..<5)

        let maxLeftover = leftovers[1..<5].reduce(0) { max($0, $1.count) }
        for offset in 0..<maxLeftover {
            for kind in 1..<5 where offset < leftovers[kind].count {
                ordered.append(leftovers[kind][offset])
            }
        }
        return ordered
    }
}
