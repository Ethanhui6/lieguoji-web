import Foundation

/// v39.2.2 单一军事指挥仲裁与军令承诺锁（仅 App 模式生效，100% 确定性，零 Golden 副作用）。
/// 职责：
/// 1. 收拢 `ArmyOrders`、`OperationalAI`、`TheaterCommandAI` 的自主陆军发令冲突，杜绝同日多头覆写导致的乒乓折返；
/// 2. 在昂贵的路径解析之前拦截同目标在途重复发令与未达迟滞阈值（1.25×）的频繁改向；
/// 3. 玩家接管（`ArmyOrders.takeover`）与防卡死复位（`AIWatchdog`）立即清锁，始终保证响应优先级。
public enum UnifiedMilitaryDirector {

    public enum OrderAuthority: Int, Sendable, Comparable {
        case tactical = 1
        case theater = 2
        case operational = 3
        case emergency = 4
        case watchdog = 5

        public static func < (lhs: OrderAuthority, rhs: OrderAuthority) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    /// 跨目标改判所需的最低评分优势倍率（迟滞门禁，抑制边界权重微颤引起的左右横跳）。
    public static let hysteresisRatio: Double = 1.25

    @inline(__always)
    public static func isAppActive(_ r: JS) -> Bool {
        UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy
    }

    @inline(__always)
    private static func isArmyMoving(_ r: JS, armyId: String) -> Bool {
        guard !r.armyPositions.isNull, !r.armyPositions.records.isNull else { return false }
        return r.armyPositions.records[armyId].optFieldString("status") == "moving"
    }

    /// 快速判定部队是否正处于战区/跨海等高级在途承诺锁期内（供 `ArmyOrders.issueBatch` 跳过无效重抽与地理表重建）。
    @inline(__always)
    public static func isMovingUnderOperationalLock(_ r: JS, armyId: String, day: Int) -> Bool {
        guard isAppActive(r) else { return false }
        let locks = r.regimes.cmdLock
        guard !locks.isNull else { return false }
        let entry = locks[armyId]
        guard !entry.isNull else { return false }
        let untilDay = entry.u.safeOptionalInt ?? 0
        guard day < untilDay else { return false }
        let rank = entry.a.safeOptionalInt ?? 0
        guard rank >= OrderAuthority.operational.rawValue else { return false }
        return isArmyMoving(r, armyId: armyId)
    }

    /// 校验在途陆军是否允许接受新的自主急停命令（防止普通批次打断跨海或紧急撤退行军）。
    public static func shouldAcceptHalt(
        _ r: JS,
        armyId: String,
        authority: OrderAuthority,
        day: Int
    ) -> Bool {
        guard isAppActive(r) else { return true }
        guard authority < .emergency else { return true }
        guard isArmyMoving(r, armyId: armyId) else { return true }
        let locks = r.regimes.cmdLock
        guard !locks.isNull else { return true }
        let entry = locks[armyId]
        guard !entry.isNull else { return true }
        let untilDay = entry.u.safeOptionalInt ?? 0
        guard day < untilDay else { return true }
        let lockedRank = entry.a.safeOptionalInt ?? 0
        return lockedRank < OrderAuthority.operational.rawValue
    }

