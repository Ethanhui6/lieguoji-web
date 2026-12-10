import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 11：战术阵型微操、避江绕险、季节停攻与诸兵协同引擎（Tactical Maneuver Micro AI）。
///
/// 核心职责：
/// 1. **实时动态战阵与野战军令切换（Formation & Field Order Micro）**：
///    - 真正写入 `r.regimes.armyTactics[armyId].formation`（`wedge`/`crane`/`phalanx`/`skirmish`/`standard`）
///      与 `.order`（`forcedMarch`/`entrench`/`scorched`/`normal`），让 AI 军团的战术姿态直接进入 `CombatReader` 实算！
///    - 山地/大河/被攻固守自动摆 `phalanx + entrench`（防御最高 +50%）；
///    - 骑兵/装甲突击与解围会战自动切换 `wedge + forcedMarch`（进攻 +16%~22%，行速 +43%）；
///    - 重炮与攻城主力围打坚城自动切 `crane`（破城 +14%）；
///    - 焦土阻敌自动下达 `scorched`（敌军同州每日额外掉粮 12、士气 −4）；
///    - 恶劣地形/游击/残军后撤自动切 `skirmish`（行速 +16%、粮耗 −20%、地形损兵减半）；
/// 2. **大河强渡与峻岭绕侧微操（River/Mountain Flank Rerouter）**：
///    - 当某支进攻军团被指派直撞有大河或高耸山地的强防敌州时，自动检查是否存在 1 跳邻接的平畴低防侧翼绕道，自动绕翼打击；
/// 3. **严冬/暴雪/洪涝进攻暂停纪律（Weather Offensive Pause）**：
///    - 深冬暴雪或暴雨洪涝覆盖目标州时，除解围/突围/空城外，主动暂停非必要强攻并就地 `entrench` 休整保存锐气；
/// 4. **战后追击 vs 停步巩固判据（Pursuit vs Halt-Consolidate）**：
///    - 避免部队打光士气与粮草后盲目深追陷入合围，士气 < 48 或补给 < 45 时优先就地扎营巩固！
public enum TacticalManeuverMicroAI {

    // MARK: - 1. 微操决策强类型结构

    public struct ArmyMicroDecision: Equatable, Sendable {
        public let armyId: String
        public let formation: String
        public let fieldOrder: String
        public let originalTargetIdx: Int?
        public let refinedTargetIdx: Int?
        public let pausedForWeather: Bool
        public let reroutedAroundObstacle: Bool
        public let note: String
    }

