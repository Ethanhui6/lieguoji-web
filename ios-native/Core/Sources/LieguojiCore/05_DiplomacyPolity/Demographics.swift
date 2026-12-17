import Foundation

/// v17.6.0 州郡多民族 / 多文化构成比与治边三策（#155 / #156）：
/// - 每州动态维护多民族人口构成比（总和 100%），边疆与新征服州郡自然保留原住民与周边邻州文化占比；
/// - 异民族/异文化占比真实影响本州税赋效率、征兵潜力与起事风险；
/// - 支持三项互斥治边政策：怀柔自治（稳民心降税损）、文化融合（稳步同化）、移民实边（高速同化+强防，略增军费与短期民怨）；
/// - 严格仅在 App 模式（`UnitKinds.enabled && r.regimes.enabled`）生效，绝不破坏网页逐字节黄金测试。
public enum Demographics {

    public enum EthnicPolicy: String, Codable, CaseIterable, Sendable {
        case autonomy   = "autonomy"    // 怀柔自治
        case assimilate = "assimilate"  // 文化融合
        case colonize   = "colonize"    // 移民实边

        public var label: String {
            switch self {
            case .autonomy:   return "怀柔自治"
            case .assimilate: return "文化融合"
            case .colonize:   return "移民实边"
            }
        }

        public var summary: String {
            switch self {
            case .autonomy:   return "尊重地方风俗：异族起事风险 −45%，税赋折损减半，保留多元文化格局。"
            case .assimilate: return "兴学通商教化：主体民族占比每月 +1.2%，税赋与兵源逐年归正。"
            case .colonize:   return "屯田实边迁民：主体民族占比每月 +2.5% 且城防稳固，但短期民怨略升。"
            }
        }

        /// 每月向统治国主体文化的同化速率（百分点/月）
        public var monthlyShiftPct: Double {
            switch self {
            case .autonomy:   return 0.0
            case .assimilate: return 1.2
            case .colonize:   return 2.5
            }
        }

        /// 异民族引发的民变风险倍率
        public var unrestMultiplier: Double {
            switch self {
            case .autonomy:   return 0.55
            case .assimilate: return 1.00
            case .colonize:   return 1.35
            }
        }

        /// 异民族税赋/征兵惩罚折减系数（越小惩罚越轻）
        public var penaltyFactor: Double {
            switch self {
            case .autonomy:   return 0.50
            case .assimilate: return 0.85
            case .colonize:   return 1.00
            }
        }
    }

    public struct Share: Codable, Sendable, Equatable {
        public let culture: String
        public let label: String
        public let percent: Int
        public let isRulerCulture: Bool
    }

    public struct Snapshot: Sendable {
        public let shares: [Share]
        public let policy: EthnicPolicy
        public let rulerSharePct: Int
        public let taxMultiplier: Double
        public let manpowerMultiplier: Double
        public let unrestDelta: Double
    }

    public static func cultureLabel(_ raw: String) -> String {
        switch raw.lowercased() {
        case "chinese":    return "华夏"
        case "japanese":   return "大和"
        case "korean":     return "高丽"
        case "mongol":     return "蒙古"
        case "turkic":     return "突厥"
        case "tibetan":    return "吐蕃"
        case "vietnamese": return "越族"
        case "indian":     return "天竺"
        case "arab":       return "大食"
        case "persian":    return "波斯"
        case "egyptian":   return "埃及"
        case "roman", "italian": return "拉丁"
        case "greek":      return "希腊"
        case "french":     return "法兰西"
        case "german":     return "日耳曼"
        case "english":    return "盎格鲁"
        case "spanish":    return "伊比利亚"
        case "portuguese": return "葡西"
        case "slavic":     return "斯拉夫"
        case "polish":     return "波兰"
        case "hungarian":  return "马扎尔"
        case "norse":      return "北欧"
        case "dutch":      return "尼德兰"
        case "aztec":      return "纳瓦"
        case "inca":       return "克丘亚"
        case "manchu":     return "满洲"
        default:           return raw.isEmpty ? "土著" : raw
        }
    }

