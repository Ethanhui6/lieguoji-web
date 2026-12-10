import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 26：马汉舰队集中、海峡锁喉、破交袭扰与残舰进坞轮换引擎（Naval Battle Tactics & Blockade AI）。
///
/// 核心职责：
/// 深度补强海战指挥智能（与 `Naval.swift` 及 `MaritimeAmphibiousAI` 协同）：
/// 1. **马汉式主力舰队集中纪律（Anti-Fragmentation Battle Line）**：
///    - 识别分散在同一海域的零碎友方分舰队，评估相对敌主力舰队的单舰比；严禁 3 艘小船单挑 15 艘敌无畏舰，先在安全母港或外环锚地合编再出击！
/// 2. **伤残舰队强制进坞维修轮换（Drydock Repair Rotation）**：
///    - 船壳完整度跌破 45% 或粮水见底的舰队强制标注为回港修整状态，防止残血舰队继续在公海死扛导致整支海军全军覆没；
/// 3. **海峡与航道咽喉封锁控制（Strait & Commerce Choke）**：
///    - 结合敌方海港密度与海外运兵活跃度，优先对敌主要贸易港与跨海出发港排布封锁/猎杀运兵船任务；
/// 4. **精准输出海军战术优先级表（`r.regimes.navalTacticsV2[nationId]`）**：供 `Naval.issueAutonomous` 读取执行！
public enum NavalBattleTacticsBlockadeAI {

    // MARK: - 1. 海战战术强类型结构

    public enum FleetTacticalOrder: String, Codable, CaseIterable, Sendable {
        case seekDecisiveBattle = "seek_decisive"   // 主力合编寻歼敌主力舰队
        case blockadeEnemyPort = "blockade_port"    // 封锁敌要港并支援陆军岸轰
        case huntTransports = "hunt_transports"     // 猎杀敌跨海运兵船团
        case escortConvoys = "escort_convoys"       // 贴身护航己方两栖登陆编队
        case rallyAndMerge = "rally_and_merge"      // 实力分散，先赴安全母港合编
        case returnForDrydock = "return_drydock"    // 船壳重创（< 45%），返港进坞维修

        public var label: String {
            switch self {
            case .seekDecisiveBattle: return "决战寻歼"
            case .blockadeEnemyPort:  return "封港岸轰"
            case .huntTransports:     return "猎杀运兵"
            case .escortConvoys:      return "护航两栖"
            case .rallyAndMerge:      return "合编集结"
            case .returnForDrydock:   return "进坞大修"
            }
        }
    }

    public struct FleetTaskAssignment: Equatable, Sendable {
        public let fleetId: String
        public let seaComponent: Int
        public let ships: Int
        public let hullRatio: Double
        public let order: FleetTacticalOrder
        public let targetProvinceId: String?
        public let rationale: String
    }

