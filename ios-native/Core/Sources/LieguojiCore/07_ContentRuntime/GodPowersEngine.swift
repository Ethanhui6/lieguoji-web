import Foundation

/// v38.6.2（第四战役 M3 / M6）：集中式「御笔天命工具箱（God Powers）」与海平面/生态整活核心引擎。
/// - 提供一键宣战、强制和谈、牵线结盟、划疆割地、整国吞并、扶立傀儡、赐兵赐金赐粮、天灾大冰期/陨石坑与海平面升降地形变换；
/// - 全部操作 100% 确定性、自动失效 `WorldSoA` / `AuthoritativeWorldKernel` / `MaritimeTerritory` / `TradeRoutes` 缓存，并写入《列国纪》编年史；
/// - 仅由玩家主动干预触发，绝不干扰常规 AI 与网页 Golden Tests。
public enum GodPowersEngine {

    public enum DisasterKind: String, Codable, CaseIterable, Sendable, Identifiable {
        case drought = "drought"   // 大旱
        case snow    = "snow"      // 暴雪
        case plague  = "plague"    // 瘟疫
        case flood   = "flood"     // 洪涝
        case meteor  = "meteor"    // 陨石天降
        case iceAge  = "ice_age"   // 末日冰期

        public var id: String { rawValue }
        public var label: String {
            switch self {
            case .drought: return "大旱"
            case .snow:    return "暴雪"
            case .plague:  return "瘟疫"
            case .flood:   return "洪涝"
            case .meteor:  return "陨石坑"
            case .iceAge:  return "末日冰期"
            }
        }
    }

    public struct ActionResult: Sendable, Equatable {
        public let ok: Bool
        public let message: String
        public let affectedProvinces: Int
    }

    public struct SeaLevelShiftReport: Sendable, Equatable {
        public let heights: [UInt8]
        public let delta: Int
        public let previousLandCells: Int
        public let nextLandCells: Int
        public let submergedCells: Int
        public let emergedCells: Int
    }

    private static func nationName(_ r: JS, _ id: String) -> String {
        r.world.nations.asArray.first(where: { $0.fieldString("id") == id })?.name.optionalString ?? id
    }

    private static func invalidateCaches() {
        WorldSoA.clearSharedCache()
        AuthoritativeWorldKernel.clearSharedCache()
        MaritimeTerritory.clearCache()
        TradeRoutes.clearCache()
        Rebellion.clearCache()
        Daily.clearFrameCaches()
    }

    private static func recordChronicle(_ r: JS, text: String, reason: String, nations: [String], province: String? = nil) {
        if !r.world.isNull && !r.world.events.isNull && r.world.events.isArray {
            _ = People.announce(r, kind: "edict", text: text, reason: reason, nations: nations, province: province)
        }
    }

    private static func upsertRelation(_ r: JS, _ a: String, _ b: String, status: String) {
        guard !r.world.statecraft.isNull else { return }
        if r.world.statecraft.relations.isNull { r.world.statecraft.relations = .array() }
        let arr = r.world.statecraft.relations.asArray
        for rel in arr {
            let ra = rel.fieldString("a"), rb = rel.fieldString("b")
            if (ra == a && rb == b) || (ra == b && rb == a) {
                rel.status = JS(status)
                rel.sinceDay = JS(r.world.day.asInt)
                HistoricalBorder661.invalidate(r, a: a, b: b)
                return
            }
        }
        let rec = JS.object()
        rec.a = JS(a); rec.b = JS(b); rec.status = JS(status); rec.sinceDay = JS(r.world.day.asInt)
        r.world.statecraft.relations.push(rec)
    }

