import Foundation

/// 陆军深度战术体系（战阵、战场军令、老兵四阶勋阶、陆海补给线与兵种相克明细）
/// 与海军完全体扩展（1–3 级船坞升级、主动新建舰队/定制造舰队列、海域制海权、提督四大专属特技）。
/// 全部规则严格限制在 App 模式（`UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy`），
/// 保证网页逐字节黄金测试 100% 零改动。
public enum ArmyTactics {
    public enum Formation: String, CaseIterable, Sendable {
        case standard = "standard"
        case wedge    = "wedge"
        case crane    = "crane"
        case phalanx  = "phalanx"
        case skirmish = "skirmish"

        public var label: String {
            switch self {
            case .standard: return "常规阵"
            case .wedge:    return "锋矢突击"
            case .crane:    return "鹤翼包抄"
            case .phalanx:  return "铁壁方阵"
            case .skirmish: return "游击袭扰"
            }
        }
        public var short: String {
            switch self {
            case .standard: return "常规"
            case .wedge:    return "锋矢"
            case .crane:    return "鹤翼"
            case .phalanx:  return "方阵"
            case .skirmish: return "游击"
            }
        }
        public var note: String {
            switch self {
            case .standard: return "均衡攻守，无额外损耗"
            case .wedge:    return "进攻 +16% · 行速 +8% · 防御 −10%（骑兵进攻再 +6%）"
            case .crane:    return "进攻 +10% · 攻城破防 +14% · 粮耗 +10%"
            case .phalanx:  return "防御 +20% · 抗骑冲击 +25% · 行速 −12%"
            case .skirmish: return "行速 +16% · 粮耗 −20% · 恶劣地形损兵减半 · 攻防 −6%"
            }
        }
        public var attackFactor: Double {
            switch self {
            case .standard: return 1.00
            case .wedge:    return 1.16
            case .crane:    return 1.10
            case .phalanx:  return 0.96
            case .skirmish: return 0.94
            }
        }
        public var defenseFactor: Double {
            switch self {
            case .standard: return 1.00
            case .wedge:    return 0.90
            case .crane:    return 1.02
            case .phalanx:  return 1.20
            case .skirmish: return 0.94
            }
        }
        public var siegeFactor: Double {
            switch self {
            case .crane:    return 1.14
            case .wedge:    return 1.06
            case .skirmish: return 0.90
            default:        return 1.00
            }
        }
        public var speedFactor: Double {
            switch self {
            case .standard: return 1.00
            case .wedge:    return 1.08
            case .crane:    return 0.98
            case .phalanx:  return 0.88
            case .skirmish: return 1.16
            }
        }
        public var supplyDrainFactor: Double {
            switch self {
            case .crane:    return 1.10
            case .skirmish: return 0.80
            default:        return 1.00
            }
        }
    }

    public enum FieldOrder: String, CaseIterable, Sendable {
        case normal      = "normal"
        case forcedMarch = "forcedMarch"
        case entrench    = "entrench"
        case scorched    = "scorched"

        public var label: String {
            switch self {
            case .normal:      return "常备军令"
            case .forcedMarch: return "急行军"
            case .entrench:    return "扎营坚壁"
            case .scorched:    return "焦土清野"
            }
        }
        public var note: String {
            switch self {
            case .normal:      return "常规行止与补给节奏"
            case .forcedMarch: return "行速 +35% · 防御 −18% · 每日耗粮 +50% 与士气 −2"
            case .entrench:    return "就地筑垒：防御 +30% · 每日回士气 +6、补粮 +8"
            case .scorched:    return "坚壁清野：防御 +12% · 同州敌军每日额外掉粮 12、士气 −4"
            }
        }
        public var speedFactor: Double {
            switch self {
            case .forcedMarch: return 1.35
            case .entrench:    return 0.45
            default:           return 1.00
            }
        }
        public var defenseFactor: Double {
            switch self {
            case .forcedMarch: return 0.82
            case .entrench:    return 1.30
            case .scorched:    return 1.12
            case .normal:      return 1.00
            }
        }
    }

    public enum SupplyState: String, Sendable {
        case full     = "full"
        case strained = "strained"
        case cut      = "cut"

        public var label: String {
            switch self {
            case .full:     return "补给充沛"
            case .strained: return "补给吃紧"
            case .cut:      return "断粮孤悬"
            }
        }
        public var combatFactor: Double {
            switch self {
            case .full:     return 1.00
            case .strained: return 0.94
            case .cut:      return 0.84
            }
        }
    }

    public static func formation(_ r: JS, armyId: String) -> Formation {
        guard !r.regimes.isNull, !r.regimes.armyTactics.isNull,
              let raw = r.regimes.armyTactics[armyId].formation.optionalString,
              let f = Formation(rawValue: raw) else { return .standard }
        return f
    }

    public static func fieldOrder(_ r: JS, armyId: String) -> FieldOrder {
        guard !r.regimes.isNull, !r.regimes.armyTactics.isNull,
              let raw = r.regimes.armyTactics[armyId].order.optionalString,
              let o = FieldOrder(rawValue: raw) else { return .normal }
        return o
    }

    /// 四阶老兵勋阶称谓（0 新募 / 1 精锐 / 2 百战 / 3 虎贲或近卫）及攻防战力加成。
    public static func veterancyInfo(_ r: JS, armyId: String, nationId: String, isRepublicanOverride: Bool? = nil) -> (rank: Int, label: String, combatPct: Int, battles: Int) {
        let rank = ArmyLedger.rank(r, armyId)
        let battles = (!r.regimes.isNull && !r.regimes.record.isNull) ? Int(r.regimes.record[armyId].battles.optionalNumber ?? 0) : 0
        let isRep: Bool
        if let ov = isRepublicanOverride {
            isRep = ov
        } else {
            let civ = r.civilization.nations[nationId]
            let style = r.regimes.isNull ? nil : Regimes.style(r, nationId).id
            isRep = LocalizationEngine.lexicon(culture: civ.cultureId.optionalString, polity: civ.polity.optionalString, style: style).isRepublican
        }
        let topName = isRep ? "近卫劲旅" : "虎贲劲旅"
        let labels = ["新募", "精锐", "百战", topName]
        let bonuses = [0, 8, 16, 26]
        let idx = max(0, min(3, rank))
        return (idx, labels[idx], bonuses[idx], battles)
    }

