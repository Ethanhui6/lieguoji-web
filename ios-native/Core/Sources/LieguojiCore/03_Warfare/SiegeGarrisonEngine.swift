import Foundation

/// v39.2.1 拟真攻城、常备城防守备军、分兵留守、里应外合解围战与城破反攻围城引擎。
///
/// 核心军事拟真原则（严格仅在 `UnitKinds.enabled && r.regimes.enabled.isTruthy` 下生效，零影响经典 523 项逐字节 Golden 测试）：
/// 1. **常备城防守军（ProvinceGarrison）**：每座州城/要塞/都城常驻 350–12,000 守城卫戍兵力，非真正空城绝不允许「0 天瞬占」。
/// 2. **城破分兵留守与巩固期（Occupation Detachment & Consolidation）**：攻克城池后，胜军自动分出 10%–14% 兵力作为占领守备军留驻城防，
///    并构筑 45% 战地临时工事与 14–28 天占领巩固期，避免主力前出后沦为空壳遭反复秒翻。
/// 3. **未陷落先赶到 = 里应外合解围战（Relief Battle）**：城池尚在围攻中、友军援军赶到时，城内守军出城夹击，
///    围城敌军承受 −16%～−26% 腹背受敌夹击惩罚，援军获 +10%～+18% 士气协同加成，且攻城破壁进度大幅冻结（须先击退援军）。
/// 4. **城破后援军迟到 = 反攻围城（Counter-Siege）**：敌军破城留守后，原主人援军赶到不能「一秒翻旗」——
///    若敌野战主力仍在则先野战决胜；若仅剩敌占领守备军，则必须在巩固期内展开加速反攻围城（1.45×–1.75× 破垒速度），
///    唯有当城中守备军已彻底覆灭/断粮清空（≤120 人）成为真正空城时，方可立即收复！
/// 5. **防拉锯乒乓情报接口**：记录近 45 日易手频次，向军队 AI 提供精确的「攻克所需最小兵力门槛」，杜绝零散添油反复夺城。
public enum SiegeGarrisonEngine {

    /// 州郡守备军与占领巩固状态快照（供引擎、AI 与 UI 统一读取）。
    public struct GarrisonSnapshot: Equatable, Sendable {
        public let provinceId: String
        public let troops: Double
        public let maxTroops: Double
        public let morale: Double
        public let controller: String
        public let previousOwner: String
        public let capturedDay: Int
        public let consolidationUntilDay: Int
        public let emergencyFort: Double
        public let recentFlipCount: Int
        public let isEmptyCity: Bool

        /// 是否正处于占领巩固期内。
        public func isConsolidating(day: Int) -> Bool {
            capturedDay > 0 && day < consolidationUntilDay
        }

        /// 守备兵力充实率（0.0–1.0）。
        public var fillRatio: Double {
            maxTroops > 1.0 ? min(1.0, max(0.0, troops / maxTroops)) : 0.0
        }

        /// 巩固期剩余天数（非巩固期为 0）。
        public func consolidationRemainingDays(day: Int) -> Int {
            capturedDay > 0 ? max(0, consolidationUntilDay - day) : 0
        }
    }

    /// 攻城战态类型（区分真正空城、正规围城、里应外合解围、巩固期反攻围城）。
    public enum SiegeEngagementMode: String, Equatable, Sendable {
        /// 真正空城（无野战守军、无有效城防守军 ≤120、非高级要塞）：允许立即接管。
        case emptyCityTakeover = "empty_city"
        /// 正规强攻围城（攻打敌方完整城防与常备守军）。
        case regularSiege = "regular_siege"
        /// 城未破援军至：守军出城与外部援军形成里应外合解围战。
        case reliefPincer = "relief_pincer"
        /// 城已破援军迟到：针对敌占领留守兵与临时工事展开加速反攻围城。
        case counterSiege = "counter_siege"
    }

    /// 判定本引擎是否激活（经典 Golden 测试返回 `false`）。
    @inline(__always)
    public static func isEnabled(_ r: JS) -> Bool {
        UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy
    }

