import Foundation

/// v39.1.9 陆海空三军智能 AI 外部可调配置表（由 `Resources/ContentPacks/ai_config_v1.json` 载入，附编译内置回退与范围安全钳制）。
/// 支持无需重改业务代码直接热调冷却时间、迟滞阈值、港口双环槽位、碎团合编阈值、军事才能映射曲线、学说权衡代价与分帧配额。
public struct AIConfig: Codable, Equatable, Sendable {
    public struct AntiJitter: Codable, Equatable, Sendable {
        public var fleetDecisionCooldownTicks: Double
        public var fleetMinStateDurationTicks: Double
        public var armyDecisionCooldownTicks: Double
        public var armyMinStateDurationTicks: Double
        public var hysteresisSwitchRatio: Double

        public init(
            fleetDecisionCooldownTicks: Double = 160,
            fleetMinStateDurationTicks: Double = 480,
            armyDecisionCooldownTicks: Double = 180,
            armyMinStateDurationTicks: Double = 480,
            hysteresisSwitchRatio: Double = 1.25
        ) {
            self.fleetDecisionCooldownTicks = fleetDecisionCooldownTicks
            self.fleetMinStateDurationTicks = fleetMinStateDurationTicks
            self.armyDecisionCooldownTicks = armyDecisionCooldownTicks
            self.armyMinStateDurationTicks = armyMinStateDurationTicks
            self.hysteresisSwitchRatio = hysteresisSwitchRatio
        }
    }

    public struct PortSlots: Codable, Equatable, Sendable {
        public var innerRingSlots: Int
        public var outerRingSlots: Int
        public var innerRingRadius: Double
        public var outerRingRadius: Double
        public var berthArrivalTolerance: Double

        public init(
            innerRingSlots: Int = 6,
            outerRingSlots: Int = 10,
            innerRingRadius: Double = 14.0,
            outerRingRadius: Double = 26.0,
            berthArrivalTolerance: Double = 18.0
        ) {
            self.innerRingSlots = innerRingSlots
            self.outerRingSlots = outerRingSlots
            self.innerRingRadius = innerRingRadius
            self.outerRingRadius = outerRingRadius
            self.berthArrivalTolerance = berthArrivalTolerance
        }
    }

    public struct AutoMerge: Codable, Equatable, Sendable {
        public var minExpeditionaryArmyTroops: Double
        public var seaTinyTransportTroops: Double
        public var seaMergeProximity: Double
        public var fleetMergeSmallShipThreshold: Int
        public var fleetMergeMaxShips: Int
        public var fleetMergeProximity: Double
        public var mergeCadenceDays: Int

        public init(
            minExpeditionaryArmyTroops: Double = 1200,
            seaTinyTransportTroops: Double = 1000,
            seaMergeProximity: Double = 36.0,
            fleetMergeSmallShipThreshold: Int = 3,
            fleetMergeMaxShips: Int = 10,
            fleetMergeProximity: Double = 44.0,
            mergeCadenceDays: Int = 2
        ) {
            self.minExpeditionaryArmyTroops = minExpeditionaryArmyTroops
            self.seaTinyTransportTroops = seaTinyTransportTroops
            self.seaMergeProximity = seaMergeProximity
            self.fleetMergeSmallShipThreshold = fleetMergeSmallShipThreshold
            self.fleetMergeMaxShips = fleetMergeMaxShips
            self.fleetMergeProximity = fleetMergeProximity
            self.mergeCadenceDays = mergeCadenceDays
        }
    }

    public struct TalentCurve: Codable, Equatable, Sendable {
        public var minTalent: Double
        public var maxTalent: Double
        public var noiseAtLowTalent: Double
        public var noiseAtHighTalent: Double
        public var threatErrAtLowTalent: Double
        public var threatErrAtHighTalent: Double
        public var intervalMultAtLowTalent: Double
        public var intervalMultAtHighTalent: Double
        public var retreatThresholdAtLowTalent: Double
        public var retreatThresholdAtHighTalent: Double
        public var coordinationWaitThreshold: Double
        public var coordinationLooseThreshold: Double

