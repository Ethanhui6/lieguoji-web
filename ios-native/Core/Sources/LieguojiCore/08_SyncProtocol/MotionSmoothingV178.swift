import Foundation

/// v17.8.0 军队丝滑行军汇合 × 弱网抗超调防回拉 × 自适应抖动缓冲 × 战争规则预设（#210 ～ #234）：
/// 1. **告别友军合兵瞬移吸合（#210–#212）**：两支友军距离大于物理接触半径（`mergeContactRadius`）时绝不原地瞬移并编，
///    而是写入 `mergingInto` 真实行军汇合态并沿 `TravelGraph` 真实路网平滑行军靠拢，物理接触后方才并编且记录融合脉冲；
/// 2. **根治弱网走过头与被拉回（#216–#219）**：`WeakNetMotion` 将断流航位外推上限从 6.0s 严格收紧至 `≤ 0.35s` 并施加指数减速悬停，
///    滞后包 `phaseErr < 0` 时绝不向后拉回，改为 `0.12×–0.85×` 平滑降速等服务端追平；
/// 3. **单调帧序守卫（`FrameSequenceGuard`）与自适应网络抖动缓冲（`AdaptiveJitterBuffer`）**：严丢乱序旧包并动态微调 `renderDelay`。
public enum MotionSmoothingV178 {

    // MARK: - 1. 友军物理行军汇合状态机（#210 / #211 / #212）

    /// 友军物理接触并编半径（世界坐标单位）：两军间距 ≤ 此值方才融合，否则必须真实行军靠拢。
    public static func mergeContactRadius(scale: Double) -> Double {
        let s = (scale.isFinite && scale > 0.1) ? scale : 1.0
        return 11.5 * s
    }

    public static func worldPoint(_ r: JS, armyId: String) -> TravelPoint? {
        guard let bridge = Armies.bridge, !r.armyPositions.isNull, !r.armyPositions.records.isNull else { return nil }
        let rec = r.armyPositions.records[armyId]
        guard !rec.isNull else { return nil }
        let travel = bridge.travel(rec)
        guard !travel.nodes.isEmpty, travel.nodes.count == rec.nodes.length else { return nil }
        return bridge.graph.location(travel).point
    }

    public static func distance(_ a: TravelPoint, _ b: TravelPoint) -> Double {
        let dx = a.x - b.x, dy = a.y - b.y
        return (dx * dx + dy * dy).squareRoot()
    }

    /// 自动整编既不得吃掉受保护的部队，也不得把它当作吸收其他部队的主军。
    static func protectedFormation(_ unit: JS, manual: Set<String>) -> Bool {
        unit.fieldBool("watchedByPlayer") || unit.fieldBool("namedFormation") ||
            (!manual.isEmpty && manual.contains(unit.fieldString("id")))
    }

    static func cancelConvergence(_ r: JS, donorId: String) {
        let row = r.armyAutonomy.armies[donorId]
        if row.fieldString("decision") == "converging", !r.regimes.mergingInto[donorId].isNull {
            row.decision = JS("waiting")
            row.reason = JS("本次汇合已结束，等待后续调度。")
            row.issuedTick = .null
        }
        if !r.regimes.mergingInto.isNull { r.regimes.mergingInto.delete(donorId) }
        if !r.regimes.requestedMerges.isNull { r.regimes.requestedMerges.delete(donorId) }
        if !r.regimes.mergeStartDay.isNull { r.regimes.mergeStartDay.delete(donorId) }
    }

    /// 判定两军当前是否已物理贴近可直接并编；若尚未贴近则返回 false（应转入行军汇合态）。
    public static func canMergePhysically(_ r: JS, donorId: String, anchorId: String) -> Bool {
        guard let pa = worldPoint(r, armyId: donorId), let pb = worldPoint(r, armyId: anchorId) else {
            return r.armyPositions.isNull && r.world.provinces.length == 0 // 纯逻辑运行态无地图。
        }
        let scale = r.scale.optionalNumber ?? 1.0
        return distance(pa, pb) <= mergeContactRadius(scale: scale) && Armies.bridge?.graph.crossesLake(pa, pb) != true
    }

