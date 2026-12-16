import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// v38.5.2（Phase 3.3）三层通用战区智能大战略 AI（`TheaterCommandAI`）与触屏战线指挥模型：
/// 取代零散硬编码补丁，以统一军事学逻辑驱动所有历史与架空国家：
/// - **战略层（Strategic）**：识别敌我接壤战区、海陆前置条件（跨海先夺制海与制空）；
/// - **战区层（Theater — Frontline Planner）**：自动识别敌军马奇诺级超级要塞线（`def >= 6`）、山地咽喉与平原薄弱突破口；
///   - 对超级要塞线仅派 **少量步兵正面牵制**（绝不拿装甲集群硬撞送人头）；
///   - 集中装甲/骑兵/精锐高机动师于低防翼侧实施 **重点突破（Schwerpunkt）与钳形合围（Encirclement）**；
/// - **战术层（Tactical — Pocket Escape）**：实时监测己方陷入突出部即将被断供合围的军团，主动向后方高连通补给州有序后撤！
/// - **触屏指挥模型（`TouchBattlePlan`）**：为玩家提供 1/2/3/4 战区编组、单指勾画防线/进攻箭头与一键参谋托管的数据契约。
public enum TheaterCommandAI {

    public enum BorderClass: String, Codable, Sendable, Equatable {
        case openBreach     // 平原低防突破口（Schwerpunkt 首选）
        case riverCrossing  // 大河渡口
        case mountainChoke  // 山地咽喉
        case fortified      // 中等要塞（Lv.3.5–5.9）
        case superFortress  // 超级要塞线（Lv.6.0+，如马奇诺防线）
    }

    public struct ProvinceSnapshot: Sendable {
        public let index: Int
        public let ownerNationId: String
        public let defenseLevel: Double
        public let isMountain: Bool
        public let hasMajorRiver: Bool
        public let isCapital: Bool
        public let isPort: Bool
        public let supplied: Bool
        public let x: Double
        public let y: Double
        public let neighbors: [Int]
        public let enemyTroops: Double
        public let friendlyTroops: Double

        public init(
            index: Int,
            ownerNationId: String,
            defenseLevel: Double = 1.0,
            isMountain: Bool = false,
            hasMajorRiver: Bool = false,
            isCapital: Bool = false,
            isPort: Bool = false,
            supplied: Bool = true,
            x: Double,
            y: Double,
            neighbors: [Int],
            enemyTroops: Double = 0,
            friendlyTroops: Double = 0
        ) {
            self.index = index; self.ownerNationId = ownerNationId
            self.defenseLevel = defenseLevel; self.isMountain = isMountain
            self.hasMajorRiver = hasMajorRiver; self.isCapital = isCapital
            self.isPort = isPort; self.supplied = supplied
            self.x = x; self.y = y; self.neighbors = neighbors
            self.enemyTroops = enemyTroops; self.friendlyTroops = friendlyTroops
        }
    }

    public struct ArmySnapshot: Sendable, Equatable {
        public let id: String
        public let provinceIndex: Int
        public let troops: Double
        public let isFast: Bool      // 坦克/装甲/机械化/骑兵
        public let isArtillery: Bool // 攻城/炮兵
        public let morale: Double
        public let supplies: Double

        public init(id: String, provinceIndex: Int, troops: Double, isFast: Bool = false, isArtillery: Bool = false, morale: Double = 80, supplies: Double = 80) {
            self.id = id; self.provinceIndex = provinceIndex; self.troops = troops
            self.isFast = isFast; self.isArtillery = isArtillery
            self.morale = morale; self.supplies = supplies
        }
    }

    public enum TheaterOrderKind: String, Sendable, Equatable {
        case pinFortress        // 牵制敌超级要塞（严禁主动强撞）
        case schwerpunktThrust  // 重点装甲穿插突破薄弱翼侧
        case pincerEncircle     // 斩断颈部形成合围口袋
        case assaultAdvance     // 常规推进
        case retreatToSupply    // 口袋预警·有序撤往后方补给线
        case holdFrontline      // 固守战线
    }

    public struct TheaterOrder: Sendable, Equatable {
        public let armyId: String
        public let kind: TheaterOrderKind
        public let targetProvince: Int
        public let reason: String
    }

    public struct JointPrerequisite: Sendable, Equatable {
        public let readyToEmbark: Bool
        public let needSeaControlZoneId: String?
        public let needAirSuperiorityProvince: Int?
        public let summary: String
    }

    public struct TheaterPlan: Sendable, Equatable {
        public let nationId: String
        public let borderClasses: [Int: BorderClass]
        public let primaryBreachProvince: Int?
        public let encirclementPinchProvinces: [Int]
        public let orders: [TheaterOrder]
    }

    /// Wave 3（v38.9.6）声明式史实战役目标：按国家标识与真实地名关键字驱动史实战略重心，
    /// 当超过衰减时限、不再交战或本土都城受玩家反击威胁时自动失活并平滑回退通用战区防线 AI。
    public struct HistoricalCampaignObjective: Sendable, Equatable {
        public let id: String
        public let attackerTokens: [String]
        public let targetKeywords: [String]
        public let priorityBoost: Double
        public let maxActiveDays: Int

        public init(id: String, attackerTokens: [String], targetKeywords: [String], priorityBoost: Double, maxActiveDays: Int) {
            self.id = id
            self.attackerTokens = attackerTokens
            self.targetKeywords = targetKeywords
            self.priorityBoost = priorityBoost
            self.maxActiveDays = maxActiveDays
        }
    }

    public static let historicalCampaignCatalog: [HistoricalCampaignObjective] = [
        // 近现代东亚与抗战主轴
        HistoricalCampaignObjective(id: "jp_north_china_axis", attackerTokens: ["japan", "kanto"], targetKeywords: ["沈阳", "北平", "天津", "上海", "南京", "武汉", "长春", "哈尔滨"], priorityBoost: 42.0, maxActiveDays: 900),
        HistoricalCampaignObjective(id: "jp_sea_south_axis", attackerTokens: ["japan"], targetKeywords: ["香港", "新加坡", "马尼拉", "仰光", "河内", "吉隆坡"], priorityBoost: 38.0, maxActiveDays: 720),
        HistoricalCampaignObjective(id: "cn_counter_axis", attackerTokens: ["roc", "prc", "china", "nra"], targetKeywords: ["上海", "南京", "北平", "武汉", "沈阳", "广州"], priorityBoost: 40.0, maxActiveDays: 1080),
        // 欧洲大战主轴（西线低地迂回绕开马奇诺 + 东线重点突破 + 斯大林格勒/柏林反攻）
        HistoricalCampaignObjective(id: "de_western_flank", attackerTokens: ["germany", "prussia"], targetKeywords: ["华沙", "布鲁塞尔", "阿姆斯特丹", "巴黎", "色当", "敦刻尔克"], priorityBoost: 44.0, maxActiveDays: 720),
        HistoricalCampaignObjective(id: "de_barbarossa", attackerTokens: ["germany"], targetKeywords: ["明斯克", "基辅", "列宁格勒", "莫斯科", "斯大林格勒"], priorityBoost: 42.0, maxActiveDays: 900),
        HistoricalCampaignObjective(id: "ussr_west_counter", attackerTokens: ["ussr", "russia"], targetKeywords: ["基辅", "明斯克", "华沙", "柏林", "布达佩斯", "维也纳"], priorityBoost: 42.0, maxActiveDays: 1200),
        HistoricalCampaignObjective(id: "allies_liberation", attackerTokens: ["france", "uk", "brit", "usa"], targetKeywords: ["巴黎", "布鲁塞尔", "罗马", "科隆", "柏林"], priorityBoost: 38.0, maxActiveDays: 1200),
        // 古典史诗大战（三国/战国/拿破仑/中世纪）
        HistoricalCampaignObjective(id: "sanguo_jingzhou_axis", attackerTokens: ["wei", "cao", "shu", "liu", "wu", "sun"], targetKeywords: ["襄阳", "江陵", "汉中", "洛阳", "长安", "建业", "合肥"], priorityBoost: 36.0, maxActiveDays: 1200),
        HistoricalCampaignObjective(id: "sengoku_kyoto_axis", attackerTokens: ["oda", "takeda", "uesugi", "matsudaira", "mori", "shimazu"], targetKeywords: ["京都", "稻叶山", "饭盛山", "骏府", "江户", "小田原"], priorityBoost: 36.0, maxActiveDays: 1200),
        HistoricalCampaignObjective(id: "napoleon_central_axis", attackerTokens: ["france", "napoleon"], targetKeywords: ["维也纳", "柏林", "米兰", "华沙", "莫斯科"], priorityBoost: 40.0, maxActiveDays: 900),
    ]

