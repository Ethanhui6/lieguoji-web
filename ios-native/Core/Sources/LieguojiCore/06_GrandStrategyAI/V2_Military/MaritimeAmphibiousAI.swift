import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 9：海军学说、封锁绞杀与四阶段跳岛两栖战役引擎（Maritime & Amphibious AI）。
///
/// 核心职责：
/// 1. **马汉式制海权学说决策（Naval Doctrine Selector）**：
///    - 按各连通海域敌我舰队吨位/船壳比自动切换「决战制海（Decisive Battle）」「存在舰队保船（Fleet-in-Being）」
///      「封锁绞杀敌港（Coastal Blockade）」「护航投送（Escort Projection）」四种海军战略，杜绝弱势舰队送光；
/// 2. **陆海围城火力联动（Shore Bombardment & Siege Blockade）**：
///    - 自动识别我方正在围攻或准备强攻的敌方海港/沿海重镇，主动下达高优先舰队封锁与舰炮岸轰请求（触发 1.35× 破城与 +35% 攻城火力）；
/// 3. **四阶段跳岛两栖战役管理器（4-Stage Island-Hopping Planner）**：
///    - 阶段 1 `reconSeaControl`：先派主力舰队清剿航道与夺取制海权；
///    - 阶段 2 `seizeOuterPort`：优先夺取防御最弱的外围敌岛或海港作为前进跳板（兼顾无港沿海敌岛）；
///    - 阶段 3 `expandBeachhead`：登陆成功后迅速调动第二梯队增援巩固桥头堡防反推；
///    - 阶段 4 `sustainSeaLane`：保持护航舰队巡弋生命线防海外远征军断供；
/// 4. **本土反登陆海防预警（Anti-Invasion Coastal Picket）**：
///    - 侦测敌方两栖集结信号后，优先调动海防舰队与岸防陆军守卫易遭抢滩的核心商港。
public enum MaritimeAmphibiousAI {

    // MARK: - 1. 海权与两栖强类型模型

    public enum NavalPosture: String, Codable, CaseIterable, Sendable {
        case decisiveBattle = "decisive_battle"     // 制海决战：优势舰队主动寻歼敌主力舰队
        case coastalBlockade = "coastal_blockade"   // 封锁绞杀：全面封锁敌港断粮并支援陆军岸轰
        case escortProjection = "escort_projection" // 护航投送：全力护送跨海两栖远征军登岸
        case fleetInBeing = "fleet_in_being"        // 存在舰队：劣势海军依托己港避战保船、伺机袭扰
        case antiInvasion = "anti_invasion"         // 抗登陆警戒：拦截敌方跨海运兵船队

        public var label: String {
            switch self {
            case .decisiveBattle:   return "决战制海"
            case .coastalBlockade:  return "封锁岸轰"
            case .escortProjection: return "护航登陆"
            case .fleetInBeing:     return "存在舰队"
            case .antiInvasion:     return "近海抗登陆"
            }
        }
    }

    public enum IslandHoppingStage: String, Codable, CaseIterable, Sendable {
        case reconSeaControl = "recon_sea_control"
        case seizeOuterPort = "seize_outer_port"
        case expandBeachhead = "expand_beachhead"
        case sustainSeaLane = "sustain_sea_lane"

        public var label: String {
            switch self {
            case .reconSeaControl: return "夺取制海"
            case .seizeOuterPort:  return "跳岛夺港"
            case .expandBeachhead: return "巩固滩头"
            case .sustainSeaLane:  return "护航补给"
            }
        }
    }

    public struct SeaZoneAssessment: Equatable, Sendable {
        public let seaComponent: Int
        public let myFleetPower: Double
        public let enemyFleetPower: Double
        public let controlRatio: Double
        public let posture: NavalPosture
        public let myUnblockedPorts: [Int]
        public let enemyBlockadeTargets: [Int]
        public let amphibiousCandidateTargets: [Int]
    }

    public struct IslandHoppingOperation: Equatable, Sendable {
        public let seaComponent: Int
        public let stage: IslandHoppingStage
        public let embarkProvinceIdx: Int
        public let targetProvinceIdx: Int
        public let requiresEscortCount: Int
        public let beachheadReady: Bool
        public let priorityScore: Double
    }