    public struct MicroManeuverReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let decisions: [String: ArmyMicroDecision]
        public let weatherPausedCount: Int
        public let obstacleReroutedCount: Int
        public let formationsUpdatedCount: Int
    }

    // MARK: - 2. 全军阵型、军令与避险绕道精修主入口

    /// 对上游仲裁出的每支军团指令进行微操精修：自动设置最佳战阵与野战军令、检查大河/暴雪避险与绕翼重路由。
    public static func refineAndApply(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        campaign: CampaignDoctrinePlannerAI.OperationalCampaignPlan,
        finalDirectives: [String: MilitaryV2.TacticalDirective],
        soa: WorldSoA
    ) -> MicroManeuverReport {
        if r.regimes.armyTactics.isNull { r.regimes.armyTactics = .object() }

        let enemySet = Set(ctx.enemyNationIndices)
        let scorchedSet = Set(campaign.delayScorchedProvinces)
        var decisions = [String: ArmyMicroDecision](minimumCapacity: ctx.myArmies.count)
        var weatherPaused = 0
        var reroutedCount = 0
        var updatedCount = 0

        for a in ctx.myArmies where !a.isManual && !a.isEmbarked && a.provinceIdx >= 0 {
            let dir = finalDirectives[a.id]
            let curProv = ctx.provinces[a.provinceIdx]
            let origTarget = dir?.targetProvinceIdx
            var refinedTarget = origTarget
            var pausedWeather = false
            var rerouted = false
            var note = ""

            // 1. 严冬暴雪 / 暴雨洪涝进攻节制：若目标为敌州且正值暴雪/洪涝、并非紧急解围/空城，则暂缓盲目强攻改为扎营蓄力
            if let tgtIdx = origTarget, tgtIdx != a.provinceIdx, tgtIdx >= 0 && tgtIdx < ctx.provinces.count {
                let tp = ctx.provinces[tgtIdx]
                let isAttackingEnemy = enemySet.contains(tp.controllerIdx)
                let isUrgent = (dir?.role == .reliefColumn) || (dir?.isRetreat == true) || tp.isEmptyCity || tp.isCapital
                let harshWeather = (tp.disaster == "snow" || tp.disaster == "flood" || tp.disaster == "storm")
                let lowMomentum = (a.morale < 46.0 || a.supplies < 44.0) && !isUrgent

                if isAttackingEnemy && !isUrgent && ((harshWeather && ctx.eraProfile.seasonalAttritionWeight >= 1.05 && a.troops < 8_000.0) || lowMomentum) {
                    refinedTarget = a.provinceIdx
                    pausedWeather = harshWeather
                    note = harshWeather ? "目标州正遭极端气象，暂缓进攻就地扎营待晴" : "士气/补给未恢复，暂缓深追就地巩固"
                    if harshWeather { weatherPaused += 1 }
                } else if isAttackingEnemy && !isUrgent && (tp.terrain.hasMajorRiver || tp.terrain.isMountain || tp.defenseLevel >= 5.0)
                    && a.tacticalClass != .fireSupport {
                    // 2. 大河/山地/超级要塞绕翼微操：检查我方相邻敌州是否有低防平畴侧翼可迂回！
                    if let bypass = findCleanerFlankTarget(
                        from: a.provinceIdx,
                        avoiding: tgtIdx,
                        enemySet: enemySet,
                        ctx: ctx,
                        fields: fields,
                        soa: soa
                    ) {
                        refinedTarget = bypass
                        rerouted = true
                        reroutedCount += 1
                        note = "避开\(tp.name)险隘/天堑，绕侧突袭薄弱翼侧\(ctx.provinces[bypass].name)"
                    }
                }
            }

            // 3. 动态选定最优战阵（Formation）与野战军令（FieldOrder）
            let (formation, fieldOrder) = selectOptimalTactics(
                army: a,
                currentProv: curProv,
                targetIdx: refinedTarget,
                directive: dir,
                paused: pausedWeather,
                scorchedSet: scorchedSet,
                enemySet: enemySet,
                ctx: ctx
            )

            // 4. 实时写入 `r.regimes.armyTactics[a.id]`（仅在变化时写，最小化 JS 写开销）
            let rec = r.regimes.armyTactics[a.id]
            let prevForm = rec.isNull ? "" : (rec.formation.optionalString ?? "")
            let prevOrd = rec.isNull ? "" : (rec.order.optionalString ?? "")
            if prevForm != formation || prevOrd != fieldOrder {
                let nextRec = rec.isNull ? JS.object() : rec
                nextRec.formation = JS(formation)
                nextRec.order = JS(fieldOrder)
                r.regimes.armyTactics[a.id] = nextRec
                updatedCount += 1
            }

            decisions[a.id] = ArmyMicroDecision(
                armyId: a.id,
                formation: formation,
                fieldOrder: fieldOrder,
                originalTargetIdx: origTarget,
                refinedTargetIdx: refinedTarget,
                pausedForWeather: pausedWeather,
                reroutedAroundObstacle: rerouted,
                note: note.isEmpty ? "阵型\(formation)·军令\(fieldOrder)" : note
            )
        }

        return MicroManeuverReport(
            nationId: ctx.nationId,
            day: ctx.day,
            decisions: decisions,
            weatherPausedCount: weatherPaused,
            obstacleReroutedCount: reroutedCount,
            formationsUpdatedCount: updatedCount
        )
    }

    // MARK: - 3. 战阵与野战军令决策矩阵

    public static func selectOptimalTactics(
        army a: MilitaryV2.ArmySnap,
        currentProv: MilitaryV2.ProvinceSnap,
        targetIdx: Int?,
        directive: MilitaryV2.TacticalDirective?,
        paused: Bool,
        scorchedSet: Set<Int>,
        enemySet: Set<Int>,
        ctx: MilitaryV2.NationBattleContext
    ) -> (formation: String, fieldOrder: String) {
        let role = directive?.role ?? .pinningFixer
        let movingToAnother = (targetIdx != nil && targetIdx != a.provinceIdx)
        let targetProv: MilitaryV2.ProvinceSnap? = targetIdx.flatMap { $0 >= 0 && $0 < ctx.provinces.count ? ctx.provinces[$0] : nil }
        let attackingEnemy = targetProv.map { enemySet.contains($0.controllerIdx) } ?? false

        // 决定战阵
        let formation: String
        if a.isRetreating || role == .recoveryRotation {
            formation = "skirmish"
        } else if paused {
            formation = "phalanx"
        } else if role == .logisticsRaider {
            formation = "skirmish"
        } else if role == .siegeTrain || (attackingEnemy && (targetProv?.defenseLevel ?? 1.0) >= 3.0) {
            formation = "crane" // 鹤翼阵：攻城破防 +14%
        } else if role == .reliefColumn || role == .flankingPincer || (role == .mainSpearhead && a.tacticalClass == .fastMobile) {
            formation = "wedge" // 锋矢阵：进攻 +16%（骑兵 +22%）+ 行速 +8%
        } else if role == .pinningFixer || role == .consolidationGuard || role == .coastalDefense || (!movingToAnother && currentProv.controllerIdx == ctx.nationIdx) {
            // 在己方险峻地形、被围城池或防御锚点驻守：方阵防御 +20%！
            formation = "phalanx"
        } else if currentProv.terrain.biomeId == 1 || currentProv.terrain.biomeId == 11 || currentProv.terrain.biomeId == 12 {
            // 荒漠/冰川/沼泽恶劣地形移动：游击阵耗粮 −20% 且损兵减半！
            formation = "skirmish"
        } else if let hint = directive?.formationHint, !hint.isEmpty {
            formation = hint
        } else {
            formation = "standard"
        }

        // 决定野战军令
        let fieldOrder: String
        if paused || role == .recoveryRotation {
            fieldOrder = "entrench" // 扎营坚壁：防御 +30%、每日回士气 +6、补粮 +8！
        } else if !movingToAnother && currentProv.controllerIdx == ctx.nationIdx && scorchedSet.contains(a.provinceIdx) && currentProv.enemyTroops > 0.0 {
            fieldOrder = "scorched" // 坚壁清野：防御 +12%，同州敌军每日额外掉粮 12、士气 −4！
        } else if movingToAnother && (role == .reliefColumn || role == .flankingPincer || directive?.isRetreat == true)
            && a.morale >= 52.0 && a.supplies >= 50.0 {
            // 仅在士气与补给充沛时开急行军（+35% 行速），防低士气强行军导致部队崩溃！
            fieldOrder = "forcedMarch"
        } else if !movingToAnother && currentProv.controllerIdx == ctx.nationIdx
            && (role == .pinningFixer || role == .consolidationGuard || role == .coastalDefense || role == .strategicReserve || a.supplies < 62.0 || a.morale < 62.0) {
            fieldOrder = "entrench"
        } else if let hint = directive?.fieldOrderHint, hint != "forcedMarch" || (a.morale >= 55.0 && a.supplies >= 52.0) {
            fieldOrder = hint
        } else {
            fieldOrder = "normal"
        }

        return (formation, fieldOrder)
    }

    // MARK: - 4. 大河/峻岭/超级要塞绕翼寻路

    private static func findCleanerFlankTarget(
        from originIdx: Int,
        avoiding blockedTargetIdx: Int,
        enemySet: Set<Int>,
        ctx: MilitaryV2.NationBattleContext,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> Int? {
        let pCount = ctx.provinces.count
        guard originIdx >= 0 && originIdx < pCount else { return nil }
        let origTgt = ctx.provinces[blockedTargetIdx]
        let origFriction = (origTgt.terrain.hasMajorRiver ? 22.0 : 0.0)
            + (origTgt.terrain.isMountain ? 26.0 : 0.0)
            + origTgt.defenseLevel * 12.0
            + origTgt.enemyTroops * 0.008

        let s = Int(soa.adjOffsets[originIdx]), e = Int(soa.adjOffsets[originIdx + 1])
        var bestAlt = -1
        var bestAdvantage = 18.0 // 必须显著优于正面强撞才绕侧，避免无意义摇摆
        for edge in s..<e {
            let nb = Int(soa.adjList[edge])
            guard nb >= 0 && nb < pCount, nb != blockedTargetIdx else { continue }
            let p = ctx.provinces[nb]
            guard enemySet.contains(p.controllerIdx) else { continue }
            let altFriction = (p.terrain.hasMajorRiver ? 22.0 : 0.0)
                + (p.terrain.isMountain ? 26.0 : 0.0)
                + p.defenseLevel * 12.0
                + p.enemyTroops * 0.008
            let adv = (origFriction - altFriction) + (fields.encirclement[nb] - fields.encirclement[blockedTargetIdx]) * 0.25
            if adv > bestAdvantage + 1e-4 || (abs(adv - bestAdvantage) <= 1e-4 && (bestAlt == -1 || nb < bestAlt)) {
                bestAdvantage = adv
                bestAlt = nb
            }
        }
        return bestAlt >= 0 ? bestAlt : nil
    }
}
