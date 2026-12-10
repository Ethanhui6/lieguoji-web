import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 39：海外滩头阵地保障、第二梯队登岸与敦刻尔克式海撤引擎（Amphibious Logistics & Beachhead AI）。
///
/// 核心职责：
/// 补全「跨海登陆成功之后」至「内陆战线彻底展开」之间的全生命周期海上远征智能，彻底根治海外远征军
/// 「登岸不抢港饿死滩头」「缺乏二梯队增援被敌合围全灭」「绝境不撤港白白送光数万老兵」三大顽疾：
/// 1. **海外孤立滩头连通分量自动侦测（Overseas Enclave & Beachhead Discovery）**：
///    - 结合 `ArmyOrders.geography` 陆块连通分量与己方实控州 CSR 图，精确识别与本土京师不陆路相连的海外桥头堡；
/// 2. **滩头生存力五维量化评估（Beachhead Viability Index）**：
///    - 综合滩头拥有港口数、港口是否遭封锁、滩头敌我兵力比、粮草存量、平均部队补给度与海域制海权，
///      精确区分 5 种滩头战役态势：
///      - `.portPriorityCapture`（无港危滩：第一时间突击抢占毗邻敌海港，打通海运生命线）；
///      - `.expandPerimeter`（立足已稳：迅速外扩夺取大河/山地外围缓冲防线，防被挤下海）；
///      - `.fortifyBridgehead`（敌重兵压境：依托港城掘壕死守，等待本土二梯队与舰炮支援）；
///      - `.secondWaveSurge`（海权在手且滩头健康：从本土港急调第二梯队远征军渡海扩容）；
///      - `.dunkirkEvacuation`（绝境断供且强敌倍之：果断向最近未封锁己港实施有序掩护海撤，并发送最高优先舰队接应请求！）；
/// 3. **本土港口二梯队投送流水线（Second-Wave Embarkation Pipeline）**：
///    - 在海权优势海域为健康滩头自动匹配本土待航港与预备精锐，请求护航并分批跨海增援，形成极具观赏性的持续渡海登陆战！
public enum AmphibiousLogisticsBeachheadAI {

    // MARK: - 1. 海外滩头阵地强类型模型

    public enum BeachheadPosture: String, Codable, CaseIterable, Sendable {
        case portPriorityCapture = "port_priority_capture" // 无港滩头：拼死抢夺毗邻海港
        case expandPerimeter = "expand_perimeter"          // 滩头稳固：外扩夺取河山缓冲圈
        case fortifyBridgehead = "fortify_bridgehead"      // 敌反扑重：依托港城掘壕死守待援
        case secondWaveSurge = "second_wave_surge"         // 态势大好：调集本土二梯队跨海扩容
        case dunkirkEvacuation = "dunkirk_evacuation"      // 绝境断粮：退守海港请求舰队火速海撤

        public var label: String {
            switch self {
            case .portPriorityCapture: return "急抢海港"
            case .expandPerimeter:     return "外扩纵深"
            case .fortifyBridgehead:   return "固守滩头"
            case .secondWaveSurge:     return "二梯扩容"
            case .dunkirkEvacuation:   return "海港撤离"
            }
        }
    }

    public struct OverseasBeachhead: Equatable, Sendable {
        public let beachheadId: Int
        public let seaComponent: Int
        public let provinces: [Int]
        public let friendlyPortProvinces: [Int]
        public let unblockedPortProvinces: [Int]
        public let friendlyTroops: Double
        public let surroundingEnemyTroops: Double
        public let averageSupply: Double
        public let viabilityScore: Double
        public let posture: BeachheadPosture
        public let evacuationPortIdx: Int?
        public let priorityTargetIdx: Int?
        public let homelandEmbarkPortIdx: Int?
    }