    public struct MaritimeReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let seaZones: [SeaZoneAssessment]
        public let islandOperations: [IslandHoppingOperation]
        public let shoreBombardmentTargets: [Int]
        public let coastalDefensePorts: [Int]
        public let directives: [MilitaryV2.TacticalDirective]
    }

    // MARK: - 2. 海空陆两栖统筹总入口

    public static func plan(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> MaritimeReport {
        guard let sea = Naval.sea, let bridge = Armies.bridge else {
            return MaritimeReport(
                nationId: ctx.nationId,
                day: ctx.day,
                seaZones: [],
                islandOperations: [],
                shoreBombardmentTargets: [],
                coastalDefensePorts: [],
                directives: []
            )
        }

        let enemySet = Set(ctx.enemyNationIndices)
        let allySet = Set(ctx.alliedNationIndices)

        // 1. 统计各连通海域的敌我舰队实时有效战力（船数 × 船壳完整度 × 军科修正）
        var myPowerByComp = [Int: Double]()
        var enemyPowerByComp = [Int: Double]()
        var myFleetCountByComp = [Int: Int]()

        for fl in Naval.fleets(r) where fl.status.asString != "lost" && fl.ships.asInt > 0 {
            let fid = fl.id.asString
            let rec = r.fleetPositions.records[fid]
            guard !rec.isNull else { continue }
            let loc = bridge.graph.location(bridge.travel(rec))
            let face = bridge.graph.faces.indices.contains(loc.cell) ? Int(bridge.graph.faces[loc.cell]) : -1
            let comp = sea.component(face)
            guard comp >= 0 else { continue }

            let fn = fl.nationId.asString
            let ships = max(1.0, fl.ships.asNumber)
            let hull = MilitaryV2.clamp((r.maritime.hulls[fid].optionalNumber ?? ships * 100.0) / (ships * 100.0), 0.15, 1.0)
            let pow = ships * hull
            if fn == ctx.nationId {
                myPowerByComp[comp, default: 0] += pow
                myFleetCountByComp[comp, default: 0] += 1
            } else if let fni = soa.nationIndex[fn] {
                if allySet.contains(fni) {
                    myPowerByComp[comp, default: 0] += pow * 0.70
                } else if enemySet.contains(fni) {
                    enemyPowerByComp[comp, default: 0] += pow
                }
            }
        }

        // 2. 按海域汇总己方安全出发港与敌方沿海/海港目标
        var myPortsByComp = [Int: [Int]]()
        var enemyPortsByComp = [Int: [Int]]()
        for pt in sea.ports {
            let comp = sea.component(pt.node)
            guard comp >= 0, let pi = soa.provIndex[pt.provinceId], pi >= 0 && pi < ctx.provinces.count else { continue }
            let p = ctx.provinces[pi]
            if p.controllerIdx == ctx.nationIdx || allySet.contains(p.controllerIdx) {
                if !p.isBlockaded { myPortsByComp[comp, default: []].append(pi) }
            } else if enemySet.contains(p.controllerIdx) {
                enemyPortsByComp[comp, default: []].append(pi)
            }
        }

        // 收集所有涉及的海域分量（排序确保确定性）
        let activeComps = Set(myPortsByComp.keys).union(myPowerByComp.keys).sorted()
        let geo = ArmyOrders.geography(r, bridge)
        var myLandFeatures = Set<Int>()
        for a in ctx.myArmies where a.provinceIdx >= 0 {
            if let f = geo.provinceFeature[a.provinceId] { myLandFeatures.insert(f) }
        }

        var seaZones = [SeaZoneAssessment]()
        var islandOps = [IslandHoppingOperation]()
        var shoreTargets = [Int]()
        var coastalDefPorts = [Int]()
        var directives = [MilitaryV2.TacticalDirective]()

        for comp in activeComps {
            let myPow = myPowerByComp[comp] ?? 0.0
            let enPow = enemyPowerByComp[comp] ?? 0.0
            let controlRatio = (myPow + enPow) > 0.1 ? (myPow / (myPow + enPow)) : (myPow > 0.0 ? 1.0 : 0.0)
            let myPorts = (myPortsByComp[comp] ?? []).sorted()
            let enemyPorts = (enemyPortsByComp[comp] ?? []).sorted()

            // 查找本海域正遭我方陆军围攻或紧邻我方的敌沿海州（优先请求舰炮岸轰与断粮封锁！）
            var blockadeRanked = [(pi: Int, score: Double)]()
            var amphibRanked = [(pi: Int, score: Double)]()

            for epi in enemyPorts {
                let ep = ctx.provinces[epi]
                var bScore = 30.0
                if ep.isUnderSiege || ep.friendlyTroops > 0.0 { bScore += 55.0 } // 陆军正在围城，海军立刻配合封锁岸轰！
                if ep.isCapital { bScore += 32.0 }
                if ep.garrisonTroops >= 1_200.0 { bScore += 18.0 }
                bScore += fields.opportunity[epi] * 0.35
                blockadeRanked.append((epi, bScore))
            }

            // 查找本海域跨陆块敌岛（包含无港沿海敌岛！）作为跳岛两栖候选
            for p in ctx.provinces where enemySet.contains(p.controllerIdx) {
                let feat = geo.provinceFeature[p.id] ?? -1
                let isSeparateLandmass = (feat >= 0 && !myLandFeatures.isEmpty && !myLandFeatures.contains(feat))
                guard isSeparateLandmass else { continue }
                guard PortSlotSystem.isProvinceCoastal(provinceIndex: p.index, seaComponent: comp, bridge: bridge, sea: sea) else { continue }

                var aScore = 40.0 + fields.opportunity[p.index] * 0.50
                if p.isPort { aScore += 28.0 } // 优先夺取外围海港作跳板！
                if p.isEmptyCity { aScore += 45.0 }
                if p.isCapital { aScore += 32.0 }
                let totalDef = p.enemyTroops + p.garrisonTroops * 0.85
                aScore -= min(55.0, totalDef / 150.0)
                aScore -= max(0.0, p.defenseLevel - 1.5) * 11.0
                if aScore > 15.0 { amphibRanked.append((p.index, aScore)) }
            }

            blockadeRanked.sort { a, b in abs(a.score - b.score) > 1e-4 ? a.score > b.score : a.pi < b.pi }
            amphibRanked.sort { a, b in abs(a.score - b.score) > 1e-4 ? a.score > b.score : a.pi < b.pi }

            // 决定该海域的海军战略姿态
            let posture: NavalPosture
            if intel.amphibiousAlertActive && controlRatio >= 0.35 && controlRatio <= 0.72 {
                posture = .antiInvasion
            } else if myPow > 0.0 && controlRatio < 0.36 && enPow >= 4.0 {
                posture = .fleetInBeing
            } else if !amphibRanked.isEmpty && controlRatio >= 0.52 && !myPorts.isEmpty {
                posture = .escortProjection
            } else if controlRatio >= 0.58 && enPow >= 3.0 {
                posture = .decisiveBattle
            } else if !blockadeRanked.isEmpty && controlRatio >= 0.48 {
                posture = .coastalBlockade
            } else {
                posture = myPow >= enPow ? .coastalBlockade : .fleetInBeing
            }

            let topBlockade = blockadeRanked.prefix(4).map(\.pi)
            let topAmphib = amphibRanked.prefix(3).map(\.pi)
            if posture == .coastalBlockade || posture == .escortProjection || posture == .decisiveBattle {
                shoreTargets.append(contentsOf: topBlockade.prefix(2))
            }

            seaZones.append(SeaZoneAssessment(
                seaComponent: comp,
                myFleetPower: myPow,
                enemyFleetPower: enPow,
                controlRatio: controlRatio,
                posture: posture,
                myUnblockedPorts: myPorts,
                enemyBlockadeTargets: topBlockade,
                amphibiousCandidateTargets: topAmphib
            ))

            // 若有跨海跳岛目标且有安全己港，规划四阶段跳岛行动并向 `Naval` 下发护航请求！
            if let bestTarget = topAmphib.first, let bestEmbark = pickClosestEmbarkPort(to: bestTarget, ports: myPorts, ctx: ctx) {
                let tp = ctx.provinces[bestTarget]
                let ep = ctx.provinces[bestEmbark]

                // 判断是否已在目标陆块建立滩头桥头堡（有友军或已占领该陆块任意州）
                let tgtFeat = geo.provinceFeature[tp.id] ?? -1
                let hasBeachhead = tgtFeat >= 0 && ctx.provinces.contains { p in
                    p.controllerIdx == ctx.nationIdx && geo.provinceFeature[p.id] == tgtFeat
                }

                let stage: IslandHoppingStage
                if controlRatio < (ctx.aiProfile.requiresStrictEscort ? 0.58 : 0.38) && enPow >= 2.0 {
                    stage = .reconSeaControl
                } else if hasBeachhead {
                    stage = (tp.friendlyTroops < 2_000.0) ? .expandBeachhead : .sustainSeaLane
                } else {
                    stage = .seizeOuterPort
                }

                // 向海军核心写入高优先级护航与清剿需求（确保舰队真正出港护送与炮击！）
                Naval.enqueueEscortRequest(
                    r,
                    nation: ctx.nationId,
                    embarkProvId: ep.id,
                    targetProvId: tp.id,
                    seaComp: comp,
                    priority: stage == .seizeOuterPort || stage == .expandBeachhead ? 5 : 4
                )

                // 同时若正在岸轰敌港，也写入岸轰封锁护航任务
                if let bombIdx = topBlockade.first, bombIdx != bestTarget {
                    Naval.enqueueEscortRequest(
                        r,
                        nation: ctx.nationId,
                        embarkProvId: ep.id,
                        targetProvId: ctx.provinces[bombIdx].id,
                        seaComp: comp,
                        priority: 4
                    )
                }

                islandOps.append(IslandHoppingOperation(
                    seaComponent: comp,
                    stage: stage,
                    embarkProvinceIdx: bestEmbark,
                    targetProvinceIdx: bestTarget,
                    requiresEscortCount: max(1, Int((enPow / 4.0).rounded(.up))),
                    beachheadReady: hasBeachhead,
                    priorityScore: amphibRanked.first?.score ?? 40.0
                ))

                // 若处于「夺取制海」阶段，提前将 1–2 支适合远征的待命陆军调往出发港集结，避免制海到手后手忙脚乱！
                if stage == .reconSeaControl || stage == .seizeOuterPort {
                    let embarkCandidates = ctx.myArmies.filter { a in
                        !a.isManual && !a.isEmbarked && !a.isFighting
                            && a.provinceIdx >= 0 && a.provinceIdx != bestEmbark
                            && a.troops >= AIConfig.current.autoMerge.minExpeditionaryArmyTroops
                            && a.healthRatio >= 0.65
                    }.sorted { a, b in
                        let da = jsHypot(a.x - ep.x, a.y - ep.y)
                        let db = jsHypot(b.x - ep.x, b.y - ep.y)
                        return abs(da - db) > 1e-4 ? da < db : Collate.less(a.id, b.id)
                    }
                    if let stageArmy = embarkCandidates.first, jsHypot(stageArmy.x - ep.x, stageArmy.y - ep.y) <= 240.0 {
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: stageArmy.id,
                            targetProvinceIdx: bestEmbark,
                            role: .amphibiousAssault,
                            priority: 69.0,
                            isRetreat: false,
                            formationHint: "standard",
                            fieldOrderHint: "normal",
                            sourceModule: "MaritimeAmphibiousAI",
                            rationale: "两栖远征集结：赴\(ep.name)待航，准备跨海夺取\(tp.name)"
                        ))
                    }
                }
            }

            // 敌方有跨海登陆警报时，列出最脆弱的己方沿海大港要求重点设防
            if intel.amphibiousAlertActive {
                for myP in myPorts where ctx.provinces[myP].friendlyTroops < 1_200.0 {
                    coastalDefPorts.append(myP)
                }
            }
        }

        // 将海权态势摘要持久化至 `r.regimes.maritimeV2[nationId]` 供海军自主调度与调试视图读取
        if r.regimes.maritimeV2.isNull { r.regimes.maritimeV2 = .object() }
        let summary = JS.object()
        summary.day = JS(ctx.day)
        summary.posture = JS(seaZones.first?.posture.rawValue ?? NavalPosture.fleetInBeing.rawValue)
        summary.bombardTargets = .array(Array(Set(shoreTargets)).sorted().prefix(4).map { JS(ctx.provinces[$0].id) })
        summary.islandOps = JS(islandOps.count)
        r.regimes.maritimeV2[ctx.nationId] = summary

        return MaritimeReport(
            nationId: ctx.nationId,
            day: ctx.day,
            seaZones: seaZones,
            islandOperations: islandOps,
            shoreBombardmentTargets: Array(Set(shoreTargets)).sorted(),
            coastalDefensePorts: Array(Set(coastalDefPorts)).sorted(),
            directives: directives
        )
    }

    private static func pickClosestEmbarkPort(
        to targetIdx: Int,
        ports: [Int],
        ctx: MilitaryV2.NationBattleContext
    ) -> Int? {
        guard !ports.isEmpty, targetIdx >= 0 && targetIdx < ctx.provinces.count else { return nil }
        let tp = ctx.provinces[targetIdx]
        return ports.min { a, b in
            let da = jsHypot(ctx.provinces[a].x - tp.x, ctx.provinces[a].y - tp.y)
            let db = jsHypot(ctx.provinces[b].x - tp.x, ctx.provinces[b].y - tp.y)
            return abs(da - db) > 1e-4 ? da < db : a < b
        }
    }
}
