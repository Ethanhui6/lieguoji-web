import Foundation

/// v39.2.1 经世济民 V2 · 模块 4：五年战略营建蓝图与军政协同近代化引擎（Long-Term Development AI）。
///
/// 核心职责：
/// 让 AI 的每一两基建与科研预算都花在真正的战略刀刃上，直接消费「兵法天枢 V2」输出的两大军事蓝图：
/// 1. **战略咽喉筑垒联动（Reading `r.regimes.fortBlueprintV2[nationId]`）**：
///    - 不再在无关紧要的安全内地盲目修堡垒，而是优先在 `DefensiveFortificationLineAI` 经由 Tarjan 割点算法
///      标定的真实边防隘口、渡口与京畿纵深防线升级 `fortress`（同步提升 `storedDefense`）；
/// 2. **军事代差追赶与近代化科研联动（Reading `r.regimes.modernizationV2[nationId]`）**：
///    - 当 `WarfareEraTransitionDoctrineAI` 检测到本国军科落后于交战敌国（`gap == "military_tech_lag"`），
///      优先动用 `techBudget` 加大军事科技研发进度，扭转战局代差劣势；
/// 3. **五年州郡专精营建规划（Geographic & Era Specialization）**：
///    - 缺粮高人口州 / 曾受灾州 → `irrigation`（水利屯田，提高人口上限与前线粮秣储备）；
///    - 都城 / 不冻良港 / 海盐丝绸香料特产州 → `market`（市集商埠，放大长期财政税基）；
///    - 海权岛国或拥有 2+ 良港的濒海强国 → `shipyard`（船坞泊位，托举远洋舰队）；
///    - 吏治偏腐或科技偏低的高人口都城 → `academy`（太学书院，促进治政与文教进步）。
public enum LongTermDevelopmentAI {

    // MARK: - 1. 长期营建蓝图结果模型

    public enum DevelopmentTrack: String, Codable, CaseIterable, Sendable {
        case frontierFortification = "frontier_fort" // 固边筑垒：依军事割点蓝图加固雄关
        case militaryModernization = "mil_modern"    // 强军改制：全力补齐军科代差短板
        case agrarianGranary = "agrarian_granary"    // 农桑实仓：兴修水利保障军粮民食
        case maritimeCommerce = "maritime_commerce"  // 通商兴港：扩建商埠与远洋船坞
        case scholarlyStatecraft = "scholar_state"   // 兴学育才：建书院提振治政效率

        public var label: String {
            switch self {
            case .frontierFortification: return "固边筑垒"
            case .militaryModernization: return "强军补科"
            case .agrarianGranary:       return "兴农实仓"
            case .maritimeCommerce:      return "通商兴港"
            case .scholarlyStatecraft:   return "兴学明政"
            }
        }
    }

    public struct DevelopmentDecision: Equatable, Sendable {
        public let nationId: String
        public let monthKey: Int
        public let track: DevelopmentTrack
        public let builtProvinceId: String?
        public let builtProvinceName: String?
        public let builtSlotRaw: String?
        public let boostedTechBranch: String?
        public let goldSpent: Double
        public let blueprintTargetIds: [String]
        public let summaryNote: String
    }

    // MARK: - 2. 季度战略蓝图执行总入口