    public struct BeachheadLogisticsReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let beachheads: [OverseasBeachhead]
        public let evacuationAlertsCount: Int
        public let directives: [MilitaryV2.TacticalDirective]
    }

    // MARK: - 2. 海外滩头评估与全周期管控总入口

    public static func manage(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        maritime: MaritimeAmphibiousAI.MaritimeReport,
        soa: WorldSoA
    ) -> BeachheadLogisticsReport {
        guard let sea = Naval.sea, let bridge = Armies.bridge, !ctx.myArmies.isEmpty else {
            return BeachheadLogisticsReport(nationId: ctx.nationId, day: ctx.day, beachheads: [], evacuationAlertsCount: 0, directives: [])
        }

        let geo = ArmyOrders.geography(r, bridge)
        let homelandFeature: Int = {
            if let cap = ctx.capitalProvinceIdx, let f = geo.provinceFeature[ctx.provinces[cap].id] {
                return f
            }
            // 无明确都城时取己方拥有最多州郡的陆块为主本土
            var counts = [Int: Int]()
            for p in ctx.provinces where p.controllerIdx == ctx.nationIdx {
                if let f = geo.provinceFeature[p.id] { counts[f, default: 0] += 1 }
            }
            return counts.max { a, b in a.value != b.value ? a.value < b.value : a.key > b.key }?.key ?? -1
        }()
        guard homelandFeature >= 0 else {
            return BeachheadLogisticsReport(nationId: ctx.nationId, day: ctx.day, beachheads: [], evacuationAlertsCount: 0, directives: [])
        }

        // 建立 州索引 -> 海域分量 的快速映射表
        var seaCompByProv = [Int: Int]()
        for pt in sea.ports {
            if let pi = soa.provIndex[pt.provinceId] {
                let comp = sea.component(pt.node)
                if comp >= 0 { seaCompByProv[pi] = comp }
            }
        }
        var seaControlByComp = [Int: Double]()
        var homelandPortsByComp = [Int: [Int]]()
        for zone in maritime.seaZones {
            seaControlByComp[zone.seaComponent] = zone.controlRatio
            homelandPortsByComp[zone.seaComponent] = zone.myUnblockedPorts.filter { pi in
                geo.provinceFeature[ctx.provinces[pi].id] == homelandFeature
            }
        }

        let enemySet = Set(ctx.enemyNationIndices)
        let allySet = Set(ctx.alliedNationIndices)

        // 1. 找出所有位于非本土陆块上的己方实控州（或驻有我方远征军的敌州）
        var overseasSeeds = Set<Int>()
        for p in ctx.provinces {
            guard let f = geo.provinceFeature[p.id], f != homelandFeature else { continue }
            if p.controllerIdx == ctx.nationIdx || p.friendlyTroops > 0.0 {
                overseasSeeds.insert(p.index)
            }
        }
        guard !overseasSeeds.isEmpty else {
            return BeachheadLogisticsReport(nationId: ctx.nationId, day: ctx.day, beachheads: [], evacuationAlertsCount: 0, directives: [])
        }

        // 2. 在海外种子集合上做 BFS 聚类为独立的海外滩头阵地（Beachhead Components）
        var visited = Set<Int>()
        var components = [[Int]]()
        for seed in overseasSeeds.sorted() where !visited.contains(seed) {
            var comp = [Int]()
            var queue = [seed]
            visited.insert(seed)
            var head = 0
            while head < queue.count {
                let u = queue[head]; head += 1
                comp.append(u)
                let s = Int(soa.adjOffsets[u]), e = Int(soa.adjOffsets[u + 1])
                for edge in s..<e {
                    let nb = Int(soa.adjList[edge])
                    if overseasSeeds.contains(nb) && visited.insert(nb).inserted {
                        queue.append(nb)
                    }
                }
            }
            comp.sort()
            components.append(comp)
        }

        // 3. 逐个滩头进行五维生存力诊断、姿态定型与战术执行
        var beachheads = [OverseasBeachhead]()
        var directives = [MilitaryV2.TacticalDirective]()
        var evacCount = 0
        var usedHomelandArmies = Set<String>()

        for (idx, provs) in components.enumerated() {
            let provSet = Set(provs)
            let localArmies = ctx.myArmies.filter { provSet.contains($0.provinceIdx) && !$0.isManual && !$0.isEmbarked }
            let friendlyTroops = localArmies.reduce(0.0) { $0 + $1.troops }
            guard friendlyTroops > 100.0 || provs.count <= 6 else { continue }

            // 收集滩头周边一跳内的敌军压力与毗邻敌州
            var adjEnemyProvs = Set<Int>()
            var surroundingEnemy = 0.0
            for pi in provs {
                surroundingEnemy += ctx.provinces[pi].enemyTroops
                let s = Int(soa.adjOffsets[pi]), e = Int(soa.adjOffsets[pi + 1])
                for edge in s..<e {
                    let nb = Int(soa.adjList[edge])
                    guard !provSet.contains(nb) else { continue }
                    let np = ctx.provinces[nb]
                    if enemySet.contains(np.controllerIdx) {
                        if adjEnemyProvs.insert(nb).inserted {
                            let cell = intel.cellsByProvince[nb]
                            surroundingEnemy += max(np.enemyTroops, cell?.estimatedEnemyTroops ?? 0.0)
                        }
                    }
                }
            }
            // 若该海外陆块已无接壤敌人（已完全解放或和平海外行省），无需按危机滩头干预
            guard !adjEnemyProvs.isEmpty || provs.contains(where: { ctx.provinces[$0].enemyTroops > 0.0 || ctx.provinces[$0].isUnderSiege }) else {
                continue
            }

            let myPorts = provs.filter { ctx.provinces[$0].controllerIdx == ctx.nationIdx && ctx.provinces[$0].isPort }
            let unblockedPorts = myPorts.filter { !ctx.provinces[$0].isBlockaded }
            let seaComp = myPorts.compactMap { seaCompByProv[$0] }.first
                ?? adjEnemyProvs.compactMap { seaCompByProv[$0] }.first
                ?? -1
            let seaCtrl = seaComp >= 0 ? (seaControlByComp[seaComp] ?? 0.5) : 0.45

            let avgSup: Double = localArmies.isEmpty ? 70.0 : (localArmies.reduce(0.0) { $0 + $1.supplies } / Double(localArmies.count))
            let ratio = friendlyTroops / max(600.0, surroundingEnemy)

            // 生存力综合评分（0.0–1.0）
            var viability = MilitaryV2.clamp(ratio * 0.42, 0.0, 0.50)
            viability += unblockedPorts.isEmpty ? -0.22 : min(0.24, Double(unblockedPorts.count) * 0.14)
            viability += (avgSup / 100.0) * 0.18
            viability += (seaCtrl - 0.5) * 0.22
            viability = MilitaryV2.clamp(viability, 0.02, 1.0)

            // 判定滩头姿态与核心目标
            let posture: BeachheadPosture
            var evacPort: Int? = nil
            var priorityTarget: Int? = nil
            var embarkPort: Int? = nil

            let adjacentEnemyPorts = adjEnemyProvs.filter { ctx.provinces[$0].isPort }.sorted()

            if myPorts.isEmpty && !adjacentEnemyPorts.isEmpty {
                // 危险无港滩头：第一时间夺取毗邻敌海港！
                posture = .portPriorityCapture
                priorityTarget = adjacentEnemyPorts.min { a, b in
                    let da = ctx.provinces[a].enemyTroops + ctx.provinces[a].garrisonTroops + ctx.provinces[a].defenseLevel * 450.0
                    let db = ctx.provinces[b].enemyTroops + ctx.provinces[b].garrisonTroops + ctx.provinces[b].defenseLevel * 450.0
                    return abs(da - db) > 1.0 ? da < db : a < b
                }
            } else if !myPorts.isEmpty && (viability < 0.24 || (ratio < 0.42 && avgSup < 42.0 && surroundingEnemy >= 3000.0)) {
                // 敦刻尔克海撤条件：强敌压境且补给濒绝或制海将失，立即向安全港撤离保精锐！
                posture = .dunkirkEvacuation
                evacCount += 1
                evacPort = unblockedPorts.first ?? myPorts.first
                if let hpList = homelandPortsByComp[seaComp], let homeP = hpList.first, let ep = evacPort {
                    embarkPort = homeP
                    Naval.enqueueEscortRequest(
                        r,
                        nation: ctx.nationId,
                        embarkProvId: ctx.provinces[ep].id,
                        targetProvId: ctx.provinces[homeP].id,
                        seaComp: seaComp,
                        priority: 5
                    )
                }
            } else if ratio < 0.85 || unblockedPorts.isEmpty {
                // 敌势汹汹或海港遭封锁：依托滩头港城掘壕死守待援
                posture = .fortifyBridgehead
                priorityTarget = unblockedPorts.first ?? myPorts.first ?? provs.first
            } else if provs.count <= 4 && seaCtrl >= 0.55 && !(homelandPortsByComp[seaComp]?.isEmpty ?? true) && friendlyTroops < max(5000.0, surroundingEnemy * 1.45) {
                // 立足稳固但纵深尚浅、海权在握：呼唤本土第二梯队跨海扩容！
                posture = .secondWaveSurge
                embarkPort = homelandPortsByComp[seaComp]?.first
                priorityTarget = unblockedPorts.first ?? myPorts.first
                if let ep = embarkPort, let tp = priorityTarget, seaComp >= 0 {
                    Naval.enqueueEscortRequest(
                        r,
                        nation: ctx.nationId,
                        embarkProvId: ctx.provinces[ep].id,
                        targetProvId: ctx.provinces[tp].id,
                        seaComp: seaComp,
                        priority: 5
                    )
                }
            } else {
                // 实力充足：主动外扩夺取易于防守的河山缓冲州或敌方沿海商港
                posture = .expandPerimeter
                priorityTarget = adjEnemyProvs.max { a, b in
                    let pa = ctx.provinces[a]
                    let pb = ctx.provinces[b]
                    let sa = (pa.isPort ? 36.0 : 0.0) + (pa.terrain.isChokepointTerrain ? 22.0 : 0.0)
                        + fields.opportunity[a] * 30.0 - (pa.enemyTroops + pa.garrisonTroops) * 0.008
                    let sb = (pb.isPort ? 36.0 : 0.0) + (pb.terrain.isChokepointTerrain ? 22.0 : 0.0)
                        + fields.opportunity[b] * 30.0 - (pb.enemyTroops + pb.garrisonTroops) * 0.008
                    return abs(sa - sb) > 1e-4 ? sa < sb : a > b
                }
            }

            let bh = OverseasBeachhead(
                beachheadId: idx + 1,
                seaComponent: seaComp,
                provinces: provs,
                friendlyPortProvinces: myPorts,
                unblockedPortProvinces: unblockedPorts,
                friendlyTroops: friendlyTroops,
                surroundingEnemyTroops: surroundingEnemy,
                averageSupply: avgSup,
                viabilityScore: viability,
                posture: posture,
                evacuationPortIdx: evacPort,
                priorityTargetIdx: priorityTarget,
                homelandEmbarkPortIdx: embarkPort
            )
            beachheads.append(bh)

            // 4. 按滩头姿态下发对应的远征军与本土增援军令
            switch posture {
            case .portPriorityCapture:
                if let tgt = priorityTarget {
                    for a in localArmies.prefix(3) {
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: a.id,
                            targetProvinceIdx: tgt,
                            role: .amphibiousAssault,
                            priority: 83.5,
                            isRetreat: false,
                            formationHint: "wedge",
                            fieldOrderHint: a.supplies >= 45.0 ? "forcedMarch" : "normal",
                            sourceModule: "AmphibiousLogisticsBeachheadAI",
                            rationale: "海外滩头急抢海港：远征军强攻\(ctx.provinces[tgt].name)打通海运补给生命线"
                        ))
                    }
                }

            case .dunkirkEvacuation:
                if let ep = evacPort {
                    for a in localArmies {
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: a.id,
                            targetProvinceIdx: ep,
                            role: .recoveryRotation,
                            priority: 92.5,
                            isRetreat: true,
                            formationHint: "phalanx",
                            fieldOrderHint: "forcedMarch",
                            sourceModule: "AmphibiousLogisticsBeachheadAI",
                            rationale: "海外危滩海撤：向港口\(ctx.provinces[ep].name)有序收缩，乘舰撤回本土保存精锐"
                        ))
                    }
                }

            case .fortifyBridgehead:
                if let holdPort = priorityTarget {
                    for a in localArmies.prefix(3) {
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: a.id,
                            targetProvinceIdx: holdPort,
                            role: .coastalDefense,
                            priority: 79.0,
                            isRetreat: false,
                            formationHint: "phalanx",
                            fieldOrderHint: "entrench",
                            sourceModule: "AmphibiousLogisticsBeachheadAI",
                            rationale: "滩头港城固守：依托\(ctx.provinces[holdPort].name)掘壕死守抗击敌军反推"
                        ))
                    }
                }

            case .secondWaveSurge:
                // 从本土挑选 1 支状态饱满的机动主力赴出发港集结，作为第二梯队跨海驰援滩头
                if let homePort = embarkPort {
                    let hx = ctx.provinces[homePort].x
                    let hy = ctx.provinces[homePort].y
                    let homelandReinforce = ctx.myArmies.filter { a in
                        guard !usedHomelandArmies.contains(a.id), !a.isManual, !a.isEmbarked, !a.isFighting, !a.isRetreating else { return false }
                        guard a.provinceIdx >= 0 && a.provinceIdx < ctx.provinces.count else { return false }
                        guard geo.provinceFeature[ctx.provinces[a.provinceIdx].id] == homelandFeature else { return false }
                        return a.troops >= 1800.0 && a.readiness >= 0.60 && ctx.provinces[a.provinceIdx].enemyTroops <= 0.0
                    }.min { a, b in
                        let da = hypot(a.x - hx, a.y - hy)
                        let db = hypot(b.x - hx, b.y - hy)
                        return abs(da - db) > 1e-3 ? da < db : Collate.less(a.id, b.id)
                    }
                    if let reinforce = homelandReinforce {
                        usedHomelandArmies.insert(reinforce.id)
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: reinforce.id,
                            targetProvinceIdx: homePort,
                            role: .amphibiousAssault,
                            priority: 70.5,
                            isRetreat: false,
                            formationHint: "standard",
                            fieldOrderHint: "normal",
                            sourceModule: "AmphibiousLogisticsBeachheadAI",
                            rationale: "海外二梯队增援：赴本土良港\(ctx.provinces[homePort].name)登船驰援海外滩头"
                        ))
                    }
                }

            case .expandPerimeter:
                if let expTgt = priorityTarget {
                    let ep = ctx.provinces[expTgt]
                    let estDef = ep.enemyTroops + ep.garrisonTroops
                    if friendlyTroops >= max(1600.0, estDef * 1.25) {
                        // 留 1 支军团守港口防止偷家，其余主力向外扩张纵深
                        let portId = unblockedPorts.first ?? myPorts.first
                        let assaultPool = localArmies.filter { a in
                            !(localArmies.count >= 2 && a.provinceIdx == portId && a.id == localArmies.last?.id)
                        }
                        for a in assaultPool.prefix(2) {
                            directives.append(MilitaryV2.TacticalDirective(
                                armyId: a.id,
                                targetProvinceIdx: expTgt,
                                role: .mainSpearhead,
                                priority: 72.0,
                                isRetreat: false,
                                formationHint: "wedge",
                                fieldOrderHint: "normal",
                                sourceModule: "AmphibiousLogisticsBeachheadAI",
                                rationale: "滩头外扩纵深：乘稳固桥头堡夺占\(ep.name)确立陆上缓冲带"
                            ))
                        }
                    }
                }
            }
        }

        // 记录海外滩头态势供诊断与外交/财政读取
        if r.regimes.beachheadsV2.isNull { r.regimes.beachheadsV2 = .object() }
        let rec = JS.object()
        rec.count = JS(beachheads.count)
        rec.evacAlerts = JS(evacCount)
        if let first = beachheads.first {
            rec.primaryPosture = JS(first.posture.label)
            rec.primaryViabilityPct = JS(Int((first.viabilityScore * 100.0).rounded()))
        }
        r.regimes.beachheadsV2[ctx.nationId] = rec

        return BeachheadLogisticsReport(
            nationId: ctx.nationId,
            day: ctx.day,
            beachheads: beachheads,
            evacuationAlertsCount: evacCount,
            directives: directives
        )
    }
}