    /// 一键宣战：立即令两国进入交战状态并清除同盟/停战约束。
    @discardableResult
    public static func forceDeclareWar(_ r: JS, attacker: String, defender: String) -> ActionResult {
        guard !attacker.isEmpty, !defender.isEmpty, attacker != defender else {
            return ActionResult(ok: false, message: "请选择两个不同的国家。", affectedProvinces: 0)
        }
        upsertRelation(r, attacker, defender, status: "war")
        if !r.alliances.isNull && !r.alliances.records.isNull {
            for rec in r.alliances.records.asArray where rec.endedTick.isNull {
                let members = rec.members.asArray.map(\.asString)
                if members.contains(attacker) && members.contains(defender) {
                    rec.endedTick = JS(r.clock.tick.asNumber)
                }
            }
            Vassals.bump(r.alliances)
        }
        let msg = "天命诏令：\(nationName(r, attacker)) 与 \(nationName(r, defender)) 正式爆发全面战争。"
        recordChronicle(r, text: msg, reason: "御笔天命", nations: [attacker, defender])
        invalidateCaches()
        return ActionResult(ok: true, message: msg, affectedProvinces: 0)
    }

    /// 强制和谈：立即停止两国战事（可选维持现状割让占领地或恢复战前边界）。
    @discardableResult
    public static func forcePeace(_ r: JS, nationA: String, nationB: String, keepOccupied: Bool = true) -> ActionResult {
        guard !nationA.isEmpty, !nationB.isEmpty, nationA != nationB else {
            return ActionResult(ok: false, message: "请选择两个不同的国家。", affectedProvinces: 0)
        }
        upsertRelation(r, nationA, nationB, status: "peace")
        var changed = 0
        for p in r.world.provinces.asArray {
            let ctrl = p.fieldString("controller")
            let legal = p.legalOwner.optionalString ?? ctrl
            let pairMatch = (ctrl == nationA && legal == nationB) || (ctrl == nationB && legal == nationA)
            guard pairMatch else { continue }
            if keepOccupied {
                p.legalOwner = JS(ctrl)
            } else {
                p.controller = JS(legal)
            }
            changed += 1
        }
        if !r.wars.isNull && !r.wars.campaigns.isNull {
            let s = r.wars
            for c in s.campaigns.asArray where c.endedTick.isNull {
                if Wars.coversPair(c, s, nationA, nationB) {
                    c.endedTick = JS(r.clock.tick.asNumber)
                    c.endReason = JS("god_peace")
                }
            }
            Wars.revise(s)
        }
        let modeLabel = keepOccupied ? "按实控线停火割地" : "恢复战前旧疆"
        let msg = "天命休兵：\(nationName(r, nationA)) 与 \(nationName(r, nationB)) 缔结和约（\(modeLabel)）。"
        recordChronicle(r, text: msg, reason: "御笔天命", nations: [nationA, nationB])
        invalidateCaches()
        return ActionResult(ok: true, message: msg, affectedProvinces: changed)
    }

    /// 牵线结盟：先止战再缔结双方同盟条约。
    @discardableResult
    public static func forceAlliance(_ r: JS, nationA: String, nationB: String) -> ActionResult {
        guard !nationA.isEmpty, !nationB.isEmpty, nationA != nationB else {
            return ActionResult(ok: false, message: "请选择两个不同的国家。", affectedProvinces: 0)
        }
        upsertRelation(r, nationA, nationB, status: "peace")
        if r.alliances.isNull {
            let a = JS.object(); a.version = JS(1); a.revision = JS(0); a.records = .array()
            r.alliances = a
        }
        let existing = r.alliances.records.asArray.first { rec in
            guard rec.endedTick.isNull else { return false }
            let ms = rec.members.asArray.map(\.asString)
            return ms.contains(nationA) || ms.contains(nationB)
        }
        if let existing {
            var ms = existing.members.asArray.map(\.asString)
            if !ms.contains(nationA) { ms.append(nationA) }
            if !ms.contains(nationB) { ms.append(nationB) }
            existing.members = .array(ms.sorted().map(JS.init))
        } else {
            let rec = JS.object()
            rec.id = JS("ally_god_\(r.world.day.asInt)_\(nationA)_\(nationB)")
            rec.members = .array([nationA, nationB].sorted().map(JS.init))
            rec.startedTick = JS(r.clock.tick.asNumber)
            rec.endedTick = .null
            r.alliances.records.push(rec)
        }
        Vassals.bump(r.alliances)
        let msg = "天命会盟：\(nationName(r, nationA)) 与 \(nationName(r, nationB)) 结为攻守同盟。"
        recordChronicle(r, text: msg, reason: "御笔天命", nations: [nationA, nationB])
        invalidateCaches()
        return ActionResult(ok: true, message: msg, affectedProvinces: 0)
    }

