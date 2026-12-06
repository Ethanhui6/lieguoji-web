import Foundation

/// 党派政治、家族对抗、国债与持续性天灾 (app rules; every draw is a hash of the state and the month, so a
/// world replays the same).
extension Regimes {
    // MARK: 党纲

    /// A party's line: where it stands (axis, left to right), its policies, and what they do while it governs.
    public struct Platform: Sendable {
        public let name: String, axis: Double, policies: [String]
        public var temper = 1.0, income = 0.0, destiny = 0.0, attack = 0.0, defense = 0.0, growth = 0.0, corruption = 0.0
        public var text: String {
            var out = [String]()
            if temper != 1 { out.append("开战意愿 ×\(String(format: "%.2f", temper))") }
            if income != 0 { out.append("岁入 \(income > 0 ? "+" : "")\(Int(income))%") }
            if attack != 0 { out.append("进攻 +\(Int(attack))%") }
            if defense != 0 { out.append("受伤 −\(Int(defense))%") }
            if destiny != 0 { out.append("国运每年 \(destiny > 0 ? "+" : "")\(String(format: "%.1f", destiny * 12))") }
            if growth != 0 { out.append("人口年增 +\(String(format: "%.1f", growth))%") }
            if corruption != 0 { out.append("腐化 \(corruption > 0 ? "+" : "")\(Int(corruption))") }
            return out.joined(separator: "，")
        }
    }
    static let platforms: [String: Platform] = [
        "共产主义": Platform(name: "共产主义", axis: -3, policies: ["计划经济", "土地公有", "工人委员会"], temper: 1.1, income: 4, corruption: 6),
        "社会民主": Platform(name: "社会民主", axis: -2, policies: ["福利国家", "累进税制", "工会权利"], temper: 0.9, income: -2, destiny: 0.05, growth: 0.3),
        "农民派": Platform(name: "农民派", axis: -1, policies: ["减租减息", "垦荒屯田", "乡村自治"], income: 2, growth: 0.5),
        "改革派": Platform(name: "改革派", axis: -0.5, policies: ["整顿吏治", "革新法度", "兴办学堂"], temper: 1.05, income: 3, corruption: -8),
        "自由主义": Platform(name: "自由主义", axis: 0.5, policies: ["自由贸易", "公民权利", "小政府"], temper: 0.9, income: 6),
        "商业派": Platform(name: "商业派", axis: 1, policies: ["减税通商", "开放港口", "特许公司"], temper: 0.9, income: 8, corruption: 4),
        "保守主义": Platform(name: "保守主义", axis: 1.5, policies: ["维护传统", "财政稳健", "强军守土"], temper: 0.95, destiny: 0.08, defense: 4),
        "宗教保守": Platform(name: "宗教保守", axis: 2, policies: ["政教协和", "道德立法", "传教兴学"], destiny: 0.12, growth: 0.1),
        "君主派": Platform(name: "君主派", axis: 2.2, policies: ["拥护王室", "贵族特权", "传统秩序"], destiny: 0.1),
        "军人派": Platform(name: "军人派", axis: 2.6, policies: ["军费优先", "军官干政", "扩编征兵"], temper: 1.2, income: -3, attack: 6, defense: 4),
        "民族主义": Platform(name: "民族主义", axis: 2.8, policies: ["民族统一", "关税壁垒", "扩军备战"], temper: 1.2, income: -2, attack: 5),
        "法西斯": Platform(name: "法西斯", axis: 3.5, policies: ["领袖原则", "全民动员", "对外扩张"], temper: 1.4, income: -4, destiny: -0.05, attack: 10, corruption: 8),
    ]
    /// Each party's line.
    static let partyLine: [String: String] = [
        // 通用
        "自由党": "自由主义", "保守党": "保守主义", "民主党": "社会民主", "共和党": "商业派", "进步党": "改革派", "人民党": "农民派", "国民党": "民族主义", "社会党": "社会民主",
        "工党": "社会民主", "民族党": "民族主义", "联邦党": "保守主义", "改革党": "改革派", "农民党": "农民派", "统一党": "民族主义", "立宪党": "保守主义", "公民党": "自由主义",
        "共产党": "共产主义", "社会民主党": "社会民主", "自由民主党": "自由主义", "基督教民主党": "宗教保守", "绿党": "社会民主", "保王党": "君主派", "军人党": "军人派", "法西斯党": "法西斯", "民族阵线": "民族主义",
        // 寡头与一党
        "元老派": "保守主义", "商人公会": "商业派", "贵族院派": "君主派", "将门派": "军人派", "劳动党": "共产主义", "革命党": "共产主义", "国家法西斯党": "法西斯", "纳粹党": "法西斯",
        // 中华
        "中国国民党": "民族主义", "中国共产党": "共产主义", "中国青年党": "民族主义", "民主同盟": "自由主义", "致公党": "商业派", "立宪派": "保守主义", "北洋军人派": "军人派", "农工党": "农民派",
        // 日本
        "立宪政友会": "保守主义", "立宪民政党": "自由主义", "大政翼赞会": "法西斯", "日本共产党": "共产主义", "社会大众党": "社会民主", "皇道派": "军人派",
        // 英格兰
        "辉格党": "自由主义", "托利党": "保守主义", "英国法西斯联盟": "法西斯",
        // 日耳曼
        "德国社会民主党": "社会民主", "中央党": "宗教保守", "德国共产党": "共产主义", "德国民族人民党": "民族主义", "基督教民主联盟": "宗教保守",
        // 法兰西
        "雅各宾派": "改革派", "吉伦特派": "自由主义", "正统保王派": "君主派", "激进党": "改革派", "法国共产党": "共产主义", "法兰西行动": "法西斯",
        // 意大利
        "意大利共产党": "共产主义", "天主教民主党": "宗教保守", "意大利社会党": "社会民主",
        // 斯拉夫
        "布尔什维克": "共产主义", "孟什维克": "社会民主", "社会革命党": "农民派", "立宪民主党": "自由主义", "十月党": "保守主义", "黑色百人团": "民族主义", "白军派": "军人派",
        // 阿拉伯、波斯、突厥
        "复兴党": "民族主义", "穆斯林兄弟会": "宗教保守", "华夫脱党": "自由主义", "自由军官团": "军人派", "图德党": "共产主义", "伊斯兰共和党": "宗教保守",
        "共和人民党": "改革派", "团结进步委员会": "民族主义", "祖国党": "保守主义", "正义发展党": "宗教保守",
        // 西班牙、葡萄牙、尼德兰、波兰、匈牙利、北欧、罗马、希腊、朝鲜、越南、天竺、草原、美洲
        "长枪党": "法西斯", "共和左翼": "社会民主", "卡洛斯派": "君主派", "全国劳工联盟": "共产主义",
        "自由共和党": "自由主义", "正统王党": "君主派", "天主教中心党": "宗教保守", "殖民商团派": "商业派",
        "奥兰治派": "君主派", "议会共和派": "商业派", "新教联盟": "宗教保守", "工农联盟": "社会民主",
        "贵族联邦派": "君主派", "爱国改革党": "改革派", "农民自治党": "农民派", "波兰民族民主党": "民族主义",
        "独立自由党": "民族主义", "马扎尔保守党": "保守主义", "小农党": "农民派", "社会民主工党": "社会民主",
        "维京航海商党": "商业派", "北方农民联盟": "农民派", "北方社会民主党": "社会民主", "北方保守党": "保守主义",
        "元老院派": "保守主义", "平民派": "改革派", "骑士商团派": "商业派", "军团强人派": "军人派",
        "民主城邦派": "自由主义", "寡头贵族派": "保守主义", "海权联盟派": "商业派", "泛希腊民族党": "民族主义",
        "士林清议派": "保守主义", "开化维新党": "改革派", "独立协会": "民族主义", "东学农党": "农民派",
        "大越维新会": "改革派", "越盟独立党": "民族主义", "儒臣保守派": "保守主义", "南方商团派": "商业派",
        "国民大会党": "民族主义", "王公贵族派": "君主派", "商贾行会党": "商业派", "印度社会党": "社会民主",
        "诸部那颜派": "保守主义", "草原革新党": "改革派", "商队联盟派": "商业派", "汗庭卫队派": "军人派",
        "寺院护法派": "宗教保守", "贵族世卿派": "君主派", "雪域改革党": "改革派", "商旅互市派": "商业派",
        "雄鹰武士派": "军人派", "太阳祭司派": "宗教保守", "城邦商盟派": "商业派", "平民革新派": "农民派",
        "保守革新党": "保守主义", "共和宪政党": "自由主义", "皇室卫道派": "君主派", "维新激进派": "改革派",
        "帝国自由党": "自由主义", "社会自由联盟": "自由主义", "工人先驱党": "共产主义", "国防强硬派": "军人派",
        // 历史剧本真实党派与朝堂派系（v6.0.0 全十剧本完整映射）
        "法家变法派": "改革派", "宗室勋贵派": "君主派", "客卿纵横派": "商业派", "胡服骑射派": "军人派",
        "宗室卿族派": "君主派", "合纵抗秦派": "民族主义", "稷下清议派": "改革派", "田氏宗族派": "君主派",
        "重商渔盐派": "商业派", "春申门客派": "改革派", "屈景昭旧族": "君主派", "抗秦主战派": "军人派",
        "信陵义士派": "民族主义", "魏宗室保守派": "保守主义", "合纵连横派": "自由主义", "法家申韩派": "改革派",
        "世卿旧贵派": "君主派", "复仇强军派": "军人派", "姬姓宗室派": "君主派", "单于王庭派": "军人派",
        "左右贤王部": "保守主义", "闽越水师派": "商业派", "部族长老派": "保守主义", "西羌部帅派": "军人派",
        "草原牧主派": "保守主义", "唯才是举派": "改革派", "颍川士族派": "保守主义", "谯沛将门派": "军人派",
        "江东世族派": "保守主义", "淮泗功臣派": "军人派", "孙氏宗亲派": "君主派", "荆楚元勋派": "军人派",
        "兴复汉室派": "民族主义", "东州益州派": "保守主义", "益州本土派": "保守主义", "东州客籍派": "改革派",
        "凉州铁骑派": "军人派", "五斗米道派": "宗教保守", "辽东世守派": "保守主义", "鲜卑诸部派": "军人派",
        "交州儒商派": "商业派", "关陇将门派": "军人派", "山东士族派": "保守主义", "科举新进派": "改革派",
        "吐蕃赞普派": "君主派", "大相世卿派": "保守主义", "回纥汗庭派": "军人派", "南诏王族派": "君主派",
        "渤海勋贵派": "保守主义", "骨品贵族派": "君主派", "阿拔斯哈里发派": "宗教保守", "呼罗珊军团派": "军人派",
        "女真猛安派": "军人派", "完颜宗室派": "君主派", "汉化文治派": "改革派", "主战北伐派": "民族主义",
        "主和议款派": "保守主义", "理学清议派": "改革派", "党项王室派": "君主派", "段氏高氏派": "保守主义",
        "门阀文臣派": "保守主义", "萨迦教派": "宗教保守", "大越宗室派": "君主派",
        "尾张革新派": "改革派", "谱代家臣派": "军人派", "公家旧仪派": "君主派", "国人领主派": "保守主义",
        "水军海众派": "商业派", "一向宗门徒": "宗教保守",
        "波拿巴皇室": "君主派", "帝国元帅团": "军人派", "共和派": "改革派", "保王派": "君主派",
        "罗曼诺夫皇室": "君主派", "帝国近卫军": "军人派", "斯拉夫贵族派": "保守主义", "宫廷改革派": "改革派",
        "哈布斯堡宫廷": "君主派", "梅特涅保守派": "保守主义", "帝国军官团": "军人派", "容克贵族派": "保守主义",
        "军事改革派": "改革派", "霍亨索伦王党": "君主派", "西班牙王党": "君主派", "加的斯自由派": "自由主义",
        "游击爱国派": "民族主义", "布拉干萨王党": "君主派", "立宪自由派": "自由主义", "苏丹新军派": "改革派",
        "近卫军旧派": "军人派", "乌里玛教团": "宗教保守", "宫廷王党": "君主派", "贵族议会派": "保守主义",
        "市民自由派": "自由主义", "奥尔登堡王室": "君主派", "海运商团派": "商业派",
        "德意志保守党": "保守主义", "国家自由党": "自由主义", "基督教社会党": "宗教保守", "匈牙利独立党": "民族主义",
        "德意志自由党": "自由主义", "帝国皇室派": "君主派", "自由协和党": "自由主义", "宫廷保守派": "保守主义",
        "共和联盟": "保守主义", "立宪同志会": "自由主义", "藩阀军部派": "军人派", "自由联盟": "自由主义",
        "民族主义协会": "民族主义", "西班牙工人社会党": "社会民主", "圣保罗共和党": "商业派", "米纳斯共和党": "保守主义",
        "军官改革派": "军人派", "全国自治党": "保守主义", "激进公民联盟": "自由主义", "阿根廷社会党": "社会民主",
        "宪政军派": "改革派", "农民革命派": "农民派", "北方军阀派": "军人派",
        "国家社会主义德意志工人党": "法西斯", "苏联共产党": "共产主义", "激进社会党": "改革派", "工人国际法国支部": "社会民主",
        "民主联盟": "保守主义", "萨纳齐亚阵营": "军人派", "波兰人民党": "农民派", "波兰国家党": "民族主义",
        "西班牙长枪党": "法西斯", "芬兰社会民主党": "社会民主", "芬兰农民联盟": "农民派", "民族联合党": "保守主义",
        "瑞典社会民主党": "社会民主", "自由人民党": "自由主义", "右翼保守党": "保守主义", "挪威工党": "社会民主",
        "挪威保守党": "保守主义", "挪威自由党": "自由主义", "天主教国家党": "宗教保守", "自由国家党": "自由主义",
        "国家复兴阵线": "君主派", "国家农民党": "农民派", "铁卫团": "法西斯", "匈牙利生活党": "保守主义",
        "独立小农党": "农民派", "箭十字党": "法西斯", "南斯拉夫激进联盟": "保守主义", "克罗地亚农民党": "农民派",
        "南斯拉夫共产党": "共产主义", "八四政权派": "军人派", "希腊自由党": "自由主义", "希腊人民党": "君主派",
        "独立民主派": "自由主义",
        "国民党中央派": "民族主义", "桂系": "军人派", "晋绥系": "保守主义", "川军系": "军人派",
        "满洲国协和会": "法西斯", "殖民总督府": "保守主义", "缅甸自由同盟": "民族主义", "维希总督府": "保守主义",
        "越南独立同盟": "民族主义", "菲律宾国民党": "民族主义", "远东盟军司令部": "军人派", "人民党军人派": "军人派",
        "自由泰派": "自由主义",
        "人民共和运动": "宗教保守", "戴高乐联盟": "民族主义", "西欧自由联盟": "自由主义", "波兰统一工人党": "共产主义",
        "德国统一社会党": "共产主义", "捷克斯洛伐克共产党": "共产主义", "印度国民大会党": "民族主义", "印度共产党": "共产主义",
        "日本社会党": "社会民主", "国民民主党": "自由主义", "南斯拉夫共产主义者联盟": "共产主义", "阿拉伯复兴社会党": "民族主义",
        "巴西工党": "社会民主", "正义党": "民族主义", "全国民主联盟": "保守主义", "澳大利亚自由党": "保守主义",
        "澳大利亚工党": "社会民主", "澳大利亚乡村党": "农民派",
    ]
    /// 全部 26 文化专属历史党派库（每国开局抽选 4–6 个党派，议会光谱更立体）。
    static let partyPools: [String: [String]] = [
        "chinese": ["中国国民党", "中国共产党", "中国青年党", "民主同盟", "致公党", "立宪派", "北洋军人派", "农工党", "维新激进派", "士林清议派"],
        "japanese": ["立宪政友会", "立宪民政党", "大政翼赞会", "日本共产党", "社会大众党", "皇道派", "自由民主党", "维新激进派", "皇室卫道派"],
        "korean": ["开化维新党", "士林清议派", "独立协会", "东学农党", "自由民主党", "共产党", "军人党"],
        "vietnamese": ["大越维新会", "越盟独立党", "儒臣保守派", "南方商团派", "农民党", "共产党", "自由党"],
        "english": ["保守党", "自由党", "工党", "辉格党", "托利党", "英国法西斯联盟", "共产党", "社会自由联盟", "帝国自由党"],
        "german": ["纳粹党", "德国社会民主党", "中央党", "德国共产党", "德国民族人民党", "自由民主党", "基督教民主联盟", "绿党", "国防强硬派"],
        "french": ["雅各宾派", "吉伦特派", "正统保王派", "激进党", "社会党", "法国共产党", "法兰西行动", "共和宪政党", "国防强硬派"],
        "italian": ["国家法西斯党", "意大利共产党", "天主教民主党", "意大利社会党", "自由党", "骑士商团派", "正统王党", "改革党"],
        "roman": ["元老院派", "平民派", "骑士商团派", "军团强人派", "共和宪政党", "保守党", "自由党"],
        "greek": ["民主城邦派", "寡头贵族派", "海权联盟派", "泛希腊民族党", "社会党", "共产党", "自由党"],
        "slavic": ["布尔什维克", "孟什维克", "社会革命党", "立宪民主党", "十月党", "黑色百人团", "白军派", "农民党"],
        "polish": ["贵族联邦派", "爱国改革党", "农民自治党", "波兰民族民主党", "社会民主工党", "天主教中心党", "共产党"],
        "hungarian": ["独立自由党", "马扎尔保守党", "小农党", "社会民主工党", "天主教中心党", "民族阵线", "自由党"],
        "dutch": ["奥兰治派", "议会共和派", "新教联盟", "工农联盟", "自由党", "殖民商团派", "绿党"],
        "norse": ["维京航海商党", "北方农民联盟", "北方社会民主党", "北方保守党", "自由党", "绿党", "国防强硬派"],
        "spanish": ["长枪党", "共和左翼", "卡洛斯派", "全国劳工联盟", "社会党", "自由党", "天主教中心党"],
        "portuguese": ["自由共和党", "正统王党", "天主教中心党", "殖民商团派", "社会党", "共产党", "改革党"],
        "arab": ["复兴党", "穆斯林兄弟会", "华夫脱党", "自由军官团", "共产党", "商贾行会党", "改革党"],
        "egyptian": ["华夫脱党", "穆斯林兄弟会", "自由军官团", "民族党", "共产党", "自由党", "农民党"],
        "persian": ["图德党", "民族阵线", "伊斯兰共和党", "复兴党", "自由党", "立宪党", "王公贵族派"],
        "turkic": ["共和人民党", "团结进步委员会", "祖国党", "正义发展党", "共产党", "军人党", "自由党"],
        "indian": ["国民大会党", "王公贵族派", "商贾行会党", "印度社会党", "共产党", "农民党", "自由党"],
        "mongol": ["诸部那颜派", "草原革新党", "商队联盟派", "汗庭卫队派", "人民党", "农民党"],
        "tibetan": ["寺院护法派", "贵族世卿派", "雪域改革党", "商旅互市派", "人民党", "农民党"],
        "aztec": ["雄鹰武士派", "太阳祭司派", "城邦商盟派", "平民革新派", "人民党", "改革党"],
        "inca": ["太阳祭司派", "雄鹰武士派", "平民革新派", "城邦商盟派", "人民党", "保守党"],
    ]
    static let genericParties = ["自由党", "保守党", "社会民主党", "共和党", "进步党", "人民党", "民族党", "社会党", "工党", "联邦党", "改革党", "农民党", "统一党", "立宪党", "公民党",
                                 "共产党", "自由民主党", "基督教民主党", "绿党", "保王党", "军人党", "法西斯党", "民族阵线"]
    static func partyPool(_ r: JS, _ id: String) -> [String] { partyPools[r.civilization.nations[id].cultureId.optionalString ?? ""] ?? genericParties }
    private static let defaultReformPlatform = Platform(name: "改革派", axis: -0.5, policies: ["整顿吏治", "革新法度", "兴办学堂"], temper: 1.05, income: 3, corruption: -8)
    /// v15.0.0：完整意识形态与派系语义分类器（先查精确党名表，再按历史/现代关键词精准归类，彻底消灭 40+ 史实党派全部错落为「改革派」的失真！）
    public static func platform(_ party: String) -> Platform {
        if let exact = partyLine[party], let p = platforms[exact] { return p }
        let pick: (String) -> Platform = { key in platforms[key] ?? defaultReformPlatform }
        if party.contains("法西斯") || party.contains("纳粹") || party.contains("长枪") || party.contains("翼赞") || party.contains("箭十字") || party.contains("铁卫") || party.contains("协和会") {
            return pick("法西斯")
        }
        if party.contains("共产") || party.contains("布尔什维克") || party.contains("劳动党") || party.contains("革命党") || party.contains("工农") {
            return pick("共产主义")
        }
        if party.contains("社会党") || party.contains("社民") || party.contains("工党") || party.contains("人民阵线") || party.contains("劳工") {
            return pick("社会民主")
        }
        if party.contains("水军") || party.contains("海众") || party.contains("商") || party.contains("财阀") || party.contains("会合") || party.contains("渔盐") || party.contains("实业") {
            return pick("商业派")
        }
        if party.contains("宗教") || party.contains("一向宗") || party.contains("寺院") || party.contains("僧") || party.contains("道") || party.contains("教") || party.contains("天主") || party.contains("基督") || party.contains("噶厦") || party.contains("乌里玛") {
            return pick("宗教保守")
        }
        if party.contains("将门") || party.contains("军") || party.contains("武士") || party.contains("谱代") || party.contains("铁骑") || party.contains("司令") || party.contains("卫队") || party.contains("督办") || party.contains("主战") || party.contains("兵") || party.contains("系") || party.contains("萨纳齐亚") {
            return pick("军人派")
        }
        if party.contains("民族") || party.contains("独立") || party.contains("国民党") || party.contains("爱国") || party.contains("北伐") || party.contains("抗秦") || party.contains("复兴") || party.contains("国大党") {
            return pick("民族主义")
        }
        if party.contains("王室") || party.contains("皇室") || party.contains("宗室") || party.contains("公家") || party.contains("幕府") || party.contains("朝廷") || party.contains("赞普") || party.contains("王党") || party.contains("保王") || party.contains("皇族") || party.contains("旧族") {
            return pick("君主派")
        }
        if party.contains("农") || party.contains("乡") || party.contains("民粹") {
            return pick("农民派")
        }
        if party.contains("自由") || party.contains("民主") || party.contains("宪政") || party.contains("共和") {
            return pick("自由主义")
        }
        if party.contains("保守") || party.contains("总督") || party.contains("士族") || party.contains("国人") || party.contains("评定") || party.contains("旧贵") || party.contains("元老") || party.contains("省政府") || party.contains("主和") || party.contains("反革命") {
            return pick("保守主义")
        }
        return pick("改革派")
    }
    /// v15.0.0：两国执政党/朝堂路线意识形态外交亲和力（-18…+14，法西斯/共产主义/民主/君主阵营天然形成真实历史外交合纵与对立）。
    public static func ideologyAffinity(_ r: JS, _ a: String, _ b: String) -> Double {
        guard let pa = governing(r, a), let pb = governing(r, b) else { return 0 }
        let diff = abs(pa.axis - pb.axis)
        if pa.name == pb.name {
            return (pa.name == "法西斯" || pa.name == "共产主义") ? 14.0 : 8.0
        }
        if diff <= 1.0 { return 5.0 }
        if diff >= 5.0 { return -18.0 }
        if diff >= 3.5 { return -10.0 }
        if diff >= 2.2 { return -4.0 }
        return 0.0
    }
    /// The governing party's line, for a state with parties or classical court factions.
    static func governing(_ r: JS, _ id: String) -> Platform? {
        guard !r.regimes.isNull, !r.regimes.nations[id].isNull, !r.regimes.nations[id].parties.isNull else { return nil }
        guard let top = r.regimes.nations[id].parties.asArray.max(by: { $0.seats.asInt < $1.seats.asInt }) else { return nil }
        return platform(top.name.asString)
    }

