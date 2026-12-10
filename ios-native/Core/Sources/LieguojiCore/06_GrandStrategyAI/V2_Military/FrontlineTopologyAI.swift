import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 2：战区拓扑与战线几何解析引擎（Frontline Topology AI）。
///
/// 核心职责：
/// 1. **自动战区切分（Theater Segmentation）**：通过连通分量分解自动将多线战争拆分为独立战区（如西线、东线、南洋海战区），
///    分别计算各战区的战略权重、兵力配比与主次优先级，彻底根治「全国主力扎堆一条边、另一边门户洞开」；
/// 2. **战线连续带与左/中/右翼区段划分（Frontline Belt & Wing Sectors）**：沿前沿主轴坐标投影将战线划分为左翼、中路、右翼与侧翼，
///    为双翼钳形合围与声东击西提供真实的几何翼侧骨架；
/// 3. **图论蜂腰/关隘/割点识别（Tarjan Articulation & Chokepoints）**：利用 Tarjan 深度优先算法在州郡邻接图上找出敌我双方的「割点州」（失守即导致国土腰斩断供）
///    以及山地峡口、大河渡口、半岛颈部等必争咽喉要冲；
/// 4. **直捣都城最优走廊搜索（Weighted Capital Corridor Dijkstra）**：绕开 Lv.6+ 超级要塞与峻岭，寻出通向敌国都城或重港的最低摩擦突击走廊；
/// 5. **突出部与口袋几何诊断（Salient & Pocket Geometry）**：实时计算双方每一前沿州的包夹度、后撤喉道宽度与翼侧暴露系数，
///    直接驱动 `EncirclementBreakoutAI` 的合围封口与保命突围。
public enum FrontlineTopologyAI {

    // MARK: - 1. 强类型数据结构

    /// 战线几何区段归属（左翼 / 中路 / 右翼 / 侧翼突出 / 沿海登陆带）。
    public enum SectorWing: String, Codable, CaseIterable, Sendable {
        case leftWing = "left_wing"
        case center = "center"
        case rightWing = "right_wing"
        case deepSalient = "deep_salient"
        case coastalFront = "coastal_front"

        public var label: String {
            switch self {
            case .leftWing:     return "左翼战线"
            case .center:       return "中路战线"
            case .rightWing:    return "右翼战线"
            case .deepSalient:  return "突出部"
            case .coastalFront: return "滨海战线"
            }
        }
    }

    /// 州郡战略地形咽喉分类。
    public enum ChokepointKind: String, Codable, CaseIterable, Sendable {
        case none = "none"
        case articulationBridge = "articulation_bridge" // 割点蜂腰：失守即国土腰斩断供
        case mountainPass = "mountain_pass"             // 山地雄关：极难正面强攻，宜守或绕行
        case riverCrossing = "river_crossing"           // 大河津渡：天然防线与桥头堡
        case peninsulaNeck = "peninsula_neck"           // 半岛咽喉：封口即可包饺子
        case capitalGate = "capital_gate"               // 京畿门户：都城外围屏藩要冲
        case maritimeHub = "maritime_hub"               // 跨海重港：远征投送与海陆生命线

        public var tacticalWeight: Double {
            switch self {
            case .none:               return 0.0
            case .articulationBridge: return 46.0
            case .mountainPass:       return 30.0
            case .riverCrossing:      return 26.0
            case .peninsulaNeck:      return 38.0
            case .capitalGate:        return 42.0
            case .maritimeHub:        return 32.0
            }
        }
    }

    /// 单个前沿或近前沿州的拓扑特征分析。
    public struct FrontProvinceNode: Equatable, Sendable {
        public let provinceIdx: Int
        public let isFriendly: Bool
        public let theaterId: Int
        public let wing: SectorWing
        public let chokepoint: ChokepointKind
        /// 周围接壤敌州的数量。
        public let hostileNeighborCount: Int
        /// 周围接壤己方/友邦州的数量。
        public let friendlyNeighborCount: Int
        /// 突出部暴露度（0.0–1.0；≥ 0.65 表示深陷敌阵三面受敌，极易被包抄断供）。
        public let salientExposure: Double
        /// 相对敌方前沿的凹陷包抄度（若为敌州，≥ 0.60 表示我方已对其形成半包围，极易钳形封口）。
        public let pocketVulnerability: Double
        /// 沿战线主轴的归一化投影坐标（0.0 = 左端，1.0 = 右端）。
        public let axisCoordinate: Double
        /// 是否属于敌方高防要塞带（Lv.4+）。
        public let isFortifiedBelt: Bool
        /// 通向最近战略重心（敌都城或己都城）的拓扑加权距离。
        public let corridorCostToObjective: Double
    }

    /// 单个独立战区区段（例如某战区的左翼 / 中路 / 右翼）。
    public struct FrontSector: Equatable, Sendable {
        public let sectorId: String
        public let theaterId: Int
        public let wing: SectorWing
        public let friendlyProvinces: [Int]
        public let enemyProvinces: [Int]
        public let friendlyTroops: Double
        public let enemyTroops: Double
        public let averageEnemyDefense: Double
        public let averageFriendlyDefense: Double
        public let terrainPassability: Double
        public let hasSuperFortress: Bool
        public let hasExposedEnemySalient: Bool
        public let centerX: Double
        public let centerY: Double
        /// 本区段适合作为主攻突破口的综合评分（越高越适合打穿插/闪击）。
        public let offensiveSuitability: Double
        /// 本区段面临失守穿插的防守危机评分。
        public let defensiveUrgency: Double
        /// 推荐分配至本区段的战区兵力占比（0.05–0.65）。
        public let recommendedTroopShare: Double
    }