    /// 校验陆军是否允许接受新的自主移动命令（可在 `ArmyOrders.resolve` 寻路前调用以直接省去无效 A* 计算）。
    public static func shouldAcceptOrder(
        _ r: JS,
        armyId: String,
        nationIdx: Int?,
        targetProvinceIdx: Int,
        authority: OrderAuthority,
        score: Double,
        soa: WorldSoA?,
        day: Int,
        startingRetreat: Bool = false
    ) -> Bool {
        guard isAppActive(r) else { return true }
        let locks = r.regimes.cmdLock
        if locks.isNull {
            if authority < .emergency && !startingRetreat
                && isProvinceAvoided(r, armyId: armyId, provinceIdx: targetProvinceIdx, day: day) {
                return false
            }
            return true
        }
        let entry = locks[armyId]
        if entry.isNull {
            if authority < .emergency && !startingRetreat
                && isProvinceAvoided(r, armyId: armyId, provinceIdx: targetProvinceIdx, day: day) {
                return false
            }
            return true
        }

        let moving = isArmyMoving(r, armyId: armyId)
        let lockedTarget = entry.t.safeOptionalInt ?? -1
        let untilDay = entry.u.safeOptionalInt ?? 0

        // A switch to withdrawal changes transit permissions even if the city
        // stays the same. resolve0 checks access from the current point again.
        if moving && lockedTarget == targetProvinceIdx && day <= untilDay {
            return startingRetreat && authority >= .emergency
        }

        // 已到达/驻停/受阻的部队允许立即重新领命（仍尊重近期突出部/陷阱退避记忆，防止撤回邻州次日再被派回）。
        if !moving || day >= untilDay {
            if authority < .emergency && !startingRetreat
                && isProvinceAvoided(r, armyId: armyId, provinceIdx: targetProvinceIdx, day: day) {
                return false
            }
            return true
        }

        // 紧急勤王/保命后撤/看门狗救援无条件打破常规承诺锁。
        if authority >= .emergency {
            return true
        }

        // 近期因敌众我寡/突出部险境/陷阱中止而退避的州郡，在冷却期内禁止常规指令再度派回火坑。
        if !startingRetreat && isProvinceAvoided(r, armyId: armyId, provinceIdx: targetProvinceIdx, day: day) {
            return false
        }

        let lockedRank = entry.a.safeOptionalInt ?? OrderAuthority.tactical.rawValue
        let lockedScore = entry.s.optionalNumber ?? 0.0

        // 非集结调动的目标若已归属己方实控，立即释放旧锁转入下一目标。
        if lockedRank < OrderAuthority.operational.rawValue,
           let soa, let ni = nationIdx,
           lockedTarget >= 0 && lockedTarget < soa.provinceCount,
           Int(soa.provController[lockedTarget]) == ni {
            // A relief order is friendly from day one. A captured attack target is different.
            let row = r.armyAutonomy.armies[armyId]
            let decision = row.optFieldString("decision")
            let relief = (decision == "supporting" || decision == "guarding")
                && row.optFieldString("targetId") == soa.provIds[lockedTarget]
            if !relief { return true }
        }

        // 高级权限（如战区跨海战役）可覆盖低级日常巡逻/随机接敌。
        if authority.rawValue > lockedRank {
            return true
        }

        // 同级权限仅在新方案明显更优（≥ 1.25×）时才允许中途改向。
        if authority.rawValue == lockedRank && score >= lockedScore * hysteresisRatio {
            return true
        }

        return false
    }

    /// 写入轻量化军令承诺锁（单条仅存 4 个短键：`t` 目标州、`u` 到期日、`s` 评分、`a` 权限等级）。
    public static func recordCommitment(
        _ r: JS,
        armyId: String,
        targetProvinceIdx: Int,
        authority: OrderAuthority,
        score: Double,
        commitDays: Int,
        day: Int
    ) {
        guard isAppActive(r), commitDays > 0 else { return }
        if r.regimes.cmdLock.isNull { r.regimes.cmdLock = .object() }
        let existing = r.regimes.cmdLock[armyId]
        let entry = existing.isNull ? JS.object() : existing
        entry.t = JS.int(targetProvinceIdx)
        entry.u = JS.int(day + commitDays)
        entry.s = JS.num(score)
        entry.a = JS.int(authority.rawValue)
        if existing.isNull {
            r.regimes.cmdLock[armyId] = entry
        }
    }

    /// 清除指定军团的承诺锁（用于玩家接管、部队覆灭或防卡死复位）。
    public static func clearCommitment(_ r: JS, armyId: String) {
        guard !r.regimes.isNull, !r.regimes.cmdLock.isNull else { return }
        if !r.regimes.cmdLock[armyId].isNull {
            r.regimes.cmdLock.delete(armyId)
        }
    }

    /// 记录短期退避州郡（突出部撤出、敌众我寡败退或陷阱中止后，防止常规军令次日原路派回死循环）。
    public static func recordProvinceAvoidance(
        _ r: JS,
        armyId: String,
        provinceIdx: Int,
        days: Int,
        day: Int
    ) {
        guard isAppActive(r), provinceIdx >= 0, days > 0 else { return }
        if r.regimes.avoidProv.isNull { r.regimes.avoidProv = .object() }
        let existing = r.regimes.avoidProv[armyId]
        let book = existing.isNull ? JS.object() : existing
        let key = String(provinceIdx)
        let nextUntil = day + days
        if (book[key].safeOptionalInt ?? -1) < nextUntil {
            book[key] = JS.int(nextUntil)
        }
        if existing.isNull {
            r.regimes.avoidProv[armyId] = book
        }
    }

