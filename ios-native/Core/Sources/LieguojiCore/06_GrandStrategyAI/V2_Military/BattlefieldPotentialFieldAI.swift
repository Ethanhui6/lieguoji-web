import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 3：多图层战场势场扩散与战术梯度引擎（Battlefield Potential Field AI）。
///
/// 核心职责：
/// 在 `WorldSoA` CSR 连续邻接图上运行确定性多层 Jacobi 势场扩散（全 `ContiguousArray<Double>` 零 JS 分配）：
/// 1. **威胁势场（Threat Field）**：从敌重兵集结、突破前锋、己方被围城池与两栖威胁点向外衰减辐射，量化每一州的真实战火压力；
/// 2. **战机势场（Opportunity Field）**：从真正空城、敌薄弱侧翼、敌割点蜂腰、敌都城与敌巩固期占领城向外辐射引力；
/// 3. **合围引力场（Encirclement Field）**：在敌突出部两侧颈部与敌军背后补给咽喉形成强烈梯度峰值，引导轻骑/装甲自然绕翼合围；
/// 4. **后勤安全场（Supply Security Field）**：综合跳数、产粮、港口畅通度与敌袭扰距离，为预备队、补给休整与防断供撤退提供精确导航；
/// 5. **要塞排斥/吸引双极场（Fortress Dipole Field）**：对机动兵团排斥 Lv.5+ 超级要塞以促成绕侧穿插，对重炮攻城纵队则定向吸引；
/// 6. **天时地形摩擦场（Terrain-Season Field）**：实时融合暴雪、洪涝、春融泥泞、大江强渡与峻岭守险，使 AI 自动懂得「避实击虚、择地而战」。
public enum BattlefieldPotentialFieldAI {

    // MARK: - 1. 多图层战场势场容器

    /// 国家当日全图 7 大战场势场快照（连续内存数组，单次查询 O(1) ~ 2ns）。
    public struct PotentialFields: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let provinceCount: Int
        /// 威胁势场 [0, 100+]：越高表示敌军攻势与失守风险越重。
        public let threat: [Double]
        /// 战机势场 [0, 100+]：越高表示进攻收益高、阻力低、战略价值大。
        public let opportunity: [Double]
        /// 合围势场 [0, 100+]：越高表示占据该州越能掐断敌突出部或封闭口袋。
        public let encirclement: [Double]
        /// 后勤安全势场 [0, 100]：越高表示补给线越稳固、最宜伤兵休整与预备队待命。
        public let supplySecurity: [Double]
        /// 要塞阻力势场 [0, 100]：越高表示正面强攻代价越惨烈（Lv.5+ 要塞极高）。
        public let fortResistance: [Double]
        /// 地形天时进攻适宜度 [0, 100]：越高越宜进攻，越低越宜凭险据守。
        public let terrainOffenseEase: [Double]
        /// 最佳前沿集结/预备队驻泊评分 [0, 100]（位于前沿后方 1 跳、补给充沛且能快速驰援多点）。
        public let stagingRallyScore: [Double]

        /// 读取任意两州之间针对特定作战角色的复合战术梯度得分（越高越优先向 `toIdx` 机动）。
        public func compositeUtility(
            for role: MilitaryV2.ArmyOperationalRole,
            provinceIdx pi: Int,
            doctrine: MilitaryV2.OperationalDoctrine,
            unitClass: MilitaryV2.UnitTacticalClass,
            armyHealth: Double,
            armySupplies: Double
        ) -> Double {
            guard pi >= 0 && pi < provinceCount else { return -1e6 }
            let th = threat[pi]
            let op = opportunity[pi]
            let en = encirclement[pi]
            let su = supplySecurity[pi]
            let fo = fortResistance[pi]
            let te = terrainOffenseEase[pi]
            let ra = stagingRallyScore[pi]

            let w = roleWeights(role: role, doctrine: doctrine, unitClass: unitClass)
            var score = th * w.threat
                + op * w.opportunity
                + en * w.encirclement
                + su * w.supply
                + fo * w.fort
                + te * w.terrain
                + ra * w.rally

            // 军团低血量或低补给时自动提升安全后勤势场权重，防止残兵往火坑里钻
            if armyHealth < 0.45 {
                let lowH = (0.45 - armyHealth) / 0.45
                score += su * (0.95 * lowH) - th * (0.85 * lowH)
            }
            if armySupplies < 45.0 {
                let lowS = (45.0 - armySupplies) / 45.0
                score += su * (1.20 * lowS) - fo * (0.50 * lowS)
            }
            return score
        }

