import Foundation
#if canImport(LieguojiCore)
import LieguojiCore
#endif

/// Check only the incoming value. Nothing in this pass depends on, or writes to, the active world.
struct WorkshopInspection: Sendable {
    private(set) var errors: [String] = []
    private(set) var warnings: [String] = []
    var details: String { (errors + warnings).prefix(8).joined(separator: "\n") }
    private mutating func block(_ text: String) { if errors.count < 16 { errors.append(text) } }
    private mutating func warn(_ text: String) { if warnings.count < 16 { warnings.append(text) } }

    init(_ sc: HistoricalScenario, meshCount: Int? = nil) {
        if sc.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sc.title.isEmpty {
            block("剧本编号或标题为空，请填写后重新导入。")
        }
        guard (-100_000...100_000).contains(sc.year), (1...12).contains(sc.startMonth ?? 1), (1...31).contains(sc.startDay ?? 1)
        else { block("开局日期超出支持范围，请检查年、月、日。"); return }
        guard (1...127).contains(sc.nations.count), (1...250_000).contains(sc.provinceCount)
        else { block("国家或州郡数量超出可用范围，请调整后再导入。"); return }
        // Existing custom exports use either 0...100 canvas units or signed geographic coordinates.
        let allowedLatitude: ClosedRange<Double> = sc.region == .custom ? -90...100 : -90...90
        var ids = Set<String>()
        var rulers = [String: String]()
        var capitals = [String: String]()
        for (i, nation) in sc.nations.enumerated() {
            let item = "第 \(i + 1) 国「\(nation.name)」"
            if nation.id.isEmpty || !ids.insert(nation.id).inserted {
                block("\(item) 的编号为空或重复，请给每个国家独立编号。")
            }
            let ruler = nation.rulerName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !ruler.isEmpty, let other = rulers.updateValue(nation.name, forKey: ruler) {
                warn("\(item) 与「\(other)」君主同名「\(ruler)」，请确认是否为同一角色。")
            }
            let lon = nation.capitalLon, lat = nation.capitalLat
            guard lon.isFinite, lat.isFinite, (-180...360).contains(lon), allowedLatitude.contains(lat) else {
                block("\(item) 都城坐标无效，请重新定位。"); continue
            }
            if let owner = capitals.updateValue(nation.name, forKey: "\(lon),\(lat)") {
                warn("\(item) 与「\(owner)」共用都城坐标，请确认归属。")
            }
            if nation.capitalName.isEmpty { warn("\(item) 都城缺少名称，可在校准页补填。") }
            for a in nation.anchors where !a.lon.isFinite || !a.lat.isFinite || !(-180...360).contains(a.lon) || !allowedLatitude.contains(a.lat) {
                block("\(item) 的「\(a.provinceName)」坐标无效，请调整地理锚点。")
            }
        }
        for (i, war) in sc.openingWars.enumerated() where !ids.contains(war.attackerId) ||
            !ids.contains(war.defenderId) || war.attackerId == war.defenderId {
            block("开局战事 \(i + 1) 引用错误「\(war.attackerId) → \(war.defenderId)」，请更正双方国家编号。")
        }
        for group in sc.openingAlliances {
            for missing in group.memberIds where !ids.contains(missing) {
                block("同盟「\(group.name)」缺少成员 \(missing)，请移除失效引用。")
            }
        }
        for relation in sc.openingVassals ?? [] where !ids.contains(relation.overlordId) ||
            !ids.contains(relation.vassalId) || relation.overlordId == relation.vassalId {
            block("宗属关系 \(relation.overlordId) → \(relation.vassalId) 无效，请检查双方编号。")
        }
        if let encoded = sc.customHeightsBase64 {
            if let heights = HistoricalScenario.decodeHeights(encoded, expectedCount: 0) {
                if let cells = sc.customProvinceCells, cells.count != heights.count {
                    block("手绘州界与高程格数不一致，请用同一网格重新导出。")
                }
                if let meshCount, meshCount != heights.count {
                    warn("高程为 \(heights.count) 格，当前为 \(meshCount) 格。请先选择匹配的地图精度，以免回退到底图。")
                }
                if heights.lazy.filter({ $0 >= 20 }).prefix(sc.nations.count * 4).count < sc.nations.count * 4 {
                    block("陆地不足以安置所有国家，请扩大陆地或减少国家数。")
                }
            } else { block("缺少可解码的高程资源，请重新导出地图。") }
        }
        if let cells = sc.customProvinceCells {
            if cells.count > 250_000 || cells.contains(where: { $0 < -1 || $0 >= 250_000 }) {
                block("州界包含非法编号，请整理边界后再导出。")
            }
        }
        if sc.customOwnerGridBase64 != nil || sc.customOwnerGridW != nil || sc.customOwnerGridH != nil {
            guard let width = sc.customOwnerGridW, let height = sc.customOwnerGridH,
                  Self.validShape(width, height), let encoded = sc.customOwnerGridBase64,
                  let grid = HistoricalScenario.decodeOwnerGrid(encoded, expectedCount: width * height) else {
                block("缺失归属栅格或尺寸错误，请重新导出原图。"); return
            }
            if let bad = grid.firstIndex(where: { $0 < -2 || Int($0) >= sc.nations.count }) {
                block("第 \(bad / width + 1) 行第 \(bad % width + 1) 列引用不存在的国家，请重新着色。")
                return
            }
            checkGeography(sc, width, height, grid)
        }
    }