    @inline(__always)
    public static func isProvinceAvoided(_ r: JS, armyId: String, provinceIdx: Int, day: Int) -> Bool {
        guard isAppActive(r), provinceIdx >= 0, !r.regimes.avoidProv.isNull else { return false }
        let book = r.regimes.avoidProv[armyId]
        guard !book.isNull else { return false }
        let until = book[String(provinceIdx)].safeOptionalInt ?? -1
        return day <= until
    }

    public static func clearProvinceAvoidance(_ r: JS, armyId: String) {
        guard !r.regimes.isNull, !r.regimes.avoidProv.isNull else { return }
        if !r.regimes.avoidProv[armyId].isNull {
            r.regimes.avoidProv.delete(armyId)
        }
    }

    /// 统一仲裁并下发陆军自主移动指令：先判锁、再寻路、成功即落锁。
    @discardableResult
    static func issueCoordinated(
        _ r: JS,
        armyId: String,
        nationIdx: Int?,
        targetProvinceIdx: Int,
        retreat: Bool,
        authority: OrderAuthority,
        score: Double,
        commitDays: Int,
        space: [Armies.Located],
        here: Armies.Located?,
        soa: WorldSoA,
        reason: String? = nil,
        assignment: String? = nil,
        landingSea: Int? = nil
    ) -> Bool {
        let day = r.world.day.asInt
        guard shouldAcceptOrder(
            r,
            armyId: armyId,
            nationIdx: nationIdx,
            targetProvinceIdx: targetProvinceIdx,
            authority: authority,
            score: score,
            soa: soa,
            day: day,
            startingRetreat: retreat && here?.army.fieldString("status") == "idle"
        ) else {
            return false
        }
        let ok = ArmyOrders.issue(
            r,
            armyId,
            .move(province: targetProvinceIdx, retreat: retreat),
            player: false,
            space: space,
            here: here,
            soa: soa,
            bypassLock: true,
            coordinatedReason: reason,
            assignment: assignment,
            landingSea: landingSea
        )
        if ok {
            recordCommitment(
                r,
                armyId: armyId,
                targetProvinceIdx: targetProvinceIdx,
                authority: authority,
                score: score,
                commitDays: commitDays,
                day: day
            )
        }
        return ok
    }

    /// 周期性清理已过期或已亡失军团的承诺锁、退避记忆与港口待航标记，保持运行状态与存档精简。
    public static func pruneExpiredLocks(_ r: JS, day: Int) {
        guard isAppActive(r) else { return }
        let locks = r.regimes.cmdLock
        let avoids = r.regimes.avoidProv
        let staging = r.regimes.portStaging
        guard (!locks.isNull && locks.objectCount > 0)
            || (!avoids.isNull && avoids.objectCount > 0)
            || (!staging.isNull && staging.objectCount > 0) else { return }
        var liveIds = Set<String>()
        let armies = r.world.armies.asArray
        liveIds.reserveCapacity(armies.count)
        for a in armies where a.fieldNumber("troops") > 0 && a.fieldString("status") != "destroyed" {
            liveIds.insert(a.fieldString("id"))
        }
        if !locks.isNull && locks.objectCount > 0 {
            var stale = [String]()
            locks.forEachEntry { aid, entry in
                let untilDay = entry.u.safeOptionalInt ?? 0
                if day > untilDay || !liveIds.contains(aid) {
                    stale.append(aid)
                }
            }
            for aid in stale { locks.delete(aid) }
        }
        if !avoids.isNull && avoids.objectCount > 0 {
            var staleArmies = [String]()
            avoids.forEachEntry { aid, book in
                if !liveIds.contains(aid) || book.isNull {
                    staleArmies.append(aid)
                    return
                }
                var expiredKeys = [String]()
                book.forEachEntry { pKey, val in
                    if day > (val.safeOptionalInt ?? -1) { expiredKeys.append(pKey) }
                }
                for pKey in expiredKeys { book.delete(pKey) }
                if book.objectCount == 0 { staleArmies.append(aid) }
            }
            for aid in staleArmies { avoids.delete(aid) }
        }
        if !staging.isNull && staging.objectCount > 0 {
            var staleStaging = [String]()
            staging.forEachEntry { aid, entry in
                if !liveIds.contains(aid) || day > (entry.untilDay.safeOptionalInt ?? -1) {
                    staleStaging.append(aid)
                }
            }
            for aid in staleStaging { staging.delete(aid) }
        }
    }
}