    /// v16.5.0 基于 `WorldSoA` 的单步/单日共享补给与多跳粮道上下文：
    /// O(1) `UInt64` 位图交战/通行判定 + CSR 扁平多源 BFS 全图补给线解算（单国 < 0.02ms，零 JS 嵌套查表）。
    public struct SupplyContext {
        public let soa: WorldSoA
        private(set) var friendlyArmyMaskByNation: [Int: ContiguousArray<UInt8>] = [:]

        public init(_ r: JS, soa existing: WorldSoA? = nil, space: [Armies.Located]? = nil) {
            let built = existing ?? WorldSoA.shared(for: r)
            self.soa = built
            guard let space else { return }
            // 通过 Dictionary 的可写下标就地置位，避免每支军队写入都复制全州数组。
            for v in space {
                let a = v.army
                let status = a.fieldString("status")
                guard a.fieldNumber("troops") > 0, status != "destroyed", status != "retreating",
                      let p = v.province, let pi = built.provIndex[p.fieldString("id")],
                      let ni = built.nationIndex[a.fieldString("nationId")] else { continue }
                friendlyArmyMaskByNation[ni, default: ContiguousArray(repeating: 0, count: built.provinceCount)][pi] = 1
            }
        }

        mutating func hasAccess(_ r: JS, nation: String, controller: String) -> Bool {
            soa.hasAccess(nation, controller)
        }

        mutating func isAtWar(_ a: String, _ b: String) -> Bool {
            soa.isAtWar(a, b)
        }

        mutating func supplyField(_ r: JS, nation: String) -> WorldSoA.SupplyField? {
            guard let nIdx = soa.nationIndex[nation] else { return nil }
            return soa.supplyField(r, nationIdx: nIdx, friendlyOccupiedMask: friendlyArmyMaskByNation[nIdx])
        }
    }

    /// 实时判定某支军队的陆海补给状态与最近补给来源州索引（供战斗惩罚与大地图绘制陆海补给线）。
    public static func supplyStatus(_ r: JS, army: JS, provinceIndex: Int?) -> (state: SupplyState, originProvince: Int?, reason: String) {
        let useRelays = UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy
        var ctx = SupplyContext(r, space: useRelays ? Armies.space(r) : nil)
        return supplyStatus(r, army: army, provinceIndex: provinceIndex, ctx: &ctx)
    }

    public static func supplyStatus(_ r: JS, army: JS, provinceIndex: Int?, ctx: inout SupplyContext, includeReason: Bool = true) -> (state: SupplyState, originProvince: Int?, reason: String) {
        let id = army.id.asString
        let nation = army.nationId.asString
        let supplies = army.supplies.optionalNumber ?? 100
        let soa = ctx.soa

        if !r.regimes.isNull, !r.regimes.seaSupplyCut.isNull, r.regimes.seaSupplyCut[id].isTruthy {
            return (.cut, nil, "前线港口或后方通道失效，海外补给中断（攻防 −16%）")
        }
        guard let q = provinceIndex, q >= 0, q < soa.provinceCount else {
            // A paid meal covers today even with depleted packs. It does not restore
            // the army reserve or override an explicit disruption of sea supply.
            let trip = r.regimes.passages[id]
            if trip.loaded.isTruthy, trip.provisionDay.safeOptionalInt == r.world.day.asInt,
               trip.fieldNumber("provisionPaid") > 0, trip.provisionPaid.optionalNumber == trip.provisionDemand.optionalNumber {
                return (supplies < 55 ? .strained : .full, nil, "今日口粮已从承运舰队支取，随军储备另计。")
            }
            return (supplies < 25 ? .cut : supplies < 55 ? .strained : .full, nil, "渡海航行中，依赖随船口粮")
        }
        guard let field = ctx.supplyField(r, nation: nation), q < field.hops.count else {
            return (supplies < 25 ? .cut : .strained, nil, "补给信息待核定")
        }
        let hops = field.hops[q]
        let orig = Int(field.origin[q])
        let origOpt: Int? = (orig >= 0 && orig < soa.provinceCount) ? orig : nil
        let viaSea = field.viaSea[q] == 1

        if hops == 0 {
            return (supplies < 22 ? .strained : .full, q, "驻于本国或友邦境，粮道通畅")
        }
        if viaSea && hops <= 3 {
            let hubName = origOpt.map { soa.provNames[$0] } ?? "母港"
            return (supplies < 22 ? .cut : (hops <= 2 && supplies >= 50 ? .full : .strained), origOpt, includeReason ? (supplies < 22 ? "通往\(hubName)的海路可用，随军存粮已不足" : "经\(hubName)海路接应，消耗随军存粮") : "")
        }
        if hops == 1 {
            let hubName = origOpt.map { soa.provNames[$0] } ?? "邻州"
            return (supplies < 20 ? .cut : supplies < 52 ? .strained : .full, origOpt, includeReason ? "由邻州\(hubName)陆路输粮（1 跳粮道）" : "")
        }
        if hops <= 3 {
            let hubName = origOpt.map { soa.provNames[$0] } ?? "后方"
            return (supplies < 26 ? .cut : .strained, origOpt, includeReason ? "粮道延展 \(hops) 跳，经\(hubName)转运补给" : "")
        }
        if hops <= 5 {
            let hubName = origOpt.map { soa.provNames[$0] } ?? "后方"
            return (supplies < 35 ? .cut : .strained, origOpt, includeReason ? "深纵粮道拉长至 \(hops) 跳（源\(hubName)），补给吃紧" : "")
        }
        // 无陆海连通：孤军深入敌后，断粮围困
        if supplies < 42 {
            return (.cut, nil, "深入敌后且无陆海粮道连通，陷入断粮围困（攻防 −16%）")
        }
        return (.strained, nil, "深入敌后，仅凭随军辎重维持")
    }

