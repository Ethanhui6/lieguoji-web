import Foundation

/// v39.1.9 国家与将领「军事才能 + 学说性格 + 国力耦合 + 非作弊难度/好战度」AI 档案系统（仅 App 模式生效，100% 确定性）：
/// 1. 绝不靠给 AI 凭空加属性作弊，而是通过算法参数（效用噪点、兵力误判幅度、反应周期、止损撤退阈值、三军协同纪律）真实刻画智商差距；
/// 2. 五大军事学说性格（陆权闪击 / 海权霸主 / 空权至上 / 固守防御 / 游击骚扰）内嵌双向权衡代价（Trade-offs），杜绝无脑平推滚雪球；
/// 3. 国力 × 才能耦合：弱小高才国善避实击虚与防御游击，大国庸才虽鲁莽添油仍可凭体量施压；
/// 4. 预留盟友/附庸战略指令接口（`AlliedDirective`）与三军兵种结构防畸形膨胀预算曲线。
public enum AIProfile {

    public enum MilitaryTrait: String, Codable, CaseIterable, Sendable {
        case blitzkrieg = "blitzkrieg"
        case navalSupremacy = "naval_supremacy"
        case airSuperiority = "air_superiority"
        case defensive = "defensive"
        case guerrilla = "guerrilla"

        public var label: String {
            switch self {
            case .blitzkrieg:     return "陆权闪击"
            case .navalSupremacy: return "海权霸主"
            case .airSuperiority: return "空权至上"
            case .defensive:      return "固守防御"
            case .guerrilla:      return "游击骚扰"
            }
        }
    }

    public struct TraitVector: Equatable, Sendable {
        public let blitzkrieg: Double
        public let navalSupremacy: Double
        public let airSuperiority: Double
        public let defensive: Double
        public let guerrilla: Double

        public init(blitzkrieg: Double, navalSupremacy: Double, airSuperiority: Double, defensive: Double, guerrilla: Double) {
            let sum = max(1e-6, blitzkrieg + navalSupremacy + airSuperiority + defensive + guerrilla)
            self.blitzkrieg = max(0, blitzkrieg) / sum
            self.navalSupremacy = max(0, navalSupremacy) / sum
            self.airSuperiority = max(0, airSuperiority) / sum
            self.defensive = max(0, defensive) / sum
            self.guerrilla = max(0, guerrilla) / sum
        }

        public var dominant: MilitaryTrait {
            let pairs: [(MilitaryTrait, Double)] = [
                (.blitzkrieg, blitzkrieg),
                (.navalSupremacy, navalSupremacy),
                (.airSuperiority, airSuperiority),
                (.defensive, defensive),
                (.guerrilla, guerrilla)
            ]
            return pairs.max(by: { $0.1 < $1.1 })?.0 ?? .defensive
        }
    }

    public enum BranchKind: String, Sendable {
        case land
        case navy
        case air
    }

    /// 玩家可对盟友/附庸下达的战略引导（预留完整接口并接入 L1/L2 战略与战役层）。
    public enum AlliedDirective: Equatable, Sendable {
        case free
        case assistAttack(provinceId: String)
        case escortSeaZone(seaComponent: Int)
        case defendHomeland
    }

