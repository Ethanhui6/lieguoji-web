import Foundation

/// v38.0.8：真实宏观经济核算引擎（App 模式专属，零触碰网页黄金基准 `Treasury.settle`）。
/// 彻底废除原作「国库超 20,000 金即硬砍 95% 月收入」的反直觉截断惩罚，代之以：
/// 1. 清晰透明的四维财政入项：农业地税 + 工业/工坊产值 + 实体商路关税 + 海疆渔盐与海峡通行税；
/// 2. 劳动力与兵役挤占：现役陆海军总员额占适龄劳动人口过高时，农业与民用工业产值真实承压；
/// 3. 工业动员体制（民生建设 / 农工并重 / 战时工业 / 全面总动员）：民用民生与军工爆兵的真实取舍；
/// 4. 温和连续的通胀曲线与主权信用评级（AAA → D）：杜绝一刀切黑盒扣钱，战债、重税与过度动员会平缓推高物价并削弱购买力。
public enum MacroEconomy {

    public enum IndustrialMode: String, CaseIterable, Codable, Sendable {
        case civilian = "civilian"
        case balanced = "balanced"
        case war      = "war"
        case total    = "total"

        public var label: String {
            switch self {
            case .civilian: return "民生建设"
            case .balanced: return "农工并重"
            case .war:      return "战时工业"
            case .total:    return "全面总动员"
            }
        }

        public var summary: String {
            switch self {
            case .civilian: return "民用产值 +18%，通胀缓降，兵员训练稍缓"
            case .balanced: return "农工商均衡运转，通胀与军费维持常态"
            case .war:      return "军工效率 +25%、军费 −12%，民用商税 −12%，通胀缓慢抬升"
            case .total:    return "倾国备战军费 −22%，但民用产值 −28%、劳动力紧张且通胀加剧"
            }
        }

        public var civilMultiplier: Double {
            switch self {
            case .civilian: return 1.18
            case .balanced: return 1.00
            case .war:      return 0.88
            case .total:    return 0.72
            }
        }

        public var industryMultiplier: Double {
            switch self {
            case .civilian: return 1.06
            case .balanced: return 1.00
            case .war:      return 1.25
            case .total:    return 1.38
            }
        }

        public var armyCostMultiplier: Double {
            switch self {
            case .civilian: return 1.04
            case .balanced: return 1.00
            case .war:      return 0.88
            case .total:    return 0.78
            }
        }

        public var inflationDriftPerMonth: Double {
            switch self {
            case .civilian: return -0.14
            case .balanced: return -0.04
            case .war:      return 0.14
            case .total:    return 0.34
            }
        }
    }

    public struct MacroBreakdown: Sendable, Equatable {
        public let agricultureIncome: Double
        public let industryIncome: Double
        public let commerceIncome: Double
        public let maritimeIncome: Double
        public let straitTollIncome: Double
        public let raidingPrizeIncome: Double
        public let grossIncome: Double
        public let inflationPct: Double
        public let purchasingPowerFactor: Double
        public let mobilizationPct: Double
        public let workforceEfficiency: Double
        public let adjustedArmyCost: Int
        public let netBeforeArmy: Int
        public let finalGold: Int
        public let battleModifier: Double
        public let creditRating: String
        public let industrialMode: IndustrialMode
    }

    public static func mode(_ r: JS, nationId: String) -> IndustrialMode {
        guard !r.regimes.isNull, !r.regimes.industrialMode.isNull,
              let raw = r.regimes.industrialMode[nationId].optionalString,
              let m = IndustrialMode(rawValue: raw) else {
            return .balanced
        }
        return m
    }

    public static func setMode(_ r: JS, nationId: String, mode: IndustrialMode) {
        Regimes.enable(r)
        if r.regimes.industrialMode.isNull { r.regimes.industrialMode = JS.object() }
        r.regimes.industrialMode[nationId] = JS(mode.rawValue)
    }

    public static func inflation(_ r: JS, nationId: String) -> Double {
        guard !r.regimes.isNull, !r.regimes.macroInflation.isNull,
              let v = r.regimes.macroInflation[nationId].optionalNumber, v.isFinite else {
            return 1.5
        }
        return max(0.0, min(35.0, v))
    }

    public static func setInflation(_ r: JS, nationId: String, value: Double) {
        guard !r.regimes.isNull else { return }
        if r.regimes.macroInflation.isNull { r.regimes.macroInflation = JS.object() }
        let clamped = max(0.0, min(35.0, value.isFinite ? value : 1.5))
        r.regimes.macroInflation[nationId] = JS((clamped * 10.0).rounded() / 10.0)
    }