    /// 为 `donor` 下达指向 `anchor` 实时坐标的真实行军路线并登记 `mergingInto` 状态（彻底告别瞬移吸合）。
    @discardableResult
    public static func startConvergenceMarch(_ r: JS, donorId: String, anchorId: String, requested: Bool = false) -> Bool {
        guard donorId != anchorId, let bridge = Armies.bridge else { return false }
        let g = bridge.graph
        let donorRec = r.armyPositions.records[donorId]
        let anchorRec = r.armyPositions.records[anchorId]
        guard !donorRec.isNull, !anchorRec.isNull,
              worldPoint(r, armyId: donorId) != nil, worldPoint(r, armyId: anchorId) != nil,
              !CarrierTransit.inService(r, donorId), !CarrierTransit.inService(r, anchorId) else { return false }

        let donorLoc = g.location(bridge.travel(donorRec))
        let anchorLoc = g.location(bridge.travel(anchorRec))
        guard let donorArmy = r.world.armies.asArray.first(where: { $0.id.asString == donorId }) else { return false }
        let nation = donorArmy.nationId.asString

        let pathNodes: [Int]
        if g.lakeSource != nil {
            guard let found = g.exactPath(from: donorLoc.cell, to: anchorLoc.cell,
                    origin: donorLoc.point, destination: anchorLoc.point, allowSea: false,
                    canEnterProvince: { q in
                        guard q >= 0, q < r.world.provinces.length else { return false }
                        return RunWindow.access(r, nation, r.world.provinces[q].controller.asString)
                    }) else { return false }
            pathNodes = found.nodes
        } else if donorLoc.cell == anchorLoc.cell {
            pathNodes = [donorLoc.cell]
        } else if let found = g.path(from: donorLoc.cell, to: anchorLoc.cell, allowSea: false, canEnterProvince: { q in
            guard q >= 0, q < r.world.provinces.length else { return false }
            let ctrl = r.world.provinces[q].controller.asString
            return RunWindow.access(r, nation, ctrl)
        }, embark: nil, aStar: true, seaRate: 1.0, terrainCost: true), !found.nodes.isEmpty {
            pathNodes = found.nodes
        } else {
            // 无合法陆路时不能虚构一条跨海或穿越禁行区的直线。
            return false
        }

        let t = JS.object()
        t.version = JS(2)
        t.armyId = JS(donorId)
        t.origin = ForceBridge.json(donorLoc.point)
        t.nodes = .array(pathNodes.map { JS(Int(g.ids[$0])) })
        t.leg = JS(0)
        t.offset = JS(0)
        t.crossed = JS(false)
        t.destination = ForceBridge.json(anchorLoc.point)
        t.status = JS(EncounterGeometry.touching(donorLoc.point, anchorLoc.point) ? "arrived" : "moving")
        if g.provinces.indices.contains(anchorLoc.cell) {
            ArmyOrders.recordOrder(r, donorId, .move(province: Int(g.provinces[anchorLoc.cell]), retreat: false),
                                   player: requested, merge: true)
        }
        r.armyPositions.records[donorId] = t
        RunWindow.noteTravelRecordMutation()
        donorArmy.route = .array()
        donorArmy.progress = JS(0)
        donorArmy.status = JS("moving")

        Regimes.enable(r)
        if r.regimes.mergingInto.isNull { r.regimes.mergingInto = .object() }
        r.regimes.mergingInto[donorId] = JS(anchorId)
        if r.regimes.mergeStartDay.isNull { r.regimes.mergeStartDay = .object() }
        if r.regimes.mergeStartDay[donorId].isNull { r.regimes.mergeStartDay[donorId] = r.world.day.clone() }
        // The donor has a real route. Discard its previous wait, never issue a second move.
        ArmyOrders.cancelHomeWait(r, donorId)
        let row = r.armyAutonomy.armies[donorId]
        if row.fieldString("decision") == "no-route" {
            row.decision = JS("converging")
            row.reason = JS("沿已核准的陆路前往友军所在位置。")
            row.issuedTick = r.clock.tick.clone()
        }
        if requested {
            if r.regimes.requestedMerges.isNull { r.regimes.requestedMerges = .object() }
            r.regimes.requestedMerges[donorId] = JS(anchorId)
        } else if !r.regimes.requestedMerges.isNull { r.regimes.requestedMerges.delete(donorId) }
        Vassals.bump(r.armyPositions)
        return true
    }

