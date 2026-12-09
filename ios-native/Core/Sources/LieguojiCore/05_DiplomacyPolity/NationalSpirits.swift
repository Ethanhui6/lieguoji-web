import Foundation

/// v18.1.0 十二维国家精神与史实国策修正引擎（NationalSpirits）：
/// - 彻底打破旧版仅靠 4 项数值 `campaignBuff` 支撑全部历史事件的浅层瓶颈；
/// - 每国可同时持有最多 8 条国家精神（支持永久国情特质与限时战役精神倒计时），实质驱动 12 维底层引擎指标：
///   1. 陆军进攻修正 `attackPct`       2. 陆军防御与组织度 `defensePct`
///   3. 机动与铁道行军 `speedMult`      4. 破城与闪电占领 `siegeMult`
///   5. 城防抵抗韧性 `fortResistMult`   6. 制海与两栖协同 `navalPct`
///   7. 深入敌境补给消耗 `supplyDrainMult` 8. 敌占区游击拖耗 `enemySupplyDrainMult`
///   9. 战时工业产能 `icMult`          10. 兵员征召速率 `manpowerMult`
///  11. 士气恢复与上限 `moraleRecoveryDelta` / `moraleCap`
///  12. 军政科研与投降抵抗 `researchMult` / `surrenderResistPct`
/// - 铁律保护：仅在 `UnitKinds.enabled` 且 `!r.regimes.isNull` 时生效，绝不破坏任何网页对照 Golden Tests。
public enum NationalSpirits {

    public enum Category: String, Codable, Sendable {
        case military = "military"
        case political = "political"
        case economy = "economy"
        case logistics = "logistics"
        case crisis = "crisis"
    }

    public struct Spec: Codable, Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String
        public let badge: String
        public let category: Category
        public let isNegative: Bool
        public let description: String
        public let attackPct: Double
        public let defensePct: Double
        public let speedMult: Double
        public let siegeMult: Double
        public let fortResistMult: Double
        public let navalPct: Double
        public let supplyDrainMult: Double
        public let enemySupplyDrainMult: Double
        public let icMult: Double
        public let manpowerMult: Double
        public let taxMult: Double
        public let moraleRecoveryDelta: Double
        public let moraleCap: Double
        public let researchMult: Double
        public let surrenderResistPct: Double
        // v38.8.0：新增 13 维向后兼容扩展修正（总计 28 维；旧版 JSON 缺省自动按中性值解码）
        public let tradeIncomeMult: Double
        public let warExhaustionDecayMult: Double
        public let diplomacyWeightPct: Double
        public let garrisonDefensePct: Double
        public let navalSpeedMult: Double
        public let airAttackPct: Double
        public let mobilizationSpeedMult: Double
        public let stabilityMonthlyDelta: Double
        public let unrestDelta: Double
        public let attritionMult: Double
        public let buildCostMult: Double
        public let spyDefensePct: Double
        public let coreCostMult: Double

        private enum CodingKeys: String, CodingKey {
            case id, name, badge, category, isNegative, description
            case attackPct, defensePct, speedMult, siegeMult, fortResistMult, navalPct
            case supplyDrainMult, enemySupplyDrainMult, icMult, manpowerMult, taxMult
            case moraleRecoveryDelta, moraleCap, researchMult, surrenderResistPct
            case tradeIncomeMult, warExhaustionDecayMult, diplomacyWeightPct, garrisonDefensePct
            case navalSpeedMult, airAttackPct, mobilizationSpeedMult, stabilityMonthlyDelta
            case unrestDelta, attritionMult, buildCostMult, spyDefensePct, coreCostMult
        }

        public init(
            id: String,
            name: String,
            badge: String,
            category: Category,
            isNegative: Bool = false,
            description: String,
            attackPct: Double = 0,
            defensePct: Double = 0,
            speedMult: Double = 1.0,
            siegeMult: Double = 1.0,
            fortResistMult: Double = 1.0,
            navalPct: Double = 0,
            supplyDrainMult: Double = 1.0,
            enemySupplyDrainMult: Double = 1.0,
            icMult: Double = 1.0,
            manpowerMult: Double = 1.0,
            taxMult: Double = 1.0,
            moraleRecoveryDelta: Double = 0,
            moraleCap: Double = 100,
            researchMult: Double = 1.0,
            surrenderResistPct: Double = 0,
            tradeIncomeMult: Double = 1.0,
            warExhaustionDecayMult: Double = 1.0,
            diplomacyWeightPct: Double = 0,
            garrisonDefensePct: Double = 0,
            navalSpeedMult: Double = 1.0,
            airAttackPct: Double = 0,
            mobilizationSpeedMult: Double = 1.0,
            stabilityMonthlyDelta: Double = 0,
            unrestDelta: Double = 0,
            attritionMult: Double = 1.0,
            buildCostMult: Double = 1.0,
            spyDefensePct: Double = 0,
            coreCostMult: Double = 1.0
        ) {
            self.id = id
            self.name = name
            self.badge = badge
            self.category = category
            self.isNegative = isNegative
            self.description = description
            self.attackPct = attackPct
            self.defensePct = defensePct
            self.speedMult = speedMult
            self.siegeMult = siegeMult
            self.fortResistMult = fortResistMult
            self.navalPct = navalPct
            self.supplyDrainMult = supplyDrainMult
            self.enemySupplyDrainMult = enemySupplyDrainMult
            self.icMult = icMult
            self.manpowerMult = manpowerMult
            self.taxMult = taxMult
            self.moraleRecoveryDelta = moraleRecoveryDelta
            self.moraleCap = moraleCap
            self.researchMult = researchMult
            self.surrenderResistPct = surrenderResistPct
            self.tradeIncomeMult = tradeIncomeMult
            self.warExhaustionDecayMult = warExhaustionDecayMult
            self.diplomacyWeightPct = diplomacyWeightPct
            self.garrisonDefensePct = garrisonDefensePct
            self.navalSpeedMult = navalSpeedMult
            self.airAttackPct = airAttackPct
            self.mobilizationSpeedMult = mobilizationSpeedMult
            self.stabilityMonthlyDelta = stabilityMonthlyDelta
            self.unrestDelta = unrestDelta
            self.attritionMult = attritionMult
            self.buildCostMult = buildCostMult
            self.spyDefensePct = spyDefensePct
            self.coreCostMult = coreCostMult
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try c.decode(String.self, forKey: .id)
            self.name = try c.decode(String.self, forKey: .name)
            self.badge = try c.decodeIfPresent(String.self, forKey: .badge) ?? "自"
            self.category = try c.decodeIfPresent(Category.self, forKey: .category) ?? .political
            self.isNegative = try c.decodeIfPresent(Bool.self, forKey: .isNegative) ?? false
            self.description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
            self.attackPct = try c.decodeIfPresent(Double.self, forKey: .attackPct) ?? 0
            self.defensePct = try c.decodeIfPresent(Double.self, forKey: .defensePct) ?? 0
            self.speedMult = try c.decodeIfPresent(Double.self, forKey: .speedMult) ?? 1.0
            self.siegeMult = try c.decodeIfPresent(Double.self, forKey: .siegeMult) ?? 1.0
            self.fortResistMult = try c.decodeIfPresent(Double.self, forKey: .fortResistMult) ?? 1.0
            self.navalPct = try c.decodeIfPresent(Double.self, forKey: .navalPct) ?? 0
            self.supplyDrainMult = try c.decodeIfPresent(Double.self, forKey: .supplyDrainMult) ?? 1.0
            self.enemySupplyDrainMult = try c.decodeIfPresent(Double.self, forKey: .enemySupplyDrainMult) ?? 1.0
            self.icMult = try c.decodeIfPresent(Double.self, forKey: .icMult) ?? 1.0
            self.manpowerMult = try c.decodeIfPresent(Double.self, forKey: .manpowerMult) ?? 1.0
            self.taxMult = try c.decodeIfPresent(Double.self, forKey: .taxMult) ?? 1.0
            self.moraleRecoveryDelta = try c.decodeIfPresent(Double.self, forKey: .moraleRecoveryDelta) ?? 0
            self.moraleCap = try c.decodeIfPresent(Double.self, forKey: .moraleCap) ?? 100
            self.researchMult = try c.decodeIfPresent(Double.self, forKey: .researchMult) ?? 1.0
            self.surrenderResistPct = try c.decodeIfPresent(Double.self, forKey: .surrenderResistPct) ?? 0
            self.tradeIncomeMult = try c.decodeIfPresent(Double.self, forKey: .tradeIncomeMult) ?? 1.0
            self.warExhaustionDecayMult = try c.decodeIfPresent(Double.self, forKey: .warExhaustionDecayMult) ?? 1.0
            self.diplomacyWeightPct = try c.decodeIfPresent(Double.self, forKey: .diplomacyWeightPct) ?? 0
            self.garrisonDefensePct = try c.decodeIfPresent(Double.self, forKey: .garrisonDefensePct) ?? 0
            self.navalSpeedMult = try c.decodeIfPresent(Double.self, forKey: .navalSpeedMult) ?? 1.0
            self.airAttackPct = try c.decodeIfPresent(Double.self, forKey: .airAttackPct) ?? 0
            self.mobilizationSpeedMult = try c.decodeIfPresent(Double.self, forKey: .mobilizationSpeedMult) ?? 1.0
            self.stabilityMonthlyDelta = try c.decodeIfPresent(Double.self, forKey: .stabilityMonthlyDelta) ?? 0
            self.unrestDelta = try c.decodeIfPresent(Double.self, forKey: .unrestDelta) ?? 0
            self.attritionMult = try c.decodeIfPresent(Double.self, forKey: .attritionMult) ?? 1.0
            self.buildCostMult = try c.decodeIfPresent(Double.self, forKey: .buildCostMult) ?? 1.0
            self.spyDefensePct = try c.decodeIfPresent(Double.self, forKey: .spyDefensePct) ?? 0
            self.coreCostMult = try c.decodeIfPresent(Double.self, forKey: .coreCostMult) ?? 1.0
        }

