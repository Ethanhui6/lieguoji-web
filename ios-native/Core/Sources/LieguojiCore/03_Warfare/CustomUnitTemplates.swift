import Foundation

/// v38.6.1（第四战役 M1）：自定义 6 槽兵种与军队模板编辑器（吸收并超越 FMS 热门 Army Editor MOD）。
/// - 支持按国家（`"nation:<id>"`）或文化（`"culture:<id>"`）自定义最多 6 个兵种槽位（名称、兵种职责、战力、移速、征募权重、地形/破城加成、兵牌色标）；
/// - 全部持久化存储于 `r.regimes.customUnits`（随 `LGC4` 与 JSON 存档自动保存，支持单文件导入导出与确定性重放）；
/// - 严格隔离在 App 模式（`UnitKinds.enabled`），零影响网页对照 Golden Tests。
public enum CustomUnitTemplates {

    public static let maxSlotsPerScope: Int = 6

    public struct SlotTemplate: Codable, Sendable, Equatable, Identifiable {
        public let id: String
        public var slot: Int               // 0...5
        public var name: String
        public var role: String            // UnitKinds.Role rawValue
        public var power: Double           // 0.50...3.00
        public var speed: Double           // 0.50...2.20
        public var weight: Int             // 0...100 征募抽选权重
        public var colorHex: String        // 兵牌/徽记主色
        public var plainBonus: Double      // -0.35...+0.50
        public var mountainBonus: Double   // -0.35...+0.50
        public var forestBonus: Double     // -0.35...+0.50
        public var siegeBonus: Double      // -0.30...+0.60
        public var note: String

        public init(
            id: String,
            slot: Int,
            name: String,
            role: UnitKinds.Role = .infantry,
            power: Double = 1.15,
            speed: Double = 1.0,
            weight: Int = 20,
            colorHex: String = "#A6342A",
            plainBonus: Double = 0,
            mountainBonus: Double = 0,
            forestBonus: Double = 0,
            siegeBonus: Double = 0,
            note: String = ""
        ) {
            self.id = id
            self.slot = max(0, min(CustomUnitTemplates.maxSlotsPerScope - 1, slot))
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            self.name = trimmed.isEmpty ? "自定军团" : String(trimmed.prefix(18))
            self.role = role.rawValue
            self.power = max(0.50, min(3.00, power.isFinite ? power : 1.0))
            self.speed = max(0.50, min(2.20, speed.isFinite ? speed : 1.0))
            self.weight = max(0, min(100, weight))
            self.colorHex = CustomUnitTemplates.sanitizeHex(colorHex)
            self.plainBonus = max(-0.35, min(0.50, plainBonus.isFinite ? plainBonus : 0))
            self.mountainBonus = max(-0.35, min(0.50, mountainBonus.isFinite ? mountainBonus : 0))
            self.forestBonus = max(-0.35, min(0.50, forestBonus.isFinite ? forestBonus : 0))
            self.siegeBonus = max(-0.30, min(0.60, siegeBonus.isFinite ? siegeBonus : 0))
            self.note = String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
        }

        public var resolvedRole: UnitKinds.Role {
            UnitKinds.Role(rawValue: role) ?? .infantry
        }

        public var unitKey: String {
            "custom:\(id)"
        }

        public func terrainMultiplier(for terrain: String?) -> Double {
            guard let t = terrain?.lowercased() else { return 1.0 }
            if t.contains("mountain") || t.contains("hill") || t.contains("alpine") {
                return max(0.55, 1.0 + mountainBonus)
            }
            if t.contains("forest") || t.contains("jungle") || t.contains("taiga") || t.contains("wood") {
                return max(0.55, 1.0 + forestBonus)
            }
            if t.contains("plain") || t.contains("grass") || t.contains("savanna") || t.contains("steppe") {
                return max(0.55, 1.0 + plainBonus)
            }
            return 1.0
        }

        public func siegeMultiplier(defenseLevel: Double) -> Double {
            guard defenseLevel >= 2.0 else { return 1.0 }
            let scale = min(1.0, (defenseLevel - 1.5) / 5.5)
            return max(0.65, 1.0 + siegeBonus * scale)
        }
    }