    /// 执行两支已物理接触友军的最终融合（守恒兵力、加权士气/粮秣、保留高战力兵种，并写入 0.22s 融合微光脉冲时间戳 #211）。
    @discardableResult
    public static func executePhysicalMerge(_ r: JS, donor: JS, anchor: JS, maxCorpsTroops: Double = 999_999) -> Bool {
        let donorId = donor.id.asString
        let anchorId = anchor.id.asString
        guard !donorId.isEmpty, !anchorId.isEmpty, donorId != anchorId,
              let nation = donor.nationId.optionalString, !nation.isEmpty, nation == anchor.nationId.optionalString,
              !CarrierTransit.inService(r, donorId), !CarrierTransit.inService(r, anchorId),
              !["destroyed", "fighting", "retreating"].contains(donor.fieldString("status")),
              !["destroyed", "fighting", "retreating"].contains(anchor.fieldString("status")),
              let donorTroops = donor.troops.optionalNumber, donorTroops > 0,
              let anchorTroops = anchor.troops.optionalNumber, anchorTroops > 0 else { return false }
        let totalTroops = anchorTroops + donorTroops
        guard totalTroops.isFinite, totalTroops <= maxCorpsTroops else { return false }
        // Supplies, morale and experience are per-soldier ratings. Keep the
        // weighted mass until presentation, even across a chain of transfers.
        func weighted(_ a: JS, _ b: JS, fallback: Double) -> Double? {
            let lhs = a.optionalNumber ?? fallback, rhs = b.optionalNumber ?? fallback
            guard (0...100).contains(lhs), (0...100).contains(rhs) else { return nil }
            return (lhs * anchorTroops + rhs * donorTroops) / totalTroops
        }
        let xp = r.regimes.armyXP
        guard let morale = weighted(anchor.morale, donor.morale, fallback: 80),
              let supplies = weighted(anchor.supplies, donor.supplies, fallback: 100),
              let experience = weighted(xp[anchorId], xp[donorId], fallback: 0) else { return false }
        anchor.troops = JS(totalTroops)
        anchor.morale = JS(morale)
        anchor.supplies = JS(supplies)
        if !xp.isNull && (!xp[anchorId].isNull || !xp[donorId].isNull) {
            xp[anchorId] = JS(experience)
            xp.delete(donorId)
        }

        if !r.tactics.isNull && !r.tactics.forces.isNull {
            let aForce = r.tactics.forces[anchorId], dForce = r.tactics.forces[donorId]
            let aFull = aForce.fullStrength.optionalNumber ?? anchorTroops
            let dFull = dForce.fullStrength.optionalNumber ?? donorTroops
            if !aForce.isNull {
                aForce.fullStrength = JS(min(maxCorpsTroops * 1.15, max(totalTroops, aFull + dFull)))
            }
        }
        if !r.units.isNull {
            let aUnit = r.units[anchorId].optionalString ?? "Infantry"
            let dUnit = r.units[donorId].optionalString ?? "Infantry"
            let aPow = UnitKinds.byKey[aUnit]?.power ?? 1.0
            let dPow = UnitKinds.byKey[dUnit]?.power ?? 1.0
            if dPow > aPow { r.units[anchorId] = JS(dUnit) }
        }

        // 记录合兵脉冲，供渲染层呈现 0.22s 平滑融合与兵力增长微光
        if !r.regimes.isNull {
            if r.regimes.mergePulseDay.isNull { r.regimes.mergePulseDay = .object() }
            r.regimes.mergePulseDay[anchorId] = r.world.day.clone()
            cancelConvergence(r, donorId: donorId)
        }

        Daily.recordArmyRemoval(r, army: donor, reason: "merged", targetName: anchor.name.optionalString ?? anchorId, targetId: anchorId)
        donor.troops = JS(0)
        donor.status = JS("destroyed")
        donor.morale = JS(0)
        donor.supplies = JS(0)
        donor.route = .array()
        donor.progress = JS(0)
        if !r.armyPositions.isNull && !r.armyPositions.records[donorId].isNull {
            let halted = r.armyPositions.records[donorId].clone()
            halted.status = JS("halted")
            r.armyPositions.records[donorId] = halted
            RunWindow.noteTravelRecordMutation()
            Vassals.bump(r.armyPositions)
        }
        if !r.battles.isNull && !r.battles.plans.isNull { r.battles.plans.delete(donorId) }
        if !r.reorganization.isNull && !r.reorganization.active.isNull { r.reorganization.active.delete(donorId) }
        if !r.tactics.isNull && !r.tactics.rounds.isNull { r.tactics.rounds.delete(donorId) }
        return true
    }