    /// 计算一座州郡在当前时代、城防等级、人口与都城地位下的满编守备军上限（350–12,000）。
    public static func maxGarrisonCapacity(_ r: JS, province p: JS, provinceId pid: String, soa: WorldSoA? = nil) -> Double {
        let ctrl = p.fieldString("controller")
        guard !ctrl.isEmpty else { return 0.0 }

        let defObj = r.upperCombat.isNull ? JS.null : r.upperCombat.provinces[pid]
        let defLevel = CombatReader.effectiveProvinceDefense(defObj)

        var hasCity = false
        var isCapital = false
        for c in r.world.cities.asArray where c.fieldString("provinceId") == pid {
            hasCity = true
            if c.isCapital.isTruthy { isCapital = true; break }
        }

        var pop = 25_000.0
        for st in r.world.statecraft.provinces.asArray where st.fieldString("provinceId") == pid {
            pop = max(0.0, st.population.optionalNumber ?? 25_000.0)
            break
        }
        // 极度荒无人烟之地（人口 < 1,500 且无城无要塞）不维持常规城防守军
        if pop < 1_500.0 && !hasCity && defLevel <= 1.2 {
            return 0.0
        }

        let base: Double = isCapital ? 2_600.0 : (hasCity ? 880.0 : 420.0)
        let fortBonus = max(0.0, defLevel - 1.0) * 560.0 + (defLevel >= 3.0 ? 450.0 : 0.0)
        let popBonus = min(3_400.0, pop * 0.0038)
        let isPort = (soa?.provIndex[pid].map { soa?.provIsPort[$0] != 0 } ?? false)
            || (!r.portControl.isNull && !r.portControl.ports.isNull && !r.portControl.ports[pid].isNull)
        let portBonus = isPort ? 320.0 : 0.0

        let milTech = WorldDepth.techLevel(r, nation: ctrl, branch: .military)
        let techScale = 1.0 + Double(max(0, milTech - 1)) * 0.085
        let spirit = NationalSpirits.aggregate(r, nationId: ctrl)
        let spiritScale = max(0.55, min(1.45, 1.0 + spirit.garrisonDefensePct / 100.0))

        let raw = (base + fortBonus + popBonus + portBonus) * techScale * spiritScale
        return min(12_000.0, max(350.0, raw.rounded()))
    }

    /// 确保 `r.regimes.garrisons[pid]` 已初始化并返回对应 JS 记录。
    @discardableResult
    public static func ensureGarrison(_ r: JS, province p: JS, provinceId pid: String, day: Int, soa: WorldSoA? = nil) -> JS {
        if r.regimes.garrisons.isNull { r.regimes.garrisons = .object() }
        let existing = r.regimes.garrisons[pid]
        let ctrl = p.fieldString("controller")
        let maxCap = maxGarrisonCapacity(r, province: p, provinceId: pid, soa: soa)

        if existing.isNull {
            let g = JS.object()
            // 开局或首次触及的稳定州默认满编 90% 守备军，具备真实守城能力
            let initial = maxCap > 0 ? (maxCap * 0.92).rounded() : 0.0
            g.troops = JS(initial)
            g.maxTroops = JS(maxCap)
            g.morale = JS(82.0)
            g.controller = JS(ctrl)
            g.previousOwner = JS("")
            g.capturedDay = JS(0)
            g.consolidationUntilDay = JS(0)
            g.emergencyFort = JS(1.0)
            g.flips = .array()
            g.reliefLoggedDay = JS(-999)
            r.regimes.garrisons[pid] = g
            return g
        }

        // 若外部事件/和约/编辑修改了归属，同步平滑校正
        let recordedCtrl = existing.controller.optionalString ?? ""
        if recordedCtrl != ctrl {
            existing.controller = JS(ctrl)
            existing.maxTroops = JS(maxCap)
            if existing.troops.optionalNumber == nil {
                existing.troops = JS((maxCap * 0.65).rounded())
            }
        } else {
            existing.maxTroops = JS(maxCap)
            if let cur = existing.troops.optionalNumber, cur > maxCap && maxCap > 0 {
                existing.troops = JS(maxCap)
            }
        }
        return existing
    }