    /// 划疆割地：将指定州郡（可批量）直接划归目标国家，同步实控权、法理归属与港口归属。
    @discardableResult
    public static func transferProvinces(_ r: JS, provinceIds: [String], to nationId: String, transferLegal: Bool = true) -> ActionResult {
        guard !nationId.isEmpty, !provinceIds.isEmpty else {
            return ActionResult(ok: false, message: "未指定州郡或目标国家。", affectedProvinces: 0)
        }
        let targetSet = Set(provinceIds)
        var moved = 0
        var formerOwners = Set<String>()
        for p in r.world.provinces.asArray {
            let pid = p.fieldString("id")
            guard targetSet.contains(pid) else { continue }
            let prev = p.fieldString("controller")
            if !prev.isEmpty && prev != nationId { formerOwners.insert(prev) }
            p.controller = JS(nationId)
            if transferLegal { p.legalOwner = JS(nationId) }
            if !r.portControl.isNull && !r.portControl.ports.isNull && !r.portControl.ports[pid].isNull {
                r.portControl.ports[pid].landOwnerId = JS(nationId)
                r.portControl.ports[pid].occupierId = JS(nationId)
            }
            moved += 1
        }
        guard moved > 0 else {
            return ActionResult(ok: false, message: "未找到匹配的州郡。", affectedProvinces: 0)
        }
        if !r.portControl.isNull { Vassals.bump(r.portControl) }
        let msg = "天命划疆：\(moved) 座州郡划归 \(nationName(r, nationId)) 版图。"
        recordChronicle(r, text: msg, reason: "御笔天命", nations: [nationId] + formerOwners.sorted(), province: provinceIds.first)
        invalidateCaches()
        return ActionResult(ok: true, message: msg, affectedProvinces: moved)
    }

    /// 整国吞并：将 `victim` 全部实控与法理州郡并入 `annexer`，解散其残余常备军。
    @discardableResult
    public static func annexNation(_ r: JS, annexer: String, victim: String) -> ActionResult {
        guard !annexer.isEmpty, !victim.isEmpty, annexer != victim else {
            return ActionResult(ok: false, message: "请选择两个不同的国家。", affectedProvinces: 0)
        }
        let pids = r.world.provinces.asArray.compactMap { p -> String? in
            let ctrl = p.fieldString("controller")
            let legal = p.legalOwner.optionalString ?? ""
            return (ctrl == victim || legal == victim) ? p.fieldString("id") : nil
        }
        let res = transferProvinces(r, provinceIds: pids, to: annexer, transferLegal: true)
        for a in r.world.armies.asArray where a.fieldString("nationId") == victim && a.fieldNumber("troops") > 0 {
            a.troops = JS(0)
            a.status = JS("destroyed")
        }
        upsertRelation(r, annexer, victim, status: "peace")
        let msg = "天命归统：\(nationName(r, annexer)) 全面兼并 \(nationName(r, victim))（\(res.affectedProvinces) 州）。"
        recordChronicle(r, text: msg, reason: "御笔天命", nations: [annexer, victim])
        invalidateCaches()
        return ActionResult(ok: res.affectedProvinces > 0, message: msg, affectedProvinces: res.affectedProvinces)
    }

