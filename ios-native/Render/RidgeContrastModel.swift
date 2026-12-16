/// 43.0.9 地形烘焙宽尺度山脊对比策略模型。
///
/// 在地形高程烘焙阶段为更宽尺度的坡度与脊谷采样提供半径计算，
/// 并在脏瓦片局部重烘焙时按像素影响范围向外扩展受影响的邻接瓦片编号。
enum RidgeContrastModel {
    /// 计算宽尺度山脊与脊谷采样的像素半径。
    ///
    /// 按 `width / 160` 限制在 `3...12`，且不超过较短边减 1；
    /// 任一维度小于 2 像素或非法时返回 0。
    static func radius(width: Int, height: Int) -> Int {
        guard width >= 2, height >= 2 else { return 0 }
        let shortEdgeLimit = min(width, height) - 1
        let clamped = min(max(width / 160, 3), 12)
        return min(clamped, shortEdgeLimit)
    }

    /// 根据按行主序编号的脏瓦片列表，向外扩展 `ceil(reach / tileSize)` 圈（含四角），
    /// 返回去重并按升序排列的受影响瓦片编号。
    ///
    /// 非法网格尺寸返回空数组；负数或越界编号会被忽略；扩展范围按行列边界裁剪以防跨行绕回，
    /// 仅围绕有效脏瓦片展开局部邻区，并对行列运算做整数溢出防护。
    static func affectedTiles(
        indices: [Int],
        columns: Int,
        rows: Int,
        tileSize: Int,
        reach: Int
    ) -> [Int] {
        guard columns > 0, rows > 0, tileSize > 0, !indices.isEmpty else {
            return []
        }

        let ring = reach > 0 ? ((reach - 1) / tileSize + 1) : 0
        if ring == 0 {
            var uniqueValid: Set<Int> = []
            uniqueValid.reserveCapacity(indices.count)
            for index in indices {
                guard index >= 0, index / columns < rows else { continue }
                uniqueValid.insert(index)
            }
            return uniqueValid.sorted()
        }

        let maxColIndex = columns - 1
        let maxValidRow = min(rows - 1, Int.max / columns)

        var seenSources: Set<Int> = []
        seenSources.reserveCapacity(indices.count)
        var spansByRow: [Int: [(start: Int, end: Int)]] = [:]

        for index in indices {
            guard index >= 0 else { continue }
            let row = index / columns
            guard row < rows else { continue }
            guard seenSources.insert(index).inserted else { continue }

            let col = index % columns
            let minCol = col > ring ? (col - ring) : 0
            let maxCol = (maxColIndex - col) > ring ? (col + ring) : maxColIndex
            let minRow = row > ring ? (row - ring) : 0
            let maxRow = (maxValidRow - row) > ring ? (row + ring) : maxValidRow

            for ny in minRow...maxRow {
                spansByRow[ny, default: []].append((start: minCol, end: maxCol))
            }
        }

        guard !spansByRow.isEmpty else { return [] }

        var result: [Int] = []
        let sortedRows = spansByRow.keys.sorted()

        for ny in sortedRows {
            let (rowBase, mulOverflow) = ny.multipliedReportingOverflow(by: columns)
            if mulOverflow { break }

            let maxRepresentableCol = Int.max - rowBase
            guard var spans = spansByRow[ny], !spans.isEmpty else { continue }
            if spans.count > 1 {
                spans.sort { lhs, rhs in
                    lhs.start < rhs.start || (lhs.start == rhs.start && lhs.end < rhs.end)
                }
            }

            var currentStart = spans[0].start
            var currentEnd = spans[0].end

            for span in spans.dropFirst() {
                if span.start <= currentEnd || span.start - 1 <= currentEnd {
                    if span.end > currentEnd {
                        currentEnd = span.end
                    }
                } else {
                    let cappedEnd = min(currentEnd, maxRepresentableCol)
                    if currentStart <= cappedEnd {
                        for col in currentStart...cappedEnd {
                            result.append(rowBase + col)
                        }
                    }
                    currentStart = span.start
                    currentEnd = span.end
                }
            }

            let cappedEnd = min(currentEnd, maxRepresentableCol)
            if currentStart <= cappedEnd {
                for col in currentStart...cappedEnd {
                    result.append(rowBase + col)
                }
            }
        }

        return result
    }
}