    /// 读取州郡守备军快照（纯只读查询，供 AI / UI / 测试使用）。
    public static func snapshot(_ r: JS, provinceId pid: String, day overrideDay: Int? = nil) -> GarrisonSnapshot? {
        guard isEnabled(r) else { return nil }
        let day = overrideDay ?? r.world.day.asInt
        if !r.regimes.garrisons.isNull {
            let g = r.regimes.garrisons[pid]
            if !g.isNull {
                let troops = max(0.0, g.troops.optionalNumber ?? 0.0)
                let maxT = max(0.0, g.maxTroops.optionalNumber ?? 0.0)
                let flips = countRecentFlips(g.flips, currentDay: day, windowDays: 45)
                let defLevel = CombatReader.effectiveProvinceDefense(r.upperCombat.isNull ? JS.null : r.upperCombat.provinces[pid])
                return GarrisonSnapshot(
                    provinceId: pid,
                    troops: troops,
                    maxTroops: maxT,
                    morale: max(0.0, min(100.0, g.morale.optionalNumber ?? 75.0)),
                    controller: g.controller.optionalString ?? "",
                    previousOwner: g.previousOwner.optionalString ?? "",
                    capturedDay: g.capturedDay.safeOptionalInt ?? 0,
                    consolidationUntilDay: g.consolidationUntilDay.safeOptionalInt ?? 0,
                    emergencyFort: max(0.25, min(1.0, g.emergencyFort.optionalNumber ?? 1.0)),
                    recentFlipCount: flips,
                    isEmptyCity: troops <= 120.0 && defLevel <= 1.25
                )
            }
        }
        guard let p = r.world.provinces.asArray.first(where: { $0.fieldString("id") == pid }) else { return nil }
        let maxCap = maxGarrisonCapacity(r, province: p, provinceId: pid)
        let defLevel = CombatReader.effectiveProvinceDefense(r.upperCombat.isNull ? JS.null : r.upperCombat.provinces[pid])
        let initTroops = (maxCap * 0.92).rounded()
        return GarrisonSnapshot(
            provinceId: pid,
            troops: initTroops,
            maxTroops: maxCap,
            morale: 82.0,
            controller: p.fieldString("controller"),
            previousOwner: "",
            capturedDay: 0,
            consolidationUntilDay: 0,
            emergencyFort: 1.0,
            recentFlipCount: 0,
            isEmptyCity: initTroops <= 120.0 && defLevel <= 1.25
        )
    }

    /// 显式清空一座城池的守备军（例如测试真正空城、核打击夷平或大瘟疫空城场景）。
    public static func vacateGarrison(_ r: JS, provinceId pid: String) {
        guard isEnabled(r) else { return }
        if r.regimes.garrisons.isNull { r.regimes.garrisons = .object() }
        let g = r.regimes.garrisons[pid].isNull ? JS.object() : r.regimes.garrisons[pid]
        g.troops = JS(0.0)
        g.morale = JS(0.0)
        g.emergencyFort = JS(0.25)
        r.regimes.garrisons[pid] = g
    }

    /// 判断一座城池此刻是否为真正的「空城」（允许无守军瞬占）。
    /// 唯有守备兵力 ≤ 120 人、城中无敌方野战守军、且城防等级 ≤ 1.25 时方算真正空城！
    public static func isTrulyEmptyCity(_ r: JS, province p: JS, provinceId pid: String, defendersEmpty: Bool, day: Int, soa: WorldSoA? = nil) -> Bool {
        guard isEnabled(r) else { return defendersEmpty }
        guard defendersEmpty else { return false }
        let g = ensureGarrison(r, province: p, provinceId: pid, day: day, soa: soa)
        let garrisonTroops = max(0.0, g.troops.optionalNumber ?? 0.0)
        let defLevel = CombatReader.effectiveProvinceDefense(r.upperCombat.isNull ? JS.null : r.upperCombat.provinces[pid])
        return garrisonTroops <= 120.0 && defLevel <= 1.25
    }