    /// 扶立傀儡/附庸：止战并将 `vassal` 确立为 `overlord` 的朝贡附庸。
    @discardableResult
    public static func installPuppet(_ r: JS, overlord: String, vassal: String, tributeRate: Double = 0.18) -> ActionResult {
        guard !overlord.isEmpty, !vassal.isEmpty, overlord != vassal else {
            return ActionResult(ok: false, message: "请选择宗主国与附庸国。", affectedProvinces: 0)
        }
        upsertRelation(r, overlord, vassal, status: "peace")
        if r.vassals.isNull {
            let v = JS.object(); v.version = JS(1); v.revision = JS(0); v.enabled = JS(true); v.records = .array()
            r.vassals = v
        }
        for rec in r.vassals.records.asArray where rec.vassalId.optionalString == vassal && rec.endedTick.isNull {
            rec.endedTick = JS(r.clock.tick.asNumber)
        }
        let rec = JS.object()
        rec.overlordId = JS(overlord)
        rec.vassalId = JS(vassal)
        rec.tributeRate = JS(max(0.05, min(0.35, tributeRate)))
        rec.time = JS(r.life.gameTime.optionalNumber ?? 0)
        rec.endedTick = .null
        r.vassals.records.push(rec)
        Vassals.bump(r.vassals)
        let msg = "天命册封：\(nationName(r, vassal)) 臣服于 \(nationName(r, overlord)) 为附庸。"
        recordChronicle(r, text: msg, reason: "御笔天命", nations: [overlord, vassal])
        invalidateCaches()
        return ActionResult(ok: true, message: msg, affectedProvinces: 0)
    }

    /// 赐金 / 赐粮 / 赐国运。
    @discardableResult
    public static func grantResources(_ r: JS, nationId: String, gold: Double = 0, grainPerProvince: Double = 0, destinyDelta: Double = 0) -> ActionResult {
        guard !nationId.isEmpty else { return ActionResult(ok: false, message: "未指定国家。", affectedProvinces: 0) }
        if gold != 0 && !r.finance.isNull && !r.finance.nations[nationId].isNull {
            let cur = r.finance.nations[nationId].gold.optionalNumber ?? 0
            r.finance.nations[nationId].gold = JS(max(0, cur + gold))
        }
        if destinyDelta != 0 {
            if !r.destiny.isNull && !r.destiny.nations[nationId].isNull {
                let cur = r.destiny.nations[nationId].destiny.optionalNumber ?? 50
                r.destiny.nations[nationId].destiny = JS(max(0, min(100, cur + destinyDelta)))
            }
            if !r.upperCombat.isNull && !r.upperCombat.nations[nationId].isNull {
                let cur = r.upperCombat.nations[nationId].destiny.optionalNumber ?? 50
                r.upperCombat.nations[nationId].destiny = JS(max(0, min(100, cur + destinyDelta)))
            }
        }
        var touched = 0
        if grainPerProvince != 0 && !r.world.statecraft.isNull && !r.world.statecraft.provinces.isNull {
            let owned = Set(r.world.provinces.asArray.filter { $0.fieldString("controller") == nationId }.map { $0.fieldString("id") })
            for sp in r.world.statecraft.provinces.asArray where owned.contains(sp.fieldString("provinceId")) {
                sp.grain = JS(max(0, sp.fieldNumber("grain") + grainPerProvince))
                touched += 1
            }
        }
        let msg = "天命恩赐：已向 \(nationName(r, nationId)) 调拨军资。"
        recordChronicle(r, text: msg, reason: "御笔天命", nations: [nationId])
        return ActionResult(ok: true, message: msg, affectedProvinces: touched)
    }

