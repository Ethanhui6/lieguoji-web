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
        releaseInvalidPortOrders(r, soa: soa, space: space)
        guard soa.warCount > 0 else {
            if !r.regimes.taskForces.isNull && r.regimes.taskForces.objectCount > 0 {
                r.regimes.taskForces = .object()
            }
            if !r.regimes.airRequests.isNull && r.regimes.airRequests.objectCount > 0 {
                r.regimes.airRequests = .object()
            }
            if !r.regimes.portStaging.isNull && r.regimes.portStaging.objectCount > 0 {
                r.regimes.portStaging = .object()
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
        // 同一轮片内轮换起始国家。已评估但暂无目标的空表不能每天占用首次调度名额。
        let count = max(1, soa.nationCount)
        let cycle = (max(0, day) / mod) % count
        let stride = ((cap % count) * (mod % count)) % count
        let start = cycle * stride % count
        for offset in 0..<soa.nationCount {
            if budget == 0 { break }
            let ni = (start + offset) % count
            guard soa.hasAnyWar[ni] != 0, soa.nationProvCount[ni] > 0 else { continue }
            let nid = soa.nationIds[ni]
            guard nid != r.regimes.playerNationId.optionalString else { continue }
            let prev = r.regimes.taskForces[nid]
            let needsBootstrap = prev.isNull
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

    private static func manualIDs(_ r: JS) -> Set<String> {
        var ids = Set(r.voyages.manualArmies.asArray.map(\.asString))
        if !r.regimes.manualArmies.isNull { ids.formUnion(r.regimes.manualArmies.objectKeys) }
        return ids
    }

    /// 仅识别已经易主而陆地尚未易主的港口。与原有前进港判定使用同一控制度下限。
    static func heldHarbour(_ r: JS, _ pid: String, by nation: String, soa: WorldSoA) -> Bool {
        guard let pi = soa.provIndex[pid], let ni = soa.nationIndex[nation],
              !r.portControl.isNull, !r.portControl.ports.isNull else { return false }
        let owner = Int(soa.provController[pi])
        let pc = r.portControl.ports[pid]
        return owner >= 0 && owner != ni && soa.isAtWar(ni, owner)
            && pc.occupierId.optionalString == nation && (pc.value.optionalNumber ?? 0) >= 15
    }

    /// Validate the same water component at both ends. The land may be friendly
    /// by treaty. A port occupied by an enemy cannot remain an embarkation point.
    static func canEmbark(_ r: JS, from pid: String, by nation: String, component: Int,
                          soa: WorldSoA, sea: Naval.Sea, bridge: ForceBridge) -> Bool {
        guard component >= 0, let pi = soa.provIndex[pid], let ni = soa.nationIndex[nation],
              sea.ports.contains(where: { $0.provinceId == pid && sea.component($0.node) == component }),
              PortSlotSystem.isProvinceCoastal(provinceIndex: pi, seaComponent: component, bridge: bridge, sea: sea)
        else { return false }
        let ci = Int(soa.provController[pi])
        guard soa.hasAccess(ni, ci), soa.nationIds.indices.contains(ci) else { return false }
        let owner = soa.nationIds[ci]
        let pc = r.portControl.ports[pid]
        guard !pc.isNull, soa.hasAccess(nation, pc.occupierId.optionalString ?? owner) else { return false }
        return !MaritimeWarfare.isPortBlockaded(r, provinceId: pid, landOwner: owner)
    }

    /// 只撤销自己创建的后续任务，绝不删除随后由玩家、事件或另一任务接管的指令。
    static func releaseInvalidPortOrders(_ r: JS, soa: WorldSoA, space: [Armies.Located]) {
        defer { reconcilePassages(r) }
        let orders = r.regimes.campaignOrders
        guard !orders.isNull, orders.objectCount > 0 else { return }
        let tracked = orders.objectEntries.filter { $0.1.capturedHarbour.isTruthy }
        guard !tracked.isEmpty else { return }
        let manual = manualIDs(r)
        let player = r.regimes.playerNationId.optionalString
        let live = Set(space.lazy.filter { $0.army.fieldNumber("troops") > 0 && $0.army.fieldString("status") != "destroyed" }
            .map { $0.army.fieldString("id") })
        for (aid, order) in tracked {
            let nation = order.issuedBy.optionalString ?? ""
            let pid = order.targetId.optionalString ?? ""
            let lock = r.regimes.cmdLock[aid]
            let day = r.world.day.asInt
            if live.contains(aid), !manual.contains(aid), nation != player,
               (order.untilDay.safeOptionalInt ?? -1) >= day,
               heldHarbour(r, pid, by: nation, soa: soa) {
                // 长途航程可能远超原来的 14 日。仅当原承诺仍有效且同一条路确有进展时顺延。
                let record = r.armyPositions.records[aid]
                if record.fieldString("status") == "moving", let pi = soa.provIndex[pid],
                   lock.t.safeOptionalInt == pi, lock.a.safeOptionalInt == UnifiedMilitaryDirector.OrderAuthority.operational.rawValue,
                   (lock.u.safeOptionalInt ?? -1) >= day, let bridge = Armies.bridge,
                   let end = bridge.travel(record).nodes.last, bridge.graph.provinces.indices.contains(end),
                   Int(bridge.graph.provinces[end]) == pi {
                    let leg = record.fieldInt("leg"), offset = record.fieldNumber("offset")
                    let oldLeg = order.portLeg.safeOptionalInt ?? 0
                    if leg > oldLeg || (leg == oldLeg && offset > (order.portOffset.optionalNumber ?? 0)) {
                        order.portLeg = JS(leg)
                        order.portOffset = JS(offset)
                        lock.u = JS(day + 14)
                        order.untilDay = JS(day + 24)
                    }
                }
                continue
            }
            orders.delete(aid)
            if !manual.contains(aid), nation != player,
               let pi = soa.provIndex[pid], lock.t.safeOptionalInt == pi,
               lock.a.safeOptionalInt == UnifiedMilitaryDirector.OrderAuthority.operational.rawValue {
                UnifiedMilitaryDirector.clearCommitment(r, armyId: aid)
            }
        }
    }

    // A manual order can remove the campaign record before this tick.
    // Revoke only links signed with the obsolete passage identifier.
    static func validPassage(_ r: JS, _ nation: String, _ aid: String, _ passage: String, _ target: String) -> Bool {
        let co = r.regimes.campaignOrders[aid]
        return co.capturedHarbour.isTruthy && co.issuedBy.optionalString == nation
            && co.targetId.optionalString == target && co.passage.id.optionalString == passage
            && co.passage.armyId.optionalString == aid && co.passage.targetProvId.optionalString == target
    }

    /// The player now owns the column. Remove only its signed automatic order,
    /// never the current travel record, a replacement escort or the unit itself.
    static func releasePassageOnTakeover(_ r: JS, armyID: String, replacedTravel: Bool = false) {
        CarrierTransit.takeOver(r, armyID, replacedTravel: replacedTravel)
        if !r.regimes.isNull && !r.regimes.portStaging.isNull {
            r.regimes.portStaging.delete(armyID)
        }
        let order = r.regimes.campaignOrders[armyID]
        guard order.capturedHarbour.isTruthy, order.passage.id.optionalString != nil,
              order.passage.armyId.optionalString == armyID else { return }
        r.regimes.campaignOrders.delete(armyID)
        reconcilePassages(r)
    }

    private static func reconcilePassages(_ r: JS) {
        guard (r.regimes.passageSerial.safeOptionalInt ?? 0) > 0 else { return }
        for (nation, tasks) in r.regimes.taskForces.objectEntries {
            for tf in tasks.asArray where tf.capturedHarbour.isTruthy {
                guard let old = tf.passageId.optionalString,
                      !validPassage(r, nation, tf.fieldString("armyId"), old, tf.fieldString("targetProvId")) else { continue }
                tf.delete("passageId")
                tf.delete("armyId")
                tf.phase = JS(AmphibiousPhase.staging.rawValue)
                tf.waiting = JS("原航次已终止，等待复查")
            }
        }
        for (nation, queue) in r.regimes.navalEscortRequests.objectEntries {
            guard let items = queue.optionalArray else { continue }
            let remaining = items.filter { request in
                guard request.capturedHarbour.isTruthy, let old = request.passageId.optionalString else { return true }
                return validPassage(r, nation, request.fieldString("passageArmyId"), old, request.fieldString("targetProvId"))
            }
            if remaining.count != items.count { r.regimes.navalEscortRequests[nation] = .array(remaining) }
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
    }

    private static func buildDayShared(_ r: JS, soa: WorldSoA, space: [Armies.Located]) -> DayShared {
        let manualSet = manualIDs(r)
        let sea = Naval.sea
        let bridge = Armies.bridge

        var landArmiesByNation = [String: [Armies.Located]]()
        for v in space where v.army.fieldNumber("troops") > 0 && v.army.fieldString("status") != "destroyed" {
            let nid = v.army.fieldString("nationId")
            if v.province != nil {
                let aid = v.army.fieldString("id")
                let st = v.army.fieldString("status")
                if st != "fighting" && st != "retreating" && !manualSet.contains(aid) {
                    landArmiesByNation[nid, default: []].append(v)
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
            landArmiesByNation: landArmiesByNation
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
        guard nationId != r.regimes.playerNationId.optionalString else { return }
        let prof = AIProfile.evaluate(r, nationId: nationId, soa: soa)
        let plan = StrategicAI.currentPlan(r, nationId: nationId)
            ?? StrategicAI.evaluateNation(r, nationId: nationId, nationIdx: nationIdx, soa: soa, day: day)
        let era = HistoricalEra.current(r)
        let airEnabled = AirForceKernel.isAirWarfareEnabled(era: era)
        let sea = Naval.sea
        let bridge = Armies.bridge
        let geo = bridge.map { ArmyOrders.geography(r, $0) }
        let manualSet = shared?.manualSet ?? manualIDs(r)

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
        // 战略计划可能早于夺港。直接读本日控制权，按稳定编号去重，复用同一条调度链。
        var held = [String: Int]()
        if let sea, !r.portControl.isNull {
            for port in sea.ports {
                let pid = port.provinceId
                guard r.portControl.ports[pid].occupierId.optionalString == nationId,
                      heldHarbour(r, pid, by: nationId, soa: soa) else { continue }
                let comp = sea.component(port.node)
                if comp >= 0 { held[pid] = comp }
            }
        }
        let tasks = held.keys.sorted() + plan.primaryTargets.filter { held[$0] == nil }
        let previousPorts: Set<String> = Set(prevTF.asArray.compactMap { item in
            item.capturedHarbour.isTruthy ? item.targetProvId.optionalString : nil
        })
        let orders = r.regimes.campaignOrders
        var pending = [String: Armies.Located]()
        if !orders.isNull {
            for v in space where v.army.fieldString("nationId") == nationId {
                let aid = v.army.fieldString("id")
                let order = orders[aid]
                guard !manualSet.contains(aid), order.amphibious.isTruthy,
                      let target = order.targetId.optionalString, (order.untilDay.safeOptionalInt ?? -1) >= day,
                      v.army.fieldNumber("troops") > 0, v.army.fieldString("status") != "destroyed" else { continue }
                guard v.army.fieldString("status") != "retreating",
                      r.armyPositions.records[aid] === v.travel else { continue }
                if CarrierTransit.inService(r, aid) ||
                    (v.travel.fieldString("status") != "moving" && v.province?.fieldString("id") == target) {
                    pending[target] = v
                } else if v.travel.fieldString("status") == "moving", let bridge, let q = soa.provIndex[target],
                          let cell = bridge.graph.targetCell(province: q), bridge.travel(v.travel).nodes.last == cell {
                    pending[target] = v
                }
            }
        }
        myLandArmies.removeAll { v in
            let aid = v.army.fieldString("id")
            return r.armyPositions.records[aid] !== v.travel ||
                !["arrived", "halted"].contains(v.travel.fieldString("status")) ||
                ArmyOrders.isRestingOrGathering(r, here: v, soa: soa) ||
                !ArmyOrders.availableForOperation(r, id: aid, day: day, manual: manualSet)
        }
        let tfArray = JS.array()
        let airReqArr = JS.array()
        let minExpTroops = AIConfig.current.autoMerge.minExpeditionaryArmyTroops
        let seaCap = MaritimeWarfare.seaTransportCapacity(r, nation: nationId)
        var inUseSea = MaritimeWarfare.activeSeaTransports(r, nation: nationId)
        var assignedArmyIds = Set<String>()

        for (idx, targetPid) in tasks.enumerated() {
            guard let tIdx = soa.provIndex[targetPid] else { continue }
            let tCtrlIdx = Int(soa.provController[tIdx])
            guard tCtrlIdx >= 0 && soa.isAtWar(nationIdx, tCtrlIdx) else { continue }
            let targetFeat = geo?.provinceFeature[targetPid] ?? -1
            let heldComp = held[targetPid]
            if heldComp == nil && previousPorts.contains(targetPid) { continue }
            let isCrossSea = heldComp != nil || (targetFeat >= 0 && !myFeatures.isEmpty && !myFeatures.contains(targetFeat))

            if isCrossSea, let sea, let bridge {
                // 查找连通该敌岛（含无港敌岛！）的海域分量与最近安全出发港
                var matchedComp: Int = -1
                var bestEmbark: Naval.Port? = nil
                let tx = soa.provCenterX[tIdx], ty = soa.provCenterY[tIdx]
                let noExit = heldComp.map {
                    !PortSlotSystem.isProvinceCoastal(provinceIndex: tIdx, seaComponent: $0, bridge: bridge, sea: sea)
                } ?? false
                for comp in embarkByComp.keys.sorted() {
                    if let heldComp, comp != heldComp { continue }
                    guard PortSlotSystem.isProvinceCoastal(provinceIndex: tIdx, seaComponent: comp, bridge: bridge, sea: sea) else { continue }
                    guard let choices = embarkByComp[comp] else { continue }
                    let ports = heldComp == nil ? choices : choices.filter { p in
                        guard let origin = geo?.provinceFeature[p.provinceId], origin >= 0,
                              canEmbark(r, from: p.provinceId, by: nationId, component: comp,
                                        soa: soa, sea: sea, bridge: bridge) else { return false }
                        return origin != targetFeat && (myFeatures.isEmpty || myFeatures.contains(origin) || pending[targetPid] != nil)
                    }
                    guard !ports.isEmpty else { continue }
                    matchedComp = comp
                    bestEmbark = ports.min { a, b in
                        let da = jsHypot(a.center.x - tx, a.center.y - ty)
                        let db = jsHypot(b.center.x - tx, b.center.y - ty)
                        return da != db ? da < db : Collate.less(a.provinceId, b.provinceId)
                    }
                    break
                }
                guard matchedComp >= 0, let embarkPort = bestEmbark else {
                    if let heldComp {
                        let tf = JS.object()
                        tf.id = JS("tf_\(nationId)_\(targetPid)")
                        tf.kind = JS(TaskForceKind.amphibiousAssault.rawValue)
                        tf.targetProvId = JS(targetPid)
                        tf.seaComp = JS(heldComp)
                        tf.phase = JS(AmphibiousPhase.staging.rawValue)
                        tf.createdDay = JS(prevCreatedByTarget[targetPid] ?? day)
                        tf.expiresDay = JS(day + 24)
                        tf.waiting = JS(noExit ? "港区与陆地没有相连的出口" : "暂无可用出发港")
                        tf.capturedHarbour = JS(true)
                        tfArray.push(tf)
                    }
                    continue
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
                let underway = pending[targetPid]
                let originFeature = geo?.provinceFeature[embarkPort.provinceId]
                let eligible = heldComp == nil ? myLandArmies : myLandArmies.filter { v in
                    guard let geo, geo.cellFeature.indices.contains(v.cell), let originFeature else { return false }
                    return geo.cellFeature[v.cell] == originFeature && v.army.fieldString("status") == "idle"
                }

                // 寻找足够兵力（>= minExpeditionaryArmyTroops）的待命陆军；优先挑已在出发港就位的整编军团
                let embarkIdx = soa.provIndex[embarkPort.provinceId] ?? -1
                var phase: AmphibiousPhase = seaReady ? .staging : .securingSea
                let strongArmy = eligible.first { v in
                    let aid = v.army.fieldString("id")
                    return !assignedArmyIds.contains(aid)
                        && v.army.fieldNumber("troops") >= minExpTroops
                        && v.province?.fieldString("id") == embarkPort.provinceId
                } ?? eligible.first { v in
                    let aid = v.army.fieldString("id")
                    return !assignedArmyIds.contains(aid) && v.army.fieldNumber("troops") >= minExpTroops
                }
                // A captured harbour is an opportunity, not a convoy. Request escort
                // only for a live crossing or a deployable, transportable column.
                let needsCover = heldComp == nil || underway != nil ||
                    (strongArmy != nil && inUseSea < seaCap && Regimes.rule(r, "seaTransport") > 0)
                if needsCover {
                    Naval.enqueueEscortRequest(
                        r, nation: nationId, embarkProvId: embarkPort.provinceId, targetProvId: targetPid,
                        seaComp: matchedComp, priority: idx == 0 ? 5 : 4, capturedHarbour: heldComp != nil
                    )
                } else if !r.regimes.navalEscortRequests[nationId].isNull {
                    let old = Naval.activeEscortRequests(r, nation: nationId)
                    r.regimes.navalEscortRequests[nationId] = .array(old.filter {
                        !$0.capturedHarbour.isTruthy || $0.targetProvId.optionalString != targetPid
                    })
                }
                // 近现代航空时代：呼叫空军争夺登陆点制空权并执行对海/对地支援
                let wantsAir = needsCover && airEnabled && (prof.traits.airSuperiority >= 0.12 || prof.coordinationLevel >= 0.55)
                if wantsAir {
                    let req = JS.object()
                    req.targetProvId = JS(targetPid)
                    req.seaComp = JS(matchedComp)
                    req.kind = JS("amphibious_cover")
                    req.day = JS(day)
                    airReqArr.push(req)
                }

                var assignedID: String?
                var waiting: String?
                if let underway {
                    // Only this operation's column can put it at sea. A unit
                    // heading toward a harbour is still assembling on land.
                    let aid = underway.army.fieldString("id")
                    assignedID = aid
                    let departure = orders[aid].passage.embarkProvId.optionalString ?? embarkPort.provinceId
                    if let whereNow = underway.province?.fieldString("id") {
                        phase = whereNow == targetPid ? .landing : (whereNow == departure ? .embarking : .staging)
                    } else {
                        phase = .crossing
                    }
                } else if heldComp != nil && (inUseSea >= seaCap || Regimes.rule(r, "seaTransport") <= 0) {
                    waiting = "等待可用运力"
                    phase = .staging
                } else if let strong = strongArmy {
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
                        if heldComp != nil {
                            co.capturedHarbour = JS(true)
                            co.issuedBy = JS(nationId)
                        }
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
                            soa: soa,
                            reason: heldComp != nil ? "前方港口已受我方控制，奉命渡海接应。" : "奉命经出发港渡海，前往对岸的战役目标。",
                            assignment: "attacking",
                            landingSea: matchedComp
                        ) {
                            if !r.regimes.portStaging.isNull { r.regimes.portStaging.delete(aid) }
                            r.regimes.campaignOrders[aid] = co
                            if heldComp != nil {
                                recordPassage(r, order: co, army: aid, embark: embarkPort, target: targetPid,
                                              component: matchedComp, bridge: bridge, sea: sea, soa: soa)
                            }
                            assignedArmyIds.insert(aid)
                            inUseSea += 1
                            assignedID = aid
                            let departure = co.passage.embarkProvId.optionalString ?? embarkPort.provinceId
                            phase = strong.province?.fieldString("id") == departure ? .embarking : .staging
                        } else {
                            waiting = "航程尚未获准"
                            phase = .staging
                        }
                    } else if embarkIdx >= 0 && !atEmbarkPort {
                        // 先集结到出发港编组并同步等护航清剿航道，杜绝散兵绕远下海裸奔。
                        let accepted = UnifiedMilitaryDirector.issueCoordinated(
                            r,
                            armyId: aid,
                            nationIdx: nationIdx,
                            targetProvinceIdx: embarkIdx,
                            retreat: false,
                            authority: .operational,
                            score: 72.0,
                            commitDays: 8,
                            space: space,
                            here: strong,
                            soa: soa,
                            reason: "先到出发港集结，准备渡海。",
                            assignment: "staging"
                        )
                        if accepted {
                            if r.regimes.portStaging.isNull { r.regimes.portStaging = .object() }
                            let ps = JS.object()
                            ps.port = JS(embarkPort.provinceId)
                            ps.target = JS(targetPid)
                            ps.untilDay = JS(day + 10)
                            r.regimes.portStaging[aid] = ps
                            assignedArmyIds.insert(aid)
                        } else { waiting = "等待可用路线" }
                        phase = .staging
                    } else if !seaReady {
                        if atEmbarkPort {
                            if r.regimes.portStaging.isNull { r.regimes.portStaging = .object() }
                            let ps = JS.object()
                            ps.port = JS(embarkPort.provinceId)
                            ps.target = JS(targetPid)
                            ps.untilDay = JS(day + 10)
                            r.regimes.portStaging[aid] = ps
                            assignedArmyIds.insert(aid)
                        }
                        phase = .securingSea
                    }
                } else if embarkIdx >= 0 {
                    // 只有碎小陆军：先召集至少 2 支到出发港合编成整编师团再登船！
                    phase = .staging
                    waiting = eligible.isEmpty ? "等待可派军团" : "等待军团整编"
                    var rallied = 0
                    for v in eligible where rallied < 3 {
                        let aid = v.army.fieldString("id")
                        guard !assignedArmyIds.contains(aid) else { continue }
                        if v.province?.fieldString("id") != embarkPort.provinceId {
                            guard UnifiedMilitaryDirector.issueCoordinated(
                                r,
                                armyId: aid,
                                nationIdx: nationIdx,
                                targetProvinceIdx: embarkIdx,
                                retreat: false,
                                authority: .operational,
                                score: 66.0,
                                commitDays: 8,
                                space: space,
                                here: v,
                                soa: soa,
                                reason: "先到出发港与友军会合，等待整编。",
                                assignment: "staging"
                            ) else { continue }
                        }
                        if r.regimes.portStaging.isNull { r.regimes.portStaging = .object() }
                        let ps = JS.object()
                        ps.port = JS(embarkPort.provinceId)
                        ps.target = JS(targetPid)
                        ps.untilDay = JS(day + 10)
                        r.regimes.portStaging[aid] = ps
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
                if heldComp != nil { tf.capturedHarbour = JS(true) }
                if let assignedID {
                    tf.armyId = JS(assignedID)
                    if let passage = r.regimes.campaignOrders[assignedID].passage.id.optionalString {
                        tf.passageId = JS(passage)
                        if heldComp != nil, let request = r.regimes.navalEscortRequests[nationId].asArray.first(where: {
                            $0.capturedHarbour.isTruthy && $0.seaComp.safeOptionalInt == matchedComp &&
                            $0.targetProvId.optionalString == targetPid && $0.embarkProvId.optionalString == embarkPort.provinceId
                        }) {
                            request.passageId = JS(passage)
                            request.passageArmyId = JS(assignedID)
                        }
                    }
                }
                if let waiting { tf.waiting = JS(waiting) }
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

    /// Bind the accepted crossing to its order, without copying a unit into cargo
    /// or inventing a carrier. Retrying a live order or restoring a save keeps the ID.
    static func recordPassage(_ r: JS, order: JS, army: String, embark: Naval.Port, target: String,
                              component: Int, bridge: ForceBridge, sea: Naval.Sea, soa: WorldSoA) {
        guard order.passage.isNull, let targetIdx = soa.provIndex[target] else { return }
        let path = bridge.travel(r.armyPositions.records[army]).nodes
        let g = bridge.graph
        guard let last = path.last, g.provinces.indices.contains(last), Int(g.provinces[last]) == targetIdx,
              let first = path.firstIndex(where: g.isSea), first > 0,
              g.faces.indices.contains(path[first]), sea.component(Int(g.faces[path[first]])) == component,
              g.provinces.indices.contains(path[first - 1]) else { return }
        let pi = Int(g.provinces[path[first - 1]])
        guard soa.provIds.indices.contains(pi) else { return }
        let origin = soa.provIds[pi]
        let seq = max(0, r.regimes.passageSerial.safeOptionalInt ?? 0)
        guard seq < Int.max else { return }
        r.regimes.passageSerial = JS(seq + 1)
        let claim = JS.object()
        claim.id = JS("passage-\(seq + 1)")
        claim.armyId = JS(army)
        claim.createdTick = r.clock.tick.clone()
        claim.seaComp = JS(component)
        claim.plannedPortId = JS(embark.id)
        claim.embarkProvId = JS(origin)
        claim.targetProvId = JS(target)
        // Multiple ports can share a province. Never label a particular berth
        // as used unless the route actually passed through its water cell.
        let end = path.last(where: g.isSea)
        for port in sea.ports where port.provinceId == origin || port.provinceId == target {
            guard let cell = g.cell(id: port.node * 2 + 1) else { continue }
            if cell == path[first], port.provinceId == origin { claim.embarkPortId = JS(port.id) }
            if cell == end, port.provinceId == target { claim.targetPortId = JS(port.id) }
        }
        order.passage = claim
        CarrierTransit.register(r,claim,nation:order.fieldString("issuedBy"))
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
            if o.capturedHarbour.isTruthy {
                guard nationId != r.regimes.playerNationId.optionalString,
                      heldHarbour(r, targetPid, by: nationId, soa: WorldSoA.shared(for: r)) else { continue }
            }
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
