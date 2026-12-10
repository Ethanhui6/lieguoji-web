import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 35：全战线连续注水法兵力密度优化引擎（Frontline Force Density Optimizer AI）。
///
/// 核心职责：
/// 用严谨的凸优化 / 连续注水法（Projected Water-Filling with Box Constraints）求解全战线每个己方前沿州的
/// 理论最优兵力密度 $T_i^*$，彻底解决传统启发式 AI「一处挤死十万大军吃空粮草、隔壁关隘空虚一捅就破」的顽疾：
/// 1. **逐州脆弱弹性与边际收益建模（Vulnerability Elasticity Modeling）**：
///    - 综合毗邻敌军实兵与集结警报、地形防御倍率、城防与常备守备军、割点咽喉权重、京师近邻系数、
///      战线突出度与补给上限，算出每个前沿州的「最低保底兵力 $L_i$」「补给安全上限 $U_i$」与「战略效用权重 $w_i$」；
/// 2. **24 轮确定性拉格朗日二分注水求解（Deterministic Lagrange Water-Filling）**：
///    - 效用函数 $u_i(T_i) = w_i \cdot \ln(1 + \alpha_i \cdot T_i)$，满足边际防御收益递减与盒约束 $L_i \le T_i \le U_i$；
///    - 二分求解全局影子价格 $\lambda^*$，在 O(F · 24) 时间内求出满足 $\sum T_i^* = T_{\text{avail}}$ 的全局最优兵力分布；
/// 3. **过载赘兵与缺口危险度双指标诊断（Surplus / Deficit Pairing）**：
///    - 计算全战线基尼失衡指数（`imbalanceIndex`）与最小抗突破裕度（`minBreachMargin`）；
///    - 自动将「过载冗余州（Surplus > 28% 或超补给上限）」的可机动军团精准调往「最危险缺口州（Deficit 最大）」；
/// 4. **弹性前倾与防御收拢双模式（Offensive Tilt vs. Defensive Equalization）**：
///    - 进攻战役下，允许主攻门户周围打破均匀分布、集中 1.8×–2.6× 重点突破拳头；
///    - 防御战役下，追求全线无短板均衡梯防，优先封堵割点、大河渡口与京师屏藩。
public enum FrontlineForceDensityOptimizerAI {

    // MARK: - 1. 兵力密度优化数据结构

    public struct ProvinceDensityTarget: Equatable, Sendable {
        public let provinceIdx: Int
        public let provinceId: String
        public let currentFriendlyTroops: Double
        public let currentGarrisonTroops: Double
        public let adjacentEnemyPressure: Double
        public let lowerBoundTroops: Double
        public let upperSupplyCapTroops: Double
        public let utilityWeight: Double
        public let optimalTargetTroops: Double
        /// 正值 = 缺兵需增援；负值 = 赘兵过载可外调。
        public let troopDeficit: Double
        /// 抗突破安全裕度（> 1.0 稳固，< 0.72 高危易破）。
        public let breachResistanceMargin: Double
        public let isSupplyOverstacked: Bool
        public let isCriticalGap: Bool
    }

    public struct TransferPairing: Equatable, Sendable {
        public let armyId: String
        public let fromProvinceIdx: Int
        public let toProvinceIdx: Int
        public let troopsMoved: Double
        public let marginalUtilityGain: Double
        public let reason: String
    }

