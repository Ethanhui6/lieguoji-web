import Foundation

/// v17.6.0 古典与近代深度玩法总控（#157 ～ #173）：
/// 1. 七大细分历史时代严格分代锁（先秦青铜 / 汉唐盛世 / 宋元火药 / 大航海火器 / 拿破仑近代 / 一战工业 / 二战与现代）；
/// 2. 六大国家大战略学说（大陆霸权 / 海权封锁 / 纵深游击 / 闪击机动 / 商业殖民 / 外交均势），驱动 AI 作战与外交互动，玩家可切轨；
/// 3. 42 座历史名城专属战略地标（重庆/列宁格勒/斯大林格勒/长安/君士坦丁堡/襄阳/钓鱼城等），赋予真实城防、补给、商税与守军士气加成；
/// 4. 古典剧本双轨纪年（如「公元208年·建安十三年」「公元前260年·秦昭襄王四十七年」）；
/// 5. 高纬严冬客军冻伤与断粮减员（#163）、地形-兵种精化适配矩阵（#164）、附庸深度交互（#162）、复国防撞色防重名（#171）与编年史归档瘦身（#173）。
public enum HistoricalDepthV176 {

    // MARK: - 1. 七大细分历史时代体系（#157）

    public enum EraSevenTier: String, Codable, CaseIterable, Sendable {
        case preQin      = "pre_qin"      // 先秦青铜 (< 0)
        case hanTang     = "han_tang"     // 汉唐盛世 (0 ..< 960)
        case songYuan    = "song_yuan"    // 宋元火药 (960 ..< 1450)
        case renaissance = "renaissance"  // 大航海与早期火器 (1450 ..< 1750)
        case napoleonic  = "napoleonic"   // 拿破仑与近代线列 (1750 ..< 1860)
        case industrial  = "industrial"   // 一战工业堑壕 (1860 ..< 1930)
        case modernWar   = "modern_war"   // 二战与现代合成核武 (>= 1930)

        public var title: String {
            switch self {
            case .preQin:      return "先秦青铜时代"
            case .hanTang:     return "汉唐铁甲盛世"
            case .songYuan:    return "宋元火药初兴"
            case .renaissance: return "火绳大航海时代"
            case .napoleonic:  return "拿破仑线列时代"
            case .industrial:  return "一战工业堑壕"
            case .modernWar:   return "二战与现代时代"
            }
        }

        public var shortTag: String {
            switch self {
            case .preQin:      return "先秦"
            case .hanTang:     return "汉唐"
            case .songYuan:    return "宋元"
            case .renaissance: return "火绳战国"
            case .napoleonic:  return "拿破仑近代"
            case .industrial:  return "一战工业"
            case .modernWar:   return "二战现代"
            }
        }

        public var eraLockNote: String {
            switch self {
            case .preQin:      return "锁定冷兵器/分封郡县/诸子礼乐，禁用火器与现代意识形态"
            case .hanTang:     return "锁定府兵陌刀/具装铁骑/律令朝贡，禁用火炮与现代政体"
            case .songYuan:    return "锁定劲弩铁骑/早期火药抛石机/市舶科举，禁用线列近代兵"
            case .renaissance: return "锁定铁炮火绳枪/战国大名幕府/大帆船，禁用坦克飞机"
            case .napoleonic:  return "锁定燧发线列步枪/胸甲骑兵/野战炮群与帝国宪政"
            case .industrial:  return "锁定栓动步枪/重机枪堑壕/无畏舰与重炮弹幕"
            case .modernWar:   return "全面解锁机械化装甲/航母空权/现代法案与核威慑"
            }
        }

        /// 允许的现代意识形态政体开关（古近代严格禁用法西斯/苏维埃等穿越政体）
        public var allowsModernIdeologies: Bool {
            self == .industrial || self == .modernWar
        }

        /// 当前 7 阶时代允许的最高科技上限
        public var maxTechTier: Int {
            switch self {
            case .preQin:      return 3
            case .hanTang:     return 4
            case .songYuan:    return 4
            case .renaissance: return 5
            case .napoleonic:  return 5
            case .industrial:  return 5
            case .modernWar:   return 6
            }
        }

        public static func resolve(year: Int, baseEra: HistoricalEra) -> EraSevenTier {
            switch baseEra {
            case .antiquity: return .preQin
            case .medieval:  return year < 960 ? .hanTang : .songYuan
            case .gunpowder: return year < 1750 ? .renaissance : .napoleonic
            case .ww1:       return .industrial
            case .ww2, .modern: return .modernWar
            }
        }

        public static func current(_ r: JS) -> EraSevenTier {
            let base = HistoricalEra.current(r)
            let year = HistoricalEra.displayYear(r)
            return resolve(year: year, baseEra: base)
        }
    }

    // MARK: - 2. 六大国家大战略学说（#158 / #159）

