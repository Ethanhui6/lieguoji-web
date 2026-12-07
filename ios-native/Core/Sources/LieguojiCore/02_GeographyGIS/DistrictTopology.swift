import Foundation

/// v38.6.1（第四战役 M2）：可编辑行省大区 / 战区编组引擎（Districts & Theaters）。
/// - 支持玩家将任意若干州郡划为命名大区（如「关中」「江南」「东北」「西线战区」），支持跨国地理大区或国内行政/战区编组；
/// - 实时自动汇总大区人口、工业产能 IC、驻军总兵力、主流文化、各国实控占比与拓扑连通性；
/// - 支持将现役军团直接绑定到指定大区/战区并设定战区方针（均衡 / 矛头突击 / 要塞固守 / 敌后守备），持久化于 `r.regimes.districts`。
public enum DistrictTopology {

    public enum TheaterDoctrine: String, Codable, CaseIterable, Sendable, Identifiable {
        case balanced   = "balanced"
        case spearhead  = "spearhead"
        case fortress   = "fortress"
        case garrison   = "garrison"

        public var id: String { rawValue }
        public var label: String {
            switch self {
            case .balanced:  return "攻守均衡"
            case .spearhead: return "主攻矛头"
            case .fortress:  return "要塞固守"
            case .garrison:  return "后方守备"
            }
        }
    }

    public struct District: Codable, Sendable, Equatable, Identifiable {
        public let id: String
        public var name: String
        public var colorHex: String
        public var provinceIds: [String]
        public var ownerHintNationId: String?
        public var doctrine: TheaterDoctrine
        public var assignedArmyIds: [String]

        public init(
            id: String,
            name: String,
            colorHex: String = "#3B6E8C",
            provinceIds: [String] = [],
            ownerHintNationId: String? = nil,
            doctrine: TheaterDoctrine = .balanced,
            assignedArmyIds: [String] = []
        ) {
            self.id = id
            let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            self.name = clean.isEmpty ? "新建大区" : String(clean.prefix(20))
            self.colorHex = DistrictTopology.sanitizeHex(colorHex)
            self.provinceIds = Array(Set(provinceIds.filter { !$0.isEmpty })).sorted()
            self.ownerHintNationId = ownerHintNationId?.isEmpty == true ? nil : ownerHintNationId
            self.doctrine = doctrine
            self.assignedArmyIds = Array(Set(assignedArmyIds.filter { !$0.isEmpty })).sorted()
        }
    }

    public struct DistrictStats: Sendable, Equatable {
        public let districtId: String
        public let name: String
        public let provinceCount: Int
        public let totalPopulation: Int
        public let totalIndustryIC: Double
        public let stationedTroops: Int
        public let assignedArmiesCount: Int
        public let dominantNationId: String?
        public let dominantNationShare: Double
        public let dominantCulture: String?
        public let ownerCounts: [String: Int]
        public let isContiguous: Bool
    }

    private static let palette: [String] = [
        "#3B6E8C", "#A6342A", "#4A7C59", "#B8860B", "#6B4C7A", "#2E7D7B", "#B55D3C", "#4E5D8C"
    ]

    private static func sanitizeHex(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.hasPrefix("#"), s.count == 7 else { return "#3B6E8C" }
        let hex = Set("0123456789abcdefABCDEF")
        return s.dropFirst().allSatisfy({ hex.contains($0) }) ? s.uppercased() : "#3B6E8C"
    }

    private static func ensureStore(_ r: JS) -> JS? {
        guard !r.regimes.isNull else { return nil }
        if r.regimes.districts.isNull { r.regimes.districts = .object() }
        return r.regimes.districts
    }

    private static func encode(_ d: District) -> JS {
        let o = JS.object()
        o.id = JS(d.id)
        o.name = JS(d.name)
        o.colorHex = JS(d.colorHex)
        o.provinceIds = .array(d.provinceIds.sorted().map(JS.init))
        o.ownerHintNationId = d.ownerHintNationId.map(JS.init) ?? .null
        o.doctrine = JS(d.doctrine.rawValue)
        o.assignedArmyIds = .array(d.assignedArmyIds.sorted().map(JS.init))
        return o
    }

    private static func decode(_ js: JS) -> District? {
        guard let id = js.id.optionalString, !id.isEmpty else { return nil }
        let name = js.name.optionalString ?? id
        let color = js.colorHex.optionalString ?? "#3B6E8C"
        let pids = js.provinceIds.isArray ? js.provinceIds.asArray.compactMap(\.optionalString) : []
        let hint = js.ownerHintNationId.optionalString
        let doc = TheaterDoctrine(rawValue: js.doctrine.optionalString ?? "balanced") ?? .balanced
        let aids = js.assignedArmyIds.isArray ? js.assignedArmyIds.asArray.compactMap(\.optionalString) : []
        return District(id: id, name: name, colorHex: color, provinceIds: pids, ownerHintNationId: hint, doctrine: doc, assignedArmyIds: aids)
    }

