import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 8：后勤容量防过载、粮道护卫与敌后断粮破袭引擎（Logistics & Interdiction AI）。
///
/// 核心职责：
/// 1. **州郡后勤承载力估算与防过载疏散（Supply Limit & Anti-Overstacking）**：
///    - 结合产粮、地形吞吐、港口/都城补给枢纽与季节（冬/夏旱）精确算出每州安全兵员承载上限；
///    - 若我方过多兵团扎堆在同一低补给荒漠/山地州（兵力 > 1.35× 承载力），自动将多余闲置兵团疏散到邻近高补给侧翼州，杜绝「全军挤死饿死在同一格」；
/// 2. **生命线咽喉守卫（Supply Bridge Protection）**：
///    - 识别支撑前线多支军团的 1 跳窄粮道桥接州（尤其是割点州与海运补给港），确保其拥有守备掩护不被敌轻骑偷家；
/// 3. **紧急打通补给走廊（Emergency Supply Reopening）**：
///    - 监测所有 `supplies < 42` 或 `supplyHops >= 4` 的吃紧兵团，规划最短回撤补粮步或外部打通通道指令；
/// 4. **敌后粮道与重仓破袭（Deep Logistics Interdiction）**：
///    - 专门为高速机动军团（轻骑/机步/游击）寻找敌前沿后方薄弱的高产粮州、敌割点补给桥或未设防补给港，切敌粮道让敌正面重兵不战自溃！
public enum LogisticsInterdictionAI {

    // MARK: - 1. 后勤评估强类型结构

    /// 单州实时后勤承载评估。
    public struct ProvinceLogisticsStatus: Equatable, Sendable {
        public let provinceIdx: Int
        public let supplyCapTroops: Double
        public let currentFriendlyTroops: Double
        /// 负载率（> 1.30 触发过载疏散预警）。
        public let loadRatio: Double
        public let isOverloaded: Bool
        /// 作为己方补给生命线枢纽的重要度评分（0–100）。
        public let lifelineImportance: Double
    }

    /// 敌后破袭断粮目标。
    public struct InterdictionTarget: Equatable, Sendable {
        public let provinceIdx: Int
        public let provinceId: String
        public let targetReason: String
        public let enemyDefenseTroops: Double
        public let disruptionScore: Double
    }

