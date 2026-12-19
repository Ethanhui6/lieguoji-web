import Foundation

/// v39.1.9 确定性防卡死看门狗（AI Watchdog，仅 App 模式生效，100% 确定性）：
/// 1. 单位级监控（每 2 日）：检测战争中长期无位移、连续寻路失败或长期滞海撤退的陆军/舰队，自动释放槽位锁、
///    投影合法水域坐标、强制触发碎团合编并归零冷却以重新规划；
/// 2. 国家/战区级监控（每 10 日）：检测长期宣战却零交战/零攻城/零进展的僵死国家，清理僵尸任务包并强制 L1/L2 重算！
public enum AIWatchdog {

    public struct RecoveryReport: Equatable, Sendable {
        public var unstuckArmies: Int = 0
        public var unstuckFleets: Int = 0
        public var forcedMerges: Int = 0
        public var replannedNations: Int = 0
    }

    /// 只保护未过期、军令和航次双向一致的岸上候船。港权、运力和接管仍由接驳流程逐日复核。
    static func waitingForCarrier(_ r: JS, id: String, nation: String, day: Int) -> Bool {
        guard CarrierTransit.inService(r, id) else { return false }
        let p = r.regimes.passages[id]
        guard !p.loaded.isTruthy, p.armyId.optionalString == id, p.nation.optionalString == nation,
              let stage = p.stage.optionalString, stage == "waiting" || stage == "meeting",
              let ticket = p.id.optionalString, !ticket.isEmpty,
              let target = p.targetProvId.optionalString, !target.isEmpty,
              let until = r.regimes.campaignOrders[id].untilDay.safeOptionalInt,
              until >= day, until - day <= 24 else { return false }
        return OperationalAI.validPassage(r, nation, id, ticket, target)
    }

    @discardableResult
    public static func dailyTick(_ r: JS, soa: WorldSoA, space: [Armies.Located]) -> RecoveryReport {
        var report = RecoveryReport()
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return report }
        guard soa.warCount > 0 else { return report }

        let day = r.world.day.asInt
        let cfg = AIConfig.current.watchdog
        if r.regimes.watchdog.isNull {
            let wd = JS.object()
            wd.units = .object()
            wd.nations = .object()
            r.regimes.watchdog = wd
        }
        let unitsBook = r.regimes.watchdog.units
        let nationsBook = r.regimes.watchdog.nations

