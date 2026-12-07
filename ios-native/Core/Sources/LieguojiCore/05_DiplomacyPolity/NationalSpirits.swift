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
            surrenderResistPct: Double = 0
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

        public static let neutral = Aggregate()
    }

    public struct NationSpiritsSnapshot: Codable, Sendable, Equatable {
        public let nationId: String
        public let spirits: [ActiveSpiritDTO]
        public let aggregate: Aggregate
    }

    // MARK: - 64 条史实深度国家精神词典（覆盖民国九一八、二战欧洲/亚太、一战、拿破仑、三国、盛唐、宋金、战国、春秋战国与冷战）

    public static let allSpecs: [Spec] = [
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
            surrenderResistPct: 75
        ),
        Spec(
            id: "spirit_general_winter_russia",
            name: "俄国严冬 · 焦土断供",
            badge: "冬",
            category: .logistics,
            description: "零下四十度暴风雪冻结机械润滑油与铁道补给，配合纵深焦土战略令入侵者非战斗减员暴增。",
            defensePct: 22,
            supplyDrainMult: 0.80,
            enemySupplyDrainMult: 1.85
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
            surrenderResistPct: 60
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
            researchMult: 1.28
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
            manpowerMult: 0.78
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
            taxMult: 1.22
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
            moraleRecoveryDelta: 2.0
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
            surrenderResistPct: 45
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
            surrenderResistPct: 40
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
            moraleCap: 74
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
            taxMult: 1.38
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
            surrenderResistPct: js.surrenderResistPct.optionalNumber ?? 0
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
        return NationSpiritsSnapshot(nationId: nationId, spirits: dtos, aggregate: aggregate(r, nationId: nationId))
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

        default:
            break
        }
    }
}