    public struct Profile: Equatable, Sendable {
        public let nationId: String
        /// 生效军事才能（5...100，已融合将领/君主/传统与非作弊 AI 难度偏移）。
        public let militaryTalent: Double
        /// 原始国将军事才能（未叠加全局难度偏移前）。
        public let rawTalent: Double
        /// 效用评分随机噪点幅度（高才 ±0.05，低才 ±0.35）。
        public let scoringNoise: Double
        /// 敌我战力评估精度（0.60...0.96；误差幅度 = 1 - accuracy）。
        public let threatEstimationAccuracy: Double
        /// 决策冷却倍率（高才 0.72× 反应敏锐，低才 1.65× 反应迟钝）。
        public let decisionIntervalMult: Double
        /// 主动撤退止损比例（高才 0.35 善保全有生力量，低才 0.10 死拼到底）。
        public let retreatThreshold: Double
        /// 三军协同纪律等级（0.15...0.98；>0.70 严等护航与制海权，<0.40 容易裸奔各打各的）。
        public let coordinationLevel: Double
        /// 归一化五大作战风格向量。
        public let traits: TraitVector
        /// 进攻/防御/制海/两栖/空击/游击效用权重。
        public let attackWeight: Double
        public let defenseWeight: Double
        public let seaControlWeight: Double
        public let amphibiousWeight: Double
        public let airStrikeWeight: Double
        public let raidWeight: Double
        /// 学说权衡代价：闪击战更高补给消耗、空权至上更快出击整备耗损。
        public let supplyBurnMult: Double
        public let airReadinessBurnMult: Double
        /// 主动发起进攻所需的敌我评估兵力比门槛（受国力×才能、防守学说与好战度共同影响）。
        public let attackOddsThreshold: Double
        /// 相对当前最强交战对手的综合国力比（和平时为 1.0）。
        public let relativePowerRatio: Double
        public let aiDifficultyScale: Double
        public let aiAggressionScale: Double

        /// 是否属于严格执行海陆空协同的高纪律军队。
        public var requiresStrictEscort: Bool {
            coordinationLevel >= AIConfig.current.talentCurve.coordinationWaitThreshold
        }

        /// 是否处于容易脱节裸奔的低协同档位。
        public var isLooseCoordination: Bool {
            coordinationLevel < AIConfig.current.talentCurve.coordinationLooseThreshold
        }
    }

    private struct CacheKey: Equatable {
        let day: Int
        let diffPct: Int
        let aggPct: Int
        // The political step may appoint a new marshal after the daily profile
        // has already been read. Loaded worlds have no pre-appointment cache.
        let offices: Double
    }

    private final class WeakWorldBox {
        weak var ref: JS?
        init(_ r: JS) { self.ref = r }
    }

    private static var dayCache: (world: WeakWorldBox, key: CacheKey, map: [String: Profile], powerByNation: [String: Double], coastalShareByNation: [String: Double])?

    public static func clearCache() {
        dayCache = nil
    }

    /// 单遍 O(P) 预聚合各国沿海港口占比（复用 WorldSoA 零 JS 州扫描），供当日 24+ 国 `traitVector` O(1) 复用。
    private static func computeCoastalShares(_ r: JS, soa: WorldSoA?) -> [String: Double] {
        guard let sea = Naval.sea, !sea.ports.isEmpty else { return [:] }
        var portProvs = Set<String>()
        portProvs.reserveCapacity(sea.ports.count)
        for pt in sea.ports { portProvs.insert(pt.provinceId) }
        if let soa {
            let nCount = soa.nationCount
            let pCount = soa.provinceCount
            var ownedProvs = [Int](repeating: 0, count: nCount)
            var ownedPorts = [Int](repeating: 0, count: nCount)
            let pCtrl = soa.provController
            let pIds = soa.provIds
            for pi in 0..<pCount {
                let ci = Int(pCtrl[pi])
                guard ci >= 0 && ci < nCount else { continue }
                ownedProvs[ci] += 1
                if portProvs.contains(pIds[pi]) { ownedPorts[ci] += 1 }
            }
            var shares = [String: Double](minimumCapacity: nCount)
            for ni in 0..<nCount where ownedProvs[ni] > 0 {
                shares[soa.nationIds[ni]] = Double(ownedPorts[ni]) / Double(ownedProvs[ni])
            }
            return shares
        }
        var ownedProvs = [String: Int]()
        var ownedPorts = [String: Int]()
        for p in r.world.provinces.asArray {
            guard let ctrl = p.controller.optionalString, !ctrl.isEmpty else { continue }
            ownedProvs[ctrl, default: 0] += 1
            if portProvs.contains(p.id.asString) { ownedPorts[ctrl, default: 0] += 1 }
        }
        var shares = [String: Double](minimumCapacity: ownedProvs.count)
        for (nid, total) in ownedProvs where total > 0 {
            shares[nid] = Double(ownedPorts[nid] ?? 0) / Double(total)
        }
        return shares
    }