    /// 每日推进所有正在执行「行军汇合」的友军队列：接触后立即并编；若主军移动则动态追踪靠拢；交战/覆灭则取消。
    @discardableResult
    public static func advancePendingMerges(_ r: JS) -> Int {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy,
              !r.regimes.mergingInto.isNull else { return 0 }
        let entries = r.regimes.mergingInto.objectEntries.sorted { $0.0 < $1.0 }
        guard !entries.isEmpty else { return 0 }

        var byId = [String: JS]()
        for a in r.world.armies.asArray { byId[a.id.asString] = a }

        let scale = r.scale.optionalNumber ?? 1.0
        let contactR = mergeContactRadius(scale: scale)
        var completed = 0
        var toDelete = [String]()
        let embarked = Armies.passengers(r)
        let held = Armies.heldForMeeting(r)
        let manual = Set(r.voyages.manualArmies.asArray.map(\.asString))
        let autoEnabled = Regimes.rule(r, "autoConsolidate") >= 0.5
        let count = r.world.provinces.length
        let limit: Double = count >= 600 ? 65_000 : (count >= 300 ? 45_000 : 32_000)

        for (donorId, anchorVal) in entries {
            guard let anchorId = anchorVal.optionalString, !anchorId.isEmpty,
                  let donor = byId[donorId], let anchor = byId[anchorId] else {
                toDelete.append(donorId)
                continue
            }
            let requested = r.regimes.requestedMerges[donorId].optionalString == anchorId
            let unavailable = donorId == anchorId || embarked.contains(donorId) || embarked.contains(anchorId)
                || (!held.isEmpty && (held.contains(Daily.key("army", donorId)) || held.contains(Daily.key("army", anchorId))))
                || CarrierTransit.inService(r, donorId) || CarrierTransit.inService(r, anchorId)
                || !r.reorganization.active[donorId].isNull || !r.reorganization.active[anchorId].isNull
            if unavailable || (!requested && (!autoEnabled ||
                MilitaryDoctrines.commander(r, armyId: donorId) != nil ||
                Armies.protectedCorps(r, army: donor, manual: manual) ||
                Armies.protectedCorps(r, army: anchor, manual: manual) ||
                donor.troops.asNumber + anchor.troops.asNumber > limit)) {
                toDelete.append(donorId)
                continue
            }
            let dSt = donor.status.asString, aSt = anchor.status.asString
            if donor.troops.asNumber <= 0 || anchor.troops.asNumber <= 0
                || dSt == "destroyed" || aSt == "destroyed"
                || dSt == "fighting" || aSt == "fighting"
                || dSt == "retreating" || aSt == "retreating" || donor.nationId.asString != anchor.nationId.asString {
                toDelete.append(donorId)
                continue
            }

            if canMergePhysically(r, donorId: donorId, anchorId: anchorId) {
                if executePhysicalMerge(r, donor: donor, anchor: anchor, maxCorpsTroops: requested ? 999_999 : limit) {
                    completed += 1
                }
                toDelete.append(donorId)
            } else {
                // 自动合编禁止满图追尾移动中的主军：若主军已开拔离州、远距行军或 6 日未汇合，立即释放捐兵恢复作战。
                if !requested, let bridge = Armies.bridge, !r.armyPositions.isNull, !r.armyPositions.records.isNull {
                    let dayNow = r.world.day.safeOptionalInt ?? 0
                    let startDay = r.regimes.mergeStartDay[donorId].safeOptionalInt ?? dayNow
                    let donorRec = r.armyPositions.records[donorId]
                    let anchorRec = r.armyPositions.records[anchorId]
                    if dayNow - startDay > 6 {
                        toDelete.append(donorId)
                        continue
                    }
                    if !donorRec.isNull && !anchorRec.isNull {
                        let dLoc = bridge.graph.location(bridge.travel(donorRec))
                        let aLoc = bridge.graph.location(bridge.travel(anchorRec))
                        let dProv = bridge.graph.provinces.indices.contains(dLoc.cell) ? Int(bridge.graph.provinces[dLoc.cell]) : -1
                        let aProv = bridge.graph.provinces.indices.contains(aLoc.cell) ? Int(bridge.graph.provinces[aLoc.cell]) : -1
                        let anchorLeftProv = dProv >= 0 && aProv >= 0 && dProv != aProv
                        let anchorFleeing = anchorRec.optFieldString("status") == "moving"
                            && distance(dLoc.point, aLoc.point) > contactR * 3.5
                        if anchorLeftProv || anchorFleeing {
                            toDelete.append(donorId)
                            continue
                        }
                    }
                }
                // 若主军微移或捐兵抵达旧点仍未接触，则重新指向主军最新坐标继续平稳行军靠拢
                let donorRec = r.armyPositions.records[donorId]
                let trStatus = donorRec.status.optionalString ?? "arrived"
                var needReaim = (trStatus == "arrived" || trStatus == "halted")
                if !needReaim, let anchorPt = worldPoint(r, armyId: anchorId), !donorRec.destination.isNull {
                    let destPt = TravelPoint(x: donorRec.destination.x.asNumber, y: donorRec.destination.y.asNumber)
                    if distance(anchorPt, destPt) > contactR * 1.4 {
                        needReaim = true
                    }
                }
                if needReaim && !startConvergenceMarch(r, donorId: donorId, anchorId: anchorId, requested: requested) {
                    toDelete.append(donorId)
                }
            }
        }
        for k in toDelete { cancelConvergence(r, donorId: k) }
        if completed > 0 {
            Daily.retire(r)
        }
        return completed
    }