    private static func stateCulture(_ r: JS, nationId: String?) -> String {
        guard let nid = nationId, !nid.isEmpty, !r.civilization.isNull, !r.civilization.nations.isNull else {
            return "chinese"
        }
        let c = r.civilization.nations[nid].cultureId.optionalString ?? ""
        return c.isEmpty ? "chinese" : c
    }

    private static func provinceBaseCulture(_ r: JS, province p: JS, cityByProv: [String: [JS]]? = nil) -> String {
        if let cid = p.cultureId.optionalString, !cid.isEmpty { return cid }
        let pid = p.fieldString("id")
        if let cityByProv {
            if let list = cityByProv[pid] {
                for c in list {
                    if let cc = c.cultureId.optionalString, !cc.isEmpty { return cc }
                }
            }
        } else if !r.world.cities.isNull {
            for c in r.world.cities.asArray where c.provinceId.optionalString == pid {
                if let cc = c.cultureId.optionalString, !cc.isEmpty { return cc }
            }
        }
        return stateCulture(r, nationId: p.legalOwner.optionalString ?? p.controller.optionalString)
    }

    /// 惰性初始化并读取指定州郡的多民族账本记录（不改动未启用 App 规则的世界；v39.0.8：使用 O(1) provinceIndexById 与预分组 cityByProv 彻底消灭月结 O(P²) 扫全图！）。
    @discardableResult
    public static func ensureRecord(_ r: JS, province p: JS, cityByProv: [String: [JS]]? = nil, stateCultureOverride: String? = nil) -> JS {
        let pid = p.fieldString("id")
        if r.regimes.isNull { Regimes.enable(r) }
        if r.regimes.demographics.isNull { r.regimes.demographics = .object() }
        let existing = r.regimes.demographics[pid]
        if !existing.isNull && !existing.shares.isNull {
            return existing
        }

        let rec = initialRecord(r, province: p, cityByProv: cityByProv, stateCultureOverride: stateCultureOverride)
        r.regimes.demographics[pid] = rec
        return rec
    }

    // The province page may be the first reader on day zero. Derive the same
    // shares for display without starting a ledger or enabling a game system.
    private static func initialRecord(_ r: JS, province p: JS, cityByProv: [String: [JS]]? = nil,
                                      stateCultureOverride: String? = nil) -> JS {
        let pid = p.fieldString("id")
        let baseCult = provinceBaseCulture(r, province: p, cityByProv: cityByProv)
        let ctrlCult = (stateCultureOverride != nil && !(stateCultureOverride!.isEmpty))
            ? stateCultureOverride!
            : stateCulture(r, nationId: p.controller.optionalString)

        // 扫描接壤邻州文化，构筑真实边疆混居梯度（O(degree) 替代 O(P) 全图字典重建！）
        var neighborCults = [String]()
        if !p.neighbors.isNull && !r.world.provinces.isNull {
            let provsArr = r.world.provinces.asArray
            let idxById = RunWindow.provinceIndexById(r)
            for nbJS in p.neighbors.asArray {
                if let nbId = nbJS.optionalString, let nbIdx = idxById[nbId], nbIdx >= 0 && nbIdx < provsArr.count {
                    let nc = stateCulture(r, nationId: provsArr[nbIdx].controller.optionalString)
                    if nc != baseCult && !neighborCults.contains(nc) {
                        neighborCults.append(nc)
                    }
                }
            }
        }

        let seedHash = Int(Opening.hash("demo|\(pid)|\(baseCult)") % 100)
        var rawWeights: [(String, Double)] = []
        if ctrlCult != baseCult {
            // 异族统治/新占州郡：原住民仍占主体（62%–76%），统治民族占 16%–26%
            let rulerShare = Double(16 + (seedHash % 11))
            let secondary = neighborCults.first(where: { $0 != ctrlCult })
            if let sec = secondary {
                let secShare = Double(8 + (seedHash % 7))
                rawWeights = [(baseCult, max(50.0, 100.0 - rulerShare - secShare)), (ctrlCult, rulerShare), (sec, secShare)]
            } else {
                rawWeights = [(baseCult, 100.0 - rulerShare), (ctrlCult, rulerShare)]
            }
        } else if !neighborCults.isEmpty {
            // 接壤边疆州：主体文化 72%–86%，周边民族自然混居 14%–28%
            let minor1 = neighborCults[0]
            let m1Share = Double(12 + (seedHash % 12))
            if neighborCults.count >= 2 {
                let minor2 = neighborCults[1]
                let m2Share = Double(5 + (seedHash % 6))
                rawWeights = [(baseCult, max(62.0, 100.0 - m1Share - m2Share)), (minor1, m1Share), (minor2, m2Share)]
            } else {
                rawWeights = [(baseCult, 100.0 - m1Share), (minor1, m1Share)]
            }
        } else {
            // 腹心核心州：主体文化 92%–100%
            let h = seedHash % 10
            if h < 4 {
                rawWeights = [(baseCult, 100.0)]
            } else {
                let minorPool = ["chinese", "turkic", "mongol", "slavic", "german", "french", "arab", "greek"]
                let fallbackMinor = minorPool[seedHash % minorPool.count]
                if fallbackMinor == baseCult {
                    rawWeights = [(baseCult, 100.0)]
                } else {
                    let mShare = Double(5 + (seedHash % 6))
                    rawWeights = [(baseCult, 100.0 - mShare), (fallbackMinor, mShare)]
                }
            }
        }

        let rec = JS.object()
        let sharesObj = JS.object()
        for (c, v) in rawWeights where v > 0.1 {
            sharesObj[c] = JS(v)
        }
        rec.shares = sharesObj
        rec.policy = JS(EthnicPolicy.assimilate.rawValue)
        return rec
    }

