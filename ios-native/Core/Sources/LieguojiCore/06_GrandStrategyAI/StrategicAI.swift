import Foundation

/// v39.1.9 第一层：国家战略层 AI（Strategic AI，分帧错峰运行，仅 App 模式生效，100% 确定性）。
/// 职责：
/// - 评估全局敌我战力比、战争态势、国库粮储、海权控制度、`AIProfile` 与玩家盟友/附庸指令；
/// - 划定国家战略姿态：`全面进攻` / `重点突破` / `战略防御` / `休养生息`；
/// - 挑选核心战略目标州/敌港/无港敌岛（如岛屿 39），写入 `r.regimes.strategicPlans[nationId]` 供 L2 战区战役层读取。
public enum StrategicAI {

    public enum Posture: String, Codable, CaseIterable, Sendable {
        case allOutOffensive = "all_out_offensive"
        case focusedBreakthrough = "focused_breakthrough"
        case strategicDefense = "strategic_defense"
        case recuperate = "recuperate"

        public var label: String {
            switch self {
            case .allOutOffensive:     return "全面进攻"
            case .focusedBreakthrough: return "重点突破"
            case .strategicDefense:    return "战略防御"
            case .recuperate:          return "休养生息"
            }
        }
    }

    public struct StrategicPlan: Equatable, Sendable {
        public let nationId: String
        public let posture: Posture
        public let primaryTargets: [String]
        public let prioritySeaComponents: [Int]
        public let updatedDay: Int

        public init(nationId: String, posture: Posture, primaryTargets: [String], prioritySeaComponents: [Int], updatedDay: Int) {
            self.nationId = nationId
            self.posture = posture
            self.primaryTargets = primaryTargets
            self.prioritySeaComponents = prioritySeaComponents
            self.updatedDay = updatedDay
        }
    }

