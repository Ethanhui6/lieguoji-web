import Foundation

/// 财政 (app rules): the tax policy each state may set, the treasury's monthly record, and the
/// ledger the original keeps (land taxes, the hoard's diminishing return, army upkeep, the treasury's
/// weight in battle) read out for the nation page.
public enum Finance {
    /// 轻徭薄赋, 常税, 重税: income, destiny and the people's growth each month.
    public static let policies: [(key: String, name: String, income: Double, destiny: Double, growth: Double)] = [
        ("light", "轻徭薄赋", -0.2, 0.1, 0.0015), ("normal", "常税", 0, 0, 0), ("heavy", "重税", 0.3, -0.15, -0.0015),
    ]
    static func policy(_ r: JS, _ id: String) -> (key: String, name: String, income: Double, destiny: Double, growth: Double) {
        let key = r.regimes.isNull ? "normal" : r.regimes.tax[id].optionalString ?? "normal"
        return policies.first { $0.key == key } ?? policies[1]
    }

    /// Once a month per state: the tax policy's effects, then the treasury into the 24-month record.
    static func month(_ r: JS, _ id: String, addGold: (Double) -> Void, addDestiny: (Double) -> Void) {
        let p = policy(r, id)
        if p.income != 0 { addGold(p.income) }
        if p.destiny != 0 { addDestiny(p.destiny) }
        // 海港功能③：港口遭封锁或敌占时，按受阻港口比例真实削减沿岸产出/海贸税赋并加剧厌战国运下滑
        let portImpact = MaritimeWarfare.portEconomicImpact(r, nation: id)
        if portImpact.incomePenalty > 0 { addGold(-portImpact.incomePenalty) }
        if portImpact.destinyDrain > 0 { addDestiny(-portImpact.destinyDrain) }
        // v17.1.0 性能与人口真实度修复：优先复用月度预索引避免 O(N×P) 扫描；加入州郡承载上限阻尼与 NaN 防护，杜绝轻税人口无限指数爆炸或重税人口跌穿底线！
        let landProvs: [JS] = {
            if let idx = Regimes.currentMonthIndex, idx.matches(r) {
                return idx.provincesByNation[id] ?? []
            }
            return r.world.provinces.asArray.filter { $0.controller.optionalString == id }
        }()
        if p.growth != 0 && !landProvs.isEmpty {
            let owned = Set(landProvs.map(\.id.asString))
            for s in r.world.statecraft.provinces.asArray where owned.contains(s.provinceId.asString) {
                let rawPop = s.population.optionalNumber ?? 0
                let curPop = rawPop.isFinite ? max(100.0, rawPop) : 100.0
                let pid = s.provinceId.asString
                let rawCap = (!r.finance.isNull && !r.finance.provinces[pid].isNull) ? (r.finance.provinces[pid].maxPopulation.optionalNumber ?? 0) : 0
                let cap = rawCap.isFinite && rawCap > 1000 ? rawCap * 1.45 : max(500_000.0, curPop * 1.5)
                var rate = p.growth
                if rate > 0 {
                    // 逻辑斯蒂承载力阻尼：越接近生态承载上限，自然增长越趋于平缓
                    let load = curPop / max(1.0, cap)
                    if load >= 1.0 { rate = 0 }
                    else if load > 0.7 { rate *= max(0.1, (1.0 - load) / 0.3) }
                } else if curPop <= 2_500 {
                    rate *= 0.25
                }
                let nextPop = max(100.0, min(cap, (curPop * (1.0 + rate)).rounded()))
                s.population = JS(nextPop)
            }
        }
        // 腐化度 (the original's Corruption): drifts each month toward what the state's size, taxes and
        // government make it, eats into the income and, when severe, the state's fortune.
        // v17.1.0：纳入治政科技（statecraft）与近现代官僚承载力，避免现代大疆域国家因州数多被错误锁死在 95% 严重腐败！
        let c = corruption(r, id), land = Double(landProvs.count)
        let statecraftTech = WorldDepth.techLevel(r, nation: id, branch: .statecraft)
        let landScale = HistoricalEra.current(r).isModernEra ? 0.42 : 0.85
        let techRelief = Double(max(0, statecraftTech - 1)) * 3.5
        let rawTarget = 8 + land * landScale - techRelief + (p.key == "heavy" ? 12 : p.key == "light" ? -6 : 0) - Offices.governance(r, id) * 28 + Regimes.reformSum(r, id).corruption + (Regimes.governing(r, id)?.corruption ?? 0) + (Regimes.stateCreed(r, id)?.corruption ?? 0)
        let target = max(0, min(95, rawTarget.isFinite ? rawTarget : 15))
        let nextCorr = c + (target - c) * 0.06
        setCorruption(r, id, nextCorr.isFinite ? nextCorr : c)
        let now = corruption(r, id)
        if now > 15 { addGold(-now / 250) }
        if now >= 65 { addDestiny(-(now - 60) / 200) }
        if r.regimes.treasury.isNull { r.regimes.treasury = JS.object() }
        var record = r.regimes.treasury[id].isNull ? [JS]() : r.regimes.treasury[id].asArray
        let rawGold = r.finance.nations[id].gold.optionalNumber ?? 0
        record.append(JS((rawGold.isFinite ? rawGold : 0).rounded()))
        r.regimes.treasury[id] = .array(Array(record.suffix(24)))
    }
}

