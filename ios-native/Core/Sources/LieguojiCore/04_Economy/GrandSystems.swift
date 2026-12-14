import Foundation

/// v5.1.0 深度大战略扩展体系（App 规则专用，完全隔离于网页逐字节对照测试）：
/// 1. 天下奇观与国家大工程（12 座全球唯一传世奇观：选州动工、逐月修建、跨国竞建、攻占易主、真实全局光环）；
/// 2. 国家霸业使命（8 条可追踪可领赏历史目标线，终结沙盒中后期迷茫感）；
/// 3. 国家黄金盛世（60 个月全方位跃升爆发期，高潮感十足）；
/// 4. 天下雇佣兵团（6 支传世特色精锐佣兵，战时应急直募都城、自带高士气高历练投入实战）。
public enum GrandSystems {

    // MARK: - 1. 天下奇观与国家大工程（12 座传世工程）

    public struct WonderSpec: Sendable, Identifiable {
        public let id: String
        public let name: String
        public let category: String
        public let cost: Double
        public let months: Int
        public let coastalOnly: Bool
        public let effectLine: String
        public let flavor: String
        public let attack: Double
        public let defense: Double
        public let income: Double
        public let growth: Double
        public let stability: Double
        public let corruption: Double
        public let seaTransport: Int
    }

    public static let wonders: [WonderSpec] = [
        WonderSpec(id: "greatWall", name: "万里边城", category: "军事", cost: 720, months: 14, coastalOnly: false,
                   effectLine: "守御 +18% · 安定 +10 · 竣工即强化边塞城防",
                   flavor: "依山险筑雄关烽燧，锁钥万里边疆。",
                   attack: 0, defense: 18, income: 0, growth: 0, stability: 10, corruption: 0, seaTransport: 0),
        WonderSpec(id: "grandCanal", name: "通济大运河", category: "经济", cost: 680, months: 14, coastalOnly: false,
                   effectLine: "岁入 +22% · 人口年增 +3% · 全国存粮大增",
                   flavor: "贯通南北水系，千帆转漕京畿。",
                   attack: 0, defense: 0, income: 22, growth: 3.0, stability: 4, corruption: -2, seaTransport: 0),
        WonderSpec(id: "forbiddenPalace", name: "万国皇城", category: "朝政", cost: 800, months: 16, coastalOnly: false,
                   effectLine: "安定 +18 · 腐化 −12 · 攻防 +8% · 信誉 +15",
                   flavor: "重檐宏殿镇压四极，万邦来朝仰望声威。",
                   attack: 8, defense: 8, income: 6, growth: 0, stability: 18, corruption: -12, seaTransport: 0),
        WonderSpec(id: "imperialArsenal", name: "神机军器监", category: "军事", cost: 640, months: 12, coastalOnly: false,
                   effectLine: "全军进攻 +18% · 主力每月自动增历练",
                   flavor: "天下巧匠云集铸甲造炮，兵锋所指无坚不摧。",
                   attack: 18, defense: 4, income: -2, growth: 0, stability: 0, corruption: 0, seaTransport: 0),
        WonderSpec(id: "grandAcademy", name: "稷下太学宫", category: "文教", cost: 600, months: 12, coastalOnly: false,
                   effectLine: "腐化 −10 · 岁入 +12% · 安定 +8 · 科技加速",
                   flavor: "广纳海内大儒俊彦，格物致知、经世济民。",
                   attack: 0, defense: 0, income: 12, growth: 1.5, stability: 8, corruption: -10, seaTransport: 0),
        WonderSpec(id: "royalShipyard", name: "宝船大船坞", category: "海权", cost: 620, months: 12, coastalOnly: true,
                   effectLine: "跨海运力 +3 · 岁入 +14% · 进攻 +8%",
                   flavor: "巨舰楼船连舻下水，纵横大洋无远弗届。",
                   attack: 8, defense: 4, income: 14, growth: 0, stability: 0, corruption: 0, seaTransport: 3),
        WonderSpec(id: "silkExchange", name: "万邦丝路商馆", category: "经济", cost: 580, months: 10, coastalOnly: false,
                   effectLine: "全国岁入 +24% · 国际信誉 +12",
                   flavor: "汇聚东西百货金银，天下商旅莫不趋之。",
                   attack: 0, defense: 0, income: 24, growth: 1.0, stability: 2, corruption: 2, seaTransport: 0),
        WonderSpec(id: "heavenAltar", name: "圜丘圣坛", category: "文教", cost: 560, months: 10, coastalOnly: false,
                   effectLine: "安定 +16 · 守御 +10% · 每季国运 +2",
                   flavor: "祭天祈年、凝聚礼法，社稷安稳人心归附。",
                   attack: 0, defense: 10, income: 0, growth: 1.0, stability: 16, corruption: -4, seaTransport: 0),
        WonderSpec(id: "greatLighthouse", name: "沧溟大灯塔", category: "海权", cost: 520, months: 10, coastalOnly: true,
                   effectLine: "跨海运力 +2 · 岁入 +16% · 守御 +8%",
                   flavor: "巨焰彻夜照耀航道，护佑远洋商舶与水师归航。",
                   attack: 0, defense: 8, income: 16, growth: 0, stability: 4, corruption: 0, seaTransport: 2),
        WonderSpec(id: "steppeStud", name: "天马监牧场", category: "军事", cost: 540, months: 10, coastalOnly: false,
                   effectLine: "全军进攻 +14% · 人口年增 +2%",
                   flavor: "精选万里良驹广育铁骑，野战奔袭如风。",
                   attack: 14, defense: 4, income: 4, growth: 2.0, stability: 0, corruption: 0, seaTransport: 0),
        WonderSpec(id: "everNormalVault", name: "天下常平万仓", category: "经济", cost: 500, months: 9, coastalOnly: false,
                   effectLine: "人口年增 +4% · 安定 +10 · 荒年免饥",
                   flavor: "丰岁籴谷、凶年赈济，仓廪丰盈万民安居。",
                   attack: 0, defense: 4, income: 6, growth: 4.0, stability: 10, corruption: -4, seaTransport: 0),
        WonderSpec(id: "imperialObservatory", name: "观星司天监", category: "文教", cost: 560, months: 11, coastalOnly: false,
                   effectLine: "腐化 −8 · 岁入 +12% · 攻 +6% · 守 +10%",
                   flavor: "推步历象、测绘山海，开启大航海与火器新纪元。",
                   attack: 6, defense: 10, income: 12, growth: 0, stability: 6, corruption: -8, seaTransport: 0),
        // v39.1.1：新增 8 座全球史诗奇观（总计 20 座，涵盖古典、大航海、工业与近现代战略光环）
        WonderSpec(id: "colosseum", name: "罗马大斗兽场", category: "朝政", cost: 580, months: 11, coastalOnly: false,
                   effectLine: "安定 +16 · 攻防 +6% · 岁入 +8% · 民心稳固",
                   flavor: "百战角斗与凯旋盛典并举，凝结万民尚武与帝国向心力。",
                   attack: 6, defense: 6, income: 8, growth: 1.0, stability: 16, corruption: -4, seaTransport: 0),
        WonderSpec(id: "hagiaSophia", name: "圣索菲亚穹殿", category: "文教", cost: 660, months: 13, coastalOnly: false,
                   effectLine: "安定 +18 · 腐化 −10 · 守御 +10% · 信誉 +12",
                   flavor: "凌空穹顶光照两洲，千载法统与学术香火绵延不绝。",
                   attack: 0, defense: 10, income: 10, growth: 1.0, stability: 18, corruption: -10, seaTransport: 0),
        WonderSpec(id: "angkorWat", name: "吴哥圣殿水渠", category: "经济", cost: 600, months: 12, coastalOnly: false,
                   effectLine: "人口年增 +3.5% · 安定 +14 · 岁入 +12% · 存粮大增",
                   flavor: "巨型蓄水池与石砌神庙共生，热带雨林中滋养百万稻乡。",
                   attack: 0, defense: 6, income: 12, growth: 3.5, stability: 14, corruption: -4, seaTransport: 0),
        WonderSpec(id: "suezCanal", name: "苏伊士大运河", category: "海权", cost: 760, months: 15, coastalOnly: true,
                   effectLine: "岁入 +28% · 跨海运力 +3 · 攻防 +6% · 欧亚航运命脉",
                   flavor: "凿通红海与地中海地峡，万国商船与舰队免绕好望角。",
                   attack: 6, defense: 6, income: 28, growth: 1.0, stability: 4, corruption: -2, seaTransport: 3),
        WonderSpec(id: "panamaCanal", name: "巴拿马两洋运河", category: "海权", cost: 780, months: 15, coastalOnly: true,
                   effectLine: "跨海运力 +4 · 岁入 +26% · 进攻 +8% · 全球机动核心",
                   flavor: "梯级船闸跨越美洲地峡，两洋舰队瞬息转进支援全球。",
                   attack: 8, defense: 4, income: 26, growth: 0.5, stability: 4, corruption: 0, seaTransport: 4),
        WonderSpec(id: "kremlinCitadel", name: "克里姆林铁堡", category: "军事", cost: 700, months: 14, coastalOnly: false,
                   effectLine: "守御 +22% · 安定 +12 · 腐化 −6 · 全国城防加固",
                   flavor: "红墙箭楼镇守北国心腹，凛冬铁壁令强敌望而却步。",
                   attack: 6, defense: 22, income: 4, growth: 0, stability: 12, corruption: -6, seaTransport: 0),
        WonderSpec(id: "transContinentalRail", name: "横贯大陆大铁路", category: "经济", cost: 740, months: 15, coastalOnly: false,
                   effectLine: "岁入 +20% · 进攻 +12% · 守御 +8% · 人口年增 +2.5%",
                   flavor: "钢铁干线横贯万里高原与平原，兵员粮秣朝发夕至。",
                   attack: 12, defense: 8, income: 20, growth: 2.5, stability: 6, corruption: -4, seaTransport: 0),
        WonderSpec(id: "manhattanComplex", name: "曼哈顿科研总院", category: "军事", cost: 860, months: 16, coastalOnly: false,
                   effectLine: "进攻 +24% · 守御 +12% · 腐化 −6 · 全系科研跃升",
                   flavor: "汇聚天下顶尖理学家与军工实验室，以绝世科技重塑大国秩序。",
                   attack: 24, defense: 12, income: -4, growth: 0, stability: 4, corruption: -6, seaTransport: 0),
    ]

    public static let wonderById: [String: WonderSpec] = Dictionary(uniqueKeysWithValues: wonders.map { ($0.id, $0) })

    // MARK: - 2. 国家霸业使命（10 条三阶动态使命树：立基 → 兴盛 → 霸业，基于开局基线相对增长 + 最低耗时，杜绝开局白嫖）

    public struct MissionSpec: Sendable, Identifiable {
        public let id: String
        public let tier: Int       // 1 = 立基, 2 = 兴盛, 3 = 霸业
        public let minDays: Int    // 最短经过天数（180 / 365 / 730 / 1095）
        public let title: String
        public let category: String
        public let goalText: String
        public let rewardText: String

        public init(id: String, tier: Int, minDays: Int, title: String, category: String, goalText: String, rewardText: String) {
            self.id = id
            self.tier = tier
            self.minDays = minDays
            self.title = title
            self.category = category
            self.goalText = goalText
            self.rewardText = rewardText
        }
    }

