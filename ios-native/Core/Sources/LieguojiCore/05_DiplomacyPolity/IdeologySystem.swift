import Foundation

/// v38.6.1（第四战役 M4）：12 类意识形态外交阵营与内政修正系统（Ideology Plus）。
/// - 扩展 12 类鲜明意识形态，提供 100% 确定性的 `12 × 12` 对称外交亲疏矩阵（影响宣战意愿与同盟倾向）与差异化国策加成；
/// - 未显式设定的国家按政体（`polity`）与时代（`HistoricalEra`）自动平滑推导，玩家或剧本/MOD 可随时覆写并持久化至 `r.regimes.ideologies[nationId]`；
/// - 严格隔离在 App 模式，零影响网页对照 Golden Tests。
public enum IdeologySystem {

    public enum Ideology: String, Codable, CaseIterable, Sendable, Identifiable {
        case absolutism     = "absolutism"      // 君主专制
        case feudalism      = "feudalism"       // 封建领主
        case democracy      = "democracy"       // 宪政民主
        case mercantile     = "mercantile"      // 商业共和
        case warlordism     = "warlordism"      // 军阀割据
        case authoritarian  = "authoritarian"   // 威权民族
        case fascism        = "fascism"         // 极权扩张
        case socialism      = "socialism"       // 社会主义
        case theocracy      = "theocracy"       // 政教合一
        case steppeKhanate  = "steppe_khanate"  // 游牧汗国
        case federation     = "federation"      // 城邦联邦
        case neutralism     = "neutralism"      // 中立自治

        public var id: String { rawValue }

        public var label: String {
            switch self {
            case .absolutism:    return "君主专制"
            case .feudalism:     return "封建领主"
            case .democracy:     return "宪政民主"
            case .mercantile:    return "商业共和"
            case .warlordism:    return "军阀割据"
            case .authoritarian: return "威权民族"
            case .fascism:       return "极权扩张"
            case .socialism:     return "社会主义"
            case .theocracy:     return "政教合一"
            case .steppeKhanate: return "游牧汗国"
            case .federation:    return "城邦联邦"
            case .neutralism:    return "中立自治"
            }
        }

        public var colorHex: String {
            switch self {
            case .absolutism:    return "#7A4B94"
            case .feudalism:     return "#8C6D46"
            case .democracy:     return "#2B6CB0"
            case .mercantile:    return "#2F855A"
            case .warlordism:    return "#7F5539"
            case .authoritarian: return "#4A5568"
            case .fascism:       return "#8B1E1E"
            case .socialism:     return "#C82829"
            case .theocracy:     return "#B7791F"
            case .steppeKhanate: return "#9C6644"
            case .federation:    return "#3182CE"
            case .neutralism:    return "#64748B"
            }
        }

        public var summary: String {
            switch self {
            case .absolutism:    return "集权号令统一，征税稳定、内耗较低"
            case .feudalism:     return "封君封臣分治，本土防御与骑兵动员强"
            case .democracy:     return "工商与科研发达，战时耐力高但和平宣战克制"
            case .mercantile:    return "海贸关税丰厚，海军与商队收益突出"
            case .warlordism:    return "拥兵自重机动快，兵员征召高但财政偏紧"
            case .authoritarian: return "动员高效、工业集中，强调秩序与主权"
            case .fascism:       return "极端军国扩张，进攻与动员极强但树敌众多"
            case .socialism:     return "计划工业与人民动员突出，敌后韧性极强"
            case .theocracy:     return "信仰凝聚士气，本土抵抗顽强"
            case .steppeKhanate: return "铁骑掠阵机动迅猛，善野战而弱城建"
            case .federation:    return "盟邦互保科研佳，防守反击与外交亲和"
            case .neutralism:    return "固守疆土远离纷争，城防与商贸收益稳健"
            }
        }