    /// 单个独立战区（由相邻敌我接触面聚类而成）。
    public struct TheaterRegion: Equatable, Sendable {
        public let theaterId: Int
        public let primaryEnemyNationIdx: Int
        public let isOverseasTheater: Bool
        public let friendlyFrontProvinces: [Int]
        public let enemyFrontProvinces: [Int]
        public let sectors: [FrontSector]
        public let friendlyTroopsNearFront: Double
        public let enemyTroopsNearFront: Double
        public let theaterImportanceWeight: Double
        public let recommendedNationalShare: Double
        /// 通往敌核心目标（都城/大港）的最优突破走廊州序列（最多 6 步）。
        public let optimalAdvanceCorridor: [Int]
        /// 本战区最适合作为主攻突破口的左/中/右翼。
        public let preferredAttackWing: SectorWing
        /// 本战区最危险的防守区段。
        public let mostThreatenedWing: SectorWing
        public let centerX: Double
        public let centerY: Double
    }

    /// 国家当日完整战区拓扑图谱（供势场、战役学说、合围、解围与预备队共享）。
    public struct TopologyAnalysis: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let theaters: [TheaterRegion]
        public let frontNodes: [Int: FrontProvinceNode]
        /// 己方领土中的割点州（一旦丢掉将导致国土截断、后方部队全员断供）。
        public let friendlyArticulationProvinces: Set<Int>
        /// 敌方领土中的割点州（优先穿插打击目标：打下即可腰斩敌军补给！）。
        public let enemyArticulationProvinces: Set<Int>
        /// 己方重点咽喉关隘与京畿屏藩（防御/筑垒优先保障）。
        public let friendlyChokepoints: [Int]
        /// 敌方致命咽喉与颈部弱点（合围与突破高价值目标）。
        public let enemyChokepoints: [Int]
        /// 全境多线作战系数（1 = 单线作战，2 = 双线受敌，≥ 3 = 多面受敌，显著影响内线机动与保守度）。
        public let activeFrontCount: Int
        /// 是否拥有「内线机动」几何优势（各战区彼此距离近且本土连通，可快速调兵各各击破）。
        public let hasInteriorLinesAdvantage: Bool
    }

    // MARK: - 2. 战区拓扑总解析入口

    /// 单遍图论解析全国战线、多战区、割点蜂腰、突出部几何与直捣敌都走廊。
    public static func analyze(
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        soa: WorldSoA
    ) -> TopologyAnalysis {
        let pCount = ctx.provinces.count
        let enemySet = Set(ctx.enemyNationIndices)
        let allySet = Set(ctx.alliedNationIndices)

        // 1. 识别己方全部实控州与敌方实控州，分别跑 Tarjan 割点算法找出「腰斩咽喉州」
        var myOwned = Set<Int>()
        var enemyOwned = Set<Int>()
        for pi in 0..<pCount {
            let c = ctx.provinces[pi].controllerIdx
            if c == ctx.nationIdx || allySet.contains(c) {
                myOwned.insert(pi)
            } else if enemySet.contains(c) {
                enemyOwned.insert(pi)
            }
        }
        let myArticulations = findArticulationPoints(nodes: myOwned, soa: soa, pCount: pCount)
        let enemyArticulations = findArticulationPoints(nodes: enemyOwned, soa: soa, pCount: pCount)

        // 2. 提取陆路接壤的一线友好前沿州与敌方前沿州
        var friendlyFrontSet = Set<Int>()
        var enemyFrontSet = Set<Int>()
        for pi in myOwned {
            let s = Int(soa.adjOffsets[pi]), e = Int(soa.adjOffsets[pi + 1])
            for edge in s..<e {
                let nb = Int(soa.adjList[edge])
                if enemyOwned.contains(nb) {
                    friendlyFrontSet.insert(pi)
                    enemyFrontSet.insert(nb)
                }
            }
            if ctx.provinces[pi].enemyTroops > 0.0 || ctx.provinces[pi].isUnderSiege {
                friendlyFrontSet.insert(pi)
            }
        }

        // 3. 将接壤前沿州按 2-hop 空间连通性聚类为独立战区（Theater）
        let combinedFront = friendlyFrontSet.union(enemyFrontSet)
        let theaterClusters = clusterFrontIntoTheaters(
            frontNodes: combinedFront,
            friendlyFront: friendlyFrontSet,
            enemyFront: enemyFrontSet,
            ctx: ctx,
            soa: soa
        )

        // 4. 若无陆路接壤战区（纯海岛跨海交战），则为主要敌方沿海集团建立跨海战区
        var rawClusters = theaterClusters
        if rawClusters.isEmpty && !enemyOwned.isEmpty {
            rawClusters = buildOverseasTheaterClusters(enemyOwned: enemyOwned, ctx: ctx, soa: soa)
        }

        // 5. 识别己方与敌方都城屏藩州（距都城 1 跳的所有邻州）
        var friendlyCapGates = Set<Int>()
        var enemyCapGates = Set<Int>()
        for pi in 0..<pCount where ctx.provinces[pi].isCapital {
            let isMine = (ctx.provinces[pi].controllerIdx == ctx.nationIdx)
            let isEnemy = enemySet.contains(ctx.provinces[pi].controllerIdx)
            guard isMine || isEnemy else { continue }
            let s = Int(soa.adjOffsets[pi]), e = Int(soa.adjOffsets[pi + 1])
            for edge in s..<e {
                let nb = Int(soa.adjList[edge])
                if nb >= 0 && nb < pCount {
                    if isMine && myOwned.contains(nb) { friendlyCapGates.insert(nb) }
                    if isEnemy && enemyOwned.contains(nb) { enemyCapGates.insert(nb) }
                }
            }
        }

        // 6. 对每个独立战区进行主轴投影、三翼区段划分、最优突击走廊搜索与权重评估
        var frontNodes = [Int: FrontProvinceNode]()
        var theaters = [TheaterRegion]()
        var friendlyChokes = [(pi: Int, weight: Double)]()
        var enemyChokes = [(pi: Int, weight: Double)]()

        for (tIdx, cluster) in rawClusters.enumerated() {
            let fList = cluster.friendly.sorted()
            let eList = cluster.enemy.sorted()
            let isOverseas = cluster.isOverseas

            // 计算该战区前沿几何重心与主轴切向量（协方差最大特征方向，确定性无随机数）
            let allPts = (fList + eList).map { (idx: $0, x: ctx.provinces[$0].x, y: ctx.provinces[$0].y) }
            let (cx, cy, axisX, axisY) = computePrincipalAxis(points: allPts)

            // 将战区各州沿主轴投影归一化至 [0, 1]，均匀切分左翼 / 中路 / 右翼
            let projections = projectOntoAxis(indices: fList + eList, cx: cx, cy: cy, ax: axisX, ay: axisY, ctx: ctx)

            // 计算该战区的主战敌国
            var enemyWeightByNation = [Int: Double]()
            for epi in eList {
                let c = ctx.provinces[epi].controllerIdx
                if enemySet.contains(c) {
                    let w = 1.0 + (intel.cellsByProvince[epi]?.estimatedEnemyTroops ?? ctx.provinces[epi].enemyTroops) * 0.001
                    enemyWeightByNation[c, default: 0] += w
                }
            }
            let primaryEnemy = enemyWeightByNation.sorted { a, b in
                if abs(a.value - b.value) > 1e-4 { return a.value > b.value }
                return a.key < b.key
            }.first?.key ?? (ctx.enemyNationIndices.first ?? -1)

            // 搜索通往该敌国核心目标（都城优先，次选大港）的最优突破走廊
            let corridor = computeOptimalAdvanceCorridor(
                friendlyStarts: fList,
                targetEnemyNation: primaryEnemy,
                ctx: ctx,
                intel: intel,
                soa: soa
            )
            let corridorCostMap = buildCorridorCostMap(corridor: corridor, enemyList: eList, ctx: ctx)

            // 填充逐州拓扑节点特征
            var wingFriendly: [SectorWing: [Int]] = [:]
            var wingEnemy: [SectorWing: [Int]] = [:]
            for pi in fList {
                let p = ctx.provinces[pi]
                let (hCnt, fCnt) = countNeighborAffiliation(pi: pi, myOwned: myOwned, enemyOwned: enemyOwned, soa: soa)
                let deg = max(1, hCnt + fCnt)
                let exposure = MilitaryV2.clamp(Double(hCnt) / Double(deg) + (hCnt >= 3 ? 0.18 : 0.0), 0.0, 1.0)
                let proj = projections[pi] ?? 0.5
                let wing: SectorWing = isOverseas ? .coastalFront : (exposure >= 0.68 ? .deepSalient : wingFromProjection(proj))
                let choke = classifyChokepoint(
                    pi: pi,
                    isFriendly: true,
                    isArticulation: myArticulations.contains(pi),
                    isCapGate: friendlyCapGates.contains(pi),
                    hCnt: hCnt,
                    fCnt: fCnt,
                    ctx: ctx
                )
                let node = FrontProvinceNode(
                    provinceIdx: pi,
                    isFriendly: true,
                    theaterId: tIdx,
                    wing: wing,
                    chokepoint: choke,
                    hostileNeighborCount: hCnt,
                    friendlyNeighborCount: fCnt,
                    salientExposure: exposure,
                    pocketVulnerability: 0.0,
                    axisCoordinate: proj,
                    isFortifiedBelt: p.defenseLevel >= 4.0,
                    corridorCostToObjective: corridorCostMap[pi] ?? 50.0
                )
                frontNodes[pi] = node
                wingFriendly[wing, default: []].append(pi)
                if choke != .none {
                    friendlyChokes.append((pi, choke.tacticalWeight + (p.isCapital ? 25.0 : 0.0)))
                }
            }

            for pi in eList {
                let p = ctx.provinces[pi]
                let (hCnt, fCnt) = countNeighborAffiliation(pi: pi, myOwned: enemyOwned, enemyOwned: myOwned, soa: soa)
                // 对敌州而言，hCnt 是相邻的我方州数，fCnt 是相邻的敌方州数
                let deg = max(1, hCnt + fCnt)
                let pocketVuln = MilitaryV2.clamp(Double(hCnt) / Double(deg) + (fCnt <= 1 ? 0.25 : 0.0), 0.0, 1.0)
                let proj = projections[pi] ?? 0.5
                let wing: SectorWing = isOverseas ? .coastalFront : (pocketVuln >= 0.66 ? .deepSalient : wingFromProjection(proj))
                let choke = classifyChokepoint(
                    pi: pi,
                    isFriendly: false,
                    isArticulation: enemyArticulations.contains(pi),
                    isCapGate: enemyCapGates.contains(pi),
                    hCnt: hCnt,
                    fCnt: fCnt,
                    ctx: ctx
                )
                let node = FrontProvinceNode(
                    provinceIdx: pi,
                    isFriendly: false,
                    theaterId: tIdx,
                    wing: wing,
                    chokepoint: choke,
                    hostileNeighborCount: hCnt,
                    friendlyNeighborCount: fCnt,
                    salientExposure: pocketVuln,
                    pocketVulnerability: pocketVuln,
                    axisCoordinate: proj,
                    isFortifiedBelt: p.defenseLevel >= 4.0,
                    corridorCostToObjective: corridorCostMap[pi] ?? 50.0
                )
                frontNodes[pi] = node
                wingEnemy[wing, default: []].append(pi)
                if choke != .none {
                    enemyChokes.append((pi, choke.tacticalWeight + (p.isCapital ? 30.0 : 0.0)))
                }
            }

            // 构造该战区的区段列表（左/中/右/突出部/沿海）并计算兵力配比
            let sectors = buildTheaterSectors(
                theaterId: tIdx,
                wingFriendly: wingFriendly,
                wingEnemy: wingEnemy,
                frontNodes: frontNodes,
                ctx: ctx,
                intel: intel
            )
            let prefAtkWing = sectors.max { a, b in
                if abs(a.offensiveSuitability - b.offensiveSuitability) > 1e-4 { return a.offensiveSuitability < b.offensiveSuitability }
                return a.wing.rawValue > b.wing.rawValue
            }?.wing ?? .center
            let worstDefWing = sectors.max { a, b in
                if abs(a.defensiveUrgency - b.defensiveUrgency) > 1e-4 { return a.defensiveUrgency < b.defensiveUrgency }
                return a.wing.rawValue > b.wing.rawValue
            }?.wing ?? .center

            let fNear = fList.reduce(0.0) { $0 + ctx.provinces[$1].friendlyTroops }
            let eNear = eList.reduce(0.0) { $0 + (intel.cellsByProvince[$1]?.estimatedEnemyTroops ?? ctx.provinces[$1].enemyTroops) }
            var imp = Double(fList.count + eList.count) * 4.5 + eNear * 0.008
            if fList.contains(where: { ctx.provinces[$0].isCapital || friendlyCapGates.contains($0) }) { imp += 60.0 }
            if eList.contains(where: { ctx.provinces[$0].isCapital || enemyCapGates.contains($0) }) { imp += 45.0 }
            if fList.contains(where: { ctx.provinces[$0].isUnderSiege }) { imp += 38.0 }
            if isOverseas { imp *= (0.55 + ctx.eraProfile.amphibiousAffinity * 0.35) }

            theaters.append(TheaterRegion(
                theaterId: tIdx,
                primaryEnemyNationIdx: primaryEnemy,
                isOverseasTheater: isOverseas,
                friendlyFrontProvinces: fList,
                enemyFrontProvinces: eList,
                sectors: sectors,
                friendlyTroopsNearFront: fNear,
                enemyTroopsNearFront: eNear,
                theaterImportanceWeight: max(10.0, imp),
                recommendedNationalShare: 1.0,
                optimalAdvanceCorridor: corridor,
                preferredAttackWing: prefAtkWing,
                mostThreatenedWing: worstDefWing,
                centerX: cx,
                centerY: cy
            ))
        }

        // 7. 归一化各战区的国家兵力推荐分配比例（多线作战智能均衡分兵）
        let totalImp = max(1.0, theaters.reduce(0.0) { $0 + $1.theaterImportanceWeight })
        let normalizedTheaters = theaters.map { t in
            TheaterRegion(
                theaterId: t.theaterId,
                primaryEnemyNationIdx: t.primaryEnemyNationIdx,
                isOverseasTheater: t.isOverseasTheater,
                friendlyFrontProvinces: t.friendlyFrontProvinces,
                enemyFrontProvinces: t.enemyFrontProvinces,
                sectors: t.sectors,
                friendlyTroopsNearFront: t.friendlyTroopsNearFront,
                enemyTroopsNearFront: t.enemyTroopsNearFront,
                theaterImportanceWeight: t.theaterImportanceWeight,
                recommendedNationalShare: MilitaryV2.clamp(t.theaterImportanceWeight / totalImp, 0.10, 1.0),
                optimalAdvanceCorridor: t.optimalAdvanceCorridor,
                preferredAttackWing: t.preferredAttackWing,
                mostThreatenedWing: t.mostThreatenedWing,
                centerX: t.centerX,
                centerY: t.centerY
            )
        }

        friendlyChokes.sort { a, b in abs(a.weight - b.weight) > 1e-4 ? a.weight > b.weight : a.pi < b.pi }
        enemyChokes.sort { a, b in abs(a.weight - b.weight) > 1e-4 ? a.weight > b.weight : a.pi < b.pi }

        // 判断是否具备内线作战几何优势（≥2 个陆路战区且己方核心国土连通紧凑）
        let landTheaters = normalizedTheaters.filter { !$0.isOverseasTheater }
        let interiorLines: Bool = {
            guard landTheaters.count >= 2 else { return false }
            let d = jsHypot(landTheaters[0].centerX - landTheaters[1].centerX, landTheaters[0].centerY - landTheaters[1].centerY)
            return d <= 420.0 && myArticulations.count <= max(3, myOwned.count / 6)
        }()

        return TopologyAnalysis(
            nationId: ctx.nationId,
            day: ctx.day,
            theaters: normalizedTheaters,
            frontNodes: frontNodes,
            friendlyArticulationProvinces: myArticulations,
            enemyArticulationProvinces: enemyArticulations,
            friendlyChokepoints: friendlyChokes.prefix(10).map(\.pi),
            enemyChokepoints: enemyChokes.prefix(10).map(\.pi),
            activeFrontCount: max(1, normalizedTheaters.count),
            hasInteriorLinesAdvantage: interiorLines
        )
    }

    // MARK: - 3. Tarjan 割点（Articulation Point）算法（迭代版，零栈溢出风险！）

    /// 在子图 `nodes` 上执行迭代式 Tarjan 割点搜索，找出移除后会导致子图分裂的咽喉州。
    public static func findArticulationPoints(nodes: Set<Int>, soa: WorldSoA, pCount: Int) -> Set<Int> {
        guard nodes.count >= 4 else { return [] }
        let sortedNodes = nodes.sorted()
        var disc = [Int: Int](minimumCapacity: nodes.count)
        var low = [Int: Int](minimumCapacity: nodes.count)
        var parent = [Int: Int](minimumCapacity: nodes.count)
        var childCount = [Int: Int](minimumCapacity: nodes.count)
        var artPoints = Set<Int>()
        var timer = 0

        struct Frame {
            let u: Int
            var edgePos: Int
            let edgeEnd: Int
        }

        for root in sortedNodes where disc[root] == nil {
            timer += 1
            disc[root] = timer
            low[root] = timer
            parent[root] = -1
            childCount[root] = 0
            var stack = [Frame(u: root, edgePos: Int(soa.adjOffsets[root]), edgeEnd: Int(soa.adjOffsets[root + 1]))]

            while !stack.isEmpty {
                let topIdx = stack.count - 1
                let u = stack[topIdx].u
                if stack[topIdx].edgePos < stack[topIdx].edgeEnd {
                    let e = stack[topIdx].edgePos
                    stack[topIdx].edgePos += 1
                    let v = Int(soa.adjList[e])
                    guard v >= 0 && v < pCount && nodes.contains(v) else { continue }
                    if disc[v] == nil {
                        parent[v] = u
                        childCount[u, default: 0] += 1
                        timer += 1
                        disc[v] = timer
                        low[v] = timer
                        stack.append(Frame(u: v, edgePos: Int(soa.adjOffsets[v]), edgeEnd: Int(soa.adjOffsets[v + 1])))
                    } else if v != (parent[u] ?? -1) {
                        if let dv = disc[v], let lu = low[u], dv < lu {
                            low[u] = dv
                        }
                    }
                } else {
                    stack.removeLast()
                    if let p = parent[u], p != -1 {
                        let lu = low[u] ?? 0
                        let lp = low[p] ?? 0
                        if lu < lp { low[p] = lu }
                        let dp = disc[p] ?? 0
                        if (parent[p] ?? -1) != -1 && lu >= dp {
                            artPoints.insert(p)
                        }
                    } else if (childCount[u] ?? 0) >= 2 {
                        artPoints.insert(u)
                    }
                }
            }
        }
        return artPoints
    }

    // MARK: - 4. 战区聚类、主轴投影与直捣敌都加权走廊 Dijkstra

    private struct RawCluster {
        let friendly: Set<Int>
        let enemy: Set<Int>
        let isOverseas: Bool
    }

    private static func clusterFrontIntoTheaters(
        frontNodes: Set<Int>,
        friendlyFront: Set<Int>,
        enemyFront: Set<Int>,
        ctx: MilitaryV2.NationBattleContext,
        soa: WorldSoA
    ) -> [RawCluster] {
        guard !frontNodes.isEmpty else { return [] }
        let pCount = ctx.provinces.count
        var visited = Set<Int>()
        var clusters = [RawCluster]()

        for seed in frontNodes.sorted() where !visited.contains(seed) {
            var q = [seed]
            visited.insert(seed)
            var head = 0
            var fSet = Set<Int>()
            var eSet = Set<Int>()

            while head < q.count {
                let u = q[head]
                head += 1
                if friendlyFront.contains(u) { fSet.insert(u) }
                if enemyFront.contains(u) { eSet.insert(u) }

                // 1 跳邻接直接连通；若经由 1 个己方中间州也可桥接同一战线
                let s = Int(soa.adjOffsets[u]), e = Int(soa.adjOffsets[u + 1])
                for edge in s..<e {
                    let v = Int(soa.adjList[edge])
                    guard v >= 0 && v < pCount else { continue }
                    if frontNodes.contains(v) && !visited.contains(v) {
                        visited.insert(v)
                        q.append(v)
                    } else if ctx.provinces[v].controllerIdx == ctx.nationIdx {
                        let s2 = Int(soa.adjOffsets[v]), e2 = Int(soa.adjOffsets[v + 1])
                        for edge2 in s2..<e2 {
                            let w = Int(soa.adjList[edge2])
                            if frontNodes.contains(w) && !visited.contains(w) {
                                visited.insert(w)
                                q.append(w)
                            }
                        }
                    }
                }
            }
            if !fSet.isEmpty || !eSet.isEmpty {
                clusters.append(RawCluster(friendly: fSet, enemy: eSet, isOverseas: false))
            }
        }
        return clusters
    }

    private static func buildOverseasTheaterClusters(
        enemyOwned: Set<Int>,
        ctx: MilitaryV2.NationBattleContext,
        soa: WorldSoA
    ) -> [RawCluster] {
        var coastalEnemy = Set<Int>()
        for pi in enemyOwned where ctx.provinces[pi].isPort || ctx.provinces[pi].isCapital {
            coastalEnemy.insert(pi)
        }
        if coastalEnemy.isEmpty {
            for pi in enemyOwned.sorted().prefix(8) { coastalEnemy.insert(pi) }
        }
        var myPorts = Set<Int>()
        for pi in 0..<ctx.provinces.count where ctx.provinces[pi].controllerIdx == ctx.nationIdx && ctx.provinces[pi].isPort {
            myPorts.insert(pi)
        }
        guard !coastalEnemy.isEmpty else { return [] }
        return [RawCluster(friendly: myPorts, enemy: coastalEnemy, isOverseas: true)]
    }

    /// 计算点集的几何重心与 2D 协方差矩阵主特征方向（确定性符号定向：优先指向东/南）。
    private static func computePrincipalAxis(points: [(idx: Int, x: Double, y: Double)]) -> (cx: Double, cy: Double, ax: Double, ay: Double) {
        guard !points.isEmpty else { return (0, 0, 1, 0) }
        let n = Double(points.count)
        let cx = points.reduce(0.0) { $0 + $1.x } / n
        let cy = points.reduce(0.0) { $0 + $1.y } / n
        var sxx = 0.0, syy = 0.0, sxy = 0.0
        for pt in points {
            let dx = pt.x - cx
            let dy = pt.y - cy
            sxx += dx * dx
            syy += dy * dy
            sxy += dx * dy
        }
        let angle = 0.5 * atan2(2.0 * sxy, sxx - syy)
        var ax = cos(angle)
        var ay = sin(angle)
        // 统一朝向符号，确保左右翼定义跨帧稳定不翻转
        if ax < -1e-6 || (abs(ax) <= 1e-6 && ay < 0.0) {
            ax = -ax
            ay = -ay
        }
        return (cx, cy, ax, ay)
    }

    private static func projectOntoAxis(
        indices: [Int],
        cx: Double, cy: Double, ax: Double, ay: Double,
        ctx: MilitaryV2.NationBattleContext
    ) -> [Int: Double] {
        guard !indices.isEmpty else { return [:] }
        var raw = [Int: Double](minimumCapacity: indices.count)
        var lo = Double.greatestFiniteMagnitude
        var hi = -Double.greatestFiniteMagnitude
        for pi in indices {
            let v = (ctx.provinces[pi].x - cx) * ax + (ctx.provinces[pi].y - cy) * ay
            raw[pi] = v
            if v < lo { lo = v }
            if v > hi { hi = v }
        }
        let span = max(1e-4, hi - lo)
        var out = [Int: Double](minimumCapacity: indices.count)
        for (pi, v) in raw {
            out[pi] = MilitaryV2.clamp((v - lo) / span, 0.0, 1.0)
        }
        return out
    }

    private static func wingFromProjection(_ t: Double) -> SectorWing {
        if t < 0.33 { return .leftWing }
        if t > 0.67 { return .rightWing }
        return .center
    }

    private static func countNeighborAffiliation(
        pi: Int,
        myOwned: Set<Int>,
        enemyOwned: Set<Int>,
        soa: WorldSoA
    ) -> (hostile: Int, friendly: Int) {
        let s = Int(soa.adjOffsets[pi]), e = Int(soa.adjOffsets[pi + 1])
        var h = 0, f = 0
        for edge in s..<e {
            let nb = Int(soa.adjList[edge])
            if enemyOwned.contains(nb) { h += 1 }
            else if myOwned.contains(nb) { f += 1 }
        }
        return (h, f)
    }

    private static func classifyChokepoint(
        pi: Int,
        isFriendly: Bool,
        isArticulation: Bool,
        isCapGate: Bool,
        hCnt: Int,
        fCnt: Int,
        ctx: MilitaryV2.NationBattleContext
    ) -> ChokepointKind {
        let p = ctx.provinces[pi]
        if isArticulation { return .articulationBridge }
        if isCapGate || p.isCapital { return .capitalGate }
        if fCnt == 1 && hCnt >= 1 { return .peninsulaNeck }
        if p.terrain.isMountain && (hCnt + fCnt <= 4) { return .mountainPass }
        if p.terrain.hasMajorRiver { return .riverCrossing }
        if p.isPort { return .maritimeHub }
        return .none
    }

    /// 加权 Dijkstra 搜索从我方前沿进入敌国腹地直捣都城/核心大港的最优低阻突破走廊（避开超级要塞与高阻山地）。
    public static func computeOptimalAdvanceCorridor(
        friendlyStarts: [Int],
        targetEnemyNation: Int,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        soa: WorldSoA
    ) -> [Int] {
        guard !friendlyStarts.isEmpty, targetEnemyNation >= 0 else { return [] }
        let pCount = ctx.provinces.count
        let enemySet = Set(ctx.enemyNationIndices)

        // 确定战略终极目标：敌国都城优先，次选敌国人口/城防核心重港
        var goalIdx = -1
        var bestGoalScore = -1e9
        for pi in 0..<pCount where ctx.provinces[pi].controllerIdx == targetEnemyNation {
            let p = ctx.provinces[pi]
            var sc = p.population * 0.0001 + (p.isPort ? 25.0 : 0.0)
            if p.isCapital { sc += 200.0 }
            if sc > bestGoalScore {
                bestGoalScore = sc
                goalIdx = pi
            }
        }
        guard goalIdx >= 0 else { return [] }

        var dist = [Double](repeating: 1e12, count: pCount)
        var prev = [Int](repeating: -1, count: pCount)
        var settled = [Bool](repeating: false, count: pCount)
        var frontier = [Int]()
        frontier.reserveCapacity(64)

        for st in friendlyStarts where st >= 0 && st < pCount {
            dist[st] = 0.0
            frontier.append(st)
        }

        let maxExpansions = min(pCount, 180)
        var expansions = 0
        while !frontier.isEmpty && expansions < maxExpansions {
            // 选取当前最小代价未定标节点（确定性按节点编号破平）
            var bestPos = 0
            for i in 1..<frontier.count {
                let a = frontier[i], b = frontier[bestPos]
                if dist[a] < dist[b] - 1e-6 || (abs(dist[a] - dist[b]) <= 1e-6 && a < b) {
                    bestPos = i
                }
            }
            let u = frontier.remove(at: bestPos)
            if settled[u] { continue }
            settled[u] = true
            expansions += 1
            if u == goalIdx { break }

            let s = Int(soa.adjOffsets[u]), e = Int(soa.adjOffsets[u + 1])
            for edge in s..<e {
                let v = Int(soa.adjList[edge])
                guard v >= 0 && v < pCount && !settled[v] else { continue }
                let pv = ctx.provinces[v]
                guard enemySet.contains(pv.controllerIdx) || pv.controllerIdx == ctx.nationIdx else { continue }

                var stepCost = 10.0
                if enemySet.contains(pv.controllerIdx) {
                    let estE = intel.cellsByProvince[v]?.estimatedEnemyTroops ?? pv.enemyTroops
                    stepCost += max(0.0, pv.defenseLevel - 1.0) * 8.5 * ctx.eraProfile.fortFrontalPenalty
                    if pv.defenseLevel >= 6.0 { stepCost += 48.0 } // 强避马奇诺级超级要塞
                    if pv.terrain.isMountain { stepCost += 18.0 }
                    if pv.terrain.hasMajorRiver { stepCost += 12.0 * ctx.eraProfile.riverCrossingFriction }
                    stepCost += min(45.0, (estE + pv.garrisonTroops * 0.6) / 380.0)
                    if pv.isEmptyCity { stepCost *= 0.45 }
                    if pv.isConsolidating { stepCost *= 0.72 }
                } else {
                    stepCost = 3.5
                }
                let nd = dist[u] + stepCost
                if nd < dist[v] - 1e-6 {
                    dist[v] = nd
                    prev[v] = u
                    frontier.append(v)
                }
            }
        }

        guard prev[goalIdx] != -1 else { return [] }
        var path = [Int]()
        var cur = goalIdx
        var guardLim = 0
        while cur != -1 && guardLim < 24 {
            if enemySet.contains(ctx.provinces[cur].controllerIdx) {
                path.append(cur)
            }
            cur = prev[cur]
            guardLim += 1
        }
        path.reverse()
        return Array(path.prefix(6))
    }

    private static func buildCorridorCostMap(corridor: [Int], enemyList: [Int], ctx: MilitaryV2.NationBattleContext) -> [Int: Double] {
        var map = [Int: Double]()
        for (i, pi) in corridor.enumerated() {
            map[pi] = Double(i) * 10.0
        }
        if let first = corridor.first {
            let fx = ctx.provinces[first].x, fy = ctx.provinces[first].y
            for pi in enemyList where map[pi] == nil {
                map[pi] = 15.0 + min(80.0, jsHypot(ctx.provinces[pi].x - fx, ctx.provinces[pi].y - fy) * 0.15)
            }
        }
        return map
    }

    private static func buildTheaterSectors(
        theaterId: Int,
        wingFriendly: [SectorWing: [Int]],
        wingEnemy: [SectorWing: [Int]],
        frontNodes: [Int: FrontProvinceNode],
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport
    ) -> [FrontSector] {
        var sectors = [FrontSector]()
        var totalUrgencyWeight = 0.0

        for wing in SectorWing.allCases {
            let fProvs = (wingFriendly[wing] ?? []).sorted()
            let eProvs = (wingEnemy[wing] ?? []).sorted()
            guard !fProvs.isEmpty || !eProvs.isEmpty else { continue }

            let fTroops = fProvs.reduce(0.0) { $0 + ctx.provinces[$1].friendlyTroops }
            let eTroops = eProvs.reduce(0.0) { $0 + (intel.cellsByProvince[$1]?.estimatedEnemyTroops ?? ctx.provinces[$1].enemyTroops) }
            let avgEDef = eProvs.isEmpty ? 1.0 : (eProvs.reduce(0.0) { $0 + ctx.provinces[$1].defenseLevel } / Double(eProvs.count))
            let avgFDef = fProvs.isEmpty ? 1.0 : (fProvs.reduce(0.0) { $0 + ctx.provinces[$1].defenseLevel } / Double(fProvs.count))
            let passability = eProvs.isEmpty ? 1.0 : (eProvs.reduce(0.0) { $0 + ctx.provinces[$1].terrain.mobileSpeedFactor } / Double(eProvs.count))
            let hasSuperFort = eProvs.contains { ctx.provinces[$0].defenseLevel >= 6.0 }
            let hasSalient = eProvs.contains { (frontNodes[$0]?.pocketVulnerability ?? 0.0) >= 0.62 }

            let pts = fProvs + eProvs
            let cx = pts.reduce(0.0) { $0 + ctx.provinces[$1].x } / Double(max(1, pts.count))
            let cy = pts.reduce(0.0) { $0 + ctx.provinces[$1].y } / Double(max(1, pts.count))

            // 进攻适宜度：敌弱、低城防、平畴好机动、有可包抄突出部或敌都城/空城
            var offScore = 55.0
            offScore += (passability - 0.85) * 35.0
            offScore -= max(0.0, avgEDef - 1.5) * 12.0 * ctx.eraProfile.fortFrontalPenalty
            if hasSuperFort { offScore -= 38.0 }
            if hasSalient { offScore += 28.0 * ctx.eraProfile.encirclementAffinity }
            if eProvs.contains(where: { ctx.provinces[$0].isEmptyCity }) { offScore += 32.0 }
            if eProvs.contains(where: { ctx.provinces[$0].isCapital }) { offScore += 34.0 }
            offScore += MilitaryV2.clamp((fTroops - eTroops) / max(1_500.0, fTroops + eTroops), -0.8, 0.8) * 32.0

            // 防守紧迫度：敌强我弱、己州被围、己都门户或割点暴露
            var defScore = 30.0
            defScore += MilitaryV2.clamp((eTroops - fTroops) / max(1_200.0, eTroops + fTroops), -0.5, 1.0) * 48.0
            if fProvs.contains(where: { ctx.provinces[$0].isUnderSiege }) { defScore += 45.0 }
            if fProvs.contains(where: { ctx.provinces[$0].isCapital }) { defScore += 36.0 }
            if fProvs.contains(where: { frontNodes[$0]?.chokepoint == .articulationBridge }) { defScore += 24.0 }
            defScore -= max(0.0, avgFDef - 2.0) * 6.0

            let sectorWeight = max(10.0, max(offScore, defScore))
            totalUrgencyWeight += sectorWeight
            sectors.append(FrontSector(
                sectorId: "th\(theaterId)_\(wing.rawValue)",
                theaterId: theaterId,
                wing: wing,
                friendlyProvinces: fProvs,
                enemyProvinces: eProvs,
                friendlyTroops: fTroops,
                enemyTroops: eTroops,
                averageEnemyDefense: avgEDef,
                averageFriendlyDefense: avgFDef,
                terrainPassability: passability,
                hasSuperFortress: hasSuperFort,
                hasExposedEnemySalient: hasSalient,
                centerX: cx,
                centerY: cy,
                offensiveSuitability: MilitaryV2.clamp(offScore, 0.0, 150.0),
                defensiveUrgency: MilitaryV2.clamp(defScore, 0.0, 150.0),
                recommendedTroopShare: sectorWeight
            ))
        }

        let normDenom = max(1.0, totalUrgencyWeight)
        return sectors.map { sec in
            FrontSector(
                sectorId: sec.sectorId,
                theaterId: sec.theaterId,
                wing: sec.wing,
                friendlyProvinces: sec.friendlyProvinces,
                enemyProvinces: sec.enemyProvinces,
                friendlyTroops: sec.friendlyTroops,
                enemyTroops: sec.enemyTroops,
                averageEnemyDefense: sec.averageEnemyDefense,
                averageFriendlyDefense: sec.averageFriendlyDefense,
                terrainPassability: sec.terrainPassability,
                hasSuperFortress: sec.hasSuperFortress,
                hasExposedEnemySalient: sec.hasExposedEnemySalient,
                centerX: sec.centerX,
                centerY: sec.centerY,
                offensiveSuitability: sec.offensiveSuitability,
                defensiveUrgency: sec.defensiveUrgency,
                recommendedTroopShare: MilitaryV2.clamp(sec.recommendedTroopShare / normDenom, 0.08, 0.72)
            )
        }
    }
}