    public static func policy(_ r: JS, provinceId: String) -> EthnicPolicy {
        guard !r.regimes.isNull, !r.regimes.demographics.isNull,
              let raw = r.regimes.demographics[provinceId].policy.optionalString,
              let parsed = EthnicPolicy(rawValue: raw) else {
            return .assimilate
        }
        return parsed
    }

    /// 切换指定州郡的治边民族政策（怀柔自治 / 文化融合 / 移民实边）。
    @discardableResult
    public static func setPolicy(_ r: JS, provinceIndex: Int, policy rawPolicy: String) -> (ok: Bool, reason: String) {
        guard !r.world.isNull, r.world.provinces.asArray.indices.contains(provinceIndex) else {
            return (false, "目标州郡不存在。")
        }
        guard let pol = EthnicPolicy(rawValue: rawPolicy) else {
            return (false, "未知治边政策：\(rawPolicy)。")
        }
        let p = r.world.provinces[provinceIndex]
        let rec = ensureRecord(r, province: p)
        rec.policy = JS(pol.rawValue)
        let pname = p.name.optionalString ?? p.id.asString
        if let ctrl = p.controller.optionalString, !ctrl.isEmpty {
            _ = People.recordHistory(
                r, kind: "politics",
                text: "\(Vassals.name(r, ctrl))在\(pname)改行「\(pol.label)」治边策",
                reason: pol.summary,
                nations: [ctrl],
                province: p.id.asString
            )
        }
        return (true, "\(pname)已施行「\(pol.label)」：\(pol.summary)")
    }