        public init(
            minTalent: Double = 5.0,
            maxTalent: Double = 100.0,
            noiseAtLowTalent: Double = 0.35,
            noiseAtHighTalent: Double = 0.05,
            threatErrAtLowTalent: Double = 0.40,
            threatErrAtHighTalent: Double = 0.04,
            intervalMultAtLowTalent: Double = 1.65,
            intervalMultAtHighTalent: Double = 0.72,
            retreatThresholdAtLowTalent: Double = 0.10,
            retreatThresholdAtHighTalent: Double = 0.35,
            coordinationWaitThreshold: Double = 0.70,
            coordinationLooseThreshold: Double = 0.40
        ) {
            self.minTalent = minTalent
            self.maxTalent = maxTalent
            self.noiseAtLowTalent = noiseAtLowTalent
            self.noiseAtHighTalent = noiseAtHighTalent
            self.threatErrAtLowTalent = threatErrAtLowTalent
            self.threatErrAtHighTalent = threatErrAtHighTalent
            self.intervalMultAtLowTalent = intervalMultAtLowTalent
            self.intervalMultAtHighTalent = intervalMultAtHighTalent
            self.retreatThresholdAtLowTalent = retreatThresholdAtLowTalent
            self.retreatThresholdAtHighTalent = retreatThresholdAtHighTalent
            self.coordinationWaitThreshold = coordinationWaitThreshold
            self.coordinationLooseThreshold = coordinationLooseThreshold
        }
    }

    public struct BlitzkriegTradeOff: Codable, Equatable, Sendable {
        public var attackWeight: Double
        public var defenseWeight: Double
        public var supplyBurnMult: Double
        public var retreatFloorShift: Double

        public init(attackWeight: Double = 1.35, defenseWeight: Double = 0.78, supplyBurnMult: Double = 1.18, retreatFloorShift: Double = -0.06) {
            self.attackWeight = attackWeight
            self.defenseWeight = defenseWeight
            self.supplyBurnMult = supplyBurnMult
            self.retreatFloorShift = retreatFloorShift
        }
    }

    public struct NavalTradeOff: Codable, Equatable, Sendable {
        public var seaControlWeight: Double
        public var amphibiousWeight: Double
        public var escortDisciplineBonus: Double
        public var landFocusPenalty: Double

        public init(seaControlWeight: Double = 1.40, amphibiousWeight: Double = 1.35, escortDisciplineBonus: Double = 0.15, landFocusPenalty: Double = 0.90) {
            self.seaControlWeight = seaControlWeight
            self.amphibiousWeight = amphibiousWeight
            self.escortDisciplineBonus = escortDisciplineBonus
            self.landFocusPenalty = landFocusPenalty
        }
    }

    public struct AirTradeOff: Codable, Equatable, Sendable {
        public var airStrikeWeight: Double
        public var readinessBurnMult: Double
        public var casPriorityBonus: Double

        public init(airStrikeWeight: Double = 1.40, readinessBurnMult: Double = 1.18, casPriorityBonus: Double = 1.25) {
            self.airStrikeWeight = airStrikeWeight
            self.readinessBurnMult = readinessBurnMult
            self.casPriorityBonus = casPriorityBonus
        }
    }

    public struct DefensiveTradeOff: Codable, Equatable, Sendable {
        public var defenseWeight: Double
        public var attackThresholdMult: Double
        public var fortPreferenceBonus: Double

        public init(defenseWeight: Double = 1.40, attackThresholdMult: Double = 1.28, fortPreferenceBonus: Double = 1.30) {
            self.defenseWeight = defenseWeight
            self.attackThresholdMult = attackThresholdMult
            self.fortPreferenceBonus = fortPreferenceBonus
        }
    }

    public struct GuerrillaTradeOff: Codable, Equatable, Sendable {
        public var raidWeight: Double
        public var frontalAvoidMult: Double
        public var flankBonus: Double
        public var siegePatienceMult: Double

        public init(raidWeight: Double = 1.45, frontalAvoidMult: Double = 1.35, flankBonus: Double = 1.30, siegePatienceMult: Double = 0.85) {
            self.raidWeight = raidWeight
            self.frontalAvoidMult = frontalAvoidMult
            self.flankBonus = flankBonus
            self.siegePatienceMult = siegePatienceMult
        }
    }

