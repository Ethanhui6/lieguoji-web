import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 31：风险加权战区寻路与行军安全评估引擎（Battlefield Pathfinding & Risk AI）。
///
/// 核心职责：
/// 为不同军团任务提供四套截然不同的图论安全路线（而非单纯直线距离）：
/// 1. **内线安全转场路线（`safeInterior`）**：供战略预备队、跨战区增援与伤残轮换使用，严避敌高威胁区、灾荒区与被围州；
/// 2. **快速急救解围路线（`rapidRelief`）**：供星夜解围纵队使用，以最短真实地形时间直抵被围重镇；
/// 3. **低侦察渗透穿插路线（`stealthFlank`）**：供敌后断粮轻骑与钳形翼侧使用，专绕敌重兵与高防要塞，专走低阻力平畴林间缺口；
/// 4. **重炮低摩擦补给路线（`heavyLogistics`）**：供重炮攻城纵队使用，避开沼泽/冰川/峻岭，确保重装备沿高补给平坦干道推进。
public enum BattlefieldPathfindingRiskAI {

    public enum PathProfile: String, Codable, CaseIterable, Sendable {
        case safeInterior = "safe_interior"
        case rapidRelief = "rapid_relief"
        case stealthFlank = "stealth_flank"
        case heavyLogistics = "heavy_logistics"
    }

    public struct RiskRouteResult: Equatable, Sendable {
        public let originIdx: Int
        public let destinationIdx: Int
        public let profile: PathProfile
        /// 含起点与终点的完整州索引序列。
        public let provinceChain: [Int]
        /// 下一步应当迈进的相邻州（若已在终点则为 `originIdx`）。
        public let nextHopIdx: Int
        /// 累计风险加权代价。
        public let totalCost: Double
        /// 预计行军总天数。
        public let estimatedDays: Double
        /// 沿途最大单州敌方威胁值（用于拦截风险预警）。
        public let peakThreatOnRoute: Double
    }