    /// 赐兵扩军：向该国指定州（或首都/主力）补充精锐兵力并拉满士气补给。
    @discardableResult
    public static func grantTroops(_ r: JS, nationId: String, amount: Int, targetProvinceId: String? = nil) -> ActionResult {
        guard !nationId.isEmpty, amount > 0 else {
            return ActionResult(ok: false, message: "兵力数量须大于 0。", affectedProvinces: 0)
        }
        let clamped = min(500_000, amount)
        let matching = r.world.armies.asArray.filter {
            $0.fieldString("nationId") == nationId && $0.fieldNumber("troops") > 0 && $0.fieldString("status") != "destroyed"
        }
        if let chosen = matching.first(where: { targetProvinceId != nil && $0.fieldString("provinceId") == targetProvinceId }) ?? matching.first {
            chosen.troops = JS(chosen.fieldNumber("troops") + Double(clamped))
            chosen.morale = JS(min(100.0, max(chosen.fieldNumber("morale"), 92.0)))
            chosen.supplies = JS(min(100.0, max(chosen.fieldNumber("supplies"), 95.0)))
            let msg = "天命募兵：\(nationName(r, nationId)) 获赐援军 \(clamped) 人。"
            recordChronicle(r, text: msg, reason: "御笔天命", nations: [nationId], province: chosen.fieldString("provinceId"))
            return ActionResult(ok: true, message: msg, affectedProvinces: 1)
        }
        let capPid = targetProvinceId
            ?? r.world.cities.asArray.first(where: { $0.fieldString("nationId") == nationId && $0.isCapital.isTruthy })?.fieldString("provinceId")
            ?? r.world.provinces.asArray.first(where: { $0.fieldString("controller") == nationId })?.fieldString("id")
        guard let pid = capPid else {
            return ActionResult(ok: false, message: "该国已无实控州郡，无法驻兵。", affectedProvinces: 0)
        }
        let aid = "god_army_\(r.world.day.asInt)_\(r.world.armies.length + 1)"
        let a = JS.object()
        a.id = JS(aid); a.name = JS("\(nationName(r, nationId))天命近卫军"); a.nationId = JS(nationId)
        a.provinceId = JS(pid); a.troops = JS(clamped); a.morale = JS(95.0); a.supplies = JS(100.0); a.status = JS("idle")
        r.world.armies.push(a)
        let msg = "天命建军：\(nationName(r, nationId)) 组建 \(clamped) 人近卫兵团。"
        recordChronicle(r, text: msg, reason: "御笔天命", nations: [nationId], province: pid)
        return ActionResult(ok: true, message: msg, affectedProvinces: 1)
    }

    /// 降下天灾整活（大旱 / 暴雪 / 瘟疫 / 洪涝 / 陨石坑 / 末日冰期）。
    @discardableResult
    public static func triggerDisaster(_ r: JS, kind: DisasterKind, centerProvinceId: String?, radius: Int = 1, months: Int = 6) -> ActionResult {
        guard !r.regimes.isNull else { return ActionResult(ok: false, message: "规则引擎未就绪。", affectedProvinces: 0) }
        if r.regimes.disasters.isNull { r.regimes.disasters = .array() }
        let allProvs = r.world.provinces.asArray
        var targets = [String]()

        if kind == .iceAge {
            // 末日冰期：覆盖全图高纬度（北部前 45% 州郡）降下极寒暴雪
            let sortedY = allProvs.sorted { $0.center.y.asNumber < $1.center.y.asNumber }
            let take = max(1, Int((Double(sortedY.count) * 0.45).rounded()))
            targets = sortedY.prefix(take).map { $0.fieldString("id") }
        } else if let center = centerProvinceId, !center.isEmpty {
            var nbMap = [String: [String]]()
            for p in allProvs {
                nbMap[p.fieldString("id")] = p.neighbors.isArray ? p.neighbors.asArray.compactMap(\.optionalString) : []
            }
            var visited: Set<String> = [center]
            var frontier = [center]
            for _ in 0..<max(0, min(4, radius)) {
                var next = [String]()
                for cur in frontier {
                    for nb in nbMap[cur] ?? [] where visited.insert(nb).inserted {
                        next.append(nb)
                    }
                }
                frontier = next
            }
            targets = visited.sorted()
        } else if let first = allProvs.first {
            targets = [first.fieldString("id")]
        }
        guard !targets.isEmpty else { return ActionResult(ok: false, message: "无可作用州郡。", affectedProvinces: 0) }

        let zone = JS.object()
        let storedKind: String = (kind == .iceAge) ? "snow" : (kind == .meteor ? "drought" : kind.rawValue)
        zone.id = JS("god_dis_\(r.world.day.asInt)_\(kind.rawValue)")
        zone.kind = JS(storedKind)
        zone.label = JS(kind.label)
        zone.provinces = .array(targets.map(JS.init))
        zone.remainingMonths = JS(max(1, min(36, months)))
        r.regimes.disasters.push(zone)

        if kind == .meteor, !r.world.statecraft.isNull && !r.world.statecraft.provinces.isNull {
            let tSet = Set(targets)
            for sp in r.world.statecraft.provinces.asArray where tSet.contains(sp.fieldString("provinceId")) {
                sp.population = JS(max(1_000, (sp.fieldNumber("population") * 0.58).rounded()))
                sp.grain = JS(max(0, (sp.fieldNumber("grain") * 0.45).rounded()))
            }
        }
        let msg = "天降异象：「\(kind.label)」席卷 \(targets.count) 座州郡（预计持续 \(max(1, min(36, months))) 个月）。"
        recordChronicle(r, text: msg, reason: "天灾异象", nations: [], province: targets.first)
        return ActionResult(ok: true, message: msg, affectedProvinces: targets.count)
    }