    public struct TraitTradeOffs: Codable, Equatable, Sendable {
        public var blitzkrieg: BlitzkriegTradeOff
        public var navalSupremacy: NavalTradeOff
        public var airSuperiority: AirTradeOff
        public var defensive: DefensiveTradeOff
        public var guerrilla: GuerrillaTradeOff

        public init(
            blitzkrieg: BlitzkriegTradeOff = .init(),
            navalSupremacy: NavalTradeOff = .init(),
            airSuperiority: AirTradeOff = .init(),
            defensive: DefensiveTradeOff = .init(),
            guerrilla: GuerrillaTradeOff = .init()
        ) {
            self.blitzkrieg = blitzkrieg
            self.navalSupremacy = navalSupremacy
            self.airSuperiority = airSuperiority
            self.defensive = defensive
            self.guerrilla = guerrilla
        }
    }

    public struct DifficultyAndAggression: Codable, Equatable, Sendable {
        public var difficultyTalentDeltaScale: Double
        public var aggressionThresholdScale: Double
        public var maxDifficultyTalentShift: Double

        public init(difficultyTalentDeltaScale: Double = 0.40, aggressionThresholdScale: Double = 0.35, maxDifficultyTalentShift: Double = 30.0) {
            self.difficultyTalentDeltaScale = difficultyTalentDeltaScale
            self.aggressionThresholdScale = aggressionThresholdScale
            self.maxDifficultyTalentShift = maxDifficultyTalentShift
        }
    }

    public struct BranchBalance: Codable, Equatable, Sendable {
        public var idealLandShareAirEra: Double
        public var idealNavyShareAirEra: Double
        public var idealAirShareAirEra: Double
        public var idealLandSharePreAir: Double
        public var idealNavySharePreAir: Double
        public var overBuildPenaltyExp: Double

        public init(
            idealLandShareAirEra: Double = 0.55,
            idealNavyShareAirEra: Double = 0.28,
            idealAirShareAirEra: Double = 0.17,
            idealLandSharePreAir: Double = 0.68,
            idealNavySharePreAir: Double = 0.32,
            overBuildPenaltyExp: Double = 1.60
        ) {
            self.idealLandShareAirEra = idealLandShareAirEra
            self.idealNavyShareAirEra = idealNavyShareAirEra
            self.idealAirShareAirEra = idealAirShareAirEra
            self.idealLandSharePreAir = idealLandSharePreAir
            self.idealNavySharePreAir = idealNavySharePreAir
            self.overBuildPenaltyExp = overBuildPenaltyExp
        }
    }

    public struct Watchdog: Codable, Equatable, Sendable {
        public var unitCheckCadenceDays: Int
        public var unitStuckDaysThreshold: Int
        public var unitMaxPathFails: Int
        public var seaRetreatMaxDays: Int
        public var nationCheckCadenceDays: Int
        public var nationWarStallDays: Int

        public init(
            unitCheckCadenceDays: Int = 2,
            unitStuckDaysThreshold: Int = 8,
            unitMaxPathFails: Int = 3,
            seaRetreatMaxDays: Int = 10,
            nationCheckCadenceDays: Int = 10,
            nationWarStallDays: Int = 20
        ) {
            self.unitCheckCadenceDays = unitCheckCadenceDays
            self.unitStuckDaysThreshold = unitStuckDaysThreshold
            self.unitMaxPathFails = unitMaxPathFails
            self.seaRetreatMaxDays = seaRetreatMaxDays
            self.nationCheckCadenceDays = nationCheckCadenceDays
            self.nationWarStallDays = nationWarStallDays
        }
    }

    public struct TimeSlicing: Codable, Equatable, Sendable {
        public var strategicSliceMod: Int
        public var strategicMaxPerDay: Int
        public var operationalSliceMod: Int
        public var operationalMaxPerDay: Int

        public init(
            strategicSliceMod: Int = 8,
            strategicMaxPerDay: Int = 4,
            operationalSliceMod: Int = 4,
            operationalMaxPerDay: Int = 6
        ) {
            self.strategicSliceMod = strategicSliceMod
            self.strategicMaxPerDay = strategicMaxPerDay
            self.operationalSliceMod = operationalSliceMod
            self.operationalMaxPerDay = operationalMaxPerDay
        }
    }