    public struct NavalTacticsReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let fleetAssignments: [FleetTaskAssignment]
        public let damagedFleetsRotating: Int
        public let enemyEmbarkedArmiesDetected: Int
        public let activeBlockadePortIds: [String]
    }

    // MARK: - 2. 海军战术编排主入口

    public static func plan(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        maritime: MaritimeAmphibiousAI.MaritimeReport,
        soa: WorldSoA
    ) -> NavalTacticsReport {
        guard let sea = Naval.sea, let bridge = Armies.bridge else {
            return NavalTacticsReport(
                nationId: ctx.nationId, day: ctx.day, fleetAssignments: [],
                damagedFleetsRotating: 0, enemyEmbarkedArmiesDetected: 0, activeBlockadePortIds: []
            )
        }

        let enemyEmbarked = ctx.enemyArmies.filter(\.isEmbarked)
        let zoneByComp = Dictionary(uniqueKeysWithValues: maritime.seaZones.map { ($0.seaComponent, $0) })

        var assignments = [FleetTaskAssignment]()
        var damagedCount = 0
        var blockadePortIds = [String]()

        // 收集本国全部在役舰队按海域分组
        struct FleetInfo {
            let id: String
            let comp: Int
            let ships: Int
            let hullRatio: Double
            let foodRatio: Double
            let x: Double
            let y: Double
        }

        var myFleets = [FleetInfo]()
        var fleetsPerComp = [Int: Int]()
        var maxEnemyFleetInComp = [Int: Double]()

        for fl in Naval.fleets(r) where fl.status.asString != "lost" && fl.ships.asInt > 0 {
            let fid = fl.id.asString
            let rec = r.fleetPositions.records[fid]
            guard !rec.isNull else { continue }
            let loc = bridge.graph.location(bridge.travel(rec))
            let face = bridge.graph.faces.indices.contains(loc.cell) ? Int(bridge.graph.faces[loc.cell]) : -1
            let comp = sea.component(face)
            guard comp >= 0 else { continue }

            let ships = max(1, fl.ships.asInt)
            let hullMax = Double(ships) * 100.0
            let hull = MilitaryV2.clamp((r.maritime.hulls[fid].optionalNumber ?? hullMax) / hullMax, 0.05, 1.0)
            let food = MilitaryV2.clamp((fl.food.optionalNumber ?? 100.0) / 100.0, 0.0, 1.0)
            let fn = fl.nationId.asString

            if fn == ctx.nationId {
                myFleets.append(FleetInfo(
                    id: fid, comp: comp, ships: ships, hullRatio: hull, foodRatio: food,
                    x: Double(loc.point.x), y: Double(loc.point.y)
                ))
                fleetsPerComp[comp, default: 0] += 1
            } else if let eni = soa.nationIndex[fn], soa.isAtWar(ctx.nationIdx, eni) {
                let p = Double(ships) * hull
                if p > (maxEnemyFleetInComp[comp] ?? 0.0) {
                    maxEnemyFleetInComp[comp] = p
                }
            }
        }

        myFleets.sort { a, b in
            if a.ships != b.ships { return a.ships > b.ships }
            return Collate.less(a.id, b.id)
        }

        for fl in myFleets {
            let zone = zoneByComp[fl.comp]
            let mySafePortId = zone?.myUnblockedPorts.first.map { ctx.provinces[$0].id }
            let topEnemyPortId = zone?.enemyBlockadeTargets.first.map { ctx.provinces[$0].id }
            let islandOp = maritime.islandOperations.first { $0.seaComponent == fl.comp }
            let biggestEnemy = maxEnemyFleetInComp[fl.comp] ?? 0.0
            let myEffPower = Double(fl.ships) * fl.hullRatio

            // 规则 1：重创或断粮舰队必须返港大修补给！
            if fl.hullRatio < 0.45 || fl.foodRatio < 0.22 {
                damagedCount += 1
                assignments.append(FleetTaskAssignment(
                    fleetId: fl.id, seaComponent: fl.comp, ships: fl.ships, hullRatio: fl.hullRatio,
                    order: .returnForDrydock, targetProvinceId: mySafePortId,
                    rationale: "船壳完整度仅 \(Int(fl.hullRatio * 100))%，强制返港进坞大修保存舰队骨干"
                ))
                continue
            }

            // 规则 2：发现敌方跨海运兵船队在海上裸奔或护航薄弱 → 立即猎杀半渡运兵船！
            if !enemyEmbarked.isEmpty && (zone?.controlRatio ?? 0.5) >= 0.42 {
                assignments.append(FleetTaskAssignment(
                    fleetId: fl.id, seaComponent: fl.comp, ships: fl.ships, hullRatio: fl.hullRatio,
                    order: .huntTransports, targetProvinceId: mySafePortId,
                    rationale: "侦测到 \(enemyEmbarked.count) 支敌跨海运兵编队，出击猎杀半渡之敌！"
                ))
                continue
            }

            // 规则 3：单支分舰队明显弱于敌主力舰队且同海域还有友方分舰队 → 先合编成马汉战列线再出击！
            if biggestEnemy >= 4.0 && myEffPower < biggestEnemy * 0.72 && (fleetsPerComp[fl.comp] ?? 1) >= 2 && (zone?.myFleetPower ?? 0) >= biggestEnemy * 0.95 {
                assignments.append(FleetTaskAssignment(
                    fleetId: fl.id, seaComponent: fl.comp, ships: fl.ships, hullRatio: fl.hullRatio,
                    order: .rallyAndMerge, targetProvinceId: mySafePortId,
                    rationale: "防零散送船：先与同海域友舰合编集结，凑齐优势战列线再决战！"
                ))
                continue
            }

            // 规则 4：存在活跃两栖登陆任务包 → 贴身护航抢滩与滩头炮击！
            if let op = islandOp, (op.stage == .seizeOuterPort || op.stage == .expandBeachhead || op.stage == .reconSeaControl) {
                let tgtId = ctx.provinces[op.targetProvinceIdx].id
                assignments.append(FleetTaskAssignment(
                    fleetId: fl.id, seaComponent: fl.comp, ships: fl.ships, hullRatio: fl.hullRatio,
                    order: .escortConvoys, targetProvinceId: tgtId,
                    rationale: "为两栖夺取\(ctx.provinces[op.targetProvinceIdx].name)提供全程护航与舰炮岸轰掩护"
                ))
                continue
            }

            // 规则 5：依海域姿态分配决战寻歼或封锁敌港
            let posture = zone?.posture ?? .coastalBlockade
            if posture == .decisiveBattle && myEffPower >= biggestEnemy * 0.85 {
                assignments.append(FleetTaskAssignment(
                    fleetId: fl.id, seaComponent: fl.comp, ships: fl.ships, hullRatio: fl.hullRatio,
                    order: .seekDecisiveBattle, targetProvinceId: topEnemyPortId,
                    rationale: "主力舰队占据吨位优势，主动出击寻歼敌舰队夺取绝对制海权"
                ))
            } else if posture == .fleetInBeing {
                assignments.append(FleetTaskAssignment(
                    fleetId: fl.id, seaComponent: fl.comp, ships: fl.ships, hullRatio: fl.hullRatio,
                    order: .rallyAndMerge, targetProvinceId: mySafePortId,
                    rationale: "海权暂处劣势，执行存在舰队战略依托要港避战保船"
                ))
            } else {
                if let bp = topEnemyPortId { blockadePortIds.append(bp) }
                assignments.append(FleetTaskAssignment(
                    fleetId: fl.id, seaComponent: fl.comp, ships: fl.ships, hullRatio: fl.hullRatio,
                    order: .blockadeEnemyPort, targetProvinceId: topEnemyPortId,
                    rationale: "封锁敌方关键海港断绝海外粮运并配合陆军围城岸轰"
                ))
            }
        }

        // 持久化海战战术指令供 `Naval.swift` 与调试图层消费
        if r.regimes.navalTacticsV2.isNull { r.regimes.navalTacticsV2 = .object() }
        let outObj = JS.object()
        outObj.day = JS(ctx.day)
        let fMap = JS.object()
        for a in assignments {
            let fo = JS.object()
            fo.order = JS(a.order.rawValue)
            fo.target = a.targetProvinceId.map(JS.init) ?? .null
            fo.label = JS(a.order.label)
            fMap[a.fleetId] = fo
        }
        outObj.fleets = fMap
        r.regimes.navalTacticsV2[ctx.nationId] = outObj

        return NavalTacticsReport(
            nationId: ctx.nationId,
            day: ctx.day,
            fleetAssignments: assignments,
            damagedFleetsRotating: damagedCount,
            enemyEmbarkedArmiesDetected: enemyEmbarked.count,
            activeBlockadePortIds: Array(Set(blockadePortIds)).sorted()
        )
    }
}