        public var modifiers: Modifiers {
            switch self {
            case .absolutism:    return Modifiers(attackPct: 2, defensePct: 3, taxMult: 1.08, manpowerMult: 1.04, icMult: 1.00, warTemper: 1.05)
            case .feudalism:     return Modifiers(attackPct: 0, defensePct: 6, taxMult: 0.96, manpowerMult: 1.08, icMult: 0.95, warTemper: 1.02)
            case .democracy:     return Modifiers(attackPct: 0, defensePct: 5, taxMult: 1.12, manpowerMult: 0.95, icMult: 1.12, warTemper: 0.72)
            case .mercantile:    return Modifiers(attackPct: -2, defensePct: 0, taxMult: 1.20, manpowerMult: 0.90, icMult: 1.08, warTemper: 0.78)
            case .warlordism:    return Modifiers(attackPct: 5, defensePct: -2, taxMult: 0.90, manpowerMult: 1.16, icMult: 0.92, warTemper: 1.24)
            case .authoritarian: return Modifiers(attackPct: 4, defensePct: 4, taxMult: 1.02, manpowerMult: 1.08, icMult: 1.05, warTemper: 1.10)
            case .fascism:       return Modifiers(attackPct: 12, defensePct: 0, taxMult: 0.95, manpowerMult: 1.22, icMult: 1.10, warTemper: 1.48)
            case .socialism:     return Modifiers(attackPct: 4, defensePct: 9, taxMult: 0.96, manpowerMult: 1.18, icMult: 1.16, warTemper: 1.06)
            case .theocracy:     return Modifiers(attackPct: 3, defensePct: 8, taxMult: 1.00, manpowerMult: 1.06, icMult: 0.92, warTemper: 1.08)
            case .steppeKhanate: return Modifiers(attackPct: 10, defensePct: -4, taxMult: 0.86, manpowerMult: 1.20, icMult: 0.82, warTemper: 1.38)
            case .federation:    return Modifiers(attackPct: -1, defensePct: 7, taxMult: 1.10, manpowerMult: 0.98, icMult: 1.08, warTemper: 0.76)
            case .neutralism:    return Modifiers(attackPct: -4, defensePct: 12, taxMult: 1.14, manpowerMult: 0.92, icMult: 1.04, warTemper: 0.55)
            }
        }
    }

    public struct Modifiers: Sendable, Equatable {
        public let attackPct: Double
        public let defensePct: Double
        public let taxMult: Double
        public let manpowerMult: Double
        public let icMult: Double
        public let warTemper: Double
    }

    /// 对称外交意识形态亲疏分值（`[-35, +30]`）：同阵营正加成，死敌阵营强摩擦。
    public static func affinity(between a: Ideology, and b: Ideology) -> Double {
        if a == b {
            switch a {
            case .warlordism, .steppeKhanate: return -6.0   // 军阀/汗国同类亦常争霸
            case .fascism:                    return 12.0   // 轴心合作但暗藏猜忌
            case .democracy, .socialism, .federation: return 28.0
            default:                          return 18.0
            }
        }
        let pair: (Ideology, Ideology) = a.rawValue < b.rawValue ? (a, b) : (b, a)
        switch pair {
        // 亲和阵营
        case (.democracy, .federation), (.democracy, .mercantile):       return 22.0
        case (.federation, .mercantile), (.federation, .neutralism):     return 18.0
        case (.democracy, .neutralism), (.mercantile, .neutralism):      return 14.0
        case (.absolutism, .feudalism), (.absolutism, .theocracy):       return 16.0
        case (.absolutism, .authoritarian), (.authoritarian, .fascism):  return 12.0
        case (.feudalism, .theocracy):                                   return 14.0
        case (.authoritarian, .warlordism):                              return 8.0
        // 强对立阵营
        case (.fascism, .socialism):                                     return -35.0
        case (.democracy, .fascism):                                     return -30.0
        case (.democracy, .socialism):                                   return -18.0
        case (.fascism, .federation), (.fascism, .mercantile):           return -24.0
        case (.socialism, .theocracy), (.absolutism, .socialism):        return -24.0
        case (.feudalism, .socialism), (.mercantile, .socialism):        return -20.0
        case (.democracy, .absolutism), (.democracy, .theocracy):        return -12.0
        case (.fascism, .theocracy):                                     return -14.0
        case (.mercantile, .steppeKhanate), (.democracy, .steppeKhanate):return -16.0
        case (.mercantile, .warlordism), (.democracy, .warlordism):      return -12.0
        case (.fascism, .neutralism):                                    return -10.0
        default:
            return 0.0
        }
    }

