import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 37：名将性格特质十二维行为图谱与统帅专精匹配引擎（Commander Personalities Catalog V2）。
///
/// 核心职责：
/// 让不同名将执掌同样一支军队时，在战场上打出截然不同、极具辨识度与历史观赏性的名将风格，
/// 彻底告别「千国一面、韩信与庸将打法雷同」的呆板感：
/// 1. **34 项人物性格特质与战术铭文十二维量化图谱（Trait-to-12-Axis Behavioral Vector）**：
///    - 从 `Regimes.activeCommander`（全军统帅/征讨大将）与 `MilitaryDoctrines.commander`（单军前线司令）提取真实特质与战术标签，
///      合成 12 维统帅个性向量：`audacity`（锐意胆魄）、`encirclementCraft`（合围巧思）、`siegePatience`（围城耐心）、
///      `reliefUrgency`（驰援果决）、`reserveDiscipline`（预备节制）、`attritionTolerance`（血战耐受）、
///      `forcedMarchBias`（奇袭奔袭）、`terrainExploitation`（地利善用）、`deceptionAffinity`（诡道奇谋）、
///      `pursuitZeal`（穷寇追击）、`coalitionLoyalty`（盟军协义）、`defensiveStubbornness`（死守韧性）；
/// 2. **10 大历史名将统兵流派自动定型（10 Historical Generalship Schools）**：
///    - 兵仙奇正流 / 铁骑闪电奔袭流 / 坚城工兵步步为营流 / 磐石死守反击流 / 疾风救火统帅流 /
///      大兵团铁砧合围流 / 断粮疲敌消耗流 / 联军大元帅统筹流 / 稳健官僚保守流 / 鲁莽冒险狂飙流；
/// 3. **军团将领专精契合度评估与名将招牌军令签发（Signature Commander Maneuvers）**：
///    - 为拥有高武力（≥ 78）或鲜明名将特质的前线军团匹配最契合其天性的战场使命，
///      并在契机成熟时触发极具特色的「名将临阵招牌调度」（如奇兵急行军包抄、重炮破城压制、铁壁死守要隘），
///      同时将本国主帅性格画像写入 `r.regimes.commanderProfileV2[nationId]` 供战局解说与仲裁微调消费！
public enum CommanderPersonalitiesCatalogV2 {

    // MARK: - 1. 十二维统帅性格向量与十大历史名将流派

    public enum GeneralshipSchool: String, Codable, CaseIterable, Sendable {
        case grandStrategistMaster = "grand_strategist"      // 兵仙奇正（韩信/拿破仑/孙武）
        case lightningCavalryRaider = "lightning_raider"     // 铁骑奔袭（霍去病/速不台/隆美尔）
        case methodicalSiegeEngineer = "siege_engineer"      // 稳步工兵（沃邦/蒙哥马利/曾国藩）
        case ironwallStalwart = "ironwall_stalwart"          // 磐石死守（岳飞/库图佐夫/韦伯）
        case firefightingReliever = "firefighting_reliever"  // 救火神速（李靖/曼施坦因/苏沃洛夫）
        case anvilEncircler = "anvil_encircler"              // 双翼铁砧（汉尼拔/朱可夫/白起）
        case fabianAttritionist = "fabian_attritionist"      // 坚壁疲敌（费边/王翦/华盛顿）
        case coalitionMarshal = "coalition_marshal"          // 联军大帅（艾森豪威尔/马尔伯勒）
        case cautiousBureaucrat = "cautious_bureaucrat"      // 稳健守成（庸常或谨小慎微统帅）
        case recklessBerserker = "reckless_berserker"        // 悍勇冒进（猛张飞/缪拉式狂突猛将）

        public var title: String {
            switch self {
            case .grandStrategistMaster:   return "兵仙奇正派"
            case .lightningCavalryRaider:  return "雷霆奔袭派"
            case .methodicalSiegeEngineer: return "步步为营派"
            case .ironwallStalwart:        return "磐石死守派"
            case .firefightingReliever:    return "神速救火派"
            case .anvilEncircler:          return "双翼铁砧派"
            case .fabianAttritionist:      return "坚壁疲敌派"
            case .coalitionMarshal:        return "联军统筹派"
            case .cautiousBureaucrat:      return "稳健守成派"
            case .recklessBerserker:       return "悍勇强突派"
            }
        }
    }

    public struct BehavioralVector: Equatable, Sendable {
        public var audacity: Double                 // 0.0–1.0 进攻胆魄
        public var encirclementCraft: Double        // 0.0–1.0 合围穿插巧思
        public var siegePatience: Double            // 0.0–1.0 围城攻坚耐性
        public var reliefUrgency: Double            // 0.0–1.0 紧急解围果断度
        public var reserveDiscipline: Double        // 0.0–1.0 预备队留存纪律
        public var attritionTolerance: Double       // 0.0–1.0 战损忍耐力
        public var forcedMarchBias: Double          // 0.0–1.0 急行军奇袭倾向
        public var terrainExploitation: Double      // 0.0–1.0 地利险隘运用
        public var deceptionAffinity: Double        // 0.0–1.0 佯攻诡道偏好
        public var pursuitZeal: Double              // 0.0–1.0 追亡逐北热情
        public var coalitionLoyalty: Double         // 0.0–1.0 救援友军协同度
        public var defensiveStubbornness: Double    // 0.0–1.0 绝境固守韧性