    public struct PresetPack: Sendable, Equatable, Identifiable {
        public let id: String
        public let title: String
        public let subtitle: String
        public let slots: [SlotTemplate]
    }

    /// 内置 4 套 FMS 社区热门自定义兵种体系预设，支持一键套用并继续微调。
    public static let builtInPresets: [PresetPack] = [
        PresetPack(
            id: "roman_legion",
            title: "罗马军团编制",
            subtitle: "重盾方阵 · 辅军弓骑 · 攻城弩炮",
            slots: [
                SlotTemplate(id: "rm_hastati", slot: 0, name: "青年重步", role: .shield, power: 1.25, speed: 0.96, weight: 32, colorHex: "#9E2A2B", plainBonus: 0.12, siegeBonus: 0.10, note: "标枪齐射后结龟甲阵推进"),
                SlotTemplate(id: "rm_triarii", slot: 1, name: "老兵三线阵", role: .spear, power: 1.42, speed: 0.90, weight: 18, colorHex: "#7A1E1E", mountainBonus: 0.15, note: "百战老兵，长矛拒马克制重骑"),
                SlotTemplate(id: "rm_equites", slot: 2, name: "罗马骑士团", role: .cavalry, power: 1.28, speed: 1.28, weight: 16, colorHex: "#C9922E", plainBonus: 0.22, note: "翼侧包抄与追击溃兵"),
                SlotTemplate(id: "rm_aux_arch", slot: 3, name: "叙利亚辅弓", role: .archer, power: 1.10, speed: 1.00, weight: 14, colorHex: "#4E6E58", forestBonus: 0.18, note: "远程火力掩护军团侧翼"),
                SlotTemplate(id: "rm_ballista", slot: 4, name: "蝎弩攻城队", role: .crossbow, power: 1.38, speed: 0.82, weight: 10, colorHex: "#5C5852", siegeBonus: 0.35, note: "专精拆毁坚固城墙与营垒"),
                SlotTemplate(id: "rm_praetorian", slot: 5, name: "禁卫军团", role: .elite, power: 1.62, speed: 1.04, weight: 10, colorHex: "#6D2E6F", plainBonus: 0.10, mountainBonus: 0.10, note: "帝国御前近卫精锐")
            ]
        ),
        PresetPack(
            id: "eight_banners",
            title: "八旗铁骑编制",
            subtitle: "重甲巴牙喇 · 游骑骑射 · 红衣大炮",
            slots: [
                SlotTemplate(id: "bq_bayara", slot: 0, name: "巴牙喇护军", role: .heavy, power: 1.56, speed: 1.22, weight: 22, colorHex: "#D4A017", plainBonus: 0.28, note: "白甲精骑，正面冲垮重步方阵"),
                SlotTemplate(id: "bq_horse_arch", slot: 1, name: "骁骑骑射", role: .horseArcher, power: 1.30, speed: 1.44, weight: 30, colorHex: "#2F5D8A", plainBonus: 0.24, note: "高速迂回骑射袭扰敌军补给"),
                SlotTemplate(id: "bq_han_cannon", slot: 2, name: "乌真超哈炮营", role: .crossbow, power: 1.50, speed: 0.85, weight: 18, colorHex: "#8C3B2B", siegeBonus: 0.42, note: "汉军重炮旅，猛轰关宁坚城"),
                SlotTemplate(id: "bq_vanguard", slot: 3, name: "噶布什贤前锋", role: .cavalry, power: 1.36, speed: 1.38, weight: 14, colorHex: "#B54434", forestBonus: 0.12, note: "斥候侦察与抢占险隘"),
                SlotTemplate(id: "bq_green", slot: 4, name: "绿营火器步兵", role: .infantry, power: 1.08, speed: 0.96, weight: 16, colorHex: "#3D6B52", mountainBonus: 0.12, note: "驻防城池与山地清剿")
            ]
        ),
        PresetPack(
            id: "blitz_panzer",
            title: "钢铁闪电师团",
            subtitle: "虎式重装 · 装甲掷弹 · 自行重炮",
            slots: [
                SlotTemplate(id: "bz_tiger", slot: 0, name: "重装坦克营", role: .heavy, power: 2.35, speed: 1.28, weight: 22, colorHex: "#4B5563", plainBonus: 0.30, siegeBonus: 0.25, note: "厚甲重炮，主攻翼侧撕开防线"),
                SlotTemplate(id: "bz_pzgren", slot: 1, name: "装甲掷弹师", role: .infantry, power: 1.88, speed: 1.36, weight: 30, colorHex: "#5E6B52", plainBonus: 0.18, forestBonus: 0.08, note: "半履带步坦协同高速穿插"),
                SlotTemplate(id: "bz_spg", slot: 2, name: "自行突击炮旅", role: .crossbow, power: 2.05, speed: 1.12, weight: 18, colorHex: "#7C4D34", siegeBonus: 0.45, note: "直瞄摧毁碉堡与超级要塞"),
                SlotTemplate(id: "bz_fallsch", slot: 3, name: "空降猎兵师", role: .elite, power: 1.98, speed: 1.50, weight: 12, colorHex: "#3B5B7C", mountainBonus: 0.22, note: "配合制空权垂直突袭要隘"),
                SlotTemplate(id: "bz_gebirg", slot: 4, name: "山地猎兵师", role: .shield, power: 1.72, speed: 1.08, weight: 18, colorHex: "#355E4B", mountainBonus: 0.35, forestBonus: 0.18, note: "阿尔卑斯与高地攻坚守备")
            ]
        ),
        PresetPack(
            id: "sylvan_fantasy",
            title: "森灵奇幻军团",
            subtitle: "星辉长弓 · 树人巨卫 · 独角兽骑",
            slots: [
                SlotTemplate(id: "sf_archer", slot: 0, name: "星辉长弓手", role: .archer, power: 1.34, speed: 1.12, weight: 32, colorHex: "#2D6A4F", forestBonus: 0.38, note: "密林百步穿杨，伏击克制步骑"),
                SlotTemplate(id: "sf_treant", slot: 1, name: "古树守卫", role: .elephant, power: 1.70, speed: 0.76, weight: 14, colorHex: "#5C4033", forestBonus: 0.30, siegeBonus: 0.32, note: "撼地巨盾，攻城拔寨"),
                SlotTemplate(id: "sf_rider", slot: 2, name: "林风轻骑", role: .horseArcher, power: 1.32, speed: 1.52, weight: 24, colorHex: "#52B788", plainBonus: 0.16, forestBonus: 0.20, note: "疾驰如风的林原游骑"),
                SlotTemplate(id: "sf_blade", slot: 3, name: "银叶剑舞者", role: .elite, power: 1.52, speed: 1.24, weight: 18, colorHex: "#74C69D", mountainBonus: 0.14, note: "灵动近战精锐，破阵先驱"),
                SlotTemplate(id: "sf_warden", slot: 4, name: "藤甲枪卫", role: .spear, power: 1.22, speed: 1.02, weight: 12, colorHex: "#40916C", forestBonus: 0.24, note: "拒止重骑突袭林地边界")
            ]
        )
    ]