        // 1. 单位级防卡死扫描（默认每 2 日）
        if day % max(1, cfg.unitCheckCadenceDays) == 0, let bridge = Armies.bridge {
            let g = bridge.graph
            let mapScale = max(0.25, r.scale.optionalNumber ?? 1.0)
            let moveEps = 1.5 * mapScale
            let nowTick = r.clock.tick.asNumber
            let manualArmies = r.voyages.manualArmies.length == 0 ? Set<String>() : Set(r.voyages.manualArmies.asArray.map(\.asString))
            let manualFleets = r.voyages.manualFleets.length == 0 ? Set<String>() : Set(r.voyages.manualFleets.asArray.map(\.asString))

            var needArmyMerge = false
            var needFleetMerge = false
            var liveUnitKeys = Set<String>()

            // 1a) 陆军与登船运输队监控
            for v in space {
                let a = v.army
                let id = a.fieldString("id")
                let nid = a.fieldString("nationId")
                guard a.troops.asNumber > 0, a.fieldString("status") != "destroyed",
                      !manualArmies.contains(id),
                      let ni = soa.nationIndex[nid], soa.hasAnyWar[ni] != 0 else { continue }
                let key = "a:\(id)"
                liveUnitKeys.insert(key)

                let st = a.fieldString("status")
                let row = r.armyAutonomy.armies[id]
                if st == "fighting" {
                    MarchProgress.forgetOrders(row)
                    unitsBook.delete(key)
                    if let rec = nationProgressRecord(nationsBook, nid: nid, defaultDay: day) { rec.lastProgressDay = JS(day) }
                    continue
                }
                let travel = bridge.travel(v.travel)
                let pt = g.location(travel).point
                let prev = unitsBook[key]
                let isAtSea = (v.province == nil)
                var stuckDays = 0
                var seaRetreatDays = 0
                if !prev.isNull {
                    let px = prev.x.optionalNumber ?? pt.x
                    let py = prev.y.optionalNumber ?? pt.y
                    let moved = jsHypot(pt.x - px, pt.y - py) > moveEps
                    let prevDay = prev.day.safeOptionalInt ?? day
                    let delta = max(1, day - prevDay)
                    stuckDays = moved ? 0 : ((prev.stuckDays.safeOptionalInt ?? 0) + delta)
                    seaRetreatDays = (isAtSea && st == "retreating") ? ((prev.seaRetreatDays.safeOptionalInt ?? 0) + delta) : 0
                }
                let rec = prev.isNull ? JS.object() : prev
                let progress = MarchProgress.sample(rec, travel: travel, cell: v.cell, day: day)
                // A garrison at its post and an active reorganisation do not need a new route.
                let standing = !isAtSea && st == "idle" && (travel.status == .arrived || travel.status == .halted)
                let portStage = !r.regimes.portStaging.isNull ? r.regimes.portStaging[id] : JS.null
                let atPortStaging = standing && !portStage.isNull
                    && (portStage.untilDay.safeOptionalInt ?? -1) >= day
                    && portStage.port.optionalString == v.province?.fieldString("id")
                let atPost = standing && ((row.fieldString("decision") == "guarding" || row.fieldString("decision") == "staging")
                    && row.optFieldString("targetId") == v.province?.fieldString("id")
                    && v.province?.fieldString("controller") == nid || atPortStaging)
                if progress.advancing || atPost || !r.reorganization.active[id].isNull {
                    stuckDays = 0
                }
                rec.x = JS.num(pt.x); rec.y = JS.num(pt.y); rec.day = JS.int(day)
                rec.stuckDays = JS.int(stuckDays); rec.seaRetreatDays = JS.int(seaRetreatDays)
                if prev.isNull { unitsBook[key] = rec }

                let genuinelyStuck = (stuckDays >= cfg.unitStuckDaysThreshold)
                    || (seaRetreatDays >= cfg.seaRetreatMaxDays)
                    || (isAtSea && a.troops.asNumber < AIConfig.current.autoMerge.seaTinyTransportTroops && stuckDays >= 4)
                    || (!isAtSea && st != "retreating" && r.reorganization.active[id].isNull && progress.overdue)
                let cyclingOnly = !genuinelyStuck && !isAtSea && st != "retreating"
                    && r.reorganization.active[id].isNull && progress.cycling

                if cyclingOnly {
                    // 检测到往返徘徊但未卡死：不再清空锁放回同一套振荡逻辑，而是锁定当前有效目标强制走完！
                    if travel.status == .moving, let endCell = travel.nodes.last, g.provinces.indices.contains(endCell) {
                        let endProv = Int(g.provinces[endCell])
                        if endProv >= 0 && endProv < soa.provinceCount {
                            UnifiedMilitaryDirector.recordCommitment(
                                r, armyId: id, targetProvinceIdx: endProv,
                                authority: .operational, score: 75.0, commitDays: 8, day: day
                            )
                            if !r.armyAutonomy.isNull && !r.armyAutonomy.armies[id].isNull {
                                r.armyAutonomy.armies[id].loopUntil = JS.int(day + 8)
                            }
                            rec.delete("routeCells")
                            report.unstuckArmies += 1
                            continue
                        }
                    }
                }

                if genuinelyStuck || cyclingOnly {
                    if standing && waitingForCarrier(r, id: id, nation: nid, day: day) {
                        rec.stuckDays = JS(0)
                        continue
                    }
                    // 解除僵死撤退/战役锁/冷却，并标记需要碎团合编
                    if isAtSea && st == "retreating" { a.status = JS.str("idle") }
                    UnifiedMilitaryDirector.clearCommitment(r, armyId: id)
                    if !r.regimes.campaignOrders.isNull { r.regimes.campaignOrders.delete(id) }
                    if !r.regimes.portStaging.isNull { r.regimes.portStaging.delete(id) }
                    if !r.regimes.mergingInto.isNull { r.regimes.mergingInto.delete(id) }
                    if !r.armyAutonomy.isNull && !r.armyAutonomy.armies[id].isNull {
                        let aRow = r.armyAutonomy.armies[id]
                        aRow.nextTick = JS(nowTick)
                        aRow.stateLockUntilTick = JS(nowTick)
                        aRow.targetId = .null
                    }
                    // Restart the observation period after intervention, never trigger every scan.
                    rec.delete("routeEnd")
                    rec.stuckDays = JS(0); rec.seaRetreatDays = JS(0)
                    needArmyMerge = true
                    report.unstuckArmies += 1
                }
            }

            // 1b) 海军舰队监控
            if let sea = Naval.sea {
                for fl in Naval.fleets(r) where fl.status.asString != "lost" && fl.ships.asInt > 0 {
                    let id = fl.id.asString
                    let nid = fl.nationId.asString
                    guard !manualFleets.contains(id), fl.patrol.asBool,
                          let ni = soa.nationIndex[nid], soa.hasAnyWar[ni] != 0 else { continue }
                    let key = "f:\(id)"
                    liveUnitKeys.insert(key)

                    let trRec = r.fleetPositions.records[id]
                    guard !trRec.isNull else { continue }
                    let loc = g.location(bridge.travel(trRec))
                    let pt = loc.point
                    let prev = unitsBook[key]
                    var stuckDays = 0
                    if !prev.isNull {
                        let px = prev.x.optionalNumber ?? pt.x
                        let py = prev.y.optionalNumber ?? pt.y
                        let moved = jsHypot(pt.x - px, pt.y - py) > moveEps
                        let prevDay = prev.day.safeOptionalInt ?? day
                        let delta = max(1, day - prevDay)
                        stuckDays = moved ? 0 : ((prev.stuckDays.safeOptionalInt ?? 0) + delta)
                    }
                    let rec = prev.isNull ? JS.object() : prev
                    rec.x = JS.num(pt.x); rec.y = JS.num(pt.y); rec.day = JS.int(day); rec.stuckDays = JS.int(stuckDays)
                    if prev.isNull { unitsBook[key] = rec }

                    // 若舰队不在维修补给且在战时连续卡住 ≥ threshold 天，释放状态锁与旧槽位，强制重规划
                    let fRow = r.navalAutonomy.isNull ? JS.null : r.navalAutonomy.fleets[id]
                    let isRefitting = !fRow.isNull && fRow.activeGoalKind.optionalString == "resupply"
                    if !isRefitting && stuckDays >= cfg.unitStuckDaysThreshold {
                        if !fRow.isNull {
                            fRow.nextTick = JS(nowTick)
                            fRow.stateLockUntilTick = JS(nowTick)
                            fRow.activeGoalKind = .null
                            fRow.activeScore = JS(0)
                            fRow.assignedCell = .null
                            fRow.assignedPortId = .null
                        }
                        if !r.portControl.isNull && !r.portControl.fleets[id].isNull {
                            r.portControl.fleets[id].targetId = .null
                        }
                        // 合法坐标检查：若当前格意外非水域，自动投影回最近合法海格
                        if !g.isSea(loc.cell) {
                            let face = g.faces.indices.contains(loc.cell) ? Int(g.faces[loc.cell]) : -1
                            let comp = max(0, sea.component(face))
                            if let projected = PortSlotSystem.projectToNearestSeaCell(point: pt, seaComponent: comp, bridge: bridge, sea: sea) {
                                let t = JS.object()
                                t.version = JS(2); t.armyId = JS(id)
                                t.origin = ForceBridge.json(projected.point)
                                t.destination = ForceBridge.json(projected.point)
                                t.nodes = .array([JS(Int(g.ids[projected.cell]))])
                                t.leg = JS(0); t.offset = JS(0); t.crossed = JS(false); t.status = JS("arrived")
                                r.fleetPositions.records[id] = t
                                RunWindow.noteTravelRecordMutation()
                            }
                        }
                        rec.stuckDays = JS(0)
                        needFleetMerge = true
                        report.unstuckFleets += 1
                    }
                }
            }

            // 清理已亡失单位记录，保持存档精简
            for k in unitsBook.objectKeys where !liveUnitKeys.contains(k) {
                unitsBook.delete(k)
            }
            if needArmyMerge {
                report.forcedMerges += Armies.consolidateCorps(r, force: false, existingSpace: space)
            }
            if needFleetMerge {
                report.forcedMerges += Naval.consolidateFleets(r)
            }
        }