    public var schemaVersion: Int
    public var antiJitter: AntiJitter
    public var portSlots: PortSlots
    public var autoMerge: AutoMerge
    public var talentCurve: TalentCurve
    public var traitTradeOffs: TraitTradeOffs
    public var difficultyAndAggression: DifficultyAndAggression
    public var branchBalance: BranchBalance
    public var watchdog: Watchdog
    public var timeSlicing: TimeSlicing

    public init(
        schemaVersion: Int = 1,
        antiJitter: AntiJitter = .init(),
        portSlots: PortSlots = .init(),
        autoMerge: AutoMerge = .init(),
        talentCurve: TalentCurve = .init(),
        traitTradeOffs: TraitTradeOffs = .init(),
        difficultyAndAggression: DifficultyAndAggression = .init(),
        branchBalance: BranchBalance = .init(),
        watchdog: Watchdog = .init(),
        timeSlicing: TimeSlicing = .init()
    ) {
        self.schemaVersion = schemaVersion
        self.antiJitter = antiJitter
        self.portSlots = portSlots
        self.autoMerge = autoMerge
        self.talentCurve = talentCurve
        self.traitTradeOffs = traitTradeOffs
        self.difficultyAndAggression = difficultyAndAggression
        self.branchBalance = branchBalance
        self.watchdog = watchdog
        self.timeSlicing = timeSlicing
    }

    /// 钳制所有可调数值到物理安全范围，杜绝外部 JSON 误配导致除零、负冷却或极端发散。
    public func sanitized() -> AIConfig {
        var c = self
        c.antiJitter.fleetDecisionCooldownTicks = min(720, max(40, c.antiJitter.fleetDecisionCooldownTicks))
        c.antiJitter.fleetMinStateDurationTicks = min(1440, max(120, c.antiJitter.fleetMinStateDurationTicks))
        c.antiJitter.armyDecisionCooldownTicks = min(720, max(40, c.antiJitter.armyDecisionCooldownTicks))
        c.antiJitter.armyMinStateDurationTicks = min(1440, max(120, c.antiJitter.armyMinStateDurationTicks))
        c.antiJitter.hysteresisSwitchRatio = min(2.0, max(1.05, c.antiJitter.hysteresisSwitchRatio))

        c.portSlots.innerRingSlots = min(12, max(3, c.portSlots.innerRingSlots))
        c.portSlots.outerRingSlots = min(20, max(4, c.portSlots.outerRingSlots))
        c.portSlots.innerRingRadius = min(40, max(4, c.portSlots.innerRingRadius))
        c.portSlots.outerRingRadius = min(70, max(c.portSlots.innerRingRadius + 4, c.portSlots.outerRingRadius))
        c.portSlots.berthArrivalTolerance = min(45, max(4, c.portSlots.berthArrivalTolerance))

        c.autoMerge.minExpeditionaryArmyTroops = min(5000, max(300, c.autoMerge.minExpeditionaryArmyTroops))
        c.autoMerge.seaTinyTransportTroops = min(3000, max(200, c.autoMerge.seaTinyTransportTroops))
        c.autoMerge.seaMergeProximity = min(90, max(10, c.autoMerge.seaMergeProximity))
        c.autoMerge.fleetMergeSmallShipThreshold = min(8, max(1, c.autoMerge.fleetMergeSmallShipThreshold))
        c.autoMerge.fleetMergeMaxShips = min(20, max(4, c.autoMerge.fleetMergeMaxShips))
        c.autoMerge.fleetMergeProximity = min(100, max(12, c.autoMerge.fleetMergeProximity))
        c.autoMerge.mergeCadenceDays = min(15, max(1, c.autoMerge.mergeCadenceDays))

        c.talentCurve.minTalent = min(30, max(1, c.talentCurve.minTalent))
        c.talentCurve.maxTalent = min(100, max(c.talentCurve.minTalent + 10, c.talentCurve.maxTalent))
        c.talentCurve.noiseAtLowTalent = min(0.55, max(0.05, c.talentCurve.noiseAtLowTalent))
        c.talentCurve.noiseAtHighTalent = min(c.talentCurve.noiseAtLowTalent, max(0.0, c.talentCurve.noiseAtHighTalent))
        c.talentCurve.threatErrAtLowTalent = min(0.60, max(0.05, c.talentCurve.threatErrAtLowTalent))
        c.talentCurve.threatErrAtHighTalent = min(c.talentCurve.threatErrAtLowTalent, max(0.0, c.talentCurve.threatErrAtHighTalent))
        c.talentCurve.intervalMultAtLowTalent = min(2.5, max(1.0, c.talentCurve.intervalMultAtLowTalent))
        c.talentCurve.intervalMultAtHighTalent = min(1.0, max(0.45, c.talentCurve.intervalMultAtHighTalent))
        c.talentCurve.retreatThresholdAtLowTalent = min(0.25, max(0.05, c.talentCurve.retreatThresholdAtLowTalent))
        c.talentCurve.retreatThresholdAtHighTalent = min(0.55, max(c.talentCurve.retreatThresholdAtLowTalent, c.talentCurve.retreatThresholdAtHighTalent))
        c.talentCurve.coordinationWaitThreshold = min(0.95, max(0.50, c.talentCurve.coordinationWaitThreshold))
        c.talentCurve.coordinationLooseThreshold = min(c.talentCurve.coordinationWaitThreshold - 0.1, max(0.15, c.talentCurve.coordinationLooseThreshold))

        c.watchdog.unitCheckCadenceDays = min(10, max(1, c.watchdog.unitCheckCadenceDays))
        c.watchdog.unitStuckDaysThreshold = min(30, max(3, c.watchdog.unitStuckDaysThreshold))
        c.watchdog.unitMaxPathFails = min(10, max(2, c.watchdog.unitMaxPathFails))
        c.watchdog.seaRetreatMaxDays = min(30, max(3, c.watchdog.seaRetreatMaxDays))
        c.watchdog.nationCheckCadenceDays = min(30, max(3, c.watchdog.nationCheckCadenceDays))
        c.watchdog.nationWarStallDays = min(60, max(8, c.watchdog.nationWarStallDays))

        c.timeSlicing.strategicSliceMod = min(16, max(1, c.timeSlicing.strategicSliceMod))
        c.timeSlicing.strategicMaxPerDay = min(24, max(1, c.timeSlicing.strategicMaxPerDay))
        c.timeSlicing.operationalSliceMod = min(12, max(1, c.timeSlicing.operationalSliceMod))
        c.timeSlicing.operationalMaxPerDay = min(24, max(1, c.timeSlicing.operationalMaxPerDay))
        return c
    }