    /// 计算州郡实时民族快照、税赋/征兵倍率与民变偏移。
    public static func snapshot(_ r: JS, province p: JS) -> Snapshot {
        let stored = r.regimes.demographics[p.id.asString]
        let rec = stored.shares.isNull ? initialRecord(r, province: p) : stored
        let pol = policy(r, provinceId: p.id.asString)
        let rulerCult = stateCulture(r, nationId: p.controller.optionalString)
        let entries = rec.shares.objectEntries.compactMap { k, v -> (String, Double)? in
            guard let n = v.optionalNumber, n.isFinite, n > 0.1 else { return nil }
            return (k, n)
        }
        let total = max(1.0, entries.reduce(0.0) { $0 + $1.1 })
        var sorted = entries.sorted { $0.1 > $1.1 }
        if sorted.isEmpty { sorted = [(rulerCult, 100.0)] }

        var shares: [Share] = []
        var sumPct = 0
        var rulerPct = 0
        for (idx, item) in sorted.prefix(4).enumerated() {
            let pct: Int
            if idx == min(3, sorted.count - 1) {
                pct = max(1, 100 - sumPct)
            } else {
                pct = max(1, Int((item.1 / total * 100.0).rounded()))
            }
            sumPct += pct
            let isRuler = item.0 == rulerCult
            if isRuler { rulerPct += pct }
            shares.append(Share(culture: item.0, label: cultureLabel(item.0), percent: pct, isRulerCulture: isRuler))
        }
        // 若主体民族未入前四，也计入其实际占比
        if !shares.contains(where: { $0.isRulerCulture }),
           let rawRuler = rec.shares[rulerCult].optionalNumber, rawRuler.isFinite, rawRuler > 0 {
            rulerPct = max(0, min(100, Int((rawRuler / total * 100.0).rounded())))
        }

        let minorityRatio = max(0.0, min(1.0, Double(100 - rulerPct) / 100.0))
        // 异民族影响：最高税赋折损 -24%，征兵折损 -28%，可由怀柔自治减半
        let taxPenalty = minorityRatio * 0.24 * pol.penaltyFactor
        let mpPenalty = minorityRatio * 0.28 * pol.penaltyFactor
        let unrestDelta = minorityRatio * 18.0 * pol.unrestMultiplier - (pol == .autonomy ? 4.0 : 0.0)

        return Snapshot(
            shares: shares,
            policy: pol,
            rulerSharePct: rulerPct,
            taxMultiplier: max(0.72, 1.0 - taxPenalty),
            manpowerMultiplier: max(0.68, 1.0 - mpPenalty),
            unrestDelta: unrestDelta
        )
    }

    /// v39.0.8：月结财政热路径专用零分配税率读取（与 `snapshot(r, province: p).taxMultiplier` 数学 100% 一致，免构造/排序 `[Share]` 与标签文案）。
    public static func taxMultiplierFast(_ r: JS, province p: JS, cityByProv: [String: [JS]]? = nil, stateCultureOverride: String? = nil) -> Double {
        let rec = ensureRecord(r, province: p, cityByProv: cityByProv, stateCultureOverride: stateCultureOverride)
        let pol: EthnicPolicy = rec.policy.optionalString.flatMap(EthnicPolicy.init(rawValue:)) ?? .assimilate
        let rulerCult = (stateCultureOverride != nil && !(stateCultureOverride!.isEmpty))
            ? stateCultureOverride!
            : stateCulture(r, nationId: p.controller.optionalString)
        let sharesObj = rec.shares
        var total = 0.0
        var count = 0
        var rulerVal = 0.0
        var hasRuler = false
        sharesObj.forEachEntry { k, v in
            if let n = v.optionalNumber, n.isFinite, n > 0.1 {
                total += n
                count += 1
                if k == rulerCult { rulerVal = n; hasRuler = true }
            }
        }
        let rulerPct: Int
        if count == 0 {
            rulerPct = 100
        } else if count == 1 {
            rulerPct = hasRuler ? 100 : 0
        } else if count <= 4 {
            // 仅当 count <= 4 且需精确复用第 4 项余数取整逻辑时与 snapshot 完全对齐
            let safeTotal = max(1.0, total)
            if hasRuler {
                var items = [(String, Double)]()
                items.reserveCapacity(count)
                sharesObj.forEachEntry { k, v in
                    if let n = v.optionalNumber, n.isFinite, n > 0.1 { items.append((k, n)) }
                }
                items.sort { $0.1 > $1.1 }
                var sumPct = 0
                var rPct = 0
                for idx in 0..<items.count {
                    let pct = (idx == items.count - 1) ? max(1, 100 - sumPct) : max(1, Int((items[idx].1 / safeTotal * 100.0).rounded()))
                    sumPct += pct
                    if items[idx].0 == rulerCult { rPct += pct }
                }
                rulerPct = rPct
            } else {
                rulerPct = 0
            }
        } else {
            rulerPct = hasRuler ? max(0, min(100, Int((rulerVal / max(1.0, total) * 100.0).rounded()))) : 0
        }
        let minorityRatio = max(0.0, min(1.0, Double(100 - rulerPct) / 100.0))
        return max(0.72, 1.0 - minorityRatio * 0.24 * pol.penaltyFactor)
    }