extension Finance {
    static func corruption(_ r: JS, _ id: String) -> Double { r.regimes.isNull || r.regimes.corruption.isNull ? 10 : r.regimes.corruption[id].optionalNumber ?? 10 }
    static func setCorruption(_ r: JS, _ id: String, _ v: Double) {
        if r.regimes.corruption.isNull { r.regimes.corruption = JS.object() }
        r.regimes.corruption[id] = JS((max(0, min(100, v)) * 10).rounded() / 10)
    }
    /// The original's four levels.
    static func corruptionLevel(_ v: Double) -> String { v < 20 ? "政治清明" : v < 40 ? "轻度腐败" : v < 65 ? "中度腐败" : "严重腐败" }
}

extension NativeEngine {
    /// 降低腐败 / 加深腐败: an inquest costs four months of income and lowers it by 15; or raise it by 15 (自定义).
    public func changeCorruption(_ index: Int, lower: Bool) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(index), !r.regimes.isNull else { return (false, "国家不存在。") }
        let id = nations[index].id.asString, fin = r.finance.nations[id], c = Finance.corruption(r, id)
        if lower {
            let cost = max(50, (fin.goldPerMonth.optionalNumber ?? 0) * 4).rounded()
            guard (fin.gold.optionalNumber ?? 0) >= cost else { return (false, "国库不足 \(Int(cost)) 金，无法整肃吏治。") }
            fin.gold = JS((fin.gold.optionalNumber ?? 0) - cost)
            Finance.setCorruption(r, id, c - 15)
            return (true, "整肃吏治，耗金 \(Int(cost))，腐化度降至 \(Int(Finance.corruption(r, id)))。")
        }
        Finance.setCorruption(r, id, c + 15)
        return (true, "腐化度升至 \(Int(Finance.corruption(r, id)))。")
    }
    /// 财政 of one state: treasury and its record, net monthly income, land taxes, the hoard factor,
    /// army upkeep, trade, the tax policy and the treasury's battle multiplier.
    public func financeInfo(_ index: Int) -> Data? {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(index) else { return nil }
        let id = nations[index].id.asString, n = r.finance.nations[id], l = n.ledger, o = JS.object()
        o.gold = JS(n.gold.optionalNumber ?? 0)
        o.net = JS(n.goldPerMonth.optionalNumber ?? 0)
        o.taxes = JS(l.baseIncome.optionalNumber ?? 0)
        o.hoard = JS(l.inventoryFactor.optionalNumber ?? 1)
        o.army = JS(n.armyCostGold.optionalNumber ?? 0)
        o.battle = JS(n.goldBattleModifier.optionalNumber ?? 1)
        let trade = Trade.share(r, id)
        o.trade = JS(((n.goldPerMonth.optionalNumber ?? 0) * trade.rate).rounded())
        let p = Finance.policy(r, id)
        o.policy = JS(p.key); o.policyName = JS(p.name)
        let corruption = Finance.corruption(r, id)
        o.corruption = JS(corruption); o.corruptionLevel = JS(Finance.corruptionLevel(corruption))
        // 国债（防 income ≤ 0 除零产生 Infinity/NaN 污染 JSON）
        let owedRaw = Regimes.debt(r, id), incomeRaw = Regimes.monthlyIncome(r, id)
        let owed = owedRaw.isFinite ? max(0, owedRaw) : 0
        let safeIncome = (incomeRaw.isFinite && incomeRaw > 1.0) ? incomeRaw : 1.0
        let rateRaw = Regimes.interestRate(r, id)
        let safeRate = rateRaw.isFinite ? max(0, rateRaw) : 0
        o.debt = JS(owed); o.interest = JS((owed * safeRate).rounded()); o.debtLevel = JS(Regimes.debtLevel(r, id)); o.debtMonths = JS((owed / safeIncome).rounded())
        o.record = r.regimes.isNull || r.regimes.treasury[id].isNull ? .array() : r.regimes.treasury[id]
        // v38.0.8 / v38.0.9：四维宏观经济与海疆海峡财政明细（实时兜底估算，首月亦可见完整数据）
        let rawTax = l.baseIncome.optionalNumber ?? (n.goldPerMonth.optionalNumber ?? 0)
        let rawArmy = Int((n.armyCostGold.optionalNumber ?? 0).rounded())
        let rawOpen = Int((n.gold.optionalNumber ?? 0).rounded())
        let ethnic = r.economy.nations[id].ethnic.optionalString ?? "Other"
        let polity = r.upperCombat.nations[id].polity.optionalString ?? ""
        let prod = Daily.goldProduction[polity] ?? 1.0
        let macro = MacroEconomy.evaluate(r, nationId: id, baseLandTax: rawTax, rawArmyCost: rawArmy, openingGold: rawOpen, production: prod, ethnic: ethnic, updateInflation: false)
        o.agriculture = JS(l.agriculture.optionalNumber ?? macro.agricultureIncome)
        o.industry = JS(l.industry.optionalNumber ?? macro.industryIncome)
        o.commerce = JS(l.commerce.optionalNumber ?? macro.commerceIncome)
        o.maritime = JS(l.maritime.optionalNumber ?? macro.maritimeIncome)
        o.straitTolls = JS(l.straitTolls.optionalNumber ?? macro.straitTollIncome)
        o.raidingPrize = JS(l.raidingPrize.optionalNumber ?? macro.raidingPrizeIncome)
        o.priceIndex = JS(l.priceIndex.optionalNumber ?? macro.inflationPct)
        o.purchasingPower = JS(macro.purchasingPowerFactor)
        o.mobilizationPct = JS(l.mobilizationPct.optionalNumber ?? macro.mobilizationPct)
        o.workforceEff = JS(l.workforceEff.optionalNumber ?? macro.workforceEfficiency)
        o.creditRating = JS(l.creditRating.optionalString ?? macro.creditRating)
        let curMode = MacroEconomy.mode(r, nationId: id)
        o.industrialMode = JS(curMode.rawValue)
        o.industrialModeName = JS(curMode.label)
        if let mStat = MaritimeTerritory.evaluate(r).nations[id] {
            o.seaControlPct = JS(mStat.seaControlPct)
            o.controlledStraits = .array(mStat.controlledStraits.map { JS($0) })
        }
        return Data(o.json.utf8)
    }
    /// 纪年: an era name and the year this one should read as (display only; the simulation's clock is untouched).
    public func setCalendar(era: String, year: Int?) -> (ok: Bool, reason: String) {
        let r = run
        Regimes.enable(r)
        let c = JS.object()
        c.era = JS(String(era.trimmingCharacters(in: .whitespacesAndNewlines).prefix(6)))
        let now = r.life.currentDate.year.asInt
        c.offset = JS(year.map { $0 - now } ?? (r.regimes.calendar.isNull ? 0 : r.regimes.calendar.offset.asInt))
        r.regimes.calendar = c
        return (true, "纪年已改。")
    }
    /// 编辑行省文化: the culture of a province's city (the culture view and the people born there follow it).
    public func setCityCulture(_ province: Int, _ culture: String) -> (ok: Bool, reason: String) {
        let r = run, provinces = r.world.provinces.asArray
        guard provinces.indices.contains(province), !culture.isEmpty else { return (false, "州郡或文化无效。") }
        let pid = provinces[province].id.asString
        guard let city = r.world.cities.asArray.first(where: { $0.provinceId.asString == pid }) else { return (false, "此州郡没有城市。") }
        let c = r.civilization.cities[city.id.asString]
        guard !c.isNull else { return (false, "此城没有文化记录。") }
        c.cultureId = JS(culture)
        return (true, "本地文化已更改。")
    }
    /// 税率: light, normal or heavy.
    public func setTax(_ index: Int, _ policy: String) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(index), Finance.policies.contains(where: { $0.key == policy }) else { return (false, "无此税制。") }
        Regimes.enable(r)
        if r.regimes.tax.isNull { r.regimes.tax = JS.object() }
        r.regimes.tax[nations[index].id.asString] = JS(policy)
        return (true, "税制改为\(Finance.policies.first { $0.key == policy }!.name)。")
    }

    /// v38.0.8：切换国家工业动员体制（民生建设 / 农工并重 / 战时工业 / 全面总动员）。
    public func setIndustrialMode(_ index: Int, _ modeKey: String) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(index), let mode = MacroEconomy.IndustrialMode(rawValue: modeKey) else {
            return (false, "工业体制无效。")
        }
        MacroEconomy.setMode(r, nationId: nations[index].id.asString, mode: mode)
        return (true, "经济体制已切换为「\(mode.label)」。")
    }
}