    public static let missions: [MissionSpec] = [
        // 第Ⅰ阶 · 立基（至少历时 180 天）
        MissionSpec(id: "expandRealm", tier: 1, minDays: 180, title: "开疆拓土", category: "立基 · 扩张",
                    goalText: "较开局净增疆域（≥ 3 州且 ≥ 开局 22%）", rewardText: "国库 +900 金 · 国运 +10 · 全军历练 +18"),
        MissionSpec(id: "mightyArmy", tier: 1, minDays: 180, title: "整军经武", category: "立基 · 军事",
                    goalText: "扩编常备军（较开局净增 35% 或胜战 ≥ 1 场）", rewardText: "全军满士气 · 统帅武略 +6 · 国库 +600 金"),
        MissionSpec(id: "richTreasury", tier: 1, minDays: 180, title: "府库充盈", category: "立基 · 经济",
                    goalText: "国库蓄积较开局大幅充实（净增 ≥ 1,800 金）", rewardText: "腐化 −12 · 全境存粮 +30% · 国运 +8"),
        MissionSpec(id: "cleanCourt", tier: 1, minDays: 360, title: "海晏河清", category: "立基 · 内治",
                    goalText: "累计维持「腐化 < 18 且国运 ≥ 72」满 12 个月", rewardText: "四线科技各 +40 进度 · 国库 +500 金"),
        // 第Ⅱ阶 · 兴盛（至少历时 365 天）
        MissionSpec(id: "seaDominion", tier: 2, minDays: 365, title: "四海扬帆", category: "兴盛 · 海权",
                    goalText: "净增战船 ≥ 6 艘（总 ≥ 10）或净增海港 ≥ 2 处（总 ≥ 4）", rewardText: "跨海运力 +3 · 国库 +800 金 · 信誉 +10"),
        MissionSpec(id: "diplomaticLead", tier: 2, minDays: 365, title: "纵横天下", category: "兴盛 · 外交",
                    goalText: "净增盟友/附庸 ≥ 1 国且信誉 ≥ 66，或高誉结盟满 12 月", rewardText: "诸国好感 +15 · 国库 +600 金 · 国运 +8"),
        MissionSpec(id: "victoriousCampaign", tier: 2, minDays: 365, title: "百战扬威", category: "兴盛 · 军功",
                    goalText: "开局以来赢得 ≥ 2 场对外战争并净增疆域", rewardText: "全军历练 +22 · 国库 +1,000 金 · 国运 +10"),
        MissionSpec(id: "wonderBuilder", tier: 2, minDays: 365, title: "千秋伟业", category: "兴盛 · 工程",
                    goalText: "较开局新掌控至少 1 座天下奇观（新建或攻夺）", rewardText: "国库 +1,200 金 · 国际信誉 +15 · 国运 +12"),
        // 第Ⅲ阶 · 霸业（至少历时 730 / 1095 天）
        MissionSpec(id: "regionalSupremacy", tier: 3, minDays: 730, title: "雄踞一方", category: "霸业 · 争锋",
                    goalText: "疆域大拓（占天下 ≥ 14% 且净增 ≥ 45%）并胜战 ≥ 2 场", rewardText: "全军攻守历练 +25 · 信誉 +18 · 国库 +1,300 金"),
        MissionSpec(id: "worldHegemon", tier: 3, minDays: 1095, title: "天下共主", category: "霸业 · 绝顶",
                    goalText: "登顶至少 1 席世界霸主（或领土占天下 ≥ 28%）且完成 ≥ 4 项使命", rewardText: "免费开启 5 年黄金盛世 · 国库 +1,800 金"),
    ]

    // MARK: - 2B. 世界四大动态争夺霸主席位（领先第二名 ≥ 25% 持续 18 个月登顶；失势 6 个月后易主）

    public struct HegemonySeatSpec: Sendable, Identifiable {
        public let id: String          // "land" | "naval" | "economic" | "diplomatic"
        public let title: String
        public let metricLabel: String
        public let buffText: String
    }

    public static let hegemonySeats: [HegemonySeatSpec] = [
        HegemonySeatSpec(id: "land", title: "陆权霸主", metricLabel: "军力与版图", buffText: "全军攻 +10% · 守 +8%"),
        HegemonySeatSpec(id: "naval", title: "海权霸主", metricLabel: "舰队与良港", buffText: "跨海运力 +3 · 岁入 +8% · 攻 +4%"),
        HegemonySeatSpec(id: "economic", title: "财权霸主", metricLabel: "财赋与奇观", buffText: "全国岁入 +15% · 腐化 −6"),
        HegemonySeatSpec(id: "diplomatic", title: "万邦盟主", metricLabel: "宗藩与威望", buffText: "全国安定 +10 · 守 +6%"),
    ]

    public static let hegemonyLeadRatio: Double = 1.25
    public static let hegemonyClaimMonthsRequired: Int = 18
    public static let hegemonyGraceMonthsLimit: Int = 6

    public struct HegemonySeatStatus: Sendable, Identifiable {
        public let id: String
        public let title: String
        public let buffText: String
        public let holderId: String
        public let holderName: String
        public let contenderId: String
        public let contenderName: String
        public let claimMonths: Int
        public let requiredMonths: Int
        public let graceMonths: Int
        public let leadPercent: Int
        public let leaderScore: Int
        public let runnerUpScore: Int
    }

    public struct AIStrategicFocus: Sendable {
        public let expandBias: Double
        public let navyBias: Double
        public let economyBias: Double
        public let diplomacyBias: Double
    }

    // MARK: - 3. 天下雇佣兵团（6 支传世特色佣兵）

    public struct MercSpec: Sendable, Identifiable {
        public let id: String
        public let name: String
        public let unit: String
        public let troops: Int
        public let xp: Int
        public let cost: Double
        public let note: String
    }

    public static let mercenaries: [MercSpec] = [
        MercSpec(id: "xuanjia", name: "玄甲铁骑团", unit: "HeavyCavalry", troops: 4800, xp: 45, cost: 380, note: "披甲重骑 · 平原冲阵破敌如潮"),
        MercSpec(id: "swissPike", name: "瑞士长枪团", unit: "Landsknecht", troops: 5500, xp: 45, cost: 340, note: "长枪方阵 · 专克重骑与战象冲锋"),
        MercSpec(id: "venetianXbow", name: "威尼斯强弩团", unit: "Crossbow", troops: 4600, xp: 45, cost: 340, note: "强弩穿甲 · 攻守兼备压制重甲"),
        MercSpec(id: "varangian", name: "瓦良格斧卫队", unit: "Berserker", troops: 4400, xp: 55, cost: 420, note: "百战精锐 · 悍不畏死死战护国"),
        MercSpec(id: "mamlukGuard", name: "马穆鲁克近卫", unit: "Mamluk", troops: 4500, xp: 50, cost: 390, note: "铁甲马兵 · 机动凌厉长途突袭"),
        MercSpec(id: "thunderCorps", name: "神机火器营", unit: "Streltsy", troops: 4200, xp: 60, cost: 440, note: "火绳齐射 · 火力威猛破阵克城"),
    ]

    public static let mercById: [String: MercSpec] = Dictionary(uniqueKeysWithValues: mercenaries.map { ($0.id, $0) })

    // MARK: - 4. 四海探索与古迹远征（10 处传世秘境古迹，耗时 4 月探索，发掘后获永久古迹增益与宝藏）

    public struct ExpeditionSite: Sendable, Identifiable {
        public let id: String
        public let name: String
        public let regionKind: String
        public let cost: Double
        public let months: Int
        public let rewardLine: String
        public let flavor: String
        public let goldReward: Double
        public let techBranch: WorldDepth.TechBranch
        public let techPts: Int
        public let attack: Double
        public let defense: Double
        public let income: Double
        public let growth: Double
        public let stability: Double
        public let corruption: Double
        public let seaTransport: Int
    }

    public static let expeditions: [ExpeditionSite] = [
        ExpeditionSite(id: "kunlunRuins", name: "昆仑古秘境", regionKind: "峻岭", cost: 160, months: 4,
                       rewardLine: "永久攻 +5% · 守 +5% · 军备科技 +30 · 国运 +5",
                       flavor: "雪峰深处流传上古兵家石刻与玄铁炉遗址。",
                       goldReward: 220, techBranch: .military, techPts: 30, attack: 5, defense: 5, income: 0, growth: 0, stability: 2, corruption: 0, seaTransport: 0),
        ExpeditionSite(id: "penglaiIsle", name: "蓬莱海外仙洲", regionKind: "海域", cost: 160, months: 4,
                       rewardLine: "跨海运力 +1 · 永久岁入 +6% · 航海科技 +35",
                       flavor: "雾霭重洋之外隐现古航路灯塔与珍稀药林。",
                       goldReward: 280, techBranch: .naval, techPts: 35, attack: 0, defense: 0, income: 6, growth: 1.0, stability: 2, corruption: 0, seaTransport: 1),
        ExpeditionSite(id: "sunkenCapital", name: "沉没古都遗迹", regionKind: "遗迹", cost: 160, months: 4,
                       rewardLine: "宝藏 +420 金 · 永久岁入 +8% · 治政科技 +28",
                       flavor: "古河道改道掩埋的旧朝金库与石碑典章。",
                       goldReward: 420, techBranch: .statecraft, techPts: 28, attack: 0, defense: 0, income: 8, growth: 0, stability: 3, corruption: -2, seaTransport: 0),
        ExpeditionSite(id: "loulanOasis", name: "大漠楼兰古城", regionKind: "丝路", cost: 160, months: 4,
                       rewardLine: "宝藏 +380 金 · 永久岁入 +7% · 农商科技 +32",
                       flavor: "风沙下的商队故城，留存东西方失传商路秘图。",
                       goldReward: 380, techBranch: .economy, techPts: 32, attack: 0, defense: 0, income: 7, growth: 0.5, stability: 2, corruption: -1, seaTransport: 0),
        ExpeditionSite(id: "arcticTomb", name: "极北冰原古墓", regionKind: "边塞", cost: 160, months: 4,
                       rewardLine: "永久守御 +8% · 军备科技 +28 · 全军历练 +10",
                       flavor: "冻土之下埋藏远古北境战王甲胄与铁骑阵图。",
                       goldReward: 200, techBranch: .military, techPts: 28, attack: 3, defense: 8, income: 0, growth: 0, stability: 0, corruption: 0, seaTransport: 0),
        ExpeditionSite(id: "jungleTemple", name: "雨林失落神庙", regionKind: "秘林", cost: 160, months: 4,
                       rewardLine: "宝藏 +360 金 · 永久安定 +6 · 腐化 −4 · 治政 +25",
                       flavor: "密林深处的石造天文神殿，铭刻历法与治世铭文。",
                       goldReward: 360, techBranch: .statecraft, techPts: 25, attack: 0, defense: 0, income: 3, growth: 1.0, stability: 6, corruption: -4, seaTransport: 0),
        ExpeditionSite(id: "silkCanyon", name: "丝路宝藏峡谷", regionKind: "关隘", cost: 160, months: 4,
                       rewardLine: "宝藏 +460 金 · 永久岁入 +6% · 农商科技 +30",
                       flavor: "千佛石窟与商旅密道纵横，藏有历代西域珍玩。",
                       goldReward: 460, techBranch: .economy, techPts: 30, attack: 0, defense: 3, income: 6, growth: 0, stability: 0, corruption: 0, seaTransport: 0),
        ExpeditionSite(id: "spiceArchipelago", name: "远洋香料群岛", regionKind: "远洋", cost: 160, months: 4,
                       rewardLine: "跨海运力 +1 · 宝藏 +340 金 · 永久岁入 +8% · 航海 +32",
                       flavor: "季风吹拂的热带列岛，盛产万邦垂涎的珍贵香料。",
                       goldReward: 340, techBranch: .naval, techPts: 32, attack: 0, defense: 0, income: 8, growth: 0.5, stability: 0, corruption: 0, seaTransport: 1),
        ExpeditionSite(id: "warScrollCave", name: "古兵书石窟", regionKind: "名山", cost: 160, months: 4,
                       rewardLine: "永久全军进攻 +8% · 军备科技 +36 · 统帅武略 +4",
                       flavor: "绝壁石室封存失传古兵法竹简与攻城机巧图纸。",
                       goldReward: 180, techBranch: .military, techPts: 36, attack: 8, defense: 2, income: 0, growth: 0, stability: 0, corruption: 0, seaTransport: 0),
        ExpeditionSite(id: "starIronVein", name: "星陨精铁矿脉", regionKind: "奇矿", cost: 160, months: 4,
                       rewardLine: "永久攻 +6% · 守 +6% · 岁入 +4% · 军备科技 +28",
                       flavor: "天外陨铁坠落古谷，冶炼百炼钢甲锐不可当。",
                       goldReward: 260, techBranch: .military, techPts: 28, attack: 6, defense: 6, income: 4, growth: 0, stability: 0, corruption: 0, seaTransport: 0),
    ]

    public static let expeditionById: [String: ExpeditionSite] = Dictionary(uniqueKeysWithValues: expeditions.map { ($0.id, $0) })

    // MARK: - 存储初始化与实时收益查询