    /// 判定军队是否陷入实质合围（身处敌控州，四周邻州皆非己方/友邦实控，且当地无可用未封锁海路退路）。
    public static func isEncircled(_ r: JS, army: JS, provinceIndex: Int?) -> Bool {
        var ctx = SupplyContext(r)
        return isEncircled(r, army: army, provinceIndex: provinceIndex, ctx: &ctx)
    }

    public static func isEncircled(_ r: JS, army: JS, provinceIndex: Int?, ctx: inout SupplyContext) -> Bool {
        guard let q = provinceIndex, q >= 0, q < ctx.soa.provinceCount else { return false }
        let nation = army.nationId.asString
        if let nIdx = ctx.soa.nationIndex[nation] {
            return ctx.soa.isProvinceEncircled(r, nationIdx: nIdx, provIdx: q)
        }
        // Fallback when `r.world.nations` does not yet contain `nation` (e.g., synthetic fixtures or transient rebels).
        let provinces = r.world.provinces.asArray
        guard q < provinces.count else { return false }
        let curCtrl = provinces[q].controller.optionalString ?? ""
        if curCtrl == nation { return false }
        let lo = Int(ctx.soa.adjOffsets[q])
        let hi = Int(ctx.soa.adjOffsets[q + 1])
        for e in lo..<hi {
            let nb = Int(ctx.soa.adjList[e])
            if nb >= 0 && nb < provinces.count, provinces[nb].controller.optionalString == nation {
                return false
            }
        }
        if (!UnitKinds.enabled || !r.regimes.enabled.isTruthy) && ctx.soa.provIsPort[q] != 0 {
            let unblocked = MaritimeWarfare.unblockedFriendlyPortIndices(r, nation: nation)
            if !unblocked.isEmpty && !ctx.soa.isPortBlockaded(r, provIdx: q) { return false }
        }
        return true
    }