    /// The current contact list is the source of participants. A siege
    /// in the same province never implies that two armies have met.
    static func reliefColumns(_ r: JS, soa existing: WorldSoA? = nil,
                              space: [Armies.Located]? = nil) -> [String: Int] {
        guard isEnabled(r), r.forceContacts.pairs.length > 0, let bridge = Armies.bridge else { return [:] }
        let soa = existing ?? WorldSoA.shared(for: r)
        let rules = bridge.rules(r, soa: soa), g = bridge.graph
        let motion = ContactMotion(graph: g)
        let reach = rules.contactReach(sea: false) + EncounterGeometry.contactSlack
        var byKey = [String: Armies.Located]()
        for v in space ?? Armies.space(r) where v.province != nil && v.army.fieldString("status") != "retreating" {
            let id = v.army.fieldString("id")
            if !r.regimes.passages[id].loaded.isTruthy { byKey[Daily.key("army", id)] = v }
        }
        var engaged = [String: Int]()
        for pair in r.forceContacts.pairs.asArray {
            guard let a = byKey[pair.fieldString("a")], let b = byKey[pair.fieldString("b")],
                  let province = a.province, province === b.province,
                  let index = soa.provIndex[province.fieldString("id")] else { continue }
            let x = a.army.fieldString("nationId"), y = b.army.fieldString("nationId")
            let owner = province.fieldString("controller")
            guard let u = soa.nationIndex[x], let v = soa.nationIndex[y], soa.isAtWar(u, v) else { continue }
            let attacks = soa.isAtWar(x, owner)
            guard attacks != soa.isAtWar(y, owner), RunWindow.access(r, attacks ? y : x, owner),
                  RunWindow.atCity(r, a, bridge: bridge), RunWindow.atCity(r, b, bridge: bridge) else { continue }
            let left = bridge.travel(a.travel), right = bridge.travel(b.travel)
            let p = g.location(left), q = g.location(right)
            guard EncounterGeometry.touching(p.point, q.point, reach: reach) else { continue }
            let first = MovingForce(kind: .army, id: a.army.fieldString("id"), nation: u, withdrawing: false, travel: left)
            let second = MovingForce(kind: .army, id: b.army.fieldString("id"), nation: v, withdrawing: false, travel: right)
            guard !motion.landObstruction(first, .init(point: p.point, cell: p.cell),
                                          second, .init(point: q.point, cell: q.cell), rules) else { continue }
            engaged[first.id] = index
            engaged[second.id] = index
        }
        return engaged
    }

    /// 判定某次攻城脉冲的真实战术形态：空城接管 / 正规围城 / 里应外合解围 / 城破反攻围城。
    public static func classifyEngagement(
        _ r: JS,
        province p: JS,
        provinceId pid: String,
        attackerNation: String,
        defendersPresent: Bool,
        day: Int,
        soa: WorldSoA? = nil,
        reliefContact: Bool? = nil
    ) -> SiegeEngagementMode {
        guard isEnabled(r) else {
            return defendersPresent ? .regularSiege : .emptyCityTakeover
        }
        let g = ensureGarrison(r, province: p, provinceId: pid, day: day, soa: soa)
        let garrisonTroops = max(0.0, g.troops.optionalNumber ?? 0.0)
        let defLevel = CombatReader.effectiveProvinceDefense(r.upperCombat.isNull ? JS.null : r.upperCombat.provinces[pid])
        if !defendersPresent && garrisonTroops <= 120.0 && defLevel <= 1.25 {
            return .emptyCityTakeover
        }
        // Defenders can deny an empty-city takeover before they make
        // contact. Only the engaged columns receive the pincer effect.
        if (reliefContact ?? defendersPresent) && garrisonTroops > 200.0 {
            return .reliefPincer
        }
        let capturedDay = g.capturedDay.safeOptionalInt ?? 0
        let consUntil = g.consolidationUntilDay.safeOptionalInt ?? 0
        let prevOwner = g.previousOwner.optionalString ?? ""
        let legalOwner = p.legalOwner.optionalString ?? ""
        if capturedDay > 0 && day < consUntil && (attackerNation == prevOwner || attackerNation == legalOwner) {
            return .counterSiege
        }
        return .regularSiege
    }

    /// 攻城开围初始抵抗上限修正：
    /// - 巩固期内遭原主人反攻：初始城防抵抗按临时工事比例（45%–78%）折算，加快合理反攻，但绝不 0 秒瞬占；
    /// - 满编坚城守军：依守备兵力充实度加固抵抗韧性（1.0×–1.42×），体现「兵多墙厚久攻不下」。
    public static func initialSiegeCapacityMultiplier(
        _ r: JS,
        province p: JS,
        provinceId pid: String,
        attackerNation: String,
        day: Int,
        soa: WorldSoA? = nil
    ) -> Double {
        guard isEnabled(r) else { return 1.0 }
        let g = ensureGarrison(r, province: p, provinceId: pid, day: day, soa: soa)
        let troops = max(0.0, g.troops.optionalNumber ?? 0.0)
        let maxT = max(1.0, g.maxTroops.optionalNumber ?? 800.0)
        let fill = min(1.0, troops / maxT)
        let capturedDay = g.capturedDay.safeOptionalInt ?? 0
        let consUntil = g.consolidationUntilDay.safeOptionalInt ?? 0
        let prevOwner = g.previousOwner.optionalString ?? ""
        let legalOwner = p.legalOwner.optionalString ?? ""

        if capturedDay > 0 && day < consUntil {
            let progress = Double(max(0, day - capturedDay)) / Double(max(1, consUntil - capturedDay))
            let emFort = max(0.38, min(0.95, (g.emergencyFort.optionalNumber ?? 0.45) + progress * 0.45))
            // 原主反攻因熟悉地形与民心内应，初始抵抗较完整要塞略低（0.52–0.82），绝不为 0
            let homelandBoost = (attackerNation == prevOwner || attackerNation == legalOwner) ? 0.88 : 0.96
            return max(0.42, min(1.05, emFort * homelandBoost * (0.65 + fill * 0.45)))
        }
        return max(0.65, min(1.42, 0.82 + fill * 0.52))
    }