    private static func ensureStore(_ r: JS) {
        Regimes.enable(r)
        if r.regimes.wonders.isNull { r.regimes.wonders = JS.object() }
        if r.regimes.goldenAge.isNull { r.regimes.goldenAge = JS.object() }
        if r.regimes.missions.isNull { r.regimes.missions = JS.object() }
        if r.regimes.mercCooldown.isNull { r.regimes.mercCooldown = JS.object() }
        if r.regimes.expeditions.isNull { r.regimes.expeditions = JS.object() }
        if r.regimes.hegemonyBaseline.isNull { r.regimes.hegemonyBaseline = JS.object() }
        if r.regimes.hegemonies.isNull { r.regimes.hegemonies = JS.object() }
        if r.regimes.warsWon.isNull { r.regimes.warsWon = JS.object() }
        if r.regimes.missionStreaks.isNull { r.regimes.missionStreaks = JS.object() }
    }

    private static func countAllyLinks(_ r: JS, nationId: String) -> Int {
        var links = 0
        if !r.alliances.isNull, !r.alliances.records.isNull, let al = Vassals.allianceOf(r, nationId) {
            links += max(0, al.members.length - 1)
        }
        if !r.vassals.isNull, !r.vassals.records.isNull {
            for rec in r.vassals.records.asArray where rec.endedTick.isNull && rec.overlordId.optionalString == nationId {
                links += 1
            }
        }
        return links
    }

    /// 捕获开局（或新立国当日）各国实力基线，保证任何大国与新立国均无法在首日白嫖霸业奖励。
    public static func captureBaselineIfNeeded(_ r: JS, singleNationId: String? = nil) {
        guard !r.regimes.isNull else { return }
        if r.regimes.hegemonyBaseline.isNull { r.regimes.hegemonyBaseline = JS.object() }
        let bl = r.regimes.hegemonyBaseline
        let nowDay = r.world.day.safeOptionalInt ?? 0
        let provinces = r.world.provinces.asArray
        if bl.worldProvs.isNull {
            bl.worldProvs = JS(max(1, provinces.count))
            bl.worldStartDay = JS(nowDay)
        }
        if bl.nations.isNull { bl.nations = JS.object() }
        let targets: [String]
        if let single = singleNationId {
            guard bl.nations[single].isNull else { return }
            targets = [single]
        } else {
            let missing = r.world.nations.asArray.map(\.id.asString).filter { bl.nations[$0].isNull }
            guard !missing.isEmpty else { return }
            targets = missing
        }
        var provCount = [String: Int]()
        for p in provinces {
            if let c = p.controller.optionalString, !c.isEmpty { provCount[c, default: 0] += 1 }
        }
        var troopsBy = [String: Int]()
        var armiesBy = [String: Int]()
        for a in r.world.armies.asArray where a.troops.asNumber > 0 && a.status.asString != "destroyed" {
            if let nid = a.nationId.optionalString {
                troopsBy[nid, default: 0] += max(0, a.troops.asInt)
                armiesBy[nid, default: 0] += 1
            }
        }
        var shipsBy = [String: Int]()
        for fl in Naval.fleets(r) where fl.status.asString != "lost" {
            if let nid = fl.nationId.optionalString {
                shipsBy[nid, default: 0] += max(0, fl.ships.asInt)
            }
        }
        for nid in targets {
            let row = JS.object()
            row.startDay = JS(nowDay)
            row.provs = JS(provCount[nid] ?? 0)
            row.troops = JS(troopsBy[nid] ?? 0)
            row.armies = JS(armiesBy[nid] ?? 0)
            row.ships = JS(shipsBy[nid] ?? 0)
            row.ports = JS(MaritimeWarfare.unblockedFriendlyPortIndices(r, nation: nid).count)
            let g = Int(safeFinite(r.finance.nations[nid].gold.optionalNumber, fallback: 0).rounded())
            row.gold = JS(max(0, g))
            row.allies = JS(countAllyLinks(r, nationId: nid))
            row.wonders = JS(controlledWonders(r, nationId: nid).count)
            bl.nations[nid] = row
        }
    }

    /// 返回指定国家当前持有的世界霸主席位 ID 列表。
    public static func heldHegemonySeats(_ r: JS, nationId: String) -> [String] {
        guard !r.regimes.isNull, !r.regimes.hegemonies.isNull else { return [] }
        var out = [String]()
        for seat in hegemonySeats {
            let row = r.regimes.hegemonies[seat.id]
            if !row.isNull && row.holderId.optionalString == nationId {
                out.append(seat.id)
            }
        }
        return out
    }