        public static let baseline = BehavioralVector(
            audacity: 0.50,
            encirclementCraft: 0.50,
            siegePatience: 0.50,
            reliefUrgency: 0.55,
            reserveDiscipline: 0.52,
            attritionTolerance: 0.48,
            forcedMarchBias: 0.44,
            terrainExploitation: 0.52,
            deceptionAffinity: 0.42,
            pursuitZeal: 0.50,
            coalitionLoyalty: 0.50,
            defensiveStubbornness: 0.52
        )

        public mutating func clampAll() {
            audacity = MilitaryV2.clamp(audacity, 0.08, 0.98)
            encirclementCraft = MilitaryV2.clamp(encirclementCraft, 0.08, 0.98)
            siegePatience = MilitaryV2.clamp(siegePatience, 0.08, 0.98)
            reliefUrgency = MilitaryV2.clamp(reliefUrgency, 0.08, 0.98)
            reserveDiscipline = MilitaryV2.clamp(reserveDiscipline, 0.12, 0.95)
            attritionTolerance = MilitaryV2.clamp(attritionTolerance, 0.10, 0.95)
            forcedMarchBias = MilitaryV2.clamp(forcedMarchBias, 0.05, 0.95)
            terrainExploitation = MilitaryV2.clamp(terrainExploitation, 0.10, 0.98)
            deceptionAffinity = MilitaryV2.clamp(deceptionAffinity, 0.05, 0.98)
            pursuitZeal = MilitaryV2.clamp(pursuitZeal, 0.10, 0.98)
            coalitionLoyalty = MilitaryV2.clamp(coalitionLoyalty, 0.10, 0.95)
            defensiveStubbornness = MilitaryV2.clamp(defensiveStubbornness, 0.10, 0.98)
        }
    }

    /// 单条人物性格特质对 12 维向量的精确增量调制表。
    public struct TraitModulation: Equatable, Sendable {
        public let traitKey: String
        public let label: String
        public let dAudacity: Double
        public let dEncirclement: Double
        public let dSiegePatience: Double
        public let dRelief: Double
        public let dReserve: Double
        public let dAttrition: Double
        public let dForcedMarch: Double
        public let dTerrain: Double
        public let dDeception: Double
        public let dPursuit: Double
        public let dCoalition: Double
        public let dStubborn: Double
    }