    /// 结算一次攻城齐射脉冲中的「守军抵抗、城防破壁速率修正、守军杀伤与反击伤亡」。
    /// 返回：
    /// - `siegeDamageScale`: 乘到 `assault` 破城伤害上的系数（解围战中压制至 0.28，巩固期反攻为 1.45–1.72，坚城满编为 0.72–0.95）；
    /// - `garrisonCounterCasualties`: 城内守备军凭借城墙向攻城军团造成的真实反击伤亡人数。
    public static func applySiegePulse(
        _ r: JS,
        province p: JS,
        provinceId pid: String,
        attackerArmy a: JS,
        attackerNation: String,
        rawAssault: Double,
        defendersPresent: Bool,
        day: Int,
        soa: WorldSoA? = nil,
        reliefContact: Bool? = nil
    ) -> (siegeDamageScale: Double, garrisonCounterCasualties: Int, mode: SiegeEngagementMode) {
        guard isEnabled(r) else { return (1.0, 0, defendersPresent ? .regularSiege : .emptyCityTakeover) }

        let g = ensureGarrison(r, province: p, provinceId: pid, day: day, soa: soa)
        let mode = classifyEngagement(
            r, province: p, provinceId: pid,
            attackerNation: attackerNation,
            defendersPresent: defendersPresent,
            day: day, soa: soa, reliefContact: reliefContact
        )
        let curTroops = max(0.0, g.troops.optionalNumber ?? 0.0)
        let maxT = max(1.0, g.maxTroops.optionalNumber ?? 800.0)
        let fill = min(1.0, curTroops / maxT)
        let defLevel = CombatReader.effectiveProvinceDefense(r.upperCombat.isNull ? JS.null : r.upperCombat.provinces[pid])

        // 1. 若触发里应外合解围战，记录战史日志（每 10 天至多记一条，避免刷屏）
        if mode == .reliefPincer {
            let lastLog = g.reliefLoggedDay.safeOptionalInt ?? -999
            if day - lastLog >= 10 {
                g.reliefLoggedDay = JS(day)
                let pName = p.fieldString("name")
                Daily.event(
                    r, "battle",
                    "\(pName)解围会战 · 里应外合",
                    "友军援兵抵达被围的\(pName)，城内 \(Int(curTroops)) 守备军开城策应夹击围城敌军，攻城受阻！"
                )
            }
        }

        // 2. 计算破城效率倍率
        var scale = 1.0
        switch mode {
        case .emptyCityTakeover:
            scale = 2.5
        case .reliefPincer:
            // 援军就在城下与围城敌军交火：敌军被迫分兵迎战援军，破城进展降至 28%！
            scale = 0.28
        case .counterSiege:
            // 城破后援军迟到：敌占领军虽已布防但工事未固、民心不附，反攻围城快于强攻坚城（1.42×–1.72×），但绝非秒翻！
            let capturedDay = g.capturedDay.safeOptionalInt ?? day
            let consUntil = max(capturedDay + 1, g.consolidationUntilDay.safeOptionalInt ?? (day + 14))
            let frac = Double(max(0, day - capturedDay)) / Double(max(1, consUntil - capturedDay))
            let freshFactor = 1.72 - frac * 0.30 // 刚失陷第 1 天 1.72×，临近巩固完毕 1.42×
            let garrisonBrake = 1.0 - fill * 0.18
            scale = max(1.15, min(1.75, freshFactor * garrisonBrake))
        case .regularSiege:
            // 满编坚城守军显著迟滞强攻（0.68×–1.05×）
            scale = max(0.68, min(1.08, 1.06 - fill * 0.32 - max(0.0, defLevel - 2.0) * 0.025))
        }

        // 3. 攻城损耗城内守备军（攻方越强、炮火越猛，城内守备军减员越快）
        var counterLoss = 0
        if curTroops > 0.0 && rawAssault > 0.0 {
            let attackerTroops = max(100.0, a.troops.asNumber)
            let forceRatio = min(4.0, max(0.25, attackerTroops / max(400.0, curTroops)))
            // 每次齐射脉冲对守城卫戍部队造成约 45–420 真实减员
            let garrisonDamage = min(curTroops, max(28.0, (rawAssault * 1.45 + sqrt(attackerTroops) * 2.2) * (mode == .counterSiege ? 1.25 : 0.92) * (0.65 + forceRatio * 0.25)))
            let nextTroops = max(0.0, curTroops - garrisonDamage)
            g.troops = JS(nextTroops.rounded())
            let curMorale = max(0.0, g.morale.optionalNumber ?? 75.0)
            g.morale = JS(max(12.0, curMorale - (mode == .counterSiege ? 4.2 : 2.6)))

            // 守军依托城墙火网反击攻城军团（每轮损耗攻方真实兵员，防 1 支残兵无伤白嫖坚城！）
            if mode != .emptyCityTakeover && curTroops >= 150.0 {
                let fortPower = 1.0 + max(0.0, defLevel - 1.0) * 0.18
                let rawCounter = (sqrt(curTroops) * 1.85 * fortPower) * (mode == .counterSiege ? 0.68 : 1.0)
                let capped = min(attackerTroops * 0.065, max(12.0, rawCounter))
                counterLoss = Int(capped.rounded())
                if counterLoss > 0 {
                    let rem = max(1.0, attackerTroops - Double(counterLoss))
                    a.troops = JS(rem)
                }
            }
        }

        return (scale, counterLoss, mode)
    }