    /// 每月全图统一评估一次四大世界霸主席位（领先第二名 ≥ 25% 持续 18 个月登顶；失势 6 个月后摘冠）。
    public static func evaluateWorldHegemonies(_ r: JS, monthKey: Int) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return }
        ensureStore(r)
        let store = r.regimes.hegemonies
        if let prev = store.lastMonthKey.safeOptionalInt, prev == monthKey { return }
        store.lastMonthKey = JS(monthKey)

        let provinces = r.world.provinces.asArray
        var provCount = [String: Int]()
        for p in provinces {
            if let c = p.controller.optionalString, !c.isEmpty { provCount[c, default: 0] += 1 }
        }
        var popByNation = [String: Double]()
        if !r.world.statecraft.isNull, !r.world.statecraft.provinces.isNull {
            var ctrlByPid = [String: String](minimumCapacity: provinces.count)
            for p in provinces { ctrlByPid[p.id.asString] = p.controller.optionalString ?? "" }
            for sp in r.world.statecraft.provinces.asArray {
                let pid = sp.provinceId.optionalString ?? ""
                if let c = ctrlByPid[pid], !c.isEmpty {
                    popByNation[c, default: 0] += max(0, sp.population.optionalNumber ?? 0)
                }
            }
        }
        var troopsBy = [String: Int]()
        for a in r.world.armies.asArray where a.troops.asNumber > 0 && a.status.asString != "destroyed" {
            if let nid = a.nationId.optionalString { troopsBy[nid, default: 0] += max(0, a.troops.asInt) }
        }
        var shipsBy = [String: Int]()
        for fl in Naval.fleets(r) where fl.status.asString != "lost" {
            if let nid = fl.nationId.optionalString { shipsBy[nid, default: 0] += max(0, fl.ships.asInt) }
        }
        var friendlyPortsBy = [String: Int]()
        var enemyOccPortsBy = [String: Int]()
        if !r.portControl.isNull, !r.portControl.ports.isNull {
            for (_, pc) in r.portControl.ports.objectEntries {
                let land = pc.landOwnerId.optionalString ?? ""
                let occ = pc.occupierId.optionalString ?? land
                if !occ.isEmpty {
                    if occ == land { friendlyPortsBy[occ, default: 0] += 1 }
                    else { enemyOccPortsBy[occ, default: 0] += 1 }
                }
            }
        }
        var vassalsBy = [String: Int]()
        if !r.vassals.isNull, !r.vassals.records.isNull {
            for rec in r.vassals.records.asArray where rec.endedTick.isNull {
                if let l = rec.overlordId.optionalString, !l.isEmpty { vassalsBy[l, default: 0] += 1 }
            }
        }
        var allyPeersBy = [String: Int]()
        if !r.alliances.isNull, !r.alliances.records.isNull {
            for al in r.alliances.records.asArray where al.endedTick.isNull {
                let cnt = max(0, al.members.length - 1)
                for m in al.members.asArray {
                    if let nid = m.optionalString { allyPeersBy[nid, default: 0] = max(allyPeersBy[nid] ?? 0, cnt) }
                }
            }
        }

        var nameById = [String: String]()
        var aliveIds = [String]()
        for n in r.world.nations.asArray {
            let nid = n.id.asString
            nameById[nid] = n.name.asString
            if (provCount[nid] ?? 0) > 0 && !Regimes.isBlank(r, nid) { aliveIds.append(nid) }
        }
        guard aliveIds.count >= 2 else { return }

        var landScores = [(String, Double)]()
        var navalScores = [(String, Double)]()
        var econScores = [(String, Double)]()
        var diploScores = [(String, Double)]()

        for nid in aliveIds {
            let pCnt = provCount[nid] ?? 0
            let tr = troopsBy[nid] ?? 0
            let won = r.regimes.warsWon[nid].safeOptionalInt ?? 0
            let sh = shipsBy[nid] ?? 0
            let fp = friendlyPortsBy[nid] ?? 0
            let ep = enemyOccPortsBy[nid] ?? 0
            let gold = max(0, safeFinite(r.finance.nations[nid].gold.optionalNumber, fallback: 0))
            let inc = max(0, safeFinite(r.finance.nations[nid].income.optionalNumber ?? r.finance.nations[nid].lastIncome.optionalNumber, fallback: 0))
            let pop = popByNation[nid] ?? 0
            let wCnt = controlledWonders(r, nationId: nid).count
            let vas = vassalsBy[nid] ?? 0
            let alp = allyPeersBy[nid] ?? 0
            let rep = Double(WorldDepth.reputation(r, nation: nid))

            landScores.append((nid, Double(tr) + Double(pCnt) * 2800.0 + Double(won) * 15000.0))
            let navFloorOk = sh >= 8
            navalScores.append((nid, navFloorOk ? (Double(sh) * 1200.0 + Double(fp) * 2200.0 + Double(ep) * 3000.0) : Double(sh) * 400.0))
            econScores.append((nid, gold + inc * 24.0 + pop * 0.004 + Double(wCnt) * 4000.0))
            let dipFloorOk = vas >= 1 || alp >= 2
            diploScores.append((nid, dipFloorOk ? (Double(vas) * 5000.0 + Double(alp) * 2500.0 + rep * 100.0 + Double(won) * 1500.0) : rep * 40.0))
        }

        let rankedBySeat: [(HegemonySeatSpec, [(String, Double)], (String) -> Bool)] = [
            (hegemonySeats[0], landScores, { (provCount[$0] ?? 0) >= 6 }),
            (hegemonySeats[1], navalScores, { (shipsBy[$0] ?? 0) >= 8 }),
            (hegemonySeats[2], econScores, { (provCount[$0] ?? 0) >= 4 }),
            (hegemonySeats[3], diploScores, { (vassalsBy[$0] ?? 0) >= 1 || (allyPeersBy[$0] ?? 0) >= 2 }),
        ]

        for (spec, rawScores, meetsFloor) in rankedBySeat {
            let sorted = rawScores.sorted { a, b in abs(a.1 - b.1) > 1e-6 ? a.1 > b.1 : Collate.less(a.0, b.0) }
            guard let top = sorted.first else { continue }
            let secondScore = sorted.count >= 2 ? sorted[1].1 : 0.0
            let qualifiedLead = top.1 > 0 && meetsFloor(top.0) && (secondScore <= 0 || top.1 >= secondScore * hegemonyLeadRatio)
            let leadPct = secondScore > 1 ? Int((((top.1 / secondScore) - 1.0) * 100.0).rounded()) : (top.1 > 0 ? 100 : 0)

            let row = store[spec.id].isNull ? JS.object() : store[spec.id]
            var holder = row.holderId.optionalString ?? ""
            var contender = row.contenderId.optionalString ?? ""
            var claimM = row.claimMonths.safeOptionalInt ?? 0
            var graceM = row.graceMonths.safeOptionalInt ?? 0

            if !holder.isEmpty && (provCount[holder] ?? 0) == 0 {
                let hName = nameById[holder] ?? holder
                _ = People.announce(r, kind: "culture", text: "\(hName)失去「\(spec.title)」席位",
                                    reason: "旧霸主覆灭，天下「\(spec.title)」虚席以待群雄逐鹿。", nations: [holder], province: nil)
                holder = ""; graceM = 0
            }

            if !holder.isEmpty {
                let holderAliveAndTop = (top.0 == holder && meetsFloor(holder) && (secondScore <= 0 || top.1 >= secondScore * 1.05))
                if holderAliveAndTop {
                    graceM = 0
                } else {
                    graceM += 1
                    if graceM >= hegemonyGraceMonthsLimit {
                        let hName = nameById[holder] ?? holder
                        _ = People.announce(r, kind: "culture", text: "\(hName)失落「\(spec.title)」霸权！",
                                            reason: "连续 \(hegemonyGraceMonthsLimit) 个月未能守住领先优势，\(spec.title)席位重归群雄竞逐。", nations: [holder], province: nil)
                        holder = ""; graceM = 0; contender = ""; claimM = 0
                    }
                }
            }

            if holder.isEmpty {
                if qualifiedLead {
                    if contender == top.0 {
                        claimM += 1
                    } else {
                        contender = top.0
                        claimM = 1
                    }
                    if claimM >= hegemonyClaimMonthsRequired {
                        holder = top.0
                        contender = ""
                        claimM = hegemonyClaimMonthsRequired
                        graceM = 0
                        let hName = nameById[holder] ?? holder
                        _ = People.announce(r, kind: "culture", text: "\(hName)加冕天下「\(spec.title)」！",
                                            reason: "连续 \(hegemonyClaimMonthsRequired) 个月在\(spec.metricLabel)领先次席 ≥ 25%，荣膺世界霸主席位（\(spec.buffText)）。",
                                            nations: [holder], province: nil)
                    }
                } else {
                    if contender == top.0 && claimM > 0 {
                        claimM = max(0, claimM - 1)
                    } else {
                        contender = top.0
                        claimM = 0
                    }
                }
            } else {
                contender = top.0
            }

            row.holderId = JS(holder)
            row.contenderId = JS(contender)
            row.claimMonths = JS(claimM)
            row.graceMonths = JS(graceM)
            row.leadPercent = JS(max(0, leadPct))
            row.leaderScore = JS(Int(top.1.rounded()))
            row.runnerUpScore = JS(Int(secondScore.rounded()))
            store[spec.id] = row
        }
    }

    public static func hegemonyStatuses(_ r: JS) -> [HegemonySeatStatus] {
        var nameById = [String: String]()
        for n in r.world.nations.asArray { nameById[n.id.asString] = n.name.asString }
        let store = (!r.regimes.isNull && !r.regimes.hegemonies.isNull) ? r.regimes.hegemonies : .null
        return hegemonySeats.map { spec in
            let row = store.isNull ? .null : store[spec.id]
            let hid = row.holderId.optionalString ?? ""
            let cid = row.contenderId.optionalString ?? ""
            return HegemonySeatStatus(
                id: spec.id,
                title: spec.title,
                buffText: spec.buffText,
                holderId: hid,
                holderName: hid.isEmpty ? "" : (nameById[hid] ?? hid),
                contenderId: cid,
                contenderName: cid.isEmpty ? "" : (nameById[cid] ?? cid),
                claimMonths: row.claimMonths.safeOptionalInt ?? 0,
                requiredMonths: hegemonyClaimMonthsRequired,
                graceMonths: row.graceMonths.safeOptionalInt ?? 0,
                leadPercent: row.leadPercent.safeOptionalInt ?? 0,
                leaderScore: row.leaderScore.safeOptionalInt ?? 0,
                runnerUpScore: row.runnerUpScore.safeOptionalInt ?? 0
            )
        }
    }

    /// 供 AI 读取的战略倾向权重（驱动 AI 主动朝最接近达成的霸业与世界席位发力）。
    public static func aiStrategicFocus(_ r: JS, nationId: String) -> AIStrategicFocus {
        let list = evaluateMissions(r, nationId: nationId).filter { !$0.claimed }
        var exp = 1.0, nav = 1.0, eco = 1.0, dip = 1.0
        for mp in list {
            let ratio = Double(mp.current) / Double(max(1, mp.target))
            let boost = ratio >= 0.55 ? 0.28 : 0.10
            switch mp.spec.id {
            case "expandRealm", "victoriousCampaign", "regionalSupremacy", "worldHegemon": exp += boost
            case "seaDominion": nav += boost * 1.4
            case "richTreasury", "cleanCourt", "wonderBuilder": eco += boost
            case "diplomaticLead": dip += boost * 1.3
            default: break
            }
        }
        return AIStrategicFocus(expandBias: min(1.8, exp), navyBias: min(1.8, nav), economyBias: min(1.8, eco), diplomacyBias: min(1.8, dip))
    }

    public static func elapsedDaysSinceBaseline(_ r: JS, nationId: String) -> Int {
        let nowDay = r.world.day.safeOptionalInt ?? 0
        guard !r.regimes.isNull, !r.regimes.hegemonyBaseline.isNull else { return 0 }
        let bl = r.regimes.hegemonyBaseline
        let start = bl.nations[nationId].startDay.safeOptionalInt ?? bl.worldStartDay.safeOptionalInt ?? nowDay
        return max(0, nowDay - start)
    }

    public static func isGoldenAgeEligible(_ r: JS, nationId: String, destiny: Int, claimed: Int, wonders: Int) -> Bool {
        let elapsed = elapsedDaysSinceBaseline(r, nationId: nationId)
        let seats = heldHegemonySeats(r, nationId: nationId).count
        return (destiny >= 74 && elapsed >= 180) || claimed >= 2 || wonders >= 1 || seats >= 1
    }

    /// 确定性锚定每个探索古迹对应的世界州郡索引（让每个世界都有可定位的真实地理奇遇）。
    public static func anchorProvinceIndex(_ r: JS, siteId: String) -> Int {
        let count = r.world.provinces.length
        guard count > 0 else { return -1 }
        let seed = r.world.custom.seed.optionalString ?? "world"
        return Int(Opening.hash("\(seed)|expedition|\(siteId)") % UInt32(count))
    }

    public static func discoveredExpeditions(_ r: JS, nationId: String) -> [ExpeditionSite] {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy, !r.regimes.expeditions.isNull else { return [] }
        var out = [ExpeditionSite]()
        for (sid, row) in r.regimes.expeditions.objectEntries {
            guard row.status.optionalString == "done",
                  row.discovererId.optionalString == nationId,
                  let spec = expeditionById[sid] else { continue }
            out.append(spec)
        }
        return out
    }

    /// 列出当前由指定国家实际控制（按奇观所在州郡的实时 controller 判定，攻陷敌州即可夺取奇观！）的已竣工奇观。
    public static func controlledWonders(_ r: JS, nationId: String) -> [WonderSpec] {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy, !r.regimes.wonders.isNull else { return [] }
        lazy var controllerByPid: [String: String] = {
            if let index = Regimes.currentMonthIndex, index.matches(r) { return index.ownerByPid }
            let provinces = r.world.provinces.asArray
            var map = [String: String](minimumCapacity: provinces.count)
            for province in provinces { map[province.fieldString("id")] = province.optFieldString("controller") ?? "" }
            return map
        }()
        var out = [WonderSpec]()
        for (wid, row) in r.regimes.wonders.objectEntries {
            guard row.status.optionalString == "done",
                  let pid = row.provinceId.optionalString,
                  controllerByPid[pid] == nationId,
                  let spec = wonderById[wid] else { continue }
            out.append(spec)
        }
        return out
    }

    public static func goldenAgeRemaining(_ r: JS, nationId: String) -> Int {
        guard UnitKinds.enabled, !r.regimes.isNull, !r.regimes.goldenAge.isNull else { return 0 }
        let row = r.regimes.goldenAge[nationId]
        guard !row.isNull else { return 0 }
        let untilM = row.untilMonth.safeOptionalInt ?? 0
        let nowM = r.regimes.month.safeOptionalInt ?? 0
        return max(0, untilM - nowM)
    }

    public static func goldenAgeCooldownRemaining(_ r: JS, nationId: String) -> Int {
        guard UnitKinds.enabled, !r.regimes.isNull, !r.regimes.goldenAge.isNull else { return 0 }
        let row = r.regimes.goldenAge[nationId]
        guard !row.isNull else { return 0 }
        let cdM = row.cooldownUntilMonth.safeOptionalInt ?? 0
        let nowM = r.regimes.month.safeOptionalInt ?? 0
        return max(0, cdM - nowM)
    }

    /// 汇总该国当前所有实控奇观 + 黄金盛世带来的真实 Leverage 国家加成（直接接入 Regimes.computeLeverage）。
    public static func leverageBonus(_ r: JS, nationId: String) -> Regimes.Leverage {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return Regimes.Leverage() }
        var l = Regimes.Leverage()
        for w in controlledWonders(r, nationId: nationId) {
            l.attack += w.attack
            l.defense += w.defense
            l.income += w.income
            l.growth += w.growth
            l.stability += w.stability
            l.corruption += w.corruption
        }
        for e in discoveredExpeditions(r, nationId: nationId) {
            l.attack += e.attack
            l.defense += e.defense
            l.income += e.income
            l.growth += e.growth
            l.stability += e.stability
            l.corruption += e.corruption
        }
        if goldenAgeRemaining(r, nationId: nationId) > 0 {
            l.attack += 16
            l.defense += 14
            l.income += 25
            l.growth += 3.0
            l.stability += 15
            l.corruption -= 10
        }
        for seat in heldHegemonySeats(r, nationId: nationId) {
            switch seat {
            case "land":
                l.attack += 10; l.defense += 8
            case "naval":
                l.attack += 4; l.income += 8
            case "economic":
                l.income += 15; l.corruption -= 6
            case "diplomatic":
                l.defense += 6; l.stability += 10
            default: break
            }
        }
        return l
    }

    /// 奇观、远洋探索与海权霸主席位带来的额外跨海运力加成。
    public static func seaTransportBonus(_ r: JS, nation: String) -> Int {
        let seatBonus = heldHegemonySeats(r, nationId: nation).contains("naval") ? 3 : 0
        return controlledWonders(r, nationId: nation).reduce(0) { $0 + $1.seaTransport }
            + discoveredExpeditions(r, nationId: nation).reduce(0) { $0 + $1.seaTransport }
            + seatBonus
    }

    // MARK: - 霸业使命进度评估

    public struct MissionProgress: Sendable {
        public let spec: MissionSpec
        public let current: Int
        public let target: Int
        public let done: Bool
        public let claimed: Bool
        public let statusLine: String
    }

    @inline(__always)
    fileprivate static func safeFinite(_ value: Double?, fallback: Double = 0) -> Double {
        guard let v = value, v.isFinite else { return fallback }
        return v
    }

    private static func localizedMissionTitle(_ base: MissionSpec, era: HistoricalEra, nationName: String) -> String {
        let isChina = nationName.contains("中华") || nationName.contains("国民") || nationName.contains("中共") || nationName.contains("汉") || nationName.contains("唐") || nationName.contains("宋") || nationName.contains("明") || nationName.contains("清") || nationName.contains("秦")
        let isJapan = nationName.contains("日本") || nationName.contains("幕府") || nationName.contains("织田") || nationName.contains("德川")
        switch (base.id, era) {
        case ("expandRealm", .ww2) where isChina: return "收复失地"
        case ("mightyArmy", .ww2) where isChina: return "抗战建军"
        case ("regionalSupremacy", .ww2) where isChina: return "山河重光"
        case ("worldHegemon", .ww2) where isChina: return "复兴中华"
        case ("expandRealm", .ww2) where isJapan: return "经略东亚"
        case ("seaDominion", .ww2) where isJapan: return "联合舰队"
        case ("mightyArmy", .ww2): return "钢铁洪流"
        case ("mightyArmy", .modern): return "强军重器"
        case ("mightyArmy", .antiquity), ("mightyArmy", .medieval): return "虎狼之师"
        case ("seaDominion", .gunpowder): return "远洋拓海"
        case ("seaDominion", .ww1), ("seaDominion", .ww2), ("seaDominion", .modern): return "远洋制海"
        case ("regionalSupremacy", .antiquity) where isChina, ("regionalSupremacy", .medieval) where isChina: return "问鼎中原"
        case ("regionalSupremacy", .ww2), ("regionalSupremacy", .ww1): return "列强争锋"
        default: return base.title
        }
    }

    public static func evaluateMissions(_ r: JS, nationId: String) -> [MissionProgress] {
        captureBaselineIfNeeded(r, singleNationId: nationId)

        let myProvs: Int
        let top2Threshold: Int
        let myArmyCount: Int
        let totalTroops: Int
        let ships: Int
        let ports: Int
        let myWonders: Int
        let worldProvs = max(1, r.regimes.hegemonyBaseline.worldProvs.safeOptionalInt ?? r.world.provinces.length)

        if let cache = SovereignAI.activeCache(r) {
            myProvs = cache.provinceCountByNation[nationId] ?? 0
            top2Threshold = cache.top2ProvinceThreshold
            let myArmies = Regimes.monthArmies(r, nationId)
            myArmyCount = myArmies.count
            totalTroops = cache.troopsByNation[nationId] ?? myArmies.reduce(0) { $0 + $1.troops.asInt }
            ships = cache.shipsByNation[nationId] ?? 0
            ports = cache.portsByNation[nationId]?.count ?? 0
            myWonders = cache.wondersOwnedByNation[nationId] ?? 0
        } else {
            let provinces = r.world.provinces.asArray
            var provCountByNation = [String: Int]()
            for p in provinces {
                if let c = p.controller.optionalString, !c.isEmpty { provCountByNation[c, default: 0] += 1 }
            }
            myProvs = provCountByNation[nationId] ?? 0
            let sortedCounts = provCountByNation.values.sorted(by: >)
            top2Threshold = sortedCounts.count >= 2 ? sortedCounts[1] : (sortedCounts.first ?? 1)

            let myArmies = r.world.armies.asArray.filter { $0.nationId.optionalString == nationId && $0.troops.asNumber > 0 && $0.status.asString != "destroyed" }
            myArmyCount = myArmies.count
            totalTroops = myArmies.reduce(0) { $0 + $1.troops.asInt }
            ships = Naval.fleets(r).filter { $0.nationId.optionalString == nationId && $0.status.asString != "lost" }.reduce(0) { $0 + max(0, $1.ships.asInt) }
            ports = MaritimeWarfare.unblockedFriendlyPortIndices(r, nation: nationId).count
            myWonders = controlledWonders(r, nationId: nationId).count
        }

        let allyLinks = countAllyLinks(r, nationId: nationId)
        let gold = Int(safeFinite(r.finance.nations[nationId].gold.optionalNumber, fallback: 0).rounded())
        let corrupt = Int(safeFinite(Finance.corruption(r, nationId), fallback: 0).rounded())
        let destiny = Int(safeFinite(r.destiny.nations[nationId].destiny.optionalNumber, fallback: 50).rounded())
        let rep = WorldDepth.reputation(r, nation: nationId)
        let warsWon = (!r.regimes.isNull && !r.regimes.warsWon.isNull) ? (r.regimes.warsWon[nationId].safeOptionalInt ?? 0) : 0
        let heldSeats = heldHegemonySeats(r, nationId: nationId).count

        let blRow = (!r.regimes.isNull && !r.regimes.hegemonyBaseline.isNull && !r.regimes.hegemonyBaseline.nations.isNull)
            ? r.regimes.hegemonyBaseline.nations[nationId] : .null
        let p0 = blRow.provs.safeOptionalInt ?? myProvs
        let t0 = blRow.troops.safeOptionalInt ?? totalTroops
        let s0 = blRow.ships.safeOptionalInt ?? ships
        let h0 = blRow.ports.safeOptionalInt ?? ports
        let g0 = blRow.gold.safeOptionalInt ?? max(0, gold)
        let al0 = blRow.allies.safeOptionalInt ?? allyLinks
        let w0 = blRow.wonders.safeOptionalInt ?? myWonders
        let elapsed = elapsedDaysSinceBaseline(r, nationId: nationId)

        let streakRow = (!r.regimes.isNull && !r.regimes.missionStreaks.isNull) ? r.regimes.missionStreaks[nationId] : .null
        let cleanMonths = streakRow.cleanMonths.safeOptionalInt ?? 0
        let highRepMonths = streakRow.highRepMonths.safeOptionalInt ?? 0

        let claimedObj = (!r.regimes.isNull && !r.regimes.missions.isNull) ? r.regimes.missions[nationId] : .null
        var claimedSoFar = 0
        if !claimedObj.isNull {
            for m in missions where claimedObj[m.id].isTruthy { claimedSoFar += 1 }
        }

        let era = HistoricalEra.current(r)
        let nationName = r.world.nations.asArray.first { $0.id.asString == nationId }?.name.optionalString ?? ""

        func dayHint(_ minD: Int) -> String {
            elapsed >= minD ? "" : " · 尚需 \(minD - elapsed) 天"
        }

        return missions.map { raw in
            let isClaimed = !claimedObj.isNull && claimedObj[raw.id].isTruthy
            let timeReady = elapsed >= raw.minDays
            let title = localizedMissionTitle(raw, era: era, nationName: nationName)

            func makeSpec(goal: String) -> MissionSpec {
                MissionSpec(id: raw.id, tier: raw.tier, minDays: raw.minDays, title: title, category: raw.category, goalText: goal, rewardText: raw.rewardText)
            }

            switch raw.id {
            case "expandRealm":
                let needGain = max(3, Int((Double(p0) * 0.22).rounded(.up)))
                let targetP = min(worldProvs, p0 + needGain)
                let gained = max(0, myProvs - p0)
                let effectiveNeed = max(1, targetP - p0)
                let ok = timeReady && myProvs >= targetP
                let goal = "实控达 \(targetP) 州（较开局 \(p0) 州净增 \(effectiveNeed) 州，满 \(raw.minDays) 天）"
                let line = "净增 \(gained)/\(effectiveNeed) 州（现 \(myProvs)）\(dayHint(raw.minDays))"
                return MissionProgress(spec: makeSpec(goal: goal), current: min(effectiveNeed, gained), target: effectiveNeed, done: ok, claimed: isClaimed, statusLine: line)

            case "mightyArmy":
                let troopGain = max(12_000, Int((Double(t0) * 0.35).rounded(.up)))
                let targetT = max(35_000, t0 + troopGain)
                let cond = totalTroops >= targetT || warsWon >= 1
                let ok = timeReady && cond
                let curPct = cond ? 100 : min(99, max(0, (totalTroops - t0) * 100 / max(1, targetT - t0)))
                let goal = "现役兵力达 \(targetT / 1000)k（或胜战 ≥ 1 场），满 \(raw.minDays) 天"
                let line = "兵力 \(totalTroops / 1000)k/\(targetT / 1000)k · \(myArmyCount) 军 · 胜 \(warsWon) 战\(dayHint(raw.minDays))"
                return MissionProgress(spec: makeSpec(goal: goal), current: curPct, target: 100, done: ok, claimed: isClaimed, statusLine: line)

            case "richTreasury":
                let targetG = max(3200, max(g0 + 1800, Int((Double(g0) * 1.65).rounded(.up))))
                let gained = max(0, gold - g0)
                let need = max(1, targetG - g0)
                let ok = timeReady && gold >= targetG
                let goal = "国库积蓄达 \(targetG) 金（较开局 \(g0) 金净增 \(need) 金，满 \(raw.minDays) 天）"
                let line = "国库 \(gold) / \(targetG) 金\(dayHint(raw.minDays))"
                return MissionProgress(spec: makeSpec(goal: goal), current: min(need, gained), target: need, done: ok, claimed: isClaimed, statusLine: line)

            case "cleanCourt":
                let ok = cleanMonths >= 12
                let goal = "维持腐化 < 18 且国运 ≥ 72 累计满 12 个月"
                let line = "已维持 \(cleanMonths)/12 月（腐 \(corrupt) · 运 \(destiny)）"
                return MissionProgress(spec: makeSpec(goal: goal), current: min(12, cleanMonths), target: 12, done: ok, claimed: isClaimed, statusLine: line)

            case "seaDominion":
                let needShips = max(10, s0 + max(6, Int((Double(s0) * 0.40).rounded(.up))))
                let needPorts = max(4, h0 + max(2, Int((Double(h0) * 0.30).rounded(.up))))
                let cond = ships >= needShips || ports >= needPorts
                let ok = timeReady && cond
                let sPct = max(0, (ships - s0) * 100 / max(1, needShips - s0))
                let hPct = max(0, (ports - h0) * 100 / max(1, needPorts - h0))
                let curPct = cond ? 100 : min(99, max(sPct, hPct))
                let goal = "战船达 \(needShips) 艘或良港达 \(needPorts) 处（满 1 年）"
                let line = "船 \(ships)/\(needShips) · 港 \(ports)/\(needPorts)\(dayHint(raw.minDays))"
                return MissionProgress(spec: makeSpec(goal: goal), current: curPct, target: 100, done: ok, claimed: isClaimed, statusLine: line)

            case "diplomaticLead":
                let targetLinks = al0 + 1
                let condNew = allyLinks >= targetLinks && rep >= 66
                let condSust = highRepMonths >= 12
                let ok = timeReady && (condNew || condSust)
                let cur = ok ? 12 : max(highRepMonths, allyLinks >= targetLinks ? min(11, rep * 11 / 66) : min(6, highRepMonths))
                let goal = "盟友/附庸达 \(targetLinks) 国且信誉 ≥ 66，或高誉结盟满 12 月"
                let line = "邦交 \(allyLinks)/\(targetLinks) · 信誉 \(rep) · 维持 \(highRepMonths)/12 月\(dayHint(raw.minDays))"
                return MissionProgress(spec: makeSpec(goal: goal), current: min(12, cur), target: 12, done: ok, claimed: isClaimed, statusLine: line)

            case "victoriousCampaign":
                let needGain = max(3, Int((Double(p0) * 0.15).rounded(.up)))
                let gained = max(0, myProvs - p0)
                let ok = timeReady && warsWon >= 2 && gained >= needGain
                let cur = min(50, warsWon * 25) + min(50, gained * 50 / max(1, needGain))
                let goal = "赢得 ≥ 2 场对外战争并净增 \(needGain) 州（满 1 年）"
                let line = "胜战 \(warsWon)/2 · 净增 \(gained)/\(needGain) 州\(dayHint(raw.minDays))"
                return MissionProgress(spec: makeSpec(goal: goal), current: cur, target: 100, done: ok, claimed: isClaimed, statusLine: line)

            case "wonderBuilder":
                let targetW = w0 + 1
                let ok = timeReady && myWonders >= targetW
                let goal = "实控奇观达 \(targetW) 座（较开局新控 1 座，满 1 年）"
                let line = "实控 \(myWonders) / \(targetW) 座\(dayHint(raw.minDays))"
                return MissionProgress(spec: makeSpec(goal: goal), current: min(1, max(0, myWonders - w0)), target: 1, done: ok, claimed: isClaimed, statusLine: line)

            case "regionalSupremacy":
                let shareTarget = max(10, Int((Double(worldProvs) * 0.14).rounded(.up)))
                let growTarget = min(worldProvs, p0 + max(8, Int((Double(p0) * 0.45).rounded(.up))))
                let targetP = min(worldProvs, max(shareTarget, growTarget))
                let ok = timeReady && myProvs >= targetP && warsWon >= 2
                let pPct = min(60, max(0, (myProvs - p0) * 60 / max(1, targetP - p0)))
                let wPct = min(40, warsWon * 20)
                let goal = "实控 ≥ \(targetP) 州且胜战 ≥ 2 场（满 2 年）"
                let line = "实控 \(myProvs)/\(targetP) 州 · 胜 \(warsWon)/2 战\(dayHint(raw.minDays))"
                return MissionProgress(spec: makeSpec(goal: goal), current: ok ? 100 : min(99, pPct + wPct), target: 100, done: ok, claimed: isClaimed, statusLine: line)

            default: // worldHegemon
                let share28 = max(16, Int((Double(worldProvs) * 0.28).rounded(.up)))
                let leadDominant = myProvs >= share28 && myProvs >= Int((Double(max(1, top2Threshold)) * 1.25).rounded(.up))
                let ok = timeReady && (heldSeats >= 1 || leadDominant) && claimedSoFar >= 4
                let seatPct = (heldSeats >= 1 || leadDominant) ? 50 : min(45, myProvs * 45 / max(1, share28))
                let misPct = min(50, claimedSoFar * 50 / 4)
                let goal = "登顶 ≥ 1 席世界霸主（或控 ≥ \(share28) 州领先次席 25%）且完成 ≥ 4 项使命（满 3 年）"
                let line = "霸主 \(heldSeats) 席 · 使命 \(claimedSoFar)/4 · 控 \(myProvs)/\(share28) 州\(dayHint(raw.minDays))"
                return MissionProgress(spec: makeSpec(goal: goal), current: ok ? 100 : min(99, seatPct + misPct), target: 100, done: ok, claimed: isClaimed, statusLine: line)
            }
        }
    }

    /// 供 `nationInfo` 轻量导出的摘要角标（零全表重算，让概览页二级菜单行直接显示亮点徽标）。
    public static func summary(_ r: JS, nationId: String) -> JS {
        let o = JS.object()
        let ownedWonders = controlledWonders(r, nationId: nationId)
        var buildingName = ""
        var buildingLeft = 0
        if !r.regimes.isNull, !r.regimes.wonders.isNull {
            for (wid, row) in r.regimes.wonders.objectEntries {
                if row.status.optionalString == "building", row.builderId.optionalString == nationId, let spec = wonderById[wid] {
                    buildingName = spec.name
                    buildingLeft = max(1, (row.totalMonths.safeOptionalInt ?? spec.months) - (row.progress.safeOptionalInt ?? 0))
                    break
                }
            }
        }
        let mList = evaluateMissions(r, nationId: nationId)
        let claimable = mList.filter { $0.done && !$0.claimed }.count
        let claimed = mList.filter(\.claimed).count
        let gaRem = goldenAgeRemaining(r, nationId: nationId)
        let gaCD = goldenAgeCooldownRemaining(r, nationId: nationId)
        let destiny = Int((r.destiny.nations[nationId].destiny.optionalNumber ?? 50).rounded())
        let canGA = gaRem == 0 && gaCD == 0 && isGoldenAgeEligible(r, nationId: nationId, destiny: destiny, claimed: claimed, wonders: ownedWonders.count)

        o.wondersOwned = JS(ownedWonders.count)
        o.wonderBuilding = JS(buildingName)
        o.wonderMonthsLeft = JS(buildingLeft)
        o.missionsClaimable = JS(claimable)
        o.missionsClaimed = JS(claimed)
        o.missionsTotal = JS(missions.count)
        o.goldenAgeLeft = JS(gaRem)
        o.goldenAgeCanStart = JS(canGA)
        let doneExp = discoveredExpeditions(r, nationId: nationId).count
        var activeExpName = ""
        if !r.regimes.isNull, !r.regimes.expeditions.isNull {
            for (sid, row) in r.regimes.expeditions.objectEntries where row.status.optionalString == "exploring" && row.explorerId.optionalString == nationId {
                activeExpName = expeditionById[sid]?.name ?? ""
                break
            }
        }
        o.expeditionsDone = JS(doneExp)
        o.expeditionsTotal = JS(expeditions.count)
        o.expeditionActive = JS(activeExpName)
        return o
    }

    // MARK: - 月度推进（奇观建造进度、奇观被动特效、远征进度；AI 竞建与远征统一交由 SovereignAI 自主决策）

    public static func month(_ r: JS, _ n: JS, _ id: String, _ key: Int, addGold: (Double) -> Void, addDestiny: (Double) -> Void) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return }
        ensureStore(r)
        captureBaselineIfNeeded(r, singleNationId: id)
        evaluateWorldHegemonies(r, monthKey: key)

        // 0. 累计「海晏河清」与「高誉结盟」月度持续记录（偶发波动仅回退 1 月，不惨烈归零）
        let stRow = r.regimes.missionStreaks[id].isNull ? JS.object() : r.regimes.missionStreaks[id]
        let corruptNow = safeFinite(Finance.corruption(r, id), fallback: 25)
        let destinyNow = safeFinite(r.destiny.nations[id].destiny.optionalNumber, fallback: 50)
        let prevClean = stRow.cleanMonths.safeOptionalInt ?? 0
        stRow.cleanMonths = JS((corruptNow < 18 && destinyNow >= 72) ? min(120, prevClean + 1) : max(0, prevClean - 1))
        let repNow = WorldDepth.reputation(r, nation: id)
        let linksNow = countAllyLinks(r, nationId: id)
        let prevRepM = stRow.highRepMonths.safeOptionalInt ?? 0
        stRow.highRepMonths = JS((repNow >= 78 && linksNow >= 1) ? min(120, prevRepM + 1) : max(0, prevRepM - 1))
        r.regimes.missionStreaks[id] = stRow

        // 万邦盟主席位每季度微幅增国运
        if key % 3 == 0 && heldHegemonySeats(r, nationId: id).contains("diplomatic") {
            addDestiny(1.5)
        }

        let provinces = r.world.provinces.asArray
        let ownerByPid = (Regimes.currentMonthIndex?.matches(r) == true) ? Regimes.currentMonthIndex?.ownerByPid : nil
        func findProvince(_ pid: String) -> JS? {
            if let list = Regimes.currentMonthIndex?.provincesByNation[ownerByPid?[pid] ?? ""] {
                if let hit = list.first(where: { $0.id.asString == pid }) { return hit }
            }
            return provinces.first(where: { $0.id.asString == pid })
        }

        // 1. 推进该国正在兴建的奇观工程
        for (wid, row) in r.regimes.wonders.objectEntries {
            guard row.status.optionalString == "building", row.builderId.optionalString == id else { continue }
            guard let pid = row.provinceId.optionalString, let p = findProvince(pid) else { continue }
            // 若施工所在州郡被敌方占领，则停工并返还未完成奇观名额
            if p.controller.optionalString != id {
                r.regimes.wonders.delete(wid)
                if let spec = wonderById[wid] {
                    _ = People.announce(r, kind: "event", text: "\(n.name.asString)「\(spec.name)」因战火停工",
                                        reason: "\(p.name.asString)失守，修建中的天下奇观「\(spec.name)」被迫废弃。",
                                        nations: [id], province: pid)
                }
                continue
            }
            let prog = (row.progress.safeOptionalInt ?? 0) + 1
            let total = row.totalMonths.safeOptionalInt ?? (wonderById[wid]?.months ?? 12)
            row.progress = JS(prog)
            if prog >= total, let spec = wonderById[wid] {
                row.status = JS("done")
                row.completedDay = r.world.day.clone()
                applyCompletionReward(r, nationId: id, provinceId: pid, spec: spec, addDestiny: addDestiny)
                _ = People.announce(r, kind: "culture", text: "天下奇观落成：\(n.name.asString)建成「\(spec.name)」！",
                                    reason: "历时 \(total) 月于\(p.name.asString)竣工。\(spec.effectLine)。",
                                    nations: [id], province: pid)
            }
        }

        // 2. 已建成奇观月度持续特效（如神机军器监增历练、稷下太学宫推进科技、圜丘圣坛增国运）
        let owned = controlledWonders(r, nationId: id)
        for w in owned {
            if w.id == "imperialArsenal" {
                if r.regimes.armyXP.isNull { r.regimes.armyXP = JS.object() }
                for a in Regimes.monthArmies(r, id).prefix(4) {
                    let aid = a.id.asString
                    r.regimes.armyXP[aid] = JS(min(100, (r.regimes.armyXP[aid].optionalNumber ?? 0) + 2.0))
                }
            } else if w.id == "heavenAltar" && key % 3 == 0 {
                addDestiny(2)
            } else if w.id == "grandAcademy" && key % 2 == 0 {
                addTechBoost(r, nationId: id, delta: 6)
            }
        }

        // 3. 天下奇观自动竞建交由 SovereignAI 按执政人格、政体与收入择优拍板（移除旧版 4.5% 极低概率占位，月内自动去重）
        SovereignAI.considerGrandWonderIfNeeded(r, nation: n, id: id, key: key)

        // 4. 推进该国正在进行的「四海探索与古迹远征」（AI 新派远征统一由 SovereignAI.month 驱动）
        for (sid, row) in r.regimes.expeditions.objectEntries {
            guard row.status.optionalString == "exploring", row.explorerId.optionalString == id else { continue }
            let prog = (row.progress.safeOptionalInt ?? 0) + 1
            let total = row.totalMonths.safeOptionalInt ?? (expeditionById[sid]?.months ?? 4)
            row.progress = JS(prog)
            if prog >= total, let spec = expeditionById[sid] {
                row.status = JS("done")
                row.discovererId = JS(id)
                row.completedDay = r.world.day.clone()
                if !r.finance.nations[id].isNull {
                    r.finance.nations[id].gold = JS((r.finance.nations[id].gold.optionalNumber ?? 0) + spec.goldReward)
                }
                addDestiny(5)
                WorldDepth.addTechProgress(r, nation: id, branch: spec.techBranch, points: spec.techPts)
                if spec.id == "warScrollCave", let cmd = Regimes.activeCommander(r, nation: id, enemy: nil), let cp = People.person(r, cmd.personId) {
                    cp.base.military = JS(min(100, (cp.base.military.optionalNumber ?? 50) + 4))
                }
                if spec.id == "arcticTomb" {
                    if r.regimes.armyXP.isNull { r.regimes.armyXP = JS.object() }
                    for a in Regimes.monthArmies(r, id) {
                        let aid = a.id.asString
                        r.regimes.armyXP[aid] = JS(min(100, (r.regimes.armyXP[aid].optionalNumber ?? 0) + 10))
                    }
                }
                let pIdx = anchorProvinceIndex(r, siteId: sid)
                let pId = (pIdx >= 0 && pIdx < provinces.count) ? provinces[pIdx].id.asString : nil
                _ = People.announce(r, kind: "voyage",
                                    text: "古迹发掘：\(n.name.asString)探索「\(spec.name)」大获奇珍！",
                                    reason: "远征队凯旋献宝：获得 \(Int(spec.goldReward)) 金与永久古迹加持（\(spec.rewardLine)）。",
                                    nations: [id], province: pId)
            }
        }
    }

    // MARK: - 供玩家接口与 SovereignAI 共用的静态核心执行器（零重复逻辑、真实扣费与冷却）

    /// 领取已达成的国家霸业使命奖赏（静态核心实现，玩家点击与 AI 自动领赏共用）。
    @discardableResult
    public static func claimMission(_ r: JS, nationId id: String, missionId: String) -> (ok: Bool, reason: String) {
        guard let n = r.world.nations.asArray.first(where: { $0.id.asString == id }) else { return (false, "国家不存在。") }
        let stateName = n.name.asString
        guard Vassals.alive(r, id) else { return (false, "该国已亡。") }
        Regimes.enable(r)
        if r.regimes.missions.isNull { r.regimes.missions = JS.object() }
        if r.regimes.missions[id].isNull { r.regimes.missions[id] = JS.object() }
        guard let mp = evaluateMissions(r, nationId: id).first(where: { $0.spec.id == missionId }) else {
            return (false, "未知的霸业使命。")
        }
        guard !mp.claimed else { return (false, "「\(mp.spec.title)」已完成领赏。") }
        guard mp.done else { return (false, "尚未达成条件（\(mp.statusLine)）。") }

        let fin = r.finance.nations[id]
        let destinyRow = r.destiny.nations[id]
        func giveGold(_ v: Double) { if !fin.isNull { fin.gold = JS((fin.gold.optionalNumber ?? 0) + v) } }
        func giveDestiny(_ v: Double) { if !destinyRow.isNull { destinyRow.destiny = JS(min(100, (destinyRow.destiny.optionalNumber ?? 50) + v)) } }

        switch missionId {
        case "expandRealm":
            giveGold(900); giveDestiny(10)
            if r.regimes.armyXP.isNull { r.regimes.armyXP = JS.object() }
            for a in Regimes.monthArmies(r, id) {
                let aid = a.id.asString
                r.regimes.armyXP[aid] = JS(min(100, (r.regimes.armyXP[aid].optionalNumber ?? 0) + 18))
            }
        case "mightyArmy":
            giveGold(600)
            for a in Regimes.monthArmies(r, id) { a.morale = JS(100) }
            if let cmd = Regimes.activeCommander(r, nation: id, enemy: nil), let cp = People.person(r, cmd.personId) {
                cp.base.military = JS(min(100, (cp.base.military.optionalNumber ?? 50) + 6))
            }
        case "richTreasury":
            Finance.setCorruption(r, id, max(0, Finance.corruption(r, id) - 12))
            giveDestiny(8)
            for p in Regimes.monthLand(r, id) {
                if let s = Regimes.monthStock(r, p.id.asString) {
                    s.grain = JS(min(50_000_000, ((s.grain.optionalNumber ?? 0) * 1.30).rounded()))
                }
            }
        case "seaDominion":
            giveGold(800)
            let nb = Regimes.book(r, id)
            nb.seaTransportBonus = JS(min(14, (nb.seaTransportBonus.safeOptionalInt ?? 0) + 3))
            WorldDepth.adjustReputation(r, nation: id, delta: 10)
        case "cleanCourt":
            giveGold(500)
            addTechBoost(r, nationId: id, delta: 40)
        case "diplomaticLead":
            giveGold(600); giveDestiny(8)
            for other in r.world.nations.asArray {
                let oid = other.id.asString
                guard oid != id, Vassals.alive(r, oid), !RunWindow.atWar(r, id, oid) else { continue }
                DiplomacyDeep.adjustOpinionMod(r, id, oid, delta: 15)
            }
        case "victoriousCampaign":
            giveGold(1000); giveDestiny(10)
            if r.regimes.armyXP.isNull { r.regimes.armyXP = JS.object() }
            for a in Regimes.monthArmies(r, id) {
                let aid = a.id.asString
                r.regimes.armyXP[aid] = JS(min(100, (r.regimes.armyXP[aid].optionalNumber ?? 0) + 22))
            }
        case "wonderBuilder":
            giveGold(1200); giveDestiny(12)
            WorldDepth.adjustReputation(r, nation: id, delta: 15)
        case "regionalSupremacy":
            giveGold(1300); giveDestiny(12)
            WorldDepth.adjustReputation(r, nation: id, delta: 18)
            if r.regimes.armyXP.isNull { r.regimes.armyXP = JS.object() }
            for a in Regimes.monthArmies(r, id) {
                let aid = a.id.asString
                r.regimes.armyXP[aid] = JS(min(100, (r.regimes.armyXP[aid].optionalNumber ?? 0) + 25))
            }
        case "worldHegemon":
            giveGold(1800); giveDestiny(15)
            if r.regimes.goldenAge.isNull { r.regimes.goldenAge = JS.object() }
            let nowM = r.regimes.month.safeOptionalInt ?? 0
            let row = JS.object()
            row.untilMonth = JS(nowM + 60); row.cooldownUntilMonth = JS(nowM + 360)
            r.regimes.goldenAge[id] = row
        default: break
        }
        r.regimes.missions[id][missionId] = JS(true)
        _ = People.announce(r, kind: "culture", text: "\(stateName)功成「\(mp.spec.title)」霸业！",
                            reason: "达成历史伟业，获颁赏赐：\(mp.spec.rewardText)。",
                            nations: [id], province: nil)
        return (true, "已达成「\(mp.spec.title)」：\(mp.spec.rewardText)！")
    }

    /// 主动开启 5 年（60 个月）国家黄金盛世（静态核心实现，玩家与 AI 共用）。
    @discardableResult
    public static func startGoldenAge(_ r: JS, nationId id: String) -> (ok: Bool, reason: String) {
        guard let n = r.world.nations.asArray.first(where: { $0.id.asString == id }) else { return (false, "国家不存在。") }
        let stateName = n.name.asString
        guard Vassals.alive(r, id) else { return (false, "该国已亡。") }
        Regimes.enable(r)
        if r.regimes.goldenAge.isNull { r.regimes.goldenAge = JS.object() }
        let rem = goldenAgeRemaining(r, nationId: id)
        if rem > 0 { return (false, "本国正处于黄金盛世之中（尚余 \(rem) 个月）。") }
        let cd = goldenAgeCooldownRemaining(r, nationId: id)
        if cd > 0 { return (false, "距下次开启黄金盛世尚需蓄势 \(cd) 个月。") }
        let destiny = Int((r.destiny.nations[id].destiny.optionalNumber ?? 50).rounded())
        let claimed = evaluateMissions(r, nationId: id).filter(\.claimed).count
        let wonders = controlledWonders(r, nationId: id).count
        guard isGoldenAgeEligible(r, nationId: id, destiny: destiny, claimed: claimed, wonders: wonders) else {
            return (false, "尚未达到盛世门槛：需开局满 180 天且国运 ≥ 74、完成 2 项霸业、实控 1 座奇观或登顶世界霸主。")
        }
        let nowM = r.regimes.month.safeOptionalInt ?? 0
        let row = JS.object()
        row.untilMonth = JS(nowM + 60)
        row.cooldownUntilMonth = JS(nowM + 360)
        r.regimes.goldenAge[id] = row
        _ = People.announce(r, kind: "culture", text: "\(stateName)开启五年黄金盛世！",
                            reason: "四海升平、文治武功达于极盛：未来 60 个月岁入 +25%、全军攻 +16% 守 +14%、安定 +15、腐化 −10！",
                            nations: [id], province: nil)
        return (true, "\(stateName)黄金盛世已启（持续 60 个月）！")
    }

    /// 招募传世特色雇佣兵团（静态核心实现，玩家与 AI 共用）。
    @discardableResult
    public static func hireMercenary(_ r: JS, nationId id: String, mercId: String) -> (ok: Bool, reason: String) {
        guard let n = r.world.nations.asArray.first(where: { $0.id.asString == id }) else { return (false, "国家不存在。") }
        let stateName = n.name.asString
        guard Vassals.alive(r, id) else { return (false, "该国已亡。") }
        guard let spec = mercById[mercId] else { return (false, "未知的雇佣兵团。") }
        Regimes.enable(r)
        if r.regimes.mercCooldown.isNull { r.regimes.mercCooldown = JS.object() }
        if r.regimes.mercCooldown[id].isNull { r.regimes.mercCooldown[id] = JS.object() }
        let nowDay = r.world.day.asInt
        let cdUntil = r.regimes.mercCooldown[id][mercId].safeOptionalInt ?? 0
        if nowDay < cdUntil { return (false, "「\(spec.name)」正在休整补员，需待 \(cdUntil - nowDay) 日后方可再雇。") }
        let fin = r.finance.nations[id]
        let gold = fin.isNull ? 0 : (fin.gold.optionalNumber ?? 0)
        guard gold >= spec.cost else { return (false, "国库不足 \(Int(spec.cost)) 金，无力招募「\(spec.name)」。") }

        let ownedProvs = Regimes.monthLand(r, id)
        let capPid = Rebellion.capitalProvince(r, id)
        let siteProv: JS? = {
            if let capPid, let cp = ownedProvs.first(where: { $0.id.asString == capPid }), Armies.homeCells[capPid] != nil {
                return cp
            }
            return ownedProvs.first(where: { Armies.homeCells[$0.id.asString] != nil })
        }()
        guard let siteProv else { return (false, "境内暂无可集结佣兵团的驻地。") }
        let homePid = siteProv.id.asString

        if !fin.isNull { fin.gold = JS(max(0, gold - spec.cost)) }
        _ = Armies.create(r, nation: id, home: homePid, kind: "regular")
        if let created = r.world.armies.asArray.last {
            let aid = created.id.asString
            created.name = JS(spec.name)
            created.troops = JS(spec.troops)
            created.morale = JS(95)
            created.supplies = JS(100)
            if !r.tactics.forces[aid].isNull { r.tactics.forces[aid].fullStrength = JS(spec.troops) }
            r.units[aid] = JS(spec.unit)
            if r.regimes.armyXP.isNull { r.regimes.armyXP = JS.object() }
            r.regimes.armyXP[aid] = JS(Double(spec.xp))
        }
        r.regimes.mercCooldown[id][mercId] = JS(nowDay + 180)
        Daily.reconcileMilitaryClock(r)
        let siteName = siteProv.name.asString
        _ = People.announce(r, kind: "war", text: "\(stateName)重金招募「\(spec.name)」",
                            reason: "斥资 \(Int(spec.cost)) 金于\(siteName)成军 \(spec.troops) 名百战精锐（历练 \(spec.xp) · 士气 95），即刻投入战局！",
                            nations: [id], province: homePid)
        return (true, "「\(spec.name)」（\(spec.troops) 精锐）已于\(siteName)成军待命！")
    }

    /// 派遣远征队探索天下秘境与古迹（静态核心实现，玩家与 AI 共用）。
    @discardableResult
    public static func dispatchExpedition(_ r: JS, nationId id: String, siteId: String) -> (ok: Bool, reason: String) {
        guard let n = r.world.nations.asArray.first(where: { $0.id.asString == id }) else { return (false, "国家不存在。") }
        let stateName = n.name.asString
        guard Vassals.alive(r, id) else { return (false, "该国已亡，无法派遣远征队。") }
        guard let spec = expeditionById[siteId] else { return (false, "未知的古迹秘境。") }
        Regimes.enable(r)
        if r.regimes.expeditions.isNull { r.regimes.expeditions = JS.object() }
        if !r.regimes.expeditions[siteId].isNull {
            let st = r.regimes.expeditions[siteId].status.optionalString ?? ""
            return (false, st == "done" ? "「\(spec.name)」已被发掘归藏，举世唯一不可重复探索。" : "「\(spec.name)」已有远征队正在勘探之中。")
        }
        for (_, row) in r.regimes.expeditions.objectEntries {
            if row.status.optionalString == "exploring", row.explorerId.optionalString == id {
                return (false, "本国当前已有远征队在外勘探，请待凯旋后再启新程。")
            }
        }
        let fin = r.finance.nations[id]
        let gold = fin.isNull ? 0 : (fin.gold.optionalNumber ?? 0)
        guard gold >= spec.cost else { return (false, "国库不足 \(Int(spec.cost)) 金，难以筹备「\(spec.name)」远征队。") }
        if !fin.isNull { fin.gold = JS(max(0, gold - spec.cost)) }

        let row = JS.object()
        row.status = JS("exploring"); row.explorerId = JS(id)
        row.progress = JS(0); row.totalMonths = JS(spec.months); row.startedDay = r.world.day.clone()
        r.regimes.expeditions[siteId] = row
        let pIdx = anchorProvinceIndex(r, siteId: siteId)
        let pName = (pIdx >= 0 && pIdx < r.world.provinces.length) ? r.world.provinces[pIdx].name.asString : "远方秘境"
        let pId = (pIdx >= 0 && pIdx < r.world.provinces.length) ? r.world.provinces[pIdx].id.asString : nil
        _ = People.announce(r, kind: "voyage", text: "\(stateName)派遣远征队探访「\(spec.name)」",
                            reason: "斥资 \(Int(spec.cost)) 金赴\(pName)一带勘察古迹，预计 \(spec.months) 个月归来（\(spec.rewardLine)）。",
                            nations: [id], province: pId)
        return (true, "远征队已启程前往\(pName)探访「\(spec.name)」，预计 \(spec.months) 个月凯旋！")
    }

    private static func applyCompletionReward(_ r: JS, nationId: String, provinceId: String, spec: WonderSpec, addDestiny: (Double) -> Void) {
        addDestiny(6)
        if spec.id == "forbiddenPalace" { WorldDepth.adjustReputation(r, nation: nationId, delta: 15) }
        if spec.id == "silkExchange" || spec.id == "hagiaSophia" { WorldDepth.adjustReputation(r, nation: nationId, delta: 12) }
        if spec.id == "greatWall" || spec.id == "kremlinCitadel" {
            for p in r.world.provinces.asArray where p.controller.optionalString == nationId {
                let d = r.upperCombat.provinces[p.id.asString]
                if !d.isNull {
                    let cur = Int((d.storedDefense.optionalNumber ?? 1).rounded())
                    if cur < 10 { d.storedDefense = JS(min(10, cur + 1)) }
                }
            }
        }
        if spec.id == "grandCanal" || spec.id == "everNormalVault" || spec.id == "angkorWat" {
            let ownedIds = Set(r.world.provinces.asArray.filter { $0.controller.optionalString == nationId }.map(\.id.asString))
            for s in r.world.statecraft.provinces.asArray where ownedIds.contains(s.provinceId.asString) {
                s.grain = JS(min(50_000_000, ((s.grain.optionalNumber ?? 0) * 1.30).rounded()))
            }
        }
        if spec.id == "manhattanComplex" || spec.id == "grandAcademy" {
            addTechBoost(r, nationId: nationId, delta: spec.id == "manhattanComplex" ? 60 : 30)
        }
    }

    static func addTechBoost(_ r: JS, nationId: String, delta: Int) {
        for b in WorldDepth.TechBranch.allCases {
            WorldDepth.addTechProgress(r, nation: nationId, branch: b, points: delta)
        }
    }
}