    // MARK: - 2. 弱网抗超调 × 零回拉路径运动控制器（#213 / #216 / #217）

    public enum WeakNetMotion {
        /// 断流外推硬上限（秒）：超过 0.12s 开始指数柔和减速，超过 0.35s 优雅悬停等待服务端，彻底根治 6.0s 狂奔走过头（#216）。
        public static let fullSpeedSilenceSec: Double = 0.12
        public static let maxExtrapolationSec: Double = 0.35

        /// 计算当前断流静默时长下的速度衰减系数（0.0 ... 1.0）。
        public static func deadReckonVelocityScale(silenceSec: Double) -> Double {
            guard silenceSec.isFinite, silenceSec >= 0 else { return 0.0 }
            if silenceSec <= fullSpeedSilenceSec { return 1.0 }
            if silenceSec >= maxExtrapolationSec { return 0.0 }
            let over = silenceSec - fullSpeedSilenceSec
            // 平滑指数衰减并在 0.35s 归零（C¹ 连续无骤停）
            let span = maxExtrapolationSec - fullSpeedSilenceSec
            let u = min(1.0, max(0.0, over / span))
            let smoothTail = (1.0 - u) * (1.0 - u)
            return exp(-over * 6.5) * smoothTail
        }

        /// 同路径相位误差速率调制（#217 零回拉核心）：
        /// - 当 `phaseErr < 0`（客户端略超前于迟到服务端包）：绝不向后拉回！而是将前进速率平缓降至 `0.12×–0.85×`，让服务端自然追平；
        /// - 当 `phaseErr > 0`（客户端因弱网悬停略落后）：平缓提速至最高 `1.45×` 顺滑追齐。
        public static func phaseRateMultiplier(phaseErr: Double, baseVel: Double) -> Double {
            guard phaseErr.isFinite, baseVel.isFinite, baseVel > 1e-4 else { return 1.0 }
            let horizonDist = max(1.0, baseVel * 0.55)
            if phaseErr < 0 {
                // 客户端超前：按超前比例柔和降速至 0.12× 静待服务端赶上，绝不倒退！
                let aheadRatio = min(1.0, (-phaseErr) / horizonDist)
                return max(0.12, 1.0 - aheadRatio * 0.88)
            } else {
                // 客户端落后：按落后比例平滑加速至最多 1.45× 追平
                let behindRatio = min(1.0, phaseErr / horizonDist)
                return min(1.45, 1.0 + behindRatio * 0.45)
            }
        }

        /// 接敌停步 C¹ 缓动曲线（#213，0.25s 平滑减速落定战线阵位，告别磁吸横跳）。
        public static func combatDecelerationProgress(elapsed: Double, duration: Double = 0.25) -> Double {
            guard duration > 1e-4, elapsed.isFinite else { return 1.0 }
            let u = min(1.0, max(0.0, elapsed / duration))
            let inv = 1.0 - u
            return 1.0 - inv * inv * inv
        }