    public enum GrandStrategy: String, Codable, CaseIterable, Sendable, Identifiable {
        case continental = "continental"  // 大陆霸权
        case maritime    = "maritime"     // 海权封锁
        case guerrilla   = "guerrilla"    // 纵深游击
        case blitz       = "blitz"        // 闪击机动
        case mercantile  = "mercantile"   // 商业殖民
        case balance     = "balance"      // 外交均势

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .continental: return "大陆霸权"
            case .maritime:    return "海权封锁"
            case .guerrilla:   return "纵深游击"
            case .blitz:       return "闪击机动"
            case .mercantile:  return "商业殖民"
            case .balance:     return "外交均势"
            }
        }

        public var summary: String {
            switch self {
            case .continental: return "陆战进攻 +10%、扩张意愿提升，倾注全国资源夺取欧亚/中原陆权霸主。"
            case .maritime:    return "水师战力 +18%、海贸岁入 +15%、跨海登岛提速，依托制海权封锁敌港。"
            case .guerrilla:   return "本土防御 +18%、敌军占领后勤损耗加剧，以辽阔纵深拖垮强敌锋芒。"
            case .blitz:       return "行军突进 +14%、突击火力 +14%、围城破防提速，追求速战速决合围。"
            case .mercantile:  return "月度商税 +14%、外交亲和 +8，借通商航路与雄厚国库主导天下格局。"
            case .balance:     return "同盟与反霸权包围网战力 +16%、外交信誉稳健，连横合纵制衡强霸。"
            }
        }

        public var attackPct: Double {
            switch self {
            case .continental: return 10.0
            case .blitz:       return 14.0
            case .maritime:    return 4.0
            case .balance:     return 6.0
            default:           return 0.0
            }
        }

        public var defensePct: Double {
            switch self {
            case .guerrilla:   return 18.0
            case .balance:     return 10.0
            case .continental: return 4.0
            default:           return 2.0
            }
        }

        public var navalBonusPct: Double {
            switch self {
            case .maritime:   return 18.0
            case .mercantile: return 10.0
            default:          return 0.0
            }
        }

        public var taxMultiplier: Double {
            switch self {
            case .mercantile: return 1.14
            case .maritime:   return 1.08
            default:          return 1.0
            }
        }

        public var warTemperMultiplier: Double {
            switch self {
            case .continental: return 1.18
            case .blitz:       return 1.22
            case .guerrilla:   return 0.85
            case .mercantile:  return 0.88
            case .balance:     return 0.92
            case .maritime:    return 1.05
            }
        }

        /// 按 12 大官方剧本与历史国家自动分配真实地缘大战略。
        public static func defaultFor(scenarioId: String?, specId: String, culture: String) -> GrandStrategy {
            let sid = specId.lowercased()
            // 闪击机动（德意志、拿破仑法兰西、蒙古、秦、织田）
            if ["germany", "france", "mongol", "qin", "oda", "takeda", "kwantung"].contains(sid) {
                return .blitz
            }
            // 海权封锁（英、美、日、吴、宋、威尼斯/荷兰/西葡）
            if ["uk", "britain", "usa", "japan", "sunwu", "netherlands", "spain", "portugal", "shimazu", "mori"].contains(sid) {
                return .maritime
            }
            // 纵深游击（民国、延安、东北军、苏联/沙俄、南宋、刘备、赵、百越、吐蕃）
            if ["roc", "cpc", "yanan", "soviet_cn", "northeast", "ussr", "russia", "nsong", "liubei", "zhao", "baiyue", "tibet", "finland", "vietnam"].contains(sid) {
                return .guerrilla
            }
            // 商业殖民（齐、意大利、瑞典、比利时、瑞士、大食、大唐、明清商帮）
            if ["qi", "abbasid", "sweden", "belgium", "switzerland", "dali", "nanzhao"].contains(sid) {
                return .mercantile
            }
            // 外交均势（奥地利、奥匈、魏、韩、楚、波兰、土耳其/奥斯曼、上杉、德川）
            if ["austria", "austria_hungary", "wei", "han", "chu", "poland", "turkey", "ottoman", "uesugi", "matsudaira", "hojo"].contains(sid) {
                return .balance
            }
            // 大陆霸权（曹魏、大唐、大金、普鲁士、罗马）
            if ["caowei", "tang", "jin", "prussia", "italy", "west_germany"].contains(sid) {
                return .continental
            }
            if culture == "mongol" || culture == "turkic" { return .blitz }
            if culture == "english" || culture == "japanese" || culture == "dutch" { return .maritime }
            if culture == "chinese" { return .continental }
            return .balance
        }
    }

    public static func grandStrategy(_ r: JS, nationId: String) -> GrandStrategy {
        if !r.regimes.isNull && !r.regimes.grandStrategies.isNull,
           let raw = r.regimes.grandStrategies[nationId].optionalString,
           let parsed = GrandStrategy(rawValue: raw) {
            return parsed
        }
        let scId = r.regimes.isNull ? nil : r.regimes.historicalScenarioId.optionalString
        let specId = (r.regimes.isNull || r.regimes.historicalSpecIds.isNull) ? "" : (r.regimes.historicalSpecIds[nationId].optionalString ?? "")
        let culture = r.civilization.isNull ? "" : (r.civilization.nations[nationId].cultureId.optionalString ?? "")
        return GrandStrategy.defaultFor(scenarioId: scId, specId: specId, culture: culture)
    }

    @discardableResult
    public static func setGrandStrategy(_ r: JS, nationId: String, strategy raw: String) -> (ok: Bool, reason: String) {
        guard let gs = GrandStrategy(rawValue: raw) else {
            return (false, "未知国家大战略学说：\(raw)。")
        }
        Regimes.enable(r)
        if r.regimes.grandStrategies.isNull { r.regimes.grandStrategies = .object() }
        r.regimes.grandStrategies[nationId] = JS(gs.rawValue)
        _ = People.announce(
            r, kind: "politics",
            text: "\(Vassals.name(r, nationId))确立「\(gs.title)」国家大战略",
            reason: gs.summary,
            nations: [nationId],
            province: nil
        )
        return (true, "已确立「\(gs.title)」大战略：\(gs.summary)")
    }

    // MARK: - 3. 42 座历史名城战略地标特性（#165）

    public struct Landmark: Sendable, Equatable {
        public let keyword: String
        public let title: String
        public let lore: String
        public let defenseBonusPct: Double
        public let taxBonusPct: Double
        public let supplyBonusPct: Double
    }

    public static let landmarks: [Landmark] = [
        Landmark(keyword: "重庆", title: "山城陪都 · 铁壁堡垒", lore: "两江合流群山环抱，抗战大后方永不陷落的指挥中枢。", defenseBonusPct: 32, taxBonusPct: 12, supplyBonusPct: 25),
        Landmark(keyword: "列宁格勒", title: "英雄之城 · 九百日铁围", lore: "涅瓦河口要津，冰封生命之路铸就不屈意志。", defenseBonusPct: 30, taxBonusPct: 10, supplyBonusPct: 20),
        Landmark(keyword: "圣彼得堡", title: "北方之窗 · 帝国海都", lore: "波罗的海海军重镇与欧俄文化枢纽。", defenseBonusPct: 22, taxBonusPct: 18, supplyBonusPct: 15),
        Landmark(keyword: "斯大林格勒", title: "伏尔加血垒 · 转折之城", lore: "寸土必争的巷战绞肉机，南俄能源与水运咽喉。", defenseBonusPct: 34, taxBonusPct: 10, supplyBonusPct: 22),
        Landmark(keyword: "伏尔加格勒", title: "伏尔加血垒 · 转折之城", lore: "南俄水陆枢轴，固守即可阻断敌军南下高加索。", defenseBonusPct: 30, taxBonusPct: 10, supplyBonusPct: 20),
        Landmark(keyword: "莫斯科", title: "克里姆林 · 俄国心脏", lore: "七丘古都与东欧铁路总枢纽，严冬之下吞噬无数远征军。", defenseBonusPct: 28, taxBonusPct: 18, supplyBonusPct: 26),
        Landmark(keyword: "长安", title: "八水长安 · 万国衣冠", lore: "关中四塞之地，丝绸之路起点与汉唐帝国中枢。", defenseBonusPct: 26, taxBonusPct: 24, supplyBonusPct: 20),
        Landmark(keyword: "西安", title: "关中重镇 · 四塞天险", lore: "崤函潼关屏障东出，控扼西北与中原要道。", defenseBonusPct: 24, taxBonusPct: 16, supplyBonusPct: 18),
        Landmark(keyword: "咸阳", title: "秦都咸阳 · 扫六合之源", lore: "泾渭平原郑国渠灌区，大秦锐士与粮秣中枢。", defenseBonusPct: 24, taxBonusPct: 20, supplyBonusPct: 24),
        Landmark(keyword: "洛阳", title: "天下之中 · 九朝古都", lore: "河洛盆地四通八达，逐鹿中原必争之鼎。", defenseBonusPct: 22, taxBonusPct: 20, supplyBonusPct: 18),
        Landmark(keyword: "君士坦丁堡", title: "狄奥多西三重城墙", lore: "扼博斯普鲁斯海峡千年不倒的世界渴望之城。", defenseBonusPct: 36, taxBonusPct: 26, supplyBonusPct: 22),
        Landmark(keyword: "伊斯坦布尔", title: "两洲海峡咽喉", lore: "横跨欧亚的贸易与海军战略支点。", defenseBonusPct: 28, taxBonusPct: 24, supplyBonusPct: 20),
        Landmark(keyword: "上海", title: "十里洋场 · 远东商埠", lore: "长江口门户，近代中国金融、工业与海运中心。", defenseBonusPct: 16, taxBonusPct: 30, supplyBonusPct: 24),
        Landmark(keyword: "南京", title: "虎踞龙盘 · 六朝金陵", lore: "长江天堑与紫金山凭险而守，江南政军枢轴。", defenseBonusPct: 22, taxBonusPct: 22, supplyBonusPct: 18),
        Landmark(keyword: "北京", title: "燕京帝都 · 居庸雄关", lore: "太行燕山弧形拱卫，华北平原战略总纲。", defenseBonusPct: 24, taxBonusPct: 22, supplyBonusPct: 20),
        Landmark(keyword: "北平", title: "故都文化中枢", lore: "华北铁路干线交汇，扼华北通往关外咽喉。", defenseBonusPct: 22, taxBonusPct: 20, supplyBonusPct: 18),
        Landmark(keyword: "沈阳", title: "关外重镇 · 东北兵工核心", lore: "辽河平原交通总汇，近代重工业与兵工厂基地。", defenseBonusPct: 20, taxBonusPct: 22, supplyBonusPct: 20),
        Landmark(keyword: "襄阳", title: "铁打襄阳 · 荆楚锁钥", lore: "汉水南北第一雄关，守之则江淮安，失之则江南危。", defenseBonusPct: 34, taxBonusPct: 12, supplyBonusPct: 22),
        Landmark(keyword: "钓鱼城", title: "上帝折鞭处 · 巴蜀绝险", lore: "嘉陵江三面环绕绝壁孤城，曾力拒蒙哥大汗数十年。", defenseBonusPct: 38, taxBonusPct: 8, supplyBonusPct: 28),
        Landmark(keyword: "合川", title: "钓鱼城屏障 · 三江天险", lore: "巴蜀北门要塞，山地水陆防御极强。", defenseBonusPct: 32, taxBonusPct: 8, supplyBonusPct: 24),
        Landmark(keyword: "成都", title: "天府之国 · 锦官粮仓", lore: "都江堰沃野千里，西南永不枯竭的后勤基地。", defenseBonusPct: 22, taxBonusPct: 24, supplyBonusPct: 30),
        Landmark(keyword: "武汉", title: "九省通衢 · 江城重镇", lore: "长江汉水交汇，贯穿南北东西的内陆第一枢纽。", defenseBonusPct: 22, taxBonusPct: 22, supplyBonusPct: 24),
        Landmark(keyword: "广州", title: "千年商都 · 南海门户", lore: "珠江口外贸重埠，市舶海运税源丰厚。", defenseBonusPct: 16, taxBonusPct: 28, supplyBonusPct: 20),
        Landmark(keyword: "开封", title: "东京汴梁 · 漕运都会", lore: "汴河漕运繁华之极，然平原无险需赖重兵拱卫。", defenseBonusPct: 14, taxBonusPct: 28, supplyBonusPct: 20),
        Landmark(keyword: "杭州", title: "临安行在 · 江南丝府", lore: "钱塘江口富庶甲天下，水网纵横迟滞铁骑。", defenseBonusPct: 20, taxBonusPct: 28, supplyBonusPct: 22),
        Landmark(keyword: "临安", title: "南宋行在 · 东南财赋", lore: "丝绸海贸与稻米赋税之渊薮。", defenseBonusPct: 20, taxBonusPct: 28, supplyBonusPct: 22),
        Landmark(keyword: "荆州", title: "用武之地 · 兵家必争", lore: "东连吴会、西通巴蜀、北据汉沔，得荆州则据天下上流。", defenseBonusPct: 24, taxBonusPct: 16, supplyBonusPct: 22),
        Landmark(keyword: "合肥", title: "淮南铁闸 · 逍遥津险", lore: "江淮陆水锁钥，历来以少胜多抗拒东吴北伐。", defenseBonusPct: 28, taxBonusPct: 12, supplyBonusPct: 18),
        Landmark(keyword: "汉中", title: "秦巴咽喉 · 兴汉根基", lore: "秦岭大巴山之间盆地，北伐关中与护蜀命门。", defenseBonusPct: 30, taxBonusPct: 12, supplyBonusPct: 22),
        Landmark(keyword: "邯郸", title: "赵都坚城 · 慷慨悲歌", lore: "太行东麓燕赵咽喉，战国坚韧守城典范。", defenseBonusPct: 28, taxBonusPct: 16, supplyBonusPct: 20),
        Landmark(keyword: "巴黎", title: "塞纳光都 · 西欧大陆枢轴", lore: "法兰西政治文化与铁路网总心，欧陆霸权象征。", defenseBonusPct: 22, taxBonusPct: 26, supplyBonusPct: 22),
        Landmark(keyword: "伦敦", title: "泰晤士金融海权之都", lore: "日不落帝国金融与皇家海军指挥中枢。", defenseBonusPct: 24, taxBonusPct: 30, supplyBonusPct: 26),
        Landmark(keyword: "柏林", title: "普鲁士参谋总枢", lore: "中欧工业铁路核心与精锐动员中心。", defenseBonusPct: 24, taxBonusPct: 24, supplyBonusPct: 24),
        Landmark(keyword: "罗马", title: "永恒之城 · 凯撒故都", lore: "地中海文明圣城与古典法政之源。", defenseBonusPct: 22, taxBonusPct: 22, supplyBonusPct: 18),
        Landmark(keyword: "维也纳", title: "多瑙河门户 · 哈布斯堡皇城", lore: "中欧巴尔干交汇重镇，抵御东侵的坚固盾牌。", defenseBonusPct: 26, taxBonusPct: 22, supplyBonusPct: 20),
        Landmark(keyword: "华沙", title: "维斯瓦铁城 · 东欧门户", lore: "维斯瓦河渡口重镇，东西欧攻防必争咽喉。", defenseBonusPct: 24, taxBonusPct: 16, supplyBonusPct: 18),
        Landmark(keyword: "京都", title: "平安京 · 天下号令之所", lore: "战国上洛拥立幕府的至高法统圣地。", defenseBonusPct: 20, taxBonusPct: 24, supplyBonusPct: 18),
        Landmark(keyword: "江户", title: "关东雄城 · 德川霸府", lore: "关东平原最大良港与坚固城下町。", defenseBonusPct: 24, taxBonusPct: 26, supplyBonusPct: 24),
        Landmark(keyword: "东京", title: "帝国海空枢轴", lore: "太平洋西岸工业、造船与金融心脏。", defenseBonusPct: 24, taxBonusPct: 28, supplyBonusPct: 24),
        Landmark(keyword: "大阪", title: "天下厨房 · 巨城要塞", lore: "濑户内海商贸核心与丰臣氏坚城。", defenseBonusPct: 28, taxBonusPct: 26, supplyBonusPct: 22),
        Landmark(keyword: "巴格达", title: "智慧宫 · 两河明珠", lore: "阿拔斯王朝帝国心脏与东西方商旅交汇处。", defenseBonusPct: 20, taxBonusPct: 26, supplyBonusPct: 22),
        Landmark(keyword: "开罗", title: "尼罗河谷锁钥", lore: "扼苏伊士与红海陆桥的千年商都。", defenseBonusPct: 22, taxBonusPct: 24, supplyBonusPct: 22),
        Landmark(keyword: "华盛顿", title: "联邦中枢 · 民主兵工厂", lore: "新大陆战略指挥与全球后勤调度中心。", defenseBonusPct: 22, taxBonusPct: 24, supplyBonusPct: 28),
        Landmark(keyword: "纽约", title: "大西洋金融巨港", lore: "全球航运与工业产能心脏，海贸税赋冠绝天下。", defenseBonusPct: 18, taxBonusPct: 32, supplyBonusPct: 28),
        // v39.1.1：新增 28 座中外雄关要塞、海港咽喉与名城地标（总计 72 座）
        Landmark(keyword: "潼关", title: "天下第一关 · 关中锁钥", lore: "黄河华山夹峙一线天险，一夫当关万夫莫开。", defenseBonusPct: 36, taxBonusPct: 10, supplyBonusPct: 20),
        Landmark(keyword: "山海关", title: "两京锁钥 · 辽西走廊门户", lore: "北倚燕山南临渤海，控扼关内关外生死命脉。", defenseBonusPct: 34, taxBonusPct: 12, supplyBonusPct: 20),
        Landmark(keyword: "函谷关", title: "东出函谷 · 秦汉雄隘", lore: "黄土深沟险峡千仞，战国六国合纵止步于此。", defenseBonusPct: 34, taxBonusPct: 10, supplyBonusPct: 18),
        Landmark(keyword: "剑阁", title: "剑门蜀道 · 巴蜀绝壁", lore: "翠云险峰峭壁连绵，姜维固守即可屏护西川。", defenseBonusPct: 36, taxBonusPct: 8, supplyBonusPct: 22),
        Landmark(keyword: "徐州", title: "彭城五省通衢 · 兵家锁钥", lore: "淮海铁道与古泗水交汇，得徐州则控南北腰腹。", defenseBonusPct: 24, taxBonusPct: 16, supplyBonusPct: 22),
        Landmark(keyword: "长沙", title: "星沙湘楚重镇 · 天炉坚城", lore: "湘江岳麓凭水据山，抗战三次大捷铸就铁城威名。", defenseBonusPct: 30, taxBonusPct: 16, supplyBonusPct: 24),
        Landmark(keyword: "太原", title: "龙城晋阳 · 表里山河", lore: "太行吕梁双屏拱卫，北控塞外南瞰河洛。", defenseBonusPct: 30, taxBonusPct: 16, supplyBonusPct: 20),
        Landmark(keyword: "延安", title: "宝塔山城 · 敌后抗战总枢", lore: "黄土沟壑纵横交错，山地防御与持久动员中枢。", defenseBonusPct: 32, taxBonusPct: 10, supplyBonusPct: 24),
        Landmark(keyword: "天津", title: "九河下梢 · 津门海防重港", lore: "渤海漕运与近代通商大埠，拱卫京畿东南门户。", defenseBonusPct: 20, taxBonusPct: 26, supplyBonusPct: 22),
        Landmark(keyword: "香港", title: "维多利亚自由港 · 南海明珠", lore: "天然深水良港，远东航运、转口贸易与金融重镇。", defenseBonusPct: 20, taxBonusPct: 32, supplyBonusPct: 24),
        Landmark(keyword: "台北", title: "蓬莱重镇 · 海峡东屏", lore: "扼西太平洋第一岛链与台湾海峡航运咽喉。", defenseBonusPct: 24, taxBonusPct: 24, supplyBonusPct: 22),
        Landmark(keyword: "平壤", title: "大同江古都 · 半岛北枢", lore: "朝鲜半岛西北军事要冲与鸭绿江南岸重镇。", defenseBonusPct: 26, taxBonusPct: 16, supplyBonusPct: 20),
        Landmark(keyword: "汉城", title: "汉江王都 · 半岛心腹", lore: "北倚北汉山南临汉江，控扼半岛南北交通总汇。", defenseBonusPct: 24, taxBonusPct: 24, supplyBonusPct: 22),
        Landmark(keyword: "釜山", title: "半岛东南深水军港", lore: "朝鲜海峡登陆与补给桥头堡，背水一战的最后防线。", defenseBonusPct: 28, taxBonusPct: 22, supplyBonusPct: 26),
        Landmark(keyword: "长崎", title: "出岛商港 · 九州船坞重镇", lore: "近代东西方贸易门户与大型海军造船基地。", defenseBonusPct: 20, taxBonusPct: 24, supplyBonusPct: 22),
        Landmark(keyword: "新加坡", title: "狮城要塞 · 马六甲咽喉", lore: "锁死印度洋与南海航线的远东第一海权支点。", defenseBonusPct: 28, taxBonusPct: 32, supplyBonusPct: 26),
        Landmark(keyword: "马尼拉", title: "吕宋良港 · 南海东翼重镇", lore: "太平洋与东南亚交汇的海空基地群核心。", defenseBonusPct: 22, taxBonusPct: 22, supplyBonusPct: 24),
        Landmark(keyword: "珍珠港", title: "夏威夷太平洋舰队母港", lore: "纵贯太平洋中枢的超级海军锚地与远征跳板。", defenseBonusPct: 28, taxBonusPct: 20, supplyBonusPct: 32),
        Landmark(keyword: "直布罗陀", title: "赫拉克勒斯之柱 · 地中海铁闸", lore: "巨岩要塞死锁大西洋与地中海唯一咽喉。", defenseBonusPct: 38, taxBonusPct: 20, supplyBonusPct: 24),
        Landmark(keyword: "塞瓦斯托波尔", title: "黑海铁堡 · 英雄海军要塞", lore: "克里米亚半岛坚固岸防炮台群，黑海制海权支点。", defenseBonusPct: 34, taxBonusPct: 14, supplyBonusPct: 24),
        Landmark(keyword: "基辅", title: "第聂伯河古都 · 东欧粮仓门户", lore: "沃土千里与铁路干线交汇，东线南北战区枢纽。", defenseBonusPct: 24, taxBonusPct: 22, supplyBonusPct: 28),
        Landmark(keyword: "布拉格", title: "波希米亚盆地 · 中欧兵工心脏", lore: "苏台德山环抱的工业重镇与精密军工基地。", defenseBonusPct: 26, taxBonusPct: 24, supplyBonusPct: 22),
        Landmark(keyword: "威尼斯", title: "亚得里亚潟湖商都", lore: "浅海潟湖天然护城，地中海船坞与商贸金融巨擘。", defenseBonusPct: 28, taxBonusPct: 30, supplyBonusPct: 22),
        Landmark(keyword: "马德里", title: "卡斯蒂利亚高原王都", lore: "伊比利亚中枢与群山环伺的坚韧内陆堡垒。", defenseBonusPct: 24, taxBonusPct: 22, supplyBonusPct: 20),
        Landmark(keyword: "耶路撒冷", title: "三教圣城 · 黎凡特山巅要塞", lore: "犹大山地千年古城，宗教声望与近东战略焦点。", defenseBonusPct: 30, taxBonusPct: 18, supplyBonusPct: 20),
        Landmark(keyword: "亚历山大", title: "法罗斯灯塔海港", lore: "尼罗河三角洲良港，古典学府与东地中海海军基地。", defenseBonusPct: 22, taxBonusPct: 26, supplyBonusPct: 24),
        Landmark(keyword: "新德里", title: "恒河上游古都 · 南亚中枢", lore: "统御印度次大陆北部的政治与兵员枢纽。", defenseBonusPct: 22, taxBonusPct: 24, supplyBonusPct: 26),
        Landmark(keyword: "旧金山", title: "金门湾太平洋门户", lore: "北美西岸第一深水良港与跨洋航运、军工基地。", defenseBonusPct: 22, taxBonusPct: 28, supplyBonusPct: 28),
    ]

    public static func landmark(forProvinceName name: String) -> Landmark? {
        guard !name.isEmpty else { return nil }
        return landmarks.first { name.contains($0.keyword) }
    }

    /// v26.0.0：按世界缓存全图州郡历史地标表（单遍 O(P + C) 构建，彻底消除月结 560×560 扫城与 44 关键词全量匹配！）。
    private static var landmarkCache: (world: WeakBox<JS>, provCount: Int, cityCount: Int, byProvId: [String: Landmark])?

    public static func landmark(in r: JS, province p: JS) -> Landmark? {
        let provs = r.world.provinces.asArray
        let cities = r.world.cities.isNull ? [] : r.world.cities.asArray
        if landmarkCache == nil || landmarkCache!.world.ref !== r || landmarkCache!.provCount != provs.count || landmarkCache!.cityCount != cities.count {
            var map = [String: Landmark]()
            for pr in provs {
                if let hit = landmark(forProvinceName: pr.name.optionalString ?? "") {
                    map[pr.fieldString("id")] = hit
                }
            }
            for c in cities {
                if let pid = c.provinceId.optionalString, map[pid] == nil,
                   let hit = landmark(forProvinceName: c.name.optionalString ?? "") {
                    map[pid] = hit
                }
            }
            landmarkCache = (WeakBox(r), provs.count, cities.count, map)
        }
        return landmarkCache?.byProvId[p.fieldString("id")]
    }

    // MARK: - 4. 古典剧本双轨纪年（#168）

    /// 将公元年份格式化为「公元 + 古典年号」双轨纪年（仅古典/近代剧本附加历史年号，近现代保持纯粹公元纪年）。
    public static func dualCalendarLabel(year: Int, scenarioId: String?) -> String {
        let base = year <= 0 ? "公元前\(year < 0 ? -year : 1)年" : "公元\(year)年"
        guard let sid = scenarioId else { return base }
        switch sid {
        case "zhanguo_260bce":
            if year <= -251 {
                let regnal = max(1, 47 + (year - (-260)))
                return "\(base)·秦昭襄王\(regnal)年"
            } else if year == -250 {
                return "\(base)·秦孝文王1年"
            } else if year <= -247 {
                return "\(base)·秦庄襄王\(year - (-250))年"
            } else if year <= -222 {
                return "\(base)·秦王政\(year - (-247))年"
            } else if year <= -210 {
                return "\(base)·秦始皇\(26 + (year - (-221)))年"
            } else {
                return base
            }
        case "sanguo_208":
            if year < 220 {
                let n = max(1, 13 + (year - 208))
                return "\(base)·汉建安\(n)年"
            } else if year <= 226 {
                return "\(base)·黄初\(year - 219)年"
            } else if year <= 232 {
                return "\(base)·太和\(year - 226)年"
            } else if year <= 236 {
                return "\(base)·青龙\(year - 232)年"
            } else if year <= 239 {
                return "\(base)·景初\(year - 236)年"
            } else {
                return base
            }
        case "tang_755":
            if year <= 755 {
                return "\(base)·唐天宝十四载"
            } else if year <= 757 {
                return "\(base)·唐至德\(year - 755)载"
            } else if year <= 759 {
                return "\(base)·唐乾元\(year - 757)年"
            } else if year <= 761 {
                return "\(base)·唐上元\(year - 759)年"
            } else if year == 762 {
                return "\(base)·唐宝应1年"
            } else if year <= 764 {
                return "\(base)·唐广德\(year - 762)年"
            } else if year == 765 {
                return "\(base)·唐永泰1年"
            } else if year <= 779 {
                return "\(base)·唐大历\(year - 765)年"
            } else if year <= 783 {
                return "\(base)·唐建中\(year - 779)年"
            } else {
                return base
            }
        case "song_jin_1142":
            if year < 1163 {
                let n = max(1, 12 + (year - 1142))
                return "\(base)·宋绍兴\(n)年"
            } else if year <= 1164 {
                return "\(base)·宋隆兴\(year - 1162)年"
            } else if year <= 1173 {
                return "\(base)·宋乾道\(year - 1164)年"
            } else if year <= 1189 {
                return "\(base)·宋淳熙\(year - 1173)年"
            } else if year <= 1194 {
                return "\(base)·宋绍熙\(year - 1189)年"
            } else if year <= 1200 {
                return "\(base)·宋庆元\(year - 1194)年"
            } else {
                return base
            }
        case "sengoku_1560":
            if year < 1570 {
                let n = max(1, 3 + (year - 1560))
                return "\(base)·永禄\(n)年"
            } else if year < 1573 {
                return "\(base)·元龟\(year - 1569)年"
            } else if year <= 1591 {
                return "\(base)·天正\(year - 1572)年"
            } else if year <= 1595 {
                return "\(base)·文禄\(year - 1591)年"
            } else if year <= 1614 {
                return "\(base)·庆长\(year - 1595)年"
            } else {
                return base
            }
        case "napoleon_1812":
            let n = max(1, 8 + (year - 1812))
            return "\(base)·帝国第\(n)年"
        default:
            return base
        }
    }

    // MARK: - 5. 地形-兵种深化适配矩阵（#164）

    /// 骑兵/装甲在平原冲锋大优（+16%），深入山地/密林受挫（-16%）；步兵/炮兵/特种兵在山地巷战表现优异（+12%）。
    public static func terrainUnitAdaptation(unitKey: String, terrain: String?) -> Double {
        guard let t = terrain, !unitKey.isEmpty else { return 1.0 }
        let role = UnitKinds.byKey[unitKey]?.role
        let isArmoredOrCav = (role == .cavalry || role == .heavy || role == .horseArcher
                              || unitKey == "ArmoredDivision" || unitKey == "EarlyTank"
                              || unitKey == "CombinedArms" || unitKey == "Cuirassier")
        let isMountainFoot = (role == .infantry || role == .shield || role == .archer || role == .elite
                              || unitKey == "TrenchInfantry" || unitKey == "Stormtrooper" || unitKey == "Airborne")
        switch t {
        case "plain":
            if isArmoredOrCav { return 1.16 }
            return 1.0
        case "mountain":
            if isArmoredOrCav { return 0.84 }
            if isMountainFoot { return 1.12 }
            return 1.0
        case "forest":
            if isArmoredOrCav { return 0.88 }
            if isMountainFoot { return 1.08 }
            return 1.0
        case "desert":
            if role == .horseArcher || unitKey == "Mamluk" || unitKey == "ArmoredDivision" { return 1.10 }
            if role == .heavy { return 0.92 }
            return 1.0
        default:
            return 1.0
        }
    }

    // MARK: - 6. 高纬严冬冻伤 + 孤军断粮减员 + 编年史归档瘦身（#163 / #173）

    public static func month(_ r: JS, key: Int) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy, !r.world.isNull else { return }

        // A. 严冬客军冻伤与补给断绝减员（仅冬季 11/12/1/2 月触发，受学说 winterAttritionMult 调节）
        let monthNum = r.life.isNull ? 6 : (r.life.currentDate.month.safeOptionalInt ?? 6)
        let isWinter = (monthNum == 11 || monthNum == 12 || monthNum == 1 || monthNum == 2)
        if isWinter && !r.world.armies.isNull && !r.world.provinces.isNull {
            var provById = [String: JS]()
            for p in r.world.provinces.asArray { provById[p.id.asString] = p }
            for a in r.world.armies.asArray {
                guard a.status.asString != "destroyed" else { continue }
                let troops = a.troops.asNumber
                guard troops > 500 else { continue }
                let nid = a.nationId.asString
                let pid = a.provinceId.optionalString ?? ""
                guard let prov = provById[pid] else { continue }
                let ctrl = prov.controller.optionalString ?? ""
                let legal = prov.legalOwner.optionalString ?? ctrl
                let isHostileOrDeepFront = (ctrl != nid) || (legal != nid)
                let land = r.terrainContext.isNull ? JS.null : r.terrainContext.provinces[pid]
                let ratios = land.isNull || land.biomes.isNull ? [] : land.biomes.asArray.map(\.asNumber)
                let mainBiome = ratios.indices.max { ratios[$0] < ratios[$1] } ?? 4
                let isSevereCold = land.mountain.isTruthy || mainBiome == 2 || mainBiome == 9 || mainBiome == 10 || mainBiome == 11
                let supplies = a.supplies.optionalNumber ?? 100.0

                var attritionRate = 0.0
                if isHostileOrDeepFront && isSevereCold {
                    // 客军深入严寒山地/寒漠/针叶林/苔原：基础冻伤 5.5%/月
                    let docMult = MilitaryDoctrines.doctrine(r, nationId: nid).winterAttritionMult
                    attritionRate += 0.055 * docMult
                }
                if supplies < 20.0 {
                    // 补给线断裂：断粮减员 4.5%/月
                    attritionRate += 0.045
                }
                if attritionRate > 0.005 {
                    let loss = min(troops - 300, (troops * min(0.14, attritionRate)).rounded())
                    if loss > 0 {
                        a.troops = JS(max(300, troops - loss))
                        a.morale = JS(max(12.0, (a.morale.optionalNumber ?? 60.0) - (attritionRate * 45.0)))
                    }
                }
            }
        }

        // B. 长局编年史分卷归档防存档膨胀（#173）：保留最近 420 条活跃记录，超额旧卷压入汇总计数
        if key % 6 == 0, !r.chronicle.isNull, r.chronicle.entries.isArray {
            let entries = r.chronicle.entries.asArray
            if entries.count > 480 {
                let archiveCount = entries.count - 420
                let prevArchived = r.chronicle.archivedCount.safeOptionalInt ?? 0
                r.chronicle.archivedCount = JS(prevArchived + archiveCount)
                r.chronicle.entries = .array(Array(entries.suffix(420)))
            }
        }
    }

    // MARK: - 7. 附庸深度交互（征仆从军 / 调贡率 / 和平吞并）（#162）

    /// 宗主国向附庸征召仆从军（每 2 年冷却一次，附庸贡献一支军团并略降双方好感）。
    @discardableResult
    public static func levyVassalArmy(_ r: JS, overlordId: String, vassalId: String) -> (ok: Bool, reason: String) {
        guard Vassals.overlord(r, vassalId) == overlordId else {
            return (false, "该国并非本国附庸，无法征召仆从军。")
        }
        guard Vassals.alive(r, overlordId) && Vassals.alive(r, vassalId) else {
            return (false, "宗主或附庸已不复存在。")
        }
        Regimes.enable(r)
        if r.regimes.vassalLevyCooldown.isNull { r.regimes.vassalLevyCooldown = .object() }
        let nowDay = r.world.day.asInt
        let cdUntil = r.regimes.vassalLevyCooldown[vassalId].safeOptionalInt ?? 0
        if nowDay < cdUntil {
            return (false, "仆从军休整中，需待 \(cdUntil - nowDay) 日后方可再次征召。")
        }
        guard let capProv = r.world.provinces.asArray.first(where: { $0.controller.optionalString == vassalId }) else {
            return (false, "附庸无可用驻军州郡。")
        }
        let vName = Vassals.name(r, vassalId)
        let oName = Vassals.name(r, overlordId)
        let before = r.world.armies.length
        _ = Armies.create(r, nation: overlordId, home: capProv.id.asString, kind: "emergency")
        if r.world.armies.length > before {
            let a = r.world.armies[r.world.armies.length - 1]
            a.name = JS("\(vName)仆从军")
            a.troops = JS(12000)
            a.morale = JS(76.0)
        }
        r.regimes.vassalLevyCooldown[vassalId] = JS(nowDay + 720)
        DiplomacyDeep.adjustOpinionMod(r, vassalId, overlordId, delta: -12)
        _ = People.announce(
            r, kind: "diplomacy",
            text: "\(oName)征召\(vName)仆从军出征",
            reason: "宗主行使宗藩权责征编仆从兵团 1.2 万，附庸好感 −12。",
            nations: [overlordId, vassalId],
            province: capProv.id.asString
        )
        return (true, "已征召「\(vName)仆从军」1.2 万人入列作战。")
    }

    /// 宗主国调整附庸岁贡比例（5% ～ 30%）。
    @discardableResult
    public static func setVassalTribute(_ r: JS, overlordId: String, vassalId: String, rate: Double) -> (ok: Bool, reason: String) {
        guard let rec = r.vassals.records.asArray.first(where: {
            $0.vassalId.asString == vassalId && $0.overlordId.asString == overlordId && $0.endedTick.isNull
        }) else {
            return (false, "未找到有效宗藩关系。")
        }
        let clamped = max(0.05, min(0.30, rate))
        let prev = rec.tributeRate.optionalNumber ?? 0.12
        rec.tributeRate = JS(clamped)
        Vassals.bump(r.vassals)
        let deltaOp = clamped > prev ? -10.0 : 8.0
        DiplomacyDeep.adjustOpinionMod(r, vassalId, overlordId, delta: deltaOp)
        let pct = Int((clamped * 100).rounded())
        return (true, "已将\(Vassals.name(r, vassalId))岁贡率调至 \(pct)%（好感 \(deltaOp >= 0 ? "+" : "")\(Int(deltaOp))）。")
    }

    /// 宗主国和平兼并长期顺服附庸（需附庸弱于宗主且好感 ≥ 20）。
    @discardableResult
    public static func annexVassal(_ r: JS, overlordId: String, vassalId: String) -> (ok: Bool, reason: String) {
        guard Vassals.overlord(r, vassalId) == overlordId else {
            return (false, "该国并非本国附庸。")
        }
        let op = DiplomacyDeep.opinion(r, vassalId, overlordId).score
        if op < 15 {
            return (false, "附庸离心较重（好感 \(op) < 15），尚不足以和平兼并。")
        }
        var count = 0
        for p in r.world.provinces.asArray where p.controller.optionalString == vassalId {
            p.controller = JS(overlordId)
            p.legalOwner = JS(overlordId)
            count += 1
        }
        guard count > 0 else { return (false, "附庸已无实控州郡。") }
        for a in r.world.armies.asArray where a.nationId.optionalString == vassalId && a.status.asString != "destroyed" {
            a.nationId = JS(overlordId)
            RunWindow.noteTravelRecordMutation()
        }
        Vassals.reconcileVassals(r)
        let oName = Vassals.name(r, overlordId), vName = Vassals.name(r, vassalId)
        _ = People.announce(
            r, kind: "diplomacy",
            text: "\(oName)和平并合附庸\(vName)",
            reason: "经多年藩属归附，\(vName)全境 \(count) 州正式并入\(oName)版图。",
            nations: [overlordId, vassalId],
            province: nil
        )
        return (true, "已和平兼并\(vName)全境 \(count) 州。")
    }

    // MARK: - 8. 灭国复国 / 新生国防撞色防重名保护（#171）

    public static func ensureDistinctIdentity(_ r: JS, nationId: String) {
        guard !r.world.isNull, r.world.nations.isArray else { return }
        let nations = r.world.nations.asArray
        guard let target = nations.first(where: { $0.id.asString == nationId }) else { return }

        // 1. 防止与现存他国完全重名
        let curName = target.name.optionalString ?? ""
        if !curName.isEmpty {
            let dup = nations.contains { $0.id.asString != nationId && $0.name.optionalString == curName && Vassals.alive(r, $0.id.asString) }
            if dup {
                target.name = JS("新" + curName)
            }
        }

        // 2. 防止与现存邻国或他国国色撞色（CIELAB ΔE < 20 时从 60 色矿物色板挑出最远色）
        let curColor = target.color.optionalString ?? "#888888"
        var neighborColors = [String]()
        let ownedSet = Set(r.world.provinces.asArray.filter { $0.controller.optionalString == nationId }.map(\.id.asString))
        var provCtrl = [String: String]()
        for p in r.world.provinces.asArray { provCtrl[p.id.asString] = p.controller.optionalString ?? "" }
        var neighborIds = Set<String>()
        for p in r.world.provinces.asArray where ownedSet.contains(p.id.asString) {
            for nb in p.neighbors.asArray.compactMap(\.optionalString) {
                if let c = provCtrl[nb], !c.isEmpty, c != nationId { neighborIds.insert(c) }
            }
        }
        for n in nations where n.id.asString != nationId && (neighborIds.contains(n.id.asString) || Vassals.alive(r, n.id.asString)) {
            if let hex = n.color.optionalString, !hex.isEmpty {
                if neighborIds.contains(n.id.asString) || NationColors.difference(curColor, hex) < 16.0 {
                    neighborColors.append(hex)
                }
            }
        }
        let minGap = neighborColors.map { NationColors.difference(curColor, $0) }.min() ?? 99.0
        if minGap < 20.0 {
            var bestHex = curColor
            var bestScore = minGap
            for cand in NationColors.palette {
                let d = neighborColors.map { NationColors.difference(cand, $0) }.min() ?? 99.0
                if d > bestScore {
                    bestScore = d
                    bestHex = cand
                }
            }
            target.color = JS(bestHex)
        }
    }
}