    /// 运行时国号（n-0 等）只用于所有权、首都和敌我关系。目标必须同时匹配剧本和史实势力；
    /// 同名势力不能把另一年代的战役带进本局。长剧本从实际作出决定之日计算有效期。
    struct CampaignWindow {
        let elapsed: Int
        let objectives: [HistoricalCampaignObjective]
    }

    static func campaignWindow(_ r: JS, nationId: String, day: Int) -> CampaignWindow? {
        guard day >= 0, !r.regimes.isNull,
              (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624,
              HistoricalEvents.isHistoricalRoute(r),
              let scene = r.regimes.historicalScenarioId.optionalString,
              let spec = r.regimes.historicalSpecIds[nationId].optionalString else { return nil }
        func decision(_ id: String) -> Int? {
            let row = r.regimes["historyChoices"][id]
            guard row["historical"].isTruthy, let at = row.day.safeOptionalInt, at >= 0, at <= day else { return nil }
            return at
        }
        func window(_ names: [String], since start: Int? = 0) -> CampaignWindow? {
            guard let start else { return nil }
            let elapsed = day - start
            let objectives = historicalCampaignCatalog.filter { names.contains($0.id) && elapsed <= $0.maxActiveDays }
            return objectives.isEmpty ? nil : CampaignWindow(elapsed: elapsed, objectives: objectives)
        }
        switch scene {
        case "sanguo_208":
            return ["caowei", "sunwu", "liubei"].contains(spec) ? window(["sanguo_jingzhou_axis"]) : nil
        case "sengoku_1560":
            return ["oda", "takeda", "uesugi", "matsudaira", "mori", "shimazu"].contains(spec)
                ? window(["sengoku_kyoto_axis"]) : nil
        case "napoleon_1812":
            return spec == "france" ? window(["napoleon_central_axis"]) : nil
        case "ww1_1914":
            return spec == "germany" ? window(["de_western_flank"], since: decision("schlieffen_1914")) : nil
        case "ww2_eve_1936", "ww2_europe_1939":
            if spec == "germany" {
                if let eastern = decision("barbarossa_1941") { return window(["de_barbarossa"], since: eastern) }
                return window(["de_western_flank"], since: decision("fall_gelb_1940") ?? decision("fall_weiss_1939"))
            }
            if spec == "ussr" { return window(["ussr_west_counter"], since: decision("barbarossa_1941")) }
            if ["uk", "france", "usa"].contains(spec) { return window(["allies_liberation"], since: decision("normandy_1944")) }
        case "barbarossa_1941":
            if spec == "germany" { return window(["de_barbarossa"]) }
            if spec == "ussr" { return window(["ussr_west_counter"]) }
        case "europe_1944":
            if spec == "ussr" { return window(["ussr_west_counter"]) }
            if ["uk", "free_france", "usa"].contains(spec) { return window(["allies_liberation"]) }
        case "china_1931":
            let since = decision("marco_polo_1937") ?? decision("mukden_1931")
            if spec == "japan" { return window(["jp_north_china_axis"], since: since) }
            if spec == "roc" { return window(["cn_counter_axis"], since: since) }
        case "china_1937", "ww2_asia_1941", "pacific_1941":
            if spec == "roc" { return window(["cn_counter_axis"]) }
            if spec == "japan" {
                let south = scene == "pacific_1941" || (scene == "ww2_asia_1941" && decision("pearl_harbor_1941") != nil)
                return window(south ? ["jp_north_china_axis", "jp_sea_south_axis"] : ["jp_north_china_axis"])
            }
        default: break
        }
        return nil
    }

    @inline(__always)
    private static func isDenseContiguous(_ provinces: [ProvinceSnapshot]) -> Bool {
        for i in 0..<provinces.count {
            if provinces[i].index != i { return false }
        }
        return true
    }

    /// 评估当前参战国的有效史实战役目标权重；若本国都城受敌逼近（玩家破局反推）或超出窗口，立即自动退回通用防线 AI。
    public static func evaluateHistoricalCampaignObjectives(
        nationId: String,
        day: Int,
        enemyNations: Set<String>,
        provinces: [ProvinceSnapshot],
        provinceNames: [Int: String]
    ) -> [Int: Double] {
        evaluateHistoricalCampaignObjectivesFast(
            nationId: nationId,
            day: day,
            enemyNations: enemyNations,
            provinces: provinces,
            provinceNames: provinceNames,
            prematchedProvs: nil
        )
    }

    internal static func evaluateHistoricalCampaignObjectivesFast(
        nationId: String,
        day: Int,
        enemyNations: Set<String>,
        provinces: [ProvinceSnapshot],
        provinceNames: [Int: String],
        prematchedProvs: [String: [Int]]?,
        scopedObjectives: [HistoricalCampaignObjective]? = nil
    ) -> [Int: Double] {
        guard !enemyNations.isEmpty, day >= 0 else { return [:] }
        let nid = nationId.lowercased()
        let matching = scopedObjectives ?? historicalCampaignCatalog.filter { obj in
            day <= obj.maxActiveDays && obj.attackerTokens.contains { nid.contains($0) }
        }
        guard !matching.isEmpty else { return [:] }

        let dense = isDenseContiguous(provinces)
        var sparseByIndex: [Int: ProvinceSnapshot]? = nil
        if !dense {
            var map = [Int: ProvinceSnapshot](minimumCapacity: provinces.count)
            for p in provinces { map[p.index] = p }
            sparseByIndex = map
        }

        // 玩家破局自动回退条件：若本国都城正遭敌军压境或紧邻敌控州，立刻放弃脚本进攻偏好，全力回防本土！
        for p in provinces where p.ownerNationId == nationId && p.isCapital {
            if p.enemyTroops > 0 { return [:] }
            for nbIdx in p.neighbors {
                let nb: ProvinceSnapshot? = dense
                    ? ((nbIdx >= 0 && nbIdx < provinces.count) ? provinces[nbIdx] : nil)
                    : sparseByIndex?[nbIdx]
                if let nb, enemyNations.contains(nb.ownerNationId) {
                    return [:]
                }
            }
        }

        var boosts = [Int: Double]()
        if let prematchedProvs, dense {
            for obj in matching {
                guard let idxs = prematchedProvs[obj.id], !idxs.isEmpty else { continue }
                let decay = day <= obj.maxActiveDays / 2 ? 1.0 : max(0.55, 1.0 - 0.45 * Double(day - obj.maxActiveDays / 2) / Double(max(1, obj.maxActiveDays / 2)))
                let val = obj.priorityBoost * decay
                for pi in idxs where pi >= 0 && pi < provinces.count {
                    if enemyNations.contains(provinces[pi].ownerNationId), val > (boosts[pi] ?? 0) {
                        boosts[pi] = val
                    }
                }
            }
            return boosts
        }

        for p in provinces where enemyNations.contains(p.ownerNationId) {
            guard let name = provinceNames[p.index], !name.isEmpty else { continue }
            for obj in matching {
                if obj.targetKeywords.contains(where: { name.contains($0) }) {
                    // 随时间温和衰减（窗口后半段从 100% 降至 55%），避免后期僵化
                    let decay = day <= obj.maxActiveDays / 2 ? 1.0 : max(0.55, 1.0 - 0.45 * Double(day - obj.maxActiveDays / 2) / Double(max(1, obj.maxActiveDays / 2)))
                    let val = obj.priorityBoost * decay
                    if val > (boosts[p.index] ?? 0) {
                        boosts[p.index] = val
                    }
                }
            }
        }
        return boosts
    }

    /// 玩家触屏单指战线/箭头/两栖/空域指挥计划（1/2/3/4 战区编组）。
    public struct TouchBattlePlan: Codable, Sendable, Equatable, Identifiable {
        public let id: String
        public let nationId: String
        public var groupSlot: Int            // 1...4 快捷战区编组
        public var title: String
        public var armyIds: [String]
        public var frontlineProvinces: [Int]
        public var arrowPoints: [Float]      // 平铺 [x0, y0, x1, y1, ...]
        public var targetProvinces: [Int]
        public var airZoneId: String?
        public var seaZoneId: String?
        public var autoExecute: Bool

        public init(
            id: String,
            nationId: String,
            groupSlot: Int = 1,
            title: String = "第一战区",
            armyIds: [String] = [],
            frontlineProvinces: [Int] = [],
            arrowPoints: [Float] = [],
            targetProvinces: [Int] = [],
            airZoneId: String? = nil,
            seaZoneId: String? = nil,
            autoExecute: Bool = true
        ) {
            self.id = id; self.nationId = nationId
            self.groupSlot = max(1, min(4, groupSlot))
            self.title = title; self.armyIds = armyIds
            self.frontlineProvinces = frontlineProvinces
            self.arrowPoints = arrowPoints; self.targetProvinces = targetProvinces
            self.airZoneId = airZoneId; self.seaZoneId = seaZoneId
            self.autoExecute = autoExecute
        }
    }

    // MARK: - 1. Classify Enemy Frontier

    public static func classifyBorderProvince(_ p: ProvinceSnapshot) -> BorderClass {
        if p.defenseLevel >= 6.0 { return .superFortress }
        if p.defenseLevel >= 3.5 { return .fortified }
        if p.isMountain { return .mountainChoke }
        if p.hasMajorRiver { return .riverCrossing }
        return .openBreach
    }

    // MARK: - 2. Pocket Threat Detection & Orderly Withdrawal

    /// 识别处于突出部、仅剩 `≤ 1` 条友方退路且周边敌军压境（`>= 1.25×`）的濒危军团，返回最佳后撤补给州。
    public static func detectPocketRetreatTarget(
        army: ArmySnapshot,
        nationId: String,
        enemyNations: Set<String>,
        byIndex: [Int: ProvinceSnapshot]
    ) -> Int? {
        guard let cur = byIndex[army.provinceIndex] else { return nil }
        if cur.isCapital { return nil }
        var friendlyExits = [ProvinceSnapshot]()
        var surroundingEnemyTroops = 0.0
        var enemyNeighbors = 0
        for nbIdx in cur.neighbors {
            guard let nb = byIndex[nbIdx] else { continue }
            if nb.ownerNationId == nationId {
                friendlyExits.append(nb)
            } else if enemyNations.contains(nb.ownerNationId) {
                enemyNeighbors += 1
                surroundingEnemyTroops += nb.enemyTroops
            }
        }
        guard enemyNeighbors >= 2, friendlyExits.count == 1 else { return nil }
        let lowSupply = !cur.supplied || army.supplies < 32.0
        let outnumbered = surroundingEnemyTroops >= max(army.troops, cur.friendlyTroops) * 1.25
        guard lowSupply || outnumbered else { return nil }
        let exit = friendlyExits[0]
        // 仅撤向本身未被敌重兵塞满、且连通度更高的安全后方州
        let exitFriendlyLinks = exit.neighbors.reduce(0) { $0 + (byIndex[$1]?.ownerNationId == nationId ? 1 : 0) }
        guard exit.supplied || exitFriendlyLinks >= 2 else { return nil }
        return exit.index
    }

    private static func detectPocketRetreatTargetDense(
        army: ArmySnapshot,
        nationId: String,
        enemyNations: Set<String>,
        provinces: [ProvinceSnapshot]
    ) -> Int? {
        let idx = army.provinceIndex
        guard idx >= 0 && idx < provinces.count else { return nil }
        let cur = provinces[idx]
        if cur.isCapital { return nil }
        var friendlyExitIdx = -1
        var friendlyExitCount = 0
        var surroundingEnemyTroops = 0.0
        var enemyNeighbors = 0
        for nbIdx in cur.neighbors {
            guard nbIdx >= 0 && nbIdx < provinces.count else { continue }
            let nb = provinces[nbIdx]
            if nb.ownerNationId == nationId {
                friendlyExitIdx = nbIdx
                friendlyExitCount += 1
            } else if enemyNations.contains(nb.ownerNationId) {
                enemyNeighbors += 1
                surroundingEnemyTroops += nb.enemyTroops
            }
        }
        guard enemyNeighbors >= 2, friendlyExitCount == 1, friendlyExitIdx >= 0 else { return nil }
        let lowSupply = !cur.supplied || army.supplies < 32.0
        let outnumbered = surroundingEnemyTroops >= max(army.troops, cur.friendlyTroops) * 1.25
        guard lowSupply || outnumbered else { return nil }
        let exit = provinces[friendlyExitIdx]
        var exitFriendlyLinks = 0
        for nb2 in exit.neighbors where nb2 >= 0 && nb2 < provinces.count {
            if provinces[nb2].ownerNationId == nationId { exitFriendlyLinks += 1 }
        }
        guard exit.supplied || exitFriendlyLinks >= 2 else { return nil }
        return exit.index
    }

    // MARK: - 3. Full 3-Tier Theater Plan (Pin Super-Forts + Schwerpunkt Flank + Pincer)

    public static func buildTheaterPlan(
        nationId: String,
        enemyNations: Set<String>,
        provinces: [ProvinceSnapshot],
        armies: [ArmySnapshot],
        campaignPriorityProvinces: [Int: Double] = [:]
    ) -> TheaterPlan {
        let dense = isDenseContiguous(provinces)
        var sparseByIndex: [Int: ProvinceSnapshot]? = nil
        if !dense {
            var map = [Int: ProvinceSnapshot](minimumCapacity: provinces.count)
            for p in provinces { map[p.index] = p }
            sparseByIndex = map
        }
        @inline(__always)
        func provAt(_ idx: Int) -> ProvinceSnapshot? {
            if dense {
                return (idx >= 0 && idx < provinces.count) ? provinces[idx] : nil
            }
            return sparseByIndex?[idx]
        }

        var enemyFrontier = [ProvinceSnapshot]()
        var myFrontierFacingSuperFort = [Int]()
        var borderClasses = [Int: BorderClass]()
        var seenEnemy = Set<Int>()

        for p in provinces where p.ownerNationId == nationId {
            var facesSuper = false
            for nbIdx in p.neighbors {
                guard let nb = provAt(nbIdx), enemyNations.contains(nb.ownerNationId) else { continue }
                let cls = classifyBorderProvince(nb)
                borderClasses[nbIdx] = cls
                if cls == .superFortress { facesSuper = true }
                if seenEnemy.insert(nbIdx).inserted {
                    enemyFrontier.append(nb)
                }
            }
            if facesSuper { myFrontierFacingSuperFort.append(p.index) }
        }
        myFrontierFacingSuperFort.sort()

        // 识别钳形合围「颈部」敌州：拿下该州后，某相邻有敌驻军的敌州将只剩 <= 1 条敌方连通边
        var pinchTargets = [Int]()
        for ep in enemyFrontier {
            let cls = borderClasses[ep.index] ?? .openBreach
            if cls == .superFortress { continue }
            var createsPocket = false
            for adjIdx in ep.neighbors {
                guard let adj = provAt(adjIdx), enemyNations.contains(adj.ownerNationId), adj.enemyTroops > 0 else { continue }
                var remainEnemyLinks = 0
                for rIdx in adj.neighbors {
                    if rIdx == ep.index { continue }
                    if let rp = provAt(rIdx), enemyNations.contains(rp.ownerNationId) {
                        remainEnemyLinks += 1
                    }
                }
                if remainEnemyLinks <= 1 {
                    createsPocket = true
                    break
                }
            }
            if createsPocket { pinchTargets.append(ep.index) }
        }
        pinchTargets.sort()
        let pinchSet = Set(pinchTargets)

        // 为每个敌前沿州打「突破性价比分」（越高越适合装甲重点突破 Schwerpunkt）
        let softExists = enemyFrontier.contains { (borderClasses[$0.index] ?? .openBreach) != .superFortress }
        func breachScore(_ ep: ProvinceSnapshot) -> Double {
            let cls = borderClasses[ep.index] ?? .openBreach
            var s = 100.0
            switch cls {
            case .openBreach:    s += 55.0
            case .riverCrossing: s += 20.0
            case .mountainChoke: s -= 25.0
            case .fortified:     s -= 45.0
            case .superFortress: s -= softExists ? 260.0 : 40.0
            }
            s -= ep.defenseLevel * 18.0
            s -= min(80.0, ep.enemyTroops / 1000.0 * 1.4)
            if ep.isCapital { s += 40.0 }
            if pinchSet.contains(ep.index) { s += 48.0 }
            if let campBoost = campaignPriorityProvinces[ep.index], cls != .superFortress {
                s += campBoost
            }
            return s
        }
        let rankedTargets = enemyFrontier.sorted { a, b in
            let sa = breachScore(a), sb = breachScore(b)
            if abs(sa - sb) > 1e-6 { return sa > sb }
            return a.index < b.index
        }
        let primaryBreach = rankedTargets.first(where: { (borderClasses[$0.index] ?? .openBreach) != .superFortress })?.index
            ?? rankedTargets.first?.index

        var orders = [TheaterOrder]()
        var remaining = [ArmySnapshot]()

        // 第一优先级（战术保命）：突出部濒危军团立即有序撤往后方补给州
        for a in armies.sorted(by: { $0.id < $1.id }) {
            let retreatTo: Int? = dense
                ? detectPocketRetreatTargetDense(army: a, nationId: nationId, enemyNations: enemyNations, provinces: provinces)
                : detectPocketRetreatTarget(army: a, nationId: nationId, enemyNations: enemyNations, byIndex: sparseByIndex!)
            if let retreatTo {
                orders.append(TheaterOrder(
                    armyId: a.id,
                    kind: .retreatToSupply,
                    targetProvince: retreatTo,
                    reason: "突出部濒临合围断供，有序收缩至后方补给线"
                ))
            } else {
                remaining.append(a)
            }
        }

        // 第二优先级（正面牵制）：仅派非装甲步兵在己方一侧牵制敌超级要塞（如马奇诺），绝不正面撞墙！
        if softExists && !myFrontierFacingSuperFort.isEmpty && !remaining.isEmpty {
            let infantryCandidates = remaining.filter { !$0.isFast }
            let pinQuota = max(1, min(myFrontierFacingSuperFort.count, Int((Double(infantryCandidates.count) * 0.35).rounded(.down))))
            var pinnedIds = Set<String>()
            for k in 0..<pinQuota {
                let guardProv = myFrontierFacingSuperFort[k % myFrontierFacingSuperFort.count]
                let gp = provAt(guardProv)
                let pick = infantryCandidates
                    .filter { !pinnedIds.contains($0.id) }
                    .min { x, y in
                        let px = provAt(x.provinceIndex), py = provAt(y.provinceIndex)
                        let dx = dist(px, gp), dy = dist(py, gp)
                        if abs(dx - dy) > 1e-6 { return dx < dy }
                        return x.id < y.id
                    }
                if let pick {
                    pinnedIds.insert(pick.id)
                    orders.append(TheaterOrder(
                        armyId: pick.id,
                        kind: .pinFortress,
                        targetProvince: guardProv,
                        reason: "以少量步兵正面牵制超级要塞，掩护主力翼侧迂回"
                    ))
                }
            }
            remaining.removeAll { pinnedIds.contains($0.id) }
        }

        // 第三优先级（Schwerpunkt & 钳形合围）：高机动装甲/骑兵全部集中至最佳低防突破口或合围颈部！
        let offensivePool = rankedTargets.filter { !softExists || (borderClasses[$0.index] ?? .openBreach) != .superFortress }
        if !offensivePool.isEmpty {
            let fastArmies = remaining.filter(\.isFast)
            let slowArmies = remaining.filter { !$0.isFast }

            if let breach = primaryBreach {
                for (idx, a) in fastArmies.enumerated() {
                    let tgt = (idx % 2 == 1 && !pinchTargets.isEmpty) ? pinchTargets[idx % pinchTargets.count] : breach
                    let isPinch = pinchSet.contains(tgt)
                    orders.append(TheaterOrder(
                        armyId: a.id,
                        kind: isPinch ? .pincerEncircle : .schwerpunktThrust,
                        targetProvince: tgt,
                        reason: isPinch ? "装甲快反穿插敌军颈部，实施钳形合围" : "集中机动主力突破低防翼侧（绕开正面要塞）"
                    ))
                }
            }
            for (idx, a) in slowArmies.enumerated() {
                let tgt = offensivePool[idx % min(3, offensivePool.count)].index
                orders.append(TheaterOrder(
                    armyId: a.id,
                    kind: pinchSet.contains(tgt) ? .pincerEncircle : .assaultAdvance,
                    targetProvince: tgt,
                    reason: pinchSet.contains(tgt) ? "协同收口合围口袋" : "沿薄弱战线稳步推进"
                ))
            }
        } else {
            // 无陆路可攻敌州时保持现地警戒
            for a in remaining {
                orders.append(TheaterOrder(
                    armyId: a.id,
                    kind: .holdFrontline,
                    targetProvince: a.provinceIndex,
                    reason: "暂无陆路薄弱突破口，原地固守待机"
                ))
            }
        }

        return TheaterPlan(
            nationId: nationId,
            borderClasses: borderClasses,
            primaryBreachProvince: primaryBreach,
            encirclementPinchProvinces: pinchTargets,
            orders: orders
        )
    }

    // MARK: - 4. Joint Sea / Air / Land Overseas Prerequisite Gate

    /// 跨海联合特遣前置判定：要求先达标海区制海权（默认 ≥ 55%），二战/现代强攻海岸还建议夺取局部制空权（≥ 45%）。
    public static func evaluateJointOverseasPrerequisites(
        seaZoneId: String,
        targetProvince: Int,
        attackerSeaControl: Double,
        attackerAirSuperiority: Double,
        era: HistoricalEra,
        hasActiveEscortFleet: Bool
    ) -> JointPrerequisite {
        let needSea = !hasActiveEscortFleet || attackerSeaControl < 0.55
        let needAir = era.isModernAirEra && attackerAirSuperiority < 0.45
        if !needSea && !needAir {
            return JointPrerequisite(
                readyToEmbark: true,
                needSeaControlZoneId: nil,
                needAirSuperiorityProvince: nil,
                summary: "制海与制空前置均已达标，准予陆军登船启航"
            )
        }
        var parts = [String]()
        if needSea { parts.append("海军夺取 \(SeaZoneControl.zoneName(for: seaZoneId)) 制海权（当前 \(Int((attackerSeaControl * 100).rounded()))%）") }
        if needAir { parts.append("空军前出压制目标滩头空域（当前 \(Int((attackerAirSuperiority * 100).rounded()))%）") }
        return JointPrerequisite(
            readyToEmbark: false,
            needSeaControlZoneId: needSea ? seaZoneId : nil,
            needAirSuperiorityProvince: needAir ? targetProvince : nil,
            summary: "暂缓登船，先执行：" + parts.joined(separator: "、")
        )
    }

    @inline(__always)
    private static func dist(_ a: ProvinceSnapshot?, _ b: ProvinceSnapshot?) -> Double {
        guard let a, let b else { return 1e9 }
        let dx = a.x - b.x, dy = a.y - b.y
        return (dx * dx + dy * dy).squareRoot()
    }

    // MARK: - 5. v38.5.6 App 模式三层战区指挥部主循环桥（马奇诺要塞绕行识别 + 口袋突出部自动保命撤退，100% 确定性）

    /// 在交战态下每 3 日为所有参战国构建三层战区方案：
    /// 1. 识别敌方 Lv.6+ 超级要塞线（如马奇诺）与最佳低防翼侧突破口/合围颈部，写入 `r.regimes.theaterPlans`；
    /// 2. 对陷入突出部即将被断供合围的非玩家/非战役锁定军团，实时下达有序后撤军令（`retreatToSupply`）保住主力。
    public static func dailyBridgeTick(_ r: JS, soa: WorldSoA, space: [Armies.Located]) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return }
        guard soa.warCount > 0 else {
            if !r.regimes.theaterPlans.isNull && r.regimes.theaterPlans.objectCount > 0 {
                r.regimes.theaterPlans = .object()
            }
            return
        }
        let day = r.world.day.asInt
        guard day == 1 || day % 3 == 0 || r.regimes.theaterPlans.isNull else { return }