// MARK: - NativeEngine RPC 接口

extension NativeEngine {

    /// 读取指定国家的奇观总览、霸业使命、黄金盛世与雇佣兵团状态（按需加载，二级菜单打开时才调用）。
    public func grandInfo(_ index: Int) -> Data? {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(index) else { return nil }
        let id = nations[index].id.asString
        let provinces = r.world.provinces.asArray
        var provById = [String: (idx: Int, name: String, controller: String)]()
        for (i, p) in provinces.enumerated() {
            provById[p.id.asString] = (i, p.name.asString, p.controller.optionalString ?? "")
        }
        var nationNameById = [String: String]()
        for n in nations { nationNameById[n.id.asString] = n.name.asString }
        let portPids = Set((Naval.sea?.ports ?? []).map(\.provinceId))
        let hasPort = provinces.contains { $0.controller.optionalString == id && portPids.contains($0.id.asString) }
        let nowDay = r.world.day.asInt

        let o = JS.object()
        o.gold = JS(GrandSystems.safeFinite(r.finance.nations[id].gold.optionalNumber, fallback: 0).rounded())
        o.hasPort = JS(hasPort)
        o.goldenAgeLeft = JS(GrandSystems.goldenAgeRemaining(r, nationId: id))
        o.goldenAgeCooldown = JS(GrandSystems.goldenAgeCooldownRemaining(r, nationId: id))
        let ownedCnt = GrandSystems.controlledWonders(r, nationId: id).count
        let mProgress = GrandSystems.evaluateMissions(r, nationId: id)
        let claimedCnt = mProgress.filter(\.claimed).count
        let destiny = Int(GrandSystems.safeFinite(r.destiny.nations[id].destiny.optionalNumber, fallback: 50).rounded())
        let elapsed = GrandSystems.elapsedDaysSinceBaseline(r, nationId: id)
        let heldSeats = GrandSystems.heldHegemonySeats(r, nationId: id).count
        o.goldenAgeEligible = JS(o.goldenAgeLeft.asInt == 0 && o.goldenAgeCooldown.asInt == 0 && GrandSystems.isGoldenAgeEligible(r, nationId: id, destiny: destiny, claimed: claimedCnt, wonders: ownedCnt))
        o.goldenAgeRequirement = JS("需满足任一：满 180 天且国运 ≥ 74（现 \(elapsed)天/运\(destiny)）、完成 2 项霸业（现 \(claimedCnt)）、实控 1 座奇观（现 \(ownedCnt)）或持霸主席位（现 \(heldSeats)）")

        let wonderRows = JS.array()
        for spec in GrandSystems.wonders {
            let row = JS.object()
            row.id = JS(spec.id); row.name = JS(spec.name); row.category = JS(spec.category)
            row.cost = JS(Int(spec.cost)); row.months = JS(spec.months); row.coastalOnly = JS(spec.coastalOnly)
            row.effectLine = JS(spec.effectLine); row.flavor = JS(spec.flavor)
            let stateObj = (!r.regimes.isNull && !r.regimes.wonders.isNull) ? r.regimes.wonders[spec.id] : .null
            if !stateObj.isNull {
                let st = stateObj.status.optionalString ?? ""
                let pid = stateObj.provinceId.optionalString ?? ""
                let pInfo = provById[pid]
                let holderId = st == "done" ? (pInfo?.controller ?? "") : (stateObj.builderId.optionalString ?? "")
                row.status = JS(st)
                row.mine = JS(holderId == id)
                row.holderName = JS(nationNameById[holderId] ?? "他国")
                row.provinceName = JS(pInfo?.name ?? "")
                row.provinceIndex = JS(pInfo?.idx ?? -1)
                row.progress = JS(stateObj.progress.safeOptionalInt ?? 0)
            } else {
                row.status = JS("available")
                row.mine = JS(false)
                row.holderName = JS("")
                row.provinceName = JS("")
                row.provinceIndex = JS(-1)
                row.progress = JS(0)
            }
            wonderRows.push(row)
        }
        o.wonders = wonderRows

        let missionRows = JS.array()
        for mp in mProgress {
            let row = JS.object()
            row.id = JS(mp.spec.id); row.title = JS(mp.spec.title); row.category = JS(mp.spec.category)
            row.tier = JS(mp.spec.tier); row.minDays = JS(mp.spec.minDays)
            row.goalText = JS(mp.spec.goalText); row.rewardText = JS(mp.spec.rewardText)
            row.current = JS(mp.current); row.target = JS(mp.target)
            row.done = JS(mp.done); row.claimed = JS(mp.claimed); row.statusLine = JS(mp.statusLine)
            missionRows.push(row)
        }
        o.missions = missionRows

        let seatRows = JS.array()
        for seat in GrandSystems.hegemonyStatuses(r) {
            let row = JS.object()
            row.id = JS(seat.id); row.title = JS(seat.title); row.buffText = JS(seat.buffText)
            row.holderId = JS(seat.holderId); row.holderName = JS(seat.holderName)
            row.mine = JS(!seat.holderId.isEmpty && seat.holderId == id)
            row.contenderName = JS(seat.contenderName)
            row.contendingMine = JS(!seat.contenderId.isEmpty && seat.contenderId == id)
            row.claimMonths = JS(seat.claimMonths); row.requiredMonths = JS(seat.requiredMonths)
            row.graceMonths = JS(seat.graceMonths); row.leadPercent = JS(seat.leadPercent)
            seatRows.push(row)
        }
        o.hegemonies = seatRows

        let mercRows = JS.array()
        for m in GrandSystems.mercenaries {
            let row = JS.object()
            row.id = JS(m.id); row.name = JS(m.name); row.unit = JS(m.unit)
            row.troops = JS(m.troops); row.xp = JS(m.xp); row.cost = JS(Int(m.cost)); row.note = JS(m.note)
            let cdUntil = (!r.regimes.isNull && !r.regimes.mercCooldown.isNull && !r.regimes.mercCooldown[id].isNull)
                ? (r.regimes.mercCooldown[id][m.id].safeOptionalInt ?? 0) : 0
            row.cooldownDays = JS(max(0, cdUntil - nowDay))
            mercRows.push(row)
        }
        o.mercenaries = mercRows

        let expRows = JS.array()
        for site in GrandSystems.expeditions {
            let row = JS.object()
            let pIdx = GrandSystems.anchorProvinceIndex(r, siteId: site.id)
            let pName = (pIdx >= 0 && pIdx < provinces.count) ? provinces[pIdx].name.asString : "未知秘境"
            row.id = JS(site.id); row.name = JS(site.name); row.regionKind = JS(site.regionKind)
            row.cost = JS(Int(site.cost)); row.months = JS(site.months)
            row.rewardLine = JS(site.rewardLine); row.flavor = JS(site.flavor)
            row.provinceIndex = JS(pIdx); row.provinceName = JS(pName)
            let stObj = (!r.regimes.isNull && !r.regimes.expeditions.isNull) ? r.regimes.expeditions[site.id] : .null
            if !stObj.isNull {
                let st = stObj.status.optionalString ?? "available"
                let holder = st == "done" ? (stObj.discovererId.optionalString ?? "") : (stObj.explorerId.optionalString ?? "")
                row.status = JS(st)
                row.mine = JS(holder == id)
                row.holderName = JS(nationNameById[holder] ?? "他国")
                row.progress = JS(stObj.progress.safeOptionalInt ?? 0)
            } else {
                row.status = JS("available")
                row.mine = JS(false)
                row.holderName = JS("")
                row.progress = JS(0)
            }
            expRows.push(row)
        }
        o.expeditions = expRows
        return Data(o.json.utf8)
    }