    /// 在 `WorldSoA` CSR 邻接图上执行有界加权 Dijkstra（上限 220 次扩展，耗时 < 0.04ms），返回最优下一步与整段路线评估。
    public static func findRoute(
        from originIdx: Int,
        to destinationIdx: Int,
        profile: PathProfile,
        armySpeed: Double,
        ctx: MilitaryV2.NationBattleContext,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> RiskRouteResult? {
        let pCount = ctx.provinces.count
        guard originIdx >= 0 && originIdx < pCount,
              destinationIdx >= 0 && destinationIdx < pCount else { return nil }
        if originIdx == destinationIdx {
            return RiskRouteResult(
                originIdx: originIdx, destinationIdx: destinationIdx, profile: profile,
                provinceChain: [originIdx], nextHopIdx: originIdx,
                totalCost: 0.0, estimatedDays: 0.0, peakThreatOnRoute: fields.threat[originIdx]
            )
        }

        let allySet = Set(ctx.alliedNationIndices)
        let enemySet = Set(ctx.enemyNationIndices)

        var dist = [Double](repeating: 1e12, count: pCount)
        var prev = [Int](repeating: -1, count: pCount)
        var settled = [Bool](repeating: false, count: pCount)
        var open = [originIdx]
        open.reserveCapacity(64)
        dist[originIdx] = 0.0

        let maxExpand = min(pCount, 220)
        var expanded = 0
        while !open.isEmpty && expanded < maxExpand {
            var bestPos = 0
            for i in 1..<open.count {
                let a = open[i], b = open[bestPos]
                if dist[a] < dist[b] - 1e-6 || (abs(dist[a] - dist[b]) <= 1e-6 && a < b) {
                    bestPos = i
                }
            }
            let u = open.remove(at: bestPos)
            if settled[u] { continue }
            settled[u] = true
            expanded += 1
            if u == destinationIdx { break }

            let s = Int(soa.adjOffsets[u]), e = Int(soa.adjOffsets[u + 1])
            for edge in s..<e {
                let v = Int(soa.adjList[edge])
                guard v >= 0 && v < pCount && !settled[v] else { continue }
                let pv = ctx.provinces[v]
                let isFriendly = (pv.controllerIdx == ctx.nationIdx || allySet.contains(pv.controllerIdx))
                let isEnemy = enemySet.contains(pv.controllerIdx)
                // 严禁穿行未宣战亦无通行权的中立第三国！
                guard isFriendly || isEnemy || v == destinationIdx else { continue }
                if profile == .safeInterior && isEnemy && v != destinationIdx { continue }

                let stepCost = evaluateEdgeCost(
                    from: ctx.provinces[u],
                    to: pv,
                    isFriendly: isFriendly,
                    profile: profile,
                    fields: fields
                )
                let nd = dist[u] + stepCost
                if nd < dist[v] - 1e-6 {
                    dist[v] = nd
                    prev[v] = u
                    open.append(v)
                }
            }
        }

        guard prev[destinationIdx] != -1 else { return nil }
        var chain = [Int]()
        var cur = destinationIdx
        var guardLim = 0
        while cur != -1 && guardLim < 64 {
            chain.append(cur)
            if cur == originIdx { break }
            cur = prev[cur]
            guardLim += 1
        }
        guard chain.last == originIdx else { return nil }
        chain.reverse()

        var estDays = 0.0
        var peakThreat = 0.0
        for i in 0..<chain.count {
            let pi = chain[i]
            if fields.threat[pi] > peakThreat { peakThreat = fields.threat[pi] }
            if i + 1 < chain.count {
                let a = ctx.provinces[pi], b = ctx.provinces[chain[i + 1]]
                let segDist = jsHypot(a.x - b.x, a.y - b.y)
                let mob = (a.terrain.mobileSpeedFactor + b.terrain.mobileSpeedFactor) * 0.5
                estDays += segDist / max(12.0, armySpeed * 26.0 * mob)
            }
        }

        return RiskRouteResult(
            originIdx: originIdx,
            destinationIdx: destinationIdx,
            profile: profile,
            provinceChain: chain,
            nextHopIdx: chain.count >= 2 ? chain[1] : originIdx,
            totalCost: dist[destinationIdx],
            estimatedDays: MilitaryV2.clamp(estDays, 0.4, 90.0),
            peakThreatOnRoute: peakThreat
        )
    }

    private static func evaluateEdgeCost(
        from u: MilitaryV2.ProvinceSnap,
        to v: MilitaryV2.ProvinceSnap,
        isFriendly: Bool,
        profile: PathProfile,
        fields: BattlefieldPotentialFieldAI.PotentialFields
    ) -> Double {
        let geom = max(8.0, jsHypot(u.x - v.x, u.y - v.y) * 0.25)
        let terrainDrag = 1.0 / max(0.45, v.terrain.mobileSpeedFactor)
        var cost = geom * terrainDrag

        switch profile {
        case .safeInterior:
            cost += fields.threat[v.index] * 0.95
            cost += max(0.0, 70.0 - fields.supplySecurity[v.index]) * 0.45
            if v.isUnderSiege { cost += 65.0 }
            if v.disaster == "famine" || v.disaster == "plague" || v.disaster == "snow" { cost += 25.0 }
        case .rapidRelief:
            if !isFriendly { cost += 35.0 + v.enemyTroops * 0.015 }
            if v.terrain.hasMajorRiver { cost += 8.0 }
        case .stealthFlank:
            cost += fields.fortResistance[v.index] * 0.85
            cost += v.enemyTroops * 0.025
            if v.terrain.isMountain { cost += 12.0 }
        case .heavyLogistics:
            if v.terrain.isMountain { cost += 32.0 }
            if v.terrain.biomeId == 12 || v.terrain.biomeId == 11 { cost += 38.0 }
            cost += max(0.0, 65.0 - fields.supplySecurity[v.index]) * 0.65
            if !isFriendly { cost += 24.0 + v.enemyTroops * 0.01 }
        }
        return max(1.0, cost)
    }
}