        /// 生成清晰紧凑的中文多维属性标签，供事件御卷与国家面板直接渲染。
        public var modifierTags: [(text: String, positive: Bool)] {
            var out: [(String, Bool)] = []
            func addPct(_ label: String, _ val: Double, invertGood: Bool = false) {
                guard abs(val) >= 0.5 else { return }
                let iv = Int(val.rounded())
                let sign = iv > 0 ? "+" : ""
                let good = invertGood ? (val < 0) : (val > 0)
                out.append(("\(label) \(sign)\(iv)%", good))
            }
            func addMult(_ label: String, _ mult: Double, invertGood: Bool = false) {
                let pct = (mult - 1.0) * 100.0
                addPct(label, pct, invertGood: invertGood)
            }
            addPct("进攻", attackPct)
            addPct("防御", defensePct)
            addMult("机动", speedMult)
            addMult("破城", siegeMult)
            addMult("城防韧性", fortResistMult)
            addPct("海空", navalPct)
            addMult("补给消耗", supplyDrainMult, invertGood: true)
            addMult("敌军补给拖耗", enemySupplyDrainMult)
            addMult("工业产能", icMult)
            addMult("兵员征召", manpowerMult)
            addMult("财政岁入", taxMult)
            if abs(moraleRecoveryDelta) >= 0.5 {
                let iv = Int(moraleRecoveryDelta.rounded())
                out.append(("士气恢复 \(iv > 0 ? "+" : "")\(iv)", iv > 0))
            }
            if moraleCap < 99.0 {
                out.append(("士气上限 \(Int(moraleCap))", false))
            }
            addMult("科研速率", researchMult)
            addPct("抵抗意志", surrenderResistPct)
            addMult("商贸收入", tradeIncomeMult)
            addMult("厌战消退", warExhaustionDecayMult)
            addPct("外交威望", diplomacyWeightPct)
            addPct("驻防固守", garrisonDefensePct)
            addMult("舰队航速", navalSpeedMult)
            addPct("空军战力", airAttackPct)
            addMult("整编动员", mobilizationSpeedMult)
            if abs(stabilityMonthlyDelta) >= 0.05 {
                let sign = stabilityMonthlyDelta < 0 ? "-" : "+"
                let tenths = Int((abs(stabilityMonthlyDelta) * 10.0).rounded())
                out.append(("月度稳定 \(sign)\(tenths / 10).\(tenths % 10)", stabilityMonthlyDelta > 0))
            }
            if abs(unrestDelta) >= 0.5 {
                let iv = Int(unrestDelta.rounded())
                out.append(("地方动荡 \(iv > 0 ? "+" : "")\(iv)", iv < 0))
            }
            addMult("非战损耗", attritionMult, invertGood: true)
            addMult("基建费用", buildCostMult, invertGood: true)
            addPct("反谍戒备", spyDefensePct)
            addMult("同化成本", coreCostMult, invertGood: true)
            return out
        }
    }

    public struct ActiveSpiritDTO: Codable, Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String
        public let badge: String
        public let category: String
        public let isNegative: Bool
        public let description: String
        public let remainingDays: Int?
        public let tags: [ModifierTagDTO]
    }

    public struct ModifierTagDTO: Codable, Sendable, Equatable {
        public let text: String
        public let positive: Bool
    }

    public struct ModifierContributionDTO: Codable, Sendable, Equatable, Identifiable {
        public let id: String
        public let sourceName: String
        public let badge: String
        public let valueText: String
        public let positive: Bool

        public init(id: String, sourceName: String, badge: String, valueText: String, positive: Bool) {
            self.id = id
            self.sourceName = sourceName
            self.badge = badge
            self.valueText = valueText
            self.positive = positive
        }
    }

    public struct ModifierSourceBreakdownDTO: Codable, Sendable, Equatable, Identifiable {
        public let id: String
        public let label: String
        public let totalText: String
        public let positive: Bool
        public let contributions: [ModifierContributionDTO]

        public init(id: String, label: String, totalText: String, positive: Bool, contributions: [ModifierContributionDTO]) {
            self.id = id
            self.label = label
            self.totalText = totalText
            self.positive = positive
            self.contributions = contributions
        }
    }

    public struct Aggregate: Codable, Sendable, Equatable {
        public var attackPct: Double = 0
        public var defensePct: Double = 0
        public var speedMult: Double = 1.0
        public var siegeMult: Double = 1.0
        public var fortResistMult: Double = 1.0
        public var navalPct: Double = 0
        public var supplyDrainMult: Double = 1.0
        public var enemySupplyDrainMult: Double = 1.0
        public var icMult: Double = 1.0
        public var manpowerMult: Double = 1.0
        public var taxMult: Double = 1.0
        public var moraleRecoveryDelta: Double = 0
        public var moraleCap: Double = 100.0
        public var researchMult: Double = 1.0
        public var surrenderResistPct: Double = 0
        public var tradeIncomeMult: Double = 1.0
        public var warExhaustionDecayMult: Double = 1.0
        public var diplomacyWeightPct: Double = 0
        public var garrisonDefensePct: Double = 0
        public var navalSpeedMult: Double = 1.0
        public var airAttackPct: Double = 0
        public var mobilizationSpeedMult: Double = 1.0
        public var stabilityMonthlyDelta: Double = 0
        public var unrestDelta: Double = 0
        public var attritionMult: Double = 1.0
        public var buildCostMult: Double = 1.0
        public var spyDefensePct: Double = 0
        public var coreCostMult: Double = 1.0

        private enum CodingKeys: String, CodingKey {
            case attackPct, defensePct, speedMult, siegeMult, fortResistMult, navalPct
            case supplyDrainMult, enemySupplyDrainMult, icMult, manpowerMult, taxMult
            case moraleRecoveryDelta, moraleCap, researchMult, surrenderResistPct
            case tradeIncomeMult, warExhaustionDecayMult, diplomacyWeightPct, garrisonDefensePct
            case navalSpeedMult, airAttackPct, mobilizationSpeedMult, stabilityMonthlyDelta
            case unrestDelta, attritionMult, buildCostMult, spyDefensePct, coreCostMult
        }

        public init() {}

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            attackPct = try c.decodeIfPresent(Double.self, forKey: .attackPct) ?? 0
            defensePct = try c.decodeIfPresent(Double.self, forKey: .defensePct) ?? 0
            speedMult = try c.decodeIfPresent(Double.self, forKey: .speedMult) ?? 1.0
            siegeMult = try c.decodeIfPresent(Double.self, forKey: .siegeMult) ?? 1.0
            fortResistMult = try c.decodeIfPresent(Double.self, forKey: .fortResistMult) ?? 1.0
            navalPct = try c.decodeIfPresent(Double.self, forKey: .navalPct) ?? 0
            supplyDrainMult = try c.decodeIfPresent(Double.self, forKey: .supplyDrainMult) ?? 1.0
            enemySupplyDrainMult = try c.decodeIfPresent(Double.self, forKey: .enemySupplyDrainMult) ?? 1.0
            icMult = try c.decodeIfPresent(Double.self, forKey: .icMult) ?? 1.0
            manpowerMult = try c.decodeIfPresent(Double.self, forKey: .manpowerMult) ?? 1.0
            taxMult = try c.decodeIfPresent(Double.self, forKey: .taxMult) ?? 1.0
            moraleRecoveryDelta = try c.decodeIfPresent(Double.self, forKey: .moraleRecoveryDelta) ?? 0
            moraleCap = try c.decodeIfPresent(Double.self, forKey: .moraleCap) ?? 100.0
            researchMult = try c.decodeIfPresent(Double.self, forKey: .researchMult) ?? 1.0
            surrenderResistPct = try c.decodeIfPresent(Double.self, forKey: .surrenderResistPct) ?? 0
            tradeIncomeMult = try c.decodeIfPresent(Double.self, forKey: .tradeIncomeMult) ?? 1.0
            warExhaustionDecayMult = try c.decodeIfPresent(Double.self, forKey: .warExhaustionDecayMult) ?? 1.0
            diplomacyWeightPct = try c.decodeIfPresent(Double.self, forKey: .diplomacyWeightPct) ?? 0
            garrisonDefensePct = try c.decodeIfPresent(Double.self, forKey: .garrisonDefensePct) ?? 0
            navalSpeedMult = try c.decodeIfPresent(Double.self, forKey: .navalSpeedMult) ?? 1.0
            airAttackPct = try c.decodeIfPresent(Double.self, forKey: .airAttackPct) ?? 0
            mobilizationSpeedMult = try c.decodeIfPresent(Double.self, forKey: .mobilizationSpeedMult) ?? 1.0
            stabilityMonthlyDelta = try c.decodeIfPresent(Double.self, forKey: .stabilityMonthlyDelta) ?? 0
            unrestDelta = try c.decodeIfPresent(Double.self, forKey: .unrestDelta) ?? 0
            attritionMult = try c.decodeIfPresent(Double.self, forKey: .attritionMult) ?? 1.0
            buildCostMult = try c.decodeIfPresent(Double.self, forKey: .buildCostMult) ?? 1.0
            spyDefensePct = try c.decodeIfPresent(Double.self, forKey: .spyDefensePct) ?? 0
            coreCostMult = try c.decodeIfPresent(Double.self, forKey: .coreCostMult) ?? 1.0
        }

        public static let neutral = Aggregate()
    }

    public struct NationSpiritsSnapshot: Codable, Sendable, Equatable {
        public let nationId: String
        public let spirits: [ActiveSpiritDTO]
        public let aggregate: Aggregate
        public let breakdown: [ModifierSourceBreakdownDTO]?

        public init(
            nationId: String,
            spirits: [ActiveSpiritDTO],
            aggregate: Aggregate,
            breakdown: [ModifierSourceBreakdownDTO]? = nil
        ) {
            self.nationId = nationId
            self.spirits = spirits
            self.aggregate = aggregate
            self.breakdown = breakdown
        }
    }

    // MARK: - 64 条史实深度国家精神词典（覆盖民国九一八、二战欧洲/亚太、一战、拿破仑、三国、盛唐、宋金、战国、春秋战国与冷战）

    private static let coreSpecs: [Spec] = [
        // === 九一八 1931 · 抗日战争与民国危局（真实阶段演进：速占东北 → 华北华东苦战 → 全民族持久相持）===
        Spec(
            id: "spirit_non_resistance_1931",
            name: "不抵抗令 · 奉天防务空虚",
            badge: "危",
            category: .crisis,
            isNegative: true,
            description: "中原大战后东北军主力十余万驻防关内平津，九一八骤起之际奉命「绝对不抵抗、力避冲突」，关外各营仓促失措、城防瓦解，导致东三省在数月内迅速沦陷。",
            attackPct: -32,
            defensePct: -46,
            speedMult: 0.86,
            siegeMult: 0.72,
            fortResistMult: 0.42,
            supplyDrainMult: 1.25,
            manpowerMult: 0.58,
            moraleRecoveryDelta: -3.0,
            moraleCap: 58,
            surrenderResistPct: -40
        ),
        Spec(
            id: "spirit_kwantung_rail_blitz",
            name: "南满铁道先手 · 关东军铁蹄",
            badge: "袭",
            category: .military,
            description: "日本依托旅大租借地与南满铁路干线，以高度协同的常备甲种师团与装甲列车突击东北重镇，迅速切断奉天—长春—哈尔滨交通枢纽。",
            attackPct: 42,
            defensePct: 12,
            speedMult: 1.26,
            siegeMult: 1.85,
            navalPct: 15,
            supplyDrainMult: 0.76,
            moraleRecoveryDelta: 2.0
        ),
        Spec(
            id: "spirit_imperial_staff_corps",
            name: "近代陆海参谋体制",
            badge: "武",
            category: .military,
            description: "完整近代化军校体系、重炮旅团配属与陆海航空队联合参谋制度，在侵华前期形成显著火力与组织代差。",
            attackPct: 22,
            defensePct: 10,
            siegeMult: 1.32,
            navalPct: 24,
            icMult: 1.15,
            researchMult: 1.12
        ),
        Spec(
            id: "spirit_warlord_fragmentation_1931",
            name: "派系割据 · 军令不一",
            badge: "裂",
            category: .political,
            isNegative: true,
            description: "九一八前夕国民政府与桂、晋、川、滇及地方实力派彼此提防，财政分散、军械制式庞杂，短期难以形成统一对日国防动员。",
            attackPct: -14,
            defensePct: -12,
            fortResistMult: 0.85,
            icMult: 0.84,
            manpowerMult: 0.82,
            taxMult: 0.85,
            researchMult: 0.85
        ),
        Spec(
            id: "spirit_manchuria_heavy_industry",
            name: "满铁重工与煤铁掠夺",
            badge: "工",
            category: .economy,
            description: "强占鞍山制铁、抚顺煤矿与本溪钢铁，以东北资源支撑关东军扩编与后续南下侵华战争机器。",
            supplyDrainMult: 0.88,
            icMult: 1.26,
            manpowerMult: 1.10,
            taxMult: 1.18
        ),
        Spec(
            id: "spirit_northeast_anti_japan_volunteers",
            name: "白山黑水 · 东北抗日义勇军",
            badge: "义",
            category: .military,
            description: "马占山江桥抗战与东北抗联在林海雪原坚持游击破袭，不断骚扰日伪铁路运输与后方补给。",
            defensePct: 18,
            enemySupplyDrainMult: 1.35,
            moraleRecoveryDelta: 2.0,
            surrenderResistPct: 25
        ),
        Spec(
            id: "spirit_german_reorganized_divisions",
            name: "德械调整师整训",
            badge: "械",
            category: .military,
            description: "经德国顾问团整编的中央军教导总队、87/88 师配备德式钢盔与榴弹炮，大幅提升正面战场阵地防御与反击火力。",
            attackPct: 18,
            defensePct: 22,
            siegeMult: 1.15,
            fortResistMult: 1.18,
            icMult: 1.12,
            researchMult: 1.15
        ),
        Spec(
            id: "spirit_united_front_1937",
            name: "全民族抗日统一战线",
            badge: "魂",
            category: .political,
            description: "地无分南北，人无分老幼，皆有守土抗战之责！全国各派系停止内耗一致对外，彻底扭转战局意志。",
            attackPct: 12,
            defensePct: 30,
            fortResistMult: 1.35,
            enemySupplyDrainMult: 1.35,
            manpowerMult: 1.48,
            moraleRecoveryDelta: 3.5,
            surrenderResistPct: 65
        ),
        Spec(
            id: "spirit_protracted_war_guerrilla",
            name: "论持久战 · 敌后人民战争",
            badge: "久",
            category: .logistics,
            description: "依托广阔农村与太行/吕梁/华中敌后根据地开展地道战、破袭战，把侵略军钉死在铁路孤点与补给线上。",
            defensePct: 28,
            speedMult: 1.12,
            enemySupplyDrainMult: 1.65,
            manpowerMult: 1.32,
            moraleRecoveryDelta: 3.0,
            surrenderResistPct: 55
        ),
        Spec(
            id: "spirit_songhu_flesh_wall",
            name: "淞沪血肉长城 · 工业内迁",
            badge: "沪",
            category: .military,
            description: "七十万中国将士以血肉抵挡日军海空重炮三月，粉碎「三月亡华」狂言，掩护沪宁工厂与高校沿长江迁往西南大后方。",
            defensePct: 16,
            fortResistMult: 1.22,
            icMult: 1.18,
            moraleRecoveryDelta: 2.0,
            surrenderResistPct: 35
        ),
        Spec(
            id: "spirit_overextended_china_quagmire",
            name: "战线过长 · 华中持久泥潭",
            badge: "陷",
            category: .logistics,
            isNegative: true,
            description: "深入长江中游与西南山地后，日军补给线绵延数千里且屡遭敌后破袭，兵员补充吃紧、速战速决战略彻底破产。",
            attackPct: -12,
            speedMult: 0.88,
            siegeMult: 0.80,
            supplyDrainMult: 1.52,
            manpowerMult: 0.82
        ),
        Spec(
            id: "spirit_chongqing_war_capital",
            name: "陪都重庆 · 愈炸愈强",
            badge: "渝",
            category: .economy,
            description: "依托巴蜀天险与防空洞兵工厂体系，在连年大轰炸下坚持生产与动员，维系大后方战略中枢。",
            defensePct: 20,
            fortResistMult: 1.30,
            icMult: 1.24,
            taxMult: 1.12,
            surrenderResistPct: 50
        ),
        Spec(
            id: "spirit_hump_airlift_lend_lease",
            name: "驼峰航线与滇缅援华",
            badge: "援",
            category: .logistics,
            description: "飞越喜马拉雅雪峰的空中生命线与美械驻印远征军装备源源不断运抵西南，显著补强中国军队火力与工业产能。",
            attackPct: 18,
            siegeMult: 1.24,
            supplyDrainMult: 0.82,
            icMult: 1.22,
            researchMult: 1.18
        ),
        Spec(
            id: "spirit_hundred_regiments_sabotage",
            name: "百团大战 · 交通总破袭",
            badge: "破",
            category: .military,
            description: "华北敌后百余团同时向正太、同蒲、平汉铁路发动总破袭，沉重打击日军囚笼政策与华北补给网。",
            attackPct: 24,
            speedMult: 1.14,
            siegeMult: 1.22,
            enemySupplyDrainMult: 1.40,
            moraleRecoveryDelta: 2.5
        ),
        Spec(
            id: "spirit_ichigo_last_gasp",
            name: "一号作战 · 孤注一掷",
            badge: "搏",
            category: .military,
            description: "日军倾尽在华机动兵力打通平汉粤汉大陆交通线，短期突击锋利但后勤与本土防空彻底空虚。",
            attackPct: 26,
            defensePct: -14,
            siegeMult: 1.32,
            supplyDrainMult: 1.35,
            manpowerMult: 0.85
        ),

        // === 二战欧洲 1936 / 1939 & 亚太 1941 ===
        Spec(
            id: "spirit_wehrmacht_blitzkrieg",
            name: "闪电战装甲集群",
            badge: "闪",
            category: .military,
            description: "装甲师、摩托化步兵与斯图卡俯冲轰炸机高度协同，以电台指挥实现高速穿插合围与瞬间瓦解敌军防线。",
            attackPct: 36,
            speedMult: 1.22,
            siegeMult: 1.72,
            supplyDrainMult: 0.90,
            moraleRecoveryDelta: 2.0
        ),
        Spec(
            id: "spirit_poland_corridor_shock",
            name: "走廊孤悬 · 三面受敌",
            badge: "孤",
            category: .crisis,
            isNegative: true,
            description: "波兰西、北、南三面被德军与斯洛伐克包围，机械化严重不足且英法在西线按兵不动，本土防线难以抵挡装甲合围。",
            attackPct: -16,
            defensePct: -28,
            speedMult: 0.90,
            fortResistMult: 0.62,
            moraleCap: 72
        ),
        Spec(
            id: "spirit_maginot_mentality",
            name: "马奇诺守势迷思",
            badge: "僵",
            category: .crisis,
            isNegative: true,
            description: "法军高层沉迷一战堑壕消耗战，装甲分散配属步兵且指挥链僵化迟钝，阿登森林被突破后迅速陷入战略混乱。",
            attackPct: -22,
            defensePct: -24,
            speedMult: 0.86,
            fortResistMult: 0.72,
            moraleRecoveryDelta: -2.0,
            moraleCap: 70,
            surrenderResistPct: -35
        ),
        Spec(
            id: "spirit_benelux_unprepared",
            name: "中立幻想 · 军备薄弱",
            badge: "弱",
            category: .crisis,
            isNegative: true,
            description: "低地国家长期奉行中立政策、缺乏纵深与重型反坦克火力，面对德军空降夺桥与装甲突击难以独自反攻。",
            attackPct: -35,
            defensePct: -30,
            fortResistMult: 0.60,
            manpowerMult: 0.72
        ),
        Spec(
            id: "spirit_great_purge_aftermath",
            name: "军官团大清洗创伤",
            badge: "肃",
            category: .crisis,
            isNegative: true,
            description: "战前大批经验丰富的红军师团级指挥官遭到撤换，初期协同混乱、前线部队极易被装甲钳形攻势合围。",
            attackPct: -24,
            defensePct: -22,
            speedMult: 0.92,
            fortResistMult: 0.74,
            moraleCap: 72
        ),
        Spec(
            id: "spirit_great_patriotic_war",
            name: "伟大卫国战争 · 钢铁洪流",
            badge: "卫",
            category: .military,
            description: "工厂东迁乌拉尔、T-34 坦克日夜下线与全民族背水反攻，红军在莫斯科与伏尔加河畔实现史诗逆转。",
            attackPct: 26,
            defensePct: 32,
            siegeMult: 1.30,
            fortResistMult: 1.38,
            enemySupplyDrainMult: 1.48,
            icMult: 1.38,
            manpowerMult: 1.55,
            moraleRecoveryDelta: 3.5,
            surrenderResistPct: 75,
            warExhaustionDecayMult: 1.25,
            garrisonDefensePct: 18,
            mobilizationSpeedMult: 1.35,
            attritionMult: 0.85
        ),
        Spec(
            id: "spirit_general_winter_russia",
            name: "俄国严冬 · 焦土断供",
            badge: "冬",
            category: .logistics,
            description: "零下四十度暴风雪冻结机械润滑油与铁道补给，配合纵深焦土战略令入侵者非战斗减员暴增。",
            defensePct: 22,
            supplyDrainMult: 0.80,
            enemySupplyDrainMult: 1.85,
            garrisonDefensePct: 14,
            attritionMult: 0.72
        ),
        Spec(
            id: "spirit_battle_of_britain_radar",
            name: "不列颠之盾 · 雷达防空网",
            badge: "空",
            category: .military,
            description: "本土防空雷达链与皇家空军喷火战机击退海狮计划，皇家海军牢牢扼守英吉利海峡制海权。",
            defensePct: 26,
            fortResistMult: 1.35,
            navalPct: 30,
            researchMult: 1.18,
            surrenderResistPct: 60,
            garrisonDefensePct: 16,
            airAttackPct: 24,
            spyDefensePct: 20
        ),
        Spec(
            id: "spirit_arsenal_of_democracy",
            name: "民主国家兵工厂",
            badge: "产",
            category: .economy,
            description: "北美庞大汽车与造船工业全面转产坦克、重轰炸机与埃塞克斯级航母，为全球反法西斯盟友提供源源不断物资。",
            attackPct: 16,
            siegeMult: 1.26,
            navalPct: 28,
            icMult: 1.50,
            taxMult: 1.35,
            researchMult: 1.28,
            tradeIncomeMult: 1.24,
            airAttackPct: 18,
            mobilizationSpeedMult: 1.30,
            buildCostMult: 0.86
        ),
        Spec(
            id: "spirit_two_front_attrition",
            name: "两线作战 · 燃油告罄",
            badge: "枯",
            category: .crisis,
            isNegative: true,
            description: "东线血肉磨坊与西线盟军大轰炸双重夹击，合成燃油与老兵源枯竭，装甲突击锐气大减。",
            attackPct: -14,
            speedMult: 0.88,
            supplyDrainMult: 1.45,
            icMult: 0.82,
            manpowerMult: 0.78,
            warExhaustionDecayMult: 0.75,
            unrestDelta: 5,
            attritionMult: 1.28
        ),
        Spec(
            id: "spirit_pacific_tora_blitz",
            name: "南云机动舰队 · 太平洋奇袭",
            badge: "海",
            category: .military,
            description: "六艘正规航母组成的联合舰队第一航空舰队协同两栖陆战队，在太平洋开战首半年横扫南洋群岛。",
            attackPct: 24,
            speedMult: 1.18,
            siegeMult: 1.40,
            navalPct: 40,
            supplyDrainMult: 0.86
        ),
        Spec(
            id: "spirit_midway_island_hopping",
            name: "蛙跳战术 · 制海反攻",
            badge: "跃",
            category: .military,
            description: "破译密码并掌握中太平洋制海制空权后，美军以航母特混编队逐岛跃进，直逼日本本土海上生命线。",
            attackPct: 26,
            siegeMult: 1.35,
            navalPct: 38,
            supplyDrainMult: 0.82
        ),
        Spec(
            id: "spirit_dunkirk_spirit",
            name: "敦刻尔克奇迹 · 决不投降",
            badge: "志",
            category: .political,
            description: "三十三万远征军老兵成功撤回英伦，保留了反攻欧洲大陆的种子与不屈斗志。",
            defensePct: 18,
            manpowerMult: 1.22,
            moraleRecoveryDelta: 3.0,
            surrenderResistPct: 50
        ),
        Spec(
            id: "spirit_french_resistance_ff",
            name: "自由法国与敌后抵抗运动",
            badge: "复",
            category: .political,
            description: "海外领土集结自由法国军团，本土抵抗组织持续破坏占领军铁道与电讯。",
            attackPct: 14,
            enemySupplyDrainMult: 1.30,
            moraleRecoveryDelta: 2.5
        ),
        Spec(
            id: "spirit_italian_unpreparedness",
            name: "工业薄弱 · 轻率参战",
            badge: "滞",
            category: .crisis,
            isNegative: true,
            description: "缺乏钢煤与现代重武器，军政协调混乱，在北非与巴尔干战线屡屡陷入后勤困局。",
            attackPct: -14,
            defensePct: -10,
            supplyDrainMult: 1.28,
            icMult: 0.86
        ),

        // === 一战 1914 & 拿破仑 1812 ===
        Spec(
            id: "spirit_schlieffen_momentum",
            name: "施里芬计划 · 铁路动员",
            badge: "铁",
            category: .military,
            description: "德意志总参谋部精密铁路时刻表实现百万大军瞬间展开，西线右翼重兵压境。",
            attackPct: 26,
            speedMult: 1.20,
            siegeMult: 1.45,
            icMult: 1.18
        ),
        Spec(
            id: "spirit_trench_stalemate_1914",
            name: "机枪铁丝网 · 堑壕绞肉机",
            badge: "壕",
            category: .military,
            description: "重机枪、铁丝网与纵深炮火使正面步兵冲锋付出惨重代价，战线转入漫长阵地消耗。",
            defensePct: 32,
            speedMult: 0.86,
            siegeMult: 0.78,
            fortResistMult: 1.48
        ),
        Spec(
            id: "spirit_grande_armee_1812",
            name: "拿破仑大军团 · 军团制机动",
            badge: "鹰",
            category: .military,
            description: "独立合成军团分进合击与集中重炮轰击，横扫欧陆所向披靡。",
            attackPct: 30,
            speedMult: 1.24,
            siegeMult: 1.38,
            moraleRecoveryDelta: 2.5
        ),
        Spec(
            id: "spirit_scorched_earth_1812",
            name: "巴克莱坚壁清野 · 焦土退敌",
            badge: "野",
            category: .logistics,
            description: "俄军主动放弃焦土城池、拉长法军补给线并发动哥萨克骑兵日夜袭扰。",
            defensePct: 20,
            enemySupplyDrainMult: 1.80,
            surrenderResistPct: 55
        ),

        // === 中国古代 & 日本战国史诗剧本 ===
        Spec(
            id: "spirit_caowei_tuntian",
            name: "曹魏屯田 · 挟天子以令诸侯",
            badge: "屯",
            category: .economy,
            description: "许下大兴屯田、兵农合一，中原粮秣充盈、虎豹骑精锐冠绝九州。",
            attackPct: 16,
            supplyDrainMult: 0.84,
            icMult: 1.20,
            manpowerMult: 1.22,
            taxMult: 1.22,
            mobilizationSpeedMult: 1.18,
            attritionMult: 0.88,
            buildCostMult: 0.90
        ),
        Spec(
            id: "spirit_sunwu_river_navy",
            name: "江东水师 · 长江天堑",
            badge: "舟",
            category: .military,
            description: "艨艟斗舰纵横大江，水军将士熟谙江风火攻，北军南渡难越雷池。",
            defensePct: 24,
            fortResistMult: 1.26,
            navalPct: 38,
            moraleRecoveryDelta: 2.0,
            garrisonDefensePct: 12,
            navalSpeedMult: 1.16
        ),
        Spec(
            id: "spirit_shu_han_restoration",
            name: "兴复汉室 · 仁德民心",
            badge: "汉",
            category: .political,
            description: "诸葛亮治蜀严明、关张赵马黄威震天下，虽偏安巴蜀仍屡次北伐以弱撼强。",
            attackPct: 18,
            defensePct: 22,
            moraleRecoveryDelta: 3.0,
            surrenderResistPct: 45,
            warExhaustionDecayMult: 1.18,
            stabilityMonthlyDelta: 0.5,
            unrestDelta: -4
        ),
        Spec(
            id: "spirit_tang_golden_empire",
            name: "盛唐余威 · 朔方节度精骑",
            badge: "唐",
            category: .military,
            description: "府兵虽弛而边镇募兵精悍，安史乱起后郭子仪、李光弼率朔方铁骑力挽狂澜。",
            attackPct: 16,
            defensePct: 18,
            icMult: 1.20,
            taxMult: 1.24,
            surrenderResistPct: 40,
            tradeIncomeMult: 1.22,
            diplomacyWeightPct: 20,
            stabilityMonthlyDelta: 0.4
        ),
        Spec(
            id: "spirit_an_shi_rebellion_shock",
            name: "渔阳鼙鼓 · 关中承平久弛",
            badge: "乱",
            category: .crisis,
            isNegative: true,
            description: "开元天宝承平日久，内地州县武备废弛，范阳精锐胡汉铁骑南下势如破竹。",
            defensePct: -26,
            fortResistMult: 0.65,
            moraleCap: 74,
            stabilityMonthlyDelta: -0.6,
            unrestDelta: 8
        ),
        Spec(
            id: "spirit_song_maritime_commerce",
            name: "南宋市舶 · 富甲江南",
            badge: "商",
            category: .economy,
            description: "泉州明州海外市舶税利丰厚，江淮水网密布与火器守城令金骑难以渡江。",
            defensePct: 20,
            fortResistMult: 1.28,
            navalPct: 24,
            icMult: 1.22,
            taxMult: 1.38,
            tradeIncomeMult: 1.32,
            diplomacyWeightPct: 12,
            navalSpeedMult: 1.12,
            unrestDelta: -3
        ),
        Spec(
            id: "spirit_jin_iron_pagoda",
            name: "女真铁浮屠 · 拐子马",
            badge: "骑",
            category: .military,
            description: "重甲连环骑兵突阵破敌，平原野战冲击力威慑中原。",
            attackPct: 28,
            speedMult: 1.18,
            siegeMult: 1.28
        ),
        Spec(
            id: "spirit_oda_matchlock_revolution",
            name: "织田铁炮三段击 · 乐市乐座",
            badge: "炮",
            category: .military,
            description: "废除座商垄断聚敛军资，大规模列装火绳枪轮射阵法，革新日本战国步战形态。",
            attackPct: 28,
            siegeMult: 1.35,
            taxMult: 1.28,
            researchMult: 1.20
        ),
        Spec(
            id: "spirit_takeda_furinkazan",
            name: "风林火山 · 甲斐赤备骑兵",
            badge: "风",
            category: .military,
            description: "疾如风、徐如林、侵掠如火、不动如山，武田精骑冲锋令关东诸大名胆寒。",
            attackPct: 26,
            defensePct: 16,
            speedMult: 1.24,
            moraleRecoveryDelta: 2.5
        ),
        Spec(
            id: "spirit_qin_shang_yang_legalism",
            name: "商鞅耕战 · 二十等军功爵",
            badge: "爵",
            category: .political,
            description: "耕战强秦、按斩首授爵，全国化作高效运转的古代总体战机器。",
            attackPct: 24,
            siegeMult: 1.32,
            icMult: 1.18,
            manpowerMult: 1.38,
            taxMult: 1.24
        ),
        Spec(
            id: "spirit_cold_war_nuclear_deterrence",
            name: "核威慑与太空竞赛",
            badge: "核",
            category: .political,
            description: "洲际战略核力量与前沿军工科研体系并进，在铁幕对峙中维持全球战略平衡。",
            attackPct: 14,
            defensePct: 18,
            icMult: 1.26,
            researchMult: 1.32,
            surrenderResistPct: 50
        ),

        // === 通用动态治国/战争精神（供事件抉择与玩家国策自由挂载）===
        Spec(
            id: "spirit_total_war_mobilization",
            name: "战时总体动员",
            badge: "动",
            category: .economy,
            description: "全国民用工坊转入军工流水线，广泛征召后备兵员支援前线。",
            supplyDrainMult: 0.92,
            icMult: 1.28,
            manpowerMult: 1.35,
            taxMult: 0.92
        ),
        Spec(
            id: "spirit_economic_boom",
            name: "商贸兴盛 · 府库充盈",
            badge: "富",
            category: .economy,
            description: "整饬币制与交通驿道，税收与工业产出稳步攀升。",
            icMult: 1.18,
            taxMult: 1.26,
            researchMult: 1.10
        ),
        Spec(
            id: "spirit_war_exhaustion_unrest",
            name: "连年征战 · 民力疲敝",
            badge: "疲",
            category: .crisis,
            isNegative: true,
            description: "旷日持久的消耗战引发物价飞涨与逃兵潮，需及时休养生息或重振民心。",
            attackPct: -12,
            defensePct: -12,
            manpowerMult: 0.78,
            taxMult: 0.84,
            moraleRecoveryDelta: -2.0
        ),
        Spec(
            id: "spirit_fortress_homeland",
            name: "固若金汤 · 全民筑垒",
            badge: "垒",
            category: .military,
            description: "依托山川险隘抢修纵深堡垒与反坦克壕，极大迟滞敌军推进速度。",
            defensePct: 24,
            fortResistMult: 1.45,
            surrenderResistPct: 35
        ),

    ]

    private static let expansionSpecsV39A: [Spec] = [
        // === v39.1.1 新增 43 条跨时代史实国家精神（覆盖楚汉、隋唐、蒙宋、元明、三十年/七年战争、维多利亚、民国军阀、巴巴罗萨、太平洋、诺曼底、抗美援朝与当代2025）===
        Spec(
            id: "spirit_chu_overlord_ferocity",
            name: "西楚霸王 · 破釜沉舟",
            badge: "霸",
            category: .military,
            description: "项羽江东八千子弟所向披靡，野战冲锋锐不可当，然不善经营后方粮道与诸侯离心。",
            attackPct: 36,
            speedMult: 1.24,
            siegeMult: 1.25,
            supplyDrainMult: 1.15,
            moraleRecoveryDelta: 3.0,
            diplomacyWeightPct: -12
        ),
        Spec(
            id: "spirit_han_guanzhong_logistics",
            name: "萧何转饷 · 关中根基",
            badge: "饷",
            category: .logistics,
            description: "据关中沃野设屯转运，屡败屡战而兵粮不绝，终以雄厚后勤拖垮霸王精锐。",
            defensePct: 14,
            supplyDrainMult: 0.72,
            manpowerMult: 1.38,
            taxMult: 1.24,
            surrenderResistPct: 35,
            mobilizationSpeedMult: 1.28
        ),
        Spec(
            id: "spirit_tang_xuanjia_cavalry",
            name: "天策玄甲 · 铁骑破阵",
            badge: "玄",
            category: .military,
            description: "秦王李世民亲率三千五百黑甲重骑每战必克，虎牢一战定鼎中原。",
            attackPct: 32,
            defensePct: 12,
            speedMult: 1.26,
            siegeMult: 1.22,
            moraleRecoveryDelta: 2.5
        ),
        Spec(
            id: "spirit_sui_grand_canal_strain",
            name: "三征辽东 · 民力竭尽",
            badge: "竭",
            category: .crisis,
            isNegative: true,
            description: "大兴运河与连年远征耗尽国库民力，各地义军蜂起、军心涣散。",
            attackPct: -14,
            defensePct: -16,
            manpowerMult: 0.72,
            taxMult: 0.78,
            surrenderResistPct: -25,
            unrestDelta: 6
        ),
        Spec(
            id: "spirit_mongol_tumen_horde",
            name: "黄金家族 · 怯薛万户",
            badge: "汗",
            category: .military,
            description: "十进制万户轻重弓骑大迂回包抄，配以回回炮攻城工匠，横扫欧亚大陆。",
            attackPct: 34,
            speedMult: 1.36,
            siegeMult: 1.40,
            supplyDrainMult: 0.74,
            moraleRecoveryDelta: 2.5,
            attritionMult: 0.68
        ),
        Spec(
            id: "spirit_southern_song_river_forts",
            name: "山城防御体系 · 钓鱼城铁壁",
            badge: "城",
            category: .military,
            description: "依托襄阳、合川钓鱼城与长江水师构筑纵深堡垒，以弱抗强死守江南半壁数十年。",
            defensePct: 34,
            fortResistMult: 1.65,
            navalPct: 22,
            surrenderResistPct: 45,
            garrisonDefensePct: 28
        ),
        Spec(
            id: "spirit_hongwu_peasant_uprising",
            name: "驱除鞑虏 · 淮西铁军",
            badge: "明",
            category: .military,
            description: "高筑墙、广积粮、缓称王，江淮义师纪律严明且善用水陆协同北伐中原。",
            attackPct: 24,
            defensePct: 16,
            siegeMult: 1.28,
            manpowerMult: 1.30,
            taxMult: 1.18,
            moraleRecoveryDelta: 2.2
        ),
        Spec(
            id: "spirit_late_yuan_hyperinflation",
            name: "钞法崩坏 · 红巾蜂起",
            badge: "乱",
            category: .crisis,
            isNegative: true,
            description: "至正钞滥发引发恶性通胀，治河民变席卷江淮，朝廷军政失灵。",
            attackPct: -16,
            defensePct: -18,
            manpowerMult: 0.76,
            taxMult: 0.70,
            surrenderResistPct: -30,
            unrestDelta: 7
        ),
        Spec(
            id: "spirit_manchu_eight_banners",
            name: "满洲八旗 · 铁骑入关",
            badge: "旗",
            category: .military,
            description: "兵民合一的八旗组织动员迅捷、野战突击凶猛，联合蒙古与汉军火炮所向披靡。",
            attackPct: 30,
            speedMult: 1.24,
            siegeMult: 1.26,
            moraleRecoveryDelta: 2.0,
            mobilizationSpeedMult: 1.32
        ),
        Spec(
            id: "spirit_late_ming_double_front",
            name: "辽饷剿饷 · 两线焦灼",
            badge: "饷",
            category: .crisis,
            isNegative: true,
            description: "关外后金铁骑与中原流寇夹击，连年加派三饷令国库枯竭、边镇欠饷哗变。",
            attackPct: -10,
            defensePct: -8,
            supplyDrainMult: 1.22,
            taxMult: 0.76,
            unrestDelta: 6
        ),
        Spec(
            id: "spirit_roman_legion_discipline",
            name: "鹰旗军团 · 工程驰道",
            badge: "鹰",
            category: .military,
            description: "职业化罗马军团兼具重步方阵纪律与野战筑垒修路之能，令地中海四境臣服。",
            attackPct: 22,
            defensePct: 24,
            siegeMult: 1.32,
            fortResistMult: 1.30,
            supplyDrainMult: 0.84,
            coreCostMult: 0.80
        ),
        Spec(
            id: "spirit_byzantine_greek_fire",
            name: "希腊火与塞奥多西铁壁",
            badge: "火",
            category: .military,
            description: "秘制猛火油焚尽敌舰，三重巨墙拱卫金角湾，守望东罗马千年帝国余晖。",
            defensePct: 30,
            fortResistMult: 1.60,
            navalPct: 32,
            garrisonDefensePct: 25
        ),
        Spec(
            id: "spirit_crusader_zeal",
            name: "圣战骑士团 · 重甲冲阵",
            badge: "盾",
            category: .military,
            description: "圣殿与医院骑士团身披重甲、士气高昂，在黎凡特与东地中海建立铁血堡垒。",
            attackPct: 24,
            defensePct: 16,
            fortResistMult: 1.35,
            moraleRecoveryDelta: 2.5
        ),
        Spec(
            id: "spirit_islamic_golden_science",
            name: "智慧宫星历 · 商道枢纽",
            badge: "智",
            category: .economy,
            description: "贯通丝路与印度洋的金融贸易网络与数学天文典籍，滋养强盛帝国税赋与学术。",
            taxMult: 1.26,
            researchMult: 1.28,
            tradeIncomeMult: 1.34,
            stabilityMonthlyDelta: 0.5
        ),
        Spec(
            id: "spirit_swedish_lion_of_north",
            name: "北方雄狮 · 步炮协同革新",
            badge: "狮",
            category: .military,
            description: "古斯塔夫二世首创轻型野战团炮与线性齐射方阵，以小国精兵撼动神圣罗马帝国。",
            attackPct: 30,
            defensePct: 14,
            speedMult: 1.20,
            siegeMult: 1.30,
            moraleRecoveryDelta: 2.5,
            researchMult: 1.16
        ),
        Spec(
            id: "spirit_habsburg_imperial_crown",
            name: "双头鹰皇冠 · 联姻外交",
            badge: "冠",
            category: .political,
            description: "神圣罗马皇帝正统与遍布欧陆的联姻网络，赋予以势压人的外交筹码与帝国财政。",
            defensePct: 14,
            manpowerMult: 1.18,
            taxMult: 1.18,
            diplomacyWeightPct: 28
        ),
        Spec(
            id: "spirit_prussian_iron_discipline",
            name: "普鲁士军国铁纪 · 斜行阵法",
            badge: "铁",
            category: .military,
            description: "腓特烈大帝以严苛操练与机动斜行阵法傲视欧陆，能以一敌三突出重围。",
            attackPct: 32,
            defensePct: 22,
            speedMult: 1.18,
            siegeMult: 1.26,
            moraleRecoveryDelta: 3.0,
            surrenderResistPct: 40
        ),
        Spec(
            id: "spirit_royal_navy_wooden_walls",
            name: "皇家海军 · 日不落木墙",
            badge: "帆",
            category: .military,
            description: "战列舰队掌控全球海峡与殖民航道，海外贸易源源不断资助欧陆反法/反霸同盟。",
            navalPct: 38,
            taxMult: 1.22,
            tradeIncomeMult: 1.40,
            diplomacyWeightPct: 18,
            navalSpeedMult: 1.22
        ),
        Spec(
            id: "spirit_bourbon_continental_hegemony",
            name: "波旁王权 · 欧陆雄师",
            badge: "花",
            category: .political,
            description: "欧洲人口最众的王权强国，炮兵要塞工兵体系冠绝西欧。",
            attackPct: 16,
            defensePct: 14,
            siegeMult: 1.24,
            manpowerMult: 1.26,
            diplomacyWeightPct: 16
        ),
        Spec(
            id: "spirit_ottoman_janissary_corps",
            name: "新军火枪与巨炮攻城",
            badge: "月",
            category: .military,
            description: "直属苏丹的常备火枪精锐与重型攻城铜炮，横跨欧亚非三洲要冲。",
            attackPct: 22,
            siegeMult: 1.42,
            navalPct: 16,
            manpowerMult: 1.24
        ),
        Spec(
            id: "spirit_victorian_workshop_of_world",
            name: "世界工厂 · 蒸汽铁甲霸权",
            badge: "蒸",
            category: .economy,
            description: "工业革命领跑全球，钢铁造船、铁路网与殖民地金融体系支撑全球投放能力。",
            navalPct: 34,
            icMult: 1.42,
            taxMult: 1.32,
            researchMult: 1.28,
            tradeIncomeMult: 1.45,
            buildCostMult: 0.82
        ),
        Spec(
            id: "spirit_qing_celestial_stagnation",
            name: "闭关锁国 · 绿营朽敝",
            badge: "滞",
            category: .crisis,
            isNegative: true,
            description: "火器研发停滞、海防空虚、八旗绿营久疏战阵，面对蒸汽铁甲舰队陷入代差危局。",
            attackPct: -22,
            defensePct: -14,
            navalPct: -32,
            icMult: 0.80,
            researchMult: 0.72,
            unrestDelta: 4
        ),
        Spec(
            id: "spirit_meiji_industrial_awakening",
            name: "富国强兵 · 近代维新",
            badge: "新",
            category: .economy,
            description: "殖产兴业、兴建船坞铁路与新式陆海军校，数十年间跃升东亚工业强权。",
            navalPct: 22,
            icMult: 1.30,
            researchMult: 1.32,
            mobilizationSpeedMult: 1.26,
            buildCostMult: 0.86
        ),
        Spec(
            id: "spirit_american_manifest_destiny",
            name: "大陆拓荒 · 移民洪流",
            badge: "拓",
            category: .economy,
            description: "源源不断的移民与横贯大陆铁路开发释放惊人人口与工业潜能。",
            icMult: 1.32,
            manpowerMult: 1.36,
            taxMult: 1.24,
            buildCostMult: 0.84,
            coreCostMult: 0.78
        ),
    ]

    private static let expansionSpecsV39B: [Spec] = [
        Spec(
            id: "spirit_warlord_clique_rivalry",
            name: "军阀混战 · 派系倾轧",
            badge: "阀",
            category: .crisis,
            isNegative: true,
            description: "直皖奉桂滇各系互挖墙脚、倒戈频仍，军饷匮乏而税赋外流。",
            supplyDrainMult: 1.18,
            taxMult: 0.82,
            diplomacyWeightPct: -16,
            unrestDelta: 5
        ),
        Spec(
            id: "spirit_beiyang_new_army",
            name: "北洋六镇 · 近代陆军底蕴",
            badge: "洋",
            category: .military,
            description: "保定军校与北洋兵工厂体系完整，拥有当时中国最成建制的步炮师旅。",
            attackPct: 18,
            defensePct: 14,
            siegeMult: 1.22,
            icMult: 1.15
        ),
        Spec(
            id: "spirit_fengtian_arsenal",
            name: "东三省兵工厂 · 奉军重炮",
            badge: "奉",
            category: .economy,
            description: "亚洲一流的沈阳兵工厂与东北铁路网，支撑奉系空军、海军与重炮集群。",
            attackPct: 20,
            siegeMult: 1.32,
            icMult: 1.28,
            airAttackPct: 14
        ),
        Spec(
            id: "spirit_whampoa_northern_expedition",
            name: "黄埔铁军 · 革命北伐锋芒",
            badge: "伐",
            category: .military,
            description: "党代表制度与黄埔军官团凝聚高昂斗志，连战连捷横扫江淮中原。",
            attackPct: 26,
            speedMult: 1.22,
            moraleRecoveryDelta: 3.2,
            mobilizationSpeedMult: 1.30
        ),
        Spec(
            id: "spirit_barbarossa_operational_shock",
            name: "巴巴罗萨 · 装甲铁钳突袭",
            badge: "钳",
            category: .military,
            description: "三路集团军群四装甲群高速穿插合围，配以俯冲轰炸机夺取开战初期绝对主动权。",
            attackPct: 38,
            speedMult: 1.32,
            siegeMult: 1.40,
            supplyDrainMult: 0.82,
            airAttackPct: 26
        ),
        Spec(
            id: "spirit_red_army_border_confusion",
            name: "边境仓促应战 · 指挥失调",
            badge: "骇",
            category: .crisis,
            isNegative: true,
            description: "开战初期前线机场遭毁、通信中断，西部军区仓促反击屡陷装甲合围。",
            attackPct: -24,
            defensePct: -26,
            speedMult: 0.84,
            moraleCap: 68,
            airAttackPct: -25
        ),
        Spec(
            id: "spirit_great_patriotic_awakening",
            name: "莫斯科铁血动员 · 乌拉尔迁厂",
            badge: "钢",
            category: .economy,
            description: "千余座军工厂东迁乌拉尔满负荷量产T-34与喀秋莎，红军于严寒中发起大纵深反攻。",
            attackPct: 18,
            defensePct: 26,
            icMult: 1.40,
            manpowerMult: 1.45,
            surrenderResistPct: 60,
            attritionMult: 0.55
        ),
        Spec(
            id: "spirit_kido_butai_carrier_strike",
            name: "第一航空舰队 · 机动奇袭",
            badge: "航",
            category: .military,
            description: "六艘主力航母编组集中突击，零式战机与鱼雷机群横扫西太平洋半年无敌手。",
            attackPct: 22,
            speedMult: 1.18,
            navalPct: 40,
            navalSpeedMult: 1.24,
            airAttackPct: 28
        ),
        Spec(
            id: "spirit_island_hopping_amphibious",
            name: "跳岛作战 · 太平洋两栖铁拳",
            badge: "岛",
            category: .military,
            description: "埃塞克斯级航母群、海军陆战队与海上浮动补给基地协同越岛突击直逼本土。",
            attackPct: 24,
            siegeMult: 1.32,
            navalPct: 36,
            supplyDrainMult: 0.78,
            airAttackPct: 30
        ),
        Spec(
            id: "spirit_operation_overlord_armada",
            name: "霸王行动 · 盟军两栖铁流",
            badge: "盟",
            category: .military,
            description: "压倒性制空权、人工桑树港与美英加联军机械化洪流撕裂大西洋壁垒。",
            attackPct: 30,
            siegeMult: 1.36,
            navalPct: 34,
            supplyDrainMult: 0.76,
            airAttackPct: 36
        ),
        Spec(
            id: "spirit_atlantic_wall_fortress",
            name: "大西洋壁垒 · 焦土困兽",
            badge: "壁",
            category: .military,
            description: "精锐装甲预备队与混凝土海岸永备工事依托本土死战不退，然燃料与制空权日渐枯竭。",
            defensePct: 28,
            fortResistMult: 1.55,
            supplyDrainMult: 1.24,
            surrenderResistPct: 50,
            garrisonDefensePct: 24,
            airAttackPct: -18
        ),
        Spec(
            id: "spirit_pva_winter_night_assault",
            name: "抗美援朝 · 穿插夜战铁军",
            badge: "志",
            category: .military,
            description: "极端严寒下翻越盖马高原昼伏夜行，以大胆穿插迂回与顽强坑道防御抗衡现代化机械化联军。",
            attackPct: 26,
            defensePct: 34,
            speedMult: 1.22,
            enemySupplyDrainMult: 1.50,
            moraleRecoveryDelta: 3.5,
            surrenderResistPct: 55,
            attritionMult: 0.50
        ),
        Spec(
            id: "spirit_un_air_naval_supremacy",
            name: "联合制空制海 · 范弗里特弹药量",
            badge: "联",
            category: .military,
            description: "航母舰载机与重炮师倾泻压倒性火力，并可随时发起仁川式侧翼两栖登陆。",
            attackPct: 24,
            siegeMult: 1.44,
            navalPct: 38,
            icMult: 1.25,
            airAttackPct: 40
        ),
        Spec(
            id: "spirit_chinese_liberation_momentum",
            name: "三大战役 · 百万雄师渡江",
            badge: "胜",
            category: .military,
            description: "土地改革激发亿万民工支前小推车奇迹，大兵团运动战与攻坚战势如破竹。",
            attackPct: 30,
            speedMult: 1.24,
            siegeMult: 1.34,
            supplyDrainMult: 0.72,
            manpowerMult: 1.42,
            moraleRecoveryDelta: 3.2
        ),
        Spec(
            id: "spirit_roc_hyperinflation_1946",
            name: "法币崩盘 · 经济失序",
            badge: "贬",
            category: .crisis,
            isNegative: true,
            description: "恶性通货膨胀与派系掣肘严重侵蚀前线军饷与民心士气。",
            supplyDrainMult: 1.28,
            taxMult: 0.68,
            moraleRecoveryDelta: -2.4,
            surrenderResistPct: -22,
            unrestDelta: 7
        ),
        Spec(
            id: "spirit_modern_information_warfare",
            name: "信息化联合作战 · 精确打击",
            badge: "信",
            category: .military,
            description: "卫星侦察、隐身战机、无人机蜂群与高超音速精确打击重塑当代立体战局。",
            attackPct: 32,
            defensePct: 20,
            speedMult: 1.28,
            navalPct: 26,
            airAttackPct: 36,
            spyDefensePct: 25
        ),
        Spec(
            id: "spirit_global_supply_chain_hub",
            name: "全球制造枢纽 · 科技产业链",
            badge: "链",
            category: .economy,
            description: "完整工业门类、超级深水港群与新能源芯片生态提供澎湃财政与动员底气。",
            icMult: 1.44,
            taxMult: 1.34,
            researchMult: 1.32,
            tradeIncomeMult: 1.38,
            buildCostMult: 0.80
        ),
        Spec(
            id: "spirit_energy_petro_reserve",
            name: "能源战略宝库 · 资源底气",
            badge: "能",
            category: .logistics,
            description: "坐拥广袤油气矿产与粮食腹地，长期制裁或封锁下仍能维持军工与后勤运转。",
            supplyDrainMult: 0.76,
            taxMult: 1.22,
            warExhaustionDecayMult: 1.25,
            attritionMult: 0.72
        ),
        Spec(
            id: "spirit_alliance_collective_shield",
            name: "集体安全防务 · 多边盟约",
            badge: "约",
            category: .political,
            description: "高度协同的联军防空预警体系与多边外交后盾，威慑任何单边冒险。",
            defensePct: 20,
            diplomacyWeightPct: 30,
            airAttackPct: 20,
            stabilityMonthlyDelta: 0.4,
            spyDefensePct: 20
        ),
    ]

    public static let allSpecs: [Spec] = coreSpecs + expansionSpecsV39A + expansionSpecsV39B

    public static let byId: [String: Spec] = Dictionary(uniqueKeysWithValues: allSpecs.map { ($0.id, $0) })

    // MARK: - 读写、挂载与移除（存储于 `r.regimes.nationalSpirits[nationId]`，完全确定性可存档）

    /// v20.0.0 线程安全只读汇总缓存：按 `(WeakBox(r), day, mutationGen)` 缓存各国 12 维精神修正，
    /// 在 `grant` / `remove` 瞬间精确递增 `mutationGen` 失效，彻底消灭行军/交战/日结循环内每秒数万次 JS 数组扫描。
    private static let aggCacheLock = NSLock()
    private static var aggMutationGen: UInt64 = 0
    private static var aggCacheWorld: WeakBox<JS>? = nil
    private static var aggCacheDay: Int = -1
    private static var aggCacheGen: UInt64 = 0
    private static var aggCacheMap: [String: Aggregate] = [:]

    private static func bumpCacheGen() {
        aggCacheLock.lock()
        aggMutationGen &+= 1
        aggCacheLock.unlock()
    }

    public static func clearCache() {
        aggCacheLock.lock()
        aggMutationGen &+= 1
        aggCacheWorld = nil
        aggCacheDay = -1
        aggCacheGen = 0
        aggCacheMap.removeAll(keepingCapacity: false)
        aggCacheLock.unlock()
    }

    static var currentMutationGen: UInt64 {
        aggCacheLock.lock()
        let v = aggMutationGen
        aggCacheLock.unlock()
        return v
    }

    /// v38.6.1：支持玩家与 MOD 按局自定义国家精神（持久化于 `r.regimes.customSpiritSpecs`，零跨世界静态污染）。
    public static func registerCustomSpec(_ r: JS, spec: Spec) {
        guard !r.regimes.isNull, !spec.id.isEmpty else { return }
        if r.regimes.customSpiritSpecs.isNull { r.regimes.customSpiritSpecs = .object() }
        let o = JS.object()
        o.id = JS(spec.id)
        o.name = JS(String(spec.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(22)))
        o.badge = JS(String(spec.badge.prefix(6)))
        o.category = JS(spec.category.rawValue)
        o.isNegative = JS(spec.isNegative)
        o["description"] = JS(String(spec.description.prefix(120)))
        o.attackPct = JS(max(-40.0, min(60.0, spec.attackPct)))
        o.defensePct = JS(max(-40.0, min(60.0, spec.defensePct)))
        o.speedMult = JS(max(0.65, min(1.60, spec.speedMult)))
        o.siegeMult = JS(max(0.60, min(1.80, spec.siegeMult)))
        o.fortResistMult = JS(max(0.60, min(1.80, spec.fortResistMult)))
        o.navalPct = JS(max(-40.0, min(60.0, spec.navalPct)))
        o.supplyDrainMult = JS(max(0.45, min(1.80, spec.supplyDrainMult)))
        o.enemySupplyDrainMult = JS(max(0.60, min(2.00, spec.enemySupplyDrainMult)))
        o.icMult = JS(max(0.60, min(1.80, spec.icMult)))
        o.manpowerMult = JS(max(0.60, min(2.00, spec.manpowerMult)))
        o.taxMult = JS(max(0.60, min(1.80, spec.taxMult)))
        o.moraleRecoveryDelta = JS(max(-10.0, min(15.0, spec.moraleRecoveryDelta)))
        o.moraleCap = JS(max(60.0, min(120.0, spec.moraleCap)))
        o.researchMult = JS(max(0.60, min(1.80, spec.researchMult)))
        o.surrenderResistPct = JS(max(-30.0, min(50.0, spec.surrenderResistPct)))
        o.tradeIncomeMult = JS(max(0.50, min(2.00, spec.tradeIncomeMult)))
        o.warExhaustionDecayMult = JS(max(0.50, min(2.00, spec.warExhaustionDecayMult)))
        o.diplomacyWeightPct = JS(max(-40.0, min(60.0, spec.diplomacyWeightPct)))
        o.garrisonDefensePct = JS(max(-40.0, min(60.0, spec.garrisonDefensePct)))
        o.navalSpeedMult = JS(max(0.65, min(1.60, spec.navalSpeedMult)))
        o.airAttackPct = JS(max(-40.0, min(60.0, spec.airAttackPct)))
        o.mobilizationSpeedMult = JS(max(0.55, min(1.90, spec.mobilizationSpeedMult)))
        o.stabilityMonthlyDelta = JS(max(-3.0, min(3.0, spec.stabilityMonthlyDelta)))
        o.unrestDelta = JS(max(-20.0, min(25.0, spec.unrestDelta)))
        o.attritionMult = JS(max(0.45, min(2.00, spec.attritionMult)))
        o.buildCostMult = JS(max(0.55, min(1.80, spec.buildCostMult)))
        o.spyDefensePct = JS(max(-40.0, min(60.0, spec.spyDefensePct)))
        o.coreCostMult = JS(max(0.55, min(1.80, spec.coreCostMult)))
        r.regimes.customSpiritSpecs[spec.id] = o
        bumpCacheGen()
    }

    public static func removeCustomSpec(_ r: JS, id: String) {
        guard !r.regimes.isNull, !r.regimes.customSpiritSpecs.isNull else { return }
        r.regimes.customSpiritSpecs.delete(id)
        bumpCacheGen()
    }

    public static func customSpecs(_ r: JS) -> [Spec] {
        guard !r.regimes.isNull, !r.regimes.customSpiritSpecs.isNull else { return [] }
        return r.regimes.customSpiritSpecs.objectKeys.sorted().compactMap { decodeCustomSpec(r.regimes.customSpiritSpecs[$0]) }
    }

    private static func decodeCustomSpec(_ js: JS) -> Spec? {
        guard !js.isNull, let id = js.id.optionalString, !id.isEmpty,
              let name = js.name.optionalString, !name.isEmpty else { return nil }
        return Spec(
            id: id,
            name: name,
            badge: js.badge.optionalString ?? "自",
            category: Category(rawValue: js.category.optionalString ?? "political") ?? .political,
            isNegative: js.isNegative.isTruthy,
            description: js["description"].optionalString ?? "",
            attackPct: js.attackPct.optionalNumber ?? 0,
            defensePct: js.defensePct.optionalNumber ?? 0,
            speedMult: js.speedMult.optionalNumber ?? 1.0,
            siegeMult: js.siegeMult.optionalNumber ?? 1.0,
            fortResistMult: js.fortResistMult.optionalNumber ?? 1.0,
            navalPct: js.navalPct.optionalNumber ?? 0,
            supplyDrainMult: js.supplyDrainMult.optionalNumber ?? 1.0,
            enemySupplyDrainMult: js.enemySupplyDrainMult.optionalNumber ?? 1.0,
            icMult: js.icMult.optionalNumber ?? 1.0,
            manpowerMult: js.manpowerMult.optionalNumber ?? 1.0,
            taxMult: js.taxMult.optionalNumber ?? 1.0,
            moraleRecoveryDelta: js.moraleRecoveryDelta.optionalNumber ?? 0,
            moraleCap: js.moraleCap.optionalNumber ?? 100,
            researchMult: js.researchMult.optionalNumber ?? 1.0,
            surrenderResistPct: js.surrenderResistPct.optionalNumber ?? 0,
            tradeIncomeMult: js.tradeIncomeMult.optionalNumber ?? 1.0,
            warExhaustionDecayMult: js.warExhaustionDecayMult.optionalNumber ?? 1.0,
            diplomacyWeightPct: js.diplomacyWeightPct.optionalNumber ?? 0,
            garrisonDefensePct: js.garrisonDefensePct.optionalNumber ?? 0,
            navalSpeedMult: js.navalSpeedMult.optionalNumber ?? 1.0,
            airAttackPct: js.airAttackPct.optionalNumber ?? 0,
            mobilizationSpeedMult: js.mobilizationSpeedMult.optionalNumber ?? 1.0,
            stabilityMonthlyDelta: js.stabilityMonthlyDelta.optionalNumber ?? 0,
            unrestDelta: js.unrestDelta.optionalNumber ?? 0,
            attritionMult: js.attritionMult.optionalNumber ?? 1.0,
            buildCostMult: js.buildCostMult.optionalNumber ?? 1.0,
            spyDefensePct: js.spyDefensePct.optionalNumber ?? 0,
            coreCostMult: js.coreCostMult.optionalNumber ?? 1.0
        )
    }

    /// 统一解析内置或本局自定义国家精神定义。
    public static func resolveSpec(_ r: JS, id: String) -> Spec? {
        if let builtIn = byId[id] { return builtIn }
        guard !r.regimes.isNull, !r.regimes.customSpiritSpecs.isNull else { return nil }
        return decodeCustomSpec(r.regimes.customSpiritSpecs[id])
    }

    public static func grant(_ r: JS, nationId: String, spiritId: String, durationDays: Int = 0) {
        guard !r.regimes.isNull, resolveSpec(r, id: spiritId) != nil else { return }
        if r.regimes.nationalSpirits.isNull { r.regimes.nationalSpirits = .object() }
        let nowDay = r.world.day.safeOptionalInt ?? 0
        let existing = r.regimes.nationalSpirits[nationId]
        var list: [JS] = []
        if existing.isArray {
            for item in existing.asArray {
                let sid = item.id.optionalString ?? ""
                let until = item.untilDay.safeOptionalInt ?? 0
                if sid.isEmpty || sid == spiritId { continue }
                if until > 0 && nowDay > until { continue }
                list.append(item)
            }
        }
        let entry = JS.object()
        entry.id = JS(spiritId)
        entry.grantedDay = JS(nowDay)
        entry.untilDay = JS(durationDays > 0 ? (nowDay + max(15, durationDays)) : 0)
        list.append(entry)
        if list.count > 8 { list = Array(list.suffix(8)) }
        r.regimes.nationalSpirits[nationId] = .array(list)
        bumpCacheGen()
    }

    public static func remove(_ r: JS, nationId: String, spiritId: String) {
        guard !r.regimes.isNull, !r.regimes.nationalSpirits.isNull else { return }
        let existing = r.regimes.nationalSpirits[nationId]
        guard existing.isArray else { return }
        let filtered = existing.asArray.filter { ($0.id.optionalString ?? "") != spiritId }
        r.regimes.nationalSpirits[nationId] = .array(filtered)
        bumpCacheGen()
    }

    public static func has(_ r: JS, nationId: String, spiritId: String) -> Bool {
        guard UnitKinds.enabled, !r.regimes.isNull, !r.regimes.nationalSpirits.isNull else { return false }
        let existing = r.regimes.nationalSpirits[nationId]
        guard existing.isArray else { return false }
        let nowDay = r.world.day.safeOptionalInt ?? 0
        for item in existing.asArray {
            guard item.id.optionalString == spiritId else { continue }
            let until = item.untilDay.safeOptionalInt ?? 0
            if until <= 0 || nowDay <= until { return true }
        }
        return false
    }

    public static func activeEntries(_ r: JS, nationId: String) -> [(spec: Spec, remainingDays: Int?)] {
        guard UnitKinds.enabled, !r.regimes.isNull, !r.regimes.nationalSpirits.isNull else { return [] }
        let existing = r.regimes.nationalSpirits[nationId]
        guard existing.isArray else { return [] }
        let nowDay = r.world.day.safeOptionalInt ?? 0
        var out: [(Spec, Int?)] = []
        for item in existing.asArray {
            guard let sid = item.id.optionalString, let sp = resolveSpec(r, id: sid) else { continue }
            let until = item.untilDay.safeOptionalInt ?? 0
            if until > 0 {
                if nowDay > until { continue }
                out.append((sp, max(1, until - nowDay)))
            } else {
                out.append((sp, nil))
            }
        }
        return out
    }

    /// 汇总某国当前全部有效国家精神的 12 维叠加修正（带数值安全夹紧，防极端溢出/NaN；v20.0.0 O(1) 热路径缓存）。
    public static func aggregate(_ r: JS, nationId: String) -> Aggregate {
        guard UnitKinds.enabled, !r.regimes.isNull, !r.regimes.nationalSpirits.isNull else { return .neutral }
        let nowDay = r.world.day.safeOptionalInt ?? 0
        aggCacheLock.lock()
        let curGen = aggMutationGen
        if aggCacheWorld?.ref === r && aggCacheDay == nowDay && aggCacheGen == curGen {
            if let hit = aggCacheMap[nationId] {
                aggCacheLock.unlock()
                return hit
            }
        } else {
            aggCacheWorld = WeakBox(r)
            aggCacheDay = nowDay
            aggCacheGen = curGen
            aggCacheMap.removeAll(keepingCapacity: true)
        }
        aggCacheLock.unlock()

        let entries = activeEntries(r, nationId: nationId)
        if entries.isEmpty {
            aggCacheLock.lock()
            if aggCacheWorld?.ref === r && aggCacheDay == nowDay && aggCacheGen == curGen {
                aggCacheMap[nationId] = .neutral
            }
            aggCacheLock.unlock()
            return .neutral
        }
        var agg = Aggregate()
        for (sp, _) in entries {
            agg.attackPct += sp.attackPct
            agg.defensePct += sp.defensePct
            agg.speedMult *= sp.speedMult
            agg.siegeMult *= sp.siegeMult
            agg.fortResistMult *= sp.fortResistMult
            agg.navalPct += sp.navalPct
            agg.supplyDrainMult *= sp.supplyDrainMult
            agg.enemySupplyDrainMult *= sp.enemySupplyDrainMult
            agg.icMult *= sp.icMult
            agg.manpowerMult *= sp.manpowerMult
            agg.taxMult *= sp.taxMult
            agg.moraleRecoveryDelta += sp.moraleRecoveryDelta
            agg.moraleCap = min(agg.moraleCap, sp.moraleCap)
            agg.researchMult *= sp.researchMult
            agg.surrenderResistPct += sp.surrenderResistPct
            agg.tradeIncomeMult *= sp.tradeIncomeMult
            agg.warExhaustionDecayMult *= sp.warExhaustionDecayMult
            agg.diplomacyWeightPct += sp.diplomacyWeightPct
            agg.garrisonDefensePct += sp.garrisonDefensePct
            agg.navalSpeedMult *= sp.navalSpeedMult
            agg.airAttackPct += sp.airAttackPct
            agg.mobilizationSpeedMult *= sp.mobilizationSpeedMult
            agg.stabilityMonthlyDelta += sp.stabilityMonthlyDelta
            agg.unrestDelta += sp.unrestDelta
            agg.attritionMult *= sp.attritionMult
            agg.buildCostMult *= sp.buildCostMult
            agg.spyDefensePct += sp.spyDefensePct
            agg.coreCostMult *= sp.coreCostMult
        }
        agg.attackPct = max(-55.0, min(85.0, agg.attackPct))
        agg.defensePct = max(-60.0, min(80.0, agg.defensePct))
        agg.speedMult = max(0.68, min(1.42, agg.speedMult))
        agg.siegeMult = max(0.45, min(2.60, agg.siegeMult))
        agg.fortResistMult = max(0.32, min(2.20, agg.fortResistMult))
        agg.navalPct = max(-45.0, min(75.0, agg.navalPct))
        agg.supplyDrainMult = max(0.55, min(2.20, agg.supplyDrainMult))
        agg.enemySupplyDrainMult = max(0.75, min(2.40, agg.enemySupplyDrainMult))
        agg.icMult = max(0.50, min(2.20, agg.icMult))
        agg.manpowerMult = max(0.45, min(2.20, agg.manpowerMult))
        agg.taxMult = max(0.55, min(2.00, agg.taxMult))
        agg.moraleRecoveryDelta = max(-5.0, min(6.0, agg.moraleRecoveryDelta))
        agg.moraleCap = max(45.0, min(100.0, agg.moraleCap))
        agg.researchMult = max(0.55, min(2.00, agg.researchMult))
        agg.surrenderResistPct = max(-50.0, min(90.0, agg.surrenderResistPct))
        agg.tradeIncomeMult = max(0.50, min(2.40, agg.tradeIncomeMult))
        agg.warExhaustionDecayMult = max(0.45, min(2.20, agg.warExhaustionDecayMult))
        agg.diplomacyWeightPct = max(-50.0, min(90.0, agg.diplomacyWeightPct))
        agg.garrisonDefensePct = max(-45.0, min(80.0, agg.garrisonDefensePct))
        agg.navalSpeedMult = max(0.65, min(1.60, agg.navalSpeedMult))
        agg.airAttackPct = max(-45.0, min(80.0, agg.airAttackPct))
        agg.mobilizationSpeedMult = max(0.50, min(2.20, agg.mobilizationSpeedMult))
        agg.stabilityMonthlyDelta = max(-4.0, min(4.0, agg.stabilityMonthlyDelta))
        agg.unrestDelta = max(-25.0, min(30.0, agg.unrestDelta))
        agg.attritionMult = max(0.45, min(2.20, agg.attritionMult))
        agg.buildCostMult = max(0.50, min(2.00, agg.buildCostMult))
        agg.spyDefensePct = max(-45.0, min(80.0, agg.spyDefensePct))
        agg.coreCostMult = max(0.50, min(2.00, agg.coreCostMult))
        aggCacheLock.lock()
        if aggCacheWorld?.ref === r && aggCacheDay == nowDay && aggCacheGen == curGen {
            aggCacheMap[nationId] = agg
        }
        aggCacheLock.unlock()
        return agg
    }

    public static func snapshot(_ r: JS, nationId: String) -> NationSpiritsSnapshot {
        let entries = activeEntries(r, nationId: nationId)
        let dtos = entries.map { (sp, rem) in
            ActiveSpiritDTO(
                id: sp.id,
                name: sp.name,
                badge: sp.badge,
                category: sp.category.rawValue,
                isNegative: sp.isNegative,
                description: sp.description,
                remainingDays: rem,
                tags: sp.modifierTags.map { ModifierTagDTO(text: $0.text, positive: $0.positive) }
            )
        }
        let agg = aggregate(r, nationId: nationId)
        let breakdown = buildBreakdown(entries: entries, aggregate: agg)
        return NationSpiritsSnapshot(nationId: nationId, spirits: dtos, aggregate: agg, breakdown: breakdown)
    }

    private static func buildBreakdown(entries: [(spec: Spec, remainingDays: Int?)], aggregate agg: Aggregate) -> [ModifierSourceBreakdownDTO] {
        guard !entries.isEmpty else { return [] }
        var rows: [ModifierSourceBreakdownDTO] = []

        func addPctAxis(_ id: String, _ label: String, total: Double, invertGood: Bool = false, value: (Spec) -> Double) {
            var contribs: [ModifierContributionDTO] = []
            for (sp, _) in entries {
                let v = value(sp)
                guard abs(v) >= 0.5 else { continue }
                let iv = Int(v.rounded())
                let good = invertGood ? (v < 0) : (v > 0)
                contribs.append(ModifierContributionDTO(
                    id: "\(id):\(sp.id)",
                    sourceName: sp.name,
                    badge: sp.badge,
                    valueText: "\(iv > 0 ? "+" : "")\(iv)%",
                    positive: good
                ))
            }
            guard !contribs.isEmpty else { return }
            let ti = Int(total.rounded())
            let totalGood = invertGood ? (total <= 0) : (total >= 0)
            rows.append(ModifierSourceBreakdownDTO(
                id: id,
                label: label,
                totalText: "\(ti > 0 ? "+" : "")\(ti)%",
                positive: totalGood,
                contributions: contribs
            ))
        }

        func addMultAxis(_ id: String, _ label: String, totalMult: Double, invertGood: Bool = false, value: (Spec) -> Double) {
            addPctAxis(id, label, total: (totalMult - 1.0) * 100.0, invertGood: invertGood) { (value($0) - 1.0) * 100.0 }
        }

        func formatSignedTenth(_ v: Double) -> String {
            let tenths = Int((abs(v) * 10.0).rounded())
            if tenths == 0 { return "0.0" }
            let sign = v < 0 ? "-" : "+"
            return "\(sign)\(tenths / 10).\(tenths % 10)"
        }

        func addFlatAxis(_ id: String, _ label: String, total: Double, decimals: Int = 0, invertGood: Bool = false, value: (Spec) -> Double) {
            let eps = decimals > 0 ? 0.05 : 0.5
            var contribs: [ModifierContributionDTO] = []
            for (sp, _) in entries {
                let v = value(sp)
                guard abs(v) >= eps else { continue }
                let iv = Int(v.rounded())
                let txt = decimals > 0 ? formatSignedTenth(v) : "\(iv > 0 ? "+" : "")\(iv)"
                contribs.append(ModifierContributionDTO(
                    id: "\(id):\(sp.id)",
                    sourceName: sp.name,
                    badge: sp.badge,
                    valueText: txt,
                    positive: invertGood ? (v < 0) : (v > 0)
                ))
            }
            guard !contribs.isEmpty else { return }
            let ti = Int(total.rounded())
            let totalTxt = decimals > 0 ? formatSignedTenth(total) : "\(ti > 0 ? "+" : "")\(ti)"
            rows.append(ModifierSourceBreakdownDTO(
                id: id,
                label: label,
                totalText: totalTxt,
                positive: invertGood ? (total <= 0) : (total >= 0),
                contributions: contribs
            ))
        }

        addPctAxis("attack", "陆军进攻", total: agg.attackPct, value: \.attackPct)
        addPctAxis("defense", "陆军防御", total: agg.defensePct, value: \.defensePct)
        addMultAxis("speed", "行军机动", totalMult: agg.speedMult, value: \.speedMult)
        addMultAxis("siege", "破城攻势", totalMult: agg.siegeMult, value: \.siegeMult)
        addMultAxis("fortResist", "城防韧性", totalMult: agg.fortResistMult, value: \.fortResistMult)
        addPctAxis("garrison", "驻防固守", total: agg.garrisonDefensePct, value: \.garrisonDefensePct)
        addPctAxis("naval", "海战协同", total: agg.navalPct, value: \.navalPct)
        addMultAxis("navalSpeed", "舰队航速", totalMult: agg.navalSpeedMult, value: \.navalSpeedMult)
        addPctAxis("air", "空军战力", total: agg.airAttackPct, value: \.airAttackPct)
        addMultAxis("supplyDrain", "补给消耗", totalMult: agg.supplyDrainMult, invertGood: true, value: \.supplyDrainMult)
        addMultAxis("enemySupplyDrain", "敌军断补", totalMult: agg.enemySupplyDrainMult, value: \.enemySupplyDrainMult)
        addMultAxis("attrition", "非战损耗", totalMult: agg.attritionMult, invertGood: true, value: \.attritionMult)
        addMultAxis("ic", "工业产能", totalMult: agg.icMult, value: \.icMult)
        addMultAxis("manpower", "兵员征召", totalMult: agg.manpowerMult, value: \.manpowerMult)
        addMultAxis("mobilization", "整编动员", totalMult: agg.mobilizationSpeedMult, value: \.mobilizationSpeedMult)
        addMultAxis("tax", "财政岁入", totalMult: agg.taxMult, value: \.taxMult)
        addMultAxis("trade", "商贸收入", totalMult: agg.tradeIncomeMult, value: \.tradeIncomeMult)
        addMultAxis("buildCost", "基建费用", totalMult: agg.buildCostMult, invertGood: true, value: \.buildCostMult)
        addMultAxis("research", "科研速率", totalMult: agg.researchMult, value: \.researchMult)
        addFlatAxis("moraleRec", "士气恢复", total: agg.moraleRecoveryDelta, value: \.moraleRecoveryDelta)
        let capContribs = entries.compactMap { (sp, _) -> ModifierContributionDTO? in
            guard sp.moraleCap < 99.0 else { return nil }
            return ModifierContributionDTO(
                id: "moraleCap:\(sp.id)",
                sourceName: sp.name,
                badge: sp.badge,
                valueText: "上限 \(Int(sp.moraleCap.rounded()))",
                positive: false
            )
        }
        if !capContribs.isEmpty {
            rows.append(ModifierSourceBreakdownDTO(
                id: "moraleCap",
                label: "士气上限",
                totalText: "\(Int(agg.moraleCap.rounded()))",
                positive: agg.moraleCap >= 99.0,
                contributions: capContribs
            ))
        }
        addPctAxis("surrender", "抵抗意志", total: agg.surrenderResistPct, value: \.surrenderResistPct)
        addMultAxis("warExh", "厌战消退", totalMult: agg.warExhaustionDecayMult, value: \.warExhaustionDecayMult)
        addPctAxis("diplo", "外交威望", total: agg.diplomacyWeightPct, value: \.diplomacyWeightPct)
        addFlatAxis("stability", "月度稳定", total: agg.stabilityMonthlyDelta, decimals: 1, value: \.stabilityMonthlyDelta)
        addFlatAxis("unrest", "地方动荡", total: agg.unrestDelta, invertGood: true, value: \.unrestDelta)
        addPctAxis("spyDef", "反谍戒备", total: agg.spyDefensePct, value: \.spyDefensePct)
        addMultAxis("coreCost", "同化成本", totalMult: agg.coreCostMult, invertGood: true, value: \.coreCostMult)
        return rows
    }

    // MARK: - 剧本开局史实国家精神自动挂载（与历史客观军事/政治格局严格对齐）

    public static func applyScenarioOpeningSpirits(_ r: JS, scenario: HistoricalScenario, specIdToNationId: [String: String]) {
        guard !r.regimes.isNull else { return }
        func give(_ specId: String, _ spiritId: String, days: Int = 0) {
            guard let nid = specIdToNationId[specId] else { return }
            grant(r, nationId: nid, spiritId: spiritId, durationDays: days)
        }

        switch scenario.id {
        case "china_1931":
            // 真实历史九一八开局：东北军深陷不抵抗令与关外兵力空虚，关东军倚仗南满铁道先手与近代参谋体系极速席卷东三省；
            // 国民政府初期受派系割据牵制，待七七事变与全民族抗日统一战线觉醒后再以持久战拖入华中泥潭！
            give("northeast", "spirit_non_resistance_1931", days: 220)
            give("japan", "spirit_kwantung_rail_blitz", days: 260)
            give("japan", "spirit_imperial_staff_corps", days: 0)
            give("roc", "spirit_warlord_fragmentation_1931", days: 380)
            give("cpc", "spirit_protracted_war_guerrilla", days: 0)
            give("shanxi", "spirit_fortress_homeland", days: 240)
            give("ussr_fe", "spirit_general_winter_russia", days: 0)

        case "ww2_europe_1939":
            give("germany", "spirit_wehrmacht_blitzkrieg", days: 420)
            give("poland", "spirit_poland_corridor_shock", days: 180)
            give("france", "spirit_maginot_mentality", days: 380)
            give("belgium", "spirit_benelux_unprepared", days: 240)
            give("netherlands", "spirit_benelux_unprepared", days: 240)
            give("ussr", "spirit_great_purge_aftermath", days: 480)
            give("uk", "spirit_battle_of_britain_radar", days: 0)
            give("italy", "spirit_italian_unpreparedness", days: 360)

        case "ww2_eve_1936":
            give("germany", "spirit_wehrmacht_blitzkrieg", days: 720)
            give("poland", "spirit_poland_corridor_shock", days: 420)
            give("france", "spirit_maginot_mentality", days: 900)
            give("belgium", "spirit_benelux_unprepared", days: 720)
            give("netherlands", "spirit_benelux_unprepared", days: 720)
            give("ussr", "spirit_great_purge_aftermath", days: 800)
            give("uk", "spirit_battle_of_britain_radar", days: 0)
            give("italy", "spirit_italian_unpreparedness", days: 640)

        case "ww2_asia_1941":
            give("japan", "spirit_pacific_tora_blitz", days: 210)
            give("japan", "spirit_imperial_staff_corps", days: 0)
            give("japan", "spirit_overextended_china_quagmire", days: 0)
            give("roc", "spirit_chongqing_war_capital", days: 0)
            give("roc", "spirit_united_front_1937", days: 0)
            give("yanan", "spirit_protracted_war_guerrilla", days: 0)
            give("usa_pacific", "spirit_arsenal_of_democracy", days: 0)

        case "ww1_1914":
            give("germany", "spirit_schlieffen_momentum", days: 180)
            give("france", "spirit_trench_stalemate_1914", days: 360)
            give("britain", "spirit_battle_of_britain_radar", days: 0)
            give("russia", "spirit_general_winter_russia", days: 0)

        case "napoleon_1812":
            give("france", "spirit_grande_armee_1812", days: 240)
            give("russia", "spirit_scorched_earth_1812", days: 360)
            give("russia", "spirit_general_winter_russia", days: 0)

        case "sanguo_208":
            give("caowei", "spirit_caowei_tuntian", days: 0)
            give("sunwu", "spirit_sunwu_river_navy", days: 0)
            give("liubei", "spirit_shu_han_restoration", days: 0)

        case "tang_755":
            give("tang", "spirit_tang_golden_empire", days: 0)
            give("tang", "spirit_an_shi_rebellion_shock", days: 180)

        case "song_jin_1142":
            give("nsong", "spirit_song_maritime_commerce", days: 0)
            give("jin", "spirit_jin_iron_pagoda", days: 0)

        case "sengoku_1560":
            give("oda", "spirit_oda_matchlock_revolution", days: 0)
            give("takeda", "spirit_takeda_furinkazan", days: 0)

        case "zhanguo_260bce", "warring_states", "warring_states_260":
            give("qin", "spirit_qin_shang_yang_legalism", days: 0)

        case "coldwar_1950", "cold_war_1950":
            give("usa", "spirit_cold_war_nuclear_deterrence", days: 0)
            give("ussr", "spirit_cold_war_nuclear_deterrence", days: 0)
            give("prc", "spirit_protracted_war_guerrilla", days: 0)

        case "china_1937":
            give("japan", "spirit_imperial_staff_corps", days: 0)
            give("japan", "spirit_kwantung_rail_blitz", days: 240)
            give("roc", "spirit_united_front_1937", days: 0)
            give("roc", "spirit_songhu_flesh_wall", days: 300)
            give("cpc", "spirit_protracted_war_guerrilla", days: 0)
            give("shanxi", "spirit_fortress_homeland", days: 240)

        case "liberation_1946", "china_1946":
            give("cpc_1946", "spirit_chinese_liberation_momentum", days: 0)
            give("roc_1946", "spirit_roc_hyperinflation_1946", days: 420)
            give("roc_1946", "spirit_arsenal_of_democracy", days: 240)

        case "chu_han_206bce":
            give("xichu", "spirit_chu_overlord_ferocity", days: 0)
            give("han_liu", "spirit_han_guanzhong_logistics", days: 0)

        case "sui_tang_618":
            give("tang_li", "spirit_tang_xuanjia_cavalry", days: 0)
            give("sui_remnant", "spirit_sui_grand_canal_strain", days: 360)

        case "mongol_1234":
            give("mongol", "spirit_mongol_tumen_horde", days: 0)
            give("nsong", "spirit_southern_song_river_forts", days: 0)
            give("nsong", "spirit_song_maritime_commerce", days: 0)

        case "yuan_ming_1360":
            give("zhu_ming", "spirit_hongwu_peasant_uprising", days: 0)
            give("yuan", "spirit_late_yuan_hyperinflation", days: 420)

        case "ming_qing_1644", "ming_1618":
            give("qing_1644", "spirit_manchu_eight_banners", days: 0)
            give("ming_south", "spirit_late_ming_double_front", days: 360)

        case "rome_218bce", "roman_117":
            give("rome", "spirit_roman_legion_discipline", days: 0)

        case "crusades_1187", "crusade_1099":
            give("byzantium", "spirit_byzantine_greek_fire", days: 0)
            give("jerusalem", "spirit_crusader_zeal", days: 0)
            give("ayyubid", "spirit_islamic_golden_science", days: 0)

        case "thirty_years_1618":
            give("sweden", "spirit_swedish_lion_of_north", days: 0)
            give("habsburg", "spirit_habsburg_imperial_crown", days: 0)
            give("france", "spirit_bourbon_continental_hegemony", days: 0)
            give("ottoman", "spirit_ottoman_janissary_corps", days: 0)

        case "seven_years_1756":
            give("prussia", "spirit_prussian_iron_discipline", days: 0)
            give("britain", "spirit_royal_navy_wooden_walls", days: 0)
            give("france", "spirit_bourbon_continental_hegemony", days: 0)
            give("austria", "spirit_habsburg_imperial_crown", days: 0)
            give("russia", "spirit_general_winter_russia", days: 0)

        case "victorian_1836":
            give("britain", "spirit_victorian_workshop_of_world", days: 0)
            give("qing", "spirit_qing_celestial_stagnation", days: 720)
            give("japan", "spirit_meiji_industrial_awakening", days: 0)
            give("usa", "spirit_american_manifest_destiny", days: 0)
            give("prussia", "spirit_prussian_iron_discipline", days: 0)
            give("russia", "spirit_general_winter_russia", days: 0)

        case "warlords_1920":
            give("zhili", "spirit_beiyang_new_army", days: 0)
            give("fengtian", "spirit_fengtian_arsenal", days: 0)
            give("kmt_gz", "spirit_whampoa_northern_expedition", days: 0)
            give("anhui", "spirit_warlord_clique_rivalry", days: 300)

        case "barbarossa_1941":
            give("germany", "spirit_barbarossa_operational_shock", days: 200)
            give("germany", "spirit_wehrmacht_blitzkrieg", days: 0)
            give("ussr", "spirit_red_army_border_confusion", days: 150)
            give("ussr", "spirit_general_winter_russia", days: 0)
            give("uk", "spirit_battle_of_britain_radar", days: 0)

        case "pacific_1941":
            give("japan", "spirit_kido_butai_carrier_strike", days: 220)
            give("japan", "spirit_imperial_staff_corps", days: 0)
            give("usa", "spirit_arsenal_of_democracy", days: 0)
            give("usa", "spirit_island_hopping_amphibious", days: 0)
            give("roc", "spirit_chongqing_war_capital", days: 0)

        case "europe_1944":
            give("usa", "spirit_operation_overlord_armada", days: 240)
            give("uk", "spirit_operation_overlord_armada", days: 240)
            give("ussr", "spirit_great_patriotic_awakening", days: 0)
            give("germany", "spirit_atlantic_wall_fortress", days: 0)
            give("germany", "spirit_two_front_attrition", days: 0)

        case "korean_1950":
            give("prc", "spirit_pva_winter_night_assault", days: 0)
            give("usa_un", "spirit_un_air_naval_supremacy", days: 0)
            give("ussr", "spirit_cold_war_nuclear_deterrence", days: 0)

        case "modern_2025":
            give("china", "spirit_global_supply_chain_hub", days: 0)
            give("china", "spirit_modern_information_warfare", days: 0)
            give("usa", "spirit_modern_information_warfare", days: 0)
            give("usa", "spirit_alliance_collective_shield", days: 0)
            give("russia", "spirit_energy_petro_reserve", days: 0)
            give("eu", "spirit_alliance_collective_shield", days: 0)
            give("india", "spirit_economic_boom", days: 0)

        default:
            break
        }
    }
}