    public static let traitCatalog: [String: TraitModulation] = {
        let rows: [TraitModulation] = [
            TraitModulation(traitKey: "Tactician", label: "临阵多谋", dAudacity: 0.08, dEncirclement: 0.22, dSiegePatience: 0.06, dRelief: 0.12, dReserve: 0.16, dAttrition: -0.04, dForcedMarch: 0.10, dTerrain: 0.22, dDeception: 0.20, dPursuit: 0.08, dCoalition: 0.06, dStubborn: 0.08),
            TraitModulation(traitKey: "Strategist", label: "庙算深沉", dAudacity: 0.06, dEncirclement: 0.24, dSiegePatience: 0.14, dRelief: 0.10, dReserve: 0.22, dAttrition: -0.06, dForcedMarch: 0.06, dTerrain: 0.20, dDeception: 0.24, dPursuit: 0.06, dCoalition: 0.14, dStubborn: 0.10),
            TraitModulation(traitKey: "Genius", label: "绝世奇才", dAudacity: 0.14, dEncirclement: 0.26, dSiegePatience: 0.10, dRelief: 0.16, dReserve: 0.18, dAttrition: -0.08, dForcedMarch: 0.16, dTerrain: 0.24, dDeception: 0.26, dPursuit: 0.18, dCoalition: 0.08, dStubborn: 0.12),
            TraitModulation(traitKey: "Conqueror", label: "开疆霸主", dAudacity: 0.26, dEncirclement: 0.14, dSiegePatience: 0.04, dRelief: 0.04, dReserve: -0.06, dAttrition: 0.18, dForcedMarch: 0.20, dTerrain: 0.06, dDeception: 0.08, dPursuit: 0.26, dCoalition: -0.06, dStubborn: 0.12),
            TraitModulation(traitKey: "Unifier", label: "一统雄主", dAudacity: 0.18, dEncirclement: 0.16, dSiegePatience: 0.14, dRelief: 0.10, dReserve: 0.10, dAttrition: 0.10, dForcedMarch: 0.12, dTerrain: 0.12, dDeception: 0.12, dPursuit: 0.18, dCoalition: 0.10, dStubborn: 0.16),
            TraitModulation(traitKey: "Brave", label: "骁勇无畏", dAudacity: 0.22, dEncirclement: 0.02, dSiegePatience: -0.08, dRelief: 0.18, dReserve: -0.10, dAttrition: 0.20, dForcedMarch: 0.16, dTerrain: 0.00, dDeception: -0.08, dPursuit: 0.18, dCoalition: 0.12, dStubborn: 0.22),
            TraitModulation(traitKey: "BattleHardened", label: "百战宿将", dAudacity: 0.08, dEncirclement: 0.12, dSiegePatience: 0.16, dRelief: 0.14, dReserve: 0.16, dAttrition: 0.14, dForcedMarch: 0.06, dTerrain: 0.18, dDeception: 0.08, dPursuit: 0.08, dCoalition: 0.08, dStubborn: 0.24),
            TraitModulation(traitKey: "Veteran", label: "沙场老卒", dAudacity: 0.04, dEncirclement: 0.08, dSiegePatience: 0.14, dRelief: 0.12, dReserve: 0.14, dAttrition: 0.12, dForcedMarch: 0.04, dTerrain: 0.16, dDeception: 0.04, dPursuit: 0.04, dCoalition: 0.08, dStubborn: 0.20),
            TraitModulation(traitKey: "Cautious", label: "持重谨严", dAudacity: -0.18, dEncirclement: 0.02, dSiegePatience: 0.24, dRelief: 0.04, dReserve: 0.24, dAttrition: -0.18, dForcedMarch: -0.18, dTerrain: 0.18, dDeception: 0.06, dPursuit: -0.16, dCoalition: 0.06, dStubborn: 0.16),
            TraitModulation(traitKey: "Reckless", label: "轻兵冒进", dAudacity: 0.28, dEncirclement: -0.06, dSiegePatience: -0.22, dRelief: 0.08, dReserve: -0.24, dAttrition: 0.24, dForcedMarch: 0.26, dTerrain: -0.16, dDeception: -0.10, dPursuit: 0.24, dCoalition: -0.10, dStubborn: -0.06),
            TraitModulation(traitKey: "Deceitful", label: "诡谲多变", dAudacity: 0.04, dEncirclement: 0.16, dSiegePatience: 0.02, dRelief: -0.06, dReserve: 0.04, dAttrition: -0.06, dForcedMarch: 0.14, dTerrain: 0.12, dDeception: 0.34, dPursuit: 0.06, dCoalition: -0.20, dStubborn: -0.08),
            TraitModulation(traitKey: "Ambitious", label: "雄心勃勃", dAudacity: 0.18, dEncirclement: 0.10, dSiegePatience: -0.04, dRelief: 0.02, dReserve: -0.04, dAttrition: 0.10, dForcedMarch: 0.14, dTerrain: 0.04, dDeception: 0.10, dPursuit: 0.20, dCoalition: -0.10, dStubborn: 0.08),
            TraitModulation(traitKey: "Patient", label: "沉毅待时", dAudacity: -0.08, dEncirclement: 0.14, dSiegePatience: 0.28, dRelief: 0.04, dReserve: 0.20, dAttrition: -0.10, dForcedMarch: -0.12, dTerrain: 0.18, dDeception: 0.16, dPursuit: -0.06, dCoalition: 0.08, dStubborn: 0.20),
            TraitModulation(traitKey: "Ruthless", label: "铁血冷酷", dAudacity: 0.14, dEncirclement: 0.14, dSiegePatience: 0.12, dRelief: -0.06, dReserve: 0.04, dAttrition: 0.28, dForcedMarch: 0.12, dTerrain: 0.06, dDeception: 0.14, dPursuit: 0.22, dCoalition: -0.16, dStubborn: 0.14),
            TraitModulation(traitKey: "Cruel", label: "暴烈肃杀", dAudacity: 0.12, dEncirclement: 0.04, dSiegePatience: -0.06, dRelief: -0.10, dReserve: -0.06, dAttrition: 0.26, dForcedMarch: 0.10, dTerrain: -0.04, dDeception: 0.08, dPursuit: 0.18, dCoalition: -0.22, dStubborn: 0.04),
            TraitModulation(traitKey: "Honest", label: "忠义磊落", dAudacity: 0.04, dEncirclement: 0.00, dSiegePatience: 0.08, dRelief: 0.18, dReserve: 0.06, dAttrition: 0.06, dForcedMarch: 0.02, dTerrain: 0.04, dDeception: -0.22, dPursuit: 0.00, dCoalition: 0.26, dStubborn: 0.18),
            TraitModulation(traitKey: "Just", label: "严明公允", dAudacity: 0.02, dEncirclement: 0.04, dSiegePatience: 0.10, dRelief: 0.16, dReserve: 0.12, dAttrition: -0.04, dForcedMarch: 0.00, dTerrain: 0.08, dDeception: -0.12, dPursuit: 0.02, dCoalition: 0.22, dStubborn: 0.16),
            TraitModulation(traitKey: "Stubborn", label: "固执如磐", dAudacity: 0.02, dEncirclement: -0.06, dSiegePatience: 0.20, dRelief: 0.04, dReserve: 0.06, dAttrition: 0.16, dForcedMarch: -0.08, dTerrain: 0.12, dDeception: -0.12, dPursuit: -0.04, dCoalition: 0.04, dStubborn: 0.34),
            TraitModulation(traitKey: "Defender", label: "守城良将", dAudacity: -0.14, dEncirclement: 0.02, dSiegePatience: 0.18, dRelief: 0.18, dReserve: 0.20, dAttrition: 0.04, dForcedMarch: -0.06, dTerrain: 0.28, dDeception: 0.06, dPursuit: -0.12, dCoalition: 0.12, dStubborn: 0.32),
            TraitModulation(traitKey: "SiegeMaster", label: "破城工师", dAudacity: 0.04, dEncirclement: 0.06, dSiegePatience: 0.34, dRelief: 0.00, dReserve: 0.10, dAttrition: 0.06, dForcedMarch: -0.10, dTerrain: 0.14, dDeception: 0.04, dPursuit: -0.04, dCoalition: 0.04, dStubborn: 0.10),
            TraitModulation(traitKey: "CavalryLeader", label: "飞骑猛将", dAudacity: 0.20, dEncirclement: 0.22, dSiegePatience: -0.16, dRelief: 0.20, dReserve: -0.06, dAttrition: 0.06, dForcedMarch: 0.32, dTerrain: 0.08, dDeception: 0.14, dPursuit: 0.32, dCoalition: 0.04, dStubborn: -0.06),
            TraitModulation(traitKey: "LogisticsMaster", label: "萧何转运", dAudacity: 0.00, dEncirclement: 0.08, dSiegePatience: 0.22, dRelief: 0.08, dReserve: 0.24, dAttrition: -0.16, dForcedMarch: 0.08, dTerrain: 0.14, dDeception: 0.06, dPursuit: 0.06, dCoalition: 0.16, dStubborn: 0.14),
            TraitModulation(traitKey: "Diplomat", label: "纵横盟主", dAudacity: -0.04, dEncirclement: 0.04, dSiegePatience: 0.08, dRelief: 0.10, dReserve: 0.10, dAttrition: -0.08, dForcedMarch: -0.02, dTerrain: 0.06, dDeception: 0.14, dPursuit: -0.04, dCoalition: 0.32, dStubborn: 0.04),
            TraitModulation(traitKey: "Administrator", label: "治政能臣", dAudacity: -0.06, dEncirclement: 0.02, dSiegePatience: 0.16, dRelief: 0.06, dReserve: 0.18, dAttrition: -0.12, dForcedMarch: -0.06, dTerrain: 0.10, dDeception: 0.02, dPursuit: -0.06, dCoalition: 0.10, dStubborn: 0.12),
            TraitModulation(traitKey: "Reformer", label: "变法图强", dAudacity: 0.10, dEncirclement: 0.12, dSiegePatience: 0.08, dRelief: 0.08, dReserve: 0.12, dAttrition: -0.06, dForcedMarch: 0.12, dTerrain: 0.12, dDeception: 0.10, dPursuit: 0.10, dCoalition: 0.06, dStubborn: 0.06),
            TraitModulation(traitKey: "Charismatic", label: "威望素著", dAudacity: 0.10, dEncirclement: 0.06, dSiegePatience: 0.04, dRelief: 0.14, dReserve: 0.06, dAttrition: 0.08, dForcedMarch: 0.10, dTerrain: 0.04, dDeception: 0.04, dPursuit: 0.10, dCoalition: 0.22, dStubborn: 0.18),
            TraitModulation(traitKey: "Diligent", label: "勤勉治军", dAudacity: 0.04, dEncirclement: 0.08, dSiegePatience: 0.14, dRelief: 0.12, dReserve: 0.14, dAttrition: 0.00, dForcedMarch: 0.06, dTerrain: 0.12, dDeception: 0.04, dPursuit: 0.06, dCoalition: 0.10, dStubborn: 0.14),
            TraitModulation(traitKey: "Craven", label: "怯懦畏战", dAudacity: -0.32, dEncirclement: -0.12, dSiegePatience: -0.10, dRelief: -0.24, dReserve: 0.18, dAttrition: -0.28, dForcedMarch: -0.22, dTerrain: 0.04, dDeception: 0.04, dPursuit: -0.28, dCoalition: -0.18, dStubborn: -0.28),
            TraitModulation(traitKey: "Incompetent", label: "庸碌无方", dAudacity: -0.10, dEncirclement: -0.24, dSiegePatience: -0.14, dRelief: -0.16, dReserve: -0.20, dAttrition: 0.08, dForcedMarch: -0.10, dTerrain: -0.22, dDeception: -0.22, dPursuit: -0.12, dCoalition: -0.10, dStubborn: -0.14),
            TraitModulation(traitKey: "WarWeary", label: "厌战疲惫", dAudacity: -0.22, dEncirclement: -0.08, dSiegePatience: -0.14, dRelief: -0.06, dReserve: 0.12, dAttrition: -0.26, dForcedMarch: -0.16, dTerrain: 0.04, dDeception: -0.04, dPursuit: -0.22, dCoalition: -0.04, dStubborn: -0.12),
            TraitModulation(traitKey: "Greedy", label: "贪婪劫掠", dAudacity: 0.10, dEncirclement: -0.04, dSiegePatience: -0.08, dRelief: -0.12, dReserve: -0.10, dAttrition: -0.06, dForcedMarch: 0.10, dTerrain: -0.06, dDeception: 0.10, dPursuit: 0.16, dCoalition: -0.22, dStubborn: -0.10),
            TraitModulation(traitKey: "Proud", label: "孤傲自负", dAudacity: 0.16, dEncirclement: 0.04, dSiegePatience: -0.08, dRelief: -0.08, dReserve: -0.10, dAttrition: 0.12, dForcedMarch: 0.08, dTerrain: -0.06, dDeception: -0.10, dPursuit: 0.14, dCoalition: -0.18, dStubborn: 0.18),
            TraitModulation(traitKey: "Scholar", label: "儒将通鉴", dAudacity: -0.02, dEncirclement: 0.14, dSiegePatience: 0.18, dRelief: 0.08, dReserve: 0.16, dAttrition: -0.10, dForcedMarch: -0.04, dTerrain: 0.18, dDeception: 0.16, dPursuit: 0.00, dCoalition: 0.10, dStubborn: 0.08),
            TraitModulation(traitKey: "NavalCommander", label: "水师提督", dAudacity: 0.08, dEncirclement: 0.10, dSiegePatience: 0.10, dRelief: 0.10, dReserve: 0.10, dAttrition: -0.04, dForcedMarch: 0.06, dTerrain: 0.14, dDeception: 0.10, dPursuit: 0.10, dCoalition: 0.10, dStubborn: 0.10)
        ]
        var dict = [String: TraitModulation](minimumCapacity: rows.count)
        for row in rows { dict[row.traitKey] = row }
        return dict
    }()