    // MARK: 党派对抗

    static func draw(_ text: String) -> UInt32 {
        var h: UInt32 = 0x811c9dc5
        for u in text.utf8 { h = (h ^ UInt32(u)) &* 0x1000193 }
        h ^= h >> 13; h = h &* 0x5bd1e995; h ^= h >> 15
        return h
    }
    static func chance(_ text: String) -> Double { Double(draw(text)) / 4294967296 }
    /// Residual domestic political shock from a recent war defeat / territorial cession (decays over 36 months).
    static func defeatPenalty(_ r: JS, _ id: String) -> Double {
        guard !r.regimes.isNull, !r.regimes.nations[id].isNull else { return 0 }
        let b = r.regimes.nations[id]
        guard let shock = b.defeatShock.optionalNumber, shock.isFinite, shock > 0 else { return 0 }
        let rawTick = b.defeatTick.optionalNumber ?? 0
        let tick = rawTick.isFinite ? rawTick : 0
        let rawNow = r.clock.tick.optionalNumber ?? tick
        let now = rawNow.isFinite ? rawNow : tick
        let span = 36.0 * 30.0 * 120.0
        let rem = max(0.0, 1.0 - max(0.0, now - tick) / span)
        return shock * rem
    }
    /// How the country feels about its government, −1…1: lost land, recent war defeat, an empty treasury, corruption, debt.
    static func mood(_ r: JS, _ id: String) -> Double {
        var m = 0.1
        let lost = monthLostCount(r, id)
        m -= min(0.8, Double(lost) / 6)
        m -= defeatPenalty(r, id)
        let corruption = Finance.corruption(r, id)
        if corruption >= 40 { m -= 0.25 }
        let g = r.finance.nations[id].gold.optionalNumber ?? 0
        if !g.isFinite || g <= 0 { m -= 0.3 }
        if debtLevel(r, id) >= 2 { m -= 0.2 }
        return max(-1, min(1, m))
    }
    /// Moves seats between two parties, keeping the chamber at 100.
    private static func shift(_ list: [JS], from a: Int, to b: Int, _ n: Int) {
        let k = min(n, max(0, list[a].seats.asInt - 1))
        list[a].seats = JS(list[a].seats.asInt - k); list[b].seats = JS(list[b].seats.asInt + k)
    }
    /// A month of party politics (modern parliaments + classical court factions!).
    static func partyMonth(_ r: JS, _ n: JS, _ id: String, _ key: Int) {
        let s = style(r, id), b = book(r, id)
        // v15.0.0：除现代议会多党制外，古典帝国/王朝的朝堂派系（如法家/宗室、关陇/科举、主战/主和）亦随政局与战事真实消长！
        let isCourtFaction = !s.parties && !b.parties.isNull && b.parties.length >= 2
        guard (s.parties && s.single == nil || isCourtFaction), !b.parties.isNull, b.parties.length >= 2 else { return }
        var list = b.parties.asArray
        func order() -> [Int] { list.indices.sorted { list[$0].seats.asInt != list[$1].seats.asInt ? list[$0].seats.asInt > list[$1].seats.asInt : $0 < $1 } }
        var rank = order()
        let ruling = rank[0], opposition = rank[1], m = mood(r, id), name = n.name.asString
        func say(_ text: String, _ reason: String) { _ = People.announce(r, kind: "politics", text: text, reason: reason, nations: [id], province: nil) }
        func party(_ i: Int) -> String { list[i].name.asString }
        // The government's standing moves a seat or two every few months.
        if key % 3 == 0 {
            if m < -0.15 { shift(list, from: ruling, to: opposition, 1 + Int(-m * 3)) }
            else if m > 0.05, let small = rank.last, small != ruling { shift(list, from: small, to: ruling, 1) }
        }
        if isCourtFaction {
            // 古典朝堂派系：仅随战败失地与朝局温和此消彼长并按席位降序排列，不触发街头冲突或议会倒阁
            let tag = "\(id)|\(key)|court"
            if defeatPenalty(r, id) >= 0.20 && chance(tag) < 0.08 && list[ruling].seats.asInt < 65 {
                shift(list, from: ruling, to: opposition, 7)
                rank = order()
                if rank[0] == opposition {
                    say("\(name)朝局更迭，\(party(opposition))执掌朝纲", "边患失地引发朝议弹劾，\(party(opposition))（\(platform(party(opposition)).name)）取代\(party(ruling))主导朝政。")
                }
            }
            list.sort { $0.seats.asInt != $1.seats.asInt ? $0.seats.asInt > $1.seats.asInt : $0.name.asString < $1.name.asString }
            b.parties = .array(list)
            return
        }
        let historicalLocked = b.historicalPartiesLocked.isTruthy || (!r.regimes.isNull && !r.regimes.historicalScenarioId.isNull)
        let inOpeningGrace = historicalLocked && (r.world.day.optionalNumber ?? 0) < 36.0 * 30.0
        let tag = "\(id)|\(key)|party", roll = chance(tag)
        let far = list.indices.flatMap { i in list.indices.filter { j in j > i && abs(platform(party(i)).axis - platform(party(j)).axis) >= 3 && list[i].seats.asInt >= 10 && list[j].seats.asInt >= 10 }.map { (i, $0) } }
        if roll < 0.02, !far.isEmpty {
            // 街头对抗
            let (a, c) = far[Int(draw(tag + "a") % UInt32(far.count))]
            let winner = draw(tag + "w") % 2 == 0 ? a : c, loser = winner == a ? c : a
            shift(list, from: loser, to: winner, 3)
            let d = r.destiny.nations[id]
            if !d.isNull {
                let curD = d.destiny.optionalNumber.flatMap { $0.isFinite ? $0 : nil } ?? 0
                d.destiny = JS(max(0, curD - 1.5))
            }
            say("\(name)\(party(a))与\(party(c))爆发街头冲突", "\(platform(party(a)).name)与\(platform(party(c)).name)势不两立，流血冲突后\(party(winner))声势大涨（议席 +3），国运 −1.5。")
        } else if roll < (defeatPenalty(r, id) >= 0.22 ? 0.16 : 0.05), list[ruling].seats.asInt < 55, m < -0.1 {
            // 倒阁（战败割地后问责更剧，反对党上台改换执政路线）
            shift(list, from: ruling, to: opposition, defeatPenalty(r, id) >= 0.22 ? 12 : 9)
            rank = order()
            let defeatWhy = defeatPenalty(r, id) >= 0.22 ? "战败失地引发朝野究责，" : ""
            if rank[0] == opposition { say("\(name)内阁倒台，\(party(opposition))组阁", "\(defeatWhy)\(party(ruling))失去议会信任，不信任案通过，\(party(opposition))（\(platform(party(opposition)).name)）上台执政。") }
            else { say("\(name)\(party(ruling))内阁险遭倒阁", "\(defeatWhy)不信任案差几票未过，\(party(opposition))议席大增。") }
        } else if !inOpeningGrace, roll < 0.06, list[ruling].seats.asInt >= 55, ["共产主义", "法西斯"].contains(platform(party(ruling)).name), list.count >= 3 {
            // 查禁
            let axis = platform(party(ruling)).axis
            if let target = list.indices.filter({ $0 != ruling }).max(by: { abs(platform(party($0)).axis - axis) < abs(platform(party($1)).axis - axis) }) {
                let banned = party(target), seats = list[target].seats.asInt, head = party(ruling)
                list[ruling].seats = JS(list[ruling].seats.asInt + seats)
                list.remove(at: target)
                say("\(name)查禁\(banned)", "执政的\(head)取缔反对党，其 \(seats) 席尽归执政党。")
            }
        } else if !historicalLocked, roll < 0.068, list[ruling].seats.asInt >= 60, list.count < 6 {
            // 分裂（历史剧本已植入真实党派时，绝不插入穿越时代的随机通用党派名）
            let pool = partyPool(r, id).filter { p in !list.contains { $0.name.asString == p } }
            if !pool.isEmpty {
                let fresh = pool[Int(draw(tag + "p") % UInt32(pool.count))], old = party(ruling)
                list[ruling].seats = JS(list[ruling].seats.asInt - 14)
                let x = JS.object(); x.name = JS(fresh); x.seats = JS(14); list.append(x)
                say("\(old)分裂，\(fresh)另立门户", "党内路线之争公开化，14 名议员出走，组建\(fresh)（\(platform(fresh).name)）。")
            }
        }
        b.parties = .array(list)
    }