    /// 每日结算：战场军令（急行军士气/粮耗、扎营休整回复、焦土坚壁消耗同州敌军）、多跳粮道消耗、隆冬/荒漠围城补给衰减与断粮孤军消耗。
    /// v38.3.5：惰性构造 `SupplyContext` + 纯整型 `g.provinces[v.cell]` 查州 + `objectCount > 0` 短路焦土/断补表，本土满粮日零堆分配！
    public static func dailyTick(_ r: JS, soa existingSoA: WorldSoA? = nil, space existingSpace: [Armies.Located]? = nil) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return }
        guard let bridge = Armies.bridge else { return }
        let space = existingSpace ?? Armies.space(r)
        let soa = existingSoA ?? WorldSoA.shared(for: r)
        var lazySupplyCtx: SupplyContext? = nil
        func ensureSupplyCtx() -> SupplyContext {
            if let existing = lazySupplyCtx { return existing }
            let built = SupplyContext(r, soa: soa, space: space)
            lazySupplyCtx = built
            return built
        }
        let pidToIndex = soa.provIndex
        var grainHoldingsByNation = [String: Int]()
        let season = WorldSeason.of(month: r.life.currentDate.month.asInt)
        let g = bridge.graph
        let gProvs = g.provinces
        let pCount = soa.provinceCount
        let soaCtrl = soa.provController
        let soaNationIdx = soa.nationIndex

        // 统计正在围城的州索引（用于在恶劣天气/断粮时结算真实围城损耗）
        var siegedProvIdx = Set<Int>()
        if r.occupation.sieges.length > 0 {
            for sg in r.occupation.sieges.asArray where sg.fieldNumber("resistance") < sg.fieldNumber("maximum") {
                if let pi = pidToIndex[sg.fieldString("provinceId")] { siegedProvIdx.insert(pi) }
            }
        }
        let hasAnySiege = !siegedProvIdx.isEmpty

        // v24.0.0/v38.3.5：仅当存在非空战阵/军令表时才扫描焦土驻军，消除常规日 500 次空表查询！
        let tacticsObj = r.regimes.armyTactics
        let hasTacticsTable = !tacticsObj.isNull && tacticsObj.objectCount > 0
        var scorchedProvinces = [Int: Set<Int>]() // provIdx -> nationIdx set
        if hasTacticsTable {
            for v in space where v.army.fieldNumber("troops") > 0 && v.army.fieldString("status") != "destroyed" {
                let aid = v.army.fieldString("id")
                if fieldOrder(r, armyId: aid) == .scorched {
                    let q: Int? = (v.cell >= 0 && v.cell < gProvs.count && gProvs[v.cell] >= 0) ? Int(gProvs[v.cell]) : v.province.flatMap { pidToIndex[$0.fieldString("id")] }
                    if let pIdx = q, let nIdx = soaNationIdx[v.army.fieldString("nationId")] {
                        scorchedProvinces[pIdx, default: []].insert(nIdx)
                    }
                }
            }
        }
        let hasAnyScorch = !scorchedProvinces.isEmpty
        let seaCutObj = r.regimes.seaSupplyCut
        let hasSeaCutTable = !seaCutObj.isNull && seaCutObj.objectCount > 0

        for v in space {
            let a = v.army
            guard a.fieldNumber("troops") > 0 && a.fieldString("status") != "destroyed" else { continue }
            let aid = a.fieldString("id")
            let nation = a.fieldString("nationId")
            let nIdx = soaNationIdx[nation] ?? -1
            let form: Formation = hasTacticsTable ? formation(r, armyId: aid) : .standard
            let order: FieldOrder = hasTacticsTable ? fieldOrder(r, armyId: aid) : .normal
            let pIdx: Int?
            if v.cell >= 0 && v.cell < gProvs.count {
                let raw = Int(gProvs[v.cell])
                pIdx = (raw >= 0 && raw < pCount) ? raw : nil
            } else {
                pIdx = v.province.flatMap { pidToIndex[$0.fieldString("id")] }
            }

            var supplies = a.optFieldNumber("supplies") ?? 100
            var morale = a.optFieldNumber("morale") ?? 100

            // v24.0.0/v38.3.5 零 BFS 本土满粮早退：停驻己方实控领土、无焦土/围城/特殊战阵军令且粮草充沛时，hops 必为 0、补给必为 full，直接跳过全图 BFS！
            let onOwnLand = (pIdx != nil && nIdx >= 0 && Int(soaCtrl[pIdx!]) == nIdx)
            let hasLocalScorch = hasAnyScorch && (pIdx.map { scorchedProvinces[$0] != nil } ?? false)
            let hasLocalSiege = hasAnySiege && (pIdx.map { siegedProvIdx.contains($0) } ?? false)
            let hasSeaCut = hasSeaCutTable && seaCutObj[aid].isTruthy
            if onOwnLand && !hasLocalScorch && !hasLocalSiege && !hasSeaCut && form == .standard && order == .normal && supplies >= 25.0 {
                continue
            }
            let moving = v.travel.fieldString("status") == "moving"
            var supplyCtx = ensureSupplyCtx()
            let sup = supplyStatus(r, army: a, provinceIndex: pIdx, ctx: &supplyCtx, includeReason: false)

            // 战阵粮耗差异
            if form.supplyDrainFactor > 1.01 { supplies = max(0, supplies - 0.8) }
            else if form.supplyDrainFactor < 0.9 { supplies = min(100, supplies + 0.6) }

            // 军令效果
            switch order {
            case .forcedMarch:
                if moving {
                    supplies = max(0, supplies - 2.6)
                    morale = max(18, morale - 2.0)
                }
            case .entrench:
                if !moving && a.fieldString("status") != "fighting" {
                    morale = min(100, morale + 6.0)
                    supplies = min(100, supplies + 8.0)
                }
            case .scorched:
                if !moving {
                    supplies = max(0, supplies - 1.2)
                }
            case .normal:
                break
            }

            // 遭敌军「焦土清野」消耗（O(1) 位图交战判定）
            if hasLocalScorch, let pIdx, let scorchers = scorchedProvinces[pIdx], nIdx >= 0 {
                if scorchers.contains(where: { soa.isAtWar(nIdx, $0) }) {
                    supplies = max(0, supplies - 12.0)
                    morale = max(12, morale - 4.0)
                }
            }

            // v16.5.0 真实多跳粮道消耗 + 寒冬/荒漠围城饥疫损耗
            if let pIdx, nIdx >= 0, let field = supplyCtx.supplyField(r, nation: nation), pIdx < field.hops.count {
                let hops = field.hops[pIdx]
                if hops == Int16.max {
                    // 彻底切断补给线：额外断粮加速
                    supplies = max(0, supplies - (season == .winter ? 7.5 : 5.0))
                } else if hops >= 3 {
                    // 3–5 跳拉长粮道：补给运输损耗随距离递增
                    supplies = max(0, supplies - Double(hops - 2) * (season == .winter ? 1.8 : 1.1))
                }
                if hasLocalSiege && hops >= 1 && a.fieldString("status") != "retreating" {
                    let faceIdx = g.faces.indices.contains(v.cell) ? Int(g.faces[v.cell]) : -1
                    let bi = (faceIdx >= 0 && g.faceBiomes.indices.contains(faceIdx)) ? Int(g.faceBiomes[faceIdx]) : 4
                    let isHarsh = (season == .winter) || bi == 1 || bi == 2 || bi == 10 || bi == 11
                    if isHarsh {
                        supplies = max(0, supplies - (season == .winter ? 2.4 : 1.6))
                        if supplies < 35 {
                            let cur = a.fieldNumber("troops")
                            let full = max(cur, r.tactics.forces[aid].fullStrength.optionalNumber ?? cur)
                            let floorT = max(80.0, (full * 0.25).rounded(.down))
                            if cur > floorT {
                                let drop = max(1.0, (cur * 0.008).rounded(.down))
                                a.troops = JS.num(max(floorT, cur - drop))
                            }
                            morale = max(15, morale - 1.4)
                        }
                    }
                }
            }

            // 陷入合围孤军：四周无友邻退路且断绝海援，耗粮加倍、士气陡降
            let encircled = isEncircled(r, army: a, provinceIndex: pIdx, ctx: &supplyCtx)
            lazySupplyCtx = supplyCtx
            if encircled && a.fieldString("status") != "retreating" {
                supplies = max(0, supplies - 9.0)
                morale = max(8, morale - 5.0)
            }

            // 断粮孤军真实减员与士气滑坡（保留 25% 最低残部防无故蒸发）
            if sup.state == .cut && a.fieldString("status") != "retreating" {
                let cur = a.fieldNumber("troops")
                let full = max(cur, r.tactics.forces[aid].fullStrength.optionalNumber ?? cur)
                let floorTroops = max(80.0, (full * (encircled ? 0.15 : 0.25)).rounded(.down))
                if cur > floorTroops {
                    let drop = max(1.0, (cur * (encircled ? 0.028 : 0.015)).rounded(.down))
                    a.troops = JS.num(max(floorTroops, cur - drop))
                }
                morale = max(10, morale - 3.5)
            }

            // 特产「粮食」提升全军在己境补给恢复（按国缓存避免重复全图扫描）
            if onOwnLand {
                let grain = grainHoldingsByNation[nation] ?? {
                    let g = Trade.holdings(r, nation)[0, default: 0]
                    grainHoldingsByNation[nation] = g
                    return g
                }()
                if grain > 0 { supplies = min(100, supplies + 2.5) }
            }

            a.supplies = JS.num(supplies)
            a.morale = JS.num(morale)
        }
    }

    /// 兵种相克结构化清单（强克与被克），供军团页与战局卡直观展示。
    public static func counterReport(for unitKey: String) -> (strong: [String], weak: [String]) {
        let probes: [(String, String)] = [
            ("Infantry", "步兵"), ("Spear", "枪兵"), ("Shield", "盾兵"),
            ("Archer", "弓兵"), ("Crossbow", "弩兵"), ("Cavalry", "骑兵"),
            ("HeavyCavalry", "重骑"), ("HorseArcher", "骑射"), ("Elephant", "战象")
        ]
        var strong = [String]()
        var weak = [String]()
        for (k, label) in probes {
            let atk = UnitKinds.counter(unitKey, k)
            if atk >= 1.15 {
                strong.append("\(label) +\(Int(((atk - 1) * 100).rounded()))%")
            }
            let def = UnitKinds.counter(k, unitKey)
            if def >= 1.20 {
                weak.append("畏\(label) −\(Int(((def - 1) * 100).rounded()))%")
            }
        }
        return (Array(strong.prefix(3)), Array(weak.prefix(3)))
    }
}