    /// 城破易主回调：从攻克该州的胜军中自动分兵留守（10%–14%）、建立战地临时工事与 14–28 天占领巩固期，并记录易手历史。
    public static func onProvinceCaptured(
        _ r: JS,
        province p: JS,
        provinceId pid: String,
        oldController: String,
        newController: String,
        capturingArmies: [JS],
        day: Int,
        soa: WorldSoA? = nil
    ) -> (detachedTroops: Int, consolidationDays: Int) {
        guard isEnabled(r) else { return (0, 0) }
        if r.regimes.garrisons.isNull { r.regimes.garrisons = .object() }

        let defObj = r.upperCombat.isNull ? JS.null : r.upperCombat.provinces[pid]
        let defLevel = CombatReader.effectiveProvinceDefense(defObj)
        let maxCap = maxGarrisonCapacity(r, province: p, provinceId: pid, soa: soa)

        // 从参与破城的友军军团按比例分出占领留守卫戍兵力（总计 10%–14%，绝不抽干野战军团，保底留 350 战斗力）
        let desiredFraction: Double = defLevel >= 4.0 ? 0.14 : (defLevel >= 2.0 ? 0.12 : 0.10)
        let targetGarrisonCap = min(maxCap > 0 ? maxCap * 0.72 : 3_000.0, 4_200.0)
        var totalDetached = 0.0

        // 按兵力降序确定性分兵，避免小残团被抽空
        let sortedArmies = capturingArmies
            .filter { $0.troops.asNumber > 220.0 && $0.fieldString("status") != "destroyed" }
            .sorted { a, b in
                let ta = a.troops.asNumber, tb = b.troops.asNumber
                return ta != tb ? ta > tb : Collate.less(a.fieldString("id"), b.fieldString("id"))
            }

        for a in sortedArmies where totalDetached < targetGarrisonCap {
            let cur = a.troops.asNumber
            let keepFloor = cur >= 900.0 ? 450.0 : max(180.0, cur * 0.75)
            let spare = max(0.0, cur - keepFloor)
            guard spare >= 60.0 else { continue }
            let want = min(spare, min(cur * desiredFraction, targetGarrisonCap - totalDetached))
            if want >= 40.0 {
                a.troops = JS((cur - want).rounded())
                totalDetached += want
            }
        }

        // 若所有攻城军团都极小（< 500），也由随军宪兵/地方接管队维持最低 220 人临时警备，除非后续被打光或断粮
        let finalGarrison = max(sortedArmies.isEmpty ? 0.0 : 220.0, totalDetached.rounded())
        let consolidationDays = min(28, max(14, 14 + Int((defLevel * 1.6).rounded())))

        let g = r.regimes.garrisons[pid].isNull ? JS.object() : r.regimes.garrisons[pid]
        let existingFlips = g.flips.isArray ? g.flips.asArray.compactMap(\.safeOptionalInt) : []
        var recentFlips = existingFlips.filter { day - $0 <= 45 }
        recentFlips.append(day)

        g.troops = JS(finalGarrison)
        g.maxTroops = JS(maxCap)
        g.morale = JS(68.0)
        g.controller = JS(newController)
        g.previousOwner = JS(oldController)
        g.capturedDay = JS(day)
        g.consolidationUntilDay = JS(day + consolidationDays)
        g.emergencyFort = JS(0.45)
        g.flips = .array(recentFlips.map(JS.init))
        g.reliefLoggedDay = JS(-999)
        r.regimes.garrisons[pid] = g

        return (Int(finalGarrison), consolidationDays)
    }