        /// 返回某州所有 1 跳邻接州中针对指定角色梯度最高的目标（确定性破平）。
        public func bestNeighborStep(
            from originIdx: Int,
            role: MilitaryV2.ArmyOperationalRole,
            doctrine: MilitaryV2.OperationalDoctrine,
            unitClass: MilitaryV2.UnitTacticalClass,
            armyHealth: Double,
            armySupplies: Double,
            allowedProvinces: Set<Int>? = nil,
            soa: WorldSoA
        ) -> (targetIdx: Int, score: Double)? {
            guard originIdx >= 0 && originIdx < provinceCount else { return nil }
            let s = Int(soa.adjOffsets[originIdx]), e = Int(soa.adjOffsets[originIdx + 1])
            var bestIdx = -1
            var bestScore = -1e12
            for edge in s..<e {
                let nb = Int(soa.adjList[edge])
                guard nb >= 0 && nb < provinceCount else { continue }
                if let allowed = allowedProvinces, !allowed.contains(nb) { continue }
                let sc = compositeUtility(
                    for: role,
                    provinceIdx: nb,
                    doctrine: doctrine,
                    unitClass: unitClass,
                    armyHealth: armyHealth,
                    armySupplies: armySupplies
                )
                if sc > bestScore + 1e-6 || (abs(sc - bestScore) <= 1e-6 && (bestIdx == -1 || nb < bestIdx)) {
                    bestScore = sc
                    bestIdx = nb
                }
            }
            return bestIdx >= 0 ? (bestIdx, bestScore) : nil
        }