    /// 轻量查询国家止损撤退阈值（供高频日结模块零开销读取）。
    public static func retreatThresholdQuick(_ r: JS, nationId: String) -> Double {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return 0.35 }
        return evaluate(r, nationId: nationId).retreatThreshold
    }

    /// 评估并返回指定国家当日生效的完整 `AIProfile`（单日每世界缓存，O(1) 命中）。
    public static func evaluate(_ r: JS, nationId: String, soa: WorldSoA? = nil) -> Profile {
        let day = r.world.day.asInt
        let diffScale = Regimes.rule(r, "aiDifficulty")
        let aggScale = Regimes.rule(r, "aiAggression")
        let key = CacheKey(day: day, diffPct: Int((diffScale * 100.0).rounded()), aggPct: Int((aggScale * 100.0).rounded()),
                           offices: r.offices47.revision.optionalNumber ?? 0)

        if let hit = dayCache, hit.world.ref === r, hit.key == key {
            if let existing = hit.map[nationId] {
                return existing
            }
            let built = buildProfile(r, nationId: nationId, diffScale: diffScale, aggScale: aggScale, powerByNation: hit.powerByNation, coastalShare: hit.coastalShareByNation[nationId] ?? 0.0, soa: soa)
            dayCache?.map[nationId] = built
            return built
        }

        let powers = computeNationPowers(r)
        let coastalShares = computeCoastalShares(r, soa: soa)
        var map = [String: Profile]()
        let built = buildProfile(r, nationId: nationId, diffScale: diffScale, aggScale: aggScale, powerByNation: powers, coastalShare: coastalShares[nationId] ?? 0.0, soa: soa)
        map[nationId] = built
        dayCache = (WeakWorldBox(r), key, map, powers, coastalShares)
        return built
    }

    /// 根据国家将领/君主/军事传统/学说/海陆格局/全局非作弊难度生成连续、平滑且带双向权衡的 `Profile`。
    private static func buildProfile(
        _ r: JS,
        nationId: String,
        diffScale: Double,
        aggScale: Double,
        powerByNation: [String: Double],
        coastalShare: Double,
        soa: WorldSoA?
    ) -> Profile {
        let cfg = AIConfig.current
        let tc = cfg.talentCurve
        let iq = Regimes.tacticalIQ(r, nation: nationId)
        let navTech = Double(WorldDepth.techLevel(r, nation: nationId, branch: .naval))
        let landTech = Double(WorldDepth.techLevel(r, nation: nationId, branch: .military))
        let tradition = min(100.0, max(15.0, 28.0 + (navTech + landTech) * 5.5))

        // 基础军事才能（0..100）：统帅 55% + 君主 30% + 军事传统 15%，再叠加明君/昏君政体修正
        let rulerDelta = Double(iq.tier) * 6.0
        let rawTalent = min(tc.maxTalent, max(tc.minTalent,
            Double(iq.commanderMilitary) * 0.55 + Double(iq.rulerMilitary) * 0.30 + tradition * 0.15 + rulerDelta
        ))

        // 全局 AI 难度（50%..200%）：仅影响军事才能（决策质量与协同纪律），绝不给 AI 偷偷加攻击/血量/造价作弊！
        let diffDelta = max(-cfg.difficultyAndAggression.maxDifficultyTalentShift,
                            min(cfg.difficultyAndAggression.maxDifficultyTalentShift,
                                (diffScale - 1.0) * 100.0 * cfg.difficultyAndAggression.difficultyTalentDeltaScale))
        let talent = min(tc.maxTalent, max(tc.minTalent, rawTalent + diffDelta))
        let tNorm = max(0.0, min(1.0, (talent - tc.minTalent) / max(1.0, tc.maxTalent - tc.minTalent)))

        // 连续平滑曲线（避免阶跃跳变）
        let noise = tc.noiseAtLowTalent + (tc.noiseAtHighTalent - tc.noiseAtLowTalent) * tNorm
        let threatErr = tc.threatErrAtLowTalent + (tc.threatErrAtHighTalent - tc.threatErrAtLowTalent) * tNorm
        let threatAcc = max(0.45, min(0.98, 1.0 - threatErr))
        let intervalMult = tc.intervalMultAtLowTalent + (tc.intervalMultAtHighTalent - tc.intervalMultAtLowTalent) * tNorm
        let baseRetreat = tc.retreatThresholdAtLowTalent + (tc.retreatThresholdAtHighTalent - tc.retreatThresholdAtLowTalent) * tNorm

        // 学说 → 五大作战风格向量，兼顾岛屿/沿海地理特征与时代空军门控
        let docId = MilitaryDoctrines.doctrineId(r, nationId: nationId)
        let era = HistoricalEra.current(r)
        let airEnabled = AirForceKernel.isAirWarfareEnabled(era: era)
        let traits = traitVector(for: docId, r: r, nationId: nationId, airEnabled: airEnabled, coastalShareOverride: coastalShare)

        // 计算相对交战对手的国力比（国力 × 才能耦合）：和平国命中 WorldSoA 直接 O(1) 跳过全关系表扫描
        let myPow = max(1.0, powerByNation[nationId] ?? 1.0)
        var maxEnemyPow = 0.0
        if let soa, let myIdx = soa.nationIndex[nationId] {
            if soa.hasAnyWar[myIdx] != 0 {
                for i in 0..<soa.nationCount where i != myIdx && soa.isAtWar(myIdx, i) {
                    let ep = powerByNation[soa.nationIds[i]] ?? 0
                    if ep > maxEnemyPow { maxEnemyPow = ep }
                }
            }
        } else {
            for rel in r.world.statecraft.relations.asArray where rel.status.asString == "war" {
                let a = rel.a.asString, b = rel.b.asString
                if a == nationId { maxEnemyPow = max(maxEnemyPow, powerByNation[b] ?? 0) }
                else if b == nationId { maxEnemyPow = max(maxEnemyPow, powerByNation[a] ?? 0) }
            }
        }
        let relPower = maxEnemyPow > 0 ? max(0.15, min(4.0, myPow / maxEnemyPow)) : 1.0

        // 结合学说权衡代价（Trade-offs）合成最终效用权重与约束
        let tr = cfg.traitTradeOffs
        let attackW = 1.0
            + traits.blitzkrieg * (tr.blitzkrieg.attackWeight - 1.0)
            + traits.navalSupremacy * (tr.navalSupremacy.landFocusPenalty - 1.0)
            + (aggScale - 1.0) * 0.25
        let defenseW = 1.0
            + traits.defensive * (tr.defensive.defenseWeight - 1.0)
            + traits.blitzkrieg * (tr.blitzkrieg.defenseWeight - 1.0)
            + (relPower < 0.75 ? (0.75 - relPower) * (0.45 + 0.55 * tNorm) : 0.0)
        let seaW = 1.0 + traits.navalSupremacy * (tr.navalSupremacy.seaControlWeight - 1.0)
        let amphW = 1.0 + traits.navalSupremacy * (tr.navalSupremacy.amphibiousWeight - 1.0)
        let airW = airEnabled ? (1.0 + traits.airSuperiority * (tr.airSuperiority.airStrikeWeight - 1.0)) : 0.0
        let raidW = 1.0 + traits.guerrilla * (tr.guerrilla.raidWeight - 1.0)
            + (relPower < 0.80 && tNorm >= 0.55 ? 0.35 * tNorm : 0.0)

        let supplyBurn = 1.0 + traits.blitzkrieg * (tr.blitzkrieg.supplyBurnMult - 1.0)
        let airBurn = airEnabled ? (1.0 + traits.airSuperiority * (tr.airSuperiority.readinessBurnMult - 1.0)) : 1.0
        let retreatFloor = min(0.48, max(0.08,
            baseRetreat
            + traits.blitzkrieg * tr.blitzkrieg.retreatFloorShift
            + traits.defensive * 0.03
        ))
        let coord = min(0.98, max(0.15,
            0.22 + 0.72 * tNorm + traits.navalSupremacy * tr.navalSupremacy.escortDisciplineBonus
        ))

        // 国力 × 才能 × 学说 × 好战度共同决定主动进攻所需兵力比门槛：
        // - 小国高才（relPower < 0.7, tNorm > 0.7）提高正面强攻门槛（避实击虚），转而侧击/防守；
        // - 大国庸才（relPower > 1.5, tNorm < 0.4）仍凭兵力优势倾向进攻但容错差；
        // - 固守防御提高主动出击门槛（代价：扩张缓慢）；好战度高则降低门槛。
        var oddsThreshold = 1.15
        oddsThreshold *= (1.0 + traits.defensive * (tr.defensive.attackThresholdMult - 1.0))
        oddsThreshold *= max(0.65, 1.0 - (aggScale - 1.0) * cfg.difficultyAndAggression.aggressionThresholdScale)
        if relPower < 0.80 {
            oddsThreshold += (0.80 - relPower) * (0.35 + 0.65 * tNorm)
        } else if relPower > 1.40 {
            oddsThreshold = max(0.85, oddsThreshold - min(0.28, (relPower - 1.40) * 0.16))
        }
        // 高才国严格要求先集结优势再进攻，低才国容易添油零散进攻
        oddsThreshold += (tNorm - 0.5) * 0.18
        oddsThreshold = min(2.20, max(0.75, oddsThreshold))

        return Profile(
            nationId: nationId,
            militaryTalent: talent,
            rawTalent: rawTalent,
            scoringNoise: noise,
            threatEstimationAccuracy: threatAcc,
            decisionIntervalMult: intervalMult,
            retreatThreshold: retreatFloor,
            coordinationLevel: coord,
            traits: traits,
            attackWeight: max(0.55, attackW),
            defenseWeight: max(0.55, defenseW),
            seaControlWeight: max(0.60, seaW),
            amphibiousWeight: max(0.55, amphW),
            airStrikeWeight: airW,
            raidWeight: max(0.60, raidW),
            supplyBurnMult: supplyBurn,
            airReadinessBurnMult: airBurn,
            attackOddsThreshold: oddsThreshold,
            relativePowerRatio: relPower,
            aiDifficultyScale: diffScale,
            aiAggressionScale: aggScale
        )
    }

    /// 14 大军事学说 + 海陆地理形态 → 归一化五维作战风格向量。
    public static func traitVector(for docId: MilitaryDoctrines.DoctrineId, r: JS, nationId: String, airEnabled: Bool, coastalShareOverride: Double? = nil) -> TraitVector {
        var b = 0.20, n = 0.20, a = airEnabled ? 0.15 : 0.0, d = 0.25, g = 0.20
        switch docId {
        case .blitzkrieg:           b = 0.56; n = 0.08; a = 0.16; d = 0.08; g = 0.12
        case .deepBattle:           b = 0.48; n = 0.10; a = 0.14; d = 0.18; g = 0.10
        case .cataphractShock:      b = 0.54; n = 0.08; a = 0.00; d = 0.18; g = 0.20
        case .steppeNomadHorde:     b = 0.40; n = 0.05; a = 0.00; d = 0.10; g = 0.45
        case .carrierTaskForce:     b = 0.10; n = 0.54; a = 0.24; d = 0.08; g = 0.04
        case .islandHopping:        b = 0.18; n = 0.52; a = 0.16; d = 0.08; g = 0.06
        case .wolfpack:             b = 0.08; n = 0.48; a = 0.10; d = 0.10; g = 0.24
        case .airLandBattle:        b = 0.30; n = 0.12; a = 0.42; d = 0.10; g = 0.06
        case .superiorFirepower:    b = 0.24; n = 0.14; a = 0.32; d = 0.22; g = 0.08
        case .grandBattleplan:      b = 0.14; n = 0.14; a = 0.12; d = 0.52; g = 0.08
        case .siegeArtillery:       b = 0.24; n = 0.12; a = 0.06; d = 0.48; g = 0.10
        case .protractedGuerrilla:  b = 0.06; n = 0.08; a = 0.06; d = 0.32; g = 0.48
        case .peoplesWar:           b = 0.08; n = 0.08; a = 0.06; d = 0.36; g = 0.42
        case .classicalManeuver:    b = 0.30; n = 0.20; a = 0.05; d = 0.25; g = 0.20
        }
        if !airEnabled { a = 0.0 }
        // 地理适应微调：多港口岛国/滨海国自动提高海权倾向（复用当日 O(P) 预聚合表，消除 O(N×P) 重复扫描）
        if let coastalShare = coastalShareOverride {
            if coastalShare >= 0.40 {
                n += min(0.28, coastalShare * 0.32)
            }
        } else if let sea = Naval.sea, !sea.ports.isEmpty {
            var ownedProvs = 0, ownedPorts = 0
            var portProvs = Set<String>()
            for pt in sea.ports { portProvs.insert(pt.provinceId) }
            for p in r.world.provinces.asArray where p.controller.optionalString == nationId {
                ownedProvs += 1
                if portProvs.contains(p.id.asString) { ownedPorts += 1 }
            }
            if ownedProvs > 0 {
                let coastalShare = Double(ownedPorts) / Double(ownedProvs)
                if coastalShare >= 0.40 {
                    n += min(0.28, coastalShare * 0.32)
                }
            }
        }
        return TraitVector(blitzkrieg: b, navalSupremacy: n, airSuperiority: a, defensive: d, guerrilla: g)
    }

    private static func computeNationPowers(_ r: JS) -> [String: Double] {
        var pow = [String: Double]()
        for a in r.world.armies.asArray where a.troops.asNumber > 0 && a.status.asString != "destroyed" {
            let nid = a.nationId.asString
            pow[nid, default: 0] += a.troops.asNumber / 1000.0
        }
        for fl in Naval.fleets(r) where fl.status.asString != "lost" && fl.ships.asNumber > 0 {
            let nid = fl.nationId.asString
            pow[nid, default: 0] += fl.ships.asNumber * 2.2
        }
        if !r.regimes.isNull && !r.regimes.airBases.isNull {
            for pid in r.regimes.airBases.objectKeys {
                let b = r.regimes.airBases[pid]
                if let nid = b.nationId.optionalString {
                    pow[nid, default: 0] += (b.aircraft.optionalNumber ?? 0) * 0.18
                }
            }
        }
        return pow
    }

    // MARK: - 确定性噪点与战力误判（100% 可重放）

    /// 返回确定性分布在 `[-amplitude, +amplitude]` 范围内的伪随机值（同种子同日恒一致）。
    public static func deterministicUnitNoise(seedKey: String, day: Int, amplitude: Double) -> Double {
        guard amplitude > 1e-6 else { return 0.0 }
        var h: UInt64 = 14695981039346656037
        for b in seedKey.utf8 { h ^= UInt64(b); h &*= 1099511628211 }
        h ^= UInt64(bitPattern: Int64(day)) &* 0x9E3779B97F4A7C15
        h ^= (h >> 33); h &*= 0xff51afd7ed558ccd; h ^= (h >> 33)
        let u = Double(h & 0xFFFF_FFFF) / Double(UInt32.max) // 0...1
        return (u * 2.0 - 1.0) * amplitude
    }

    /// 按国家军事才能施加效用评估噪点（高才 ±5%，低才 ±35%）。
    public static func noisyUtility(baseScore: Double, profile: Profile, seedKey: String, day: Int) -> Double {
        let delta = deterministicUnitNoise(seedKey: seedKey, day: day, amplitude: profile.scoringNoise)
        return baseScore * (1.0 + delta)
    }

    /// 按国家侦察/参谋评估准确度估算敌方战力（低才国易低估敌军盲目添油，高才国估算精准）。
    public static func estimatedEnemyPower(truePower: Double, profile: Profile, seedKey: String, day: Int) -> Double {
        let errAmp = max(0.0, 1.0 - profile.threatEstimationAccuracy)
        let delta = deterministicUnitNoise(seedKey: seedKey + "|est", day: day / 2, amplitude: errAmp)
        return max(0.0, truePower * (1.0 + delta))
    }

    // MARK: - 三军造价结构均衡乘子（防无脑爆单一兵种）

    /// 计算国家当前陆/海/空三军资产占比；当某兵种显著高于理想结构占比时返回指数递减乘子（抑制无脑爆碎船或纯空军洗地）。
    public static func branchBuildMultiplier(_ r: JS, nationId: String, branch: BranchKind) -> Double {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return 1.0 }
        let cfg = AIConfig.current.branchBalance
        let airEnabled = AirForceKernel.isAirWarfareEnabled(era: HistoricalEra.current(r))
        var landVal = 0.0, navyVal = 0.0, airVal = 0.0
        for a in r.world.armies.asArray where a.nationId.optionalString == nationId && a.troops.asNumber > 0 && a.status.asString != "destroyed" {
            landVal += a.troops.asNumber / 1000.0
        }
        for fl in Naval.fleets(r) where fl.nationId.optionalString == nationId && fl.status.asString != "lost" {
            navyVal += fl.ships.asNumber * 2.5
        }
        if airEnabled && !r.regimes.airBases.isNull {
            for pid in r.regimes.airBases.objectKeys {
                let b = r.regimes.airBases[pid]
                if b.nationId.optionalString == nationId {
                    airVal += (b.aircraft.optionalNumber ?? 0) * 0.22
                }
            }
        }
        let total = max(1.0, landVal + navyVal + airVal)
        let prof = evaluate(r, nationId: nationId)
        let ideal: Double
        let currentShare: Double
        switch branch {
        case .land:
            let base = airEnabled ? cfg.idealLandShareAirEra : cfg.idealLandSharePreAir
            ideal = max(0.32, min(0.80, base + (prof.traits.blitzkrieg - prof.traits.navalSupremacy) * 0.16))
            currentShare = landVal / total
        case .navy:
            let base = airEnabled ? cfg.idealNavyShareAirEra : cfg.idealNavySharePreAir
            ideal = max(0.12, min(0.55, base + (prof.traits.navalSupremacy - 0.20) * 0.25))
            currentShare = navyVal / total
        case .air:
            guard airEnabled else { return 0.0 }
            ideal = max(0.08, min(0.38, cfg.idealAirShareAirEra + (prof.traits.airSuperiority - 0.15) * 0.22))
            currentShare = airVal / total
        }
        if currentShare <= ideal {
            return min(1.35, 1.0 + (ideal - currentShare) * 0.65)
        }
        let excess = currentShare - ideal
        return max(0.20, pow(max(0.05, 1.0 - excess), cfg.overBuildPenaltyExp))
    }

    // MARK: - 盟友/附庸战略引导接口

    public static func setAlliedDirective(_ r: JS, nationId: String, directive: AlliedDirective) {
        guard !r.regimes.isNull else { return }
        if r.regimes.alliedDirectives.isNull { r.regimes.alliedDirectives = .object() }
        switch directive {
        case .free:
            r.regimes.alliedDirectives.delete(nationId)
        case .assistAttack(let pid):
            let o = JS.object(); o.kind = JS("assistAttack"); o.provinceId = JS(pid); o.day = r.world.day.clone()
            r.regimes.alliedDirectives[nationId] = o
        case .escortSeaZone(let comp):
            let o = JS.object(); o.kind = JS("escortSeaZone"); o.seaComp = JS(comp); o.day = r.world.day.clone()
            r.regimes.alliedDirectives[nationId] = o
        case .defendHomeland:
            let o = JS.object(); o.kind = JS("defendHomeland"); o.day = r.world.day.clone()
            r.regimes.alliedDirectives[nationId] = o
        }
    }

    public static func alliedDirective(_ r: JS, nationId: String) -> AlliedDirective {
        guard !r.regimes.isNull, !r.regimes.alliedDirectives.isNull else { return .free }
        let o = r.regimes.alliedDirectives[nationId]
        guard !o.isNull, let kind = o.kind.optionalString else { return .free }
        switch kind {
        case "assistAttack":
            if let pid = o.provinceId.optionalString, !pid.isEmpty { return .assistAttack(provinceId: pid) }
            return .free
        case "escortSeaZone":
            if let comp = o.seaComp.safeOptionalInt, comp >= 0 { return .escortSeaZone(seaComponent: comp) }
            return .free
        case "defendHomeland":
            return .defendHomeland
        default:
            return .free
        }
    }
}