        // 2. 国家/战区级防僵死监控（默认每 10 日）
        if day % max(1, cfg.nationCheckCadenceDays) == 0 {
            var activeCombatNations = Set<String>()
            for sg in r.occupation.sieges.asArray {
                if let att = sg.attacker.optionalString { activeCombatNations.insert(att) }
            }
            for v in space where v.army.fieldString("status") == "fighting" {
                activeCombatNations.insert(v.army.fieldString("nationId"))
            }

            for ni in 0..<soa.nationCount where soa.hasAnyWar[ni] != 0 && soa.nationProvCount[ni] > 0 {
                let nid = soa.nationIds[ni]
                guard let nRec = nationProgressRecord(nationsBook, nid: nid, defaultDay: day) else { continue }
                if activeCombatNations.contains(nid) {
                    nRec.lastProgressDay = JS(day)
                    continue
                }
                let lastProg = nRec.lastProgressDay.safeOptionalInt ?? day
                if day - lastProg >= cfg.nationWarStallDays {
                    // 清空僵尸任务包，强制立即重跑 L1 战略 + L2 战役规划！
                    if !r.regimes.taskForces.isNull { r.regimes.taskForces.delete(nid) }
                    if !r.regimes.strategicPlans.isNull && !r.regimes.strategicPlans[nid].isNull {
                        r.regimes.strategicPlans[nid].forceReplan = JS(true)
                    }
                    StrategicAI.dailyTick(r, soa: soa, forceNation: nid)
                    OperationalAI.dailyTick(r, soa: soa, space: space, forceNation: nid)
                    nRec.lastProgressDay = JS(day)
                    report.replannedNations += 1
                }
            }
        }

        return report
    }

    private static func nationProgressRecord(_ nationsBook: JS, nid: String, defaultDay: Int) -> JS? {
        if nationsBook[nid].isNull {
            let o = JS.object()
            o.lastProgressDay = JS(defaultDay)
            nationsBook[nid] = o
        }
        return nationsBook[nid]
    }
}