    public static func all(_ r: JS) -> [District] {
        guard !r.regimes.isNull, !r.regimes.districts.isNull else { return [] }
        return r.regimes.districts.objectKeys.sorted().compactMap { decode(r.regimes.districts[$0]) }
    }

    public static func get(_ r: JS, id: String) -> District? {
        guard !r.regimes.isNull, !r.regimes.districts.isNull else { return nil }
        return decode(r.regimes.districts[id])
    }

    /// 创建或更新一个大区（自动保持每个州最多归属一个大区，避免重叠冲突）。
    @discardableResult
    public static func upsert(_ r: JS, district: District, exclusiveProvinces: Bool = true) -> Bool {
        guard !district.id.isEmpty, let store = ensureStore(r) else { return false }
        let claimed = Set(district.provinceIds)
        if exclusiveProvinces && !claimed.isEmpty {
            for key in store.objectKeys.sorted() where key != district.id {
                if var other = decode(store[key]) {
                    let filtered = other.provinceIds.filter { !claimed.contains($0) }
                    if filtered.count != other.provinceIds.count {
                        other.provinceIds = filtered
                        store[key] = encode(other)
                    }
                }
            }
        }
        store[district.id] = encode(district)
        return true
    }

    public static func delete(_ r: JS, id: String) {
        guard !r.regimes.isNull, !r.regimes.districts.isNull else { return }
        r.regimes.districts.delete(id)
    }

    /// 涂画单个州郡进指定大区（自动从旧大区迁出）。
    @discardableResult
    public static func paintProvince(_ r: JS, provinceId: String, into districtId: String) -> Bool {
        guard !provinceId.isEmpty, var target = get(r, id: districtId) else { return false }
        if !target.provinceIds.contains(provinceId) {
            target.provinceIds.append(provinceId)
            target.provinceIds.sort()
        }
        return upsert(r, district: target, exclusiveProvinces: true)
    }

    /// 将州郡从当前所属大区擦除。
    public static func eraseProvince(_ r: JS, provinceId: String) {
        guard !r.regimes.isNull, !r.regimes.districts.isNull else { return }
        for key in r.regimes.districts.objectKeys.sorted() {
            if var d = decode(r.regimes.districts[key]), d.provinceIds.contains(provinceId) {
                d.provinceIds.removeAll { $0 == provinceId }
                r.regimes.districts[key] = encode(d)
            }
        }
    }

    /// 将现役军团绑定至指定战区大区（自动从原战区解绑）。
    @discardableResult
    public static func bindArmy(_ r: JS, armyId: String, to districtId: String) -> Bool {
        guard !armyId.isEmpty, let store = ensureStore(r), var target = get(r, id: districtId) else { return false }
        for key in store.objectKeys.sorted() where key != districtId {
            if var other = decode(store[key]), other.assignedArmyIds.contains(armyId) {
                other.assignedArmyIds.removeAll { $0 == armyId }
                store[key] = encode(other)
            }
        }
        if !target.assignedArmyIds.contains(armyId) {
            target.assignedArmyIds.append(armyId)
            target.assignedArmyIds.sort()
        }
        store[districtId] = encode(target)
        return true
    }

    /// 按州 ID 快速反查所属大区 ID。
    public static func districtIdByProvince(_ r: JS) -> [String: String] {
        var map = [String: String]()
        for d in all(r) {
            for pid in d.provinceIds { map[pid] = d.id }
        }
        return map
    }

    /// 自动为指定国家按地理方位（中枢/东/西/南/北）生成初始战区大区，便于玩家一键起手后再微调。
    @discardableResult
    public static func autoPartitionNation(_ r: JS, nationId: String, maxDistricts: Int = 4) -> [District] {
        let owned = r.world.provinces.asArray.filter { $0.fieldString("controller") == nationId }
        guard !owned.isEmpty else { return [] }
        let nationName = r.world.nations.asArray.first(where: { $0.fieldString("id") == nationId })?.name.optionalString ?? nationId
        let k = max(1, min(maxDistricts, owned.count >= 16 ? 4 : (owned.count >= 6 ? 2 : 1)))
        if k == 1 {
            let d = District(
                id: "dist_\(nationId)_core",
                name: "\(nationName)本土大区",
                colorHex: palette[0],
                provinceIds: owned.map { $0.fieldString("id") },
                ownerHintNationId: nationId
            )
            upsert(r, district: d, exclusiveProvinces: true)
            return [d]
        }
        let cx = owned.reduce(0.0) { $0 + $1.center.x.asNumber } / Double(owned.count)
        let cy = owned.reduce(0.0) { $0 + $1.center.y.asNumber } / Double(owned.count)
        var buckets = Array(repeating: [String](), count: k)
        for p in owned {
            let pid = p.fieldString("id")
            let dx = p.center.x.asNumber - cx
            let dy = p.center.y.asNumber - cy
            let idx: Int
            if k == 2 {
                idx = dx >= 0 ? 0 : 1
            } else {
                // 0: 东北/东, 1: 东南/南, 2: 西南/西, 3: 西北/北
                if dx >= 0 && dy < 0 { idx = 0 }
                else if dx >= 0 && dy >= 0 { idx = 1 }
                else if dx < 0 && dy >= 0 { idx = 2 }
                else { idx = 3 }
            }
            buckets[idx].append(pid)
        }
        let labels2 = ["东路战区", "西路战区"]
        let labels4 = ["东路大区", "南路大区", "西路大区", "北路大区"]
        var created = [District]()
        for i in 0..<k where !buckets[i].isEmpty {
            let suffix = k == 2 ? labels2[i] : labels4[i]
            let d = District(
                id: "dist_\(nationId)_\(i)",
                name: "\(nationName)\(suffix)",
                colorHex: palette[i % palette.count],
                provinceIds: buckets[i],
                ownerHintNationId: nationId,
                doctrine: i == 0 ? .spearhead : .balanced
            )
            upsert(r, district: d, exclusiveProvinces: true)
            created.append(d)
        }
        return created
    }