/// 海军深度完全体引擎：1–3 级海港船坞升级、主动新建舰队/定制三舰种造舰队列、海域制海权与水师提督四大专属特技。
public enum SeaDominion {
    public enum AdmiralSkill: String, CaseIterable, Sendable {
        case fireAttack     = "fireAttack"
        case windGauge      = "windGauge"
        case ironChain      = "ironChain"
        case commerceRaider = "commerceRaider"

        public var label: String {
            switch self {
            case .fireAttack:     return "火攻奇袭"
            case .windGauge:      return "顺风抢风"
            case .ironChain:      return "铁链锁港"
            case .commerceRaider: return "破交猎杀"
            }
        }
        public var note: String {
            switch self {
            case .fireAttack:     return "正面海战火力 +18%，并令敌舰船体额外灼伤"
            case .windGauge:      return "舰队航速 +22%，规避炮火减伤 14%"
            case .ironChain:      return "封锁半径 +30%，封港截夺商税与战分压制 +40%"
            case .commerceRaider: return "截杀敌方跨海运兵船队与敌商路伤害 +40%"
            }
        }
        public static func pick(traits: [String], military: Double, seed: Int) -> AdmiralSkill {
            if traits.contains("NavalMastery") { return .fireAttack }
            if traits.contains("ShipMaster") { return .windGauge }
            if traits.contains("Cruel") || traits.contains("Ambitious") { return .commerceRaider }
            if traits.contains("Patient") || traits.contains("Stubborn") { return .ironChain }
            let all = AdmiralSkill.allCases
            let safeMil = military.isFinite ? Int(max(-1e9, min(1e9, military))) : 0
            let idx = ((safeMil &+ seed) % all.count + all.count) % all.count
            return all[idx]
        }
    }

    public static let crewPerShip = 200
    public static let foodPerShip = 12_000

    /// 某海港州郡的船坞等级（1–3 级；未升级默认为 1 级，同时兼容州郡 5 类基建槽 `shipyard`）。
    public static func shipyardLevel(_ r: JS, provinceId: String) -> Int {
        guard !r.regimes.isNull else { return 1 }
        let infraLvl = (!r.regimes.infra.isNull && !r.regimes.infra[provinceId].isNull)
            ? (r.regimes.infra[provinceId].shipyard.safeOptionalInt ?? 0) : 0
        let dockLvl = (!r.regimes.shipyard.isNull && !r.regimes.shipyard.levels.isNull)
            ? (r.regimes.shipyard.levels[provinceId].safeOptionalInt ?? 1) : 1
        return max(1, min(3, max(dockLvl, infraLvl + 1)))
    }

    /// 按港口船坞等级决定单支舰队可扩编最大战船数（1 级 5 艘 / 2 级 8 艘 / 3 级 12 艘）。
    public static func maxShipsForPort(_ r: JS, provinceId: String?) -> Int {
        guard let pid = provinceId, !pid.isEmpty else { return 5 }
        switch shipyardLevel(r, provinceId: pid) {
        case 3: return 12
        case 2: return 8
        default: return 5
        }
    }

    /// 某国在某港口的造舰耗时倍率（船坞等级 + 良木特产 + 航海科技）。
    public static func buildTimeMultiplier(_ r: JS, nation: String, provinceId: String?) -> Double {
        var mult = 1.0
        if let pid = provinceId {
            let lvl = shipyardLevel(r, provinceId: pid)
            if lvl == 2 { mult *= 0.78 }
            else if lvl >= 3 { mult *= 0.58 }
        }
        // 战略特产「良木」（索引 1）缩短造舰耗时 20%
        if Trade.holdings(r, nation)[1, default: 0] > 0 { mult *= 0.80 }
        // 航海科技每升一阶缩短造舰 8%
        let navTech = WorldDepth.techLevel(r, nation: nation, branch: .naval)
        if navTech > 1 { mult *= max(0.65, 1.0 - Double(navTech - 1) * 0.08) }
        return max(0.35, mult)
    }

    /// 实时海域制海权评分（0…100%）：
    /// 交战时对比己方与全部交战敌国海上战力；和平时对比世界主要海军强国均值。
    public struct SeaControlReport: Sendable {
        public let score: Int        // 0...100
        public let label: String     // 霸海独尊 / 制海优势 / 势均力敌 / 制海劣势 / 无水师
        public let tradeBonusPct: Int // +0 / +15 / +20 / +30
        public let embarkSpeedPct: Int // +0 / +15 / +25
        public let myPower: Int
        public let rivalPower: Int
    }