    /// 海平面升降与陆桥整活（正值 `delta > 0` = 海平面上升淹没低地，负值 `delta < 0` = 海平面下降露出海峡陆桥）。
    /// 返回完整新高度数组与淹没/露出格子统计，供编辑器与实时生态重算安全复用（默认海陆分界阈值 `landThreshold = 20`）。
    public static func shiftSeaLevel(heights: [UInt8], seaLevelDelta: Int, landThreshold: UInt8 = 20) -> SeaLevelShiftReport {
        let clampedDelta = max(-40, min(40, seaLevelDelta))
        var out = [UInt8]()
        out.reserveCapacity(heights.count)
        var prevLand = 0, nextLand = 0, submerged = 0, emerged = 0
        for h in heights {
            let wasLand = h >= landThreshold
            if wasLand { prevLand += 1 }
            // 海平面上升 delta -> 相对陆地海拔下降 delta
            let nh = UInt8(max(2, min(98, Int(h) - clampedDelta)))
            let isLand = nh >= landThreshold
            if isLand { nextLand += 1 }
            if wasLand && !isLand { submerged += 1 }
            if !wasLand && isLand { emerged += 1 }
            out.append(nh)
        }
        return SeaLevelShiftReport(
            heights: out,
            delta: clampedDelta,
            previousLandCells: prevLand,
            nextLandCells: nextLand,
            submergedCells: submerged,
            emergedCells: emerged
        )
    }

    /// 陨石坑地形雕刻（用于编辑器/灾变整活）：在 `(centerX, centerY)` 半径 `radius` 内炸出环形陨石湖与外缘隆起山脊。
    public static func carveMeteorCrater(
        heights: [UInt8],
        xs: [Float],
        ys: [Float],
        centerX: Float,
        centerY: Float,
        radius: Float
    ) -> [UInt8] {
        guard radius > 1, heights.count == xs.count, heights.count == ys.count else { return heights }
        var out = heights
        let rimOuter = radius * 1.32
        for i in 0..<heights.count {
            let dx = Double(xs[i] - centerX)
            let dy = Double(ys[i] - centerY)
            let d = (dx * dx + dy * dy).squareRoot()
            if d < Double(radius * 0.78) {
                let falloff = 1.0 - d / Double(radius * 0.78)
                let drop = Int((26.0 * (0.45 + 0.55 * falloff)).rounded())
                out[i] = UInt8(max(4, Int(heights[i]) - drop))
            } else if d <= Double(rimOuter) {
                let t = (d - Double(radius * 0.78)) / Double(rimOuter - radius * 0.78)
                let ridge = sin(t * Double.pi)
                let lift = Int((18.0 * ridge).rounded())
                out[i] = UInt8(min(96, Int(heights[i]) + lift))
            }
        }
        return out
    }
}