    /// 实时计算单个大区的综合统计（人口、工业 IC、驻军、主流国/文化、连通性）。
    public static func evaluateStats(_ r: JS, district: District) -> DistrictStats {
        let pSet = Set(district.provinceIds)
        guard !pSet.isEmpty else {
            return DistrictStats(
                districtId: district.id, name: district.name, provinceCount: 0,
                totalPopulation: 0, totalIndustryIC: 0, stationedTroops: 0,
                assignedArmiesCount: district.assignedArmyIds.count,
                dominantNationId: nil, dominantNationShare: 0, dominantCulture: nil,
                ownerCounts: [:], isContiguous: true
            )
        }

        var popByPid = [String: Double]()
        if !r.world.statecraft.isNull && !r.world.statecraft.provinces.isNull {
            for sp in r.world.statecraft.provinces.asArray {
                let pid = sp.fieldString("provinceId")
                if pSet.contains(pid) { popByPid[pid] = max(0, sp.fieldNumber("population")) }
            }
        }

        var ownerCounts = [String: Int]()
        var culturePop = [String: Double]()
        var neighbors = [String: [String]]()
        var totalPop = 0.0
        var totalIC = 0.0
        var validPids = [String]()
        for p in r.world.provinces.asArray {
            let pid = p.fieldString("id")
            guard pSet.contains(pid) else { continue }
            validPids.append(pid)
            let ctrl = p.fieldString("controller")
            if !ctrl.isEmpty { ownerCounts[ctrl, default: 0] += 1 }
            let pop = popByPid[pid] ?? max(0, p.population.optionalNumber ?? 0)
            totalPop += pop
            let cult = p.cultureId.optionalString
                ?? (r.civilization.isNull ? nil : r.civilization.nations[ctrl].cultureId.optionalString)
                ?? ""
            if !cult.isEmpty { culturePop[cult, default: 0] += max(1.0, pop) }
            let dev = max(1.0, p.development.optionalNumber ?? 1.0)
            totalIC += dev * 1.2 + pop / 25_000.0
            let nbs = p.neighbors.isArray ? p.neighbors.asArray.compactMap(\.optionalString).filter { pSet.contains($0) } : []
            neighbors[pid] = nbs
        }

        var troops = 0.0
        var liveAssigned = 0
        let assignedSet = Set(district.assignedArmyIds)
        for a in r.world.armies.asArray where a.fieldNumber("troops") > 0 && a.fieldString("status") != "destroyed" {
            let aid = a.fieldString("id")
            if assignedSet.contains(aid) { liveAssigned += 1 }
            if pSet.contains(a.fieldString("provinceId")) {
                troops += a.fieldNumber("troops")
            }
        }

        let topOwner = ownerCounts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.first
        let topCulture = culturePop.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.first?.key

        // BFS 校验大区地理连通性
        var contiguous = true
        if let start = validPids.first, validPids.count > 1 {
            var visited: Set<String> = [start]
            var queue = [start]
            var head = 0
            while head < queue.count {
                let cur = queue[head]; head += 1
                for nb in neighbors[cur] ?? [] where visited.insert(nb).inserted {
                    queue.append(nb)
                }
            }
            contiguous = (visited.count == validPids.count)
        }

        return DistrictStats(
            districtId: district.id,
            name: district.name,
            provinceCount: validPids.count,
            totalPopulation: Int(totalPop.rounded()),
            totalIndustryIC: (totalIC * 10.0).rounded() / 10.0,
            stationedTroops: Int(troops.rounded()),
            assignedArmiesCount: liveAssigned,
            dominantNationId: topOwner?.key,
            dominantNationShare: validPids.isEmpty ? 0 : Double(topOwner?.value ?? 0) / Double(validPids.count),
            dominantCulture: topCulture,
            ownerCounts: ownerCounts,
            isContiguous: contiguous
        )
    }

    public static func exportJSON(_ r: JS) throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .prettyPrinted]
        return try enc.encode(all(r))
    }

    @discardableResult
    public static func importJSON(_ r: JS, data: Data) throws -> Int {
        let decoded = try JSONDecoder().decode([District].self, from: data)
        var cnt = 0
        for d in decoded {
            if upsert(r, district: d, exclusiveProvinces: true) { cnt += 1 }
        }
        return cnt
    }
}
