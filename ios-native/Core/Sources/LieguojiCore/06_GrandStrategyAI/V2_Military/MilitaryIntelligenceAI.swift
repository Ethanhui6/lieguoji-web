import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 1：军事侦察与敌情研判引擎（Military Intelligence AI）。
///
/// 核心职责：
/// 1. **战争迷雾感知与侦察置信度衰减**：前沿接壤与有制空/侦察网覆盖之州保持高置信度，敌纵深腹地按距前线跳数与时间呈指数衰减；
/// 2. **边境集结与突袭预警**：维护每国按州滚动兵力基线（EMA），自动识别敌军突然集结、炮兵重装前推与渡海集结异动；
/// 3. **敌军战役意图分类（6 类）**：基于兵力分布、移动向量、港口集结、伤亡态势与政体学说推演敌军是准备总攻、牵制、两栖登陆、固守、溃退还是游击；
/// 4. **敌情预测主攻轴线与贝叶斯战力修正**：预测敌军最可能发起突破的 1–3 个己方薄弱州，提前向预备队与前沿防线发出警报；
/// 5. **名将防欺骗与识破佯攻**：高军事才能统帅能从敌兵力密度/后勤方向识别「声东击西」佯攻，避免被敌轻兵引走主力。
public enum MilitaryIntelligenceAI {

    // MARK: - 1. 强类型数据结构

    /// 敌军研判战役意图分类。
    public enum EnemyIntent: String, Codable, CaseIterable, Sendable {
        case imminentInvasion = "imminent_invasion"       // 边境重兵集结，即将发动主攻突破
        case borderPinning = "border_pinning"             // 正面牵制对峙，疑有侧翼迂回
        case amphibiousStaging = "amphibious_staging"     // 港口密集集结，准备跨海登陆
        case strategicDefense = "strategic_defense"       // 依托要塞险隘固守待援
        case retreatRegrouping = "retreat_regrouping"     // 残部后撤休整重编
        case opportunisticRaiding = "opportunistic_raid"  // 轻骑/机步穿插袭扰后方补给线

        public var label: String {
            switch self {
            case .imminentInvasion:     return "重兵压境·箭在弦上"
            case .borderPinning:        return "正面牵制·暗藏侧翼"
            case .amphibiousStaging:    return "港口集结·意图渡海"
            case .strategicDefense:     return "凭险固守·以逸待劳"
            case .retreatRegrouping:    return "残军退守·重整旗鼓"
            case .opportunisticRaiding: return "轻骑袭扰·窥伺粮道"
            }
        }
    }

    /// 单个州郡的侦察观测记录。
    public struct ProvinceIntelCell: Equatable, Sendable {
        public let provinceIdx: Int
        public let provinceId: String
        /// 侦察到的敌军兵力估算值（含才能决定的迷雾观测误差）。
        public let estimatedEnemyTroops: Double
        /// 侦察到的敌军军团数。
        public let observedArmyCount: Int
        /// 敌方守备军估算值。
        public let estimatedGarrison: Double
        /// 观测置信度（0.15–1.0）：接壤州 0.85–1.0，纵深 2 跳 0.55–0.80，远纵深 0.20–0.50。
        public let confidence: Double
        /// 相对 10 日滚动均线的兵力增幅（> 1.35 表示显著增兵集结）。
        public let buildupRatio: Double
        /// 是否处于敌军进攻集结高危状态。
        public let isBuildupAlert: Bool
        /// 是否识别出敌重炮/突击集群（可能即将强攻要塞）。
        public let hasHeavyAssaultForce: Bool
        /// 是否识别出敌高速机动集群（可能准备穿插包抄）。
        public let hasFastFlankForce: Bool
        /// 疑似佯攻指数（0.0–1.0；高则说明此地虽有敌动静但未必是真正主攻点）。
        public let feintSuspicion: Double
        /// 距己方最近控制州的拓扑跳数（0 = 己方或接壤）。
        public let distanceFromFront: Int
    }

    /// 敌军即将打击己方某州的早期预警条目。
    public struct StrikeWarning: Equatable, Sendable {
        public let threatenedProvinceIdx: Int
        public let threatenedProvinceId: String
        public let stagingEnemyProvinceIdx: Int
        public let sourceEnemyNationIdx: Int
        /// 威胁紧迫度评分（0–100）。
        public let urgencyScore: Double
        /// 预估来袭敌军总兵力。
        public let incomingTroopEstimate: Double
        /// 预估己方当前防卫缺口（正数表示急需增援）。
        public let defenseDeficit: Double
        /// 是否为跨海两栖登陆威胁。
        public let isAmphibiousThreat: Bool
        /// 是否疑似敌方佯攻诱饵。
        public let likelyFeint: Bool
    }