    /// 动工兴建一座天下奇观（自动择定都城或最优沿海港，也可指定州郡索引）。
    public func startWonder(_ nationIndex: Int, wonderId: String, provinceIndex: Int? = nil) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(nationIndex) else { return (false, "国家不存在。") }
        let n = nations[nationIndex], id = n.id.asString, stateName = n.name.asString
        guard Vassals.alive(r, id) else { return (false, "该国已亡，无法兴建工程。") }
        guard let spec = GrandSystems.wonderById[wonderId] else { return (false, "未知的天下奇观。") }
        Regimes.enable(r)
        if r.regimes.wonders.isNull { r.regimes.wonders = JS.object() }
        if !r.regimes.wonders[wonderId].isNull {
            return (false, "「\(spec.name)」已被动工或建成，天下奇观举世唯一。")
        }
        for (_, row) in r.regimes.wonders.objectEntries {
            if row.status.optionalString == "building", row.builderId.optionalString == id {
                return (false, "本国当前已有在建奇观工程，须待竣工后再起新工。")
            }
        }
        let fin = r.finance.nations[id]
        let gold = fin.isNull ? 0 : (fin.gold.optionalNumber ?? 0)
        guard gold >= spec.cost else { return (false, "国库不足 \(Int(spec.cost)) 金，难以兴建「\(spec.name)」。") }