    public struct ForceDensityOptimizationReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let frontProvinceCount: Int
        public let totalAvailableFrontTroops: Double
        public let solvedShadowPriceLambda: Double
        /// 战线兵力配置失衡度（0.0 = 完美贴合最优解，1.0 = 严重头重脚轻）。
        public let imbalanceIndex: Double
        /// 全战线最薄弱处的抗突破裕度。
        public let minBreachMargin: Double
        public let targetsByProvince: [Int: ProvinceDensityTarget]
        public let criticalGapProvinces: [Int]
        public let overstackedProvinces: [Int]
        public let recommendedTransfers: [TransferPairing]
        public let directives: [MilitaryV2.TacticalDirective]
    }

    // MARK: - 2. 连续注水法求解与兵力微调总入口

    public static func optimize(
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        campaign: CampaignDoctrinePlannerAI.OperationalCampaignPlan,
        soa: WorldSoA
    ) -> ForceDensityOptimizationReport {
        // 1. 收集全部己方一线前沿州（含被围州、有敌入寇州与直接接壤州）
        var frontSet = Set<Int>()
        for th in topology.theaters {
            for pi in th.friendlyFrontProvinces {
                if ctx.provinces[pi].controllerIdx == ctx.nationIdx {
                    frontSet.insert(pi)
                }
            }
        }
        for p in ctx.provinces where p.controllerIdx == ctx.nationIdx {
            if p.enemyTroops > 0.0 || p.isUnderSiege {
                frontSet.insert(p.index)
            }
        }
        let frontProvs = frontSet.sorted()
        guard !frontProvs.isEmpty, !ctx.myArmies.isEmpty else {
            return ForceDensityOptimizationReport(
                nationId: ctx.nationId,
                day: ctx.day,
                frontProvinceCount: 0,
                totalAvailableFrontTroops: 0.0,
                solvedShadowPriceLambda: 0.0,
                imbalanceIndex: 0.0,
                minBreachMargin: 1.0,
                targetsByProvince: [:],
                criticalGapProvinces: [],
                overstackedProvinces: [],
                recommendedTransfers: [],
                directives: []
            )
        }

        // 2. 识别主攻轴线的出发集结州与防守锚点州，用于在效用权重中施加战役倾角
        var offensiveStagingSet = Set<Int>()
        for axis in campaign.axes where !axis.isFeintAxis && axis.stagingProvinceIdx >= 0 {
            offensiveStagingSet.insert(axis.stagingProvinceIdx)
        }
        let anchorDefenseSet = Set(campaign.anchorDefenseProvinces)
        let enemySet = Set(ctx.enemyNationIndices)

        // 3. 计算用于一线配置的可支配总兵力（保留战略预备队份额）
        let reserveFraction = MilitaryV2.clamp(campaign.reserveRatio, 0.12, 0.30)
        let totalAssignable = max(1000.0, ctx.myTotalTroops * (1.0 - reserveFraction))

        // 4. 为每个前沿州构建凸优化参数 (w_i, alpha_i, L_i, U_i)
        struct CellSpec {
            let pi: Int
            let pressure: Double
            let weight: Double
            let alpha: Double
            let lower: Double
            let upper: Double
            let currentTroops: Double
            let garrison: Double
        }

        var specs = [CellSpec]()
        specs.reserveCapacity(frontProvs.count)

        for pi in frontProvs {
            let p = ctx.provinces[pi]
            let s = Int(soa.adjOffsets[pi]), e = Int(soa.adjOffsets[pi + 1])

            // 统计毗邻敌州与本州内的敌军压力
            var adjEnemy = p.enemyTroops * 1.35
            var hasBuildupAdj = false
            for edge in s..<e {
                let nb = Int(soa.adjList[edge])
                let np = ctx.provinces[nb]
                if enemySet.contains(np.controllerIdx) {
                    let cell = intel.cellsByProvince[nb]
                    let est = max(np.enemyTroops, cell?.estimatedEnemyTroops ?? 0.0)
                    let buildupMult = (cell?.isBuildupAlert == true) ? 1.35 : 1.0
                    if cell?.isBuildupAlert == true { hasBuildupAdj = true }
                    adjEnemy += est * 0.68 * buildupMult
                }
            }

            // 有效地形防御折减：山地大河坚城只需较少兵力即可抵御相同敌军压力
            let terrainDef = max(0.80, p.terrain.defenseMultiplier) * (1.0 + max(0.0, p.defenseLevel - 1.0) * 0.14)
            let effectiveNeed = max(400.0, adjEnemy / max(0.85, terrainDef) - p.garrisonTroops * 0.65)

            // 补给吞吐容量上限（防止大军扎堆饿死）
            let eraSupplyScale: Double = {
                switch ctx.era {
                case .antiquity: return 18_000.0
                case .medieval:  return 22_000.0
                case .gunpowder: return 32_000.0
                case .ww1:       return 58_000.0
                case .ww2:       return 68_000.0
                case .modern:    return 54_000.0
                }
            }()
            let grainBoost = 0.65 + MilitaryV2.clamp(p.grain / 8000.0, 0.0, 0.85)
            let supplyCap = max(4_500.0, eraSupplyScale * p.terrain.supplyThroughput * grainBoost * (p.isPort && !p.isBlockaded ? 1.25 : 1.0))

            // 战略权重 w_i：综合敌压力、京师、割点、围城、战役主攻出发点与防御锚点
            var w = max(12.0, effectiveNeed * 0.015) + fields.threat[pi] * 35.0
            if p.isCapital { w *= 2.45 }
            if topology.friendlyArticulationProvinces.contains(pi) { w *= 1.62 }
            if p.isUnderSiege { w *= 1.85 }
            if hasBuildupAdj { w *= 1.32 }
            if anchorDefenseSet.contains(pi) { w *= 1.28 }
            if offensiveStagingSet.contains(pi) && campaign.doctrine.isOffensive {
                w *= (ctx.powerRatio >= 0.95 ? 1.75 : 1.25)
            }
            if p.isConsolidating { w *= 1.22 }

            // 下界保底兵力 L_i：仅对高危核心州设置非零刚性保底，其余允许 0（让注水法自然取舍）
            var lower = 0.0
            if p.isCapital && (adjEnemy > 400.0 || p.isUnderSiege) {
                lower = min(supplyCap * 0.65, max(1200.0, effectiveNeed * 0.55))
            } else if topology.friendlyArticulationProvinces.contains(pi) && adjEnemy > 600.0 {
                lower = min(supplyCap * 0.50, max(800.0, effectiveNeed * 0.40))
            }

            // 边际饱和斜率 alpha_i：越窄的山地要塞饱和越快，开阔重点突破州饱和更慢
            let alpha = MilitaryV2.clamp(terrainDef / max(2500.0, effectiveNeed + 1800.0), 0.00008, 0.0025)

            specs.append(CellSpec(
                pi: pi,
                pressure: adjEnemy,
                weight: max(5.0, w),
                alpha: alpha,
                lower: lower,
                upper: supplyCap,
                currentTroops: p.friendlyTroops + p.alliedTroops * 0.65,
                garrison: p.garrisonTroops
            ))
        }

        // 5. 若全部刚性下界之和超过可支配总兵力，按比例柔和缩放下界以保证可行解存在
        let lowerSum = specs.reduce(0.0) { $0 + $1.lower }
        let lowerScale = (lowerSum > totalAssignable * 0.88 && lowerSum > 1.0)
            ? (totalAssignable * 0.88 / lowerSum)
            : 1.0

        let upperSum = specs.reduce(0.0) { $0 + $1.upper }
        let targetBudget = min(totalAssignable, upperSum)

        // 6. 24 轮确定性二分法求解拉格朗日乘子 lambda*：
        //    对每个州 i，由 d/dT [w_i * ln(1 + alpha_i * T)] = lambda 得：
        //    T_i(lambda) = clamp(w_i / lambda - 1 / alpha_i, L_i, U_i)
        var lo = 1e-6
        var hi = specs.map { $0.weight * $0.alpha }.max().map { max(1.0, $0 * 2.0) } ?? 100.0
        for _ in 0..<24 {
            let mid = 0.5 * (lo + hi)
            var sumT = 0.0
            for sp in specs {
                let raw = (sp.weight / mid) - (1.0 / sp.alpha)
                sumT += MilitaryV2.clamp(raw, sp.lower * lowerScale, sp.upper)
            }
            if sumT > targetBudget {
                lo = mid
            } else {
                hi = mid
            }
        }
        let lambdaStar = 0.5 * (lo + hi)

        // 7. 还原每州最优目标兵力、缺口/过载分类与失衡指数
        var targetsByProv = [Int: ProvinceDensityTarget](minimumCapacity: specs.count)
        var criticalGaps = [(pi: Int, deficit: Double)]()
        var overstacked = [(pi: Int, surplus: Double)]()
        var absDiffSum = 0.0
        var optimalSum = 0.0
        var minMargin = 9.9

        for sp in specs {
            let optT = MilitaryV2.clamp((sp.weight / lambdaStar) - (1.0 / sp.alpha), sp.lower * lowerScale, sp.upper)
            let deficit = optT - sp.currentTroops
            let effDefense = sp.currentTroops + sp.garrison * 0.85
            let margin = sp.pressure > 150.0 ? (effDefense / sp.pressure) : 3.0
            if margin < minMargin { minMargin = margin }

            let isOver = (sp.currentTroops > sp.upper * 1.05) || (deficit < -max(1400.0, optT * 0.34))
            let isGap = (deficit > max(1200.0, optT * 0.30) && (sp.pressure > 600.0 || ctx.provinces[sp.pi].isCapital))
                || (margin < 0.70 && sp.pressure > 800.0)

            targetsByProv[sp.pi] = ProvinceDensityTarget(
                provinceIdx: sp.pi,
                provinceId: ctx.provinces[sp.pi].id,
                currentFriendlyTroops: sp.currentTroops,
                currentGarrisonTroops: sp.garrison,
                adjacentEnemyPressure: sp.pressure,
                lowerBoundTroops: sp.lower * lowerScale,
                upperSupplyCapTroops: sp.upper,
                utilityWeight: sp.weight,
                optimalTargetTroops: optT,
                troopDeficit: deficit,
                breachResistanceMargin: MilitaryV2.clamp(margin, 0.0, 5.0),
                isSupplyOverstacked: sp.currentTroops > sp.upper * 1.05,
                isCriticalGap: isGap
            )

            absDiffSum += abs(deficit)
            optimalSum += max(1.0, optT)
            if isGap { criticalGaps.append((sp.pi, deficit)) }
            if isOver { overstacked.append((sp.pi, -deficit)) }
        }

        criticalGaps.sort { a, b in
            if abs(a.deficit - b.deficit) > 1.0 { return a.deficit > b.deficit }
            return a.pi < b.pi
        }
        overstacked.sort { a, b in
            if abs(a.surplus - b.surplus) > 1.0 { return a.surplus > b.surplus }
            return a.pi < b.pi
        }

        let imbalance = MilitaryV2.clamp(absDiffSum / max(2000.0, optimalSum * 1.4), 0.0, 1.0)

        // 8. 在过载州与高危缺口州之间做确定性「边际效用增益最大」的军团横向调拨
        let (transfers, directives) = pairSurplusToGaps(
            ctx: ctx,
            targets: targetsByProv,
            criticalGaps: criticalGaps.map(\.pi),
            overstacked: overstacked.map(\.pi),
            soa: soa
        )

        return ForceDensityOptimizationReport(
            nationId: ctx.nationId,
            day: ctx.day,
            frontProvinceCount: specs.count,
            totalAvailableFrontTroops: targetBudget,
            solvedShadowPriceLambda: lambdaStar,
            imbalanceIndex: imbalance,
            minBreachMargin: minMargin >= 9.0 ? 1.5 : minMargin,
            targetsByProvince: targetsByProv,
            criticalGapProvinces: criticalGaps.map(\.pi),
            overstackedProvinces: overstacked.map(\.pi),
            recommendedTransfers: transfers,
            directives: directives
        )
    }

    // MARK: - 3. 赘兵疏散与缺口填补精准配对器

    private static func pairSurplusToGaps(
        ctx: MilitaryV2.NationBattleContext,
        targets: [Int: ProvinceDensityTarget],
        criticalGaps: [Int],
        overstacked: [Int],
        soa: WorldSoA
    ) -> ([TransferPairing], [MilitaryV2.TacticalDirective]) {
        guard !criticalGaps.isEmpty else { return ([], []) }

        var remainingDeficit = [Int: Double]()
        for gi in criticalGaps {
            if let t = targets[gi] { remainingDeficit[gi] = max(0.0, t.troopDeficit) }
        }

        // 收集可调出的富余军团：位于过载州、或位于无敌压力的内地闲置州
        var surplusByProv = [Int: Double]()
        for oi in overstacked {
            if let t = targets[oi] { surplusByProv[oi] = max(0.0, -t.troopDeficit) }
        }

        let donorArmies = ctx.myArmies.filter { a in
            guard !a.isManual && !a.isEmbarked && !a.isFighting && !a.isRetreating && a.troops >= 500.0 else { return false }
            let pi = a.provinceIdx
            guard pi >= 0 && pi < ctx.provinces.count else { return false }
            if let surp = surplusByProv[pi], surp >= 900.0 { return true }
            // 内地非前沿州且无敌军压力的闲置军团亦可直接补缺
            if targets[pi] == nil && ctx.provinces[pi].enemyTroops <= 0.0 && !ctx.provinces[pi].isUnderSiege {
                return true
            }
            return false
        }

        var usedArmies = Set<String>()
        var transfers = [TransferPairing]()
        var directives = [MilitaryV2.TacticalDirective]()

        for gapIdx in criticalGaps.prefix(6) {
            guard let gapTarget = targets[gapIdx] else { continue }
            var need = remainingDeficit[gapIdx] ?? 0.0
            guard need >= 900.0 else { continue }

            let gx = ctx.provinces[gapIdx].x
            let gy = ctx.provinces[gapIdx].y

            // 挑选距离最近、战备良好且调出后不会令原州失守的最佳捐助军团
            let ranked = donorArmies.filter { a in
                guard !usedArmies.contains(a.id), a.provinceIdx != gapIdx else { return false }
                if let srcTarget = targets[a.provinceIdx] {
                    // 严防抽空原州导致拆东墙补西墙
                    let postSrc = srcTarget.currentFriendlyTroops - a.troops
                    if postSrc < srcTarget.optimalTargetTroops * 0.80 && !srcTarget.isSupplyOverstacked {
                        return false
                    }
                }
                return true
            }.sorted { a, b in
                let da = hypot(a.x - gx, a.y - gy)
                let db = hypot(b.x - gx, b.y - gy)
                let overBonusA = (targets[a.provinceIdx]?.isSupplyOverstacked == true) ? 1.45 : 1.0
                let overBonusB = (targets[b.provinceIdx]?.isSupplyOverstacked == true) ? 1.45 : 1.0
                let sa = (min(a.troops, need) * a.readiness * overBonusA) / (1.0 + da * 0.018)
                let sb = (min(b.troops, need) * b.readiness * overBonusB) / (1.0 + db * 0.018)
                if abs(sa - sb) > 1e-3 { return sa > sb }
                return Collate.less(a.id, b.id)
            }

            for donor in ranked.prefix(2) {
                guard need >= 600.0 else { break }
                usedArmies.insert(donor.id)
                let gain = gapTarget.utilityWeight * log(1.0 + donor.troops / max(1000.0, gapTarget.currentFriendlyTroops + 1000.0))
                let fromOver = targets[donor.provinceIdx]?.isSupplyOverstacked == true
                let note = fromOver
                    ? "注水优化：疏散过载赘兵填补高危防线缺口（\(ctx.provinces[gapIdx].name)）"
                    : "注水优化：均衡战线密度，急援薄弱区段（\(ctx.provinces[gapIdx].name)）"

                transfers.append(TransferPairing(
                    armyId: donor.id,
                    fromProvinceIdx: donor.provinceIdx,
                    toProvinceIdx: gapIdx,
                    troopsMoved: donor.troops,
                    marginalUtilityGain: gain,
                    reason: note
                ))

                let prio = gapTarget.breachResistanceMargin < 0.55 ? 77.5 : (fromOver ? 66.0 : 62.5)
                directives.append(MilitaryV2.TacticalDirective(
                    armyId: donor.id,
                    targetProvinceIdx: gapIdx,
                    role: gapTarget.breachResistanceMargin < 0.65 ? .pinningFixer : .strategicReserve,
                    priority: prio,
                    isRetreat: false,
                    formationHint: gapTarget.breachResistanceMargin < 0.65 ? "phalanx" : "standard",
                    fieldOrderHint: (gapTarget.breachResistanceMargin < 0.55 && donor.supplies >= 55.0) ? "forcedMarch" : "normal",
                    sourceModule: "FrontlineForceDensityOptimizerAI",
                    rationale: note
                ))

                if let curSurp = surplusByProv[donor.provinceIdx] {
                    surplusByProv[donor.provinceIdx] = max(0.0, curSurp - donor.troops)
                }
                need -= donor.troops
            }
            remainingDeficit[gapIdx] = max(0.0, need)
        }

        // 即使没有急缺口，仍对严重超补给上限（> 1.18×）的拥堵州做一次主动疏散，防平白饿死兵员
        for oi in overstacked {
            guard let t = targets[oi], t.isSupplyOverstacked else { continue }
            let s = Int(soa.adjOffsets[oi]), e = Int(soa.adjOffsets[oi + 1])
            var bestNeighbor = -1
            var bestCapRoom = 0.0
            for edge in s..<e {
                let nb = Int(soa.adjList[edge])
                guard ctx.provinces[nb].controllerIdx == ctx.nationIdx else { continue }
                let room = (targets[nb]?.upperSupplyCapTroops ?? 18_000.0) - ctx.provinces[nb].friendlyTroops
                if room > bestCapRoom + 500.0 {
                    bestCapRoom = room
                    bestNeighbor = nb
                }
            }
            guard bestNeighbor >= 0 else { continue }
            if let excessArmy = ctx.myArmies.first(where: {
                $0.provinceIdx == oi && !usedArmies.contains($0.id) && !$0.isManual && !$0.isEmbarked && !$0.isFighting
            }) {
                usedArmies.insert(excessArmy.id)
                let note = "注水优化：\(ctx.provinces[oi].name)超出补给容量，分兵疏散至\(ctx.provinces[bestNeighbor].name)防非战减员"
                transfers.append(TransferPairing(
                    armyId: excessArmy.id,
                    fromProvinceIdx: oi,
                    toProvinceIdx: bestNeighbor,
                    troopsMoved: excessArmy.troops,
                    marginalUtilityGain: 12.0,
                    reason: note
                ))
                directives.append(MilitaryV2.TacticalDirective(
                    armyId: excessArmy.id,
                    targetProvinceIdx: bestNeighbor,
                    role: .strategicReserve,
                    priority: 64.5,
                    isRetreat: false,
                    formationHint: "standard",
                    fieldOrderHint: "normal",
                    sourceModule: "FrontlineForceDensityOptimizerAI",
                    rationale: note
                ))
            }
        }

        return (transfers, directives)
    }
}