    /// 供经济/征兵/叛乱模块快速查询的综合税赋倍率（仅 App 模式生效）。
    public static func provinceTaxMultiplier(_ r: JS, provinceId: String) -> Double {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy,
              !r.world.isNull, let p = r.world.provinces.asArray.first(where: { $0.id.asString == provinceId }) else {
            return 1.0
        }
        return snapshot(r, province: p).taxMultiplier
    }

    /// 供 `Commands.province(_:)` 导出的州郡多民族 JSON 结构。
    public static func provinceJS(_ r: JS, province p: JS) -> JS {
        let snap = snapshot(r, province: p)
        let o = JS.object()
        o.policy = JS(snap.policy.rawValue)
        o.policyLabel = JS(snap.policy.label)
        o.policySummary = JS(snap.policy.summary)
        o.rulerSharePct = JS(snap.rulerSharePct)
        o.taxPct = JS(Int(((snap.taxMultiplier - 1.0) * 100.0).rounded()))
        o.manpowerPct = JS(Int(((snap.manpowerMultiplier - 1.0) * 100.0).rounded()))
        o.unrestDelta = JS(Int(snap.unrestDelta.rounded()))
        o.shares = .array(snap.shares.map { s in
            let e = JS.object()
            e.culture = JS(s.culture)
            e.label = JS(s.label)
            e.percent = JS(s.percent)
            e.isRuler = JS(s.isRulerCulture)
            return e
        })
        return o
    }

    /// 每月推进州郡文化融合 / 移民实边演进（每 3 个月批量步进一次以保持极低开销）。
    public static func month(_ r: JS, key: Int) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy, !r.world.isNull else { return }
        guard key % 3 == 0 else { return }
        if r.regimes.demographics.isNull { r.regimes.demographics = .object() }

        for p in r.world.provinces.asArray {
            let pid = p.id.asString
            guard let ctrl = p.controller.optionalString, !ctrl.isEmpty else { continue }
            let rec = ensureRecord(r, province: p)
            let pol = policy(r, provinceId: pid)
            let shift = pol.monthlyShiftPct * 3.0 // 季步进等效 3 个月
            guard shift > 0.01 else { continue }

            let rulerCult = stateCulture(r, nationId: ctrl)
            var map = [String: Double]()
            var total = 0.0
            for (k, v) in rec.shares.objectEntries {
                if let n = v.optionalNumber, n.isFinite, n > 0.05 {
                    map[k] = n
                    total += n
                }
            }
            guard total > 0.1 else { continue }
            let curRuler = map[rulerCult] ?? 0.0
            let curPct = curRuler / total * 100.0
            guard curPct < 98.5 else { continue }

            let actualGain = min(shift, 100.0 - curPct)
            let nonRulerTotal = max(0.001, total - curRuler)
            let targetRuler = (curPct + actualGain)
            let remainScale = max(0.0, 100.0 - targetRuler) / nonRulerTotal

            let newShares = JS.object()
            newShares[rulerCult] = JS(targetRuler)
            for (k, v) in map where k != rulerCult {
                let nextVal = v * remainScale
                if nextVal >= 0.8 { newShares[k] = JS(nextVal) }
            }
            rec.shares = newShares

            // 移民实边在边疆州每月略微夯实城防（上限 4 级）
            if pol == .colonize && !r.upperCombat.isNull && !r.upperCombat.provinces[pid].isNull {
                let curDef = r.upperCombat.provinces[pid].storedDefense.optionalNumber ?? 1.0
                if curDef < 4.0 {
                    r.upperCombat.provinces[pid].storedDefense = JS(min(4.0, curDef + 0.15))
                }
            }
        }
    }
}