    public static func seaControl(_ r: JS, nation: String) -> SeaControlReport {
        guard !r.navy.isNull, !r.navy.fleets.isNull else {
            return SeaControlReport(score: 0, label: "无水师", tradeBonusPct: 0, embarkSpeedPct: 0, myPower: 0, rivalPower: 0)
        }
        func fleetScore(_ fl: JS) -> Double {
            guard fl.status.asString != "lost", fl.ships.asInt > 0 else { return 0 }
            let meta = MaritimeWarfare.fleetMeta(r, fleet: fl)
            let hull = r.maritime.hulls[fl.id.asString].optionalNumber ?? Double(fl.ships.asInt * 100)
            let hullRatio = max(0.2, min(1.0, hull / Double(max(1, fl.ships.asInt * 100))))
            let weighted = Double(meta.heavy) * 1.45 + Double(meta.light) * 1.05 + Double(meta.gunboats) * 0.95
            let adm = 1.0 + Double(meta.admiralBonus) / 100.0 + Double(meta.rank) * 0.08
            return weighted * hullRatio * adm
        }
        var byNation = [String: Double]()
        for fl in r.navy.fleets.asArray {
            let s = fleetScore(fl)
            if s > 0 { byNation[fl.nationId.asString, default: 0] += s }
        }
        let my = byNation[nation] ?? 0
        if my <= 0.01 {
            return SeaControlReport(score: 0, label: "无水师", tradeBonusPct: 0, embarkSpeedPct: 0, myPower: 0, rivalPower: Int((byNation.values.max() ?? 0).rounded()))
        }
        // 查找交战敌国
        var enemyPower = 0.0
        var hasWar = false
        for rel in r.world.statecraft.relations.asArray where rel.status.asString == "war" {
            let a = rel.a.asString, b = rel.b.asString
            if a == nation { hasWar = true; enemyPower += byNation[b] ?? 0 }
            else if b == nation { hasWar = true; enemyPower += byNation[a] ?? 0 }
        }
        let rival: Double
        if hasWar {
            rival = max(0.5, enemyPower)
        } else {
            let others = byNation.filter { $0.key != nation }.map(\.value)
            rival = others.isEmpty ? my * 0.5 : (others.reduce(0, +) / Double(others.count))
        }
        let pct = Int((my / max(0.1, my + rival) * 100.0).rounded())
        let clamped = max(0, min(100, pct))
        let label: String
        let tradePct: Int
        let speedPct: Int
        if clamped >= 80 { label = "霸海独尊"; tradePct = 30; speedPct = 25 }
        else if clamped >= 65 { label = "制海优势"; tradePct = 20; speedPct = 20 }
        else if clamped >= 45 { label = "势均力敌"; tradePct = 10; speedPct = 10 }
        else { label = "制海劣势"; tradePct = 0; speedPct = 0 }
        return SeaControlReport(score: clamped, label: label, tradeBonusPct: tradePct, embarkSpeedPct: speedPct, myPower: Int(my.rounded()), rivalPower: Int(rival.rounded()))
    }