    public static func executeRoadmap(
        _ r: JS,
        nationId id: String,
        monthKey: Int,
        atWar: Bool,
        corruption: Double,
        adminSkill: Int,
        militarySkill: Int,
        capitalPid: String?,
        landProvs: [JS],
        infraBudget: Double,
        techBudget: Double
    ) -> DevelopmentDecision {
        // 读取军事 AI V2 产出的防线筑垒蓝图与代差短板诊断
        let fortBlueprintIds = readFortBlueprintProvinceIds(r, nationId: id)
        let modRec = r.regimes.modernizationV2.isNull ? JS.null : r.regimes.modernizationV2[id]
        let modGap = modRec.isNull ? "none" : (modRec.gap.optionalString ?? "none")
        let portSet = Set((Naval.sea?.ports ?? []).map(\.provinceId))

        // 按每 4 个月错峰执行一次战略定向投资，叠加在既有 `SovereignAI` 之上不引起通膨爆建
        if r.regimes.devRoadmapV2.isNull { r.regimes.devRoadmapV2 = .object() }
        let meta = r.regimes.devRoadmapV2[id].isNull ? JS.object() : r.regimes.devRoadmapV2[id]
        let lastBuildMonth = meta.lastBuildMonth.safeOptionalInt ?? -99
        let lastTechMonth = meta.lastTechMonth.safeOptionalInt ?? -99

        let fin = r.finance.nations[id]
        var gold = fin.isNull ? 0.0 : max(0.0, fin.gold.optionalNumber ?? 0.0)
        var spent = 0.0
        var builtPid: String? = nil
        var builtName: String? = nil
        var builtSlot: String? = nil
        var boostedBranch: String? = nil

        // 1. 优先响应军事 AI V2 的「急补军科代差」警报（每 8 个月最多额外追加 1 次专项拨款）
        if modGap == "military_tech_lag", !fin.isNull, (monthKey - lastTechMonth) >= 8 {
            let curMilLvl = WorldDepth.techLevel(r, nation: id, branch: .military)
            let techCost = Double(160 + curMilLvl * 75)
            if curMilLvl < 5 && techBudget >= techCost * 0.75 && gold >= techCost + 240.0 {
                gold -= techCost
                fin.gold = JS(gold.rounded())
                WorldDepth.addTechProgress(r, nation: id, branch: .military, points: 20)
                meta.lastTechMonth = JS(monthKey)
                spent += techCost
                boostedBranch = "military"
            }
        }

        // 2. 战略定向营建（每 4 个月最多落地 1 项高价值长期工程）
        let blueprintSet = Set(fortBlueprintIds)
        if !fin.isNull, (monthKey - lastBuildMonth) >= 4, infraBudget >= 150.0, !landProvs.isEmpty {
            let sample = prioritizedProvinces(landProvs, blueprintSet: blueprintSet, capitalPid: capitalPid, portSet: portSet, r: r)
            var bestPick: (pid: String, name: String, slot: WorldDepth.InfraSlot, nextLvl: Int, cost: Double, score: Double)? = nil

            for prov in sample {
                let pid = prov.id.asString
                let pname = prov.fieldString("name")
                let isBlueprintFort = blueprintSet.contains(pid)
                let isPort = portSet.contains(pid)
                let isCap = (pid == capitalPid)
                let st = Regimes.monthStock(r, pid)
                let pop = max(1000.0, st?.population.optionalNumber ?? 8000.0)
                let grain = max(0.0, st?.grain.optionalNumber ?? 4000.0)

                for slot in WorldDepth.InfraSlot.allCases {
                    let curLvl: Int
                    let nextLvl: Int
                    let cost: Double
                    if slot == .shipyard {
                        guard isPort else { continue }
                        curLvl = SeaDominion.shipyardLevel(r, provinceId: pid)
                        guard curLvl < 3 else { continue }
                        nextLvl = curLvl + 1
                        cost = curLvl == 1 ? 260.0 : 480.0
                    } else {
                        curLvl = WorldDepth.infraLevel(r, provinceId: pid, slot: slot)
                        guard curLvl < 3 else { continue }
                        nextLvl = curLvl + 1
                        cost = slot.cost(nextLevel: nextLvl)
                    }
                    guard cost <= infraBudget + 60.0 && gold >= cost + 200.0 else { continue }

                    var sc = 28.0 - Double(curLvl) * 8.0
                    switch slot {
                    case .fortress:
                        if isBlueprintFort {
                            sc += atWar ? 64.0 : 48.0 // 严格对齐军事 AI 识别出的 Tarjan 割点防线！
                        } else if isCap && atWar {
                            sc += 28.0
                        } else {
                            sc -= 26.0
                        }
                        if modGap == "lack_fortification" { sc += 20.0 }
                        sc += Double(militarySkill) * 0.14
                    case .irrigation:
                        if grain < pop * 0.85 { sc += 36.0 }
                        sc += min(28.0, pop / 4500.0) + Double(adminSkill) * 0.12
                    case .market:
                        if isCap { sc += 20.0 }
                        if isPort { sc += 18.0 }
                        let sp = Trade.of(r, pid)
                        if sp == 5 || sp == 6 || sp == 8 { sc += 22.0 }
                        if !atWar { sc += 14.0 }
                        sc += min(24.0, pop / 5200.0)
                    case .shipyard:
                        if modGap == "lack_air_naval" { sc += 28.0 }
                        sc += isPort ? 20.0 : -40.0
                        if !atWar { sc += 10.0 }
                    case .academy:
                        if isCap { sc += 28.0 }
                        if corruption >= 32.0 { sc += 22.0 }
                        sc += Double(adminSkill) * 0.15
                    }

                    if let cur = bestPick {
                        if sc > cur.score + 1e-3 || (abs(sc - cur.score) <= 1e-3 && Collate.less(pid, cur.pid)) {
                            bestPick = (pid, pname, slot, nextLvl, cost, sc)
                        }
                    } else {
                        bestPick = (pid, pname, slot, nextLvl, cost, sc)
                    }
                }
            }

            if let pick = bestPick, pick.score >= 42.0 {
                gold = max(0.0, gold - pick.cost)
                fin.gold = JS(gold.rounded())
                if r.regimes.infra.isNull { r.regimes.infra = .object() }
                if r.regimes.infra[pick.pid].isNull { r.regimes.infra[pick.pid] = .object() }

                if pick.slot == .shipyard {
                    let sbook = Shipyards.book(r)
                    if sbook.levels.isNull { sbook.levels = .object() }
                    sbook.levels[pick.pid] = JS(pick.nextLvl)
                    r.regimes.infra[pick.pid].shipyard = JS(max(0, pick.nextLvl - 1))
                } else {
                    r.regimes.infra[pick.pid][pick.slot.rawValue] = JS(pick.nextLvl)
                    if pick.slot == .fortress && !r.upperCombat.isNull {
                        let d = r.upperCombat.provinces[pick.pid]
                        if !d.isNull {
                            let sd = Int((d.storedDefense.optionalNumber ?? 1.0).rounded())
                            d.storedDefense = JS(min(10, sd + 1))
                            if sd + 1 >= 3 { d.manualSet = JS(true); d.manualFortress = JS(true) }
                        }
                    } else if pick.slot == .irrigation && !r.finance.isNull {
                        let fp = r.finance.provinces[pick.pid]
                        if !fp.isNull {
                            let cap = fp.maxPopulation.optionalNumber ?? 10_000.0
                            fp.maxPopulation = JS((cap * 1.10).rounded())
                        }
                    } else if pick.slot == .academy {
                        WorldDepth.addTechProgress(r, nation: id, branch: .statecraft, points: 10)
                    }
                }

                meta.lastBuildMonth = JS(monthKey)
                spent += pick.cost
                builtPid = pick.pid
                builtName = pick.name
                builtSlot = pick.slot.rawValue
            }
        }

        // 3. 确定当前国家长期营建主轴并持久化摘要
        let track: DevelopmentTrack
        if boostedBranch != nil || modGap == "military_tech_lag" {
            track = .militaryModernization
        } else if builtSlot == WorldDepth.InfraSlot.fortress.rawValue || (!fortBlueprintIds.isEmpty && atWar) {
            track = .frontierFortification
        } else if builtSlot == WorldDepth.InfraSlot.irrigation.rawValue {
            track = .agrarianGranary
        } else if builtSlot == WorldDepth.InfraSlot.academy.rawValue || corruption >= 38.0 {
            track = .scholarlyStatecraft
        } else {
            track = .maritimeCommerce
        }

        meta.track = JS(track.rawValue)
        meta.trackLabel = JS(track.label)
        meta.monthKey = JS(monthKey)
        r.regimes.devRoadmapV2[id] = meta

        let slotTitle: [String: String] = [
            "fortress": "边防要塞",
            "irrigation": "水利农仓",
            "market": "市集商埠",
            "shipyard": "远洋船坞",
            "academy": "太学书院"
        ]
        let note: String
        if let bn = builtName, let bs = builtSlot {
            let extra = boostedBranch != nil ? "，并追加军事研造专款" : ""
            note = "\(track.label)：于\(bn)兴建\(slotTitle[bs] ?? "工程")\(extra)"
        } else if boostedBranch != nil {
            note = "强军补科：检测到邻敌军制占优，已追加军事科技专款追赶"
        } else if !fortBlueprintIds.isEmpty {
            note = "\(track.label)：已锁定 \(fortBlueprintIds.count) 处边防咽喉待国库充裕后优先修垒"
        } else {
            note = "\(track.label)：按既定五年蓝图蓄积财力"
        }

        return DevelopmentDecision(
            nationId: id,
            monthKey: monthKey,
            track: track,
            builtProvinceId: builtPid,
            builtProvinceName: builtName,
            builtSlotRaw: builtSlot,
            boostedTechBranch: boostedBranch,
            goldSpent: spent,
            blueprintTargetIds: fortBlueprintIds,
            summaryNote: note
        )
    }