        /// 查找离给定起点最近的理想安全撤退/补给休整州（供伤残军团轮换与被围预警使用）。
        public func bestSafeRetreatProvince(
            from originIdx: Int,
            ctx: MilitaryV2.NationBattleContext,
            soa: WorldSoA,
            maxHops: Int = 3
        ) -> Int? {
            guard originIdx >= 0 && originIdx < provinceCount else { return nil }
            let allySet = Set(ctx.alliedNationIndices)
            var visited = Set<Int>([originIdx])
            var queue: [(pi: Int, hop: Int)] = [(originIdx, 0)]
            var head = 0
            var bestPi = -1
            var bestScore = -1e12

            while head < queue.count {
                let (u, hop) = queue[head]
                head += 1
                if hop > 0 {
                    let p = ctx.provinces[u]
                    if (p.controllerIdx == ctx.nationIdx || allySet.contains(p.controllerIdx)) && !p.isUnderSiege && p.enemyTroops <= 50.0 {
                        let sc = supplySecurity[u] * 1.45 - threat[u] * 1.15 + stagingRallyScore[u] * 0.45 - Double(hop) * 14.0
                        if sc > bestScore + 1e-6 || (abs(sc - bestScore) <= 1e-6 && (bestPi == -1 || u < bestPi)) {
                            bestScore = sc
                            bestPi = u
                        }
                    }
                }
                guard hop < maxHops else { continue }
                let s = Int(soa.adjOffsets[u]), e = Int(soa.adjOffsets[u + 1])
                for edge in s..<e {
                    let nb = Int(soa.adjList[edge])
                    guard nb >= 0 && nb < provinceCount && !visited.contains(nb) else { continue }
                    let ctrl = ctx.provinces[nb].controllerIdx
                    if ctrl == ctx.nationIdx || allySet.contains(ctrl) {
                        visited.insert(nb)
                        queue.append((nb, hop + 1))
                    }
                }
            }
            return bestPi >= 0 ? bestPi : nil
        }
    }

    /// 角色与学说对应的 7 维势场权重向量。
    public struct RoleFieldWeights: Equatable, Sendable {
        public let threat: Double
        public let opportunity: Double
        public let encirclement: Double
        public let supply: Double
        public let fort: Double
        public let terrain: Double
        public let rally: Double
    }

    // MARK: - 2. 多图层势场求解器

    /// 构建全图 7 大战场势场，并执行多轮地形阻尼 Jacobi 扩散使战略意图跨多跳平滑传递。
    public static func compute(
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        soa: WorldSoA
    ) -> PotentialFields {
        let pCount = ctx.provinces.count
        guard pCount > 0 else {
            return PotentialFields(
                nationId: ctx.nationId,
                day: ctx.day,
                provinceCount: 0,
                threat: [],
                opportunity: [],
                encirclement: [],
                supplySecurity: [],
                fortResistance: [],
                terrainOffenseEase: [],
                stagingRallyScore: []
            )
        }

        let enemySet = Set(ctx.enemyNationIndices)
        let allySet = Set(ctx.alliedNationIndices)
        var warningByProv = [Int: MilitaryIntelligenceAI.StrikeWarning]()
        for w in intel.warnings {
            warningByProv[w.threatenedProvinceIdx] = w
        }
        var corridorBonus = [Int: Double]()
        for th in topology.theaters {
            for (stepIdx, cpi) in th.optimalAdvanceCorridor.enumerated() {
                corridorBonus[cpi] = max(corridorBonus[cpi] ?? 0.0, 32.0 - Double(stepIdx) * 4.5)
            }
        }

        var threatSeed = ContiguousArray<Double>(repeating: 0.0, count: pCount)
        var oppSeed = ContiguousArray<Double>(repeating: 0.0, count: pCount)
        var encSeed = ContiguousArray<Double>(repeating: 0.0, count: pCount)
        var supBase = ContiguousArray<Double>(repeating: 0.0, count: pCount)
        var fortBase = ContiguousArray<Double>(repeating: 0.0, count: pCount)
        var terrainBase = ContiguousArray<Double>(repeating: 50.0, count: pCount)
        var rallyBase = ContiguousArray<Double>(repeating: 0.0, count: pCount)

        // 第一遍：为每个州注入初始源项
        for pi in 0..<pCount {
            let p = ctx.provinces[pi]
            let isMine = (p.controllerIdx == ctx.nationIdx)
            let isAlly = allySet.contains(p.controllerIdx)
            let isEnemy = enemySet.contains(p.controllerIdx)
            let cell = intel.cellsByProvince[pi]
            let fNode = topology.frontNodes[pi]

            // 1. 地形与天时进攻适宜度（0–100）
            var te = 55.0
                + (p.terrain.attackMultiplier - 1.0) * 85.0
                + (p.terrain.mobileSpeedFactor - 1.0) * 45.0
                - (p.terrain.defenseMultiplier - 1.0) * 42.0
            if p.disaster == "snow" || p.disaster == "flood" || p.disaster == "storm" {
                te -= 24.0 * ctx.eraProfile.seasonalAttritionWeight
            } else if p.disaster == "plague" || p.disaster == "famine" {
                te -= 16.0
            }
            terrainBase[pi] = MilitaryV2.clamp(te, 5.0, 100.0)

            // 2. 要塞阻力场（0–100）
            var fo = max(0.0, p.defenseLevel - 1.0) * 11.5 * ctx.eraProfile.fortFrontalPenalty
            if p.defenseLevel >= 6.0 { fo += 28.0 }
            if p.isConsolidating { fo *= 0.52 } // 占领巩固期内工事未固，阻力近乎减半
            if p.isEmptyCity { fo = 0.0 }
            fo += min(25.0, p.garrisonTroops / 260.0) * (p.isConsolidating ? 0.65 : 1.0)
            fortBase[pi] = MilitaryV2.clamp(fo, 0.0, 100.0)

            // 3. 后勤安全场（0–100）
            var su = 0.0
            if isMine || isAlly {
                su = 62.0
                if p.supplyHops == 0 { su += 18.0 }
                else if p.supplyHops <= 2 { su += 10.0 }
                else if p.supplyHops >= 5 { su -= 28.0 }
                if p.isCapital { su += 16.0 }
                if p.isPort && !p.isBlockaded { su += 12.0 }
                if p.isBlockaded { su -= 18.0 }
                su += min(14.0, p.grain / 1_500.0) * p.terrain.supplyThroughput
                if p.isUnderSiege { su -= 38.0 }
                if p.enemyTroops > 200.0 { su -= 26.0 }
                if p.disaster == "famine" || p.disaster == "plague" { su -= 20.0 }
            } else if isEnemy {
                su = p.supplyHops <= 2 ? 32.0 : (p.supplyHops <= 4 ? 18.0 : 5.0)
                if p.isPort && !p.isBlockaded { su += 10.0 }
            }
            supBase[pi] = MilitaryV2.clamp(su, 0.0, 100.0)

            // 4. 威胁源注入
            var th = 0.0
            let estEnemy = cell?.estimatedEnemyTroops ?? p.enemyTroops
            if estEnemy > 0.0 {
                th += min(60.0, estEnemy / 140.0)
            }
            if cell?.isBuildupAlert == true { th += 26.0 }
            if let warn = warningByProv[pi] {
                th += warn.urgencyScore * (warn.likelyFeint ? 0.45 : 0.92)
            }
            if isMine && p.isUnderSiege {
                th += 45.0 + (1.0 - p.siegeResistanceRatio) * 35.0
            }
            if isMine && p.isCapital && (fNode != nil || th > 10.0) {
                th += 30.0
            }
            if isMine && topology.friendlyArticulationProvinces.contains(pi) && th > 8.0 {
                th += 24.0
            }
            threatSeed[pi] = MilitaryV2.clamp(th, 0.0, 130.0)

            // 5. 战机源注入（仅敌州或正被敌侵占的己州）
            var op = 0.0
            if isEnemy {
                op = 24.0
                if p.isEmptyCity { op += 58.0 }
                if p.isConsolidating { op += 26.0 }
                if p.isCapital { op += 46.0 }
                if p.isPort { op += 20.0 * ctx.aiProfile.seaControlWeight }
                if topology.enemyArticulationProvinces.contains(pi) { op += 38.0 }
                if let cb = corridorBonus[pi] { op += cb }
                if let fn = fNode {
                    op += fn.chokepoint.tacticalWeight * 0.45
                }
                // 防乒乓机制：近 45 日频繁易手 ≥ 2 次且并非空城时，降低盲目冲锋战机分，促成集中后再打
                if p.recentFlipCount >= 2 && !p.isEmptyCity && p.friendlyTroops < 500.0 {
                    op -= Double(min(4, p.recentFlipCount)) * 9.5
                }
                // 扣除正面强敌与重垒损耗
                op -= min(48.0, (estEnemy + p.garrisonTroops * 0.7) / 220.0)
                op -= fo * 0.42
            } else if isMine && p.isUnderSiege {
                // 己方被围城池在战机层亦赋予高解围引力（里应外合反杀围城敌军！）
                op = 35.0 + (1.0 - p.siegeResistanceRatio) * 28.0
            }
            oppSeed[pi] = MilitaryV2.clamp(op, 0.0, 130.0)

            // 6. 合围引力源注入：敌突出部颈部、敌割点州与敌军身后低防侧翼
            var en = 0.0
            if isEnemy {
                if let fn = fNode, fn.pocketVulnerability >= 0.45 {
                    en += fn.pocketVulnerability * 55.0 * ctx.eraProfile.encirclementAffinity
                }
                if topology.enemyArticulationProvinces.contains(pi) {
                    en += 48.0 * ctx.eraProfile.encirclementAffinity
                }
                // 若该敌州毗邻高兵力敌突出部但自身兵力薄弱，则是极佳的「卡脖子封口点」
                let s = Int(soa.adjOffsets[pi]), e = Int(soa.adjOffsets[pi + 1])
                var adjEnemySalientTroops = 0.0
                for edge in s..<e {
                    let nb = Int(soa.adjList[edge])
                    guard nb >= 0 && nb < pCount else { continue }
                    if let nbn = topology.frontNodes[nb], !nbn.isFriendly, nbn.pocketVulnerability >= 0.55 {
                        adjEnemySalientTroops += ctx.provinces[nb].enemyTroops
                    }
                }
                if adjEnemySalientTroops >= 2_000.0 && estEnemy < adjEnemySalientTroops * 0.75 {
                    en += min(45.0, adjEnemySalientTroops / 180.0) * p.terrain.encirclementEase
                }
            }
            encSeed[pi] = MilitaryV2.clamp(en, 0.0, 125.0)
        }

        // 第二遍：多轮地形阻尼 Jacobi 扩散（使远程部队能顺着势场梯度自动向战区主轴与合围翼侧汇聚！）
        let diffusedThreat = diffuseField(seed: threatSeed, iterations: 4, decay: 0.62, ctx: ctx, soa: soa, passOnlyFriendly: false)
        let diffusedOpp = diffuseField(seed: oppSeed, iterations: 5, decay: 0.68, ctx: ctx, soa: soa, passOnlyFriendly: false)
        let diffusedEnc = diffuseField(seed: encSeed, iterations: 4, decay: 0.64, ctx: ctx, soa: soa, passOnlyFriendly: false)

        // 第三遍：计算每个己方州作为「前沿集结地 / 战略预备队驻泊枢纽」的综合评分
        for pi in 0..<pCount {
            let p = ctx.provinces[pi]
            guard p.controllerIdx == ctx.nationIdx && !p.isUnderSiege && p.enemyTroops <= 100.0 else {
                rallyBase[pi] = 0.0
                continue
            }
            let s = Int(soa.adjOffsets[pi]), e = Int(soa.adjOffsets[pi + 1])
            var adjFrontCount = 0
            var adjThreatSum = 0.0
            var adjOppSum = 0.0
            var friendlyDeg = 0
            for edge in s..<e {
                let nb = Int(soa.adjList[edge])
                guard nb >= 0 && nb < pCount else { continue }
                if ctx.provinces[nb].controllerIdx == ctx.nationIdx { friendlyDeg += 1 }
                if topology.frontNodes[nb] != nil { adjFrontCount += 1 }
                adjThreatSum += diffusedThreat[nb]
                adjOppSum += diffusedOpp[nb]
            }
            let isSecondLine = (topology.frontNodes[pi] == nil && adjFrontCount >= 1)
            let isSafeFrontStaging = (topology.frontNodes[pi] != nil && p.defenseLevel >= 2.0 && diffusedThreat[pi] < 48.0)

            var rScore = supBase[pi] * 0.52 + Double(min(5, friendlyDeg)) * 5.5
            if isSecondLine {
                rScore += 26.0 + min(28.0, Double(adjFrontCount) * 8.0)
            } else if isSafeFrontStaging {
                rScore += 14.0
            }
            rScore += min(22.0, (adjThreatSum + adjOppSum) * 0.08)
            rScore -= max(0.0, diffusedThreat[pi] - 35.0) * 0.45
            if p.isCapital { rScore += 12.0 }
            rallyBase[pi] = MilitaryV2.clamp(rScore, 0.0, 100.0)
        }

        return PotentialFields(
            nationId: ctx.nationId,
            day: ctx.day,
            provinceCount: pCount,
            threat: Array(diffusedThreat),
            opportunity: Array(diffusedOpp),
            encirclement: Array(diffusedEnc),
            supplySecurity: Array(supBase),
            fortResistance: Array(fortBase),
            terrainOffenseEase: Array(terrainBase),
            stagingRallyScore: Array(rallyBase)
        )
    }

    // MARK: - 3. 地形阻尼迭代扩散内核（零堆抖动 ContiguousArray 双缓冲）

    private static func diffuseField(
        seed: ContiguousArray<Double>,
        iterations: Int,
        decay: Double,
        ctx: MilitaryV2.NationBattleContext,
        soa: WorldSoA,
        passOnlyFriendly: Bool
    ) -> ContiguousArray<Double> {
        let n = seed.count
        guard n > 0, iterations > 0 else { return seed }
        var cur = seed
        var next = seed
        let allySet = Set(ctx.alliedNationIndices)

        for _ in 0..<iterations {
            for u in 0..<n {
                var bestIncoming = cur[u]
                let s = Int(soa.adjOffsets[u]), e = Int(soa.adjOffsets[u + 1])
                var sumNbr = 0.0
                var cntNbr = 0
                for edge in s..<e {
                    let v = Int(soa.adjList[edge])
                    guard v >= 0 && v < n else { continue }
                    if passOnlyFriendly {
                        let ctrl = ctx.provinces[v].controllerIdx
                        guard ctrl == ctx.nationIdx || allySet.contains(ctrl) else { continue }
                    }
                    // 山地/沼泽/大河按真实机动性衰减势场传递，使 AI 天然偏好顺平原公路走廊机动
                    let passFactor = 0.72 + ctx.provinces[v].terrain.mobileSpeedFactor * 0.28
                    let prop = cur[v] * decay * passFactor
                    if prop > bestIncoming { bestIncoming = prop }
                    sumNbr += prop
                    cntNbr += 1
                }
                let avgNbr = cntNbr > 0 ? (sumNbr / Double(cntNbr)) : 0.0
                // 混合最大引力传播（保持主峰清晰不糊）与邻域均值平滑
                let blended = max(seed[u], bestIncoming * 0.78 + avgNbr * 0.22)
                next[u] = blended
            }
            swap(&cur, &next)
        }
        return cur
    }

    // MARK: - 4. 作战角色 × 战役学说势场权重矩阵

    public static func roleWeights(
        role: MilitaryV2.ArmyOperationalRole,
        doctrine: MilitaryV2.OperationalDoctrine,
        unitClass: MilitaryV2.UnitTacticalClass
    ) -> RoleFieldWeights {
        var th = 0.0, op = 0.0, en = 0.0, su = 0.0, fo = 0.0, te = 0.0, ra = 0.0

        switch role {
        case .mainSpearhead:
            th = -0.15; op = 1.25; en = 0.45; su = 0.35; fo = -0.58; te = 0.42; ra = 0.05
        case .flankingPincer:
            th = -0.25; op = 0.72; en = 1.45; su = 0.30; fo = -0.78; te = 0.52; ra = 0.05
        case .pinningFixer:
            th = 0.75; op = 0.40; en = 0.15; su = 0.45; fo = -0.15; te = -0.10; ra = 0.15
        case .strategicReserve:
            th = 0.25; op = 0.15; en = 0.10; su = 0.85; fo = 0.00; te = 0.10; ra = 1.25
        case .reliefColumn:
            th = 1.35; op = 0.65; en = 0.20; su = 0.25; fo = -0.20; te = 0.18; ra = 0.05
        case .siegeTrain:
            th = -0.10; op = 1.05; en = 0.15; su = 0.45; fo = 0.38; te = 0.12; ra = 0.05 // 炮兵专攻敌高防坚城！
        case .consolidationGuard:
            th = 0.85; op = 0.20; en = 0.05; su = 0.65; fo = 0.15; te = -0.18; ra = 0.45
        case .logisticsRaider:
            th = -0.55; op = 0.90; en = 1.25; su = 0.20; fo = -0.85; te = 0.60; ra = 0.00
        case .amphibiousAssault:
            th = -0.20; op = 1.15; en = 0.35; su = 0.45; fo = -0.45; te = 0.35; ra = 0.10
        case .coastalDefense:
            th = 0.90; op = 0.10; en = 0.05; su = 0.70; fo = 0.10; te = -0.15; ra = 0.60
        case .recoveryRotation:
            th = -1.25; op = 0.00; en = 0.00; su = 1.45; fo = 0.00; te = 0.00; ra = 0.95
        }

        // 学说微调
        switch doctrine {
        case .cannaeDoubleEnvelopment:
            en *= 1.35; fo *= 1.15
        case .schwerpunktBreakthrough:
            op *= 1.25; te *= 1.20
        case .fabianLureAndCounterPocket:
            th *= 0.85; en *= 1.25; su *= 1.20
        case .echelonRiverMountainDefense:
            th *= 1.20; te *= -0.50; su *= 1.15
        case .feintAndMainAxisSurprise:
            op *= 1.15; en *= 1.15
        case .scorchedEarthAttrition:
            su *= 1.25; th *= 1.10; op *= 0.75
        case .interiorLinesDefeatInDetail:
            op *= 1.20; th *= 1.15; ra *= 1.20
        case .deepGuerrillaRaiding:
            en *= 1.30; th -= 0.25; fo -= 0.25
        }

        // 兵种特化微调
        switch unitClass {
        case .fastMobile:
            en += 0.25; fo -= 0.25; te += 0.20
        case .fireSupport:
            fo += 0.42; en -= 0.15
        case .heavyShock, .eliteGuard:
            op += 0.20; fo += 0.15
        case .militiaGarrison:
            th += 0.25; op -= 0.30; ra += 0.25
        case .lineInfantry:
            break
        }

        return RoleFieldWeights(
            threat: th,
            opportunity: op,
            encirclement: en,
            supply: su,
            fort: fo,
            terrain: te,
            rally: ra
        )
    }
}