    /// 舰队月度造舰排产队列推进（扩编指定舰种或新建完整舰队下水）。
    public static func advanceBuildQueue(_ r: JS) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy,
              !r.regimes.shipyard.isNull, !r.regimes.shipyard.orders.isNull,
              let sea = Naval.sea else { return }
        let provinces = r.world.provinces.asArray
        var remaining = [JS]()
        for order in r.regimes.shipyard.orders.asArray {
            let nation = order.nation.asString
            let pid = order.provinceId.asString
            guard Vassals.alive(r, nation),
                  provinces.first(where: { $0.id.asString == pid })?.controller.asString == nation else { continue }
            // 海港功能⑤：遭封锁或敌占的港口暂停造舰排产（保留队列，解封后复工）
            if MaritimeWarfare.isPortBlockaded(r, provinceId: pid, landOwner: nation) {
                remaining.append(order)
                continue
            }
            let left = (order.monthsLeft.optionalNumber ?? 1) - 1.0
            if left > 0.05 {
                order.monthsLeft = JS(left)
                remaining.append(order)
                continue
            }
            let h = order.heavy.asInt, l = order.light.asInt, g = order.gunboats.asInt
            let total = max(1, h + l + g)
            let targetFleetId = order.fleetId.optionalString ?? ""
            if !targetFleetId.isEmpty, let fl = Naval.fleets(r).first(where: { $0.id.asString == targetFleetId && $0.status.asString != "lost" }) {
                let cap = maxShipsForPort(r, provinceId: pid)
                let cur = fl.ships.asInt
                let add = max(0, min(total, cap - cur))
                if add > 0 {
                    fl.ships = JS(cur + add)
                    fl.crew = JS(fl.crew.asInt + add * crewPerShip)
                    fl.food = JS(fl.food.asInt + add * foodPerShip)
                    r.maritime.hulls[targetFleetId] = JS((r.maritime.hulls[targetFleetId].optionalNumber ?? Double(cur * 100)) + Double(add * 100))
                    _ = MaritimeWarfare.fleetMeta(r, fleet: fl)
                    let rec = r.regimes.fleetMeta[targetFleetId]
                    rec.heavy = JS(rec.heavy.asInt + min(h, add))
                    let rem1 = max(0, add - min(h, add))
                    rec.light = JS(rec.light.asInt + min(l, rem1))
                    let rem2 = max(0, rem1 - min(l, rem1))
                    rec.gunboats = JS(rec.gunboats.asInt + rem2)
                    _ = People.announce(r, kind: "event", text: "\(fl.name.asString)新舰下水入列（+\(add) 艘）",
                                        reason: "船坞排产完工，新造主力 \(min(h, add)) · 巡弋 \(min(l, rem1)) · 炮舰 \(rem2) 编入水师。",
                                        nations: [nation], province: pid)
                }
            } else if let port = sea.ports.first(where: { $0.provinceId == pid }) {
                _ = launchNewFleet(r, nation: nation, port: port, heavy: h, light: l, gunboats: g, customName: order.name.optionalString)
            }
        }
        r.regimes.shipyard.orders = .array(remaining)
    }

    /// 在指定海港正式下水一支全新舰队（写入全部引擎表，确保零越界、立即可指挥）。
    @discardableResult
    public static func launchNewFleet(_ r: JS, nation: String, port: Naval.Port, heavy: Int, light: Int, gunboats: Int, customName: String? = nil) -> JS? {
        guard !r.navy.isNull, !r.fleetPositions.isNull, !r.maritime.isNull, !r.portControl.isNull, !r.navalAutonomy.isNull else { return nil }
        let total = max(1, min(12, heavy + light + gunboats))
        let fid = "fleet-custom-\(r.world.day.asInt)-\(r.navy.fleets.length)"
        let provName = r.world.cities.asArray.first { $0.provinceId.asString == port.provinceId }?.name.asString
            ?? r.world.provinces.asArray.first { $0.id.asString == port.provinceId }?.name.asString ?? "海港"
        let ownCount = Naval.fleets(r).filter { $0.nationId.asString == nation }.count
        let ordinals = ["一", "二", "三", "四", "五", "六", "七", "八", "九", "十"]
        let ord = ownCount < ordinals.count ? ordinals[ownCount] : "\(ownCount + 1)"
        let fname = (customName?.isEmpty == false) ? customName! : "\(provName)第\(ord)水师"
        let crew = total * crewPerShip
        let food = total * foodPerShip

        let fl = JS.object()
        fl.id = JS(fid); fl.name = JS(fname); fl.nationId = JS(nation)
        if customName?.isEmpty == false { fl.namedFormation = JS(true) }
        fl.ships = JS(total); fl.crew = JS(crew); fl.food = JS(food)
        fl.node = JS(port.node); fl.route = .array(); fl.progress = JS(0)
        fl.dockId = JS(port.id); fl.targetId = .null; fl.patrol = JS(true); fl.status = JS("docked")
        r.navy.fleets.push(fl)

        let rec = JS.object()
        rec.version = JS(1); rec.armyId = JS(fid)
        let pt = JS.object(); pt.x = JS(port.center.x); pt.y = JS(port.center.y)
        rec.origin = pt; rec.nodes = .array([JS(port.node * 2 + 1)])
        rec.leg = JS(0); rec.offset = JS(0); rec.crossed = JS(false); rec.status = JS("arrived")
        r.fleetPositions.records[fid] = rec
        RunWindow.noteTravelRecordMutation()

        r.maritime.hulls[fid] = JS(Double(total * 100))

        let pf = JS.object()
        pf.targetId = .null; pf.forwardBaseId = .null; pf.active = JS(false); pf.lastWar = JS(false); pf.nextTick = r.clock.tick.clone()
        r.portControl.fleets[fid] = pf

        let nf = JS.object()
        nf.homePortId = JS(port.id); nf.assignedPortId = .null; nf.nextTick = r.clock.tick.clone(); nf.issuedTick = .null
        nf.decision = JS("waiting"); nf.reason = JS("新编舰队下水，待命巡海。")
        r.navalAutonomy.fleets[fid] = nf

        if !r.regimes.isNull {
            if r.regimes.fleetMeta.isNull { r.regimes.fleetMeta = .object() }
            let meta = JS.object()
            meta.mission = JS("patrol"); meta.heavy = JS(heavy); meta.light = JS(light); meta.gunboats = JS(gunboats); meta.xp = JS(0)
            r.regimes.fleetMeta[fid] = meta
        }
        Shipyards.remember(r)
        Vassals.bump(r.fleetPositions); Vassals.bump(r.portControl); Vassals.bump(r.navalAutonomy)
        _ = People.announce(r, kind: "event", text: "\(fname)于\(provName)港建成下水（\(total) 艘）",
                            reason: "新造主力 \(heavy) · 巡弋 \(light) · 炮舰 \(gunboats) 战舰成军，强化海域制海权。",
                            nations: [nation], province: port.provinceId)
        return fl
    }
}

// MARK: - NativeEngine 陆海深度战术命令接口

extension NativeEngine {
    /// 切换陆军战术战阵（standard / wedge / crane / phalanx / skirmish）。
    public func setArmyFormation(_ id: String, formation raw: String) -> (ok: Bool, reason: String) {
        let r = run
        guard let a = r.world.armies.asArray.first(where: { $0.id.asString == id && $0.troops.asNumber > 0 && $0.status.asString != "destroyed" }) else {
            return (false, "军队不存在或已覆灭。")
        }
        guard let f = ArmyTactics.Formation(rawValue: raw) else { return (false, "未知战阵类型。") }
        Regimes.enable(r)
        if r.regimes.armyTactics.isNull { r.regimes.armyTactics = .object() }
        if r.regimes.armyTactics[id].isNull { r.regimes.armyTactics[id] = .object() }
        r.regimes.armyTactics[id].formation = JS(f.rawValue)
        return (true, "\(a.name.asString)变阵为「\(f.label)」：\(f.note)")
    }

    /// 下达陆军战场军令（normal / forcedMarch / entrench / scorched）。
    public func setArmyFieldOrder(_ id: String, order raw: String) -> (ok: Bool, reason: String) {
        let r = run
        guard let a = r.world.armies.asArray.first(where: { $0.id.asString == id && $0.troops.asNumber > 0 && $0.status.asString != "destroyed" }) else {
            return (false, "军队不存在或已覆灭。")
        }
        guard let o = ArmyTactics.FieldOrder(rawValue: raw) else { return (false, "未知战场军令。") }
        Regimes.enable(r)
        if r.regimes.armyTactics.isNull { r.regimes.armyTactics = .object() }
        if r.regimes.armyTactics[id].isNull { r.regimes.armyTactics[id] = .object() }
        r.regimes.armyTactics[id].order = JS(o.rawValue)
        if o == .entrench && r.armyPositions.records[id].status.asString == "moving" {
            _ = order(armyId: id, provinceIndex: -1)
        }
        return (true, "\(a.name.asString)奉行「\(o.label)」：\(o.note)")
    }