        // v39.2.2 增量分帧刷新战区方案：先剔除已停战国，再仅重算新战国/首周（day <= 6）或当前轮片交战国，
        // 避免大战期间每 3 天把全部交战国 × 全图州郡快照一次性拷贝在同一帧里造成明显尖刺。
        let plansObj: JS = r.regimes.theaterPlans.isNull ? JS.object() : r.regimes.theaterPlans
        if plansObj.objectCount > 0 {
            var endedNations = [String]()
            plansObj.forEachEntry { nid, _ in
                if let ni = soa.nationIndex[nid], ni < soa.hasAnyWar.count, soa.hasAnyWar[ni] != 0 {
                    return
                }
                endedNations.append(nid)
            }
            for nid in endedNations { plansObj.delete(nid) }
        }
        let sliceBucket = (day / 3) % 3
        let dueNationPairs = (0..<soa.nationCount).compactMap { ni -> (Int, String)? in
            guard soa.hasAnyWar[ni] != 0, soa.nationProvCount[ni] > 0 else { return nil }
            let nid = soa.nationIds[ni]
            if day <= 6 || plansObj[nid].isNull || (ni % 3 == sliceBucket) {
                return (ni, nid)
            }
            return nil
        }.sorted { $0.1 < $1.1 }
        if dueNationPairs.isEmpty {
            r.regimes.theaterPlans = plansObj
            UnitedFront.dailyTick(r, soa: soa, space: space)
            return
        }