    // MARK: 家族对抗

    static func adjustRelation(_ n: JS, _ a: String, _ b: String, _ delta: Double) {
        guard delta.isFinite else { return }
        for (x, y) in [(a, b), (b, a)] {
            if n.relations[x].isNull { n.relations[x] = .object() }
            let cur = n.relations[x][y].optionalNumber.flatMap { $0.isFinite ? $0 : nil } ?? 0
            n.relations[x][y] = JS(max(-100, min(100, cur + delta)))
        }
    }
    /// A month among the state's great houses: feuds, marriages, struggles for power, assassinations.
    static func feudMonth(_ r: JS, _ n: JS, _ id: String, _ key: Int) {
        guard !r.nobility.isNull, !r.nobility.families.isNull else { return }
        let finiteInf: (JS) -> Double = { f in
            let v = f.influence.optionalNumber ?? 0
            return v.isFinite ? v : 0
        }
        let houses = r.nobility.families.objectEntries.filter { $0.1.nationId.optionalString == id && !r.kin.families[$0.0].isNull }
            .sorted {
                let ia = finiteInf($0.1), ib = finiteInf($1.1)
                return ia != ib ? ia > ib : $0.0 < $1.0
            }
        guard houses.count >= 2 else { return }
        let tag = "\(id)|\(key)|feud", roll = chance(tag)
        guard roll < 0.07 else { return }
        let top = Array(houses.prefix(6)), i = Int(draw(tag + "a") % UInt32(top.count))
        var j = Int(draw(tag + "b") % UInt32(top.count)); if j == i { j = (j + 1) % top.count }
        let (ka, a) = top[i], (kb, b) = top[j]
        // v15.0.0：优先读取历史家族/派系全称（如「日本皇室」「陆军统制派」），再用 NamingCatalog.houseLabel 杜绝「无名氏」「氏」「欧阳氏氏」！
        func house(_ k: String) -> String {
            let kf = r.kin.families[k]
            if let lbl = kf.label.optionalString?.trimmingCharacters(in: .whitespacesAndNewlines), !lbl.isEmpty { return lbl }
            let sur = kf.surname.optionalString?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if sur.isEmpty { return "王室宗亲" }
            return NamingCatalog.houseLabel(sur)
        }
        func say(_ text: String, _ reason: String) { _ = People.announce(r, kind: "family", text: text, reason: reason, nations: [id], province: nil) }
        let state = n.name.asString
        if roll < 0.03 {
            adjustRelation(r.nobility, ka, kb, -22)
            b.influence = JS(max(0, finiteInf(b) * 0.93))
            say("\(state)\(house(ka))与\(house(kb))结下世仇", "两家为封地与官位反目，彼此关系 −22，\(house(kb))势力受挫。")
        } else if roll < 0.05 {
            adjustRelation(r.nobility, ka, kb, 22)
            say("\(state)\(house(ka))与\(house(kb))联姻修好", "两家结为姻亲，彼此关系 +22。")
        } else if roll < 0.065 {
            let infB = finiteInf(b), infA = finiteInf(a)
            let taken = infB * 0.08
            b.influence = JS(max(0, infB - taken)); a.influence = JS(min(1000, infA + taken))
            adjustRelation(r.nobility, ka, kb, -10)
            say("\(state)\(house(ka))排挤\(house(kb))", "朝堂争权，\(house(kb))失势，势力转入\(house(ka))之手。")
        } else {
            let k = r.kin.families[kb], leader = r.people.nations[id].leaderId.safeOptionalInt
            guard let head = People.person(r, k.headId.asInt), head.isAlive.asBool, head.id.asInt != leader else { return }
            let name = NativeEngine.displayPersonName(head)
            adjustRelation(r.nobility, ka, kb, -35)
            People.die(r, head, cause: "executed")
            say("\(house(kb))家主\(name)遇刺身亡", "坊间皆疑\(house(ka))所为，两家势同水火（关系 −35），家主之位由族人继承。")
        }
    }