    /// 将意识形态亲疏换算为 AI 宣战意愿乘数（`0.65...1.45`）。
    public static func warWillingnessMultiplier(attacker: Ideology, defender: Ideology) -> Double {
        let aff = affinity(between: attacker, and: defender)
        let raw = 1.0 - (aff / 100.0) * 1.15
        return max(0.65, min(1.45, raw))
    }

    /// 自动从国家政体、文化、名称与时代平滑推导默认意识形态。
    public static func infer(_ r: JS, nationId: String) -> Ideology {
        let n = r.world.nations.asArray.first(where: { $0.fieldString("id") == nationId })
        let name = n?.name.optionalString ?? ""
        let polity = (r.upperCombat.isNull ? nil : r.upperCombat.nations[nationId].polity.optionalString)
            ?? n?.polity.optionalString
            ?? "Monarchy"
        let culture = r.civilization.isNull ? "" : (r.civilization.nations[nationId].cultureId.optionalString ?? "")
        let era = HistoricalEra.current(r)

        if name.contains("苏维埃") || name.contains("苏联") || name.contains("人民共和") || name.contains("共产") {
            return .socialism
        }
        if name.contains("第三帝国") || name.contains("纳粹") || name.contains("大日本帝国") || name.contains("法西斯") {
            return .fascism
        }
        if name.contains("地方") || name.contains("马氏") || name.contains("军阀") || name.contains("政务委员会") {
            return .warlordism
        }
        if name.contains("瑞士") || name.contains("中立") {
            return .neutralism
        }
        switch polity {
        case "Theocracy":
            return .theocracy
        case "Republic":
            if era == .ww2 || era == .modern {
                return (name.contains("国民政府") || name.contains("民国")) ? .authoritarian : .democracy
            }
            return .mercantile
        case "Federation", "Tribal":
            if ["mongol", "turkic"].contains(culture) { return .steppeKhanate }
            return .federation
        case "Empire":
            if ["mongol", "turkic"].contains(culture) && !era.isModernEra { return .steppeKhanate }
            return era.isModernEra ? .authoritarian : .absolutism
        case "Feudal":
            return .feudalism
        default:
            if ["mongol", "turkic"].contains(culture) && !era.isModernEra { return .steppeKhanate }
            return (era == .antiquity || era == .medieval) ? .feudalism : .absolutism
        }
    }

    /// 读取某国当前生效意识形态（优先显式设定 `r.regimes.ideologies[nationId]`）。
    public static func current(_ r: JS, nationId: String) -> Ideology {
        if !r.regimes.isNull && !r.regimes.ideologies.isNull,
           let raw = r.regimes.ideologies[nationId].optionalString,
           let id = Ideology(rawValue: raw) {
            return id
        }
        return infer(r, nationId: nationId)
    }

    /// 为指定国家显式设定意识形态（持久化随存档保存）。
    public static func set(_ r: JS, nationId: String, ideology: Ideology) {
        guard !r.regimes.isNull, !nationId.isEmpty else { return }
        if r.regimes.ideologies.isNull { r.regimes.ideologies = .object() }
        r.regimes.ideologies[nationId] = JS(ideology.rawValue)
    }

    /// 清除显式覆盖，恢复按政体与时代自动推导。
    public static func clearOverride(_ r: JS, nationId: String) {
        guard !r.regimes.isNull, !r.regimes.ideologies.isNull else { return }
        r.regimes.ideologies.delete(nationId)
    }
}