    /// 供 `CombatReader.inputs(...)` 调用：计算当前省份是否正爆发「里应外合解围战」，返回对交战双方攻防的真实修正倍率。
    /// - 攻方（围城敌军）：遭遇城内守军出城夹击 + 外部援军正面冲击 → 攻防承受 −16%～−26%（倍率 0.74–0.84）；
    /// - 守方（解围友军）：与城内守备军里应外合 → 攻防获得 +10%～+18%（倍率 1.10–1.18）。
    public static func reliefBattleCombatMultiplier(
        _ r: JS,
        provinceId pid: String,
        provinceController ctrl: String,
        armyNation: String
    ) -> (attackMult: Double, defenseMult: Double) {
        guard isEnabled(r), !r.occupation.isNull, !r.occupation.sieges.isNull, r.occupation.sieges.length > 0 else {
            return (1.0, 1.0)
        }
        // 检查该州是否正处于活跃围城中且控制者仍是守城方
        var underSiege = false
        for sg in r.occupation.sieges.asArray {
            if sg.fieldString("provinceId") == pid && sg.fieldString("controller") == ctrl {
                underSiege = true
                break
            }
        }
        guard underSiege else { return (1.0, 1.0) }
        guard let snap = snapshot(r, provinceId: pid), snap.troops > 200.0 else { return (1.0, 1.0) }

        let strengthFactor = min(1.0, snap.fillRatio * 0.7 + min(1.0, snap.troops / 2_400.0) * 0.3)
        if armyNation == ctrl || RunWindow.access(r, armyNation, ctrl) {
            // 解围友军获得里应外合协同加成
            let bonus = 1.08 + strengthFactor * 0.10 // 1.08 .. 1.18
            return (bonus, bonus)
        } else if RunWindow.atWar(r, armyNation, ctrl) {
            // 围城敌军腹背受敌
            let penalty = 0.84 - strengthFactor * 0.10 // 0.74 .. 0.84
            return (penalty, penalty)
        }
        return (1.0, 1.0)
    }