    // MARK: 国债

    static func debt(_ r: JS, _ id: String) -> Double {
        guard !r.regimes.isNull, !r.regimes.debt.isNull, let v = r.regimes.debt[id].optionalNumber, v.isFinite else { return 0 }
        return max(0, v)
    }
    static func setDebt(_ r: JS, _ id: String, _ v: Double) {
        if r.regimes.debt.isNull { r.regimes.debt = JS.object() }
        let safeV = v.isFinite ? max(0, min(1e12, v)).rounded() : 0
        r.regimes.debt[id] = JS(safeV)
    }
    static func monthlyIncome(_ r: JS, _ id: String) -> Double {
        let raw = r.finance.nations[id].goldPerMonth.optionalNumber ?? 1
        return max(1, raw.isFinite ? raw : 1)
    }
    /// Months of income owed → 0 sound, 1 strained, 2 heavy, 3 on the brink.
    static func debtLevel(_ r: JS, _ id: String) -> Int {
        let months = debt(r, id) / monthlyIncome(r, id)
        return months < 6 ? 0 : months < 18 ? 1 : months < 36 ? 2 : 3
    }
    /// The monthly rate: dearer the deeper the state is in debt.
    static func interestRate(_ r: JS, _ id: String) -> Double { min(0.03, 0.006 + debt(r, id) / monthlyIncome(r, id) * 0.0004) }
    /// A month of the debt: interest falls due, wartime war-bonds & inflation pressure, peacetime repayment, and bankruptcy.
    static func debtMonth(_ r: JS, _ n: JS, _ id: String) {
        let fin = r.finance.nations[id]
        guard !fin.isNull else { return }
        let income = monthlyIncome(r, id)
        var owed = debt(r, id)
        let rawGold = fin.gold.optionalNumber ?? 0
        var gold = rawGold.isFinite ? rawGold : 0
        let atWar = isAtWar(r, id)
        if atWar && gold < income && owed < income * 24 {
            let first = owed < income
            owed += income * 6; gold += income * 6
            if first { _ = People.announce(r, kind: "event", text: "\(n.name.asString)发行战时公债筹措军费", reason: "战事吃紧，国库告罄，发行战时公债筹银 \(Int(min(1e9, income * 6))) 金。", nations: [id], province: nil) }
        } else if gold > income * 15 && owed > 0 {
            let pay = min(owed, income * (atWar ? 3 : 4))
            owed -= pay; gold -= pay
        }
        if owed > 0 {
            // v16.9.0 战时通胀与公债利差：长期高负债打仗推高利率（+35%）并引发季度通胀腐化压力
            let warBondMult: Double = (UnitKinds.enabled && atWar && owed > income * 12) ? 1.35 : 1.0
            let interest = owed * min(0.045, interestRate(r, id) * warBondMult)
            let paid = min(max(0, gold), interest)
            gold -= paid; owed += interest - paid
            if UnitKinds.enabled && atWar && owed > income * 18 && r.regimes.month.asInt % 3 == 0 {
                Finance.setCorruption(r, id, Finance.corruption(r, id) + 1.2)
            }
        }
        // A treasury in the red is money borrowed: the deficit joins the debt instead of running on for ever.
        if gold < 0 { owed -= gold; gold = 0 }
        if owed > income * 48 {
            // 国家破产
            owed = min(owed * 0.5, income * 12); gold = 0
            let d = r.destiny.nations[id]
            if !d.isNull { d.destiny = JS(max(0, (d.destiny.optionalNumber ?? 0) - 10)) }
            Finance.setCorruption(r, id, Finance.corruption(r, id) + 10)
            _ = People.announce(r, kind: "politics", text: "\(n.name.asString)国家破产", reason: "债台高筑，无力偿付：赖掉大半国债，国库清零，国运 −10，腐化 +10。", nations: [id], province: nil)
        }
        fin.gold = JS(gold.isFinite ? gold.rounded() : 0); setDebt(r, id, owed)
    }

