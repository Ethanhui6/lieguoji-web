import Foundation

/// v39.1.9 第二层：战区战役层 AI（Operational AI，分帧错峰运行，仅 App 模式生效，100% 确定性）。
/// 职责：
/// - 读取 L1 `StrategicAI` 的战略姿态与目标，创建并维护持久化联合任务包（`JointTaskForce`）；
/// - 跨海两栖协同闭环：选定最近安全出发港 → 发出 `TransportRequest` 集结并合编碎小陆军 → 绑定主力舰/护航舰队清剿航道 →
///   近现代呼叫空军夺取登陆区制空权与对海/对地支援 → 依据国家 `coordinationLevel` 决定严格等护航或冒险发船 → 正式发起跨海登陆！
public enum OperationalAI {

    public enum TaskForceKind: String, Codable, Sendable {
        case amphibiousAssault = "amphibious_assault"
        case navalBlockade = "naval_blockade"
        case landSchwerpunkt = "land_schwerpunkt"
        case homelandDefense = "homeland_defense"
    }

    public enum AmphibiousPhase: String, Codable, Sendable {
        case staging = "staging"             // 1. 陆军赴出发港集结并合编
        case securingSea = "securing_sea"    // 2. 护航舰队与空军先夺取制海/制空权
        case embarking = "embarking"         // 3. 主力已在港编组并起航登船
        case crossing = "crossing"           // 4. 运兵船队在护航掩护下渡海
        case landing = "landing"             // 5. 抵近滩头抢滩卸船并巩固桥头堡
        case launching = "launching"         // 兼容旧存档/日志编码（等价起航登船）
        case reinforcing = "reinforcing"     // 已建桥头堡，持续增援
    }

    public struct JointTaskForce: Equatable, Sendable {
        public let id: String
        public let nationId: String
        public let kind: TaskForceKind
        public let targetProvinceId: String
        public let embarkProvinceId: String?
        public let seaComponent: Int
        public let phase: AmphibiousPhase
        public let requiresAirSupport: Bool
        public let createdDay: Int
        public let expiresDay: Int
    }