    static func validShape(_ width: Int, _ height: Int) -> Bool {
        (8...8192).contains(width) && (8...8192).contains(height) && width * height <= 16_777_216
    }

    private mutating func checkGeography(_ sc: HistoricalScenario, _ width: Int, _ height: Int, _ grid: [Int16]) {
        let region = sc.region
        func locate(_ lon: Double, _ lat: Double) -> Int? {
            let nx = (lon - region.lonMin) / (region.lonMax - region.lonMin)
            let ny = (region.latMax - lat) / (region.latMax - region.latMin)
            guard (0...1).contains(nx), (0...1).contains(ny) else { return nil }
            return min(height - 1, Int(ny * Double(height))) * width + min(width - 1, Int(nx * Double(width)))
        }
        var capitals = [Int?]()
        for (owner, nation) in sc.nations.enumerated() {
            let capital = locate(nation.capitalLon, nation.capitalLat)
            capitals.append(capital)
            if capital.map({ Int(grid[$0]) == owner }) != true {
                warn("「\(nation.name)」都城「\(nation.capitalName)」未落在本国色块内，建议重定位。")
            }
            for point in nation.anchors where point.provinceName.contains("港") || point.provinceName.lowercased().contains("port") {
                guard let cell = locate(point.lon, point.lat) else {
                    warn("港口「\(point.provinceName)」超出地图范围，请调整锚点。"); continue
                }
                let x = cell % width, y = cell / width
                var water = false, land = false
                for py in max(0, y - 2)...min(height - 1, y + 2) {
                    for px in max(0, x - 2)...min(width - 1, x + 2) {
                        let mark = grid[py * width + px]
                        water = water || mark == -1
                        land = land || Int(mark) == owner
                    }
                }
                if !water || !land { warn("港口「\(point.provinceName)」附近缺少本国陆地或水域，请移至岸线。") }
            }
        }
        // A disconnected island can be intentional. Report it as a warning, never reject archipelagos.
        var visited = [Bool](repeating: false, count: grid.count)
        var queue = [Int32]()
        for (i, capital) in capitals.enumerated() {
            if let start = capital, Int(grid[start]) == i { visited[start] = true; queue.append(Int32(start)) }
        }
        var head = 0
        while head < queue.count {
            if head & 0x3fff == 0 && Task.isCancelled { return }
            let i = Int(queue[head])
            head += 1
            let column = i % width
            func visit(_ j: Int) {
                if !visited[j], grid[j] == grid[i] { visited[j] = true; queue.append(Int32(j)) }
            }
            if column > 0 { visit(i - 1) }
            if column + 1 < width { visit(i + 1) }
            if i >= width { visit(i - width) }
            if i < grid.count - width { visit(i + width) }
        }
        var seen = Set<Int>()
        for (i, mark) in grid.enumerated() where mark >= 0 && !visited[i] {
            let owner = Int(mark)
            if seen.insert(owner).inserted, let capital = capitals[owner], grid[capital] == mark {
                warn("「\(sc.nations[owner].name)」第 \(i / width + 1) 行第 \(i % width + 1) 列无本国陆路通往首都，请确认岛屿或飞地。")
            }
        }
    }
}