    /// 当日完整后勤与破袭调度报告。
    public struct LogisticsReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let overloadedProvinces: [ProvinceLogisticsStatus]
        public let criticalLifelines: [ProvinceLogisticsStatus]
        public let interdictionTargets: [InterdictionTarget]
        public let strainedArmyCount: Int
        public let directives: [MilitaryV2.TacticalDirective]
    }

    // MARK: - 2. 后勤与断粮总解算入口

    public static func plan(
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> LogisticsReport {
        let pCount = ctx.provinces.count
        var directives = [MilitaryV2.TacticalDirective]()
        var assignedArmies = Set<String>()
        var overloaded = [ProvinceLogisticsStatus]()
        var lifelines = [ProvinceLogisticsStatus]()

        // 1. 计算所有己方或驻有己军的州郡后勤承载力与过载状态
        var statusByProv = [Int: ProvinceLogisticsStatus]()
        var armiesByProv = [Int: [MilitaryV2.ArmySnap]]()
        for a in ctx.myArmies where a.provinceIdx >= 0 && a.provinceIdx < pCount {
            armiesByProv[a.provinceIdx, default: []].append(a)
        }

        for pi in 0..<pCount {
            let p = ctx.provinces[pi]
            guard p.controllerIdx == ctx.nationIdx || p.friendlyTroops > 0.0 else { continue }
            let cap = computeSupplyCapacity(province: p, ctx: ctx)
            let load = p.friendlyTroops / max(1_000.0, cap)
            let isOver = load >= 1.32 && (armiesByProv[pi]?.count ?? 0) >= 2

            // 评估是否为补给生命线关键桥接州
            var lifeScore = 0.0
            if p.controllerIdx == ctx.nationIdx {
                if topology.friendlyArticulationProvinces.contains(pi) { lifeScore += 52.0 }
                if p.isPort && !p.isBlockaded { lifeScore += 28.0 }
                if p.isCapital { lifeScore += 35.0 }
                if p.grain >= 6_000.0 { lifeScore += 18.0 }
                // 若毗邻多支外线前沿部队，重要度显著提升
                let s = Int(soa.adjOffsets[pi]), e = Int(soa.adjOffsets[pi + 1])
                var forwardTroops = 0.0
                for edge in s..<e {
                    let nb = Int(soa.adjList[edge])
                    if nb >= 0 && nb < pCount && ctx.provinces[nb].supplyHops > p.supplyHops {
                        forwardTroops += ctx.provinces[nb].friendlyTroops
                    }
                }
                lifeScore += min(30.0, forwardTroops / 450.0)
            }

            let st = ProvinceLogisticsStatus(
                provinceIdx: pi,
                supplyCapTroops: cap,
                currentFriendlyTroops: p.friendlyTroops,
                loadRatio: load,
                isOverloaded: isOver,
                lifelineImportance: MilitaryV2.clamp(lifeScore, 0.0, 100.0)
            )
            statusByProv[pi] = st
            if isOver { overloaded.append(st) }
            if lifeScore >= 48.0 { lifelines.append(st) }
        }

        overloaded.sort { a, b in abs(a.loadRatio - b.loadRatio) > 1e-4 ? a.loadRatio > b.loadRatio : a.provinceIdx < b.provinceIdx }
        lifelines.sort { a, b in abs(a.lifelineImportance - b.lifelineImportance) > 1e-4 ? a.lifelineImportance > b.lifelineImportance : a.provinceIdx < b.provinceIdx }

        // 2. 疏散严重过载扎堆州的多余非交战军团（防止冬季/荒漠叠兵活活饿死）
        for over in overloaded.prefix(4) {
            let localArmies = (armiesByProv[over.provinceIdx] ?? [])
                .filter { !$0.isManual && !$0.isEmbarked && !$0.isFighting && !assignedArmies.contains($0.id) }
                .sorted { $0.troops < $1.troops } // 优先疏散较小或较机动的偏师，保留主力正位
            var excess = over.currentFriendlyTroops - over.supplyCapTroops * 1.05
            for a in localArmies where excess > 400.0 {
                guard let reliefTile = pickDecongestionNeighbor(
                    from: over.provinceIdx,
                    army: a,
                    statusByProv: statusByProv,
                    ctx: ctx,
                    fields: fields,
                    soa: soa
                ) else { break }
                assignedArmies.insert(a.id)
                excess -= a.troops
                directives.append(MilitaryV2.TacticalDirective(
                    armyId: a.id,
                    targetProvinceIdx: reliefTile,
                    role: .strategicReserve,
                    priority: 73.0,
                    isRetreat: false,
                    formationHint: "skirmish",
                    fieldOrderHint: "normal",
                    sourceModule: "LogisticsInterdictionAI",
                    rationale: "后勤疏散：\(ctx.provinces[over.provinceIdx].name)驻兵超载（\(Int(over.loadRatio * 100))%），分兵至邻州补粮防饥荒减员"
                ))
            }
        }

        // 3. 紧急补粮：对补给枯竭（< 36）或深陷长粮道（hops ≥ 4 且 supplies < 52）的军团指明回撤补粮步
        var strainedCount = 0
        for a in ctx.myArmies where !a.isManual && !a.isEmbarked && a.provinceIdx >= 0 {
            let hops = ctx.provinces[a.provinceIdx].supplyHops
            let isStrained = a.supplies < 36.0 || (hops >= 4 && a.supplies < 54.0)
            guard isStrained else { continue }
            strainedCount += 1
            guard !assignedArmies.contains(a.id) && !a.isFighting else { continue }
            if let hub = fields.bestSafeRetreatProvince(from: a.provinceIdx, ctx: ctx, soa: soa, maxHops: 2) {
                if hub != a.provinceIdx {
                    assignedArmies.insert(a.id)
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: a.id,
                        targetProvinceIdx: hub,
                        role: .recoveryRotation,
                        priority: a.supplies < 24.0 ? 89.0 : 79.0,
                        isRetreat: true,
                        formationHint: "skirmish",
                        fieldOrderHint: "entrench",
                        sourceModule: "LogisticsInterdictionAI",
                        rationale: "军粮告急（余 \(Int(a.supplies))%），撤回\(ctx.provinces[hub].name)接通粮道休整"
                    ))
                }
            }
        }

        // 4. 护卫高危补给生命线（高威胁且无人驻守的割点/核心海港）
        for life in lifelines.prefix(3) {
            let lp = ctx.provinces[life.provinceIdx]
            guard fields.threat[life.provinceIdx] >= 30.0 && lp.friendlyTroops < 1_000.0 && !lp.isUnderSiege else { continue }
            if let guardArmy = ctx.myArmies.filter({ a in
                !a.isManual && !a.isEmbarked && !assignedArmies.contains(a.id) && !a.isFighting && a.provinceIdx >= 0
            }).min(by: { a, b in
                let da = jsHypot(a.x - lp.x, a.y - lp.y)
                let db = jsHypot(b.x - lp.x, b.y - lp.y)
                return abs(da - db) > 1e-4 ? da < db : Collate.less(a.id, b.id)
            }) {
                if jsHypot(guardArmy.x - lp.x, guardArmy.y - lp.y) <= 180.0 && guardArmy.provinceIdx != life.provinceIdx {
                    assignedArmies.insert(guardArmy.id)
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: guardArmy.id,
                        targetProvinceIdx: life.provinceIdx,
                        role: .consolidationGuard,
                        priority: 74.0,
                        isRetreat: false,
                        formationHint: "phalanx",
                        fieldOrderHint: "entrench",
                        sourceModule: "LogisticsInterdictionAI",
                        rationale: "重兵护卫补给生命线咽喉\(lp.name)，严防敌骑偷袭断粮"
                    ))
                }
            }
        }

        // 5. 敌后粮道破袭（挑选敌薄弱割点桥、敌后大粮仓与未设防敌港，派高速轻骑/机步渗透断敌粮道！）
        let interdictionTargets = identifyEnemyLogisticsTargets(ctx: ctx, intel: intel, topology: topology, fields: fields, soa: soa)
        let fastRaiders = ctx.myArmies.filter { a in
            !a.isManual && !a.isEmbarked && !assignedArmies.contains(a.id)
                && !a.isFighting && a.tacticalClass == .fastMobile
                && a.healthRatio >= 0.55 && a.supplies >= 55.0 && a.provinceIdx >= 0
        }
        if !fastRaiders.isEmpty && !interdictionTargets.isEmpty {
            let maxRaiders = min(2, max(1, fastRaiders.count / 2))
            var dispatched = 0
            for tgt in interdictionTargets.prefix(maxRaiders) {
                let tp = ctx.provinces[tgt.provinceIdx]
                guard let raider = fastRaiders.filter({ !assignedArmies.contains($0.id) }).min(by: { a, b in
                    let da = jsHypot(a.x - tp.x, a.y - tp.y)
                    let db = jsHypot(b.x - tp.x, b.y - tp.y)
                    return abs(da - db) > 1e-4 ? da < db : Collate.less(a.id, b.id)
                }) else { break }
                if jsHypot(raider.x - tp.x, raider.y - tp.y) <= 260.0 && raider.provinceIdx != tgt.provinceIdx {
                    assignedArmies.insert(raider.id)
                    dispatched += 1
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: raider.id,
                        targetProvinceIdx: tgt.provinceIdx,
                        role: .logisticsRaider,
                        priority: 76.0,
                        isRetreat: false,
                        formationHint: "skirmish",
                        fieldOrderHint: "forcedMarch",
                        sourceModule: "LogisticsInterdictionAI",
                        rationale: "奇兵断粮：直扑敌方\(tp.name)（\(tgt.targetReason)）瘫痪敌前线补给"
                    ))
                }
                if dispatched >= maxRaiders { break }
            }
        }

        return LogisticsReport(
            nationId: ctx.nationId,
            day: ctx.day,
            overloadedProvinces: overloaded,
            criticalLifelines: lifelines,
            interdictionTargets: interdictionTargets,
            strainedArmyCount: strainedCount,
            directives: directives
        )
    }

    // MARK: - 3. 辅助承载力与目标计算

    public static func computeSupplyCapacity(province p: MilitaryV2.ProvinceSnap, ctx: MilitaryV2.NationBattleContext) -> Double {
        var base = 6_500.0 + min(14_000.0, p.grain * 1.15) + min(8_000.0, p.population * 0.045)
        if p.isCapital { base += 9_000.0 }
        if p.isPort && !p.isBlockaded { base += 5_500.0 }
        if p.isBlockaded { base *= 0.68 }
        base *= p.terrain.supplyThroughput
        if p.supplyHops >= 3 { base *= max(0.45, 1.0 - Double(p.supplyHops - 2) * 0.14) }
        if p.disaster == "famine" || p.disaster == "snow" { base *= 0.62 }
        // 时代后勤科技越高，单州容纳大兵团能力越强
        let techScale = 1.0 + Double(max(0, ctx.militaryTech - 1)) * 0.09
        return MilitaryV2.clamp(base * techScale / max(0.85, ctx.eraProfile.logisticsSensitivity), 2_200.0, 55_000.0)
    }

    private static func pickDecongestionNeighbor(
        from originIdx: Int,
        army: MilitaryV2.ArmySnap,
        statusByProv: [Int: ProvinceLogisticsStatus],
        ctx: MilitaryV2.NationBattleContext,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> Int? {
        let s = Int(soa.adjOffsets[originIdx]), e = Int(soa.adjOffsets[originIdx + 1])
        var bestIdx = -1
        var bestScore = -1e9
        for edge in s..<e {
            let nb = Int(soa.adjList[edge])
            guard nb >= 0 && nb < ctx.provinces.count else { continue }
            let p = ctx.provinces[nb]
            guard p.controllerIdx == ctx.nationIdx && !p.isUnderSiege && p.enemyTroops <= 50.0 else { continue }
            let cap = statusByProv[nb]?.supplyCapTroops ?? computeSupplyCapacity(province: p, ctx: ctx)
            let projectedLoad = (p.friendlyTroops + army.troops) / max(1_000.0, cap)
            guard projectedLoad < 1.15 else { continue }
            let sc = (1.15 - projectedLoad) * 50.0 + fields.supplySecurity[nb] * 0.5 + fields.stagingRallyScore[nb] * 0.35
            if sc > bestScore + 1e-4 || (abs(sc - bestScore) <= 1e-4 && (bestIdx == -1 || nb < bestIdx)) {
                bestScore = sc
                bestIdx = nb
            }
        }
        return bestIdx >= 0 ? bestIdx : nil
    }

    private static func identifyEnemyLogisticsTargets(
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> [InterdictionTarget] {
        let enemySet = Set(ctx.enemyNationIndices)
        var targets = [InterdictionTarget]()
        for pi in 0..<ctx.provinces.count {
            let p = ctx.provinces[pi]
            guard enemySet.contains(p.controllerIdx) else { continue }
            // 只挑接壤或 2 跳内敌薄弱要害，绝不派轻骑穿半个地球送死
            let distFromFront = intel.cellsByProvince[pi]?.distanceFromFront ?? 9
            guard distFromFront <= 2 else { continue }
            let defTroops = (intel.cellsByProvince[pi]?.estimatedEnemyTroops ?? p.enemyTroops) + p.garrisonTroops * 0.65
            guard defTroops <= 2_400.0 && p.defenseLevel <= 3.0 else { continue }

            var score = 0.0
            var reason = ""
            if topology.enemyArticulationProvinces.contains(pi) {
                score += 65.0
                reason = "敌国割点补给桥梁"
            }
            if p.isPort && !p.isBlockaded {
                score += 36.0
                if reason.isEmpty { reason = "敌军海运补给枢纽港" }
            }
            if p.grain >= 5_500.0 {
                score += min(34.0, p.grain / 320.0)
                if reason.isEmpty { reason = "敌前线核心大粮仓" }
            }
            if p.isEmptyCity {
                score += 32.0
                if reason.isEmpty { reason = "敌后无防空城" }
            }
            guard score >= 36.0 else { continue }
            score += fields.encirclement[pi] * 0.35 - defTroops * 0.015 - Double(distFromFront - 1) * 14.0
            targets.append(InterdictionTarget(
                provinceIdx: pi,
                provinceId: p.id,
                targetReason: reason,
                enemyDefenseTroops: defTroops,
                disruptionScore: score
            ))
        }
        targets.sort { a, b in
            if abs(a.disruptionScore - b.disruptionScore) > 1e-4 { return a.disruptionScore > b.disruptionScore }
            return a.provinceIdx < b.provinceIdx
        }
        return Array(targets.prefix(6))
    }
}