    public static func nationScope(_ nationId: String) -> String { "nation:\(nationId)" }
    public static func cultureScope(_ cultureId: String) -> String { "culture:\(cultureId)" }

    private static func sanitizeHex(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.hasPrefix("#"), s.count == 7 else { return "#A6342A" }
        let hexChars = Set("0123456789abcdefABCDEF")
        guard s.dropFirst().allSatisfy({ hexChars.contains($0) }) else { return "#A6342A" }
        return s.uppercased()
    }

    private static func ensureStore(_ r: JS) -> JS? {
        guard !r.regimes.isNull else { return nil }
        if r.regimes.customUnits.isNull { r.regimes.customUnits = .object() }
        return r.regimes.customUnits
    }

    private static func encodeSlot(_ t: SlotTemplate) -> JS {
        let o = JS.object()
        o.id = JS(t.id)
        o.slot = JS(t.slot)
        o.name = JS(t.name)
        o.role = JS(t.role)
        o.power = JS(t.power)
        o.speed = JS(t.speed)
        o.weight = JS(t.weight)
        o.colorHex = JS(t.colorHex)
        o.plainBonus = JS(t.plainBonus)
        o.mountainBonus = JS(t.mountainBonus)
        o.forestBonus = JS(t.forestBonus)
        o.siegeBonus = JS(t.siegeBonus)
        o.note = JS(t.note)
        return o
    }

