import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 23：大江抢渡、雪岭雄关与荒漠绿洲专项地形战引擎（River, Mountain Pass & Desert Warfare AI）。
///
/// 核心职责：
/// 让 AI 在大河天堑、阿尔卑斯/秦岭式高山山口、撒哈拉/戈壁荒漠与泥泞沼泽面前展现真正专业的地形作战智慧：
/// 1. **大江抢渡与桥头堡二梯队机制（River Bridgehead Doctrine）**：
///    - 识别必须跨大江强攻的敌州，避免全军一股脑撞在渡口承受 −22% 强渡折损；
///    - 优先挑选具备高军科/步阵/重炮的 1–2 支先头部队强立桥头堡，其余快速主力在河岸对侧待命，一旦桥头堡立足稳固（己方控制或敌军溃散）立即渡河扩张！
/// 2. **高山山口封锁与谷地绕侧（Alpine Mountain Pass Control）**：
///    - 山地隘口天然防守 +28%~+45%，AI 在防御时优先把 1 支铁壁方阵钉死在山口（以一当三），腾出其余兵力机动反击；
///    - 进攻高山山口时，自动搜索 2 跳内是否存在低海拔平畴绕行通道，绕到山口敌军背后断粮逼降！
/// 3. **荒漠/寒原绿洲跳点推进（Oasis-Hopping Logistics）**：
///    - 在荒漠/苔原/冰川地貌作战时，只把高存粮/港口/河流绿洲州作为中间补给跳板，严禁大兵团停留在枯竭荒地活活晒死冻死！
public enum RiverMountainPassWarfareAI {

    // MARK: - 1. 地形专项作战模型

    public enum TerrainOperationKind: String, Codable, CaseIterable, Sendable {
        case riverBridgeheadAssault = "river_bridgehead"     // 大江强渡建立桥头堡
        case riverLineDefense = "river_line_defense"         // 据江死守半渡而击
        case alpinePassLockdown = "alpine_pass_lockdown"     // 山地雄关一夫当关
        case alpineValleyFlank = "alpine_valley_flank"       // 绕道谷地包抄山关背后
        case desertOasisHop = "desert_oasis_hop"             // 荒漠/冻土绿洲跳点推进
        case marshAmbushHold = "marsh_ambush_hold"           // 沼泽密林设伏阻滞

        public var label: String {
            switch self {
            case .riverBridgeheadAssault: return "强渡建桥头堡"
            case .riverLineDefense:       return "据江阻渡"
            case .alpinePassLockdown:     return "雄关死守"
            case .alpineValleyFlank:      return "绕谷包抄山关"
            case .desertOasisHop:         return "绿洲跳点补给"
            case .marshAmbushHold:        return "林泽设伏"
            }
        }
    }

    public struct TerrainOperationPlan: Equatable, Sendable {
        public let kind: TerrainOperationKind
        public let anchorProvinceIdx: Int
        public let secondaryProvinceIdx: Int?
        public let assignedArmyIds: [String]
        public let tacticalAdvantageScore: Double
        public let summary: String
    }

