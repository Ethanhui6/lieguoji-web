import Foundation

/// 跨海海运运力、运兵船队护航与截杀、港口封锁断粮、两栖抢滩登陆与舰炮支援及天时战力联动引擎。
/// 全部规则严格限制在 App 模式（`UnitKinds.enabled && r.regimes.enabled.isTruthy`），确保网页逐字节黄金测试 100% 不受影响。
public enum MaritimeWarfare {
    /// 五大水师战略指令（玩家与 AI 共享，决定舰队巡弋、护航、封锁、破交与归港修整行为）。
    public enum FleetMission: String, CaseIterable, Sendable {
        case patrol   = "patrol"    // 制海巡弋：搜歼敌舰，争夺制海权
        case escort   = "escort"    // 护航掩护：紧随运兵船队并提供两栖岸轰火力支援
        case blockade = "blockade"  // 封锁敌港：死锁敌港、阻断登船并掠夺敌海贸岁入
        case raid     = "raid"      // 破交袭扰：高速截杀无护航运兵船与敌商路
        case refit    = "refit"     // 归港修整：返航安全船坞加速修船补员满载海粮

        public var label: String {
            switch self {
            case .patrol:   return "制海巡弋"
            case .escort:   return "护航掩护"
            case .blockade: return "封锁敌港"
            case .raid:     return "破交袭扰"
            case .refit:    return "归港修整"
            }
        }
        public var note: String {
            switch self {
            case .patrol:   return "主动搜寻敌方主力舰队决战，海战火力 +10%"
            case .escort:   return "掩护友军运兵船（战损再减七成）并支援两栖抢滩岸轰"
            case .blockade: return "死锁敌国海港（封锁效率 +40%）并截夺敌方海上商税"
            case .raid:     return "高速袭扰敌跨海运兵船队（截杀伤害 +35%）与海上商路"
            case .refit:    return "返航本国安全船坞双倍加速修补舰体与补充水兵"
            }
        }
    }

    public struct FleetMeta: Sendable {
        public let mission: FleetMission
        public let heavy: Int
        public let light: Int
        public let gunboats: Int
        public let admiralName: String?
        public let admiralBonus: Int
        public let admiralSkill: SeaDominion.AdmiralSkill?
        public let xp: Int
        public var rank: Int { xp >= 120 ? 3 : xp >= 60 ? 2 : xp >= 25 ? 1 : 0 }
        public var total: Int { max(1, heavy + light + gunboats) }
        public var heavyShare: Double { Double(heavy) / Double(total) }
        public var lightShare: Double { Double(light) / Double(total) }
        public var gunboatShare: Double { Double(gunboats) / Double(total) }
    }

    /// v18.0.0 时代差异化舰种名录：古代楼船艨艟火舫 → 近代风帆战列 → 一战无畏/驱逐/U艇 → 二战航母/巡驱/潜艇 → 现代核航母/神盾舰/核潜艇。
    public struct EraShipClassProfile: Sendable {
        public let heavyName: String
        public let lightName: String
        public let supportName: String
        public let heavyShort: String
        public let lightShort: String
        public let supportShort: String
        public let supportRoleNote: String
    }

    public static func shipClasses(for era: HistoricalEra) -> EraShipClassProfile {
        switch era {
        case .antiquity, .medieval:
            return EraShipClassProfile(
                heavyName: "楼船主力舰", lightName: "艨艟快舰", supportName: "走舸火舫",
                heavyShort: "楼船", lightShort: "艨艟", supportShort: "火舫",
                supportRoleNote: "近海港口封锁与火攻冲阵，支援沿岸攻城"
            )
        case .gunpowder:
            return EraShipClassProfile(
                heavyName: "风帆战列舰", lightName: "巡航护卫舰", supportName: "近海臼炮舰",
                heavyShort: "战列", lightShort: "护卫", supportShort: "炮舰",
                supportRoleNote: "封锁港口截夺商税，齐射压制海岸炮台"
            )
        case .ww1:
            return EraShipClassProfile(
                heavyName: "无畏战列舰", lightName: "轻巡与驱逐舰", supportName: "U型潜艇群",
                heavyShort: "无畏", lightShort: "驱逐", supportShort: "潜艇",
                supportRoleNote: "破交伏击敌无护航主力舰与运兵船（遇高驱逐编队受反潜克制）"
            )
        case .ww2:
            return EraShipClassProfile(
                heavyName: "航母与战列舰", lightName: "巡洋驱逐护航舰", supportName: "远洋潜艇群",
                heavyShort: "航母战列", lightShort: "巡驱", supportShort: "潜艇",
                supportRoleNote: "水下狼群突袭敌无反潜屏护主力舰（+26% 鱼雷杀伤）与封锁航道"
            )
        case .modern:
            return EraShipClassProfile(
                heavyName: "核动力航母战斗群", lightName: "神盾驱逐护卫舰", supportName: "攻击核潜艇",
                heavyShort: "航母群", lightShort: "神盾舰", supportShort: "核潜艇",
                supportRoleNote: "隐蔽深海伏击敌主力编队与远程岸基精确打击"
            )
        }
    }

    @inline(__always)
    private static func safeInt(_ v: Double?, default fallback: Int = 0) -> Int {
        guard let v, v.isFinite else { return fallback }
        return Int(max(-1e9, min(1e9, v)))
    }

    /// 读取或自动初始化某支舰队的三舰种编制（主力战舰 / 巡弋快舰 / 封锁炮舰）、任务指令与提督配置。
    public static func fleetMeta(_ r: JS, fleet: JS) -> FleetMeta {
        let id = fleet.id.asString
        let ships = max(1, fleet.ships.asInt)
        if !r.regimes.isNull {
            if r.regimes.fleetMeta.isNull { r.regimes.fleetMeta = .object() }
            var rec = r.regimes.fleetMeta[id]
            if rec.isNull {
                let h = max(1, (ships + 1) / 3)
                let l = max(0, (ships - h + 1) / 2)
                let g = max(0, ships - h - l)
                rec = JS.object()
                rec.mission = JS.str("patrol")
                rec.heavy = JS.int(h)
                rec.light = JS.int(l)
                rec.gunboats = JS.int(g)
                rec.xp = JS.int(0)
                r.regimes.fleetMeta[id] = rec
            } else {
                // 若战船总数因战损或扩编变动，按比例平滑同步三舰种总和
                var h = max(0, safeInt(rec.heavy.optionalNumber))
                var l = max(0, safeInt(rec.light.optionalNumber))
                var g = max(0, safeInt(rec.gunboats.optionalNumber))
                if h + l + g != ships {
                    let cur = h + l + g
                    if cur <= 0 {
                        h = max(1, (ships + 1) / 3); l = max(0, (ships - h + 1) / 2); g = max(0, ships - h - l)
                    } else if ships > cur {
                        let add = ships - cur
                        h += add / 2; l += add - add / 2
                    } else {
                        var drop = cur - ships
                        let dg = min(g, drop); g -= dg; drop -= dg
                        let dl = min(l, drop); l -= dl; drop -= dl
                        h = max(0, h - drop)
                        if h + l + g < ships { h += ships - (h + l + g) }
                    }
                    rec.heavy = JS.int(h); rec.light = JS.int(l); rec.gunboats = JS.int(g)
                }
            }
            let m = FleetMission(rawValue: rec.mission.optionalString ?? "patrol") ?? .patrol
            let h = max(0, safeInt(rec.heavy.optionalNumber, default: ships))
            let l = max(0, safeInt(rec.light.optionalNumber))
            let g = max(0, safeInt(rec.gunboats.optionalNumber))
            let admName = rec.admiralName.optionalString
            let admBonus = safeInt(rec.admiralBonus.optionalNumber)
            let admSkill = rec.admiralSkill.optionalString.flatMap(SeaDominion.AdmiralSkill.init(rawValue:))
            let xp = max(0, safeInt(rec.xp.optionalNumber))
            return FleetMeta(mission: m, heavy: h, light: l, gunboats: g, admiralName: admName, admiralBonus: admBonus, admiralSkill: admSkill, xp: xp)
        }
        let h = max(1, (ships + 1) / 3), l = max(0, (ships - h + 1) / 2), g = max(0, ships - h - l)
        return FleetMeta(mission: .patrol, heavy: h, light: l, gunboats: g, admiralName: nil, admiralBonus: 0, admiralSkill: nil, xp: 0)
    }