        let provinces = r.world.provinces.asArray
        let portPids = Set((Naval.sea?.ports ?? []).map(\.provinceId))
        let owned = provinces.indices.filter { provinces[$0].controller.optionalString == id }
        let eligible = spec.coastalOnly ? owned.filter { portPids.contains(provinces[$0].id.asString) } : owned
        guard !eligible.isEmpty else {
            return (false, spec.coastalOnly ? "兴建「\(spec.name)」须拥有至少一处实控沿海海港。" : "该国暂无可用实控州郡。")
        }
        let chosenIdx: Int = {
            if let req = provinceIndex, eligible.contains(req) { return req }
            if let capPid = Rebellion.capitalProvince(r, id), let capIdx = eligible.first(where: { provinces[$0].id.asString == capPid }) { return capIdx }
            return eligible[0]
        }()
        let site = provinces[chosenIdx]
        if !fin.isNull { fin.gold = JS(max(0, gold - spec.cost)) }
        let row = JS.object()
        row.status = JS("building"); row.builderId = JS(id); row.provinceId = JS(site.id.asString)
        row.progress = JS(0); row.totalMonths = JS(spec.months); row.startedDay = r.world.day.clone()
        r.regimes.wonders[wonderId] = row
        People.announce(r, kind: "event", text: "\(stateName)动工兴建奇观「\(spec.name)」",
                        reason: "斥资 \(Int(spec.cost)) 金于\(site.name.asString)奠基开工，预计 \(spec.months) 个月竣工（\(spec.effectLine)）。",
                        nations: [id], province: site.id.asString)
        return (true, "「\(spec.name)」已在\(site.name.asString)奠基动工，预计 \(spec.months) 月竣工！")
    }

    /// 领取已达成的国家霸业使命奖赏。
    public func claimMission(_ nationIndex: Int, missionId: String) -> (ok: Bool, reason: String) {
        let nations = run.world.nations.asArray
        guard nations.indices.contains(nationIndex) else { return (false, "国家不存在。") }
        return GrandSystems.claimMission(run, nationId: nations[nationIndex].id.asString, missionId: missionId)
    }

    /// 主动开启 5 年（60 个月）国家黄金盛世（全军攻+16%/守+14%、岁入+25%、安定+15、腐化−10）。
    public func startGoldenAge(_ nationIndex: Int) -> (ok: Bool, reason: String) {
        let nations = run.world.nations.asArray
        guard nations.indices.contains(nationIndex) else { return (false, "国家不存在。") }
        return GrandSystems.startGoldenAge(run, nationId: nations[nationIndex].id.asString)
    }

    /// 招募传世特色雇佣兵团（高士气 95、高历练 45–60，即刻集结于本国都城或重镇投入实战）。
    public func hireMercenary(_ nationIndex: Int, mercId: String) -> (ok: Bool, reason: String) {
        let nations = run.world.nations.asArray
        guard nations.indices.contains(nationIndex) else { return (false, "国家不存在。") }
        return GrandSystems.hireMercenary(run, nationId: nations[nationIndex].id.asString, mercId: mercId)
    }

    /// 派遣远征队探索天下秘境与古迹（耗时 4 月，发掘后获宝藏、科技突破与永久全国古迹增益）。
    public func dispatchExpedition(_ nationIndex: Int, siteId: String) -> (ok: Bool, reason: String) {
        let nations = run.world.nations.asArray
        guard nations.indices.contains(nationIndex) else { return (false, "国家不存在。") }
        return GrandSystems.dispatchExpedition(run, nationId: nations[nationIndex].id.asString, siteId: siteId)
    }
}