    private static func decodeSlot(_ js: JS) -> SlotTemplate? {
        guard let id = js.id.optionalString, !id.isEmpty,
              let name = js.name.optionalString, !name.isEmpty else { return nil }
        let role = UnitKinds.Role(rawValue: js.role.optionalString ?? "infantry") ?? .infantry
        return SlotTemplate(
            id: id,
            slot: js.slot.safeOptionalInt ?? 0,
            name: name,
            role: role,
            power: js.power.optionalNumber ?? 1.0,
            speed: js.speed.optionalNumber ?? 1.0,
            weight: js.weight.safeOptionalInt ?? 20,
            colorHex: js.colorHex.optionalString ?? "#A6342A",
            plainBonus: js.plainBonus.optionalNumber ?? 0,
            mountainBonus: js.mountainBonus.optionalNumber ?? 0,
            forestBonus: js.forestBonus.optionalNumber ?? 0,
            siegeBonus: js.siegeBonus.optionalNumber ?? 0,
            note: js.note.optionalString ?? ""
        )
    }

    /// 写入或更新某作用域（国家/文化）的单个兵种槽位（0...5）。
    @discardableResult
    public static func upsert(_ r: JS, scope: String, template: SlotTemplate) -> Bool {
        guard !scope.isEmpty, let store = ensureStore(r) else { return false }
        var list = templates(r, scope: scope)
        let clamped = SlotTemplate(
            id: template.id,
            slot: template.slot,
            name: template.name,
            role: template.resolvedRole,
            power: template.power,
            speed: template.speed,
            weight: template.weight,
            colorHex: template.colorHex,
            plainBonus: template.plainBonus,
            mountainBonus: template.mountainBonus,
            forestBonus: template.forestBonus,
            siegeBonus: template.siegeBonus,
            note: template.note
        )
        list.removeAll { $0.slot == clamped.slot || $0.id == clamped.id }
        list.append(clamped)
        list.sort { $0.slot != $1.slot ? $0.slot < $1.slot : $0.id < $1.id }
        if list.count > maxSlotsPerScope { list = Array(list.prefix(maxSlotsPerScope)) }
        store[scope] = .array(list.map(encodeSlot))
        return true
    }

    /// 删除指定槽位或兵种 ID。
    public static func remove(_ r: JS, scope: String, slotOrId: String) {
        guard !r.regimes.isNull, !r.regimes.customUnits.isNull else { return }
        let list = templates(r, scope: scope).filter { $0.id != slotOrId && String($0.slot) != slotOrId }
        if list.isEmpty {
            r.regimes.customUnits.delete(scope)
        } else {
            r.regimes.customUnits[scope] = .array(list.map(encodeSlot))
        }
    }

    /// 一键套用内置预设包到指定国家或文化。
    @discardableResult
    public static func applyPreset(_ r: JS, scope: String, presetId: String) -> Bool {
        guard let preset = builtInPresets.first(where: { $0.id == presetId }),
              let store = ensureStore(r) else { return false }
        let scopedSlots = preset.slots.prefix(maxSlotsPerScope).map { s -> SlotTemplate in
            let safeScope = scope.replacingOccurrences(of: ":", with: "_")
            return SlotTemplate(
                id: "\(safeScope)_\(s.id)",
                slot: s.slot,
                name: s.name,
                role: s.resolvedRole,
                power: s.power,
                speed: s.speed,
                weight: s.weight,
                colorHex: s.colorHex,
                plainBonus: s.plainBonus,
                mountainBonus: s.mountainBonus,
                forestBonus: s.forestBonus,
                siegeBonus: s.siegeBonus,
                note: s.note
            )
        }
        store[scope] = .array(scopedSlots.map(encodeSlot))
        return true
    }

    public static func templates(_ r: JS, scope: String) -> [SlotTemplate] {
        guard !r.regimes.isNull, !r.regimes.customUnits.isNull else { return [] }
        let arr = r.regimes.customUnits[scope]
        guard arr.isArray else { return [] }
        return arr.asArray.compactMap(decodeSlot).sorted { $0.slot != $1.slot ? $0.slot < $1.slot : $0.id < $1.id }
    }