    /// 舰队综合海战修正（v18.0.0：含三舰种、航母超视距舰载机先手突击、驱逐反潜屏护、潜艇狼群破交、勋阶提督与航海科技）。
    public static func navalCombatBonus(_ r: JS, nation: String) -> Double {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return 0 }
        let mine = Naval.fleets(r).filter { $0.nationId.optionalString == nation && $0.status.asString != "lost" && $0.ships.asInt > 0 }
        guard !mine.isEmpty else { return 0 }
        let navLevel = WorldDepth.techLevel(r, nation: nation, branch: .naval)
        let navTech = Double(max(0, navLevel - 1)) * 0.07
        let cultNaval = (CultureDoctrines.forNation(r, nation)?.navalPower ?? 0) / 100.0
        let era = HistoricalEra.current(r)
        var sum = 0.0
        for fl in mine {
            let meta = fleetMeta(r, fleet: fl)
            var b = meta.heavyShare * 0.16 + Double(meta.rank) * 0.06 + Double(meta.admiralBonus) / 100.0 + navTech + cultNaval
            if meta.mission == .patrol { b += 0.10 }
            if meta.admiralSkill == .fireAttack { b += 0.18 }
            else if meta.admiralSkill == .windGauge { b += 0.14 }
            // v18.0.0 现代/二战航母舰载机先手打击：航海科技 ≥ 4 且主力舰 ≥ 2 艘，额外 +14% 舰载机突击火力！
            if era.isModernAirEra && navLevel >= 4 && meta.heavy >= 2 {
                b += 0.14
            }
            // 均衡护航屏护加成（主力与巡驱搭配合理，防鱼雷突袭 +10%）
            if meta.heavy >= 1 && meta.lightShare >= 0.32 {
                b += 0.10
            }
            sum += b
        }
        return sum / Double(mine.count)
    }

    /// v18.0.0 舰种克制战术修正（潜艇伏击无反潜驱逐屏护的主力舰 +26%，反之强驱逐反潜编队克制潜艇群 +20%）。
    public static func navalTacticalMatchupBonus(_ r: JS, nation: String, enemies: [String]) -> Double {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy, !enemies.isEmpty else { return 0 }
        let era = HistoricalEra.current(r)
        guard era == .ww1 || era == .ww2 || era == .modern else { return 0 }
        let all = Naval.fleets(r).filter { $0.status.asString != "lost" && $0.ships.asInt > 0 }
        let myFleets = all.filter { $0.nationId.optionalString == nation }
        guard !myFleets.isEmpty else { return 0 }
        let enemySet = Set(enemies)
        let foeFleets = all.filter { enemySet.contains($0.nationId.optionalString ?? "") }
        guard !foeFleets.isEmpty else { return 0 }

        var mySub = 0.0, myLight = 0.0, myTotal = 0.0
        for fl in myFleets {
            let m = fleetMeta(r, fleet: fl)
            mySub += Double(m.gunboats); myLight += Double(m.light); myTotal += Double(m.total)
        }
        var foeSub = 0.0, foeLight = 0.0, foeTotal = 0.0
        for fl in foeFleets {
            let m = fleetMeta(r, fleet: fl)
            foeSub += Double(m.gunboats); foeLight += Double(m.light); foeTotal += Double(m.total)
        }
        let mySubShare = mySub / max(1.0, myTotal)
        let myLightShare = myLight / max(1.0, myTotal)
        let foeSubShare = foeSub / max(1.0, foeTotal)
        let foeLightShare = foeLight / max(1.0, foeTotal)

        var delta = 0.0
        // 我方潜艇狼群突袭敌方缺乏驱逐反潜屏护的编队
        if mySubShare >= 0.22 && foeLightShare < 0.28 {
            delta += min(0.26, mySubShare * 0.68)
        }
        // 我方驱逐舰队执行反潜护航克制敌方潜艇狼群
        if foeSubShare >= 0.22 && myLightShare >= 0.36 {
            delta += min(0.20, myLightShare * 0.42)
        }
        return delta
    }

    /// 返回某国（及其同盟）当前可安全登船的未封锁港口所在行省索引集合（v13.0.0：复用 provinceIndexById + 预建战盟集）。
    public static func unblockedFriendlyPortIndices(_ r: JS, nation: String) -> Set<Int> {
        guard !r.portControl.isNull, !r.portControl.ports.isNull else { return [] }
        let provIndex = RunWindow.provinceIndexById(r)
        var warWith = Set<String>()
        for rel in r.world.statecraft.relations.asArray where rel.status.asString == "war" {
            let a = rel.a.asString, b = rel.b.asString
            if a == nation { warWith.insert(b) } else if b == nation { warWith.insert(a) }
        }
        var friends = Set<String>([nation])
        for al in r.alliances.records.asArray where al.endedTick.isNull {
            let members = al.members.asArray.map(\.asString)
            if members.contains(nation) {
                for m in members where !warWith.contains(m) { friends.insert(m) }
            }
        }
        for vs in r.vassals.records.asArray where vs.endedTick.isNull && vs.overlordId.asString == nation {
            let v = vs.vassalId.asString
            if !warWith.contains(v) { friends.insert(v) }
        }
        var out = Set<Int>()
        for (pid, pc) in r.portControl.ports.objectEntries {
            guard let idx = provIndex[pid] else { continue }
            let landOwner = pc.landOwnerId.optionalString ?? r.world.provinces[idx].controller.asString
            let occupier = pc.occupierId.optionalString ?? landOwner
            guard friends.contains(landOwner) else { continue }
            if occupier != landOwner && warWith.contains(occupier) { continue }
            if !r.regimes.isNull, !r.regimes.blockadedPorts.isNull, r.regimes.blockadedPorts[pid].isTruthy { continue }
            out.insert(idx)
        }
        return out
    }

    /// 判断港口是否正遭受敌国舰队占领或近海封锁。
    public static func isPortBlockaded(_ r: JS, provinceId: String, landOwner: String? = nil) -> Bool {
        guard !r.portControl.isNull, !r.portControl.ports.isNull else { return false }
        let pc = r.portControl.ports[provinceId]
        guard !pc.isNull else { return false }
        let owner = landOwner ?? pc.landOwnerId.optionalString ?? ""
        let occ = pc.occupierId.optionalString ?? owner
        if !owner.isEmpty && occ != owner && Wars.relation(r, owner, occ)?.status.asString == "war" { return true }
        if !r.regimes.isNull, !r.regimes.blockadedPorts.isNull, r.regimes.blockadedPorts[provinceId].isTruthy { return true }
        return false
    }

    /// 海港功能③：封锁与敌占港对国家海贸关税（−80%）、沿岸产出（−35%）与国运厌战的月度真实经济绞杀。
    public struct PortEconomicImpact: Sendable, Equatable {
        public let totalPorts: Int
        public let blockadedOrOccupied: Int
        public let occupiedByEnemy: Int
        public let tariffMultiplier: Double   // 0.20 ... 1.0
        public let incomePenalty: Double      // 0.0 ... 0.42
        public let destinyDrain: Double       // 0.0 ... 0.45
    }

    public static func portEconomicImpact(_ r: JS, nation: String) -> PortEconomicImpact {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy,
              !r.portControl.isNull, !r.portControl.ports.isNull else {
            return PortEconomicImpact(totalPorts: 0, blockadedOrOccupied: 0, occupiedByEnemy: 0, tariffMultiplier: 1.0, incomePenalty: 0, destinyDrain: 0)
        }
        var total = 0, affected = 0, occEnemy = 0
        for (pid, pc) in r.portControl.ports.objectEntries {
            guard pc.landOwnerId.optionalString == nation else { continue }
            total += 1
            let occ = pc.occupierId.optionalString ?? nation
            if occ != nation {
                affected += 1
                occEnemy += 1
            } else if !r.regimes.blockadedPorts.isNull && r.regimes.blockadedPorts[pid].isTruthy {
                affected += 1
            }
        }
        guard total > 0, affected > 0 else {
            return PortEconomicImpact(totalPorts: total, blockadedOrOccupied: 0, occupiedByEnemy: 0, tariffMultiplier: 1.0, incomePenalty: 0, destinyDrain: 0)
        }
        let ratio = Double(affected) / Double(total)
        let occExtra = Double(occEnemy) / Double(total) * 0.07
        let tariffMult = max(0.20, 1.0 - ratio * 0.80)
        let incomePen = min(0.42, ratio * 0.35 + occExtra)
        let destDrain = min(0.45, ratio * 0.35 + occExtra)
        return PortEconomicImpact(
            totalPorts: total,
            blockadedOrOccupied: affected,
            occupiedByEnemy: occEnemy,
            tariffMultiplier: tariffMult,
            incomePenalty: incomePen,
            destinyDrain: destDrain
        )
    }

    /// 国家当前跨海海运运力上限（未封锁海港 × 5 + 现役战船 × 2 + 船坞/科技/政令加成 + 全局跨海运力规则倍率）。
    /// 无沿海海港的内陆国运力为 0（严禁陆军徒步踏海）；若拥有海港但全港暂遭敌舰封锁，仍保留 2 支应急突围运力（并承受封锁与拦截战损），彻底杜绝岛国二十万大军彻底冻死。
    public static func seaTransportCapacity(_ r: JS, nation: String) -> Int {
        let ports = unblockedFriendlyPortIndices(r, nation: nation)
        let transportMult = Regimes.rule(r, "seaTransport")
        if ports.isEmpty {
            guard !r.portControl.isNull, !r.portControl.ports.isNull else { return 0 }
            let ownsAnyPort = r.portControl.ports.objectEntries.contains { _, pc in
                let lo = pc.landOwnerId.optionalString ?? ""
                return !lo.isEmpty && RunWindow.access(r, nation, lo)
            }
            guard ownsAnyPort else { return 0 }
            return max(2, Int((2.0 * transportMult).rounded()))
        }
        let ships = Naval.fleets(r)
            .filter { $0.nationId.optionalString == nation && $0.status.asString != "lost" }
            .reduce(0) { $0 + max(0, $1.ships.asInt) }
        let bonus = (!r.regimes.isNull && !r.regimes.nations[nation].isNull)
            ? safeInt(r.regimes.nations[nation].seaTransportBonus.optionalNumber) : 0
        let provinces = r.world.provinces.asArray
        let dockBonus = ports.reduce(0) { sum, idx in
            guard provinces.indices.contains(idx) else { return sum }
            return sum + max(0, SeaDominion.shipyardLevel(r, provinceId: provinces[idx].id.asString) - 1)
        }
        let techBonus = max(0, WorldDepth.techLevel(r, nation: nation, branch: .naval) - 1)
        let wonderSea = GrandSystems.seaTransportBonus(r, nation: nation)
        let raw = ports.count * 5 + ships * 2 + bonus * 2 + dockBonus * 3 + techBonus * 2 + wonderSea * 2 + 4
        return max(4, Int((Double(raw) * transportMult).rounded()))
    }

    /// 统计该国当前已在海上航行或已排定渡海航程的陆军支数（可排除正在重下军令的军队本身）。
    /// v39.1.9：滞留海面待合编/撤退的极小残兵（如 225 人残部）不再永久挤爆主力军团的跨海运力配额！
    public static func activeSeaTransports(_ r: JS, nation: String, excludingArmyId: String? = nil) -> Int {
        guard let bridge = Armies.bridge else { return 0 }
        let g = bridge.graph
        let appMode = UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy
        let tinyFloor = appMode ? AIConfig.current.autoMerge.seaTinyTransportTroops : 0.0
        var count = 0
        for a in r.world.armies.asArray where a.nationId.optionalString == nation && a.troops.asNumber > 0 && a.status.asString != "destroyed" {
            let aid = a.id.asString
            if aid == excludingArmyId { continue }
            if appMode {
                let troops = a.troops.asNumber
                let st = a.status.asString
                if troops < tinyFloor && (st == "retreating" || troops < 450.0) {
                    continue
                }
            }
            let rec = r.armyPositions.records[aid]
            guard !rec.isNull else { continue }
            let tr = bridge.travel(rec)
            guard !tr.nodes.isEmpty else { continue }
            let loc = g.location(tr)
            if g.provinces.indices.contains(loc.cell) && g.provinces[loc.cell] < 0 {
                count += 1
            } else if tr.status == .moving {
                // A column has released its last sea passage as soon as it
                // crosses the shore gate. Future passages still reserve a place.
                let start = appMode ? min(tr.nodes.count - 1, max(0, tr.leg)) : 0
                let tail = start + (appMode && tr.crossed ? 1 : 0)
                if tr.nodes.dropFirst(tail).contains(where: { g.provinces.indices.contains($0) && g.provinces[$0] < 0 }) {
                    count += 1
                }
            }
        }
        return count
    }

    /// 判断某支陆军是否正获得近海友军战斗舰队的岸轰火力支援（两栖抢滩登陆减免罚值与破城加成）。
    public static func hasOffshoreNavalSupport(_ r: JS, nation: String, at point: (x: Double, y: Double)) -> Bool {
        navalSupportPower(r, nation: nation, at: point) > 0
    }

    /// v16.6.0/v18.0.0：量化近海友军舰队岸轰与舰载机支援强度（航母特混编队射程延伸至 175 单位，主力舰与护航指令提供强力岸轰压制）。
    public static func navalSupportPower(_ r: JS, nation: String, at point: (x: Double, y: Double)) -> Double {
        guard let bridge = Armies.bridge, !r.navy.isNull, !r.navy.fleets.isNull else { return 0 }
        let g = bridge.graph
        let era = HistoricalEra.current(r)
        var power = 0.0
        for fl in r.navy.fleets.asArray where fl.status.asString != "lost" && fl.ships.asInt > 0 {
            let fn = fl.nationId.asString
            guard RunWindow.access(r, nation, fn) else { continue }
            let rec = r.fleetPositions.records[fl.id.asString]
            guard !rec.isNull else { continue }
            let fp = g.location(bridge.travel(rec)).point
            let meta = fleetMeta(r, fleet: fl)
            let isCarrierCapable = era.isModernAirEra && meta.heavy >= 2 && WorldDepth.techLevel(r, nation: fn, branch: .naval) >= 4
            let range = isCarrierCapable ? 175.0 : ((meta.mission == .escort || meta.heavy >= 2) ? 145.0 : 120.0)
            let dx = fp.x - point.x, dy = fp.y - point.y
            if abs(dx) <= range && abs(dy) <= range && dx * dx + dy * dy <= range * range {
                let carrierBoost = isCarrierCapable ? 0.30 : 0.0
                power += Double(fl.ships.asInt) * (1.0 + 0.45 * meta.heavyShare + (meta.mission == .escort ? 0.25 : 0.0) + carrierBoost)
            }
        }
        return power
    }

    // 每十名船员对应一人口。未满十人的余数留在本港，反复缩编不会取整生成人口。
    static func spareCrew(_ stock: JS) -> Int {
        min(9, max(0, stock.spareSailors.safeOptionalInt ?? 0))
    }

    /// 与驻军恢复同口径，先留十日民粮，再按实际补入人数扣粮。仅紧急命令额外装船。
    static func dockStores(_ fl: JS, stock: JS, crewLimit: Int, load: Bool) -> (crew: Int, food: Double) {
        guard let population = stock.population.optionalNumber, population.isFinite, population >= 0,
              let grain = stock.grain.optionalNumber, grain.isFinite, grain >= 0,
              let aboard = fl.food.optionalNumber, aboard.isFinite, aboard >= 0 else { return (0, 0) }
        let surplus = max(0, grain - population * 10)
        let spare = spareCrew(stock)
        let missing = max(0, fl.ships.asInt * SeaDominion.crewPerShip - fl.crew.asInt)
        let available = min(Double(min(missing, crewLimit)), population.rounded(.down) * 10 + Double(spare), surplus)
        let recruits = Int(available.rounded(.down))
        if recruits > 0 {
            let required = (max(0, recruits - spare) + 9) / 10
            stock.population = JS(population - Double(required))
            stock.spareSailors = JS(spare + required * 10 - recruits)
            fl.crew = JS(fl.crew.asInt + recruits)
        }
        let loaded = load ? max(0, min(Double(fl.crew.asInt) * 55 - aboard, surplus - Double(recruits))) : 0
        if loaded > 0 { fl.food = JS(aboard + loaded) }
        if recruits > 0 || loaded > 0 { stock.grain = JS(grain - (Double(recruits) + loaded)) }
        return (recruits, loaded)
    }

    /// 每日海战、海域制海权、海峡/咽喉封锁截杀、运兵船队护航反击、两栖抢滩登陆与天时战损结算（v16.6.0/v38.3.5 复用 WorldSoA 位图矩阵与预构建 `space`）。
    public static func dailyTick(_ r: JS, soa existingSoA: WorldSoA? = nil, space existingSpace: [Armies.Located]? = nil, settleFood: Bool = false) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return }
        guard let bridge = Armies.bridge else { return }
        let g = bridge.graph
        let space = existingSpace ?? Armies.space(r)
        let soa = existingSoA ?? WorldSoA.shared(for: r)

        if r.regimes.wasAtSea.isNull { r.regimes.wasAtSea = .object() }
        if r.regimes.landingDays.isNull { r.regimes.landingDays = .object() }
        if r.regimes.seaSupplyCut.isNull { r.regimes.seaSupplyCut = .object() }
        r.regimes.escortingFleets = .object()
        r.regimes.blockadingFleets = .object()
        let oldBlockades = r.regimes.blockadedPorts
        r.regimes.blockadedPorts = .object()
        r.regimes.seaSupremacy = .object()

        let hasAnyWar = soa.warCount > 0
        @inline(__always) func fastWar(_ a: String, _ b: String) -> Bool { soa.isAtWar(a, b) }
        @inline(__always) func fastAccess(_ a: String, _ b: String) -> Bool { soa.hasAccess(a, b) }
        var docCache = [String: MilitaryDoctrines.Spec]()
        func fastDoc(_ nid: String) -> MilitaryDoctrines.Spec {
            if let d = docCache[nid] { return d }
            let d = MilitaryDoctrines.doctrine(r, nationId: nid); docCache[nid] = d; return d
        }

        // 1. 收集所有活跃舰队实时坐标、所在海域与三舰种/指令档案，并执行安全港船坞日常抢修与补员
        struct LiveFleet { let js: JS; let id: String; let nation: String; let x: Double; let y: Double; let seaComp: Int; let ships: Int; let meta: FleetMeta; let blockadeRad: Double; let blockadeRad2: Double; let escortRad: Double; let escortRad2: Double; let raidRad: Double; let raidRad2: Double }
        var liveFleets = [LiveFleet]()
        var seaPowerByComp = [Int: [String: Double]]()
        var portsByComp = [Int: [Naval.Port]]()
        var crewStocks = [String: JS]()
        r.regimes.repairingFleets = .object()
        let day = r.world.day.asInt
        if !r.navy.isNull, !r.navy.fleets.isNull {
            let allFleets = r.navy.fleets.asArray
            if !allFleets.isEmpty, let sea = Naval.sea {
                for pt in sea.ports {
                    let c = sea.component(pt.node)
                    if c >= 0 { portsByComp[c, default: []].append(pt) }
                }
            }
            liveFleets.reserveCapacity(allFleets.count)
            for fl in allFleets where fl.status.asString != "lost" && fl.ships.asInt > 0 {
                let fid = fl.id.asString
                let rec = r.fleetPositions.records[fid]
                guard !rec.isNull else { continue }
                let loc = g.location(bridge.travel(rec))
                let pt = loc.point
                let meta = fleetMeta(r, fleet: fl)
                let face = g.faces.indices.contains(loc.cell) ? Int(g.faces[loc.cell]) : -1
                let comp = Naval.sea?.component(face) ?? -1
                let nationId = fl.nationId.asString
                let chainBoost = meta.admiralSkill == .ironChain ? 1.30 : 1.0
                let bRad = (55.0 + meta.gunboatShare * 26.0 + (meta.mission == .blockade ? 12.0 : 0.0)) * chainBoost
                let eRad = 98.0 + meta.lightShare * 34.0 + (meta.mission == .escort ? 24.0 : 0.0)
                let rRad = 86.0 + meta.lightShare * 28.0 + (meta.mission == .raid ? 22.0 : 0.0)
                liveFleets.append(LiveFleet(js: fl, id: fid, nation: nationId, x: pt.x, y: pt.y, seaComp: comp, ships: fl.ships.asInt, meta: meta, blockadeRad: bRad, blockadeRad2: bRad * bRad, escortRad: eRad, escortRad2: eRad * eRad, raidRad: rRad, raidRad2: rRad * rRad))
            }
        }

        // 1a. 判定近海港口封锁：仅在全局有战事且有舰队落入端口包围盒时结算（零无谓全图扫！）
        if hasAnyWar, !liveFleets.isEmpty, let sea = Naval.sea, !r.portControl.isNull, !r.portControl.ports.isNull {
            for port in sea.ports {
                let px = port.center.x, py = port.center.y
                let pid = port.provinceId
                let pc = r.portControl.ports[pid]
                guard !pc.isNull, let land = pc.landOwnerId.optionalString else { continue }
                // An occupied port can deny trade to the landowner while remaining
                // open to its own escorts. Pressure is relative to the dock operator.
                let holder = pc.occupierId.optionalString ?? land
                let owner = holder != land && OperationalAI.heldHarbour(r, pid, by: holder, soa: soa) ? holder : land
                let component = sea.component(port.node)
                guard component >= 0 else { continue }
                var hostiles = [LiveFleet]()
                var hPower = 0.0
                var fPower = 0.0
                for fl in liveFleets where fl.seaComp == component {
                    let dx = fl.x - px, dy = fl.y - py
                    if abs(dx) > fl.blockadeRad && abs(dx) > 60 { continue }
                    if abs(dy) > fl.blockadeRad && abs(dy) > 60 { continue }
                    let d2 = dx * dx + dy * dy
                    if d2 <= fl.blockadeRad2 && fastWar(owner, fl.nation) {
                        hostiles.append(fl)
                        hPower += Double(fl.ships) * (1.0 + 0.45 * fl.meta.gunboatShare + (fl.meta.mission == .blockade ? 0.30 : 0.0) + (fl.meta.admiralSkill == .ironChain ? 0.35 : 0.0))
                    } else if d2 <= 3600 && fastAccess(owner, fl.nation) {
                        fPower += Double(fl.ships) * (1.0 + 0.25 * fl.meta.heavyShare)
                    }
                }
                if hPower > fPower && hPower > 0 {
                    r.regimes.blockadedPorts[pid] = JS(true)
                    for hf in hostiles {
                        r.regimes.blockadingFleets[hf.id] = JS(true)
                        if day % 10 == 0 {
                            let curXp = r.regimes.fleetMeta[hf.id].xp.optionalNumber ?? 0
                            r.regimes.fleetMeta[hf.id].xp = JS(curXp + 2)
                            let chainMult = hf.meta.admiralSkill == .ironChain ? 1.40 : 1.0
                            let spoil = (16.0 + Double(hf.ships) * 4.5) * (1.0 + 0.35 * hf.meta.gunboatShare) * chainMult
                            let atkFin = r.finance.nations[hf.nation], defFin = r.finance.nations[owner]
                            if !atkFin.isNull && !defFin.isNull {
                                let defGold = max(0, defFin.gold.optionalNumber ?? 0)
                                let taken = min(defGold * 0.03, spoil)
                                if taken >= 5 {
                                    defFin.gold = JS(max(0, defGold - taken))
                                    atkFin.gold = JS((atkFin.gold.optionalNumber ?? 0) + taken)
                                }
                                let defDest = r.destiny.nations[owner]
                                if !defDest.isNull {
                                    let pressure = 0.25 * chainMult
                                    defDest.destiny = JS(max(5, (defDest.destiny.optionalNumber ?? 50) - pressure))
                                }
                            }
                        }
                    }
                }
            }
        }

        let blocked = r.regimes.blockadedPorts
        let previousCount = oldBlockades.isNull ? 0 : oldBlockades.objectCount
        if previousCount != blocked.objectCount || blocked.objectKeys.contains(where: { !oldBlockades[$0].isTruthy }) {
            soa.invalidateSeaSupply()
            Naval.revise(r)
        }
        if settleFood {
            Profile.measure("d.fleets") { Naval.settleFleetFood(r) }
            liveFleets.removeAll { $0.js.status.optionalString == "lost" }
        }
        for item in liveFleets {
            let fl = item.js, fid = item.id, comp = item.seaComp, meta = item.meta, nationId = item.nation
            if comp >= 0 {
                let spow = Double(fl.ships.asInt) * (1.0 + 0.35 * meta.heavyShare + (meta.mission == .patrol ? 0.20 : 0.0))
                seaPowerByComp[comp, default: [:]][nationId, default: 0] += spow
            }

            // 复用当天日结已验证的泊位。失港、封锁、退却、接战或仅在港外经过均无凭据。
            let st = r.fleetPositions.records[fid].status.asString
            if (st == "arrived" || st == "halted"), fl.lastRationDay.safeOptionalInt == day,
               let served = fl.lastRationPort.optionalString,
               let dockedPort = portsByComp[comp]?.first(where: { $0.id == served }),
               let pc = r.portControl.isNull ? nil : r.portControl.ports[dockedPort.provinceId],
               !pc.isNull,
               let myNation = fl.nationId.optionalString {
                let isHomeDock = pc.occupierId.optionalString == myNation && pc.landOwnerId.optionalString == myNation && !isPortBlockaded(r, provinceId: dockedPort.provinceId, landOwner: myNation)
                let isForwardBase = pc.occupierId.optionalString == myNation && pc.landOwnerId.optionalString != myNation && (pc.value.optionalNumber ?? 0) >= 15
                if (isHomeDock || isForwardBase) && !r.regimes.blockadedPorts[dockedPort.provinceId].isTruthy {
                    let maxHull = Double(fl.ships.asInt) * 100.0
                    let curHull = r.maritime.hulls[fid].optionalNumber ?? maxHull
                    let maxCrew = fl.ships.asInt * 200
                    let curCrew = fl.crew.asInt
                    let baseScale = isHomeDock ? 1.0 : 0.65
                    // Food is transferred from the actual inventory once by
                    // Naval.settleFleetFood, including at captured harbours.
                    if fl.lastDockWorkDay.safeOptionalInt == day {
                        r.regimes.repairingFleets[fid] = JS(true)
                    } else if curHull < maxHull - 0.5 || curCrew < maxCrew {
                        let dockLvl = isHomeDock ? SeaDominion.shipyardLevel(r, provinceId: dockedPort.provinceId) : 1
                        let dockSpeed = (dockLvl >= 3 ? 1.70 : dockLvl == 2 ? 1.35 : 1.0) * baseScale
                        let rate = (meta.mission == .refit ? 0.065 : 0.025) * dockSpeed
                        let nextHull = min(maxHull, curHull + maxHull * rate)
                        r.maritime.hulls[fid] = JS(nextHull)
                        // 前进港可以修舰，但不征用敌国当地人口。
                        if isHomeDock && curCrew < maxCrew {
                            if crewStocks.isEmpty {
                                for stock in r.world.statecraft.provinces.asArray { crewStocks[stock.fieldString("provinceId")] = stock }
                            }
                            if let stock = crewStocks[dockedPort.provinceId] {
                                let limit = Int((Double(meta.mission == .refit ? 24 : 10) * dockSpeed).rounded())
                                _ = dockStores(fl, stock: stock, crewLimit: limit, load: false)
                            }
                        }
                        if nextHull > curHull || fl.crew.asInt > curCrew {
                            fl.lastDockWorkDay = JS(day)
                            r.regimes.repairingFleets[fid] = JS(true)
                        }
                        if meta.mission == .refit && nextHull >= maxHull * 0.90 && fl.crew.asInt >= Int(Double(maxCrew) * 0.85) {
                            r.regimes.fleetMeta[fid].mission = JS("patrol")
                        }
                    } else if meta.mission == .refit {
                        // 修缮满编后自动切回制海巡弋，避免舰队永远停在船坞发呆
                        r.regimes.fleetMeta[fid].mission = JS("patrol")
                    }
                }
            }
        }

        // 1b. v16.6.0 汇总各连通海域制海权归属（供海峡封锁、制海截杀加成与 UI 展示）
        var dominantSeaOwner = [Int: (nation: String, share: Double)]()
        for comp in seaPowerByComp.keys.sorted() {
            guard let table = seaPowerByComp[comp] else { continue }
            var total = 0.0
            var topN = "", topV = 0.0
            for nid in table.keys.sorted() {
                let v = table[nid] ?? 0
                total += v
                if v > topV { topV = v; topN = nid }
            }
            if total > 0 && !topN.isEmpty {
                let share = topV / total
                dominantSeaOwner[comp] = (topN, share)
                let entry = JS.object()
                entry.nation = JS(topN)
                entry.share = JS.num(share)
                r.regimes.seaSupremacy[String(comp)] = entry
            }
        }

        // 2. 破交袭扰舰队主动劫掠敌方海上商路（每 10 日靠近敌国海港 140 单位内即掠夺商税并削弱敌国运）
        if day % 10 == 5, hasAnyWar, !portsByComp.isEmpty, !r.portControl.isNull, !r.portControl.ports.isNull {
            for rf in liveFleets where rf.meta.mission == .raid {
                guard let compPorts = portsByComp[rf.seaComp],
                      let victimPort = compPorts.first(where: { port in
                    let dx = rf.x - port.center.x, dy = rf.y - port.center.y
                    guard abs(dx) <= 140 && abs(dy) <= 140 && dx * dx + dy * dy <= 19600 else { return false }
                    let pc = r.portControl.ports[port.provinceId]
                    guard !pc.isNull, let owner = pc.landOwnerId.optionalString else { return false }
                    return fastWar(rf.nation, owner)
                }) else { continue }
                let owner = r.portControl.ports[victimPort.provinceId].landOwnerId.asString
                let raidBoost = rf.meta.admiralSkill == .commerceRaider ? 1.40 : 1.0
                let loot = (14.0 + Double(rf.ships) * 4.2) * (1.0 + 0.30 * rf.meta.lightShare) * raidBoost
                let atkFin = r.finance.nations[rf.nation], defFin = r.finance.nations[owner]
                if !atkFin.isNull && !defFin.isNull {
                    let defGold = max(0, defFin.gold.optionalNumber ?? 0)
                    let taken = min(defGold * 0.025, loot)
                    if taken >= 4 {
                        defFin.gold = JS(max(0, defGold - taken))
                        atkFin.gold = JS((atkFin.gold.optionalNumber ?? 0) + taken)
                        let curXp = r.regimes.fleetMeta[rf.id].xp.optionalNumber ?? 0
                        r.regimes.fleetMeta[rf.id].xp = JS(curXp + 2)
                    }
                }
            }
        }

        // 1c. v39.0.9 航母特混舰队超视距海空突击（二战/现代时代，重舰 ≥2 且海科 ≥4 的特混舰队每 3 日对 175 单位内同海域敌舰发动舰载机空袭，并压制 155 单位内敌港控制度）
        let eraNow = HistoricalEra.current(r)
        if eraNow.isModernAirEra && hasAnyWar && day % 3 == 1 && !liveFleets.isEmpty {
            var navTechCache = [String: Int]()
            func navTech(_ nid: String) -> Int {
                if let t = navTechCache[nid] { return t }
                let t = WorldDepth.techLevel(r, nation: nid, branch: .naval)
                navTechCache[nid] = t
                return t
            }
            for cf in liveFleets where cf.meta.heavy >= 2 && navTech(cf.nation) >= 4 {
                let airStrikeRange2 = 175.0 * 175.0
                for ef in liveFleets where ef.id != cf.id && ef.seaComp == cf.seaComp && fastWar(cf.nation, ef.nation) {
                    let dx = cf.x - ef.x, dy = cf.y - ef.y
                    guard abs(dx) <= 175.0 && abs(dy) <= 175.0 && dx * dx + dy * dy <= airStrikeRange2 else { continue }
                    let enemyHasCarrier = ef.meta.heavy >= 2 && navTech(ef.nation) >= 4
                    let baseDmg = Double(cf.meta.heavy) * (enemyHasCarrier ? 10.0 : 18.0)
                    let curHull = r.maritime.hulls[ef.id].optionalNumber ?? Double(ef.ships * 100)
                    let minSurvive = max(12.0, Double(ef.ships) * 8.0)
                    if curHull > minSurvive {
                        r.maritime.hulls[ef.id] = JS.num(max(minSurvive, curHull - baseDmg))
                        let curXp = r.regimes.fleetMeta[cf.id].xp.optionalNumber ?? 0
                        r.regimes.fleetMeta[cf.id].xp = JS.num(curXp + 1.5)
                    }
                    break
                }
                if let sea = Naval.sea, !r.portControl.isNull, !r.portControl.ports.isNull {
                    for port in sea.ports {
                        let dx = cf.x - port.center.x, dy = cf.y - port.center.y
                        guard abs(dx) <= 155.0 && abs(dy) <= 155.0 && dx * dx + dy * dy <= 24025.0 else { continue }
                        let pc = r.portControl.ports[port.provinceId]
                        guard !pc.isNull, let owner = pc.landOwnerId.optionalString, fastWar(cf.nation, owner) else { continue }
                        let curVal = pc.value.optionalNumber ?? 100.0
                        if curVal > 20.0 {
                            pc.value = JS.num(max(20.0, curVal - Double(cf.meta.heavy) * 2.5))
                        }
                        break
                    }
                }
            }
        }

        // 3. 逐军更新登船、护航、敌舰海上截杀、两栖抢滩登陆与海外封锁断补、以及天时恶劣天气损耗
        // v38.3.5：提升空表短路标志与纯整型本土判定，陆地和平常规驻军跳过全部 JS 字典查询与无谓清理循环！
        let wasAtSeaObj = r.regimes.wasAtSea
        let landingDaysObj = r.regimes.landingDays
        let seaSupplyCutObj = r.regimes.seaSupplyCut
        let hasWasAtSea = wasAtSeaObj.objectCount > 0
        let hasLandingDays = landingDaysObj.objectCount > 0
        let hasSeaSupplyCut = seaSupplyCutObj.objectCount > 0
        let hasDisasters = !r.regimes.disasters.isNull && r.regimes.disasters.length > 0
        let needLiveTracking = hasWasAtSea || hasLandingDays || hasSeaSupplyCut
        var liveArmyIds = needLiveTracking ? Set<String>(minimumCapacity: space.count) : Set<String>()
        var blockadeCache = [String: (ports: Int, held: Int)]()
        let gProvs = g.provinces
        let pCount = soa.provinceCount
        let soaCtrl = soa.provController
        let soaNationIdx = soa.nationIndex

        for v in space {
            let a = v.army
            guard a.fieldNumber("troops") > 0 && a.fieldString("status") != "destroyed" else { continue }
            let aid = a.fieldString("id")
            if needLiveTracking { liveArmyIds.insert(aid) }
            let atSea = v.province == nil
            let wasSea = hasWasAtSea && wasAtSeaObj[aid].isTruthy
            let nation = a.fieldString("nationId")

            if !atSea && !wasSea && !hasLandingDays && !hasSeaSupplyCut && !hasDisasters {
                if v.cell >= 0 && v.cell < gProvs.count {
                    let q = Int(gProvs[v.cell])
                    if q >= 0 && q < pCount, let nIdx = soaNationIdx[nation], Int(soaCtrl[q]) == nIdx {
                        continue
                    }
                }
            }

            if atSea {
                // The carrier already participates in ship combat. Do not also
                // resolve a second virtual convoy at the same location.
                let passage = r.regimes.passages[aid]
                if passage.loaded.isTruthy || (passage.stage.optionalString == "landing"
                    && liveFleets.contains(where: { $0.id == passage.carrierFleetId.optionalString && CarrierTransit.owns(r, $0.js) })) {
                    wasAtSeaObj[aid] = JS(true)
                    continue
                }
                let loc = g.location(bridge.travel(v.travel))
                let ax = loc.point.x, ay = loc.point.y
                wasAtSeaObj[aid] = JS(true)
                if hasLandingDays { landingDaysObj.delete(aid) }
                if hasSeaSupplyCut { seaSupplyCutObj.delete(aid) }

                var escorts = [LiveFleet]()
                var firstRaider: LiveFleet?
                for fl in liveFleets {
                    let dx = fl.x - ax, dy = fl.y - ay
                    if abs(dx) > fl.escortRad && abs(dx) > fl.raidRad { continue }
                    if abs(dy) > fl.escortRad && abs(dy) > fl.raidRad { continue }
                    let d2 = dx * dx + dy * dy
                    if d2 <= fl.escortRad2 && fastAccess(nation, fl.nation) {
                        escorts.append(fl)
                        r.regimes.escortingFleets[fl.id] = JS(true)
                    } else if firstRaider == nil && d2 <= fl.raidRad2 && fastWar(nation, fl.nation) {
                        firstRaider = fl
                    }
                }
                if let raider = firstRaider {
                    let escorted = !escorts.isEmpty
                    let strongEscort = escorts.contains { $0.meta.mission == .escort || $0.meta.heavy >= 2 }
                    var lossRate = escorted ? (strongEscort ? 0.035 : 0.055) : 0.18
                    if raider.meta.mission == .raid { lossRate *= 1.35 }
                    if raider.meta.admiralSkill == .commerceRaider { lossRate *= 1.40 }
                    // v16.6.0 敌方制海权海峡封锁压制：当敌国掌控该海域 >65% 制海权时，无护航跨海运兵遭剧烈拦截！
                    if let dom = dominantSeaOwner[raider.seaComp], dom.share >= 0.65, fastWar(nation, dom.nation), !escorted {
                        lossRate *= 1.45
                    }
                    lossRate *= (1.0 + 0.25 * raider.meta.lightShare + Double(raider.meta.rank) * 0.06)
                    let curTroops = max(0, a.troops.asNumber)
                    let lost = max(1.0, (curTroops * min(0.50, lossRate)).rounded())
                    let nextTroops = max(0.0, curTroops - lost)
                    a.troops = JS.num(nextTroops)
                    a.morale = JS.num(max(0, (a.morale.optionalNumber ?? 60) - (escorted ? 5 : 18)))
                    // v16.6.0 修复：归入正式战损表 "combat"（原 "soldiers" 键未计入总阵亡统计！）
                    Wars.recordLoss(r, nation, "combat", safeInt(lost))
                    let curXp = r.regimes.fleetMeta[raider.id].xp.optionalNumber ?? 0
                    r.regimes.fleetMeta[raider.id].xp = JS.num(curXp + (nextTroops <= 0 ? 18 : 4))
                    // v16.6.0 护航舰队真实火力反击：按护航总舰数与主力战舰占比计算真实反击船体伤害，可重创乃至击沉孤身破交舰！
                    if escorted, !r.maritime.isNull, !r.maritime.hulls.isNull {
                        let curHull = r.maritime.hulls[raider.id].optionalNumber ?? 100
                        let escortFire = escorts.reduce(0.0) { $0 + Double($1.ships) * (4.5 + 3.2 * $1.meta.heavyShare + ($1.meta.mission == .escort ? 2.5 : 0)) }
                        let counterDmg = max(strongEscort ? 18.0 : 12.0, min(95.0, escortFire))
                        let nextHull = max(0.0, curHull - counterDmg)
                        r.maritime.hulls[raider.id] = JS.num(nextHull)
                        if nextHull <= 0 {
                            raider.js.status = JS.str("lost")
                            raider.js.patrol = JS.bool(false)
                            r.maritime.retreating.delete(raider.id)
                            let haltedRec = r.fleetPositions.records[raider.id].clone()
                            haltedRec.status = JS.str("halted")
                            r.fleetPositions.records[raider.id] = haltedRec
                            RunWindow.noteTravelRecordMutation()
                            Daily.event(r, "war", "护航水师反杀击沉\(raider.js.name.asString)", "敌方破交舰队企图截击运兵船队，反遭重型护航编队集火击沉！")
                        }
                        for ef in escorts {
                            let ex = r.regimes.fleetMeta[ef.id].xp.optionalNumber ?? 0
                            r.regimes.fleetMeta[ef.id].xp = JS.num(ex + 3)
                        }
                    }
                    if nextTroops <= 0 {
                        Daily.recordArmyRemoval(r, army: a, reason: "sunk")
                        a.status = JS.str("destroyed")
                        Daily.event(r, "war", "\(raider.js.name.asString)海上截沉\(a.name.asString)运兵船队",
                                    escorted ? "虽有友军战舰护航，运兵船队仍在激烈海战中倾覆。" : "无舰队护航的运兵船队遭敌水师截杀覆没于海上！")
                    } else if day % 3 == 0 {
                        Daily.event(r, "war", "\(raider.js.name.asString)在海上截击\(a.name.asString)运兵船队（折损 \(safeInt(lost)) 人）",
                                    escorted ? "己方护航舰队奋力掩护，将运兵船损失压减七成。" : "缺乏战舰护航，运兵船队在海上惨遭敌舰炮火轰击！")
                    }
                }
            } else {
                let seaExit: Int? = {
                    guard let province = v.province, fastWar(nation, province.fieldString("controller")),
                          let ni = soaNationIdx[nation], let pi = soa.provIndex[province.fieldString("id")] else { return nil }
                    return soa.retreatHub(r, nationIdx: ni, province: pi)
                }()
                if wasSea {
                    r.regimes.wasAtSea.delete(aid)
                    if let p = v.province {
                        let ctrl = p.controller.asString
                        if fastWar(nation, ctrl) {
                            let pid = p.fieldString("id")
                            let portOcc = (!r.portControl.isNull && !r.portControl.ports.isNull)
                                ? (r.portControl.ports[pid].occupierId.optionalString ?? "") : ""
                            let hasPortBridgehead = !portOcc.isEmpty && fastAccess(nation, portOcc)
                                && OperationalAI.heldHarbour(r, pid, by: portOcc, soa: soa)
                                && !r.regimes.blockadedPorts[pid].isTruthy
                            if hasPortBridgehead {
                                // 海港功能①：从己方或盟友已夺占的港口桥头堡登岸，免除 −45% 抢滩减益！
                                if hasLandingDays { landingDaysObj.delete(aid) }
                                Daily.event(r, "war", "\(a.name.asString)经\(p.name.asString)海港桥头堡平稳登岸",
                                            seaExit != nil ? "港口已由友军控制，海路可通。军团继续消耗随军存粮。" : "港口已由友军控制，免除强行抢滩减益。回航通道仍未打通。")
                            } else {
                                let loc = g.location(bridge.travel(v.travel))
                                r.regimes.landingDays[aid] = JS.int(4)
                                if (a.optFieldNumber("supplies") ?? 50) > 35 { a.supplies = JS(35) }
                                let hasFire = liveFleets.contains { fl in
                                    let range = (fl.meta.mission == .escort || fl.meta.heavy >= 2) ? 140.0 : 120.0
                                    let dx = fl.x - loc.point.x, dy = fl.y - loc.point.y
                                    return abs(dx) <= range && abs(dy) <= range && dx * dx + dy * dy <= range * range && fastAccess(nation, fl.nation)
                                }
                                Daily.event(r, "war", "\(a.name.asString)于\(p.name.asString)发起强行抢滩登陆",
                                            hasFire ? "近海主力舰队实施猛烈舰炮岸轰掩护，大幅削减抢滩惩罚！" : "无已占海港与岸轰掩护，抢滩部队承受 −45% 登陆减益且补给封顶 35%。")
                            }
                        }
                    }
                } else if hasLandingDays, let remRaw = landingDaysObj[aid].optionalNumber, remRaw.isFinite, Int(remRaw) > 0 {
                    let rem = Int(remRaw)
                    if rem <= 1 { landingDaysObj.delete(aid) } else { landingDaysObj[aid] = JS.int(rem - 1) }
                }

                // 港口全封锁导致的海外补给线切断（按国缓存 Naval.blockade）
                if let p = v.province {
                    let pCtrl = p.fieldString("controller")
                    if pCtrl != nation {
                        let blk = blockadeCache[nation] ?? {
                            let b = Naval.blockade(r, nation)
                            blockadeCache[nation] = b
                            return b
                        }()
                        let hasFriendlyNeighbor = p.neighbors.asArray.contains { nb in
                            guard let ni = soa.provIndex[nb.asString] else { return false }
                            let nc = r.world.provinces[ni].fieldString("controller")
                            return nc == nation || (!nc.isEmpty && fastAccess(nation, nc))
                        }
                        let isolatedUnportedBeachhead = fastWar(nation, pCtrl) && seaExit == nil && !hasFriendlyNeighbor
                        let homeAllBlocked = blk.ports > 0 && blk.held >= blk.ports && seaExit == nil
                        if homeAllBlocked || isolatedUnportedBeachhead {
                            seaSupplyCutObj[aid] = JS(true)
                            let capSup = isolatedUnportedBeachhead ? 35.0 : 100.0
                            let drained = max(0, min(capSup, (a.optFieldNumber("supplies") ?? 50) - (homeAllBlocked ? 9 : 6)))
                            a.supplies = JS(drained)
                            a.morale = JS(max(10, (a.optFieldNumber("morale") ?? 60) - 3.5))
                        } else if hasSeaSupplyCut && !seaSupplyCutObj[aid].isNull {
                            seaSupplyCutObj.delete(aid)
                        }
                        if fastWar(nation, pCtrl) {
                            let enemyDoc = fastDoc(pCtrl)
                            if enemyDoc.enemySupplyDrainMult > 1.05 {
                                let extraDrain = (enemyDoc.enemySupplyDrainMult - 1.0) * 3.5
                                a.supplies = JS(max(0, (a.optFieldNumber("supplies") ?? 50) - extraDrain))
                            }
                        }
                    } else if hasSeaSupplyCut && !seaSupplyCutObj[aid].isNull {
                        seaSupplyCutObj.delete(aid)
                    }

                    // 天时天气联动：暴雪与大旱对滞留战区军队造成真实补给消耗（大纵深/严寒适应学说减免寒冬损耗）
                    if hasDisasters, let dis = Regimes.disasterAt(r, p.fieldString("id")) {
                        if dis == "snow" {
                            let docSelf = fastDoc(nation)
                            let snowLoss = 3.0 * max(0.35, min(1.5, docSelf.winterAttritionMult))
                            a.supplies = JS(max(0, (a.optFieldNumber("supplies") ?? 50) - snowLoss))
                        } else if dis == "drought" {
                            a.supplies = JS(max(0, (a.optFieldNumber("supplies") ?? 50) - 4))
                        }
                    }
                }
            }
        }

        // 清理已亡军队的残留键（空表直接跳过，零 objectKeys 分配）
        if needLiveTracking {
            if wasAtSeaObj.objectCount > 0 {
                for k in wasAtSeaObj.objectKeys where !liveArmyIds.contains(k) { wasAtSeaObj.delete(k) }
            }
            if landingDaysObj.objectCount > 0 {
                for k in landingDaysObj.objectKeys where !liveArmyIds.contains(k) { landingDaysObj.delete(k) }
            }
            if seaSupplyCutObj.objectCount > 0 {
                for k in seaSupplyCutObj.objectKeys where !liveArmyIds.contains(k) { seaSupplyCutObj.delete(k) }
            }
        }

        // v18.0.0 / v39.1.9 统一海战修整仲裁（与 SeaZoneControl / Naval 共用统一阈值，杜绝三方互相覆写 mission 抖动）：
        if !liveFleets.isEmpty && !r.maritime.isNull && !r.maritime.hulls.isNull {
            let manualFleets = (r.voyages.isNull || r.voyages.manualFleets.length == 0) ? Set<String>() : Set(r.voyages.manualFleets.asArray.map(\.asString))
            for fl in liveFleets where !manualFleets.contains(fl.id) {
                let playerLocked = !r.regimes.fleetMeta.isNull && r.regimes.fleetMeta[fl.id].playerMission.isTruthy
                if playerLocked { continue }
                let maxHull = Double(max(1, fl.ships)) * 100.0
                let curHull = r.maritime.hulls[fl.id].optionalNumber ?? maxHull
                let ratio = curHull / maxHull
                let retreatFloor = AIProfile.retreatThresholdQuick(r, nationId: fl.nation)
                if ratio < retreatFloor && fl.meta.mission != .refit {
                    r.regimes.fleetMeta[fl.id].mission = JS.str(FleetMission.refit.rawValue)
                } else if ratio >= 0.85 && fl.meta.mission == .refit {
                    r.regimes.fleetMeta[fl.id].mission = JS.str(FleetMission.patrol.rawValue)
                }
            }
        }

        if hasAnyWar, let sea = Naval.sea, !liveFleets.isEmpty {
            let era = HistoricalEra.current(r)
            var bombardedProvs = Set<String>()
            for fl in liveFleets where fl.meta.heavy >= 1 && (fl.meta.mission == .patrol || fl.meta.mission == .escort || fl.meta.mission == .blockade) {
                let range = (era.isModernAirEra && fl.meta.heavy >= 2) ? 165.0 : 125.0
                let r2 = range * range
                for port in sea.ports {
                    let pid = port.provinceId
                    guard !bombardedProvs.contains(pid), let pIdx = soa.provIndex[pid], pIdx >= 0 && pIdx < soa.provinceCount else { continue }
                    let ctrlIdx = Int(soa.provController[pIdx])
                    guard ctrlIdx >= 0 && ctrlIdx < soa.nationCount else { continue }
                    let ctrlNation = soa.nationIds[ctrlIdx]
                    guard fastWar(fl.nation, ctrlNation) else { continue }
                    let dx = fl.x - port.center.x, dy = fl.y - port.center.y
                    guard abs(dx) <= range && abs(dy) <= range && dx * dx + dy * dy <= r2 else { continue }
                    bombardedProvs.insert(pid)
                    if !r.upperCombat.isNull && !r.upperCombat.provinces[pid].isNull {
                        let curDef = r.upperCombat.provinces[pid].storedDefense.optionalNumber ?? 1.0
                        if curDef > 0.85 {
                            let erosion = min(0.14, 0.04 + 0.035 * fl.meta.heavyShare * Double(min(6, fl.ships)))
                            r.upperCombat.provinces[pid].storedDefense = JS(max(0.85, curDef - erosion))
                        }
                    }
                    for a in r.world.armies.asArray where a.provinceId.optionalString == pid && a.nationId.optionalString == ctrlNation && a.status.asString != "destroyed" {
                        let mor = a.morale.optionalNumber ?? 70
                        a.morale = JS(max(18.0, mor - 2.4))
                    }
                }
            }
        }
        // v38.5.6：同步规范战略海区制海权与受损舰队返坞状态机
        SeaZoneControl.dailyBridgeTick(r, soa: soa)
    }
}