        let provs = r.world.provinces.asArray
        let pCount = min(provs.count, soa.provinceCount)
        guard pCount > 0 else { return }

        // 原生建局把首府索引放在国家的 capitalId，城市本身并没有 isCapital / nationId。
        // 被攻占的旧都不能反过来成为占领国的首都。保留旧局原来的城市标记分支。
        var capitalProvs = Set<String>()
        if (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624 {
            var ownerByCapital = [String: String]()
            for n in r.world.nations.asArray {
                guard let id = n.capitalId.optionalString, !id.isEmpty else { continue }
                ownerByCapital[id] = n.id.asString
            }
            for city in r.world.cities.asArray {
                guard let nation = ownerByCapital[city.fieldString("id")] else { continue }
                let pid = city.fieldString("provinceId")
                guard let pi = soa.provIndex[pid], pi < pCount,
                      provs[pi].fieldString("controller") == nation else { continue }
                capitalProvs.insert(pid)
            }
        } else {
            for c in r.world.cities.asArray where c.isCapital.isTruthy {
                let pid = c.fieldString("provinceId")
                if !pid.isEmpty { capitalProvs.insert(pid) }
            }
        }
        var portProvs = Set<String>()
        for pt in Naval.sea?.ports ?? [] { portProvs.insert(pt.provinceId) }

        var spaceById = [String: Armies.Located](minimumCapacity: space.count)
        for loc in space { spaceById[loc.army.fieldString("id")] = loc }

        // 按州汇总各国现役兵力（v39.3.8：稠密下标数组取代外层 Int 字典哈希）
        var troopsByProv = [[String: Double]](repeating: [:], count: pCount)
        var armiesByNation = [String: [ArmySnapshot]]()
        var armyJSById = [String: JS]()
        for a in r.world.armies.asArray where a.fieldNumber("troops") > 0 && a.fieldString("status") != "destroyed" {
            let aid = a.fieldString("id")
            let nid = a.fieldString("nationId")
            // The roster's province can be the original post long after a move.
            // The council and the order preflight must agree on the actual land cell.
            guard let position = spaceById[aid], let land = position.province,
                  let pi = soa.provIndex[land.fieldString("id")], pi >= 0 && pi < pCount,
                  !CarrierTransit.inService(r, aid) else { continue }
            let tr = a.fieldNumber("troops")
            troopsByProv[pi][nid, default: 0] += tr
            let uKey = r.units.isNull ? "Infantry" : (r.units[aid].optionalString ?? "Infantry")
            let kind = UnitKinds.byKey[uKey]
            let isFast = (kind?.role == .cavalry || kind?.role == .heavy || kind?.role == .horseArcher || (kind?.speed ?? 1.0) >= 1.25)
            let isArt = (kind?.role == .crossbow)
            armiesByNation[nid, default: []].append(ArmySnapshot(
                id: aid,
                provinceIndex: pi,
                troops: tr,
                isFast: isFast,
                isArtillery: isArt,
                morale: a.morale.optionalNumber ?? 75.0,
                supplies: a.supplies.optionalNumber ?? 80.0
            ))
            armyJSById[aid] = a
        }

        // 预构静态地形/邻接元数据（每个参战国仅做 O(P) 敌我兵力视图映射）
        struct BaseProv {
            let index: Int
            let pid: String
            let owner: String
            let def: Double
            let isMountain: Bool
            let hasRiver: Bool
            let isCapital: Bool
            let portUnblocked: Bool
            let x: Double
            let y: Double
            let neighbors: [Int]
        }
        var baseProvs = [BaseProv]()
        baseProvs.reserveCapacity(pCount)
        let upperProvs = r.upperCombat.isNull ? JS.null : r.upperCombat.provinces
        for pi in 0..<pCount {
            let p = provs[pi]
            let pid = p.fieldString("id")
            let ci = Int(soa.provController[pi])
            let owner = (ci >= 0 && ci < soa.nationCount) ? soa.nationIds[ci] : p.fieldString("controller")
            let def = upperProvs.isNull ? 1.0 : (upperProvs[pid].storedDefense.optionalNumber ?? 1.0)
            let elev = p.elevation.optionalNumber ?? 35.0
            let isMtn = elev >= 70.0 || p.terrain.optionalString == "mountain"
            let hasRiv = p.hasRiver.isTruthy || (p.riverBonus.optionalNumber ?? 0) > 0
            let isPort = portProvs.contains(pid)
            let portUnblocked = isPort && !soa.isPortBlockaded(r, provIdx: pi)
            let start = Int(soa.adjOffsets[pi]), end = Int(soa.adjOffsets[pi + 1])
            var nbs = [Int]()
            nbs.reserveCapacity(max(0, end - start))
            for eIdx in start..<end {
                let nb = Int(soa.adjList[eIdx])
                if nb >= 0 && nb < pCount { nbs.append(nb) }
            }
            baseProvs.append(BaseProv(
                index: pi,
                pid: pid,
                owner: owner,
                def: def,
                isMountain: isMtn,
                hasRiver: hasRiv,
                isCapital: capitalProvs.contains(pid),
                portUnblocked: portUnblocked,
                x: p.center.x.asNumber,
                y: p.center.y.asNumber,
                neighbors: nbs
            ))
        }

        let manualSet: Set<String> = {
            var set = Set<String>()
            if !r.voyages.isNull && !r.voyages.manualArmies.isNull {
                for item in r.voyages.manualArmies.asArray { set.insert(item.asString) }
            }
            if !r.regimes.isNull && !r.regimes.manualArmies.isNull {
                for key in r.regimes.manualArmies.objectKeys { set.insert(key) }
            }
            return set
        }()
        let campOrders = r.regimes.campaignOrders
        let playerNation = r.regimes.playerNationId.optionalString ?? ""
        // 同一份映射同时驱动预索引和各国评分。仅在有适用的战役时扫描地名。
        var windows = [String: CampaignWindow]()
        var objectiveIDs = Set<String>()
        for (_, nid) in dueNationPairs {
            if let window = campaignWindow(r, nationId: nid, day: day) {
                windows[nid] = window
                for objective in window.objectives { objectiveIDs.insert(objective.id) }
            }
        }
        var provNameByIdx = [Int: String]()
        var prematchedCampaignProvs = [String: [Int]]()
        if !objectiveIDs.isEmpty {
            let activeObjs = historicalCampaignCatalog.filter { objectiveIDs.contains($0.id) }
            provNameByIdx.reserveCapacity(pCount)
            for pi in 0..<pCount {
                provNameByIdx[pi] = pi < soa.provNames.count ? soa.provNames[pi] : provs[pi].fieldString("name")
            }
            // 历史城名与州名分列（如华沙与所在州），二者都应能识别，且不能跨字符串拼出地名。
            for city in r.world.cities.asArray {
                guard let pi = soa.provIndex[city.fieldString("provinceId")], pi < pCount,
                      let cityName = city.name.optionalString, !cityName.isEmpty else { continue }
                provNameByIdx[pi, default: ""].append("·" + cityName)
            }
            for pi in 0..<pCount {
                guard let name = provNameByIdx[pi], !name.isEmpty else { continue }
                for obj in activeObjs {
                    if obj.targetKeywords.contains(where: { name.contains($0) }) {
                        prematchedCampaignProvs[obj.id, default: []].append(pi)
                    }
                }
            }
        }

        var provSnaps = [ProvinceSnapshot]()
        provSnaps.reserveCapacity(pCount)
        var friendlyOccupiedMask = ContiguousArray<UInt8>(repeating: 0, count: pCount)

        for (ni, nid) in dueNationPairs {
            guard soa.hasAnyWar[ni] != 0 else { continue }
            var enemySet = Set<String>()
            for ej in 0..<soa.nationCount where soa.isAtWar(ni, ej) {
                enemySet.insert(soa.nationIds[ej])
            }
            guard !enemySet.isEmpty else { continue }
            let myArmies = armiesByNation[nid] ?? []
            guard !myArmies.isEmpty else { continue }

            // Wave 3（v38.9.6）：接入真实多跳 CSR BFS `WorldSoA.supplyField` 与港口封锁状态，取代原有 1 跳邻格粗判！
            for idx in 0..<pCount { friendlyOccupiedMask[idx] = 0 }
            for a in myArmies where a.provinceIndex >= 0 && a.provinceIndex < pCount {
                friendlyOccupiedMask[a.provinceIndex] = 1
            }
            let sField = soa.supplyField(r, nationIdx: ni, friendlyOccupiedMask: friendlyOccupiedMask)

            provSnaps.removeAll(keepingCapacity: true)
            for bp in baseProvs {
                let tally = troopsByProv[bp.index]
                let fTr = tally[nid] ?? 0.0
                var eTr = 0.0
                if !tally.isEmpty {
                    for (tn, tv) in tally where enemySet.contains(tn) { eTr += tv }
                }
                let fieldSupplied = bp.index < sField.hops.count && sField.hops[bp.index] < Int16.max
                let supplied: Bool
                if bp.owner == nid {
                    supplied = fieldSupplied && (bp.isCapital || bp.portUnblocked || bp.neighbors.contains { baseProvs[$0].owner == nid })
                } else {
                    supplied = fieldSupplied
                }
                provSnaps.append(ProvinceSnapshot(
                    index: bp.index,
                    ownerNationId: bp.owner,
                    defenseLevel: bp.def,
                    isMountain: bp.isMountain,
                    hasMajorRiver: bp.hasRiver,
                    isCapital: bp.isCapital,
                    isPort: bp.portUnblocked,
                    supplied: supplied,
                    x: bp.x,
                    y: bp.y,
                    neighbors: bp.neighbors,
                    enemyTroops: eTr,
                    friendlyTroops: fTr
                ))
            }

            let campBoosts = windows[nid].map { window in
                evaluateHistoricalCampaignObjectivesFast(
                    nationId: nid,
                    day: window.elapsed,
                    enemyNations: enemySet,
                    provinces: provSnaps,
                    provinceNames: provNameByIdx,
                    prematchedProvs: prematchedCampaignProvs,
                    scopedObjectives: window.objectives
                )
            } ?? [:]

            let plan = buildTheaterPlan(
                nationId: nid,
                enemyNations: enemySet,
                provinces: provSnaps,
                armies: myArmies,
                campaignPriorityProvinces: campBoosts
            )

            // 仅对非玩家操控、非战役锁定、未在交锋中的濒危突出部军团执行战术保命后撤
            var retreatsIssued = 0
            if nid != playerNation {
                for ord in plan.orders where ord.kind == .retreatToSupply {
                    if manualSet.contains(ord.armyId) || !r.regimes.manualOrders[ord.armyId].isNull ||
                        !r.regimes.mergingInto[ord.armyId].isNull ||
                        r.regimes.armyWaypoints[ord.armyId].optionalArray?.isEmpty == false { continue }
                    if !campOrders.isNull && !campOrders[ord.armyId].isNull { continue }
                    guard let aJS = armyJSById[ord.armyId],
                          aJS.fieldString("status") != "fighting",
                          aJS.fieldString("status") != "retreating",
                          let loc = spaceById[ord.armyId] else { continue }
                    if UnifiedMilitaryDirector.issueCoordinated(
                        r,
                        armyId: ord.armyId,
                        nationIdx: ni,
                        targetProvinceIdx: ord.targetProvince,
                        retreat: true,
                        authority: .emergency,
                        score: 94.0,
                        commitDays: 6,
                        space: space,
                        here: loc,
                        soa: soa,
                        reason: ord.reason
                    ) {
                        retreatsIssued += 1
                    }
                }
            }

            let superForts = plan.borderClasses.compactMap { $0.value == .superFortress ? $0.key : nil }.sorted()
            let rec = JS.object()
            rec.primaryBreach = plan.primaryBreachProvince.map { JS(baseProvs[$0].pid) } ?? .null
            rec.pinchTargets = .array(plan.encirclementPinchProvinces.prefix(6).map { JS(baseProvs[$0].pid) })
            rec.superFortTargets = .array(superForts.prefix(8).map { JS(baseProvs[$0].pid) })
            rec.campaignTargets = .array(campBoosts.keys.sorted().prefix(6).map { JS(baseProvs[$0].pid) })
            rec.retreatCount = JS(retreatsIssued)
            rec.orderCount = JS(plan.orders.count)
            plansObj[nid] = rec
        }
        r.regimes.theaterPlans = plansObj
        UnitedFront.dailyTick(r, soa: soa, space: space)
        // v39.2.2：跨海两栖登陆统一归口至 OperationalAI + UnifiedMilitaryDirector，消除重复抢船抢军。
    }