    /// 升级海港船坞（1 → 2 级耗 260 金；2 → 3 级耗 480 金）。
    public func upgradeShipyard(provinceIndex: Int) -> (ok: Bool, reason: String) {
        let r = run
        let provinces = r.world.provinces.asArray
        guard provinces.indices.contains(provinceIndex) else { return (false, "州郡不存在。") }
        let p = provinces[provinceIndex], pid = p.id.asString, nation = p.controller.asString
        guard let sea = Naval.sea, sea.ports.contains(where: { $0.provinceId == pid }) else {
            return (false, "\(p.name.asString)非沿海良港，无法扩建船坞。")
        }
        Regimes.enable(r)
        let cur = SeaDominion.shipyardLevel(r, provinceId: pid)
        guard cur < 3 else { return (false, "\(p.name.asString)船坞已达最高 3 级（巨型御用造船厂）。") }
        let cost = cur == 1 ? 260.0 : 480.0
        let fin = r.finance.nations[nation]
        let gold = fin.isNull ? 0 : (fin.gold.optionalNumber ?? 0)
        guard gold >= cost else { return (false, "国库不足（升级至 \(cur + 1) 级船坞需 \(Int(cost)) 金）。") }
        fin.gold = JS(gold - cost)
        let book = Shipyards.book(r)
        if book.levels.isNull { book.levels = .object() }
        book.levels[pid] = JS(cur + 1)
        if r.regimes.infra.isNull { r.regimes.infra = .object() }
        if r.regimes.infra[pid].isNull { r.regimes.infra[pid] = .object() }
        r.regimes.infra[pid].shipyard = JS(cur) // infra 0/1/2/3 synced
        let nextCap = SeaDominion.maxShipsForPort(r, provinceId: pid)
        _ = People.announce(r, kind: "event", text: "\(p.name.asString)海港船坞扩建至 \(cur + 1) 级",
                            reason: "耗金 \(Int(cost)) 扩修干船坞，单舰队泊位上限增至 \(nextCap) 艘，造舰与修船大幅提速。",
                            nations: [nation], province: pid)
        return (true, "\(p.name.asString)船坞升至 \(cur + 1) 级（最大编制 \(nextCap) 艘，耗金 \(Int(cost))）。")
    }

    /// 主动下令在港口船坞排产新舰队或为现役舰队定制造舰（spec: "heavy,light,gunboats"）。
    public func queueShipbuilding(nationIndex: Int, provinceIndex: Int, fleetId: String? = nil, spec: String) -> (ok: Bool, reason: String) {
        let r = run
        let nations = r.world.nations.asArray, provinces = r.world.provinces.asArray
        guard nations.indices.contains(nationIndex) else { return (false, "国家不存在。") }
        let nid = nations[nationIndex].id.asString
        guard let sea = Naval.sea else { return (false, "该世界未启用海港与水师。") }
        // 若未指定合法海港，自动挑选本国最高等级的未封锁海港
        let targetPid: String
        if provinces.indices.contains(provinceIndex),
           provinces[provinceIndex].controller.asString == nid,
           sea.ports.contains(where: { $0.provinceId == provinces[provinceIndex].id.asString }) {
            targetPid = provinces[provinceIndex].id.asString
        } else {
            let unblocked = MaritimeWarfare.unblockedFriendlyPortIndices(r, nation: nid)
            guard let bestIdx = unblocked.sorted(by: {
                SeaDominion.shipyardLevel(r, provinceId: provinces[$0].id.asString) > SeaDominion.shipyardLevel(r, provinceId: provinces[$1].id.asString)
            }).first else {
                return (false, "该国当前没有未被封锁的本国海港可供造舰。")
            }
            targetPid = provinces[bestIdx].id.asString
        }
        guard !MaritimeWarfare.isPortBlockaded(r, provinceId: targetPid, landOwner: nid) else {
            return (false, "目标海港正遭敌舰封锁，无法开工造舰。")
        }
        let parts = spec.split(whereSeparator: { $0 == "," || $0 == ":" }).compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 3 else { return (false, "造舰编成参数无效。") }
        let h = max(0, parts[0]), l = max(0, parts[1]), g = max(0, parts[2])
        let total = h + l + g
        guard (1...8).contains(total) else { return (false, "单批造舰须为 1 至 8 艘。") }

        let timberDiscount = Trade.holdings(r, nid)[1, default: 0] > 0 ? 0.85 : 1.0
        let rawCost = Double(h * 110 + l * 85 + g * 100) * timberDiscount
        let cost = rawCost.rounded()
        let fin = r.finance.nations[nid]
        let gold = fin.isNull ? 0 : (fin.gold.optionalNumber ?? 0)
        guard gold >= cost else { return (false, "国库不足（造舰需 \(Int(cost)) 金）。") }
        fin.gold = JS(gold - cost)

        Regimes.enable(r)
        let book = Shipyards.book(r)
        if book.orders.isNull { book.orders = .array() }
        let months = max(1.0, (Shipyards.buildMonths(r, nid, provinceId: targetPid) * (0.65 + 0.35 * Double(total))).rounded(.up))
        let order = JS.object()
        order.nation = JS(nid); order.provinceId = JS(targetPid)
        order.heavy = JS(h); order.light = JS(l); order.gunboats = JS(g)
        order.monthsLeft = JS(months)
        if let fleetId, !fleetId.isEmpty { order.fleetId = JS(fleetId) }
        book.orders.push(order)

        let pName = provinces.first { $0.id.asString == targetPid }?.name.asString ?? "船坞"
        let actionWord = (fleetId?.isEmpty == false) ? "扩编排产" : "新建水师排产"
        return (true, "\(pName)船坞已承接\(actionWord)：主力 \(h)·巡弋 \(l)·炮舰 \(g)（耗金 \(Int(cost))，预计 \(Int(months)) 个月下水）。")
    }
}