    /// 返回某国生效的自定义兵种列表（国家专属优先，否则回退文化专属）。
    public static func effectiveTemplates(_ r: JS, nationId: String) -> [SlotTemplate] {
        let own = templates(r, scope: nationScope(nationId))
        if !own.isEmpty { return own }
        let culture = r.civilization.isNull ? "" : (r.civilization.nations[nationId].cultureId.optionalString ?? "")
        if !culture.isEmpty {
            return templates(r, scope: cultureScope(culture))
        }
        return []
    }

    /// 根据 `unitKey`（支持 `"custom:<id>"` 或裸 `<id>`）按确定性键序查找自定义模板。
    public static func template(_ r: JS, unitKey: String) -> SlotTemplate? {
        guard !r.regimes.isNull, !r.regimes.customUnits.isNull, r.regimes.customUnits.objectCount > 0 else { return nil }
        let needle = unitKey.hasPrefix("custom:") ? String(unitKey.dropFirst(7)) : unitKey
        guard !needle.isEmpty else { return nil }
        for scope in r.regimes.customUnits.objectKeys.sorted() {
            let arr = r.regimes.customUnits[scope]
            guard arr.isArray else { continue }
            for item in arr.asArray where item.id.optionalString == needle {
                return decodeSlot(item)
            }
        }
        return nil
    }

    /// 确定性按权重为新军团抽选自定义兵种（若该国/文化未配置自定义模板则返回 `nil`，回退时代默认兵种池）。
    public static func pickWeighted(_ r: JS, nationId: String, armyId: String) -> SlotTemplate? {
        let list = effectiveTemplates(r, nationId: nationId).filter { $0.weight > 0 }
        guard !list.isEmpty else { return nil }
        let total = list.reduce(0) { $0 + $1.weight }
        guard total > 0 else { return list.first }
        var h: UInt32 = 2166136261
        for u in armyId.utf8 { h = (h ^ UInt32(u)) &* 16777619 }
        var x = Int(h % UInt32(total))
        for item in list {
            if x < item.weight { return item }
            x -= item.weight
        }
        return list.first
    }

    /// 将现役军团换装为指定自定义兵种模板。
    @discardableResult
    public static func assignToArmy(_ r: JS, armyId: String, templateId: String) -> Bool {
        guard template(r, unitKey: templateId) != nil else { return false }
        if r.units.isNull { r.units = .object() }
        let key = templateId.hasPrefix("custom:") ? templateId : "custom:\(templateId)"
        r.units[armyId] = JS(key)
        return true
    }

    /// 将自定义兵种映射为 `UnitKinds.Kind` 供统一战斗/相克/移速结算使用。
    public static func asUnitKind(_ t: SlotTemplate) -> UnitKinds.Kind {
        let role = t.resolvedRole
        let base: String
        switch role {
        case .cavalry, .heavy, .horseArcher: base = "Cavalry"
        case .archer, .crossbow:             base = "Archer"
        case .shield:                        base = "Shield"
        case .elite:                         base = "Elite"
        default:                             base = "Infantry"
        }
        return UnitKinds.Kind(key: t.unitKey, name: t.name, role: role, base: base, power: t.power, speed: t.speed, note: t.note)
    }

    /// 导出当前世界全部自定义兵种表为便携 JSON。
    public static func exportJSON(_ r: JS) throws -> Data {
        var map = [String: [SlotTemplate]]()
        if !r.regimes.isNull && !r.regimes.customUnits.isNull {
            for scope in r.regimes.customUnits.objectKeys.sorted() {
                let list = templates(r, scope: scope)
                if !list.isEmpty { map[scope] = list }
            }
        }
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .prettyPrinted]
        return try enc.encode(map)
    }

    /// 导入自定义兵种表 JSON（自动夹紧数值边界与 6 槽上限）。
    @discardableResult
    public static func importJSON(_ r: JS, data: Data) throws -> Int {
        let decoded = try JSONDecoder().decode([String: [SlotTemplate]].self, from: data)
        var count = 0
        for scope in decoded.keys.sorted() {
            for t in (decoded[scope] ?? []).prefix(maxSlotsPerScope) {
                if upsert(r, scope: scope, template: t) { count += 1 }
            }
        }
        return count
    }
}