        /// 在单步模拟时间 `dt` 上推进路径距离，严格保证：单调不倒退（`nextDist >= curDist`）、不超终点、断流 `> 0.35s` 悬停不走过头。
        public static func advanceMonotonic(
            currentDist: Double,
            totalDist: Double,
            baseVel: Double,
            phaseRate: Double,
            silenceSec: Double,
            dt: Double
        ) -> Double {
            guard dt.isFinite, dt > 0, baseVel.isFinite, baseVel > 0 else { return currentDist }
            let decay = deadReckonVelocityScale(silenceSec: silenceSec)
            guard decay > 1e-4 else { return currentDist }
            let effRate = max(0.08, min(1.50, phaseRate))
            let step = baseVel * effRate * decay * min(0.08, dt)
            return min(totalDist, max(currentDist, currentDist + step))
        }
    }

    // MARK: - 3. 自适应网络抖动缓冲（#219）与单调序列号守卫（#218）

    public struct AdaptiveJitterBuffer: Sendable {
        public private(set) var smoothedInterval: Double = 0.08
        public private(set) var jitterEMA: Double = 0.015
        public private(set) var renderDelay: Double = 0.085
        private var lastArrival: Double? = nil

        public init(initialDelay: Double = 0.085) {
            self.renderDelay = max(0.06, min(0.24, initialDelay))
        }

        @discardableResult
        public mutating func observeArrival(at now: Double) -> Double {
            defer { lastArrival = now }
            guard let prev = lastArrival else { return renderDelay }
            let dt = now - prev
            guard dt.isFinite, dt > 0.001, dt < 2.5 else { return renderDelay }
            let dev = abs(dt - smoothedInterval)
            smoothedInterval = smoothedInterval * 0.85 + dt * 0.15
            jitterEMA = jitterEMA * 0.82 + dev * 0.18
            let target = max(0.06, min(0.24, smoothedInterval * 0.65 + jitterEMA * 1.85))
            // 平滑微调 renderDelay，避免缓冲突变引发画面跳帧
            renderDelay = renderDelay * 0.82 + target * 0.18
            return renderDelay
        }
    }

    public struct FrameSequenceGuard: Sendable {
        public private(set) var highestSeq: UInt64 = 0
        public private(set) var highestSimDay: Int = 0
        public private(set) var droppedCount: Int = 0

        public init() {}

        /// 判断新到帧是否合法单调前进；任何乱序旧包（`seq < highestSeq` 或 `simDay < highestSimDay`）严格丢弃（#218）。
        public mutating func accept(seq: UInt64, simDay: Int) -> Bool {
            if seq > 0 && highestSeq > 0 && seq < highestSeq {
                droppedCount += 1
                return false
            }
            if highestSimDay > 0 && simDay < highestSimDay {
                droppedCount += 1
                return false
            }
            if seq > highestSeq { highestSeq = seq }
            if simDay > highestSimDay { highestSimDay = simDay }
            return true
        }

        public mutating func reset() {
            highestSeq = 0
            highestSimDay = 0
            droppedCount = 0
        }
    }

    // MARK: - 4. 自定义战争规则预设（#226）

    public enum WarRulePreset: String, Codable, CaseIterable, Sendable, Identifiable {
        case realistic  = "realistic"   // 拟真硬核
        case hegemon    = "hegemon"     // 爽快霸权
        case observer   = "observer"    // 轻松观海
        case historical = "historical"  // 严格史实

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .realistic:  return "拟真硬核"
            case .hegemon:    return "爽快霸权"
            case .observer:   return "轻松观海"
            case .historical: return "严格史实"
            }
        }

        public var summary: String {
            switch self {
            case .realistic:  return "正常交战频率、精准补给与真实冬寒损耗，重视战线与外交。"
            case .hegemon:    return "高战烈度与快速动员推进，适合大兵团纵横破阵一统天下。"
            case .observer:   return "温和战事节奏、平衡强弱，适合开高倍速静观百年列国兴衰。"
            case .historical: return "锁定严格史实事件路线与关键战役战前布防，还原真实历史风云。"
            }
        }

        public var warRate: Double {
            switch self {
            case .realistic:  return 1.0
            case .hegemon:    return 1.5
            case .observer:   return 0.75
            case .historical: return 1.0
            }
        }

        public var damageRate: Double {
            switch self {
            case .realistic:  return 1.0
            case .hegemon:    return 1.4
            case .observer:   return 0.9
            case .historical: return 1.0
            }
        }

        public var historicalFreedom: String {
            switch self {
            case .historical: return "strict"
            case .hegemon:    return "sandbox"
            default:          return "dynamic"
            }
        }
    }
}