    public struct TerrainWarfareReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let operations: [TerrainOperationPlan]
        public let riverCrossingsActive: Int
        public let alpineLocksActive: Int
        public let desertSafeHubs: [Int]
        public let directives: [MilitaryV2.TacticalDirective]
    }

    // MARK: - 2. 专项地形战解算主入口

    public static func plan(
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> TerrainWarfareReport {
        var ops = [TerrainOperationPlan]()
        var directives = [MilitaryV2.TacticalDirective]()
        var usedArmies = Set<String>()
        var riverOps = 0
        var alpineLocks = 0
        var desertHubs = [Int]()

        let enemySet = Set(ctx.enemyNationIndices)

        // 1. 【雄关死守 & 据江阻渡】扫描己方高威胁山地隘口、大河渡口与沼泽，用少量方阵实现「一夫当关」
        let friendlyBarriers = topology.theaters.flatMap(\.friendlyFrontProvinces)
            .filter { pi in
                let p = ctx.provinces[pi]
                return p.controllerIdx == ctx.nationIdx
                    && (p.terrain.isMountain || p.terrain.hasMajorRiver || p.terrain.biomeId == 12)
                    && fields.threat[pi] >= 24.0
            }.sorted { a, b in
                let sa = fields.threat[a] + (ctx.provinces[a].terrain.isMountain ? 18.0 : 12.0)
                let sb = fields.threat[b] + (ctx.provinces[b].terrain.isMountain ? 18.0 : 12.0)
                return abs(sa - sb) > 1e-4 ? sa > sb : a < b
            }

        for bpi in friendlyBarriers.prefix(3) {
            let bp = ctx.provinces[bpi]
            // 若该险隘尚无野战守军或兵力偏弱，派 1 支步阵/守备稳稳锁死（避免多支大军挤死在山地浪费兵力）
            guard bp.friendlyTroops < 1_800.0 else { continue }
            if let holder = findNearbyTerrainSpecialist(
                near: bpi,
                preferred: [.lineInfantry, .militiaGarrison, .heavyShock],
                excluding: usedArmies,
                ctx: ctx
            ) {
                usedArmies.insert(holder.id)
                let kind: TerrainOperationKind = bp.terrain.isMountain ? .alpinePassLockdown
                    : (bp.terrain.hasMajorRiver ? .riverLineDefense : .marshAmbushHold)
                if kind == .alpinePassLockdown { alpineLocks += 1 }
                else if kind == .riverLineDefense { riverOps += 1 }

                let msg = "\(kind.label)：以 1 支铁壁步阵扼守\(bp.name)天险，一夫当关节省主力"
                ops.append(TerrainOperationPlan(
                    kind: kind, anchorProvinceIdx: bpi, secondaryProvinceIdx: nil,
                    assignedArmyIds: [holder.id], tacticalAdvantageScore: 76.0, summary: msg
                ))
                if holder.provinceIdx != bpi {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: holder.id, targetProvinceIdx: bpi, role: .pinningFixer,
                        priority: 77.0, isRetreat: false, formationHint: "phalanx", fieldOrderHint: "entrench",
                        sourceModule: "RiverMountainPassWarfareAI", rationale: msg
                    ))
                }
            }
        }

        // 2. 【绕谷包抄山关】识别敌方高防山地隘口，寻找 2 跳内通向其侧后的低地谷口，派机动兵团绕行抄底！
        let enemyMountainPasses = topology.theaters.flatMap(\.enemyFrontProvinces)
            .filter { pi in
                let p = ctx.provinces[pi]
                return enemySet.contains(p.controllerIdx) && p.terrain.isMountain && (p.enemyTroops >= 1_200.0 || p.defenseLevel >= 3.0)
            }.sorted { fields.opportunity[$0] > fields.opportunity[$1] }

        for mpi in enemyMountainPasses.prefix(2) {
            if let valleyFlank = findLowlandBypassAroundPass(passIdx: mpi, enemySet: enemySet, ctx: ctx, soa: soa) {
                let vp = ctx.provinces[valleyFlank]
                if let flanker = findNearbyTerrainSpecialist(
                    near: valleyFlank,
                    preferred: [.fastMobile, .heavyShock],
                    excluding: usedArmies,
                    ctx: ctx
                ) {
                    usedArmies.insert(flanker.id)
                    let msg = "绕谷包抄：避开\(ctx.provinces[mpi].name)雪岭雄关正面强攻，经低地\(vp.name)穿插山关背后！"
                    ops.append(TerrainOperationPlan(
                        kind: .alpineValleyFlank, anchorProvinceIdx: valleyFlank, secondaryProvinceIdx: mpi,
                        assignedArmyIds: [flanker.id], tacticalAdvantageScore: 81.0, summary: msg
                    ))
                    if flanker.provinceIdx != valleyFlank {
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: flanker.id, targetProvinceIdx: valleyFlank, role: .flankingPincer,
                            priority: 79.0, isRetreat: false, formationHint: "wedge", fieldOrderHint: "forcedMarch",
                            sourceModule: "RiverMountainPassWarfareAI", rationale: msg
                        ))
                    }
                }
            }
        }

        // 3. 【大江桥头堡两段强渡】若必须强渡敌方大河州，先用步炮主力夺立桥头堡，快速二梯队在河岸待命不盲目挤渡！
        let enemyRiverFronts = topology.theaters.flatMap(\.enemyFrontProvinces)
            .filter { pi in
                let p = ctx.provinces[pi]
                return enemySet.contains(p.controllerIdx) && p.terrain.hasMajorRiver && fields.opportunity[pi] >= 35.0
            }.sorted { fields.opportunity[$0] > fields.opportunity[$1] }

        for rpi in enemyRiverFronts.prefix(2) {
            let rp = ctx.provinces[rpi]
            guard let launchBank = findBestRiverLaunchBank(for: rpi, ctx: ctx, fields: fields, soa: soa) else { continue }
            let estDef = (intel.cellsByProvince[rpi]?.estimatedEnemyTroops ?? rp.enemyTroops) + rp.garrisonTroops
            // 需集中 ≥ 1.38× 兵力（抵消渡河折损）才强渡建立桥头堡
            if let vanguard = findNearbyTerrainSpecialist(near: launchBank, preferred: [.fireSupport, .heavyShock, .lineInfantry], excluding: usedArmies, ctx: ctx),
               vanguard.troops >= max(1_400.0, estDef * 0.72) {
                usedArmies.insert(vanguard.id)
                riverOps += 1
                let msg = "强渡建桥头堡：以步炮精锐强渡\(rp.name)大江夺取渡口滩头，掩护后续快速兵团过江"
                ops.append(TerrainOperationPlan(
                    kind: .riverBridgeheadAssault, anchorProvinceIdx: rpi, secondaryProvinceIdx: launchBank,
                    assignedArmyIds: [vanguard.id], tacticalAdvantageScore: 78.0, summary: msg
                ))
                if vanguard.provinceIdx != rpi && (ctx.provinces[launchBank].friendlyTroops >= estDef * 1.25 || vanguard.troops >= estDef * 1.32) {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: vanguard.id, targetProvinceIdx: rpi, role: .mainSpearhead,
                        priority: 78.0, isRetreat: false, formationHint: "crane", fieldOrderHint: "normal",
                        sourceModule: "RiverMountainPassWarfareAI", rationale: msg
                    ))
                }
            }
        }

        // 4. 【荒漠/寒原绿洲跳点保障】识别荒漠/苔原/冰川战区中的高粮/港口/河流绿洲枢纽，引导干渴部队跳点补给
        for p in ctx.provinces where p.controllerIdx == ctx.nationIdx {
            let harsh = (p.terrain.biomeId == 1 || p.terrain.biomeId == 2 || p.terrain.biomeId == 10 || p.terrain.biomeId == 11)
            if harsh && (p.grain >= 2_500.0 || p.isPort || p.terrain.hasMajorRiver || p.isCapital) {
                desertHubs.append(p.index)
            }
        }
        if !desertHubs.isEmpty {
            for a in ctx.myArmies where !a.isManual && !a.isEmbarked && !a.isFighting && !usedArmies.contains(a.id) && a.provinceIdx >= 0 {
                let cp = ctx.provinces[a.provinceIdx]
                let inHarsh = (cp.terrain.biomeId == 1 || cp.terrain.biomeId == 2 || cp.terrain.biomeId == 10 || cp.terrain.biomeId == 11)
                if inHarsh && a.supplies < 58.0 && !desertHubs.contains(a.provinceIdx) {
                    if let nearestOasis = desertHubs.min(by: {
                        jsHypot(a.x - ctx.provinces[$0].x, a.y - ctx.provinces[$0].y) < jsHypot(a.x - ctx.provinces[$1].x, a.y - ctx.provinces[$1].y)
                    }), jsHypot(a.x - ctx.provinces[nearestOasis].x, a.y - ctx.provinces[nearestOasis].y) <= 190.0 {
                        usedArmies.insert(a.id)
                        let oName = ctx.provinces[nearestOasis].name
                        let msg = "绿洲跳点补给：荒漠/冻土行军粮水吃紧，转入绿洲枢纽\(oName)整补再进"
                        ops.append(TerrainOperationPlan(
                            kind: .desertOasisHop, anchorProvinceIdx: nearestOasis, secondaryProvinceIdx: a.provinceIdx,
                            assignedArmyIds: [a.id], tacticalAdvantageScore: 74.0, summary: msg
                        ))
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: a.id, targetProvinceIdx: nearestOasis, role: .recoveryRotation,
                            priority: 76.0, isRetreat: false, formationHint: "skirmish", fieldOrderHint: "entrench",
                            sourceModule: "RiverMountainPassWarfareAI", rationale: msg
                        ))
                    }
                }
            }
        }

        return TerrainWarfareReport(
            nationId: ctx.nationId,
            day: ctx.day,
            operations: ops,
            riverCrossingsActive: riverOps,
            alpineLocksActive: alpineLocks,
            desertSafeHubs: desertHubs.sorted(),
            directives: directives
        )
    }

    // MARK: - 3. 地形绕道与专家部队筛选辅助函数

    private static func findNearbyTerrainSpecialist(
        near targetIdx: Int,
        preferred: [MilitaryV2.UnitTacticalClass],
        excluding used: Set<String>,
        ctx: MilitaryV2.NationBattleContext
    ) -> MilitaryV2.ArmySnap? {
        let tp = ctx.provinces[targetIdx]
        return ctx.myArmies.filter { a in
            !a.isManual && !a.isEmbarked && !a.isFighting && !used.contains(a.id)
                && a.provinceIdx >= 0 && a.healthRatio >= 0.48
                && jsHypot(a.x - tp.x, a.y - tp.y) <= 210.0
        }.max { a, b in
            let ra = preferred.firstIndex(of: a.tacticalClass).map { 28.0 - Double($0) * 7.0 } ?? 0.0
            let rb = preferred.firstIndex(of: b.tacticalClass).map { 28.0 - Double($0) * 7.0 } ?? 0.0
            let sa = ra + a.readiness * 24.0 - jsHypot(a.x - tp.x, a.y - tp.y) * 0.20
            let sb = rb + b.readiness * 24.0 - jsHypot(b.x - tp.x, b.y - tp.y) * 0.20
            return abs(sa - sb) > 1e-4 ? sa < sb : Collate.less(b.id, a.id)
        }
    }

    private static func findLowlandBypassAroundPass(
        passIdx: Int,
        enemySet: Set<Int>,
        ctx: MilitaryV2.NationBattleContext,
        soa: WorldSoA
    ) -> Int? {
        let s = Int(soa.adjOffsets[passIdx]), e = Int(soa.adjOffsets[passIdx + 1])
        var best = -1
        var bestScore = -1e9
        for edge in s..<e {
            let nb = Int(soa.adjList[edge])
            guard nb >= 0 && nb < ctx.provinces.count else { continue }
            let p = ctx.provinces[nb]
            guard enemySet.contains(p.controllerIdx) && !p.terrain.isMountain && p.defenseLevel < 3.5 else { continue }
            // 必须与我方直接接壤才可作为现成谷口绕道
            let s2 = Int(soa.adjOffsets[nb]), e2 = Int(soa.adjOffsets[nb + 1])
            var touchesMe = false
            for edge2 in s2..<e2 {
                let nb2 = Int(soa.adjList[edge2])
                if nb2 >= 0 && nb2 < ctx.provinces.count && ctx.provinces[nb2].controllerIdx == ctx.nationIdx {
                    touchesMe = true
                    break
                }
            }
            guard touchesMe else { continue }
            let sc = p.terrain.mobileSpeedFactor * 40.0 - p.enemyTroops * 0.015 - p.defenseLevel * 10.0
            if sc > bestScore + 1e-4 || (abs(sc - bestScore) <= 1e-4 && (best == -1 || nb < best)) {
                bestScore = sc
                best = nb
            }
        }
        return best >= 0 ? best : nil
    }

    private static func findBestRiverLaunchBank(
        for targetRiverIdx: Int,
        ctx: MilitaryV2.NationBattleContext,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> Int? {
        let s = Int(soa.adjOffsets[targetRiverIdx]), e = Int(soa.adjOffsets[targetRiverIdx + 1])
        var best = -1
        var bestScore = -1e9
        for edge in s..<e {
            let nb = Int(soa.adjList[edge])
            guard nb >= 0 && nb < ctx.provinces.count && ctx.provinces[nb].controllerIdx == ctx.nationIdx else { continue }
            let sc = fields.supplySecurity[nb] + ctx.provinces[nb].friendlyTroops * 0.01
            if sc > bestScore + 1e-4 {
                bestScore = sc
                best = nb
            }
        }
        return best >= 0 ? best : nil
    }
}