    /// 每日分帧调度国家战略层：通过确定性取模 `nationIdx % sliceMod == day % sliceMod` 错峰更新（每日最多 `strategicMaxPerDay` 国），
    /// 若某国刚进入战争且尚无战略方案或被看门狗标记需重算，则优先立即刷新。
    public static func dailyTick(_ r: JS, soa: WorldSoA, forceNation: String? = nil) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return }
        if r.regimes.strategicPlans.isNull { r.regimes.strategicPlans = .object() }

        let day = r.world.day.asInt
        let sliceCfg = AIConfig.current.timeSlicing
        let mod = max(1, sliceCfg.strategicSliceMod)
        let cap = max(1, sliceCfg.strategicMaxPerDay)

        if let forced = forceNation, let ni = soa.nationIndex[forced] {
            let plan = evaluateNation(r, nationId: forced, nationIdx: ni, soa: soa, day: day)
            writePlan(r, plan: plan)
            return
        }

        // 先筛选需要立刻刷新的新战/看门狗重置国，再执行分帧错峰轮询
        var budget = cap
        var processed = Set<Int>()
        for ni in 0..<soa.nationCount {
            guard budget > 0, soa.nationProvCount[ni] > 0 else { continue }
            let nid = soa.nationIds[ni]
            let prev = r.regimes.strategicPlans[nid]
            let prevDay = prev.updatedDay.safeOptionalInt ?? -999
            let needsImmediate = (soa.hasAnyWar[ni] != 0 && prev.isNull)
                || (!prev.isNull && prev.forceReplan.isTruthy)
            if needsImmediate {
                let plan = evaluateNation(r, nationId: nid, nationIdx: ni, soa: soa, day: day)
                writePlan(r, plan: plan)
                processed.insert(ni)
                budget -= 1
            } else if prevDay < day && (ni % mod == day % mod) {
                let plan = evaluateNation(r, nationId: nid, nationIdx: ni, soa: soa, day: day)
                writePlan(r, plan: plan)
                processed.insert(ni)
                budget -= 1
            }
        }
    }

    /// 评估单个国家的战略姿态与核心战略目标（纯确定性，便于单元测试直接校验）。
    public static func evaluateNation(
        _ r: JS,
        nationId: String,
        nationIdx: Int,
        soa: WorldSoA,
        day: Int
    ) -> StrategicPlan {
        let prof = AIProfile.evaluate(r, nationId: nationId, soa: soa)
        let atWar = nationIdx >= 0 && nationIdx < soa.nationCount && soa.hasAnyWar[nationIdx] != 0
        let directive = AIProfile.alliedDirective(r, nationId: nationId)

        guard atWar else {
            return StrategicPlan(
                nationId: nationId,
                posture: .recuperate,
                primaryTargets: [],
                prioritySeaComponents: [],
                updatedDay: day
            )
        }

        // 统计本土受侵比例与粮草健康度
        var ownedCount = 0
        var besiegedOwned = 0
        var siegeProvSet = Set<String>()
        for sg in r.occupation.sieges.asArray {
            siegeProvSet.insert(sg.fieldString("provinceId"))
        }
        var myLandCenters = [(x: Double, y: Double)]()
        for pi in 0..<soa.provinceCount {
            if Int(soa.provController[pi]) == nationIdx {
                ownedCount += 1
                if siegeProvSet.contains(soa.provIds[pi]) { besiegedOwned += 1 }
                if myLandCenters.count < 16 {
                    myLandCenters.append((soa.provCenterX[pi], soa.provCenterY[pi]))
                }
            }
        }
        let homelandThreat = ownedCount > 0 ? (Double(besiegedOwned) / Double(ownedCount)) : 0.0
        let gold = r.finance.nations[nationId].gold.optionalNumber ?? 500.0
        let bankrupt = gold < -50.0

        // 决定战略姿态：融合国力×才能耦合、学说性格、好战度与盟友指令
        let posture: Posture
        if directive == .defendHomeland {
            posture = .strategicDefense
        } else if bankrupt && prof.relativePowerRatio < 1.15 {
            posture = .recuperate
        } else if homelandThreat >= 0.30 || (prof.relativePowerRatio < 0.72 && prof.militaryTalent >= 55.0) {
            posture = .strategicDefense
        } else if prof.traits.dominant == .defensive && prof.relativePowerRatio < 1.35 {
            posture = .strategicDefense
        } else if prof.relativePowerRatio >= max(1.15, prof.attackOddsThreshold)
            && (prof.traits.blitzkrieg >= 0.25 || prof.aiAggressionScale >= 1.15 || prof.relativePowerRatio >= 1.55) {
            posture = .allOutOffensive
        } else {
            posture = .focusedBreakthrough
        }

        // 筛选核心战略目标（包含陆邻、敌港与无港沿海敌岛！）
        let capitalSet: Set<String> = {
            var s = Set<String>()
            for c in r.world.cities.asArray where c.isCapital.isTruthy {
                s.insert(c.provinceId.asString)
            }
            return s
        }()
        var enemyTroopsByProv = [String: Double]()
        for a in r.world.armies.asArray where a.troops.asNumber > 0 && a.status.asString != "destroyed" {
            let aidNat = a.nationId.asString
            if let ani = soa.nationIndex[aidNat], soa.isAtWar(nationIdx, ani) {
                enemyTroopsByProv[a.provinceId.asString, default: 0] += a.troops.asNumber
            }
        }

        let sea = Naval.sea
        let bridge = Armies.bridge
        var mySeaComps = Set<Int>()
        if let sea {
            for pt in sea.ports {
                if let pi = soa.provIndex[pt.provinceId], Int(soa.provController[pi]) == nationIdx {
                    let comp = sea.component(pt.node)
                    if comp >= 0 { mySeaComps.insert(comp) }
                }
            }
        }

        let refX: Double = myLandCenters.isEmpty ? 0.0 : (myLandCenters.reduce(0.0) { $0 + $1.x } / Double(myLandCenters.count))
        let refY: Double = myLandCenters.isEmpty ? 0.0 : (myLandCenters.reduce(0.0) { $0 + $1.y } / Double(myLandCenters.count))
        // 保留上期仍在交战的核心战略目标粘性（+25%），并按 15 日战役周期采样噪声，杜绝每隔几天目标大跳变。
        let prevTargets = Set(currentPlan(r, nationId: nationId)?.primaryTargets ?? [])
        let noiseDay = (day / 15) * 15

        var scored = [(pid: String, score: Double, seaComp: Int?)]()
        for pi in 0..<soa.provinceCount {
            let ci = Int(soa.provController[pi])
            guard ci >= 0 && ci < soa.nationCount && soa.isAtWar(nationIdx, ci) else { continue }
            let pid = soa.provIds[pi]
            let isPort = soa.provIsPort[pi] != 0
            let isCap = capitalSet.contains(pid)

            // 判断是否陆路接壤或同海域可达（含无港沿海敌岛！）
            var touchesMe = false
            let start = Int(soa.adjOffsets[pi]), end = Int(soa.adjOffsets[pi + 1])
            for e in start..<end {
                let nb = Int(soa.adjList[e])
                let nci = Int(soa.provController[nb])
                if nci == nationIdx || (nci >= 0 && soa.hasAccess(nationIdx, nci)) {
                    touchesMe = true
                    break
                }
            }
            var reachableSeaComp: Int? = nil
            if let sea, let bridge, !mySeaComps.isEmpty {
                for comp in mySeaComps.sorted() {
                    if PortSlotSystem.isProvinceCoastal(provinceIndex: pi, seaComponent: comp, bridge: bridge, sea: sea) {
                        reachableSeaComp = comp
                        break
                    }
                }
            }
            guard touchesMe || reachableSeaComp != nil else { continue }

            let trueEnemy = enemyTroopsByProv[pid] ?? 0.0
            let estEnemy = AIProfile.estimatedEnemyPower(truePower: trueEnemy, profile: prof, seedKey: "\(nationId)|str|\(pid)", day: noiseDay)
            let dist = jsHypot(soa.provCenterX[pi] - refX, soa.provCenterY[pi] - refY)

            var sc = 65.0
            if touchesMe { sc += 22.0 }
            if isPort { sc += 28.0 * prof.seaControlWeight }
            if reachableSeaComp != nil && !touchesMe { sc += 20.0 * prof.amphibiousWeight }
            if isCap { sc += 42.0 * prof.attackWeight }
            // 薄弱点加权（游击学说与高才国更善于专挑弱点与空虚侧翼突破！）
            if estEnemy < 500 {
                sc += 28.0 * prof.raidWeight
            } else {
                sc -= min(40.0, (estEnemy / 1800.0) * 14.0 * (prof.traits.guerrilla > 0.30 ? 1.35 : 1.0))
            }
            sc -= min(35.0, dist * 0.08)

            // 响应玩家盟友/附庸协同进攻指令
            if case .assistAttack(let dirPid) = directive, dirPid == pid {
                sc += 180.0
            }
            if prevTargets.contains(pid) {
                sc *= 1.25
            }

            let noisySc = AIProfile.noisyUtility(baseScore: max(5.0, sc), profile: prof, seedKey: "\(nationId)|sp|\(pid)", day: noiseDay)
            scored.append((pid, noisySc, reachableSeaComp))
        }

        scored.sort { a, b in
            if abs(a.score - b.score) > 1e-4 { return a.score > b.score }
            return Collate.less(a.pid, b.pid)
        }
        let maxTargets = posture == .allOutOffensive ? 4 : (posture == .focusedBreakthrough ? 3 : 2)
        let topTargets = Array(scored.prefix(maxTargets))
        var prioComps = [Int]()
        if case .escortSeaZone(let dirComp) = directive {
            prioComps.append(dirComp)
        }
        for t in topTargets {
            if let c = t.seaComp, !prioComps.contains(c) { prioComps.append(c) }
        }
        return StrategicPlan(
            nationId: nationId,
            posture: posture,
            primaryTargets: topTargets.map(\.pid),
            prioritySeaComponents: prioComps,
            updatedDay: day
        )
    }

    /// 读取指定国家当前生效的战略方案。
    public static func currentPlan(_ r: JS, nationId: String) -> StrategicPlan? {
        guard !r.regimes.isNull, !r.regimes.strategicPlans.isNull else { return nil }
        let o = r.regimes.strategicPlans[nationId]
        guard !o.isNull, let rawP = o.posture.optionalString, let posture = Posture(rawValue: rawP) else { return nil }
        let targets = o.primaryTargets.isArray ? o.primaryTargets.asArray.compactMap(\.optionalString) : []
        let comps = o.prioritySeaComponents.isArray ? o.prioritySeaComponents.asArray.compactMap(\.safeOptionalInt) : []
        let day = o.updatedDay.safeOptionalInt ?? 0
        return StrategicPlan(nationId: nationId, posture: posture, primaryTargets: targets, prioritySeaComponents: comps, updatedDay: day)
    }

    private static func writePlan(_ r: JS, plan: StrategicPlan) {
        let o = JS.object()
        o.posture = JS(plan.posture.rawValue)
        o.primaryTargets = .array(plan.primaryTargets.map(JS.init))
        o.prioritySeaComponents = .array(plan.prioritySeaComponents.map(JS.init))
        o.updatedDay = JS(plan.updatedDay)
        o.forceReplan = JS(false)
        r.regimes.strategicPlans[plan.nationId] = o
    }
}