    public static func creditRating(debt: Double, monthlyIncome: Double, inflationPct: Double, gold: Double) -> String {
        let safeMonthly = max(10.0, monthlyIncome)
        let debtMonths = max(0.0, debt) / safeMonthly
        if gold < -safeMonthly * 12 || debtMonths >= 42 { return "D" }
        if debtMonths >= 30 || inflationPct >= 22 { return "CCC" }
        if debtMonths >= 20 || inflationPct >= 14 { return "B" }
        if debtMonths >= 12 || inflationPct >= 9 { return "BB" }
        if debtMonths >= 6 || inflationPct >= 5 { return "BBB" }
        if debtMonths >= 2 { return "A" }
        if gold >= safeMonthly * 6 && inflationPct < 3.0 { return "AAA" }
        return "AA"
    }

    /// 评估国家当前实时宏观经济指标（纯读、可用于财政面板展示或月度结算；v38.3.4 支持月结共享预聚合人口/舰队/商路/海权快照，将 O(N·P) 降为 O(P + N)！）。
    public static func evaluate(
        _ r: JS,
        nationId: String,
        baseLandTax: Double,
        rawArmyCost: Int,
        openingGold: Int,
        production: Double,
        ethnic: String,
        updateInflation: Bool,
        precomputedPop: Double? = nil,
        precomputedFleetCrew: Double? = nil,
        soa existingSoA: WorldSoA? = nil,
        store existingStore: NativeWorldStore? = nil,
        tradeSnap existingTradeSnap: TradeRoutes.WorldTradeSnapshot? = nil,
        maritimeSnap existingMaritimeSnap: MaritimeTerritory.WorldMaritimeSnapshot? = nil
    ) -> MacroBreakdown {
        let indMode = mode(r, nationId: nationId)
        let era = HistoricalEra.current(r)

        // 1. 人口与现役军力劳动力挤占计算
        let soa = existingSoA ?? WorldSoA.shared(for: r)
        let store = existingStore ?? NativeWorldStore.shared(for: r, soa: soa)
        let nIdx = soa.nationIndex[nationId]
        let totalPop: Double
        if let pre = precomputedPop {
            totalPop = pre
        } else {
            var sum = 0.0
            let ownedProvs = Regimes.monthLand(r, nationId)
            var popByProv = [String: Double]()
            for s in r.world.statecraft.provinces.asArray {
                popByProv[s.provinceId.asString] = s.population.optionalNumber ?? 0
            }
            for p in ownedProvs {
                sum += max(0.0, popByProv[p.id.asString] ?? 0)
            }
            totalPop = sum
        }
        let metrics = nIdx.map { store.metrics(forNationIndex: $0) }
        let activeTroops = Double(metrics?.totalTroops ?? 0)
        let activeFleetCrew: Double
        if let preCrew = precomputedFleetCrew {
            activeFleetCrew = preCrew
        } else if let m = metrics {
            activeFleetCrew = Double(m.fleetShips) * 120.0
        } else {
            activeFleetCrew = Naval.fleets(r)
                .filter { $0.nationId.optionalString == nationId && $0.status.asString != "lost" }
                .reduce(0.0) { $0 + Double(max(0, $1.ships.asInt)) * 120.0 }
        }
        let laborPool = max(12_000.0, totalPop * 0.42)
        let mobRatio = max(0.0, min(0.65, (activeTroops + activeFleetCrew) / laborPool))
        let mobilizationPct = (mobRatio * 1000.0).rounded() / 10.0

        // 现役占比 <= 8% 零挤占；8%–25% 温和回落；>25% 进入劳力紧张区间（下限 0.62）
        let workforceEff: Double
        if mobRatio <= 0.08 {
            workforceEff = 1.0
        } else if mobRatio <= 0.25 {
            workforceEff = 1.0 - (mobRatio - 0.08) * 1.25
        } else {
            workforceEff = max(0.62, 0.7875 - (mobRatio - 0.25) * 0.65)
        }

        // 2. 四维国民生产入项（彻底取代旧 20,000 金 95% 悬崖截断）
        let baseTax = max(0.0, baseLandTax.isFinite ? baseLandTax : 0.0)
        let econTech = Double(max(1, WorldDepth.techLevel(r, nation: nationId, branch: .economy)))
        let indShare: Double
        switch era {
        case .antiquity: indShare = 0.16
        case .medieval:  indShare = 0.22
        case .gunpowder: indShare = 0.34
        case .ww1:       indShare = 0.48
        case .ww2:       indShare = 0.56
        case .modern:    indShare = 0.68
        }

        let agriShare = max(0.28, 1.0 - indShare * 0.55)
        let agricultureIncome = (baseTax * agriShare * workforceEff * indMode.civilMultiplier).rounded()
        let industryIncome = (baseTax * indShare * (0.85 + econTech * 0.09) * indMode.industryMultiplier * (0.45 + 0.55 * workforceEff)).rounded()

        let tradeNet = (existingTradeSnap ?? TradeRoutes.evaluate(r, soa: soa)).networks[nationId]
        let tradeRate = Trade.share(r, nationId).rate
        let routeGold = (tradeNet?.landRouteIncome ?? 0) + (tradeNet?.seaRouteIncome ?? 0)
        let tariffGold = baseTax * tradeRate * 0.55
        let commerceIncome = ((routeGold + tariffGold) * indMode.civilMultiplier).rounded()

        let maritimeStatus = (existingMaritimeSnap ?? MaritimeTerritory.evaluate(r, soa: soa)).nations[nationId]
        let fisheryAndOffshore = (maritimeStatus?.fisheryYield ?? 0) + (maritimeStatus?.offshoreYield ?? 0)
        let straitTolls = tradeNet?.straitTollIncome ?? 0
        let raidingPrize = tradeNet?.raidingPrizeIncome ?? 0
        let maritimeIncome = (fisheryAndOffshore + straitTolls + raidingPrize).rounded()

        let gross = max(0.0, agricultureIncome + industryIncome + commerceIncome + maritimeIncome)

        // 3. 通胀动态演化与温和购买力折算
        var inf = inflation(r, nationId: nationId)
        if updateInflation {
            let debt = max(0.0, Regimes.debt(r, nationId))
            let debtMonths = debt / max(20.0, gross)
            let taxKey = Finance.policy(r, nationId).key
            var drift = indMode.inflationDriftPerMonth
            if debtMonths > 12 { drift += min(0.45, (debtMonths - 12) * 0.015) }
            if taxKey == "heavy" { drift += 0.08 }
            else if taxKey == "light" { drift -= 0.06 }
            if Double(openingGold) > max(60_000.0, gross * 36.0) {
                // 国库极度充裕时仅产生极温和的货币贬值（绝非旧版 95% 没收！）
                drift += 0.06
            }
            if mobRatio > 0.16 { drift += (mobRatio - 0.16) * 0.65 }
            inf = max(0.5, min(35.0, inf + drift))
            setInflation(r, nationId: nationId, value: inf)
        }
        // 购买力系数：通胀 2% → ×0.98，通胀 10% → ×0.89，通胀 25% → ×0.77（平滑合理）
        let purchasingPower = max(0.65, min(1.02, 1.0 / (1.0 + max(0.0, inf - 1.0) * 0.012)))
        let netBeforeArmy = Int((gross * purchasingPower).rounded())
        let adjArmyCost = max(0, Int((Double(rawArmyCost) * indMode.armyCostMultiplier).rounded()))

        var finalGold = openingGold + netBeforeArmy
        let debtFloor = -max(15_000, netBeforeArmy * 18)
        if finalGold < debtFloor { finalGold = debtFloor }
        let battle = Treasury.goldBattleModifier(gold: finalGold, production: production, ethnic: ethnic)
        finalGold -= adjArmyCost

        let debtVal = max(0.0, Regimes.debt(r, nationId))
        let rating = creditRating(debt: debtVal, monthlyIncome: Double(netBeforeArmy), inflationPct: inf, gold: Double(finalGold))

        return MacroBreakdown(
            agricultureIncome: agricultureIncome,
            industryIncome: industryIncome,
            commerceIncome: commerceIncome,
            maritimeIncome: maritimeIncome,
            straitTollIncome: straitTolls,
            raidingPrizeIncome: raidingPrize,
            grossIncome: gross,
            inflationPct: (inf * 10.0).rounded() / 10.0,
            purchasingPowerFactor: (purchasingPower * 100.0).rounded() / 100.0,
            mobilizationPct: mobilizationPct,
            workforceEfficiency: (workforceEff * 100.0).rounded() / 100.0,
            adjustedArmyCost: adjArmyCost,
            netBeforeArmy: netBeforeArmy,
            finalGold: finalGold,
            battleModifier: battle,
            creditRating: rating,
            industrialMode: indMode
        )
    }
}
