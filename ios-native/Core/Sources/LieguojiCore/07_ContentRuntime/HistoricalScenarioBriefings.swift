import Foundation

/// v20.0.0（M1-04）从 `HistoricalScenarios.swift` 拆出的全 12 部官方剧本战略简报与推荐势力榜。
extension HistoricalScenarios {
    // MARK: - v17.5.0 / v17.6.0 全 12 部官方剧本战略简报、难度星级与推荐势力榜（#137 / #167）

    public struct RecommendedFaction: Codable, Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String
        public let tag: String
        public let difficulty: Int // 1–5
        public let tip: String
    }

    public struct ScenarioBriefing: Codable, Sendable, Equatable {
        public let scenarioId: String
        public let preface: String
        public let keyFocus: String
        public let difficultyStars: Int // 1–5
        public let recommended: [RecommendedFaction]
    }

    public static func briefing(for scenarioId: String) -> ScenarioBriefing? {
        briefingsById[scenarioId]
    }

    private static let briefingsById: [String: ScenarioBriefing] = {
        let items: [ScenarioBriefing] = [
            ScenarioBriefing(
                scenarioId: "china_1937",
                preface: "1937年7月7日夜，卢沟桥事变爆发，第二十九军在宛平一带抵抗日军。南京与延安还在谈判。本局从开局起允许各方共享通行和补给，史实中的红军改编在8月，国共合作到9月才公开。",
                keyFocus: "平津局势 · 国共谈判 · 抗战协同 · 沿海与内地的补给",
                difficultyStars: 4,
                recommended: [
                    RecommendedFaction(id: "roc", name: "中华民国国民政府", tag: "战区协调", difficulty: 4, tip: "协调华北守军和各地援军，兼顾沿海交通与内地转运"),
                    RecommendedFaction(id: "cpc", name: "中共中央（延安）", tag: "合作抗日", difficulty: 4, tip: "参与国共谈判，决定红军改编和赴晋协同的安排"),
                    RecommendedFaction(id: "japan", name: "大日本帝国", tag: "华北局势", difficulty: 3, tip: "留意战事扩大给财政、运输和外交带来的压力"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "china_1931",
                preface: "1931年9月18日夜，日本关东军炸毁沈阳北郊柳条湖附近的一段铁路，嫁祸中国军队，随后进攻北大营和沈阳城。东北军如何应对，南京能否及时支援，都会影响东北局势。",
                keyFocus: "东北守备 · 南京与地方的关系 · 停战谈判 · 工业转移",
                difficultyStars: 4,
                recommended: [
                    RecommendedFaction(id: "roc", name: "南京国民政府", tag: "正面持久", difficulty: 4, tip: "统筹德械精锐与大后方迁厂，以空间换时间"),
                    RecommendedFaction(id: "cpc", name: "中央苏区", tag: "苏区建设", difficulty: 5, tip: "维持赣南、闽西根据地，关注国共关系和东北局势的变化"),
                    RecommendedFaction(id: "japan", name: "大日本帝国", tag: "闪电速攻", difficulty: 2, tip: "速定满洲与华东，但须防多线补给枯竭"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "ww2_eve_1936",
                preface: "凡尔赛秩序摇摇欲坠，1936 至 1939 的每一步外交豪赌都将决定欧陆大战的起跑线。",
                keyFocus: "莱茵兰至苏台德八大危机 · 军备爬坡 · 提前抗德架空线",
                difficultyStars: 3,
                recommended: [
                    RecommendedFaction(id: "germany", name: "德意志第三帝国", tag: "军工闪电", difficulty: 2, tip: "借四年计划与外交兼并迅速聚力，主宰开战时机"),
                    RecommendedFaction(id: "ussr", name: "苏联", tag: "纵深工业", difficulty: 3, tip: "稳步推进五年计划与大纵深装甲师，迎击东线风暴"),
                    RecommendedFaction(id: "czechoslovakia", name: "捷克斯洛伐克", tag: "绝境破局", difficulty: 5, tip: "依托波希米亚山地要塞拒绝绥靖，改写欧洲命运"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "ww2_europe_1939",
                preface: "白色方案划破欧陆夜空，从阿登穿插、不列颠空战到斯大林格勒与诺曼底的铁血总决战。",
                keyFocus: "西线闪击 · 大西洋狼群 · 东线大纵深 · 战略轰炸与雅尔塔",
                difficultyStars: 4,
                recommended: [
                    RecommendedFaction(id: "germany", name: "德意志第三帝国", tag: "装甲闪电", difficulty: 3, tip: "速克波法避免两线持久，全力在严冬前决胜东线"),
                    RecommendedFaction(id: "ussr", name: "苏联", tag: "卫国铁流", difficulty: 4, tip: "东迁乌拉尔工业顶住首波锋芒，再以大纵深反推柏林"),
                    RecommendedFaction(id: "uk", name: "大英帝国", tag: "海空封锁", difficulty: 3, tip: "掌控大西洋航道与战略轰炸，联合反攻欧陆"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "ww2_asia_1941",
                preface: "1941年12月1日，中日战争仍在继续。日美谈判陷入僵局，太平洋上尚未爆发日美战争。重庆与延安面临持久抗战的压力，东南亚各地都在关注日本的下一步行动。",
                keyFocus: "中国战场 · 日美关系 · 东南亚局势 · 跨洋运输",
                difficultyStars: 4,
                recommended: [
                    RecommendedFaction(id: "usa_pacific", name: "美利坚合众国", tag: "太平洋局势", difficulty: 2, tip: "协调太平洋各地的运输和工业生产，关注日美关系的变化"),
                    RecommendedFaction(id: "japan", name: "大日本帝国", tag: "外交抉择", difficulty: 4, tip: "权衡中国战场的消耗、对外贸易和扩大冲突的代价"),
                    RecommendedFaction(id: "roc", name: "中华民国国民政府", tag: "持久抗战", difficulty: 4, tip: "维持重庆与前方的联系，保障经缅甸输入的物资"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "ww1_1914",
                preface: "萨拉热窝枪声点燃欧洲火药桶，百年帝国在堑壕泥泞、重炮轰鸣与北海封锁中迎向黄昏。",
                keyFocus: "施里芬奇袭 · 堑壕消耗 · 北海封锁 · 凡尔赛与中欧双终局",
                difficultyStars: 4,
                recommended: [
                    RecommendedFaction(id: "germany", name: "德意志帝国", tag: "内线决战", difficulty: 3, tip: "善用铁路内线力破东西双线，赶在封锁拖垮前决胜"),
                    RecommendedFaction(id: "france", name: "法兰西共和国", tag: "凡尔登死守", difficulty: 4, tip: "稳住马恩河与凡尔登防线，待坦克突破迎来反攻"),
                    RecommendedFaction(id: "russia", name: "俄罗斯帝国", tag: "东线压迫", difficulty: 5, tip: "以布鲁西洛夫攻势粉碎奥匈，化解国内革命危局"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "coldwar_1950",
                preface: "铁幕横贯欧亚，在「相互确保摧毁」的核平衡下展开代理人危机、外交大三角与太空登月竞赛。",
                keyFocus: "核威慑 MAD 平衡 · 太空竞赛赛道 · 代理人危机 · 乒乓破冰",
                difficultyStars: 3,
                recommended: [
                    RecommendedFaction(id: "usa", name: "美利坚合众国", tag: "海空科技", difficulty: 2, tip: "凭全球同盟与阿波罗科技优势主导冷战格局"),
                    RecommendedFaction(id: "ussr", name: "苏联", tag: "重工航天", difficulty: 3, tip: "以重工与东方号领跑太空，警惕财政透支与消耗泥潭"),
                    RecommendedFaction(id: "prc", name: "中华人民共和国", tag: "独立崛起", difficulty: 4, tip: "打赢立国之战、研发两弹一星，撬动冷战大三角"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "napoleon_1812",
                preface: "六十万法兰西大军团浩荡东渡涅曼河，欧洲霸主在博罗季诺、莫斯科大火与严冬中迎战六国联军。",
                keyFocus: "莫斯科临城焦土 · 严冬冻馁 · 莱比锡诸国决战 · 滑铁卢百日",
                difficultyStars: 4,
                recommended: [
                    RecommendedFaction(id: "france", name: "法兰西第一帝国", tag: "帝国元帅", difficulty: 3, tip: "速战速决迫使沙皇议和，绝不让补给线断在严冬"),
                    RecommendedFaction(id: "russia", name: "俄罗斯帝国", tag: "坚壁清野", difficulty: 3, tip: "诱敌深入配合严冬哥萨克反击，一路反推巴黎"),
                    RecommendedFaction(id: "britain", name: "大英帝国", tag: "海权均势", difficulty: 2, tip: "封锁欧陆并资助大陆同盟，从伊比利亚持续放血"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "sengoku_1560",
                preface: "永禄三年五月十九日（1560年，旧历），今川义元率军进入尾张，织田信长从清洲出发。松平元康仍在今川军中，桶狭间一战将牵动尾张、三河两地的关系。",
                keyFocus: "桶狭间 · 三河归属 · 川中岛之争 · 近畿政局",
                difficultyStars: 3,
                recommended: [
                    RecommendedFaction(id: "oda", name: "织田家", tag: "尾张局势", difficulty: 3, tip: "应对今川军入境，留意三河与美浓两方的动向"),
                    RecommendedFaction(id: "takeda", name: "武田家", tag: "甲斐与信浓", difficulty: 3, tip: "经营甲斐与信浓，处理同越后上杉家的争端"),
                    RecommendedFaction(id: "shimazu", name: "岛津家", tag: "萨摩诸家", difficulty: 4, tip: "协调萨摩各地势力，处理与大隅、日向诸家的关系"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "song_jin_1142",
                preface: "绍兴和议初定，淮水南北对峙未歇，漠北草原黑云已起，东亚多极格局迎来百年大变局。",
                keyFocus: "采石矶水战 · 漠北铁骑崛起 · 联蒙灭金抉择 · 襄阳守城",
                difficultyStars: 4,
                recommended: [
                    RecommendedFaction(id: "nsong", name: "南宋", tag: "水师北伐", difficulty: 4, tip: "倚江淮富庶与水师科技重振北伐，早筹漠北之变"),
                    RecommendedFaction(id: "jin", name: "大金帝国", tag: "铁浮屠", difficulty: 3, tip: "统筹燕京中原重兵，谨防南北受敌"),
                    RecommendedFaction(id: "mongol", name: "蒙古诸部", tag: "草原天骄", difficulty: 3, tip: "一统漠北铁骑南下，改写欧亚历史版图"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "tang_755",
                preface: "安禄山起兵范阳，黄河以南尚在唐廷掌握。能否保住两京，将决定灵武即位、朔方勤王和回纥来援的走向。",
                keyFocus: "安史平叛 · 睢阳死守 · 吐蕃河西危机 · 藩镇与中兴",
                difficultyStars: 4,
                recommended: [
                    RecommendedFaction(id: "tang", name: "大唐帝国", tag: "挽澜中兴", difficulty: 4, tip: "守住两京和江淮，调朔方军应变"),
                    RecommendedFaction(id: "anlushan", name: "范阳军", tag: "河北诸镇", difficulty: 4, tip: "留意河北响应、内部争权与两京战局"),
                    RecommendedFaction(id: "tibet", name: "吐蕃帝国", tag: "高原铁骑", difficulty: 3, tip: "趁中原震荡攻略河西陇右，问鼎丝路咽喉"),
                    RecommendedFaction(id: "abbasid", name: "阿拔斯王朝", tag: "西域经略", difficulty: 2, tip: "稳居中亚葱岭之西，角逐丝绸之路霸权"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "sanguo_208",
                preface: "赤壁东风将起，曹操八十万水陆大军南压江汉，孙刘联手与群雄逐鹿决定三分天下归属。",
                keyFocus: "赤壁火攻 · 荆州博弈 · 入川汉中 · 夷陵与北伐",
                difficultyStars: 3,
                recommended: [
                    RecommendedFaction(id: "caowei", name: "曹操集团", tag: "挟令中原", difficulty: 2, tip: "以北方屯田与虎豹骑优势南平荆扬一统九州"),
                    RecommendedFaction(id: "liubei", name: "刘备集团", tag: "隆中对策", difficulty: 4, tip: "联吴破曹取荆益，跨有二州北伐中原"),
                    RecommendedFaction(id: "sunwu", name: "孙权集团", tag: "江东水师", difficulty: 3, tip: "扼守长江天险图谋荆襄，以楼船水师制衡南北"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "zhanguo_260bce",
                preface: "上党归赵，王龁进兵。廉颇能否留任，关乎赵军安危。魏王对秦国的顾虑，也会影响邯郸援军能否抵达。",
                keyFocus: "长平决战 · 邯郸之围 · 合纵连横 · 郑国渠与灭六国",
                difficultyStars: 3,
                recommended: [
                    RecommendedFaction(id: "qin", name: "秦国", tag: "虎狼锐士", difficulty: 2, tip: "远交近攻、长平挫赵，借郑国渠粮仓席卷六合"),
                    RecommendedFaction(id: "zhao", name: "赵国", tag: "胡服骑射", difficulty: 4, tip: "起用廉颇李牧顶住秦军锋芒，力保关东脊梁"),
                    RecommendedFaction(id: "chu", name: "楚国", tag: "带甲百万", difficulty: 3, tip: "整合江汉淮泗广土众民，号召合纵共抗强秦"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "rome_218bce",
                preface: "汉尼拔携战象翻越阿尔卑斯直指罗马腹地，西地中海霸权与东地中海三大希腊化帝国同台争锋。",
                keyFocus: "越岭奇袭 · 坎尼合围 · 西庇阿远征伊比利亚 · 扎马决战",
                difficultyStars: 4,
                recommended: [
                    RecommendedFaction(id: "rome", name: "罗马共和国", tag: "公民军团", difficulty: 3, tip: "以费边战略化解初期锋芒，奇袭伊比利亚再决战北非"),
                    RecommendedFaction(id: "carthage", name: "迦太基帝国", tag: "巴卡战象", difficulty: 4, tip: "联手马其顿两线牵制罗马，在意大利南翼一举克敌"),
                    RecommendedFaction(id: "seleucid", name: "塞琉古帝国", tag: "希腊化雄主", difficulty: 3, tip: "南争柯里叙利亚，趁罗马深陷西线稳固东方大帝国"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "crusades_1187",
                preface: "1187年7月4日，萨拉丁与耶路撒冷国王居伊的军队在赫丁交战。耶路撒冷仍由王国控制。此后的沿海局势和欧洲各国是否出兵，将影响双方的谈判。",
                keyFocus: "赫丁之战 · 耶路撒冷归属 · 欧洲各国的选择 · 朝圣通行",
                difficultyStars: 4,
                recommended: [
                    RecommendedFaction(id: "ayyubid", name: "阿尤布王朝", tag: "叙利亚与埃及", difficulty: 3, tip: "协调开罗与大马士革，关注耶路撒冷和沿海城镇的归属"),
                    RecommendedFaction(id: "england_crusade", name: "英格兰王国", tag: "远征抉择", difficulty: 4, tip: "权衡本土事务和海外远征的开支，决定是否参与东征"),
                    RecommendedFaction(id: "byzantium", name: "拜占庭帝国", tag: "千年紫袍", difficulty: 5, tip: "周旋于神罗、威尼斯与罗姆苏丹国之间，重振君士坦丁堡"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "ming_qing_1644",
                preface: "甲申春色突变，山海关外八旗铁骑破关而入，大顺、南明、大西与闽海郑氏展开决定三百年国运的鼎革决战。",
                keyFocus: "一片石山海关 · 扬州江防 · 延平水师北伐 · 卫拉特西域风云",
                difficultyStars: 4,
                recommended: [
                    RecommendedFaction(id: "qing", name: "大清帝国", tag: "八旗入关", difficulty: 2, tip: "速破大顺稳固燕京，再统筹关内汉军南下江淮"),
                    RecommendedFaction(id: "nanming", name: "南明朝廷", tag: "半壁江防", difficulty: 5, tip: "弥合内耗联手闽海郑氏与西南义师，依托长江力挽狂澜"),
                    RecommendedFaction(id: "dashun", name: "大顺政权", tag: "闯王逐鹿", difficulty: 4, tip: "顶住关宁与八旗合击，稳固关中燕京反制关外"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "europe_1870",
                preface: "埃姆斯密电引燃莱茵烽火，老毛奇铁路总动员与后装钢炮震撼欧陆，德意志帝国诞生在即。",
                keyFocus: "铁路总动员 · 色当合围 · 罗马统一 · 凡尔赛镜厅加冕",
                difficultyStars: 3,
                recommended: [
                    RecommendedFaction(id: "prussia_1870", name: "北德意志联邦", tag: "铁血参谋部", difficulty: 2, tip: "速克梅斯与色当并促成巴伐利亚合邦，加冕德意志帝国"),
                    RecommendedFaction(id: "france_1870", name: "法兰西第二帝国", tag: "逆转色当", difficulty: 4, tip: "抢先稳固阿尔萨斯防线，拉拢奥匈复仇打破德意志包围"),
                    RecommendedFaction(id: "russia_1870", name: "俄罗斯帝国", tag: "黑海破局", difficulty: 3, tip: "趁西欧大战废除黑海禁令，南向巴尔干重振沙俄雄威"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "chunqiu_632bce",
                preface: "宋都被围，晋侯已入曹，郑伯送兵助楚。齐秦尚未直接与楚交战，晋侯救宋和子玉进退将影响诸侯的选择。",
                keyFocus: "宋都告急 · 城濮进退 · 践土会盟 · 秦晋围郑",
                difficultyStars: 3,
                recommended: [
                    RecommendedFaction(id: "jin_632", name: "晋国", tag: "尊王霸主", difficulty: 2, tip: "先决定是否救宋，解围后才有机会与郑修好"),
                    RecommendedFaction(id: "chu_632", name: "楚国", tag: "问鼎中原", difficulty: 3, tip: "子玉是遵命撤军，还是冒着齐秦参战的风险追击晋军？"),
                    RecommendedFaction(id: "qin_632", name: "秦国", tag: "西霸关中", difficulty: 3, tip: "援宋后留意晋郑关系，权衡东出与经营西陲"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "hanwu_133bce",
                preface: "韩安国领护军，李广等将屯马邑。军臣单于发觉伏兵后，汉廷面临边境对抗与继续交涉的选择。",
                keyFocus: "马邑启衅 · 卫青收河套 · 霍去病定河西 · 张骞通西域",
                difficultyStars: 3,
                recommended: [
                    RecommendedFaction(id: "han_133", name: "大汉帝国", tag: "卫霍天军", difficulty: 2, tip: "权衡边郡补给与河西出兵，遣使乌孙不保证结盟"),
                    RecommendedFaction(id: "xiongnu_133", name: "匈奴帝国", tag: "控弦铁骑", difficulty: 4, tip: "死守祁连河西走廊，发挥机动骑射拖垮汉军后勤"),
                    RecommendedFaction(id: "nanyue_133", name: "南越国", tag: "岭南雄藩", difficulty: 4, tip: "坐拥番禺交趾海贸，趁汉匈激战积蓄南疆实力"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "wudai_936",
                preface: "石敬瑭在晋阳受册，许让燕云。杨溥仍在江都，徐知诰掌政，是否受禅尚未定局。",
                keyFocus: "燕云岁输 · 江南禅代 · 建州与湖南 · 中原易主",
                difficultyStars: 4,
                recommended: [
                    RecommendedFaction(id: "later_jin_936", name: "后晋", tag: "中原中枢", difficulty: 4, tip: "晋阳受册后，权衡对契丹的承诺与继任安排"),
                    RecommendedFaction(id: "liao_936", name: "契丹", tag: "契丹铁骑", difficulty: 2, tip: "维持对晋盟约，或在继位争端后介入中原"),
                    RecommendedFaction(id: "southern_tang_936", name: "南吴", tag: "江南富庶", difficulty: 3, tip: "从江都与金陵的权力交接，走向闽地和湖南的不同选择"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "opium_1840",
                preface: "1840年6月初，林则徐在虎门主持销烟已近一年。英国派出远征军，广东沿海局势紧张。清廷如何调度沿海各省、处理对外交涉，尚待决定。",
                keyFocus: "虎门炮台 · 蒸汽舰队溯江 · 江宁抉择 · 幕府开眼警醒",
                difficultyStars: 4,
                recommended: [
                    RecommendedFaction(id: "qing_1840", name: "大清帝国", tag: "御侮自强", difficulty: 5, tip: "固守珠江与长江门户，提前师夷长技改写近代史"),
                    RecommendedFaction(id: "uk_1840", name: "大英帝国", tag: "日不落海权", difficulty: 2, tip: "凭蒸汽战舰机动直插江淮咽喉，速战定鼎远东商权"),
                    RecommendedFaction(id: "tokugawa_1840", name: "江户幕府", tag: "先觉维新", difficulty: 3, tip: "借战报警醒提前兴办洋学火炮，抢占东亚近代先机"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "jiawu_1894",
                preface: "1894年7月25日，中日尚未正式宣战，日本舰队在朝鲜丰岛附近袭击清方船只。朝鲜局势骤变，清廷与日本都要应对海上交通和陆上战事的压力。",
                keyFocus: "丰岛海战 · 朝鲜局势 · 黄海交通 · 议和与列强干涉",
                difficultyStars: 4,
                recommended: [
                    RecommendedFaction(id: "qing_1894", name: "大清帝国", tag: "逆转甲午", difficulty: 4, tip: "补齐弹药保住黄海制海权，依托旅顺威海反击朝鲜"),
                    RecommendedFaction(id: "japan_1894", name: "大日本帝国", tag: "速决朝鲜", difficulty: 2, tip: "速胜海战直插旅顺威海，须防沙俄联合列强干涉"),
                    RecommendedFaction(id: "russia_1894", name: "俄罗斯帝国", tag: "远东博弈", difficulty: 3, tip: "把握三国干涉窗口，借外交与铁路掌控东北亚"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "beifa_1927",
                preface: "1927年4月初，国民政府设在武汉，北伐军刚进入上海、南京。国民党内部分歧加深，国共关系趋紧。北方的奉系仍控制京津，山西和西北各方的选择也将影响北伐。",
                keyFocus: "宁汉关系 · 国共分歧 · 晋绥与西北的立场 · 京津局势",
                difficultyStars: 3,
                recommended: [
                    RecommendedFaction(id: "nra_1927", name: "国民政府", tag: "北伐铁军", difficulty: 2, tip: "稳住龙潭联合晋桂西北四路北进，促成全国统一"),
                    RecommendedFaction(id: "fengtian_1927", name: "安国军政府", tag: "关外重工", difficulty: 3, tip: "凭沈阳兵工厂与京津铁路内线优势各个击破南军"),
                    RecommendedFaction(id: "shanxi_1927", name: "晋绥政权", tag: "三晋天险", difficulty: 3, tip: "坐守娘子关表里山河，择机出兵左右华北战局"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "liberation_1946",
                preface: "1946年6月26日，国民党军大举进攻中原解放区，全面内战爆发。中原部队面临突围抉择，华北、华东和东北各地的争夺也将影响战局。",
                keyFocus: "中原突围 · 东北交通 · 地方动员 · 财政与物价",
                difficultyStars: 3,
                recommended: [
                    RecommendedFaction(id: "cpc_1946", name: "中国共产党解放区", tag: "运动歼敌", difficulty: 3, tip: "集中优势兵力各个歼敌，巩固东北重工推进三大战役"),
                    RecommendedFaction(id: "roc_1946", name: "中华民国国民政府", tag: "重镇防线", difficulty: 4, tip: "严防兵力分散孤军深入，力保东北锦州与徐州铁路线"),
                ]
            ),
            ScenarioBriefing(
                scenarioId: "cuban_1962",
                preface: "1962年10月16日，肯尼迪听取关于苏联在古巴部署导弹的简报，与顾问秘密商议对策。美国尚未向公众宣布这一发现，海上隔离也未开始。华盛顿、莫斯科和哈瓦那将如何沟通？",
                keyFocus: "白宫磋商 · 美苏外交交涉 · 古巴的立场 · 危机降温",
                difficultyStars: 3,
                recommended: [
                    RecommendedFaction(id: "usa_1962", name: "美利坚合众国", tag: "白宫决策", difficulty: 2, tip: "权衡公开消息的时机，争取盟友支持并保留谈判余地"),
                    RecommendedFaction(id: "ussr_1962", name: "苏联", tag: "外交交涉", difficulty: 3, tip: "听取哈瓦那的意见，通过外交渠道与华盛顿交换方案"),
                    RecommendedFaction(id: "prc_1962", name: "中华人民共和国", tag: "边界争议", difficulty: 4, tip: "应对中印边界紧张局势，兼顾国内建设和对外关系"),
                ]
            ),
        ]
        return Dictionary(uniqueKeysWithValues: (items + expansionBriefingsV39).map { ($0.scenarioId, $0) })
    }()
}