    public static let defaultConfig = AIConfig().sanitized()

    private static let lock = NSLock()
    private static var cached: AIConfig?
    private static var overrideConfig: AIConfig?

    /// 当前生效的 AI 配置（优先外部热覆写 → `ai_config_v1.json` → 编译期默认值）。
    public static var current: AIConfig {
        lock.lock()
        defer { lock.unlock() }
        if let ov = overrideConfig { return ov }
        if let hit = cached { return hit }
        let loaded = loadFromBundle() ?? defaultConfig
        cached = loaded
        return loaded
    }

    /// 从任意 JSON 数据解析并验证 AI 配置（便于单元测试与运行时热调优）。
    public static func decode(from data: Data) throws -> AIConfig {
        let raw = try JSONDecoder().decode(AIConfig.self, from: data)
        return raw.sanitized()
    }

    /// 运行时热覆盖配置（传 `nil` 恢复文件/默认配置）。
    public static func setOverride(_ config: AIConfig?) {
        lock.lock()
        overrideConfig = config?.sanitized()
        lock.unlock()
    }

    /// 清空文件加载缓存，下次访问重新从 `ai_config_v1.json` 读取。
    public static func reload() {
        lock.lock()
        cached = nil
        lock.unlock()
    }

    private static func loadFromBundle() -> AIConfig? {
        guard let url = ContentPackRuntime.resolvePackURL(named: "ai_config_v1.json"),
              let data = try? Data(contentsOf: url),
              let parsed = try? decode(from: data) else {
            return nil
        }
        return parsed
    }
}