    /// 单个敌国的完整军事情报档案。
    public struct EnemyNationDossier: Equatable, Sendable {
        public let enemyNationIdx: Int
        public let enemyNationId: String
        public let estimatedTotalTroops: Double
        public let frontlineTroops: Double
        public let unseenReserveEstimate: Double
        public let mobileForceShare: Double
        public let artilleryShare: Double
        public let averageEnemyReadiness: Double
        public let commanderThreatScore: Double
        public let inferredIntent: EnemyIntent
        public let intentConfidence: Double
        /// 历史交战贝叶斯校正系数（0.72–1.38；>1.0 表示此敌实战战斗力高于纸面兵力）。
        public let bayesianQualityFactor: Double
        /// 敌国补给脆弱度（0.0–1.0；高则适合对其发动后勤断粮游击）。
        public let supplyVulnerability: Double
        /// 敌军在各港口的待航集结度（0.0–1.0）。
        public let amphibiousStagingIndex: Double
    }

    /// 国家当日完整战区军事情报报告（供全部上游战役、势场、合围与解围模块消费）。
    public struct TheaterIntelReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        /// 己方情报网覆盖质量（0.35–1.0，由军科、将领才能、制空与国运决定）。
        public let reconQuality: Double
        public let cellsByProvince: [Int: ProvinceIntelCell]
        public let dossiers: [Int: EnemyNationDossier]
        public let warnings: [StrikeWarning]
        /// 按威胁紧迫度排序的最危险己方州索引（最多 8 个）。
        public let topThreatenedFriendlyProvinces: [Int]
        /// 识别到的敌方重兵集结高危州（最多 8 个）。
        public let topEnemyStagingProvinces: [Int]
        /// 敌军最薄弱且高价值的侦察突破口候选（最多 8 个）。
        public let exposedEnemyWeakPoints: [Int]
        /// 全战区敌军总估算兵力与己方总兵力之比。
        public let perceivedThreatRatio: Double
        /// 是否检测到大规模敌军跨海两栖准备。
        public let amphibiousAlertActive: Bool
    }

    // MARK: - 2. 情报网络综合评估入口

    /// 为单个交战国执行完整侦察、战争迷雾推算、集结异动检测、敌意图分类与主攻预警。
    /// 时间复杂度：O(P + E + A)，确定性排序，零随机抖动。
    public static func assess(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        soa: WorldSoA
    ) -> TheaterIntelReport {
        let pCount = ctx.provinces.count
        let day = ctx.day
        let talentNorm = MilitaryV2.clamp((ctx.aiProfile.militaryTalent - 25.0) / 70.0, 0.0, 1.0)
        let techBonus = min(0.22, Double(max(0, ctx.militaryTech - 1)) * 0.032)
        let airBonus: Double = ctx.airEnabled ? 0.12 : 0.0
        let reconQuality = MilitaryV2.clamp(0.42 + talentNorm * 0.34 + techBonus + airBonus, 0.35, 0.98)

        // 1. 计算每个州到己方/友邦实控区的最短拓扑跳数（多源 BFS，上限 4 跳）
        let frontDist = computeDistanceFromFriendly(ctx: ctx, soa: soa, maxHops: 4)

        // 2. 读取上次记录的滚动兵力基线，便于检测边境兵力骤增（Buildup Detection）
        let prevBaseline = loadProvinceBaseline(r, nationId: ctx.nationId)
        var nextBaseline = [String: Double]()

        // 3. 按州汇总敌军兵种构成（突击重装 / 炮火 / 高速机动 / 战备）
        var enemyStatsByProv = [Int: (total: Double, heavy: Double, fast: Double, fire: Double, readySum: Double, count: Int, maxCmd: Int)]()
        var enemyStatsByNation = [Int: (total: Double, front: Double, port: Double, fast: Double, fire: Double, readySum: Double, count: Int, maxCmd: Int, lowSupplyCount: Int, retreatingCount: Int)]()

        let enemySet = Set(ctx.enemyNationIndices)
        for a in ctx.enemyArmies {
            let pi = a.provinceIdx
            guard pi >= 0 && pi < pCount else { continue }
            let isHeavy = (a.tacticalClass == .heavyShock || a.tacticalClass == .eliteGuard)
            let isFast = (a.tacticalClass == .fastMobile)
            let isFire = (a.tacticalClass == .fireSupport)

            var ps = enemyStatsByProv[pi] ?? (0, 0, 0, 0, 0, 0, 40)
            ps.total += a.troops
            if isHeavy { ps.heavy += a.troops }
            if isFast { ps.fast += a.troops }
            if isFire { ps.fire += a.troops }
            ps.readySum += a.readiness * a.troops
            ps.count += 1
            if a.commanderMilitary > ps.maxCmd { ps.maxCmd = a.commanderMilitary }
            enemyStatsByProv[pi] = ps

            var ns = enemyStatsByNation[a.nationIdx] ?? (0, 0, 0, 0, 0, 0, 0, 45, 0, 0)
            ns.total += a.troops
            if frontDist[pi] <= 1 { ns.front += a.troops }
            if ctx.provinces[pi].isPort { ns.port += a.troops }
            if isFast { ns.fast += a.troops }
            if isFire { ns.fire += a.troops }
            ns.readySum += a.readiness * a.troops
            ns.count += 1
            if a.commanderMilitary > ns.maxCmd { ns.maxCmd = a.commanderMilitary }
            if a.supplies < 42.0 { ns.lowSupplyCount += 1 }
            if a.isRetreating || a.healthRatio < 0.40 { ns.retreatingCount += 1 }
            enemyStatsByNation[a.nationIdx] = ns
        }

        // 4. 构建逐州侦察格子（含战争迷雾观测噪声、置信度衰减与佯攻识别）
        var cells = [Int: ProvinceIntelCell](minimumCapacity: min(pCount, 256))
        var stagingCandidates = [(pi: Int, score: Double)]()
        var weakPointCandidates = [(pi: Int, score: Double)]()

        for pi in 0..<pCount {
            let p = ctx.provinces[pi]
            let dist = frontDist[pi]
            let isEnemyLand = enemySet.contains(p.controllerIdx)
            let hasEnemyPresent = p.enemyTroops > 0.0
            guard isEnemyLand || hasEnemyPresent || dist <= 1 else { continue }

            // 置信度模型：己方州/一线接壤最高，远离前线按跳数递减
            let baseConf: Double
            switch dist {
            case 0:  baseConf = 0.98
            case 1:  baseConf = 0.86
            case 2:  baseConf = 0.66
            case 3:  baseConf = 0.44
            default: baseConf = 0.24
            }
            let conf = MilitaryV2.clamp(baseConf * (0.65 + reconQuality * 0.42), 0.18, 1.0)
            let trueEnemy = p.enemyTroops

            // 按置信度与将领侦察能力生成确定性观测误差（高才+高置信度误差 < ±6%，低才远纵深可达 ±35%）
            let maxErr = (1.0 - conf) * (0.45 - talentNorm * 0.24)
            let signedNoise = MilitaryV2.deterministicSigned("\(ctx.nationId)|intel|\(p.id)", day: day / 3, salt: 0x41F2)
            let estEnemy = trueEnemy > 0.0
                ? max(0.0, trueEnemy * (1.0 + signedNoise * maxErr))
                : (dist >= 2 && conf < 0.45 && signedNoise > 0.82 ? 450.0 * (1.0 - conf) : 0.0)

            let prevEMA = prevBaseline[p.id] ?? estEnemy
            let nextEMA = prevEMA * 0.72 + estEnemy * 0.28
            if isEnemyLand || estEnemy > 50.0 {
                nextBaseline[p.id] = nextEMA
            }
            let buildupRatio = (prevEMA > 400.0)
                ? (estEnemy / prevEMA)
                : (estEnemy >= 2_200.0 ? 1.85 : 1.0)
            let isBuildup = (estEnemy >= 2_000.0 && buildupRatio >= 1.38)
                || (dist == 1 && estEnemy >= max(3_500.0, ctx.myTotalTroops * 0.18))

            let eStat = enemyStatsByProv[pi]
            let hasHeavy = (eStat?.heavy ?? 0.0) + (eStat?.fire ?? 0.0) >= 1_200.0
            let hasFast = (eStat?.fast ?? 0.0) >= 900.0

            // 识别疑似佯攻：敌军虽有移动部队，但兵力偏轻、无重炮/突击主力、且对面是我方高级要塞
            let feintSus = evaluateFeintSuspicion(
                province: p,
                estEnemy: estEnemy,
                hasHeavy: hasHeavy,
                hasFast: hasFast,
                dist: dist,
                reconQuality: reconQuality,
                ctx: ctx,
                soa: soa
            )

            let garErr = MilitaryV2.deterministicSigned("\(ctx.nationId)|gar|\(p.id)", day: day / 5, salt: 0x9B31)
            let estGar = max(0.0, p.garrisonTroops * (1.0 + garErr * maxErr * 0.65))

            let cell = ProvinceIntelCell(
                provinceIdx: pi,
                provinceId: p.id,
                estimatedEnemyTroops: estEnemy,
                observedArmyCount: eStat?.count ?? p.enemyArmyCount,
                estimatedGarrison: estGar,
                confidence: conf,
                buildupRatio: buildupRatio,
                isBuildupAlert: isBuildup,
                hasHeavyAssaultForce: hasHeavy,
                hasFastFlankForce: hasFast,
                feintSuspicion: feintSus,
                distanceFromFront: dist
            )
            cells[pi] = cell

            if isEnemyLand && dist <= 2 && estEnemy >= 1_500.0 {
                let stageScore = estEnemy * 0.01 + (isBuildup ? 42.0 : 0.0) + (hasHeavy ? 18.0 : 0.0) - feintSus * 22.0
                stagingCandidates.append((pi, stageScore))
            }

            if isEnemyLand && dist == 1 {
                let totalDef = estEnemy + estGar
                var weakScore = 100.0 - min(95.0, totalDef / 90.0)
                if p.isEmptyCity { weakScore += 55.0 }
                if p.isConsolidating { weakScore += 22.0 }
                if p.isCapital { weakScore += 36.0 }
                if p.isPort { weakScore += 18.0 }
                if p.defenseLevel >= 4.0 { weakScore -= (p.defenseLevel - 2.0) * 14.0 }
                if p.terrain.isMountain { weakScore -= 18.0 }
                if p.terrain.hasMajorRiver { weakScore -= 10.0 }
                weakScore *= (0.75 + conf * 0.25)
                if weakScore > 12.0 {
                    weakPointCandidates.append((pi, weakScore))
                }
            }
        }

        // 5. 为每个敌国建立档案与意图推演
        var dossiers = [Int: EnemyNationDossier](minimumCapacity: ctx.enemyNationIndices.count)
        let bayesianMap = loadBayesianMemory(r, nationId: ctx.nationId)
        var totalPerceivedEnemy = 0.0
        var amphibiousAlert = false

        for enIdx in ctx.enemyNationIndices.sorted() {
            guard enIdx >= 0 && enIdx < soa.nationCount else { continue }
            let enId = soa.nationIds[enIdx]
            let st = enemyStatsByNation[enIdx] ?? (0, 0, 0, 0, 0, 0, 0, 50, 0, 0)
            let bayesQ = MilitaryV2.clamp(bayesianMap[enId] ?? 1.0, 0.72, 1.38)

            // 估算未暴露的后方预备队（高才能国家懂得为视野外预留估算，不会低估大国纵深）
            let enemyProvCount = Double(max(1, Int(soa.nationProvCount[enIdx])))
            let visibleErr = MilitaryV2.deterministicSigned("\(ctx.nationId)|nat|\(enId)", day: day / 4, salt: 0x771A)
            let estVisible = max(0.0, st.total * (1.0 + visibleErr * (1.0 - reconQuality) * 0.28))
            let reserveRatio = MilitaryV2.clamp((enemyProvCount / 35.0) * 0.18 * (0.4 + reconQuality * 0.6), 0.0, 0.35)
            let unseenReserve = estVisible * reserveRatio

            let denom = max(1.0, st.total)
            let mobileShare = MilitaryV2.clamp(st.fast / denom, 0.0, 1.0)
            let artShare = MilitaryV2.clamp(st.fire / denom, 0.0, 1.0)
            let avgReady = st.total > 1.0 ? MilitaryV2.clamp(st.readySum / st.total, 0.1, 1.0) : 0.7
            let supplyVuln = st.count > 0 ? MilitaryV2.clamp(Double(st.lowSupplyCount) / Double(st.count) + (1.0 - avgReady) * 0.35, 0.0, 1.0) : 0.2
            let retreatShare = st.count > 0 ? (Double(st.retreatingCount) / Double(st.count)) : 0.0
            let portStaging = MilitaryV2.clamp(st.port / max(1_500.0, st.total * 0.55), 0.0, 1.0)
            let frontShare = st.front / denom

            let (intent, intentConf) = classifyEnemyIntent(
                enemyIdx: enIdx,
                frontShare: frontShare,
                portStaging: portStaging,
                mobileShare: mobileShare,
                artShare: artShare,
                retreatShare: retreatShare,
                avgReady: avgReady,
                myTroops: ctx.myTotalTroops,
                enemyTroops: estVisible,
                reconQuality: reconQuality,
                cells: cells,
                ctx: ctx
            )
            if intent == .amphibiousStaging && portStaging >= 0.45 {
                amphibiousAlert = true
            }

            let dossier = EnemyNationDossier(
                enemyNationIdx: enIdx,
                enemyNationId: enId,
                estimatedTotalTroops: estVisible + unseenReserve,
                frontlineTroops: st.front,
                unseenReserveEstimate: unseenReserve,
                mobileForceShare: mobileShare,
                artilleryShare: artShare,
                averageEnemyReadiness: avgReady,
                commanderThreatScore: MilitaryV2.clamp(Double(st.maxCmd) / 100.0, 0.25, 1.25),
                inferredIntent: intent,
                intentConfidence: intentConf,
                bayesianQualityFactor: bayesQ,
                supplyVulnerability: supplyVuln,
                amphibiousStagingIndex: portStaging
            )
            dossiers[enIdx] = dossier
            totalPerceivedEnemy += dossier.estimatedTotalTroops * bayesQ
        }

        // 6. 预测敌军最可能突破我方的 1–8 个高危州（生成 StrikeWarning 供防线与预备队响应）
        let warnings = predictEnemyStrikeAxes(
            ctx: ctx,
            soa: soa,
            cells: cells,
            dossiers: dossiers,
            reconQuality: reconQuality
        )

        stagingCandidates.sort { a, b in
            if abs(a.score - b.score) > 1e-4 { return a.score > b.score }
            return a.pi < b.pi
        }
        weakPointCandidates.sort { a, b in
            if abs(a.score - b.score) > 1e-4 { return a.score > b.score }
            return a.pi < b.pi
        }

        // 7. 持久化滚动基线（每 3 日刷新一次，降低 JS 写入成本）
        if day % 3 == 0 {
            saveProvinceBaseline(r, nationId: ctx.nationId, baseline: nextBaseline, day: day)
        }

        let topThreatened = warnings.prefix(8).map(\.threatenedProvinceIdx)
        let threatRatio = totalPerceivedEnemy / max(600.0, ctx.myTotalTroops)

        return TheaterIntelReport(
            nationId: ctx.nationId,
            day: day,
            reconQuality: reconQuality,
            cellsByProvince: cells,
            dossiers: dossiers,
            warnings: warnings,
            topThreatenedFriendlyProvinces: Array(topThreatened),
            topEnemyStagingProvinces: stagingCandidates.prefix(8).map(\.pi),
            exposedEnemyWeakPoints: weakPointCandidates.prefix(8).map(\.pi),
            perceivedThreatRatio: MilitaryV2.clamp(threatRatio, 0.05, 20.0),
            amphibiousAlertActive: amphibiousAlert
        )
    }

    // MARK: - 3. 敌军意图与佯攻识别算法

    /// 评估敌方在某州的活动是否可能是「声东击西」佯攻（高才能统帅识破率显著更高）。
    private static func evaluateFeintSuspicion(
        province p: MilitaryV2.ProvinceSnap,
        estEnemy: Double,
        hasHeavy: Bool,
        hasFast: Bool,
        dist: Int,
        reconQuality: Double,
        ctx: MilitaryV2.NationBattleContext,
        soa: WorldSoA
    ) -> Double {
        guard dist == 1, estEnemy > 200.0 else { return 0.0 }
        // 若敌军只有轻兵/少量兵力，对着我方高防要塞/险峻山地佯动，极可能是牵制佯攻
        let s = Int(soa.adjOffsets[p.index]), e = Int(soa.adjOffsets[p.index + 1])
        var maxAdjFriendlyDef = 1.0
        var adjFriendlyTroops = 0.0
        for edge in s..<e {
            let nb = Int(soa.adjList[edge])
            if nb >= 0 && nb < ctx.provinces.count && ctx.provinces[nb].controllerIdx == ctx.nationIdx {
                maxAdjFriendlyDef = max(maxAdjFriendlyDef, ctx.provinces[nb].defenseLevel)
                adjFriendlyTroops += ctx.provinces[nb].friendlyTroops
            }
        }
        var suspicion = 0.0
        if !hasHeavy && maxAdjFriendlyDef >= 3.5 && estEnemy < max(2_600.0, adjFriendlyTroops * 0.75) {
            suspicion += 0.45
        }
        if hasFast && !hasHeavy && estEnemy < 1_800.0 {
            suspicion += 0.22
        }
        if p.terrain.isMountain && !hasHeavy && estEnemy < 2_200.0 {
            suspicion += 0.18
        }
        // 只有侦察能力足够强的国家才能准确识破佯攻；弱国容易上当
        return MilitaryV2.clamp(suspicion * reconQuality, 0.0, 0.92)
    }

    /// 综合兵力拓扑、移动兵种占比、港口集结与伤亡率对敌军战略意图进行 6 类分类。
    private static func classifyEnemyIntent(
        enemyIdx: Int,
        frontShare: Double,
        portStaging: Double,
        mobileShare: Double,
        artShare: Double,
        retreatShare: Double,
        avgReady: Double,
        myTroops: Double,
        enemyTroops: Double,
        reconQuality: Double,
        cells: [Int: ProvinceIntelCell],
        ctx: MilitaryV2.NationBattleContext
    ) -> (EnemyIntent, Double) {
        var scores: [EnemyIntent: Double] = [
            .imminentInvasion: 15.0,
            .borderPinning: 18.0,
            .amphibiousStaging: 5.0,
            .strategicDefense: 16.0,
            .retreatRegrouping: 8.0,
            .opportunisticRaiding: 10.0
        ]

        var buildupHits = 0
        for (_, cell) in cells {
            if ctx.provinces[cell.provinceIdx].controllerIdx == enemyIdx && cell.isBuildupAlert {
                buildupHits += 1
            }
        }

        let ratio = enemyTroops / max(600.0, myTroops)
        if buildupHits >= 1 && ratio >= 0.85 {
            scores[.imminentInvasion, default: 0] += 36.0 + Double(min(3, buildupHits)) * 12.0 + artShare * 22.0
        }
        if frontShare >= 0.65 && ratio >= 1.05 {
            scores[.imminentInvasion, default: 0] += 22.0
        }
        if frontShare >= 0.50 && ratio >= 0.70 && ratio <= 1.15 {
            scores[.borderPinning, default: 0] += 26.0
        }
        if portStaging >= 0.42 {
            scores[.amphibiousStaging, default: 0] += 48.0 * portStaging
        }
        if ratio < 0.78 && retreatShare < 0.35 {
            scores[.strategicDefense, default: 0] += 34.0 + (1.0 - ratio) * 28.0
        }
        if retreatShare >= 0.32 || avgReady < 0.44 {
            scores[.retreatRegrouping, default: 0] += 45.0 + retreatShare * 40.0
        }
        if mobileShare >= 0.34 && ratio < 1.15 {
            scores[.opportunisticRaiding, default: 0] += 32.0 + mobileShare * 28.0
        }

        var bestIntent: EnemyIntent = .borderPinning
        var bestVal = -1e9
        var secondVal = -1e9
        for intent in EnemyIntent.allCases {
            let v = scores[intent] ?? 0.0
            if v > bestVal {
                secondVal = bestVal
                bestVal = v
                bestIntent = intent
            } else if v > secondVal {
                secondVal = v
            }
        }
        let margin = max(0.0, bestVal - secondVal)
        let conf = MilitaryV2.clamp((0.45 + min(0.45, margin / 65.0)) * (0.65 + reconQuality * 0.35), 0.25, 0.96)
        return (bestIntent, conf)
    }

    /// 推演敌军最可能发起突破的己方州，给出紧迫度排序、防御缺口估算与佯攻标记。
    private static func predictEnemyStrikeAxes(
        ctx: MilitaryV2.NationBattleContext,
        soa: WorldSoA,
        cells: [Int: ProvinceIntelCell],
        dossiers: [Int: EnemyNationDossier],
        reconQuality: Double
    ) -> [StrikeWarning] {
        let pCount = ctx.provinces.count
        let enemySet = Set(ctx.enemyNationIndices)
        var warnings = [StrikeWarning]()

        for pi in 0..<pCount {
            let p = ctx.provinces[pi]
            guard p.controllerIdx == ctx.nationIdx else { continue }

            let s = Int(soa.adjOffsets[pi]), e = Int(soa.adjOffsets[pi + 1])
            var incoming = 0.0
            var worstStagingIdx = -1
            var worstStagingTroops = -1.0
            var sourceEnemy = -1
            var maxBuildup = 1.0
            var minFeint = 1.0
            var adjEnemyCount = 0

            // 若本州本身正被敌军入侵/围城，紧迫度直接拉满
            if p.enemyTroops > 0.0 || p.isUnderSiege {
                incoming += p.enemyTroops
                worstStagingIdx = pi
                worstStagingTroops = p.enemyTroops
                adjEnemyCount += 1
                minFeint = 0.0
                for a in ctx.enemyArmies where a.provinceIdx == pi {
                    sourceEnemy = a.nationIdx
                    break
                }
            }

            for edge in s..<e {
                let nb = Int(soa.adjList[edge])
                guard nb >= 0 && nb < pCount else { continue }
                let nbProv = ctx.provinces[nb]
                guard enemySet.contains(nbProv.controllerIdx) || nbProv.enemyTroops > 0.0 else { continue }
                adjEnemyCount += 1
                let est = cells[nb]?.estimatedEnemyTroops ?? nbProv.enemyTroops
                if est > 0.0 {
                    incoming += est * 0.82
                    if est > worstStagingTroops {
                        worstStagingTroops = est
                        worstStagingIdx = nb
                        sourceEnemy = enemySet.contains(nbProv.controllerIdx) ? nbProv.controllerIdx : sourceEnemy
                    }
                    if let c = cells[nb] {
                        maxBuildup = max(maxBuildup, c.buildupRatio)
                        minFeint = min(minFeint, c.feintSuspicion)
                    }
                }
            }

            // 同时考虑沿海港口面临的敌跨海登陆威胁
            var isAmphib = false
            if p.isPort && incoming < 500.0 {
                for (enIdx, dos) in dossiers where dos.amphibiousStagingIndex >= 0.45 {
                    let estLand = dos.estimatedTotalTroops * 0.25 * dos.amphibiousStagingIndex
                    if estLand >= 1_200.0 {
                        incoming += estLand
                        sourceEnemy = enIdx
                        worstStagingIdx = pi
                        isAmphib = true
                        minFeint = min(minFeint, 0.25)
                        break
                    }
                }
            }

            guard incoming >= 450.0, worstStagingIdx >= 0 else { continue }
            let qualityMult = dossiers[sourceEnemy]?.bayesianQualityFactor ?? 1.0
            let effectiveIncoming = incoming * qualityMult
            let myDefPower = (p.friendlyTroops + p.alliedTroops * 0.75 + p.garrisonTroops * 0.95)
                * (1.0 + max(0.0, p.defenseLevel - 1.0) * 0.14)
                * p.terrain.defenseMultiplier
            let deficit = max(0.0, effectiveIncoming * 1.15 - myDefPower)

            var urgency = min(65.0, (effectiveIncoming / max(800.0, myDefPower)) * 34.0)
            if p.isUnderSiege { urgency += 35.0 + (1.0 - p.siegeResistanceRatio) * 28.0 }
            if p.isCapital { urgency += 28.0 }
            if p.isPort { urgency += 10.0 }
            if p.isConsolidating { urgency += 14.0 }
            if maxBuildup >= 1.40 { urgency += 15.0 }
            if adjEnemyCount >= 3 { urgency += 12.0 } // 三面受敌突出部风险
            let likelyFeint = (minFeint >= 0.52 && !p.isUnderSiege && !p.isCapital)
            if likelyFeint { urgency *= (1.0 - 0.42 * reconQuality) }

            warnings.append(StrikeWarning(
                threatenedProvinceIdx: pi,
                threatenedProvinceId: p.id,
                stagingEnemyProvinceIdx: worstStagingIdx,
                sourceEnemyNationIdx: sourceEnemy,
                urgencyScore: MilitaryV2.clamp(urgency, 1.0, 120.0),
                incomingTroopEstimate: effectiveIncoming,
                defenseDeficit: deficit,
                isAmphibiousThreat: isAmphib,
                likelyFeint: likelyFeint
            ))
        }

        warnings.sort { a, b in
            if abs(a.urgencyScore - b.urgencyScore) > 1e-4 { return a.urgencyScore > b.urgencyScore }
            return a.threatenedProvinceIdx < b.threatenedProvinceIdx
        }
        return warnings
    }

    // MARK: - 4. 贝叶斯实战战力学习与持久化记忆

    /// 根据本国与指定敌国的实战损益动态更新贝叶斯质量因子（让 AI 吃一堑长一智：遇到精锐硬骨头自动提高兵力集中门槛）。
    public static func recordBattleOutcome(
        _ r: JS,
        observerNationId: String,
        enemyNationId: String,
        myLossFraction: Double,
        enemyLossFraction: Double
    ) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return }
        if r.regimes.intelV2.isNull { r.regimes.intelV2 = .object() }
        if r.regimes.intelV2[observerNationId].isNull { r.regimes.intelV2[observerNationId] = .object() }
        let rec = r.regimes.intelV2[observerNationId]
        if rec.bayes.isNull { rec.bayes = .object() }

        let oldQ = MilitaryV2.clamp(rec.bayes[enemyNationId].optionalNumber ?? 1.0, 0.72, 1.38)
        let exchangeObs = (max(0.02, myLossFraction) / max(0.02, enemyLossFraction))
        let obsFactor = MilitaryV2.clamp(pow(exchangeObs, 0.35), 0.75, 1.35)
        let updated = MilitaryV2.clamp(oldQ * 0.80 + obsFactor * 0.20, 0.72, 1.38)
        rec.bayes[enemyNationId] = JS(updated)
    }

    private static func computeDistanceFromFriendly(
        ctx: MilitaryV2.NationBattleContext,
        soa: WorldSoA,
        maxHops: Int
    ) -> [Int] {
        let pCount = ctx.provinces.count
        var dist = [Int](repeating: maxHops + 1, count: pCount)
        var queue = [Int]()
        queue.reserveCapacity(min(pCount, 128))
        let allySet = Set(ctx.alliedNationIndices)

        for pi in 0..<pCount {
            let c = ctx.provinces[pi].controllerIdx
            if c == ctx.nationIdx || allySet.contains(c) || ctx.provinces[pi].friendlyTroops > 0.0 {
                dist[pi] = 0
                queue.append(pi)
            }
        }
        var head = 0
        while head < queue.count {
            let cur = queue[head]
            head += 1
            let nextD = dist[cur] + 1
            guard nextD <= maxHops else { continue }
            let s = Int(soa.adjOffsets[cur]), e = Int(soa.adjOffsets[cur + 1])
            for edge in s..<e {
                let nb = Int(soa.adjList[edge])
                if nb >= 0 && nb < pCount && dist[nb] > nextD {
                    dist[nb] = nextD
                    queue.append(nb)
                }
            }
        }
        return dist
    }

    private static func loadProvinceBaseline(_ r: JS, nationId: String) -> [String: Double] {
        guard !r.regimes.isNull, !r.regimes.intelV2.isNull else { return [:] }
        let b = r.regimes.intelV2[nationId].baseline
        guard !b.isNull else { return [:] }
        var out = [String: Double]()
        for k in b.objectKeys {
            if let v = b[k].optionalNumber, v.isFinite {
                out[k] = v
            }
        }
        return out
    }

    private static func saveProvinceBaseline(_ r: JS, nationId: String, baseline: [String: Double], day: Int) {
        if r.regimes.intelV2.isNull { r.regimes.intelV2 = .object() }
        if r.regimes.intelV2[nationId].isNull { r.regimes.intelV2[nationId] = .object() }
        let obj = JS.object()
        for k in baseline.keys.sorted(by: Collate.less) {
            if let v = baseline[k] { obj[k] = JS(v.rounded()) }
        }
        r.regimes.intelV2[nationId].baseline = obj
        r.regimes.intelV2[nationId].updatedDay = JS(day)
    }

    private static func loadBayesianMemory(_ r: JS, nationId: String) -> [String: Double] {
        guard !r.regimes.isNull, !r.regimes.intelV2.isNull else { return [:] }
        let b = r.regimes.intelV2[nationId].bayes
        guard !b.isNull else { return [:] }
        var out = [String: Double]()
        for k in b.objectKeys {
            if let v = b[k].optionalNumber, v.isFinite {
                out[k] = v
            }
        }
        return out
    }
}