    public struct CommanderBehavioralProfile: Equatable, Sendable {
        public let nationId: String
        public let commanderName: String
        public let roleTitle: String
        public let militaryStat: Int
        public let traits: [String]
        public let school: GeneralshipSchool
        public let vector: BehavioralVector
        public let preferredRoles: [MilitaryV2.ArmyOperationalRole]
    }

    public struct CommanderPersonalityReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let supremeProfile: CommanderBehavioralProfile
        public let directives: [MilitaryV2.TacticalDirective]
    }

    // MARK: - 2. 国家主帅画像与军团名将招牌调度总入口

    public static func evaluateAndCommand(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> CommanderPersonalityReport {
        let primaryEnemyId = ctx.enemyNationIndices.first.map { soa.nationIds[$0] }
        let activeCmd = Regimes.activeCommander(r, nation: ctx.nationId, enemy: primaryEnemyId)

        let supreme = synthesizeSupremeProfile(ctx: ctx, activeCmd: activeCmd)
        persistSupremeProfile(r, profile: supreme)

        let directives = emitSignatureCommanderDirectives(
            r,
            ctx: ctx,
            supreme: supreme,
            intel: intel,
            topology: topology,
            fields: fields,
            soa: soa
        )

        return CommanderPersonalityReport(
            nationId: ctx.nationId,
            day: ctx.day,
            supremeProfile: supreme,
            directives: directives
        )
    }

    // MARK: - 3. 十二维行为向量合成与流派判定

    public static func synthesizeSupremeProfile(
        ctx: MilitaryV2.NationBattleContext,
        activeCmd: Regimes.ActiveCommander?
    ) -> CommanderBehavioralProfile {
        var vec = BehavioralVector.baseline
        let mil = activeCmd?.military ?? Int(ctx.aiProfile.militaryTalent.rounded())
        let traits = activeCmd?.traits ?? []
        let name = activeCmd?.name ?? "枢密总帅"
        let roleTitle = activeCmd?.roleTitle ?? "全军统帅"

        // 先按武力/军事才能做线性底盘调制
        let milDelta = MilitaryV2.clamp(Double(mil - 55) / 100.0, -0.35, 0.40)
        vec.encirclementCraft += milDelta * 0.45
        vec.terrainExploitation += milDelta * 0.42
        vec.reserveDiscipline += milDelta * 0.35
        vec.reliefUrgency += milDelta * 0.30
        vec.deceptionAffinity += milDelta * 0.32
        let aggNorm = MilitaryV2.clamp(ctx.aiProfile.aiAggressionScale * 0.5, 0.15, 0.95)
        vec.audacity += (aggNorm - 0.5) * 0.34

        // 叠加每一项真实人物特质
        for t in traits {
            if let mod = traitCatalog[t] {
                vec.audacity += mod.dAudacity
                vec.encirclementCraft += mod.dEncirclement
                vec.siegePatience += mod.dSiegePatience
                vec.reliefUrgency += mod.dRelief
                vec.reserveDiscipline += mod.dReserve
                vec.attritionTolerance += mod.dAttrition
                vec.forcedMarchBias += mod.dForcedMarch
                vec.terrainExploitation += mod.dTerrain
                vec.deceptionAffinity += mod.dDeception
                vec.pursuitZeal += mod.dPursuit
                vec.coalitionLoyalty += mod.dCoalition
                vec.defensiveStubbornness += mod.dStubborn
            }
        }
        vec.clampAll()

        let school = classifySchool(vec: vec, mil: mil, traits: traits)
        let roles = preferredRoles(for: school)

        return CommanderBehavioralProfile(
            nationId: ctx.nationId,
            commanderName: name,
            roleTitle: roleTitle,
            militaryStat: mil,
            traits: traits,
            school: school,
            vector: vec,
            preferredRoles: roles
        )
    }

    public static func classifySchool(vec: BehavioralVector, mil: Int, traits: [String]) -> GeneralshipSchool {
        if traits.contains("Incompetent") || traits.contains("Craven") || mil < 42 {
            return .cautiousBureaucrat
        }
        if traits.contains("Reckless") || (vec.audacity >= 0.78 && vec.reserveDiscipline <= 0.38) {
            return .recklessBerserker
        }
        if mil >= 82 && vec.encirclementCraft >= 0.68 && vec.deceptionAffinity >= 0.62 {
            return .grandStrategistMaster
        }
        if vec.forcedMarchBias >= 0.68 && vec.pursuitZeal >= 0.68 {
            return .lightningCavalryRaider
        }
        if vec.encirclementCraft >= 0.68 && vec.audacity >= 0.58 {
            return .anvilEncircler
        }
        if vec.reliefUrgency >= 0.70 && vec.forcedMarchBias >= 0.54 {
            return .firefightingReliever
        }
        if vec.siegePatience >= 0.70 && vec.reserveDiscipline >= 0.64 {
            return .methodicalSiegeEngineer
        }
        if vec.defensiveStubbornness >= 0.72 && vec.terrainExploitation >= 0.64 {
            return .ironwallStalwart
        }
        if vec.coalitionLoyalty >= 0.72 {
            return .coalitionMarshal
        }
        if vec.audacity <= 0.42 && vec.siegePatience >= 0.56 {
            return .fabianAttritionist
        }
        return vec.audacity >= 0.56 ? .anvilEncircler : .ironwallStalwart
    }

    private static func preferredRoles(for school: GeneralshipSchool) -> [MilitaryV2.ArmyOperationalRole] {
        switch school {
        case .grandStrategistMaster:   return [.flankingPincer, .mainSpearhead, .strategicReserve]
        case .lightningCavalryRaider:  return [.logisticsRaider, .flankingPincer, .mainSpearhead]
        case .methodicalSiegeEngineer: return [.siegeTrain, .mainSpearhead, .consolidationGuard]
        case .ironwallStalwart:        return [.pinningFixer, .consolidationGuard, .reliefColumn]
        case .firefightingReliever:    return [.reliefColumn, .strategicReserve, .flankingPincer]
        case .anvilEncircler:          return [.flankingPincer, .pinningFixer, .mainSpearhead]
        case .fabianAttritionist:      return [.logisticsRaider, .pinningFixer, .recoveryRotation]
        case .coalitionMarshal:        return [.reliefColumn, .mainSpearhead, .strategicReserve]
        case .cautiousBureaucrat:      return [.consolidationGuard, .pinningFixer, .strategicReserve]
        case .recklessBerserker:       return [.mainSpearhead, .flankingPincer, .logisticsRaider]
        }
    }

    /// 计算将领在特定战场角色下的契合加权（0.70–1.35）。
    public static func roleSynergyMultiplier(
        school: GeneralshipSchool,
        vector: BehavioralVector,
        role: MilitaryV2.ArmyOperationalRole
    ) -> Double {
        let base: Double
        switch role {
        case .mainSpearhead:      base = 0.80 + vector.audacity * 0.38 + vector.pursuitZeal * 0.14
        case .flankingPincer:     base = 0.78 + vector.encirclementCraft * 0.40 + vector.forcedMarchBias * 0.16
        case .pinningFixer:       base = 0.80 + vector.defensiveStubbornness * 0.34 + vector.terrainExploitation * 0.18
        case .strategicReserve:   base = 0.82 + vector.reserveDiscipline * 0.36
        case .reliefColumn:       base = 0.78 + vector.reliefUrgency * 0.40 + vector.forcedMarchBias * 0.14
        case .siegeTrain:         base = 0.78 + vector.siegePatience * 0.42
        case .consolidationGuard: base = 0.84 + vector.defensiveStubbornness * 0.24 + vector.reserveDiscipline * 0.14
        case .logisticsRaider:    base = 0.76 + vector.deceptionAffinity * 0.28 + vector.forcedMarchBias * 0.28
        case .amphibiousAssault:  base = 0.80 + vector.audacity * 0.26 + vector.encirclementCraft * 0.18
        case .coastalDefense:     base = 0.84 + vector.terrainExploitation * 0.26
        case .recoveryRotation:   base = 0.85 + (1.0 - vector.attritionTolerance) * 0.25
        }
        let schoolBonus = preferredRoles(for: school).contains(role) ? 0.08 : 0.0
        return MilitaryV2.clamp(base + schoolBonus, 0.72, 1.38)
    }

    // MARK: - 4. 名将招牌战场调度签发器

    private static func emitSignatureCommanderDirectives(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        supreme: CommanderBehavioralProfile,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> [MilitaryV2.TacticalDirective] {
        var out = [MilitaryV2.TacticalDirective]()
        let enemySet = Set(ctx.enemyNationIndices)

        // 逐个审视自带前线司令徽章（CommanderBadge）的精锐野战军团，最多触发 3 项招牌临阵绝技
        var triggered = 0
        for army in ctx.myArmies {
            guard triggered < 3 else { break }
            guard !army.isManual && !army.isEmbarked && !army.isFighting && !army.isRetreating else { continue }
            guard army.troops >= 1100.0 && army.readiness >= 0.46 else { continue }
            guard army.provinceIdx >= 0 && army.provinceIdx < ctx.provinces.count else { continue }

            let badge = MilitaryDoctrines.commander(r, armyId: army.id)
            let cmdMil = badge?.military ?? army.commanderMilitary
            guard cmdMil >= 74 || supreme.militaryStat >= 80 else { continue }

            let cmdName = badge?.name ?? supreme.commanderName
            let tag = badge?.tacticTag ?? ""
            let s = Int(soa.adjOffsets[army.provinceIdx]), e = Int(soa.adjOffsets[army.provinceIdx + 1])

            // 绝技 1：奔袭名将 / 闪电破袭流 — 识别 1 跳外空虚或低防敌州，发动急行军奇袭！
            if supreme.school == .lightningCavalryRaider || supreme.school == .grandStrategistMaster
                || tag.contains("奔") || tag.contains("闪") || tag.contains("奇") || army.tacticalClass == .fastMobile {
                var bestRaid = -1
                var bestScore = 0.0
                for edge in s..<e {
                    let nb = Int(soa.adjList[edge])
                    let np = ctx.provinces[nb]
                    guard enemySet.contains(np.controllerIdx) else { continue }
                    let def = np.enemyTroops + np.garrisonTroops
                    guard army.troops >= max(800.0, def * 1.28) && np.defenseLevel <= 3.0 else { continue }
                    let sc = (np.isEmptyCity ? 60.0 : 0.0) + fields.encirclement[nb] * 42.0 + fields.opportunity[nb] * 30.0
                        + (topology.enemyArticulationProvinces.contains(nb) ? 45.0 : 0.0)
                    if sc > bestScore {
                        bestScore = sc
                        bestRaid = nb
                    }
                }
                if bestRaid >= 0 && army.supplies >= 52.0 {
                    triggered += 1
                    out.append(MilitaryV2.TacticalDirective(
                        armyId: army.id,
                        targetProvinceIdx: bestRaid,
                        role: .flankingPincer,
                        priority: 70.5 + Double(max(0, cmdMil - 74)) * 0.20,
                        isRetreat: false,
                        formationHint: "crane",
                        fieldOrderHint: "forcedMarch",
                        sourceModule: "CommanderPersonalitiesCatalogV2",
                        rationale: "名将「\(cmdName)」[\(supreme.school.title)] 见缝插针，急行军奇袭\(ctx.provinces[bestRaid].name)"
                    ))
                    continue
                }
            }

            // 绝技 2：磐石死守派 / 守城名将 — 发现紧邻高威胁险隘或被围我城，立即入阵筑垒死守！
            if supreme.school == .ironwallStalwart || supreme.school == .firefightingReliever
                || tag.contains("守") || tag.contains("磐") || tag.contains("援") {
                var urgentHold = -1
                var bestThreat = 0.35
                for edge in s..<e {
                    let nb = Int(soa.adjList[edge])
                    let np = ctx.provinces[nb]
                    guard np.controllerIdx == ctx.nationIdx else { continue }
                    let th = fields.threat[nb] + (np.isUnderSiege ? 0.55 : 0.0) + (np.isCapital ? 0.45 : 0.0)
                    if th > bestThreat && np.friendlyTroops < army.troops * 1.6 {
                        bestThreat = th
                        urgentHold = nb
                    }
                }
                if urgentHold >= 0 {
                    triggered += 1
                    let isSiege = ctx.provinces[urgentHold].isUnderSiege
                    out.append(MilitaryV2.TacticalDirective(
                        armyId: army.id,
                        targetProvinceIdx: urgentHold,
                        role: isSiege ? .reliefColumn : .pinningFixer,
                        priority: isSiege ? 84.5 : 71.0,
                        isRetreat: false,
                        formationHint: "phalanx",
                        fieldOrderHint: isSiege ? "forcedMarch" : "entrench",
                        sourceModule: "CommanderPersonalitiesCatalogV2",
                        rationale: "名将「\(cmdName)」[\(supreme.school.title)] 闻警驰援\(ctx.provinces[urgentHold].name)，稳固阵脚"
                    ))
                    continue
                }
            }

            // 绝技 3：破城工兵派 — 专选紧邻的高城防要塞集中重兵强攻拔钉！
            if supreme.school == .methodicalSiegeEngineer || army.tacticalClass == .fireSupport {
                var fortTarget = -1
                var bestFortScore = 0.0
                for edge in s..<e {
                    let nb = Int(soa.adjList[edge])
                    let np = ctx.provinces[nb]
                    guard enemySet.contains(np.controllerIdx) && np.defenseLevel >= 2.5 else { continue }
                    let def = np.enemyTroops + np.garrisonTroops
                    let alliedSupport = ctx.provinces[army.provinceIdx].friendlyTroops
                    guard alliedSupport >= max(2400.0, def * 1.42) else { continue }
                    let sc = np.defenseLevel * 12.0 + fields.opportunity[nb] * 35.0
                    if sc > bestFortScore {
                        bestFortScore = sc
                        fortTarget = nb
                    }
                }
                if fortTarget >= 0 {
                    triggered += 1
                    out.append(MilitaryV2.TacticalDirective(
                        armyId: army.id,
                        targetProvinceIdx: fortTarget,
                        role: .siegeTrain,
                        priority: 69.5,
                        isRetreat: false,
                        formationHint: "phalanx",
                        fieldOrderHint: "normal",
                        sourceModule: "CommanderPersonalitiesCatalogV2",
                        rationale: "名将「\(cmdName)」[\(supreme.school.title)] 督率攻城工兵稳扎稳打，拔除坚城\(ctx.provinces[fortTarget].name)"
                    ))
                    continue
                }
            }
        }

        // 若敌方侦察到重大集结预警且我主帅为「兵仙奇正/坚壁疲敌」，安排 1 支二线军团前移设伏反制
        if (supreme.school == .grandStrategistMaster || supreme.school == .fabianAttritionist),
           let topWarn = intel.warnings.first(where: { !$0.likelyFeint && $0.defenseDeficit > 1200.0 }),
           let ambushCorps = ctx.myArmies.first(where: { !$0.isManual && !$0.isEmbarked && !$0.isFighting && $0.troops >= 1400.0 && $0.provinceIdx != topWarn.threatenedProvinceIdx }) {
            out.append(MilitaryV2.TacticalDirective(
                armyId: ambushCorps.id,
                targetProvinceIdx: topWarn.threatenedProvinceIdx,
                role: .strategicReserve,
                priority: 72.5,
                isRetreat: false,
                formationHint: "phalanx",
                fieldOrderHint: "entrench",
                sourceModule: "CommanderPersonalitiesCatalogV2",
                rationale: "主帅「\(supreme.commanderName)」料敌机先，密调伏兵进驻\(ctx.provinces[topWarn.threatenedProvinceIdx].name)迎头痛击"
            ))
        }

        return out
    }

    private static func persistSupremeProfile(_ r: JS, profile: CommanderBehavioralProfile) {
        if r.regimes.commanderProfileV2.isNull { r.regimes.commanderProfileV2 = .object() }
        let rec = JS.object()
        rec.name = JS(profile.commanderName)
        rec.title = JS(profile.roleTitle)
        rec.military = JS(profile.militaryStat)
        rec.school = JS(profile.school.rawValue)
        rec.schoolTitle = JS(profile.school.title)
        rec.audacity = JS(profile.vector.audacity)
        rec.encirclementCraft = JS(profile.vector.encirclementCraft)
        rec.siegePatience = JS(profile.vector.siegePatience)
        rec.reliefUrgency = JS(profile.vector.reliefUrgency)
        rec.deceptionAffinity = JS(profile.vector.deceptionAffinity)
        r.regimes.commanderProfileV2[profile.nationId] = rec
    }
}