    /// 每日守备军自然补员、临时工事硬化与巩固期推进（在 `Daily.settle` 中调用，O(已追踪州数)，极低开销）。
    public static func dailyTick(_ r: JS, soa: WorldSoA) {
        guard isEnabled(r), !r.regimes.garrisons.isNull else { return }
        let day = r.world.day.asInt

        // 收集当日正在被围攻的州集合
        var besieged = Set<String>()
        if !r.occupation.isNull && !r.occupation.sieges.isNull {
            for sg in r.occupation.sieges.asArray {
                besieged.insert(sg.fieldString("provinceId"))
            }
        }

        let provs = r.world.provinces.asArray
        let hasBesieged = !besieged.isEmpty
        // v39.2.2：各州守备恢复互相完全独立，省去每日全表 Collate.less 排序；满兵满士气满工事的和平州 O(1) 早退，仅缺编时查灾荒。
        for pid in r.regimes.garrisons.objectKeys {
            let g = r.regimes.garrisons[pid]
            guard !g.isNull, let pi = soa.provIndex[pid], pi >= 0 && pi < provs.count else { continue }
            let p = provs[pi]
            let ctrl = p.fieldString("controller")
            if g.controller.optionalString != ctrl {
                g.controller = JS(ctrl)
            }
            let maxT = max(0.0, g.maxTroops.optionalNumber ?? maxGarrisonCapacity(r, province: p, provinceId: pid, soa: soa))
            if maxT <= 0.0 { continue }

            // 若未被围城，守备军每日稳步恢复并加固战地工事
            if !hasBesieged || !besieged.contains(pid) {
                let cur = max(0.0, g.troops.optionalNumber ?? 0.0)
                let curMorale = g.morale.optionalNumber ?? 70.0
                let emFort = g.emergencyFort.optionalNumber ?? 1.0
                if cur >= maxT && curMorale >= 85.0 && emFort >= 1.0 { continue }
                if cur < maxT {
                    let consUntil = g.consolidationUntilDay.safeOptionalInt ?? 0
                    let isConsolidating = day < consUntil
                    // 若城内已有同国灾荒（瘟疫/饥荒），恢复减半
                    let dis = Regimes.disasterAt(r, pid)
                    let disMult = (dis == "famine" || dis == "plague") ? 0.35 : 1.0
                    let rate = (isConsolidating ? 0.036 : 0.048) * disMult
                    let gain = max(18.0, maxT * rate)
                    g.troops = JS.num(min(maxT, (cur + gain).rounded()))
                }
                if curMorale < 85.0 {
                    g.morale = JS.num(min(85.0, curMorale + 2.0))
                }
                if emFort < 1.0 {
                    g.emergencyFort = JS.num(min(1.0, emFort + 0.035))
                }
            } else {
                // 被围且港口遭敌封锁时，城内守备军承受额外断粮损耗
                if MaritimeWarfare.isPortBlockaded(r, provinceId: pid, landOwner: ctrl) {
                    let cur = max(0.0, g.troops.optionalNumber ?? 0.0)
                    if cur > 0 {
                        g.troops = JS(max(0.0, (cur - max(15.0, cur * 0.025)).rounded()))
                    }
                }
            }
        }
    }

    /// 供军队 AI 与反拉锯规划器读取：估算攻克目标州所需的安全最低总兵力（野战敌军 + 守备军折算 + 城防系数 + 防乒乓溢价）。
    public static func recommendedAssaultTroops(
        _ r: JS,
        provinceId pid: String,
        enemyFieldTroops: Double,
        attackerNation: String,
        day: Int
    ) -> (requiredTroops: Double, isRecentlyFlippedHotspot: Bool, isConsolidatingTarget: Bool, garrisonTroops: Double) {
        let defLevel = CombatReader.effectiveProvinceDefense(r.upperCombat.isNull ? JS.null : r.upperCombat.provinces[pid])
        let snap = snapshot(r, provinceId: pid, day: day)
        let gar = snap?.troops ?? 650.0
        let cons = snap?.isConsolidating(day: day) ?? false
        let flips = snap?.recentFlipCount ?? 0

        // 城防守军折合野战等效战力：完整要塞 1.15×，巩固期临时工事仅 0.72×
        let fortMult = cons ? (0.72 + max(0.0, defLevel - 1.0) * 0.08) : (1.0 + max(0.0, defLevel - 1.0) * 0.16)
        let garEquiv = gar * fortMult
        let fieldEquiv = enemyFieldTroops * (1.0 + max(0.0, defLevel - 1.0) * 0.12)
        // 若过去 45 天反复易手 ≥ 2 次，要求 AI 必须先集中 ≥ 1.38× 压倒性兵力再一次拿下，彻底刹住“拉锯乒乓”！
        let antiPingPongFactor: Double = flips >= 3 ? 1.48 : (flips == 2 ? 1.35 : 1.18)
        let required = max(400.0, (fieldEquiv + garEquiv) * antiPingPongFactor)
        return (required, flips >= 2, cons, gar)
    }

    /// 统计窗口内城池易手次数（用于防拉锯乒乓与战史判定）。
    private static func countRecentFlips(_ arr: JS, currentDay: Int, windowDays: Int) -> Int {
        guard arr.isArray else { return 0 }
        var cnt = 0
        for item in arr.asArray {
            if let d = item.safeOptionalInt, currentDay - d <= windowDays && d <= currentDay {
                cnt += 1
            }
        }
        return cnt
    }
}