    // MARK: - 6. v39.0.3 四阶段陆海联合两栖登陆规划器（保留供 v39.2.3 统一五态两栖 FSM 复用）

    private static let strategicLandingPortKeywords: [(String, Double)] = [
        ("上海", 95), ("淞沪", 95), ("广州", 88), ("香港", 85), ("青岛", 82),
        ("厦门", 76), ("天津", 78), ("福州", 72), ("宁波", 70), ("杭州", 72),
        ("威海", 76), ("旅顺", 78), ("大连", 76), ("海口", 66), ("汕头", 68),
        ("新加坡", 92), ("马尼拉", 84), ("雅加达", 78), ("仰光", 76), ("西贡", 72),
        ("诺曼底", 92), ("瑟堡", 88), ("加莱", 86), ("马赛", 78), ("西西里", 84),
        ("那不勒斯", 80), ("巴勒莫", 78), ("雅典", 74), ("亚历山大", 82),
        ("釜山", 80), ("仁川", 82), ("长崎", 78), ("横滨", 82), ("大阪", 80), ("神户", 76),
        ("东京", 88), ("伦敦", 86), ("台北", 76), ("高雄", 72),
    ]

    /// 评估敌方沿海港口的两栖突袭战略价值（名港权重 + 已夺港桥头堡加成 + 守军/城防阻尼）。
    public static func scoreAmphibiousPortTarget(
        name: String,
        enemyTroops: Double,
        defenseLevel: Int,
        isCapital: Bool,
        portAlreadyHeldByAttacker: Bool
    ) -> Double {
        var score = 28.0
        for (kw, bonus) in strategicLandingPortKeywords where name.contains(kw) {
            score += bonus
            break
        }
        if isCapital { score += 32.0 }
        if portAlreadyHeldByAttacker { score += 42.0 }
        let garrisonPenalty = min(55.0, enemyTroops / 1800.0)
        let fortPenalty = Double(max(0, defenseLevel - 1)) * 5.5
        return max(5.0, score - garrisonPenalty - fortPenalty)
    }