    private static func readFortBlueprintProvinceIds(_ r: JS, nationId id: String) -> [String] {
        guard !r.regimes.fortBlueprintV2.isNull else { return [] }
        let rec = r.regimes.fortBlueprintV2[id]
        guard !rec.isNull else { return [] }
        if rec.isArray {
            return Array(rec.asArray.compactMap(\.optionalString).prefix(6))
        }
        var ids = [String]()
        for key in ["fortTargets", "mainLine", "priorityProvinceIds", "provinceIds", "targets", "chokepoints"] {
            let arr = rec[key]
            if arr.isArray {
                for item in arr.asArray {
                    if let s = item.optionalString, !s.isEmpty { ids.append(s) }
                    else if let s = item.provinceId.optionalString, !s.isEmpty { ids.append(s) }
                }
                if !ids.isEmpty { break }
            }
        }
        return Array(ids.prefix(6))
    }

    private static func prioritizedProvinces(
        _ landProvs: [JS],
        blueprintSet: Set<String>,
        capitalPid: String?,
        portSet: Set<String>,
        r: JS
    ) -> [JS] {
        if landProvs.count <= 14 { return landProvs }
        return landProvs.sorted { a, b in
            let pa = a.id.asString, pb = b.id.asString
            let wa = (blueprintSet.contains(pa) ? 900.0 : 0.0)
                + (pa == capitalPid ? 550.0 : 0.0)
                + (portSet.contains(pa) ? 180.0 : 0.0)
                + (Regimes.monthStock(r, pa)?.population.optionalNumber ?? 1000.0) / 1000.0
            let wb = (blueprintSet.contains(pb) ? 900.0 : 0.0)
                + (pb == capitalPid ? 550.0 : 0.0)
                + (portSet.contains(pb) ? 180.0 : 0.0)
                + (Regimes.monthStock(r, pb)?.population.optionalNumber ?? 1000.0) / 1000.0
            if abs(wa - wb) > 1e-3 { return wa > wb }
            return Collate.less(pa, pb)
        }.prefix(14).map { $0 }
    }
}