    // MARK: 持续性天灾

    static let disasterText: [String: (name: String, effect: String)] = [
        "plague": ("瘟疫", "每月人口 −1.2%，向邻州蔓延"),
        "famine": ("饥荒", "每月人口 −0.5%，存粮减两成半"),
        "snow": ("暴雪封山", "严寒暴雪：每月存粮减两成，客军寒损加剧"),
        "drought": ("赤地大旱", "连月无雨：每月存粮减三成，赤地龟裂"),
        "flood": ("江河洪涝", "暴雨决堤：每月存粮减两成半，人口略损"),
        "harvest": ("丰年大稔", "风调雨顺：每月存粮增两成，生民安乐"),
    ]
    /// A disaster begins in a province (nothing if that province already has one).
    static func startDisaster(_ r: JS, kind: String, province: String, months: Int) {
        if r.regimes.disasters.isNull { r.regimes.disasters = .array() }
        guard !r.regimes.disasters.asArray.contains(where: { d in d.kind.asString == kind && d.provinces.asArray.contains { $0.asString == province } }) else { return }
        let d = JS.object(); d.kind = JS(kind); d.provinces = .array([JS(province)]); d.months = JS(months)
        r.regimes.disasters.push(d)
    }
    static func disasterAt(_ r: JS, _ province: String) -> String? {
        guard !r.regimes.isNull, !r.regimes.disasters.isNull else { return nil }
        return r.regimes.disasters.asArray.first { d in d.provinces.asArray.contains { $0.asString == province } }?.kind.asString
    }
    /// Once a world-month: every disaster/weather zone strikes its provinces, plagues/droughts/blizzards spread to neighbours, and they burn out.
    static func disasterMonth(_ r: JS, _ key: Int) {
        guard !r.regimes.disasters.isNull, r.regimes.disasterMonth.optionalNumber != Double(key) else { return }
        r.regimes.disasterMonth = JS(key)
        var stock = [String: JS](); for s in r.world.statecraft.provinces.asArray { stock[s.provinceId.asString] = s }
        var byId = [String: JS](); for p in r.world.provinces.asArray { byId[p.id.asString] = p }
        // v16.9.0 活史人口难民迁徙与药材抗疫/行军传疫：统计活跃驻军州与拥药材国
        var activeArmyProvs = Set<String>()
        var hasMedicine = [String: Bool]()
        if UnitKinds.enabled {
            for v in Armies.space(r) where v.army.troops.asNumber > 0 {
                if let pid = v.province?.id.asString { activeArmyProvs.insert(pid) }
            }
        }
        func nationHasMedicine(_ nid: String) -> Bool {
            if let cached = hasMedicine[nid] { return cached }
            let ok = Trade.holdings(r, nid)[16, default: 0] > 0
            hasMedicine[nid] = ok
            return ok
        }
        var activeDisasterSet = Set<String>()
        for d in r.regimes.disasters.asArray where d.kind.asString != "harvest" {
            for p in d.provinces.asArray { activeDisasterSet.insert(p.asString) }
        }
        var left = [JS]()
        for (i, d) in r.regimes.disasters.asArray.enumerated() {
            let kind = d.kind.asString
            let plague = kind == "plague"
            let harvest = kind == "harvest"
            var places = d.provinces.asArray.map(\.asString)
            for p in places {
                guard let s = stock[p] else { continue }
                let rawPop = s.population.asNumber, curPop = rawPop.isFinite ? max(100, rawPop) : 100
                let rawGrain = s.grain.asNumber, curGrain = rawGrain.isFinite ? max(0, rawGrain) : 0
                if harvest {
                    s.population = JS((curPop * 1.003).rounded())
                    s.grain = JS((curGrain * 1.16 + 40).rounded())
                } else {
                    let ctrl = byId[p]?.controller.optionalString ?? ""
                    let medRelief = (UnitKinds.enabled && plague && !ctrl.isEmpty && nationHasMedicine(ctrl))
                    let popMul: Double = plague ? (medRelief ? 0.993 : 0.988) : (kind == "flood" ? 0.993 : kind == "drought" ? 0.994 : 0.996)
                    var nextPop = max(100, (curPop * popMul).rounded())
                    // 灾荒/疫病/兵燹难民外逃：2.5% 幸存人口流亡至最安稳无灾的相邻州郡（真实驱动人口重心迁移！）
                    if UnitKinds.enabled && curPop > 1500 && (plague || kind == "famine" || kind == "drought" || kind == "flood"),
                       let provObj = byId[p] {
                        let refugeePool = (curPop * 0.025).rounded()
                        if refugeePool >= 40, nextPop - refugeePool >= 500 {
                            let safeNb = provObj.neighbors.asArray.map(\.asString).first { nb in
                                !activeDisasterSet.contains(nb) && stock[nb] != nil && byId[nb]?.controller.optionalString == ctrl
                            } ?? provObj.neighbors.asArray.map(\.asString).first { nb in
                                !activeDisasterSet.contains(nb) && stock[nb] != nil
                            }
                            if let safeNb, let nbStock = stock[safeNb] {
                                let nbPop = nbStock.population.asNumber
                                if nbPop.isFinite {
                                    nextPop -= refugeePool
                                    nbStock.population = JS((nbPop + refugeePool).rounded())
                                }
                            }
                        }
                    }
                    s.population = JS(nextPop)
                    if !plague {
                        let grainMul: Double = kind == "drought" ? 0.70 : kind == "snow" ? 0.80 : 0.75
                        s.grain = JS((curGrain * grainMul).rounded())
                    }
                }
            }
            let spreadCap = plague ? 12 : (kind == "snow" || kind == "drought" || kind == "flood" || harvest ? 4 : 1)
            let baseSpreadRate = plague ? 0.20 : 0.28
            if places.count < spreadCap {
                for p in places {
                    guard let at = byId[p] else { continue }
                    let armyBoost = (UnitKinds.enabled && plague && activeArmyProvs.contains(p)) ? 0.12 : 0.0
                    for q in at.neighbors.asArray.map(\.asString) where !places.contains(q) && places.count < spreadCap {
                        let qCtrl = byId[q]?.controller.optionalString ?? ""
                        let medShield = (UnitKinds.enabled && plague && !qCtrl.isEmpty && nationHasMedicine(qCtrl)) ? 0.55 : 1.0
                        if chance("\(key)|\(i)|\(p)|\(q)") < (baseSpreadRate + armyBoost) * medShield {
                            places.append(q)
                        }
                    }
                }
            }
            d.provinces = .array(places.map { JS($0) })
            d.months = JS(d.months.asInt - 1)
            if d.months.asInt > 0 { left.append(d) }
            else {
                let nations = Array(Set(places.compactMap { byId[$0]?.controller.optionalString })).sorted()
                let title = harvest ? "丰年大稔收官" : (disasterText[kind]?.name ?? "天灾") + "平息"
                let note = harvest ? "惠及 \(places.count) 州，仓廪充实，百姓安居。" : "波及 \(places.count) 州，历时数月，终告结束。"
                _ = People.announce(r, kind: "event", text: title, reason: note, nations: nations, province: nil)
            }
        }
        r.regimes.disasters = .array(left)
    }
}

extension NativeEngine {
    /// 举债 / 偿债: borrow a year's income, or pay back as much of it as the treasury allows.
    public func changeDebt(_ index: Int, borrow: Bool) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(index), !r.regimes.isNull else { return (false, "国家不存在。") }
        let id = nations[index].id.asString, fin = r.finance.nations[id], income = Regimes.monthlyIncome(r, id)
        let gold = fin.gold.optionalNumber ?? 0, owed = Regimes.debt(r, id)
        if borrow {
            guard owed < income * 36 else { return (false, "债台高筑，已无人肯借。") }
            let sum = (income * 12).rounded()
            fin.gold = JS(gold + sum); Regimes.setDebt(r, id, owed + sum)
            return (true, "举债 \(Int(sum)) 金。")
        }
        guard owed > 0 else { return (false, "本国没有国债。") }
        let pay = min(owed, max(0, gold))
        guard pay > 0 else { return (false, "国库空虚，无力偿债。") }
        fin.gold = JS(gold - pay); Regimes.setDebt(r, id, owed - pay)
        return (true, "偿还国债 \(Int(pay)) 金。")
    }
}