    /// 每 6 日为拥有制海权优势的交战海军强国自动编排最多 3 条并发两栖登陆轴线：
    /// ① 择定敌方高价值沿海名港（如上海/广州/香港/青岛/厦门/新加坡/诺曼底/西西里）；
    /// ② 写入多路护航队列触发舰队前出夺港与岸轰；
    /// ③ 当同海域制海权 ≥ 60%（或敌舰力极弱）时，自动抽调空闲远征军登船实施多点两栖登陆；
    /// ④ 已夺占港口后自动续派增援梯队借桥头堡免罚登岸。
    static func planJointAmphibiousOperations(
        _ r: JS,
        soa: WorldSoA,
        space: [Armies.Located],
        day: Int,
        playerNation: String?,
        manualSet: Set<String>,
        capitalProvs: Set<String>
    ) {
        guard day % 6 == 0, let sea = Naval.sea, let bridge = Armies.bridge,
              !r.portControl.isNull, !r.portControl.ports.isNull else { return }
        let fleets = Naval.fleets(r)
        guard !fleets.isEmpty else { return }
        let g = bridge.graph
        let provinces = r.world.provinces.asArray

        // 统计各国各连通海域舰队战力（含历史海军加成）与总舰数
        var powerByComp = [Int: [String: Double]]()
        var fleetCountByNation = [String: Int]()
        var shipsByNation = [String: Int]()
        for fl in fleets where fl.status.asString != "lost" && fl.ships.asInt > 0 {
            let fid = fl.id.asString
            let nid = fl.nationId.asString
            let rec = r.fleetPositions.records[fid]
            guard !rec.isNull else { continue }
            let loc = g.location(bridge.travel(rec))
            let face = g.faces.indices.contains(loc.cell) ? Int(g.faces[loc.cell]) : -1
            guard face >= 0 else { continue }
            let comp = sea.component(face)
            guard comp >= 0 else { continue }
            let sh = fl.ships.asInt
            let hull = min(1.0, max(0.15, (r.maritime.hulls[fid].optionalNumber ?? Double(sh * 100)) / Double(sh * 100)))
            let histMul = 1.0 + max(-0.45, Naval.historicalNavalBonus(r, nation: nid))
            let pow = Double(sh) * hull * histMul
            powerByComp[comp, default: [:]][nid, default: 0] += pow
            fleetCountByNation[nid, default: 0] += 1
            shipsByNation[nid, default: 0] += sh
        }

        // 预统计各州敌我驻军兵力
        var troopsByProv = [String: [String: Double]]()
        var armiesByNation = [String: [Armies.Located]]()
        for v in space where v.army.fieldString("status") != "destroyed" && v.army.troops.asNumber > 0 {
            let nid = v.army.fieldString("nationId")
            armiesByNation[nid, default: []].append(v)
            if let p = v.province {
                troopsByProv[p.fieldString("id"), default: [:]][nid, default: 0] += v.army.troops.asNumber
            }
        }

        let plansOut = JS.object()
        if r.regimes.campaignOrders.isNull { r.regimes.campaignOrders = JS.object() }

        for n in r.world.nations.asArray {
            let nid = n.id.asString
            guard nid != playerNation else { continue }
            let totalShips = shipsByNation[nid] ?? 0
            let totalFleets = fleetCountByNation[nid] ?? 0
            guard totalShips >= 5, totalFleets >= 1 else { continue }

            // 确认该国正处于对外战争
            var enemies = Set<String>()
            for other in r.world.nations.asArray {
                let oid = other.id.asString
                if oid != nid && soa.isAtWar(nid, oid) { enemies.insert(oid) }
            }
            guard !enemies.isEmpty else { continue }

            // 收集本国/友军可用的未封锁出发港（按海域分组）
            var embarkByComp = [Int: [Naval.Port]]()
            for pt in sea.ports {
                let comp = sea.component(pt.node)
                guard comp >= 0, let pi = soa.provIndex[pt.provinceId], pi < provinces.count else { continue }
                let ctrl = provinces[pi].fieldString("controller")
                if (ctrl == nid || soa.hasAccess(nid, ctrl))
                    && !MaritimeWarfare.isPortBlockaded(r, provinceId: pt.provinceId, landOwner: ctrl) {
                    embarkByComp[comp, default: []].append(pt)
                }
            }
            guard !embarkByComp.isEmpty else { continue }

            let maxAxes = (totalFleets >= 3 && totalShips >= 16) ? 3 : ((totalFleets >= 2 && totalShips >= 10) ? 2 : 1)
            struct TargetCand {
                let targetPid: String
                let provIdx: Int
                let comp: Int
                let embarkPid: String
                let score: Double
                let seaRatio: Double
                let enemySeaPow: Double
                let bridgeheadHeld: Bool
                let hasPort: Bool
            }
            let bridge = Armies.bridge
            var cands = [TargetCand]()
            var seenTargetPids = Set<String>()
            for pt in sea.ports {
                let comp = sea.component(pt.node)
                guard let embarks = embarkByComp[comp], !embarks.isEmpty,
                      let pi = soa.provIndex[pt.provinceId], pi < provinces.count else { continue }
                let pr = provinces[pi]
                let ctrl = pr.fieldString("controller")
                guard enemies.contains(ctrl) else { continue }
                let table = powerByComp[comp] ?? [:]
                let myPow = table[nid] ?? 0
                guard myPow > 0 else { continue }
                // 选距离目标最近的未封锁出发港（不再盲选 embarks.first！）
                let bestEmbark = embarks.min { a, b in
                    let da = jsHypot(a.center.x - pt.center.x, a.center.y - pt.center.y)
                    let db = jsHypot(b.center.x - pt.center.x, b.center.y - pt.center.y)
                    return da != db ? da < db : Collate.less(a.provinceId, b.provinceId)
                } ?? embarks[0]
                var foePow = 0.0
                for (fn, fv) in table where enemies.contains(fn) { foePow += fv }
                let ratio = (myPow + foePow) > 0 ? (myPow / (myPow + foePow)) : 0
                let pc = r.portControl.ports[pt.provinceId]
                let portOcc = pc.occupierId.optionalString ?? ""
                let held = portOcc == nid || (!portOcc.isEmpty && soa.hasAccess(nid, portOcc))
                let defLv = max(1, pr.defenseLevel.safeOptionalInt ?? 1)
                let isCap = capitalProvs.contains(pt.provinceId)
                var foeTroops = 0.0
                if let tally = troopsByProv[pt.provinceId] {
                    for (tn, tv) in tally where enemies.contains(tn) { foeTroops += tv }
                }
                let sc = scoreAmphibiousPortTarget(
                    name: pr.name.asString,
                    enemyTroops: foeTroops,
                    defenseLevel: defLv,
                    isCapital: isCap,
                    portAlreadyHeldByAttacker: held
                )
                seenTargetPids.insert(pt.provinceId)
                cands.append(TargetCand(
                    targetPid: pt.provinceId, provIdx: pi, comp: comp, embarkPid: bestEmbark.provinceId,
                    score: sc, seaRatio: ratio, enemySeaPow: foePow, bridgeheadHeld: held, hasPort: true
                ))
            }
            // v39.1.9：同步扫描同海域「无港沿海敌岛」（例如岛屿 39），彻底修复岛屿 8 舰船与陆军对邻近无港敌岛视而不见！
            if let bridge {
                for pi in 0..<provinces.count {
                    let pr = provinces[pi]
                    let pid = pr.fieldString("id")
                    guard !seenTargetPids.contains(pid) else { continue }
                    let ctrl = pr.fieldString("controller")
                    guard enemies.contains(ctrl) else { continue }
                    for (comp, embarks) in embarkByComp where !embarks.isEmpty {
                        guard PortSlotSystem.isProvinceCoastal(provinceIndex: pi, seaComponent: comp, bridge: bridge, sea: sea) else { continue }
                        let table = powerByComp[comp] ?? [:]
                        let myPow = table[nid] ?? 0
                        guard myPow > 0 else { continue }
                        let px = pr.center.x.asNumber, py = pr.center.y.asNumber
                        let bestEmbark = embarks.min { a, b in
                            let da = jsHypot(a.center.x - px, a.center.y - py)
                            let db = jsHypot(b.center.x - px, b.center.y - py)
                            return da != db ? da < db : Collate.less(a.provinceId, b.provinceId)
                        } ?? embarks[0]
                        var foePow = 0.0
                        for (fn, fv) in table where enemies.contains(fn) { foePow += fv }
                        let ratio = (myPow + foePow) > 0 ? (myPow / (myPow + foePow)) : 0
                        let defLv = max(1, pr.defenseLevel.safeOptionalInt ?? 1)
                        let isCap = capitalProvs.contains(pid)
                        var foeTroops = 0.0
                        if let tally = troopsByProv[pid] {
                            for (tn, tv) in tally where enemies.contains(tn) { foeTroops += tv }
                        }
                        let distBonus = max(0.0, 26.0 - jsHypot(bestEmbark.center.x - px, bestEmbark.center.y - py) * 0.06)
                        let sc = scoreAmphibiousPortTarget(
                            name: pr.name.asString,
                            enemyTroops: foeTroops,
                            defenseLevel: defLv,
                            isCapital: isCap,
                            portAlreadyHeldByAttacker: false
                        ) * 0.92 + distBonus
                        seenTargetPids.insert(pid)
                        cands.append(TargetCand(
                            targetPid: pid, provIdx: pi, comp: comp, embarkPid: bestEmbark.provinceId,
                            score: sc, seaRatio: ratio, enemySeaPow: foePow, bridgeheadHeld: false, hasPort: false
                        ))
                        break
                    }
                }
            }
            guard !cands.isEmpty else { continue }
            cands.sort { a, b in
                if abs(a.score - b.score) > 1e-4 { return a.score > b.score }
                return Collate.less(a.targetPid, b.targetPid)
            }
            let chosen = Array(cands.prefix(maxAxes))

            // 选出可派出的空闲远征陆军（保留至少 1-2 支留守本土，跳过交战/撤退/玩家手操/已在渡海部队）
            let allMyArmies = armiesByNation[nid] ?? []
            let homeReserve = max(1, min(3, allMyArmies.count / 3))
            let seaCap = max(0, MaritimeWarfare.seaTransportCapacity(r, nation: nid))
            var inUse = MaritimeWarfare.activeSeaTransports(r, nation: nid)
            let minExpTroops = AIConfig.current.autoMerge.minExpeditionaryArmyTroops
            var available = allMyArmies.filter { v in
                guard let pr = v.province else { return false }
                let aid = v.army.fieldString("id")
                let st = v.army.fieldString("status")
                if st == "fighting" || st == "retreating" || manualSet.contains(aid) { return false }
                if v.army.troops.asNumber < minExpTroops { return false }
                let ctrl = pr.fieldString("controller")
                guard ctrl == nid || soa.hasAccess(nid, ctrl) else { return false }
                // 跳过已在执行有效两栖战役军令的部队
                let co = r.regimes.campaignOrders[aid]
                if !co.isNull && co.amphibious.isTruthy && (co.untilDay.safeOptionalInt ?? 0) >= day { return false }
                return true
            }
            available.sort { a, b in a.army.troops.asNumber > b.army.troops.asNumber }
            var usableCount = max(0, available.count - homeReserve)
            let prof = AIProfile.evaluate(r, nationId: nid, soa: soa)

            let opArr = JS.array()
            for tgt in chosen {
                // Phase 2: 始终为每条登陆轴线推送高优先级海军护航与岸轰请求（包含无港敌岛）
                Naval.enqueueEscortRequest(
                    r,
                    nation: nid,
                    embarkProvId: tgt.embarkPid,
                    targetProvId: tgt.targetPid,
                    seaComp: tgt.comp,
                    priority: tgt.bridgeheadHeld ? 4 : 3
                )
                // 高协同国家严守制海权≥60%才起航；低协同国家可能直接冒险发船
                let requiredRatio = prof.requiresStrictEscort ? 0.60 : (prof.isLooseCoordination ? 0.25 : 0.45)
                let ready = tgt.seaRatio >= requiredRatio || tgt.enemySeaPow < 1.5
                var phase = ready ? (tgt.bridgeheadHeld ? "reinforcing" : "launching") : "securing_sea"
                var launchedArmyId = ""
                if ready && usableCount > 0 && inUse < seaCap, let pick = available.first {
                    let aid = pick.army.fieldString("id")
                    // v39.1.9 修复致命字段名不匹配：同时写入 targetId / untilDay / role（与 ArmyOrders 读取契约完全一致！）
                    let co = JS.object()
                    co.targetId = JS(tgt.targetPid)
                    co.target = JS(tgt.targetPid)
                    co.untilDay = JS(day + 24)
                    co.role = JS("assault")
                    co.amphibious = JS(true)
                    co.day = JS(day)
                    r.regimes.campaignOrders[aid] = co
                    if ArmyOrders.issue(r, aid, .move(province: tgt.provIdx, retreat: false), space: space, here: pick, soa: soa) {
                        launchedArmyId = aid
                        available.removeFirst()
                        usableCount -= 1
                        inUse += 1
                    } else {
                        r.regimes.campaignOrders.delete(aid)
                        phase = "staging"
                    }
                }
                let op = JS.object()
                op.targetPid = JS(tgt.targetPid)
                op.phase = JS(phase)
                op.seaControl = JS((tgt.seaRatio * 100.0).rounded() / 100.0)
                op.bridgehead = JS(tgt.bridgeheadHeld)
                if !launchedArmyId.isEmpty { op.armyId = JS(launchedArmyId) }
                opArr.push(op)
            }
            plansOut[nid] = opArr
        }
        r.regimes.amphibiousPlans = plansOut
    }
}