    /// 每日分帧调度战区战役层（交战国 `nationIdx % operationalSliceMod == day % operationalSliceMod`，上限 `operationalMaxPerDay` 国/日）。
    public static func dailyTick(_ r: JS, soa: WorldSoA, space: [Armies.Located], forceNation: String? = nil) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return }
        guard soa.warCount > 0 else {
            if !r.regimes.taskForces.isNull && r.regimes.taskForces.objectCount > 0 {
                r.regimes.taskForces = .object()
            }
            if !r.regimes.airRequests.isNull && r.regimes.airRequests.objectCount > 0 {
                r.regimes.airRequests = .object()
            }
            return
        }
        if r.regimes.taskForces.isNull { r.regimes.taskForces = .object() }
        if r.regimes.airRequests.isNull { r.regimes.airRequests = .object() }

        let day = r.world.day.asInt
        let sliceCfg = AIConfig.current.timeSlicing
        let mod = max(1, sliceCfg.operationalSliceMod)
        let cap = max(1, sliceCfg.operationalMaxPerDay)

        if let forced = forceNation, let ni = soa.nationIndex[forced], soa.hasAnyWar[ni] != 0 {
            planNationOperations(r, nationId: forced, nationIdx: ni, soa: soa, space: space, day: day)
            return
        }

        var dueNations = [(ni: Int, nid: String)]()
        var budget = cap
        for ni in 0..<soa.nationCount {
            guard budget > 0, soa.hasAnyWar[ni] != 0, soa.nationProvCount[ni] > 0 else { continue }
            let nid = soa.nationIds[ni]
            let prev = r.regimes.taskForces[nid]
            let needsBootstrap = prev.isNull || prev.length == 0
            if needsBootstrap || (ni % mod == day % mod) {
                dueNations.append((ni, nid))
                budget -= 1
            }
        }
        guard !dueNations.isEmpty else { return }
        let shared = dueNations.count > 1 ? buildDayShared(r, soa: soa, space: space) : nil
        for item in dueNations {
            planNationOperationsImpl(r, nationId: item.nid, nationIdx: item.ni, soa: soa, space: space, day: day, shared: shared)
        }
    }

    private struct DayShared {
        struct PortMeta {
            let port: Naval.Port
            let comp: Int
            let ctrlIdx: Int
            let blockaded: Bool
        }
        struct FleetPower {
            let comp: Int
            let nationId: String
            let nationIdx: Int
            let power: Double
        }
        let manualSet: Set<String>
        let ports: [PortMeta]
        let fleetPowers: [FleetPower]
        let landArmiesByNation: [String: [Armies.Located]]
        let crossingByNationComp: [String: [Int: Int]]
    }

    private static func buildDayShared(_ r: JS, soa: WorldSoA, space: [Armies.Located]) -> DayShared {
        let manualSet = r.voyages.manualArmies.length == 0 ? Set<String>() : Set(r.voyages.manualArmies.asArray.map(\.asString))
        let sea = Naval.sea
        let bridge = Armies.bridge

        var landArmiesByNation = [String: [Armies.Located]]()
        var crossingByNationComp = [String: [Int: Int]]()
        let g = bridge?.graph
        for v in space where v.army.fieldNumber("troops") > 0 && v.army.fieldString("status") != "destroyed" {
            let nid = v.army.fieldString("nationId")
            if v.province != nil {
                let aid = v.army.fieldString("id")
                let st = v.army.fieldString("status")
                if st != "fighting" && st != "retreating" && !manualSet.contains(aid) {
                    landArmiesByNation[nid, default: []].append(v)
                }
            } else if let sea, let g {
                let face = g.faces.indices.contains(v.cell) ? Int(g.faces[v.cell]) : -1
                let comp = sea.component(face)
                if comp >= 0 {
                    crossingByNationComp[nid, default: [:]][comp, default: 0] += 1
                }
            }
        }

        var ports = [DayShared.PortMeta]()
        var fleetPowers = [DayShared.FleetPower]()
        if let sea, let bridge {
            ports.reserveCapacity(sea.ports.count)
            for pt in sea.ports {
                let comp = sea.component(pt.node)
                guard comp >= 0, let pi = soa.provIndex[pt.provinceId] else { continue }
                let ci = Int(soa.provController[pi])
                guard ci >= 0 && ci < soa.nationCount else { continue }
                let ctrlId = soa.nationIds[ci]
                let blockaded = MaritimeWarfare.isPortBlockaded(r, provinceId: pt.provinceId, landOwner: ctrlId)
                ports.append(DayShared.PortMeta(port: pt, comp: comp, ctrlIdx: ci, blockaded: blockaded))
            }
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
                let hull = min(1.0, max(0.15, (r.maritime.hulls[fid].optionalNumber ?? ships * 100.0) / (ships * 100.0)))
                fleetPowers.append(DayShared.FleetPower(comp: comp, nationId: fn, nationIdx: soa.nationIndex[fn] ?? -1, power: ships * hull))
            }
        }
        return DayShared(
            manualSet: manualSet,
            ports: ports,
            fleetPowers: fleetPowers,
            landArmiesByNation: landArmiesByNation,
            crossingByNationComp: crossingByNationComp
        )
    }

    /// 为指定交战国创建/推进联合任务包（供测试与看门狗直接调用）。
    public static func planNationOperations(
        _ r: JS,
        nationId: String,
        nationIdx: Int,
        soa: WorldSoA,
        space: [Armies.Located],
        day: Int
    ) {
        planNationOperationsImpl(r, nationId: nationId, nationIdx: nationIdx, soa: soa, space: space, day: day, shared: nil)
    }

    private static func planNationOperationsImpl(
        _ r: JS,
        nationId: String,
        nationIdx: Int,
        soa: WorldSoA,
        space: [Armies.Located],
        day: Int,
        shared: DayShared?
    ) {
        let prof = AIProfile.evaluate(r, nationId: nationId, soa: soa)
        let plan = StrategicAI.currentPlan(r, nationId: nationId)
            ?? StrategicAI.evaluateNation(r, nationId: nationId, nationIdx: nationIdx, soa: soa, day: day)
        let era = HistoricalEra.current(r)
        let airEnabled = AirForceKernel.isAirWarfareEnabled(era: era)
        let sea = Naval.sea
        let bridge = Armies.bridge
        let geo = bridge.map { ArmyOrders.geography(r, $0) }
        let manualSet = shared?.manualSet ?? (r.voyages.manualArmies.length == 0 ? Set<String>() : Set(r.voyages.manualArmies.asArray.map(\.asString)))

        // 收集该国在陆地待命的陆军与所在陆块
        var myLandArmies: [Armies.Located]
        var myFeatures = Set<Int>()
        if let shared {
            myLandArmies = shared.landArmiesByNation[nationId] ?? []
            if let geo {
                for v in myLandArmies where geo.cellFeature.indices.contains(v.cell) {
                    myFeatures.insert(geo.cellFeature[v.cell])
                }
            }
        } else {
            myLandArmies = []
            for v in space where v.army.fieldString("nationId") == nationId && v.army.troops.asNumber > 0 && v.army.status.asString != "destroyed" {
                guard v.province != nil else { continue }
                let aid = v.army.fieldString("id")
                let st = v.army.fieldString("status")
                if st == "fighting" || st == "retreating" || manualSet.contains(aid) { continue }
                myLandArmies.append(v)
                if let geo, geo.cellFeature.indices.contains(v.cell) {
                    myFeatures.insert(geo.cellFeature[v.cell])
                }
            }
        }
        myLandArmies.sort { a, b in
            let ta = a.army.troops.asNumber, tb = b.army.troops.asNumber
            if ta != tb { return ta > tb }
            return a.army.id.asString < b.army.id.asString
        }

        // 收集各连通海域的未封锁出发港与敌我海权比
        var embarkByComp = [Int: [Naval.Port]]()
        var mySeaPowByComp = [Int: Double]()
        var enemySeaPowByComp = [Int: Double]()
        if let shared {
            for pm in shared.ports where !pm.blockaded {
                if pm.ctrlIdx == nationIdx || soa.hasAccess(nationIdx, pm.ctrlIdx) {
                    embarkByComp[pm.comp, default: []].append(pm.port)
                }
            }
            for fp in shared.fleetPowers {
                if fp.nationId == nationId {
                    mySeaPowByComp[fp.comp, default: 0] += fp.power
                } else if fp.nationIdx >= 0 && soa.isAtWar(nationIdx, fp.nationIdx) {
                    enemySeaPowByComp[fp.comp, default: 0] += fp.power
                }
            }
        } else if let sea, let bridge {
            for pt in sea.ports {
                let comp = sea.component(pt.node)
                guard comp >= 0, let pi = soa.provIndex[pt.provinceId] else { continue }
                let ci = Int(soa.provController[pi])
                if ci == nationIdx || (ci >= 0 && soa.hasAccess(nationIdx, ci)) {
                    let ctrlId = soa.nationIds[ci]
                    if !MaritimeWarfare.isPortBlockaded(r, provinceId: pt.provinceId, landOwner: ctrlId) {
                        embarkByComp[comp, default: []].append(pt)
                    }
                }
            }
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
                let hull = min(1.0, max(0.15, (r.maritime.hulls[fid].optionalNumber ?? ships * 100.0) / (ships * 100.0)))
                let pow = ships * hull
                if fn == nationId {
                    mySeaPowByComp[comp, default: 0] += pow
                } else if let fni = soa.nationIndex[fn], soa.isAtWar(nationIdx, fni) {
                    enemySeaPowByComp[comp, default: 0] += pow
                }
            }
        }

        // 收集该国现有任务包的创建时间（用于跨海集结超时破僵，防止大军无限期站岸看海）
        var prevCreatedByTarget = [String: Int]()
        let prevTF = r.regimes.taskForces[nationId]
        if prevTF.isArray {
            for item in prevTF.asArray {
                if let tp = item.targetProvId.optionalString {
                    prevCreatedByTarget[tp] = item.createdDay.safeOptionalInt ?? day
                }
            }
        }
        // 检测该国已在各海域渡海中的远征军团数量（保证渡海全程不断护航请求）
        let crossingByComp: [Int: Int]
        if let shared {
            crossingByComp = shared.crossingByNationComp[nationId] ?? [:]
        } else {
            var builtCrossing = [Int: Int]()
            if let sea, let bridge {
                let g = bridge.graph
                for v in space where v.province == nil && v.army.fieldString("nationId") == nationId && v.army.fieldNumber("troops") > 0 && v.army.fieldString("status") != "destroyed" {
                    let face = g.faces.indices.contains(v.cell) ? Int(g.faces[v.cell]) : -1
                    let comp = sea.component(face)
                    if comp >= 0 { builtCrossing[comp, default: 0] += 1 }
                }
            }
            crossingByComp = builtCrossing
        }

        let tfArray = JS.array()
        let airReqArr = JS.array()
        let minExpTroops = AIConfig.current.autoMerge.minExpeditionaryArmyTroops
        let seaCap = MaritimeWarfare.seaTransportCapacity(r, nation: nationId)
        var inUseSea = MaritimeWarfare.activeSeaTransports(r, nation: nationId)
        var assignedArmyIds = Set<String>()

        for (idx, targetPid) in plan.primaryTargets.enumerated() {
            guard let tIdx = soa.provIndex[targetPid] else { continue }
            let tCtrlIdx = Int(soa.provController[tIdx])
            guard tCtrlIdx >= 0 && soa.isAtWar(nationIdx, tCtrlIdx) else { continue }
            let targetFeat = geo?.provinceFeature[targetPid] ?? -1
            let isCrossSea = (targetFeat >= 0 && !myFeatures.isEmpty && !myFeatures.contains(targetFeat))

            if isCrossSea, let sea, let bridge {
                // 查找连通该敌岛（含无港敌岛！）的海域分量与最近安全出发港
                var matchedComp: Int = -1
                var bestEmbark: Naval.Port? = nil
                let tx = soa.provCenterX[tIdx], ty = soa.provCenterY[tIdx]
                for comp in embarkByComp.keys.sorted() {
                    guard PortSlotSystem.isProvinceCoastal(provinceIndex: tIdx, seaComponent: comp, bridge: bridge, sea: sea) else { continue }
                    guard let ports = embarkByComp[comp], !ports.isEmpty else { continue }
                    matchedComp = comp
                    bestEmbark = ports.min { a, b in
                        let da = jsHypot(a.center.x - tx, a.center.y - ty)
                        let db = jsHypot(b.center.x - tx, b.center.y - ty)
                        return da != db ? da < db : Collate.less(a.provinceId, b.provinceId)
                    }
                    break
                }
                guard matchedComp >= 0, let embarkPort = bestEmbark else { continue }

                // 向海军队列写入高优先护航/清剿请求（不论目标岛是否有港！）
                Naval.enqueueEscortRequest(
                    r,
                    nation: nationId,
                    embarkProvId: embarkPort.provinceId,
                    targetProvId: targetPid,
                    seaComp: matchedComp,
                    priority: idx == 0 ? 5 : 4
                )

                // 近现代航空时代：呼叫空军争夺登陆点制空权并执行对海/对地支援
                let wantsAir = airEnabled && (prof.traits.airSuperiority >= 0.12 || prof.coordinationLevel >= 0.55)
                if wantsAir {
                    let req = JS.object()
                    req.targetProvId = JS(targetPid)
                    req.seaComp = JS(matchedComp)
                    req.kind = JS("amphibious_cover")
                    req.day = JS(day)
                    airReqArr.push(req)
                }

                // 依据国家三军协同等级（coordinationLevel）决定是否等待护航与制海权到位
                let mySea = mySeaPowByComp[matchedComp] ?? 0
                let foeSea = enemySeaPowByComp[matchedComp] ?? 0
                let seaRatio = (mySea + foeSea) > 0 ? (mySea / (mySea + foeSea)) : (mySea > 0 ? 1.0 : 0.0)
                let requiredSeaRatio = prof.requiresStrictEscort ? 0.60 : (prof.isLooseCoordination ? 0.22 : 0.45)
                let prevStart = prevCreatedByTarget[targetPid] ?? day
                let waitedDays = max(0, day - prevStart)
                let timedOutBreakout = waitedDays >= 18 && foeSea <= max(2.0, mySea * 1.8)
                let seaReady = (mySea > 0 && seaRatio >= requiredSeaRatio) || foeSea < 1.2 || timedOutBreakout
                let hasCrossingConvoy = (crossingByComp[matchedComp] ?? 0) > 0

                // 寻找足够兵力（>= minExpeditionaryArmyTroops）的待命陆军；优先挑已在出发港就位的整编军团
                let embarkIdx = soa.provIndex[embarkPort.provinceId] ?? -1
                var phase: AmphibiousPhase = hasCrossingConvoy ? .crossing : (seaReady ? .embarking : .securingSea)
                let strongArmy = myLandArmies.first { v in
                    let aid = v.army.fieldString("id")
                    return !assignedArmyIds.contains(aid)
                        && v.army.fieldNumber("troops") >= minExpTroops
                        && v.province?.fieldString("id") == embarkPort.provinceId
                } ?? myLandArmies.first { v in
                    let aid = v.army.fieldString("id")
                    return !assignedArmyIds.contains(aid) && v.army.fieldNumber("troops") >= minExpTroops
                }
                if let strong = strongArmy {
                    let aid = strong.army.fieldString("id")
                    let atEmbarkPort = strong.province?.fieldString("id") == embarkPort.provinceId
                    if seaReady && inUseSea < seaCap && (atEmbarkPort || waitedDays >= 6) {
                        if r.regimes.campaignOrders.isNull { r.regimes.campaignOrders = .object() }
                        let co = JS.object()
                        co.targetId = JS(targetPid)
                        co.target = JS(targetPid)
                        co.untilDay = JS(day + 24)
                        co.role = JS("assault")
                        co.amphibious = JS(true)
                        co.day = JS(day)
                        r.regimes.campaignOrders[aid] = co
                        if UnifiedMilitaryDirector.issueCoordinated(
                            r,
                            armyId: aid,
                            nationIdx: nationIdx,
                            targetProvinceIdx: tIdx,
                            retreat: false,
                            authority: .operational,
                            score: 82.0,
                            commitDays: 14,
                            space: space,
                            here: strong,
                            soa: soa
                        ) {
                            assignedArmyIds.insert(aid)
                            inUseSea += 1
                            phase = atEmbarkPort ? .embarking : .landing
                        } else {
                            r.regimes.campaignOrders.delete(aid)
                            phase = hasCrossingConvoy ? .crossing : .staging
                        }
                    } else if embarkIdx >= 0 && !atEmbarkPort {
                        // 先集结到出发港编组并同步等护航清剿航道，杜绝散兵绕远下海裸奔。
                        _ = UnifiedMilitaryDirector.issueCoordinated(
                            r,
                            armyId: aid,
                            nationIdx: nationIdx,
                            targetProvinceIdx: embarkIdx,
                            retreat: false,
                            authority: .operational,
                            score: 72.0,
                            commitDays: 6,
                            space: space,
                            here: strong,
                            soa: soa
                        )
                        assignedArmyIds.insert(aid)
                        phase = hasCrossingConvoy ? .crossing : .staging
                    } else if !seaReady && !hasCrossingConvoy {
                        phase = .securingSea
                    }
                } else if embarkIdx >= 0 {
                    // 只有碎小陆军：先召集至少 2 支到出发港合编成整编师团再登船！
                    phase = hasCrossingConvoy ? .crossing : .staging
                    var rallied = 0
                    for v in myLandArmies where rallied < 3 {
                        let aid = v.army.fieldString("id")
                        guard !assignedArmyIds.contains(aid) else { continue }
                        if v.province?.fieldString("id") != embarkPort.provinceId {
                            _ = UnifiedMilitaryDirector.issueCoordinated(
                                r,
                                armyId: aid,
                                nationIdx: nationIdx,
                                targetProvinceIdx: embarkIdx,
                                retreat: false,
                                authority: .operational,
                                score: 66.0,
                                commitDays: 6,
                                space: space,
                                here: v,
                                soa: soa
                            )
                        }
                        assignedArmyIds.insert(aid)
                        rallied += 1
                    }
                }

                let tf = JS.object()
                tf.id = JS("tf_\(nationId)_\(targetPid)")
                tf.kind = JS(TaskForceKind.amphibiousAssault.rawValue)
                tf.targetProvId = JS(targetPid)
                tf.embarkProvId = JS(embarkPort.provinceId)
                tf.seaComp = JS(matchedComp)
                tf.phase = JS(phase.rawValue)
                tf.requiresAir = JS(wantsAir)
                tf.createdDay = JS(prevStart)
                tf.expiresDay = JS(day + 24)
                tfArray.push(tf)
            } else {
                // 同陆块重点突破任务包：记录主攻轴线并申请空军 CAS 掩护
                let kind: TaskForceKind = (plan.posture == .strategicDefense) ? .homelandDefense : .landSchwerpunkt
                let wantsAir = airEnabled && (prof.traits.airSuperiority >= 0.12 || kind == .landSchwerpunkt)
                if wantsAir {
                    let req = JS.object()
                    req.targetProvId = JS(targetPid)
                    req.seaComp = JS(-1)
                    req.kind = JS(kind == .homelandDefense ? "intercept" : "cas")
                    req.day = JS(day)
                    airReqArr.push(req)
                }
                let tf = JS.object()
                tf.id = JS("tf_\(nationId)_\(targetPid)")
                tf.kind = JS(kind.rawValue)
                tf.targetProvId = JS(targetPid)
                tf.embarkProvId = .null
                tf.seaComp = JS(-1)
                tf.phase = JS(AmphibiousPhase.launching.rawValue)
                tf.requiresAir = JS(wantsAir)
                tf.createdDay = JS(day)
                tf.expiresDay = JS(day + 16)
                tfArray.push(tf)
            }
        }

        r.regimes.taskForces[nationId] = tfArray
        r.regimes.airRequests[nationId] = airReqArr
    }

    /// 读取指定国家当前活跃联合任务包。
    public static func activeTaskForces(_ r: JS, nationId: String) -> [JointTaskForce] {
        guard !r.regimes.isNull, !r.regimes.taskForces.isNull else { return [] }
        let arr = r.regimes.taskForces[nationId]
        guard arr.isArray else { return [] }
        let day = r.world.day.asInt
        var out = [JointTaskForce]()
        for o in arr.asArray {
            guard let id = o.id.optionalString,
                  let rawKind = o.kind.optionalString, let kind = TaskForceKind(rawValue: rawKind),
                  let targetPid = o.targetProvId.optionalString,
                  let rawPhase = o.phase.optionalString, let phase = AmphibiousPhase(rawValue: rawPhase) else { continue }
            let exp = o.expiresDay.safeOptionalInt ?? (day + 1)
            if exp < day { continue }
            out.append(JointTaskForce(
                id: id,
                nationId: nationId,
                kind: kind,
                targetProvinceId: targetPid,
                embarkProvinceId: o.embarkProvId.optionalString,
                seaComponent: o.seaComp.safeOptionalInt ?? -1,
                phase: phase,
                requiresAirSupport: o.requiresAir.isTruthy,
                createdDay: o.createdDay.safeOptionalInt ?? day,
                expiresDay: exp
            ))
        }
        return out
    }
}
