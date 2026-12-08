import Foundation

/// v39.1.2 旗舰大资料片（25 → 38 部官方历史剧本，+13 部史诗剧本、+204 国真实地理轮廓与全史实将相名录）
/// 由 `asset-pipeline/build-v3912-expansion.mjs` 校验并确定性生成，保留既有 12 部核心剧本与 13 部 v22/v23 剧本 100% 不变。
extension HistoricalScenarios {

    public static let expansionScenariosV39: [HistoricalScenario] = [
        sc_chu_han_206bce,
        sc_sui_tang_618,
        sc_mongol_1234,
        sc_yuan_ming_1360,
        sc_thirty_years_1618,
        sc_seven_years_1756,
        sc_victorian_1836,
        sc_warlords_1920,
        sc_barbarossa_1941,
        sc_pacific_1941,
        sc_europe_1944,
        sc_korean_1950,
        sc_modern_2025,
    ]

    public static let expansionBriefingsV39: [ScenarioBriefing] = [
        ScenarioBriefing(
            scenarioId: "chu_han_206bce",
            preface: "霸王破釜沉舟定鼎关东，汉王忍辱入蜀蓄锐巴汉。齐地反楚烽烟已起，暗度陈仓一举定乾坤。",
            keyFocus: "暗度陈仓 · 井陉背水战 · 彭城大捷 · 垓下十面埋伏",
            difficultyStars: 3,
            recommended: [
                RecommendedFaction(id: "xichu", name: "西楚霸国", tag: "破釜沉舟", difficulty: 2, tip: "凭项羽无双精骑速平齐地，严防彭越骚扰梁地粮道"),
                RecommendedFaction(id: "han_liu", name: "汉中王国", tag: "暗度陈仓", difficulty: 3, tip: "速取关中三秦建稳固后勤，联齐结英布合围西楚"),
                RecommendedFaction(id: "qi_tian", name: "齐国", tag: "东海强藩", difficulty: 4, tip: "借泰山渤海之利牵制西楚主力，择机北并燕赵"),
            ]
        ),
        ScenarioBriefing(
            scenarioId: "sui_tang_618",
            preface: "大业倾覆，江都变起。长安龙兴、洛阳称郑、河北建夏、荆湘立梁，一场重塑东亚秩序的大决战于黄河两岸拉开帷幕。",
            keyFocus: "浅水原破西秦 · 虎牢关一战擒二王 · 扫平江南 · 贞观盛世",
            difficultyStars: 3,
            recommended: [
                RecommendedFaction(id: "tang_li", name: "大唐", tag: "玄甲天策", difficulty: 2, tip: "先定西秦刘武周固守关中，再东出虎牢一举定鼎中原"),
                RecommendedFaction(id: "xia_dou", name: "大夏", tag: "河北仁师", difficulty: 3, tip: "稳固河北粮仓联手王世充拒唐，力争反客为主"),
                RecommendedFaction(id: "liang_xiao", name: "大梁", tag: "荆楚半壁", difficulty: 3, tip: "凭长江水师纵横荆襄岭南，趁中原混战挥师北伐"),
            ]
        ),
        ScenarioBriefing(
            scenarioId: "mongol_1234",
            preface: "大金既亡，唇亡齿寒。端平入洛点燃延续四十五载的蒙宋世纪大战，襄阳血火与合川钓鱼城将改写欧亚历史进程。",
            keyFocus: "端平入洛 · 孟珙京湖三线防御 · 钓鱼城保卫战 · 襄樊血战",
            difficultyStars: 4,
            recommended: [
                RecommendedFaction(id: "mongol", name: "大蒙古国", tag: "怯薛万户", difficulty: 2, tip: "避开南宋坚城正面耗兵，先取川西大理大迂回包抄江南"),
                RecommendedFaction(id: "nsong", name: "大宋", tag: "钓鱼城铁壁", difficulty: 4, tip: "依托孟珙余玠固守襄阳巴蜀与长江水师，以雄厚商税持久抗蒙"),
                RecommendedFaction(id: "dali_1234", name: "大理国", tag: "西南屏障", difficulty: 4, tip: "死守苍山洱海险道并结盟南宋，挫败蒙古斡腹奇袭"),
            ]
        ),
        ScenarioBriefing(
            scenarioId: "yuan_ming_1360",
            preface: "大江东去，百艘巨舰云集鄱阳。驱除胡虏、恢复中华的大明洪武伟业，正待于金陵龙湾迈出决胜一步。",
            keyFocus: "龙湾大捷 · 鄱阳湖水战 · 平定东吴 · 徐达常遇春北伐大都",
            difficultyStars: 3,
            recommended: [
                RecommendedFaction(id: "zhu_ming", name: "吴国（朱元璋）", tag: "高筑墙广积粮", difficulty: 2, tip: "先挫陈友谅水师主力，再平张士诚富饶江南，终率徐达常遇春挥师北伐"),
                RecommendedFaction(id: "chen_han", name: "大汉（陈友谅）", tag: "长江巨舰", difficulty: 3, tip: "发挥大汉庞大水师优势速下洪都直捣应天，严防火攻"),
                RecommendedFaction(id: "yuan", name: "大元", tag: "漠北雄骑", difficulty: 4, tip: "弥合察罕帖木儿与孛罗帖木儿内斗，趁江南混战挥骑南下"),
            ]
        ),
        ScenarioBriefing(
            scenarioId: "thirty_years_1618",
            preface: "布拉格城堡窗外一声惊雷，德意志化作全欧列强角逐的修罗场。谁能缔结威斯特伐利亚新秩序？",
            keyFocus: "白山战役 · 北方雄狮登陆 · 吕岑会战 · 黎塞留法军参战",
            difficultyStars: 3,
            recommended: [
                RecommendedFaction(id: "sweden", name: "瑞典帝国", tag: "北方雄狮", difficulty: 2, tip: "凭古斯塔夫步炮协同精锐跨海登陆波美拉尼亚，力破帝国天主教联军"),
                RecommendedFaction(id: "habsburg", name: "哈布斯堡奥地利", tag: "帝国皇冠", difficulty: 3, tip: "速平波希米亚并联合西班牙与巴伐利亚，谨防法兰西与奥斯曼夹击"),
                RecommendedFaction(id: "france", name: "法兰西王国", tag: "红衣主教", difficulty: 2, tip: "先资助瑞典与荷兰消耗哈布斯堡，蓄力后一举重塑欧陆霸权"),
            ]
        ),
        ScenarioBriefing(
            scenarioId: "seven_years_1756",
            preface: "外交革命颠覆旧盟，反普铁环四面合围。腓特烈二世单骑孤旅转战中欧，大不列颠借海权夺取全球殖民霸权。",
            keyFocus: "罗斯巴赫与洛伊滕奇迹 · 库纳斯多夫血战 · 基伯龙湾海战 · 勃兰登堡奇迹",
            difficultyStars: 4,
            recommended: [
                RecommendedFaction(id: "prussia", name: "普鲁士王国", tag: "斜行军神", difficulty: 4, tip: "利用内线高速机动逐个击破法奥俄三路大军，死守柏林与西里西亚"),
                RecommendedFaction(id: "britain", name: "大不列颠王国", tag: "海洋霸主", difficulty: 2, tip: "借皇家海军彻底封锁法西港口，资助普鲁士拖住欧陆列强"),
                RecommendedFaction(id: "austria", name: "哈布斯堡奥地利", tag: "收复西里西亚", difficulty: 3, tip: "协同俄法两军稳步压缩普鲁士纵深，忌在平原给腓特烈各个击破之机"),
            ]
        ),
        ScenarioBriefing(
            scenarioId: "victorian_1836",
            preface: "铁路纵横大陆，蒸汽舰劈开巨浪。这是帝国崛起与古老王朝剧痛转型的百年大变局。",
            keyFocus: "工业革命竞赛 · 德意志统一 · 东方洋务与维新 · 新大陆西进",
            difficultyStars: 3,
            recommended: [
                RecommendedFaction(id: "britain", name: "大英帝国", tag: "世界工厂", difficulty: 1, tip: "稳固全球海贸枢纽与印度次大陆，引领全系工业科研独占鳌头"),
                RecommendedFaction(id: "qing", name: "大清帝国", tag: "自强变法", difficulty: 4, tip: "速整顿海防与工矿追赶火器代差，凭四亿民力逆转千年变局"),
                RecommendedFaction(id: "prussia", name: "普鲁士王国", tag: "铁血统一", difficulty: 2, tip: "借助关税同盟与军工铁路崛起，在欧陆打破奥法夹击"),
            ]
        ),
        ScenarioBriefing(
            scenarioId: "warlords_1920",
            preface: "袁氏既逝，北洋裂土。直皖奉三雄逐鹿京津，粤桂滇川风云激荡，外有列强环伺，内有民气觉醒。",
            keyFocus: "直皖大战 · 两次直奉决战 · 广州护法与黄埔建军 · 统一中国",
            difficultyStars: 3,
            recommended: [
                RecommendedFaction(id: "zhili", name: "直系军政集团", tag: "常胜玉帅", difficulty: 2, tip: "先与奉系夹击皖系夺取京津，再以吴佩孚洛阳精兵坐镇中原"),
                RecommendedFaction(id: "fengtian", name: "奉系东北政权", tag: "东北重工", difficulty: 2, tip: "依托沈阳兵工厂与东北铁路网挥师入关，谨防直系与外患两线牵制"),
                RecommendedFaction(id: "kmt_gz", name: "广州护法军政府", tag: "革命星火", difficulty: 4, tip: "整编粤军创办军校凝聚民心，待北方军阀血战两败俱伤时出师北伐"),
            ]
        ),
        ScenarioBriefing(
            scenarioId: "barbarossa_1941",
            preface: "五百五十万大军在三千公里战线上轰然对撞。装甲铁钳席卷东欧平原，严冬与莫斯科红场将检验钢铁帝国的极限。",
            keyFocus: "明斯克基辅大合围 · 莫斯科保卫战 · 斯大林格勒大反攻 · 不列颠孤岛坚持",
            difficultyStars: 4,
            recommended: [
                RecommendedFaction(id: "germany", name: "德意志第三帝国", tag: "装甲铁钳", difficulty: 2, tip: "趁开局 200 日巴巴罗萨突袭红利速取基辅明斯克，赶在隆冬寒潮前攻克莫斯科"),
                RecommendedFaction(id: "ussr", name: "苏联", tag: "大纵深反攻", difficulty: 3, tip: "扛过开局边境混乱将工厂东迁，依托列宁格勒与莫斯科严冬转入大纵深铁血反击"),
                RecommendedFaction(id: "uk", name: "联合王国", tag: "孤岛雄狮", difficulty: 3, tip: "死守英吉利海峡制空制海权并援苏北极航线，择机反攻地中海与西欧"),
            ]
        ),
        ScenarioBriefing(
            scenarioId: "pacific_1941",
            preface: "零式战机掠过碧波，主力航母群决战西太平洋。马六甲、吕宋、新加坡、长沙与缅甸密林处处烽火连天。",
            keyFocus: "马来亚新加坡闪击 · 菲律宾巴丹血战 · 中途岛与跳岛反攻 · 滇缅远征军",
            difficultyStars: 4,
            recommended: [
                RecommendedFaction(id: "japan", name: "大日本帝国", tag: "南云机动群", difficulty: 2, tip: "趁开局机动舰队优势速夺新加坡、马尼拉与爪哇油田，同时稳住中国战线"),
                RecommendedFaction(id: "usa", name: "美利坚合众国", tag: "跳岛铁拳", difficulty: 2, tip: "依托民主兵工厂与航母海空优势逐岛反攻，联合中英澳彻底绞杀日本海上生命线"),
                RecommendedFaction(id: "roc", name: "中华民国国民政府", tag: "山城陪都", difficulty: 4, tip: "协同延安与缅甸远征军打通滇缅补给线，在大反攻前牢牢钉死百万日军"),
            ]
        ),
        ScenarioBriefing(
            scenarioId: "europe_1944",
            preface: "最长的一日降临诺曼底，红军铁流横扫白俄罗斯。法西斯轴心已是强弩之末，人类反法西斯战争迎来最后决战。",
            keyFocus: "诺曼底登陆解放巴黎 · 巴格拉季昂大纵深 · 巴尔干倒戈 · 柏林战役",
            difficultyStars: 5,
            recommended: [
                RecommendedFaction(id: "ussr", name: "苏联", tag: "巴格拉季昂", difficulty: 2, tip: "以压倒性机械化装甲集群横扫东线，率先插旗维也纳与柏林"),
                RecommendedFaction(id: "usa", name: "盟军西线远征军", tag: "霸王两栖", difficulty: 2, tip: "巩固诺曼底滩头堡并协同英军与自由法国直扑莱茵河鲁尔工业区"),
                RecommendedFaction(id: "germany", name: "德意志第三帝国", tag: "终局守御", difficulty: 5, tip: "在三线合围中以莫德尔与曼施坦因精锐装甲消防队死守莱茵与奥得河防线"),
            ]
        ),
        ScenarioBriefing(
            scenarioId: "korean_1950",
            preface: "雄赳赳，气昂昂，跨过鸭绿江！在零下四十度的长津湖与清川江谷地，志愿军将用穿插夜战打退世界头号海空强权。",
            keyFocus: "云山清川江大捷 · 长津湖冰雪血战 · 汉城克复 · 上甘岭与板门店停战",
            difficultyStars: 4,
            recommended: [
                RecommendedFaction(id: "prc", name: "中华人民共和国", tag: "志愿军铁军", difficulty: 3, tip: "趁敌分兵冒进发起清川江与长津湖穿插合围，稳固平壤并依托三八线山地坑道抗衡联军火力"),
                RecommendedFaction(id: "usa_un", name: "美利坚联合国军", tag: "海空铁拳", difficulty: 2, tip: "发挥航母制空与范弗里特重炮优势稳步推进，严防山谷侧翼被穿插切断补给线"),
                RecommendedFaction(id: "ussr", name: "苏维埃社会主义共和国联盟", tag: "米格走廊", difficulty: 2, tip: "出动米格喷气机集群守护鸭绿江大桥与后勤生命线，以军工援助左右半岛战局"),
            ]
        ),
        ScenarioBriefing(
            scenarioId: "modern_2025",
            preface: "信息制权、全球产业链、深蓝航母与战略核盾牌交织当代世界版图。合纵连横或破局重塑，全在一念之间。",
            keyFocus: "多极世界经济竞逐 · 印太海空博弈 · 欧亚大陆能源走廊 · 全球安全架构",
            difficultyStars: 3,
            recommended: [
                RecommendedFaction(id: "china", name: "中华人民共和国", tag: "智造巨擘", difficulty: 1, tip: "依托全球第一工业产业链与远洋海军体系稳步推进海陆双翼战略"),
                RecommendedFaction(id: "usa", name: "美利坚合众国", tag: "两洋航母", difficulty: 1, tip: "统筹全球盟友防务网与压倒性航母空军投放力量维持多极主动权"),
                RecommendedFaction(id: "india", name: "印度共和国", tag: "南亚崛起", difficulty: 2, tip: "发挥庞大人口红利与印度洋枢纽位置实现经济与海空军力全面跃升"),
            ]
        ),
    ]

    private static let sc_chu_han_206bce = HistoricalScenario(
        id: "chu_han_206bce",
        title: "楚汉争霸 · 暗度陈仓",
        subtitle: "公元前206年 · 鸿门分封与明修栈道暗度陈仓 · 12势力",
        region: .huaxia,
        year: -206,
        startMonth: 5,
        startDay: 1,
        eraName: "汉元年",
        description: "秦帝国倾覆后，西楚霸王项羽分封十八诸侯，将刘邦贬入巴蜀汉中并立章邯、司马欣、董翳为关中三秦王以遏之。然韩信登坛拜将、萧何稳固后方、张良筹谋帷幄，明修栈道暗度陈仓即将引爆楚汉四年血战！",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 220,
        nations: [
            HistoricalNationSpec(
                id: "xichu", name: "西楚", shortName: "楚", color: "#9E2A2B",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 117.18, capitalLat: 34.26, capitalName: "彭城",
                anchors: [
                    HistoricalAnchor(lon: 118.8, lat: 32.06, provinceName: "广陵", weight: 1.1),
                    HistoricalAnchor(lon: 120.62, lat: 31.3, provinceName: "会稽", weight: 1.05),
                    HistoricalAnchor(lon: 116.59, lat: 35.41, provinceName: "薛郡", weight: 1.02),
                    HistoricalAnchor(lon: 115.65, lat: 34.41, provinceName: "睢阳", weight: 1.05),
                    HistoricalAnchor(lon: 117.28, lat: 31.86, provinceName: "寿春", weight: 1.04),
                    HistoricalAnchor(lon: 114.35, lat: 34.79, provinceName: "陈留", weight: 1),
                ],
                rulerName: "项羽", rulerTitle: "西楚霸王",
                rulerMilitary: 99, rulerAdmin: 64, rulerDiplo: 58, rulerCharisma: 94,
                rulerTraits: ["Genius", "Brave", "BattleHardened", "IronFist"]
            ),
            HistoricalNationSpec(
                id: "han_liu", name: "汉", shortName: "汉", color: "#D95D39",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 107.03, capitalLat: 33.07, capitalName: "南郑",
                anchors: [
                    HistoricalAnchor(lon: 104.07, lat: 30.67, provinceName: "成都", weight: 1.15),
                    HistoricalAnchor(lon: 106.55, lat: 29.56, provinceName: "江州", weight: 1.08),
                    HistoricalAnchor(lon: 105.84, lat: 32.43, provinceName: "葭萌", weight: 1.02),
                    HistoricalAnchor(lon: 108.94, lat: 32.68, provinceName: "安康", weight: 0.96),
                ],
                rulerName: "刘邦", rulerTitle: "汉王",
                rulerMilitary: 82, rulerAdmin: 90, rulerDiplo: 96, rulerCharisma: 95,
                rulerTraits: ["NaturalLeader", "Diplomatic", "Visionary", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "yong_qin", name: "雍", shortName: "雍", color: "#4A4E69",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 108.48, capitalLat: 34.33, capitalName: "废丘",
                anchors: [
                    HistoricalAnchor(lon: 107.14, lat: 34.36, provinceName: "陈仓", weight: 1),
                    HistoricalAnchor(lon: 105.72, lat: 34.58, provinceName: "陇西", weight: 1.05),
                    HistoricalAnchor(lon: 103.83, lat: 36.06, provinceName: "金城", weight: 1),
                ],
                rulerName: "章邯", rulerTitle: "雍王",
                rulerMilitary: 88, rulerAdmin: 76, rulerDiplo: 70, rulerCharisma: 80,
                rulerTraits: ["BattleHardened", "Veteran"]
            ),
            HistoricalNationSpec(
                id: "sai_qin", name: "塞", shortName: "塞", color: "#6D6875",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 109.1, capitalLat: 34.34, capitalName: "栎阳",
                anchors: [
                    HistoricalAnchor(lon: 109.51, lat: 34.5, provinceName: "渭南", weight: 0.95),
                    HistoricalAnchor(lon: 110.29, lat: 34.51, provinceName: "潼关", weight: 0.92),
                ],
                rulerName: "司马欣", rulerTitle: "塞王",
                rulerMilitary: 74, rulerAdmin: 74, rulerDiplo: 76, rulerCharisma: 72,
                rulerTraits: ["Diplomatic", "Patient"]
            ),
            HistoricalNationSpec(
                id: "di_qin", name: "翟", shortName: "翟", color: "#8D8279",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 109.49, capitalLat: 36.59, capitalName: "高奴",
                anchors: [
                    HistoricalAnchor(lon: 109.73, lat: 38.29, provinceName: "上郡", weight: 1.05),
                    HistoricalAnchor(lon: 107.64, lat: 35.73, provinceName: "北地", weight: 1),
                ],
                rulerName: "董翳", rulerTitle: "翟王",
                rulerMilitary: 76, rulerAdmin: 70, rulerDiplo: 68, rulerCharisma: 70,
                rulerTraits: ["Veteran", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "qi_tian", name: "齐", shortName: "齐", color: "#2B6E8C",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 118.3, capitalLat: 36.82, capitalName: "临淄",
                anchors: [
                    HistoricalAnchor(lon: 117, lat: 36.67, provinceName: "济南", weight: 1.04),
                    HistoricalAnchor(lon: 120.38, lat: 36.07, provinceName: "即墨", weight: 1.04),
                    HistoricalAnchor(lon: 121.45, lat: 37.46, provinceName: "胶东", weight: 1),
                ],
                rulerName: "田荣", rulerTitle: "齐王",
                rulerMilitary: 82, rulerAdmin: 78, rulerDiplo: 72, rulerCharisma: 80,
                rulerTraits: ["Stubborn", "Brave", "Ambitious"]
            ),
            HistoricalNationSpec(
                id: "zhao_chen", name: "赵", shortName: "赵", color: "#588157",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 114.49, capitalLat: 36.61, capitalName: "邯郸",
                anchors: [
                    HistoricalAnchor(lon: 114.51, lat: 38.04, provinceName: "井陉", weight: 1.02),
                    HistoricalAnchor(lon: 112.55, lat: 37.87, provinceName: "晋阳", weight: 1.04),
                    HistoricalAnchor(lon: 113.3, lat: 40.08, provinceName: "代郡", weight: 1.05),
                ],
                rulerName: "赵歇", rulerTitle: "赵王",
                rulerMilitary: 70, rulerAdmin: 74, rulerDiplo: 76, rulerCharisma: 76,
                rulerTraits: ["Patient"]
            ),
            HistoricalNationSpec(
                id: "wei_bao", name: "西魏", shortName: "魏", color: "#B5838D",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 111.52, capitalLat: 36.09, capitalName: "平阳",
                anchors: [
                    HistoricalAnchor(lon: 111, lat: 35.03, provinceName: "安邑", weight: 1),
                    HistoricalAnchor(lon: 112.45, lat: 34.62, provinceName: "洛阳", weight: 1.02),
                    HistoricalAnchor(lon: 113.65, lat: 34.76, provinceName: "荥阳", weight: 0.96),
                ],
                rulerName: "魏豹", rulerTitle: "西魏王",
                rulerMilitary: 76, rulerAdmin: 72, rulerDiplo: 70, rulerCharisma: 74,
                rulerTraits: ["Ambitious", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "yan_zang", name: "燕", shortName: "燕", color: "#457B9D",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 116.4, capitalLat: 39.9, capitalName: "蓟城",
                anchors: [
                    HistoricalAnchor(lon: 117.2, lat: 39.12, provinceName: "渔阳", weight: 1.02),
                    HistoricalAnchor(lon: 119.6, lat: 39.93, provinceName: "右北平", weight: 1.05),
                    HistoricalAnchor(lon: 123.43, lat: 41.8, provinceName: "辽东", weight: 1.1),
                ],
                rulerName: "臧荼", rulerTitle: "燕王",
                rulerMilitary: 82, rulerAdmin: 74, rulerDiplo: 72, rulerCharisma: 78,
                rulerTraits: ["BattleHardened", "Ambitious"]
            ),
            HistoricalNationSpec(
                id: "jiujiang", name: "九江", shortName: "英", color: "#E09F3E",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 116.5, capitalLat: 31.75, capitalName: "六安",
                anchors: [
                    HistoricalAnchor(lon: 115.86, lat: 28.68, provinceName: "豫章", weight: 1.05),
                    HistoricalAnchor(lon: 114.3, lat: 30.59, provinceName: "江夏", weight: 1.02),
                    HistoricalAnchor(lon: 117.05, lat: 30.51, provinceName: "皖城", weight: 0.98),
                ],
                rulerName: "英布", rulerTitle: "九江王",
                rulerMilitary: 92, rulerAdmin: 68, rulerDiplo: 66, rulerCharisma: 84,
                rulerTraits: ["Brave", "BattleHardened", "Ambitious"]
            ),
            HistoricalNationSpec(
                id: "hengshan", name: "衡山与临江", shortName: "荆", color: "#6B9080",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "feudal",
                capitalLon: 112.23, capitalLat: 30.33, capitalName: "江陵",
                anchors: [
                    HistoricalAnchor(lon: 112.94, lat: 28.23, provinceName: "长沙", weight: 1.1),
                    HistoricalAnchor(lon: 112.14, lat: 32.04, provinceName: "南阳", weight: 1.02),
                    HistoricalAnchor(lon: 110.48, lat: 29.12, provinceName: "武陵", weight: 1),
                ],
                rulerName: "吴芮", rulerTitle: "衡山王",
                rulerMilitary: 82, rulerAdmin: 84, rulerDiplo: 86, rulerCharisma: 88,
                rulerTraits: ["Beloved", "Just", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "nanyue_206", name: "南越", shortName: "越", color: "#2A9D8F",
                culture: "chinese", religion: "chineseFolk", polity: "Kingdom", style: "dynasty",
                capitalLon: 113.26, capitalLat: 23.13, capitalName: "番禺",
                anchors: [
                    HistoricalAnchor(lon: 110.29, lat: 25.27, provinceName: "桂林", weight: 1.12),
                    HistoricalAnchor(lon: 108.37, lat: 22.82, provinceName: "象郡", weight: 1.15),
                    HistoricalAnchor(lon: 119.3, lat: 26.07, provinceName: "闽越", weight: 1.1),
                    HistoricalAnchor(lon: 110.32, lat: 20.03, provinceName: "合浦", weight: 1.04),
                ],
                rulerName: "赵佗", rulerTitle: "南越武王",
                rulerMilitary: 88, rulerAdmin: 92, rulerDiplo: 90, rulerCharisma: 90,
                rulerTraits: ["Administrator", "Visionary", "Diplomatic"]
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "han_liu", defenderId: "yong_qin", casusBelli: "暗度陈仓·还定三秦"),
            HistoricalWarSpec(attackerId: "xichu", defenderId: "qi_tian", casusBelli: "齐地田荣反楚"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "关中三秦联防", memberIds: ["yong_qin", "sai_qin", "di_qin"]),
            HistoricalAllianceSpec(name: "楚系诸侯盟约", memberIds: ["xichu", "jiujiang", "hengshan"]),
        ],
        openingVassals: [
            HistoricalVassalSpec(overlordId: "xichu", vassalId: "yong_qin", tributeRate: 0.12),
            HistoricalVassalSpec(overlordId: "xichu", vassalId: "jiujiang", tributeRate: 0.12),
        ],
        tags: ["古典", "华夏", "楚汉", "统一大战"],
        eraOverride: "antiquity"
    )

    private static let sc_sui_tang_618 = HistoricalScenario(
        id: "sui_tang_618",
        title: "隋末唐初 · 群雄逐鹿",
        subtitle: "公元618年 · 晋阳起兵与虎牢关决战前夜 · 13势力",
        region: .huaxia,
        year: 618,
        startMonth: 5,
        startDay: 20,
        eraName: "武德元年",
        description: "隋炀帝江都遇弑，天下大乱。李渊父子晋阳起兵入长安建大唐，东面洛阳王世充、河北窦建德、中原瓦岗李密、荆楚萧铣、陇西薛仁杲与北疆东突厥虎视眈眈。秦王李世民玄甲铁骑初露锋芒，谁能再造大一统盛世？",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 230,
        nations: [
            HistoricalNationSpec(
                id: "tang_li", name: "大唐", shortName: "唐", color: "#D49A2A",
                culture: "chinese", religion: "confucian", polity: "Empire", style: "dynasty",
                capitalLon: 108.94, capitalLat: 34.27, capitalName: "长安",
                anchors: [
                    HistoricalAnchor(lon: 112.55, lat: 37.87, provinceName: "太原", weight: 1.12),
                    HistoricalAnchor(lon: 111.52, lat: 36.09, provinceName: "河东", weight: 1.02),
                    HistoricalAnchor(lon: 107.03, lat: 33.07, provinceName: "汉中", weight: 1.02),
                    HistoricalAnchor(lon: 104.07, lat: 30.67, provinceName: "益州", weight: 1.1),
                ],
                rulerName: "李渊", rulerTitle: "唐高祖",
                rulerMilitary: 84, rulerAdmin: 88, rulerDiplo: 90, rulerCharisma: 88,
                rulerTraits: ["Diplomatic", "Visionary", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "zheng_wang", name: "郑", shortName: "郑", color: "#A23B72",
                culture: "chinese", religion: "confucian", polity: "Empire", style: "warlord",
                capitalLon: 112.45, capitalLat: 34.62, capitalName: "洛阳",
                anchors: [
                    HistoricalAnchor(lon: 113.65, lat: 34.76, provinceName: "郑州", weight: 1.04),
                    HistoricalAnchor(lon: 114.35, lat: 34.79, provinceName: "汴州", weight: 1.02),
                    HistoricalAnchor(lon: 112.53, lat: 32.99, provinceName: "南阳", weight: 0.98),
                ],
                rulerName: "王世充", rulerTitle: "郑帝",
                rulerMilitary: 82, rulerAdmin: 78, rulerDiplo: 76, rulerCharisma: 74,
                rulerTraits: ["Ambitious", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "xia_dou", name: "大夏", shortName: "夏", color: "#2E86AB",
                culture: "chinese", religion: "chineseFolk", polity: "Kingdom", style: "warlord",
                capitalLon: 114.49, capitalLat: 36.61, capitalName: "洺州",
                anchors: [
                    HistoricalAnchor(lon: 114.51, lat: 38.04, provinceName: "恒州", weight: 1.06),
                    HistoricalAnchor(lon: 116.4, lat: 39.9, provinceName: "幽州", weight: 1.05),
                    HistoricalAnchor(lon: 117, lat: 36.67, provinceName: "齐州", weight: 1.04),
                    HistoricalAnchor(lon: 115.46, lat: 38.87, provinceName: "定州", weight: 1.02),
                ],
                rulerName: "窦建德", rulerTitle: "夏王",
                rulerMilitary: 88, rulerAdmin: 86, rulerDiplo: 84, rulerCharisma: 92,
                rulerTraits: ["Just", "Beloved", "BattleHardened"]
            ),
            HistoricalNationSpec(
                id: "wagang_li", name: "瓦岗魏", shortName: "瓦", color: "#F18F01",
                culture: "chinese", religion: "chineseFolk", polity: "Kingdom", style: "warlord",
                capitalLon: 115.03, capitalLat: 35.76, capitalName: "黎阳",
                anchors: [
                    HistoricalAnchor(lon: 117.18, lat: 34.26, provinceName: "彭城", weight: 1.05),
                    HistoricalAnchor(lon: 118.3, lat: 36.82, provinceName: "青州", weight: 1.04),
                    HistoricalAnchor(lon: 115.65, lat: 34.41, provinceName: "宋州", weight: 1),
                ],
                rulerName: "李密", rulerTitle: "魏公",
                rulerMilitary: 86, rulerAdmin: 80, rulerDiplo: 82, rulerCharisma: 86,
                rulerTraits: ["Ambitious", "Strategist"]
            ),
            HistoricalNationSpec(
                id: "liang_xiao", name: "大梁", shortName: "梁", color: "#3B7A57",
                culture: "chinese", religion: "buddhism", polity: "Empire", style: "dynasty",
                capitalLon: 112.23, capitalLat: 30.33, capitalName: "江陵",
                anchors: [
                    HistoricalAnchor(lon: 112.94, lat: 28.23, provinceName: "长沙", weight: 1.12),
                    HistoricalAnchor(lon: 114.3, lat: 30.59, provinceName: "鄂州", weight: 1.08),
                    HistoricalAnchor(lon: 115.86, lat: 28.68, provinceName: "洪州", weight: 1.06),
                    HistoricalAnchor(lon: 110.29, lat: 25.27, provinceName: "桂林", weight: 1.1),
                    HistoricalAnchor(lon: 113.26, lat: 23.13, provinceName: "广州", weight: 1.12),
                    HistoricalAnchor(lon: 108.37, lat: 22.82, provinceName: "交趾", weight: 1.08),
                ],
                rulerName: "萧铣", rulerTitle: "梁帝",
                rulerMilitary: 80, rulerAdmin: 82, rulerDiplo: 80, rulerCharisma: 82,
                rulerTraits: ["Ambitious", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "du_fuwei", name: "吴楚江淮", shortName: "吴", color: "#4E8098",
                culture: "chinese", religion: "chineseFolk", polity: "Kingdom", style: "warlord",
                capitalLon: 118.8, capitalLat: 32.06, capitalName: "丹阳",
                anchors: [
                    HistoricalAnchor(lon: 119.41, lat: 32.39, provinceName: "江都", weight: 1.05),
                    HistoricalAnchor(lon: 120.15, lat: 30.28, provinceName: "余杭", weight: 1.12),
                    HistoricalAnchor(lon: 117.28, lat: 31.86, provinceName: "历阳", weight: 1.04),
                    HistoricalAnchor(lon: 119.3, lat: 26.07, provinceName: "建安", weight: 1.08),
                ],
                rulerName: "杜伏威", rulerTitle: "吴王",
                rulerMilitary: 88, rulerAdmin: 80, rulerDiplo: 82, rulerCharisma: 86,
                rulerTraits: ["Brave", "Tactician", "BattleHardened"]
            ),
            HistoricalNationSpec(
                id: "qin_xue", name: "西秦", shortName: "秦", color: "#8C2F39",
                culture: "chinese", religion: "confucian", polity: "Empire", style: "warlord",
                capitalLon: 105.72, capitalLat: 34.58, capitalName: "天水",
                anchors: [
                    HistoricalAnchor(lon: 103.83, lat: 36.06, provinceName: "金城", weight: 1.1),
                    HistoricalAnchor(lon: 102.64, lat: 37.93, provinceName: "凉州", weight: 1.12),
                    HistoricalAnchor(lon: 107.64, lat: 35.73, provinceName: "泾州", weight: 1),
                ],
                rulerName: "薛仁杲", rulerTitle: "西秦帝",
                rulerMilitary: 88, rulerAdmin: 64, rulerDiplo: 60, rulerCharisma: 76,
                rulerTraits: ["Brave", "IronFist"]
            ),
            HistoricalNationSpec(
                id: "liu_wuzhou", name: "定杨", shortName: "刘", color: "#7F5539",
                culture: "chinese", religion: "buddhism", polity: "Kingdom", style: "warlord",
                capitalLon: 112.43, capitalLat: 39.33, capitalName: "马邑",
                anchors: [
                    HistoricalAnchor(lon: 113.3, lat: 40.08, provinceName: "云中", weight: 1.05),
                    HistoricalAnchor(lon: 111.67, lat: 40.84, provinceName: "定襄", weight: 1.05),
                ],
                rulerName: "刘武周", rulerTitle: "定杨可汗",
                rulerMilitary: 84, rulerAdmin: 70, rulerDiplo: 72, rulerCharisma: 78,
                rulerTraits: ["Brave", "Ambitious"]
            ),
            HistoricalNationSpec(
                id: "liang_shidu", name: "朔方梁", shortName: "朔", color: "#9C6644",
                culture: "chinese", religion: "chineseFolk", polity: "Kingdom", style: "warlord",
                capitalLon: 109.73, capitalLat: 38.29, capitalName: "朔方",
                anchors: [
                    HistoricalAnchor(lon: 106.27, lat: 38.47, provinceName: "灵武", weight: 1.08),
                    HistoricalAnchor(lon: 109.49, lat: 36.59, provinceName: "延州", weight: 0.96),
                ],
                rulerName: "梁师都", rulerTitle: "大度毗伽可汗",
                rulerMilitary: 78, rulerAdmin: 72, rulerDiplo: 74, rulerCharisma: 74,
                rulerTraits: ["Stubborn", "Ambitious"]
            ),
            HistoricalNationSpec(
                id: "sui_remnant", name: "大隋残部", shortName: "隋", color: "#6C757D",
                culture: "chinese", religion: "confucian", polity: "Empire", style: "dynasty",
                capitalLon: 112.14, capitalLat: 32.04, capitalName: "襄阳",
                anchors: [
                    HistoricalAnchor(lon: 114.08, lat: 32.12, provinceName: "申州", weight: 0.98),
                    HistoricalAnchor(lon: 115.03, lat: 30.22, provinceName: "蕲春", weight: 0.96),
                ],
                rulerName: "杨侗", rulerTitle: "隋皇泰主",
                rulerMilitary: 58, rulerAdmin: 72, rulerDiplo: 76, rulerCharisma: 78,
                rulerTraits: ["Patient", "Just"]
            ),
            HistoricalNationSpec(
                id: "east_turks", name: "东突厥汗国", shortName: "突", color: "#4A5759",
                culture: "turkic", religion: "tengri", polity: "Tribal", style: "khanate",
                capitalLon: 109.84, capitalLat: 40.66, capitalName: "定襄北庭",
                anchors: [
                    HistoricalAnchor(lon: 116.09, lat: 43.93, provinceName: "阴山北", weight: 1.2),
                    HistoricalAnchor(lon: 105, lat: 42.5, provinceName: "漠南", weight: 1.25),
                    HistoricalAnchor(lon: 118.96, lat: 42.26, provinceName: "契丹道", weight: 1.15),
                ],
                rulerName: "始毕可汗", rulerTitle: "大可汗",
                rulerMilitary: 88, rulerAdmin: 76, rulerDiplo: 78, rulerCharisma: 86,
                rulerTraits: ["Brave", "Ambitious", "BattleHardened"]
            ),
            HistoricalNationSpec(
                id: "goguryeo_618", name: "高句丽", shortName: "丽", color: "#3D5A80",
                culture: "korean", religion: "buddhism", polity: "Kingdom", style: "dynasty",
                capitalLon: 125.75, capitalLat: 39.02, capitalName: "平壤",
                anchors: [
                    HistoricalAnchor(lon: 123.43, lat: 41.8, provinceName: "辽东城", weight: 1.15),
                    HistoricalAnchor(lon: 124.38, lat: 40.13, provinceName: "安市城", weight: 1.08),
                    HistoricalAnchor(lon: 127, lat: 37.57, provinceName: "汉城", weight: 1.12),
                    HistoricalAnchor(lon: 128.6, lat: 35.87, provinceName: "新罗南", weight: 1.1),
                ],
                rulerName: "高建武", rulerTitle: "荣留王",
                rulerMilitary: 82, rulerAdmin: 82, rulerDiplo: 80, rulerCharisma: 82,
                rulerTraits: ["Patient", "BattleHardened"]
            ),
            HistoricalNationSpec(
                id: "tuyuhun_618", name: "吐谷浑与西南诸部", shortName: "浑", color: "#8A5A44",
                culture: "tibetan", religion: "buddhism", polity: "Kingdom", style: "khanate",
                capitalLon: 100.62, capitalLat: 36.28, capitalName: "伏俟城",
                anchors: [
                    HistoricalAnchor(lon: 101.78, lat: 36.62, provinceName: "鄯州", weight: 1.12),
                    HistoricalAnchor(lon: 98.49, lat: 39.73, provinceName: "敦煌", weight: 1.15),
                    HistoricalAnchor(lon: 102.71, lat: 25.04, provinceName: "南诏故地", weight: 1.18),
                ],
                rulerName: "慕容伏允", rulerTitle: "步萨钵可汗",
                rulerMilitary: 80, rulerAdmin: 76, rulerDiplo: 74, rulerCharisma: 78,
                rulerTraits: ["Stubborn", "Veteran"]
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "tang_li", defenderId: "qin_xue", casusBelli: "浅水原西征"),
            HistoricalWarSpec(attackerId: "zheng_wang", defenderId: "wagang_li", casusBelli: "邙山逐鹿洛阳"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "东突厥与北疆羁縻", memberIds: ["east_turks", "liu_wuzhou"]),
        ],
        tags: ["古典", "华夏", "盛唐", "群雄割据"],
        eraOverride: "medieval"
    )

    private static let sc_mongol_1234 = HistoricalScenario(
        id: "mongol_1234",
        title: "端平入洛 · 蒙宋决战",
        subtitle: "公元1234年 · 蔡州灭金后大蒙古帝国南下与南宋铁壁抗蒙 · 12势力",
        region: .china,
        year: 1234,
        startMonth: 6,
        startDay: 1,
        eraName: "端平元年",
        description: "公元1234年宋蒙联军蔡州灭金，缓冲已失。南宋乘虚「端平入洛」收复三京，却引来窝阔台汗三路大军全面南侵！襄阳、钓鱼城与长江水师筑起东方防线，蒙古万户铁骑则自漠北高原俯瞰四方。",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 300,
        nations: [
            HistoricalNationSpec(
                id: "mongol", name: "大蒙古国", shortName: "蒙", color: "#2F4858",
                culture: "mongol", religion: "tengri", polity: "Empire", style: "khanate",
                capitalLon: 102.84, capitalLat: 47.2, capitalName: "哈拉和林",
                anchors: [
                    HistoricalAnchor(lon: 116.4, lat: 39.9, provinceName: "燕京", weight: 1.25),
                    HistoricalAnchor(lon: 114.35, lat: 34.79, provinceName: "汴京", weight: 1.15),
                    HistoricalAnchor(lon: 108.94, lat: 34.27, provinceName: "京兆", weight: 1.12),
                    HistoricalAnchor(lon: 112.55, lat: 37.87, provinceName: "太原", weight: 1.1),
                    HistoricalAnchor(lon: 117, lat: 36.67, provinceName: "济南", weight: 1.08),
                    HistoricalAnchor(lon: 123.43, lat: 41.8, provinceName: "辽阳", weight: 1.15),
                    HistoricalAnchor(lon: 126.64, lat: 45.75, provinceName: "会宁", weight: 1.2),
                    HistoricalAnchor(lon: 106.27, lat: 38.47, provinceName: "中兴府", weight: 1.12),
                    HistoricalAnchor(lon: 103.83, lat: 36.06, provinceName: "兰州", weight: 1.08),
                ],
                rulerName: "窝阔台", rulerTitle: "大汗",
                rulerMilitary: 86, rulerAdmin: 90, rulerDiplo: 86, rulerCharisma: 88,
                rulerTraits: ["Administrator", "Visionary", "NaturalLeader"]
            ),
            HistoricalNationSpec(
                id: "nsong", name: "大宋", shortName: "宋", color: "#2B9EB3",
                culture: "chinese", religion: "confucian", polity: "Empire", style: "dynasty",
                capitalLon: 120.15, capitalLat: 30.28, capitalName: "临安",
                anchors: [
                    HistoricalAnchor(lon: 118.8, lat: 32.06, provinceName: "建康", weight: 1.15),
                    HistoricalAnchor(lon: 112.14, lat: 32.04, provinceName: "襄阳", weight: 1.14),
                    HistoricalAnchor(lon: 114.3, lat: 30.59, provinceName: "鄂州", weight: 1.14),
                    HistoricalAnchor(lon: 106.55, lat: 29.56, provinceName: "重庆", weight: 1.16),
                    HistoricalAnchor(lon: 104.07, lat: 30.67, provinceName: "成都", weight: 1.14),
                    HistoricalAnchor(lon: 112.94, lat: 28.23, provinceName: "潭州", weight: 1.1),
                    HistoricalAnchor(lon: 115.86, lat: 28.68, provinceName: "隆兴", weight: 1.08),
                    HistoricalAnchor(lon: 119.3, lat: 26.07, provinceName: "泉州", weight: 1.12),
                    HistoricalAnchor(lon: 113.26, lat: 23.13, provinceName: "广州", weight: 1.15),
                    HistoricalAnchor(lon: 110.29, lat: 25.27, provinceName: "静江", weight: 1.08),
                ],
                rulerName: "赵昀", rulerTitle: "宋理宗",
                rulerMilitary: 64, rulerAdmin: 78, rulerDiplo: 76, rulerCharisma: 76,
                rulerTraits: ["Patient", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "dali_1234", name: "大理国", shortName: "理", color: "#76A5AF",
                culture: "chinese", religion: "buddhism", polity: "Kingdom", style: "dynasty",
                capitalLon: 100.23, capitalLat: 25.6, capitalName: "大理",
                anchors: [
                    HistoricalAnchor(lon: 102.71, lat: 25.04, provinceName: "鄯阐", weight: 1.15),
                    HistoricalAnchor(lon: 99.16, lat: 25.11, provinceName: "永昌", weight: 1.12),
                    HistoricalAnchor(lon: 106.71, lat: 26.57, provinceName: "自杞", weight: 1.05),
                ],
                rulerName: "段智祥", rulerTitle: "大理神宗",
                rulerMilitary: 74, rulerAdmin: 84, rulerDiplo: 82, rulerCharisma: 84,
                rulerTraits: ["Just", "Patient", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "tibet_1234", name: "萨迦吐蕃", shortName: "藏", color: "#A36A5E",
                culture: "tibetan", religion: "tantric", polity: "Theocracy", style: "lamaism",
                capitalLon: 91.13, capitalLat: 29.65, capitalName: "拉萨",
                anchors: [
                    HistoricalAnchor(lon: 88.88, lat: 29.27, provinceName: "萨迦", weight: 1.3),
                    HistoricalAnchor(lon: 94.36, lat: 29.65, provinceName: "工布", weight: 1.2),
                    HistoricalAnchor(lon: 97.17, lat: 31.14, provinceName: "康区", weight: 1.2),
                    HistoricalAnchor(lon: 80.1, lat: 32.5, provinceName: "古格", weight: 1.3),
                ],
                rulerName: "萨迦班智达", rulerTitle: "萨迦法王",
                rulerMilitary: 66, rulerAdmin: 90, rulerDiplo: 92, rulerCharisma: 92,
                rulerTraits: ["Diplomatic", "Just", "Visionary"]
            ),
            HistoricalNationSpec(
                id: "chagatai_1234", name: "察合台汗国", shortName: "察", color: "#7A5C61",
                culture: "mongol", religion: "tengri", polity: "Empire", style: "khanate",
                capitalLon: 81.33, capitalLat: 43.92, capitalName: "阿力麻里",
                anchors: [
                    HistoricalAnchor(lon: 75.99, lat: 39.47, provinceName: "喀什噶尔", weight: 1.3),
                    HistoricalAnchor(lon: 87.62, lat: 43.82, provinceName: "别失八里", weight: 1.25),
                    HistoricalAnchor(lon: 93.51, lat: 42.82, provinceName: "哈密力", weight: 1.2),
                ],
                rulerName: "察合台", rulerTitle: "西域大汗",
                rulerMilitary: 88, rulerAdmin: 80, rulerDiplo: 72, rulerCharisma: 82,
                rulerTraits: ["IronFist", "Stubborn", "BattleHardened"]
            ),
            HistoricalNationSpec(
                id: "goryeo_1234", name: "高丽王国", shortName: "丽", color: "#4B7F52",
                culture: "korean", religion: "buddhism", polity: "Kingdom", style: "dynasty",
                capitalLon: 126.49, capitalLat: 37.75, capitalName: "江华岛",
                anchors: [
                    HistoricalAnchor(lon: 125.75, lat: 39.02, provinceName: "西京", weight: 1.1),
                    HistoricalAnchor(lon: 129.04, lat: 35.18, provinceName: "庆州", weight: 1.15),
                    HistoricalAnchor(lon: 127, lat: 37.57, provinceName: "南京", weight: 1.05),
                ],
                rulerName: "王暾", rulerTitle: "高丽高宗",
                rulerMilitary: 68, rulerAdmin: 76, rulerDiplo: 78, rulerCharisma: 76,
                rulerTraits: ["Patient"]
            ),
            HistoricalNationSpec(
                id: "kamakura_1234", name: "镰仓幕府", shortName: "镰", color: "#C8553D",
                culture: "japanese", religion: "shinto", polity: "Empire", style: "feudal",
                capitalLon: 139.55, capitalLat: 35.32, capitalName: "镰仓",
                anchors: [
                    HistoricalAnchor(lon: 135.76, lat: 35.01, provinceName: "京都", weight: 1.2),
                    HistoricalAnchor(lon: 130.4, lat: 33.59, provinceName: "太宰府", weight: 1.22),
                    HistoricalAnchor(lon: 132.46, lat: 34.39, provinceName: "安艺", weight: 1.12),
                    HistoricalAnchor(lon: 140.87, lat: 38.27, provinceName: "平泉", weight: 1.15),
                ],
                rulerName: "北条泰时", rulerTitle: "镰仓执权",
                rulerMilitary: 86, rulerAdmin: 94, rulerDiplo: 84, rulerCharisma: 90,
                rulerTraits: ["Just", "Administrator", "NaturalLeader"]
            ),
            HistoricalNationSpec(
                id: "daiviet_1234", name: "大越陈朝", shortName: "越", color: "#E9C46A",
                culture: "vietnamese", religion: "buddhism", polity: "Kingdom", style: "dynasty",
                capitalLon: 105.85, capitalLat: 21.03, capitalName: "升龙",
                anchors: [
                    HistoricalAnchor(lon: 105.78, lat: 19.8, provinceName: "清化", weight: 1.1),
                    HistoricalAnchor(lon: 105.68, lat: 18.68, provinceName: "义安", weight: 1.12),
                ],
                rulerName: "陈煚", rulerTitle: "陈太宗",
                rulerMilitary: 82, rulerAdmin: 86, rulerDiplo: 82, rulerCharisma: 86,
                rulerTraits: ["Brave", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "pagan_1234", name: "蒲甘王国", shortName: "缅", color: "#BC6C25",
                culture: "indian", religion: "buddhism", polity: "Kingdom", style: "dynasty",
                capitalLon: 94.86, capitalLat: 21.17, capitalName: "蒲甘",
                anchors: [
                    HistoricalAnchor(lon: 96.08, lat: 21.97, provinceName: "曼德勒", weight: 1.18),
                    HistoricalAnchor(lon: 96.15, lat: 19, provinceName: "卑谬", weight: 1.2),
                ],
                rulerName: "悉多罗婆", rulerTitle: "蒲甘国王",
                rulerMilitary: 76, rulerAdmin: 80, rulerDiplo: 78, rulerCharisma: 80,
                rulerTraits: ["Patient", "Just"]
            ),
            HistoricalNationSpec(
                id: "jurchen_east", name: "东真国", shortName: "真", color: "#8F2D56",
                culture: "mongol", religion: "buddhism", polity: "Kingdom", style: "warlord",
                capitalLon: 129.63, capitalLat: 44.55, capitalName: "南京城",
                anchors: [
                    HistoricalAnchor(lon: 130.36, lat: 46.8, provinceName: "松花江东", weight: 1.15),
                    HistoricalAnchor(lon: 131.88, lat: 43.12, provinceName: "海参崴故地", weight: 1.12),
                ],
                rulerName: "蒲鲜万奴", rulerTitle: "天王",
                rulerMilitary: 84, rulerAdmin: 78, rulerDiplo: 76, rulerCharisma: 80,
                rulerTraits: ["Stubborn", "Veteran", "BattleHardened"]
            ),
            HistoricalNationSpec(
                id: "delhi_edge", name: "北印德里前沿", shortName: "印", color: "#D4A373",
                culture: "indian", religion: "islam", polity: "Empire", style: "sultanate",
                capitalLon: 77.21, capitalLat: 28.61, capitalName: "德里",
                anchors: [
                    HistoricalAnchor(lon: 75.85, lat: 31, provinceName: "拉合尔", weight: 1.25),
                    HistoricalAnchor(lon: 83, lat: 25.31, provinceName: "贝拿勒斯", weight: 1.25),
                    HistoricalAnchor(lon: 88.36, lat: 22.57, provinceName: "孟加拉", weight: 1.25),
                ],
                rulerName: "伊勒图特米什", rulerTitle: "德里苏丹",
                rulerMilitary: 88, rulerAdmin: 88, rulerDiplo: 82, rulerCharisma: 86,
                rulerTraits: ["Administrator", "BattleHardened", "Visionary"]
            ),
            HistoricalNationSpec(
                id: "siberia_tribes", name: "林木中百姓与叶尼塞部", shortName: "林", color: "#5F7470",
                culture: "mongol", religion: "tengri", polity: "Tribal", style: "chiefdom",
                capitalLon: 104.3, capitalLat: 52.28, capitalName: "贝加尔营",
                anchors: [
                    HistoricalAnchor(lon: 113.5, lat: 52.03, provinceName: "石勒喀", weight: 1.2),
                    HistoricalAnchor(lon: 92.85, lat: 52.5, provinceName: "谦河", weight: 1.25),
                    HistoricalAnchor(lon: 127.53, lat: 50.25, provinceName: "黑龙江北", weight: 1.2),
                ],
                rulerName: "忽都合别乞", rulerTitle: "斡亦剌首领",
                rulerMilitary: 80, rulerAdmin: 72, rulerDiplo: 76, rulerCharisma: 78,
                rulerTraits: ["Diplomatic", "Veteran"]
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "mongol", defenderId: "nsong", casusBelli: "端平入洛·蒙宋全面开战"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "西南抗蒙唇齿盟约", memberIds: ["nsong", "dali_1234"]),
        ],
        tags: ["古典", "中国", "蒙宋", "守城决战"],
        eraOverride: "medieval"
    )

    private static let sc_yuan_ming_1360 = HistoricalScenario(
        id: "yuan_ming_1360",
        title: "鄱阳湖决战 · 元末明初",
        subtitle: "公元1360年 · 龙湾大捷后朱元璋、陈友谅、张士诚与大元天下争锋 · 12势力",
        region: .china,
        year: 1360,
        startMonth: 6,
        startDay: 1,
        eraName: "至正二十年",
        description: "至正二十年，元廷钞法崩坏、群雄并起。金陵朱元璋高筑墙广积粮，西有陈友谅数十万大汉楼船压境，东有张士诚富庶平江虎视，北有察罕帖木儿与扩廓帖木儿精骑护元。鄱阳湖惊天水战一触即发！",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 300,
        nations: [
            HistoricalNationSpec(
                id: "zhu_ming", name: "吴国（朱元璋）", shortName: "明", color: "#D62828",
                culture: "chinese", religion: "confucian", polity: "Kingdom", style: "dynasty",
                capitalLon: 118.8, capitalLat: 32.06, capitalName: "应天",
                anchors: [
                    HistoricalAnchor(lon: 117.28, lat: 31.86, provinceName: "和州", weight: 1.08),
                    HistoricalAnchor(lon: 118.36, lat: 31.33, provinceName: "太平", weight: 1.05),
                    HistoricalAnchor(lon: 119.65, lat: 29.08, provinceName: "婺州", weight: 1.06),
                    HistoricalAnchor(lon: 117.05, lat: 30.51, provinceName: "池州", weight: 1.04),
                ],
                rulerName: "朱元璋", rulerTitle: "吴国公",
                rulerMilitary: 95, rulerAdmin: 96, rulerDiplo: 90, rulerCharisma: 94,
                rulerTraits: ["Genius", "IronFist", "Visionary", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "yuan", name: "大元", shortName: "元", color: "#3D5A80",
                culture: "mongol", religion: "tantric", polity: "Empire", style: "dynasty",
                capitalLon: 116.4, capitalLat: 39.9, capitalName: "大都",
                anchors: [
                    HistoricalAnchor(lon: 116.09, lat: 43.93, provinceName: "上都", weight: 1.2),
                    HistoricalAnchor(lon: 123.43, lat: 41.8, provinceName: "辽阳", weight: 1.22),
                    HistoricalAnchor(lon: 126.64, lat: 45.75, provinceName: "开元路", weight: 1.2),
                    HistoricalAnchor(lon: 111.67, lat: 40.84, provinceName: "大同", weight: 1.15),
                    HistoricalAnchor(lon: 102.84, lat: 47.2, provinceName: "和林", weight: 1.28),
                    HistoricalAnchor(lon: 103.83, lat: 36.06, provinceName: "甘肃", weight: 1.18),
                    HistoricalAnchor(lon: 102.71, lat: 25.04, provinceName: "云南梁王", weight: 1.18),
                    HistoricalAnchor(lon: 113.26, lat: 23.13, provinceName: "岭南元镇", weight: 1.12),
                ],
                rulerName: "妥懽帖睦尔", rulerTitle: "元顺帝",
                rulerMilitary: 58, rulerAdmin: 62, rulerDiplo: 68, rulerCharisma: 66,
                rulerTraits: ["Patient"]
            ),
            HistoricalNationSpec(
                id: "chahan_yuan", name: "河南王部", shortName: "察", color: "#5C6B73",
                culture: "mongol", religion: "confucian", polity: "Kingdom", style: "warlord",
                capitalLon: 112.45, capitalLat: 34.62, capitalName: "洛阳",
                anchors: [
                    HistoricalAnchor(lon: 112.55, lat: 37.87, provinceName: "太原", weight: 1.12),
                    HistoricalAnchor(lon: 108.94, lat: 34.27, provinceName: "奉元", weight: 1.12),
                    HistoricalAnchor(lon: 114.35, lat: 34.79, provinceName: "汴梁", weight: 1.08),
                ],
                rulerName: "察罕帖木儿", rulerTitle: "中书平章·河南王",
                rulerMilitary: 93, rulerAdmin: 84, rulerDiplo: 80, rulerCharisma: 88,
                rulerTraits: ["Genius", "BattleHardened", "Brave"]
            ),
            HistoricalNationSpec(
                id: "chen_han", name: "大汉（陈友谅）", shortName: "汉", color: "#3A506B",
                culture: "chinese", religion: "whiteLotus", polity: "Empire", style: "warlord",
                capitalLon: 114.3, capitalLat: 30.59, capitalName: "武昌",
                anchors: [
                    HistoricalAnchor(lon: 115.86, lat: 28.68, provinceName: "洪都", weight: 1.12),
                    HistoricalAnchor(lon: 116, lat: 29.71, provinceName: "江州", weight: 1.1),
                    HistoricalAnchor(lon: 112.94, lat: 28.23, provinceName: "潭州", weight: 1.12),
                    HistoricalAnchor(lon: 112.23, lat: 30.33, provinceName: "荆州", weight: 1.1),
                    HistoricalAnchor(lon: 112.14, lat: 32.04, provinceName: "襄阳", weight: 1.05),
                ],
                rulerName: "陈友谅", rulerTitle: "大汉皇帝",
                rulerMilitary: 88, rulerAdmin: 76, rulerDiplo: 72, rulerCharisma: 84,
                rulerTraits: ["Ambitious", "Brave", "Hawkish"]
            ),
            HistoricalNationSpec(
                id: "zhang_wu", name: "东吴（张士诚）", shortName: "诚", color: "#E9C46A",
                culture: "chinese", religion: "chineseFolk", polity: "Kingdom", style: "warlord",
                capitalLon: 120.62, capitalLat: 31.3, capitalName: "平江",
                anchors: [
                    HistoricalAnchor(lon: 120.15, lat: 30.28, provinceName: "杭州", weight: 1.1),
                    HistoricalAnchor(lon: 121.47, lat: 31.23, provinceName: "松江", weight: 1.05),
                    HistoricalAnchor(lon: 119.41, lat: 32.39, provinceName: "扬州", weight: 1.05),
                    HistoricalAnchor(lon: 119.02, lat: 33.61, provinceName: "淮安", weight: 1.02),
                ],
                rulerName: "张士诚", rulerTitle: "诚王",
                rulerMilitary: 76, rulerAdmin: 84, rulerDiplo: 80, rulerCharisma: 84,
                rulerTraits: ["Financier", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "ming_xia", name: "明夏（明玉珍）", shortName: "夏", color: "#52B788",
                culture: "chinese", religion: "whiteLotus", polity: "Empire", style: "dynasty",
                capitalLon: 106.55, capitalLat: 29.56, capitalName: "重庆",
                anchors: [
                    HistoricalAnchor(lon: 104.07, lat: 30.67, provinceName: "成都", weight: 1.18),
                    HistoricalAnchor(lon: 107.03, lat: 33.07, provinceName: "兴元", weight: 1.08),
                    HistoricalAnchor(lon: 106.71, lat: 26.57, provinceName: "播州", weight: 1.08),
                ],
                rulerName: "明玉珍", rulerTitle: "陇蜀王",
                rulerMilitary: 86, rulerAdmin: 84, rulerDiplo: 80, rulerCharisma: 86,
                rulerTraits: ["Just", "Brave", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "red_turban", name: "大宋红巾军", shortName: "巾", color: "#E76F51",
                culture: "chinese", religion: "whiteLotus", polity: "Empire", style: "warlord",
                capitalLon: 115.65, capitalLat: 34.41, capitalName: "安丰",
                anchors: [
                    HistoricalAnchor(lon: 117.18, lat: 34.26, provinceName: "徐州", weight: 1.05),
                    HistoricalAnchor(lon: 117, lat: 36.67, provinceName: "益都", weight: 1.1),
                    HistoricalAnchor(lon: 120.38, lat: 36.07, provinceName: "胶东", weight: 1.05),
                ],
                rulerName: "韩林儿", rulerTitle: "小明王",
                rulerMilitary: 62, rulerAdmin: 68, rulerDiplo: 76, rulerCharisma: 82,
                rulerTraits: ["Beloved"]
            ),
            HistoricalNationSpec(
                id: "fang_guozhen", name: "浙东方氏与闽越", shortName: "方", color: "#264653",
                culture: "chinese", religion: "chineseFolk", polity: "Kingdom", style: "warlord",
                capitalLon: 121.55, capitalLat: 29.87, capitalName: "庆元",
                anchors: [
                    HistoricalAnchor(lon: 120.67, lat: 28, provinceName: "温州", weight: 1.05),
                    HistoricalAnchor(lon: 121.42, lat: 28.66, provinceName: "台州", weight: 1.02),
                    HistoricalAnchor(lon: 119.3, lat: 26.07, provinceName: "福州", weight: 1.12),
                ],
                rulerName: "方国珍", rulerTitle: "衢国公",
                rulerMilitary: 80, rulerAdmin: 82, rulerDiplo: 86, rulerCharisma: 80,
                rulerTraits: ["ShipMaster", "Diplomatic", "Financier"]
            ),
            HistoricalNationSpec(
                id: "goryeo_1360", name: "高丽王国", shortName: "丽", color: "#4B7F52",
                culture: "korean", religion: "buddhism", polity: "Kingdom", style: "dynasty",
                capitalLon: 126.56, capitalLat: 37.97, capitalName: "开京",
                anchors: [
                    HistoricalAnchor(lon: 125.75, lat: 39.02, provinceName: "西京", weight: 1.12),
                    HistoricalAnchor(lon: 129.04, lat: 35.18, provinceName: "金海", weight: 1.14),
                    HistoricalAnchor(lon: 127, lat: 37.57, provinceName: "汉阳", weight: 1.06),
                ],
                rulerName: "王颛", rulerTitle: "高丽恭愍王",
                rulerMilitary: 78, rulerAdmin: 84, rulerDiplo: 82, rulerCharisma: 82,
                rulerTraits: ["Ambitious", "Visionary"]
            ),
            HistoricalNationSpec(
                id: "muromachi_1360", name: "室町幕府", shortName: "室", color: "#BC4749",
                culture: "japanese", religion: "shinto", polity: "Empire", style: "feudal",
                capitalLon: 135.76, capitalLat: 35.01, capitalName: "京都",
                anchors: [
                    HistoricalAnchor(lon: 139.55, lat: 35.32, provinceName: "镰仓", weight: 1.2),
                    HistoricalAnchor(lon: 130.4, lat: 33.59, provinceName: "博多", weight: 1.22),
                    HistoricalAnchor(lon: 132.46, lat: 34.39, provinceName: "安艺", weight: 1.12),
                    HistoricalAnchor(lon: 140.87, lat: 38.27, provinceName: "奥州", weight: 1.18),
                ],
                rulerName: "足利义诠", rulerTitle: "征夷大将军",
                rulerMilitary: 80, rulerAdmin: 78, rulerDiplo: 76, rulerCharisma: 78,
                rulerTraits: ["Veteran", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "daiviet_1360", name: "大越陈朝", shortName: "越", color: "#8CB369",
                culture: "vietnamese", religion: "buddhism", polity: "Kingdom", style: "dynasty",
                capitalLon: 105.85, capitalLat: 21.03, capitalName: "升龙",
                anchors: [
                    HistoricalAnchor(lon: 105.78, lat: 19.8, provinceName: "清化", weight: 1.12),
                    HistoricalAnchor(lon: 105.68, lat: 18.68, provinceName: "义安", weight: 1.14),
                ],
                rulerName: "陈暭", rulerTitle: "陈裕宗",
                rulerMilitary: 70, rulerAdmin: 74, rulerDiplo: 76, rulerCharisma: 74,
                rulerTraits: ["Patient"]
            ),
            HistoricalNationSpec(
                id: "tibet_1360", name: "帕竹吐蕃", shortName: "藏", color: "#9E7B6B",
                culture: "tibetan", religion: "tantric", polity: "Theocracy", style: "lamaism",
                capitalLon: 91.13, capitalLat: 29.65, capitalName: "泽当",
                anchors: [
                    HistoricalAnchor(lon: 88.88, lat: 29.27, provinceName: "日喀则", weight: 1.32),
                    HistoricalAnchor(lon: 94.36, lat: 29.65, provinceName: "林芝", weight: 1.25),
                    HistoricalAnchor(lon: 97.17, lat: 31.14, provinceName: "昌都", weight: 1.22),
                    HistoricalAnchor(lon: 80.1, lat: 32.5, provinceName: "阿里", weight: 1.32),
                ],
                rulerName: "绛曲坚赞", rulerTitle: "大司徒帕竹王",
                rulerMilitary: 86, rulerAdmin: 92, rulerDiplo: 88, rulerCharisma: 88,
                rulerTraits: ["Administrator", "Visionary", "Just"]
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "chen_han", defenderId: "zhu_ming", casusBelli: "龙湾鄱阳湖大决战"),
            HistoricalWarSpec(attackerId: "yuan", defenderId: "red_turban", casusBelli: "围剿大宋红巾军"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "大元朝廷与河南总兵", memberIds: ["yuan", "chahan_yuan"]),
        ],
        tags: ["古典", "中国", "大明", "水战统一"],
        eraOverride: "medieval"
    )

    private static let sc_thirty_years_1618 = HistoricalScenario(
        id: "thirty_years_1618",
        title: "三十年战争 · 宗教铁火",
        subtitle: "公元1618年 · 布拉格掷窗事件与全欧霸权决战 · 17势力",
        region: .europe,
        year: 1618,
        startMonth: 5,
        startDay: 23,
        eraName: "神圣罗马风云",
        description: "1618年5月布拉格掷窗事件引爆欧洲史上最惨烈的宗教与霸权大战。哈布斯堡奥地利与西班牙双雄合流，新教波希米亚、北方雄狮瑞典古斯塔夫二世、红衣主教黎塞留掌舵的法兰西与荷兰联省轮番入局！",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 310,
        nations: [
            HistoricalNationSpec(
                id: "habsburg", name: "哈布斯堡奥地利", shortName: "奥", color: "#E0C068",
                culture: "german", religion: "catholic", polity: "Empire", style: "absolute",
                capitalLon: 16.37, capitalLat: 48.21, capitalName: "维也纳",
                anchors: [
                    HistoricalAnchor(lon: 15.44, lat: 47.07, provinceName: "格拉茨", weight: 1.05),
                    HistoricalAnchor(lon: 11.39, lat: 47.27, provinceName: "因斯布鲁克", weight: 1.02),
                    HistoricalAnchor(lon: 17.11, lat: 48.15, provinceName: "普雷斯堡", weight: 1.05),
                ],
                rulerName: "斐迪南二世", rulerTitle: "神圣罗马皇帝",
                rulerMilitary: 76, rulerAdmin: 82, rulerDiplo: 80, rulerCharisma: 78,
                rulerTraits: ["Stubborn", "IronFist"]
            ),
            HistoricalNationSpec(
                id: "bohemia", name: "波希米亚新教邦联", shortName: "波", color: "#A3483B",
                culture: "german", religion: "protestant", polity: "Kingdom", style: "feudal",
                capitalLon: 14.43, capitalLat: 50.08, capitalName: "布拉格",
                anchors: [
                    HistoricalAnchor(lon: 16.61, lat: 49.19, provinceName: "布尔诺", weight: 1),
                    HistoricalAnchor(lon: 17.03, lat: 51.11, provinceName: "布雷斯劳", weight: 1.04),
                    HistoricalAnchor(lon: 8.68, lat: 49.41, provinceName: "普法尔茨", weight: 0.96),
                ],
                rulerName: "腓特烈五世", rulerTitle: "冬王·选侯",
                rulerMilitary: 70, rulerAdmin: 72, rulerDiplo: 76, rulerCharisma: 78,
                rulerTraits: ["Ambitious"]
            ),
            HistoricalNationSpec(
                id: "bavaria", name: "巴伐利亚天主教同盟", shortName: "巴", color: "#4F86C6",
                culture: "german", religion: "catholic", polity: "Kingdom", style: "feudal",
                capitalLon: 11.58, capitalLat: 48.14, capitalName: "慕尼黑",
                anchors: [
                    HistoricalAnchor(lon: 11.08, lat: 49.45, provinceName: "纽伦堡", weight: 1),
                    HistoricalAnchor(lon: 9.18, lat: 48.78, provinceName: "斯图加特", weight: 1.02),
                    HistoricalAnchor(lon: 6.96, lat: 50.94, provinceName: "科隆", weight: 1.04),
                ],
                rulerName: "马克西米利安一世", rulerTitle: "巴伐利亚公爵",
                rulerMilitary: 86, rulerAdmin: 90, rulerDiplo: 84, rulerCharisma: 82,
                rulerTraits: ["Administrator", "Financier", "IronFist"]
            ),
            HistoricalNationSpec(
                id: "france", name: "法兰西王国", shortName: "法", color: "#2E62A1",
                culture: "french", religion: "catholic", polity: "Kingdom", style: "absolute",
                capitalLon: 2.35, capitalLat: 48.86, capitalName: "巴黎",
                anchors: [
                    HistoricalAnchor(lon: 4.83, lat: 45.76, provinceName: "里昂", weight: 1.12),
                    HistoricalAnchor(lon: -0.58, lat: 44.84, provinceName: "波尔多", weight: 1.12),
                    HistoricalAnchor(lon: 5.37, lat: 43.3, provinceName: "马赛", weight: 1.1),
                    HistoricalAnchor(lon: 7.75, lat: 48.57, provinceName: "梅斯", weight: 1.02),
                    HistoricalAnchor(lon: -1.55, lat: 47.22, provinceName: "南特", weight: 1.08),
                ],
                rulerName: "路易十三", rulerTitle: "法兰西国王",
                rulerMilitary: 78, rulerAdmin: 80, rulerDiplo: 78, rulerCharisma: 80,
                rulerTraits: ["Stubborn", "Brave"]
            ),
            HistoricalNationSpec(
                id: "sweden", name: "瑞典帝国", shortName: "瑞", color: "#2A72B8",
                culture: "norse", religion: "protestant", polity: "Empire", style: "constitutional",
                capitalLon: 18.07, capitalLat: 59.33, capitalName: "斯德哥尔摩",
                anchors: [
                    HistoricalAnchor(lon: 11.97, lat: 57.71, provinceName: "哥德堡", weight: 1.12),
                    HistoricalAnchor(lon: 24.94, lat: 60.17, provinceName: "赫尔辛基", weight: 1.2),
                    HistoricalAnchor(lon: 24.75, lat: 59.44, provinceName: "雷瓦尔", weight: 1.15),
                ],
                rulerName: "古斯塔夫二世·阿道夫", rulerTitle: "北方雄狮",
                rulerMilitary: 99, rulerAdmin: 92, rulerDiplo: 88, rulerCharisma: 96,
                rulerTraits: ["Genius", "Strategist", "Brave", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "spain", name: "西班牙帝国", shortName: "西", color: "#D4A024",
                culture: "spanish", religion: "catholic", polity: "Empire", style: "absolute",
                capitalLon: -3.7, capitalLat: 40.42, capitalName: "马德里",
                anchors: [
                    HistoricalAnchor(lon: -5.98, lat: 37.39, provinceName: "塞维利亚", weight: 1.15),
                    HistoricalAnchor(lon: 2.17, lat: 41.39, provinceName: "巴塞罗那", weight: 1.12),
                    HistoricalAnchor(lon: -9.14, lat: 38.72, provinceName: "里斯本", weight: 1.15),
                    HistoricalAnchor(lon: 4.35, lat: 50.85, provinceName: "布鲁塞尔", weight: 1.05),
                    HistoricalAnchor(lon: 9.19, lat: 45.46, provinceName: "米兰", weight: 1.06),
                    HistoricalAnchor(lon: 14.27, lat: 40.85, provinceName: "那不勒斯", weight: 1.15),
                ],
                rulerName: "腓力三世", rulerTitle: "西班牙与葡萄牙国王",
                rulerMilitary: 66, rulerAdmin: 70, rulerDiplo: 74, rulerCharisma: 72,
                rulerTraits: ["Patient"]
            ),
            HistoricalNationSpec(
                id: "england_1618", name: "英格兰与苏格兰", shortName: "英", color: "#C83E4D",
                culture: "english", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: -0.13, capitalLat: 51.51, capitalName: "伦敦",
                anchors: [
                    HistoricalAnchor(lon: -3.19, lat: 55.95, provinceName: "爱丁堡", weight: 1.18),
                    HistoricalAnchor(lon: -6.26, lat: 53.35, provinceName: "都柏林", weight: 1.15),
                    HistoricalAnchor(lon: -2.59, lat: 51.45, provinceName: "布里斯托尔", weight: 1.1),
                ],
                rulerName: "詹姆斯一世", rulerTitle: "不列颠国王",
                rulerMilitary: 68, rulerAdmin: 80, rulerDiplo: 84, rulerCharisma: 78,
                rulerTraits: ["Diplomatic", "Patient"]
            ),
            HistoricalNationSpec(
                id: "netherlands", name: "荷兰联省共和国", shortName: "荷", color: "#E87A24",
                culture: "dutch", religion: "protestant", polity: "Republic", style: "parliamentary",
                capitalLon: 4.9, capitalLat: 52.37, capitalName: "阿姆斯特丹",
                anchors: [
                    HistoricalAnchor(lon: 4.48, lat: 51.92, provinceName: "鹿特丹", weight: 0.96),
                    HistoricalAnchor(lon: 6.57, lat: 53.22, provinceName: "格罗宁根", weight: 0.98),
                ],
                rulerName: "拿骚·莫里斯", rulerTitle: "联省执政·军事革新家",
                rulerMilitary: 94, rulerAdmin: 86, rulerDiplo: 82, rulerCharisma: 88,
                rulerTraits: ["Genius", "Tactician", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "denmark_1618", name: "丹麦-挪威", shortName: "丹", color: "#B54444",
                culture: "norse", religion: "protestant", polity: "Kingdom", style: "absolute",
                capitalLon: 12.57, capitalLat: 55.68, capitalName: "哥本哈根",
                anchors: [
                    HistoricalAnchor(lon: 10.75, lat: 59.91, provinceName: "奥斯陆", weight: 1.2),
                    HistoricalAnchor(lon: 5.32, lat: 60.39, provinceName: "卑尔根", weight: 1.18),
                    HistoricalAnchor(lon: 9.99, lat: 53.55, provinceName: "荷尔斯泰因", weight: 1.02),
                ],
                rulerName: "克里斯蒂安四世", rulerTitle: "丹麦-挪威国王",
                rulerMilitary: 82, rulerAdmin: 86, rulerDiplo: 80, rulerCharisma: 86,
                rulerTraits: ["Brave", "ShipMaster", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "poland_1618", name: "波兰-立陶宛联邦", shortName: "波立", color: "#D6687A",
                culture: "polish", religion: "catholic", polity: "Federation", style: "parliamentary",
                capitalLon: 21.01, capitalLat: 52.23, capitalName: "华沙",
                anchors: [
                    HistoricalAnchor(lon: 19.94, lat: 50.06, provinceName: "克拉科夫", weight: 1.12),
                    HistoricalAnchor(lon: 25.28, lat: 54.69, provinceName: "维尔纽斯", weight: 1.18),
                    HistoricalAnchor(lon: 30.52, lat: 50.45, provinceName: "基辅", weight: 1.2),
                    HistoricalAnchor(lon: 24.03, lat: 49.84, provinceName: "利沃夫", weight: 1.14),
                    HistoricalAnchor(lon: 18.65, lat: 54.35, provinceName: "但泽", weight: 1.08),
                ],
                rulerName: "齐格蒙特三世", rulerTitle: "联邦国王",
                rulerMilitary: 78, rulerAdmin: 78, rulerDiplo: 76, rulerCharisma: 78,
                rulerTraits: ["Stubborn", "Ambitious"]
            ),
            HistoricalNationSpec(
                id: "russia_1618", name: "俄罗斯沙皇国", shortName: "俄", color: "#407A52",
                culture: "slavic", religion: "orthodox", polity: "Empire", style: "absolute",
                capitalLon: 37.62, capitalLat: 55.75, capitalName: "莫斯科",
                anchors: [
                    HistoricalAnchor(lon: 31.27, lat: 58.52, provinceName: "诺夫哥罗德", weight: 1.2),
                    HistoricalAnchor(lon: 44, lat: 56.33, provinceName: "下诺夫哥罗德", weight: 1.2),
                    HistoricalAnchor(lon: 40.52, lat: 64.54, provinceName: "阿尔汉格尔斯克", weight: 1.25),
                    HistoricalAnchor(lon: 39.2, lat: 51.66, provinceName: "沃罗涅日", weight: 1.18),
                ],
                rulerName: "米哈伊尔一世·罗曼诺夫", rulerTitle: "全俄沙皇",
                rulerMilitary: 72, rulerAdmin: 82, rulerDiplo: 80, rulerCharisma: 82,
                rulerTraits: ["Patient", "Just"]
            ),
            HistoricalNationSpec(
                id: "ottoman", name: "奥斯曼帝国", shortName: "奥斯曼", color: "#4B8B3B",
                culture: "turkic", religion: "islam", polity: "Empire", style: "sultanate",
                capitalLon: 28.98, capitalLat: 41.01, capitalName: "君士坦丁堡",
                anchors: [
                    HistoricalAnchor(lon: 19.04, lat: 47.5, provinceName: "布达", weight: 1.12),
                    HistoricalAnchor(lon: 20.45, lat: 44.79, provinceName: "贝尔格莱德", weight: 1.12),
                    HistoricalAnchor(lon: 23.32, lat: 42.7, provinceName: "索非亚", weight: 1.1),
                    HistoricalAnchor(lon: 23.73, lat: 37.98, provinceName: "雅典", weight: 1.12),
                    HistoricalAnchor(lon: 32.86, lat: 39.93, provinceName: "安卡拉", weight: 1.2),
                    HistoricalAnchor(lon: 34.1, lat: 44.95, provinceName: "克里米亚", weight: 1.12),
                ],
                rulerName: "奥斯曼二世", rulerTitle: "苏丹",
                rulerMilitary: 80, rulerAdmin: 78, rulerDiplo: 74, rulerCharisma: 80,
                rulerTraits: ["Ambitious", "Brave"]
            ),
            HistoricalNationSpec(
                id: "brandenburg_1618", name: "勃兰登堡-普鲁士", shortName: "普", color: "#3E4C5E",
                culture: "german", religion: "protestant", polity: "Kingdom", style: "feudal",
                capitalLon: 13.4, capitalLat: 52.52, capitalName: "柏林",
                anchors: [
                    HistoricalAnchor(lon: 20.51, lat: 54.71, provinceName: "柯尼斯堡", weight: 1.1),
                    HistoricalAnchor(lon: 14.55, lat: 53.43, provinceName: "什切青", weight: 1),
                ],
                rulerName: "约翰·西吉斯蒙德", rulerTitle: "勃兰登堡选侯",
                rulerMilitary: 76, rulerAdmin: 80, rulerDiplo: 82, rulerCharisma: 78,
                rulerTraits: ["Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "saxony_1618", name: "萨克森选侯国", shortName: "萨", color: "#7A9A7E",
                culture: "german", religion: "protestant", polity: "Kingdom", style: "feudal",
                capitalLon: 13.74, capitalLat: 51.05, capitalName: "德累斯顿",
                anchors: [
                    HistoricalAnchor(lon: 12.37, lat: 51.34, provinceName: "莱比锡", weight: 1),
                    HistoricalAnchor(lon: 11.63, lat: 52.12, provinceName: "马格德堡", weight: 1.02),
                ],
                rulerName: "约翰·格奥尔格一世", rulerTitle: "萨克森选侯",
                rulerMilitary: 76, rulerAdmin: 80, rulerDiplo: 80, rulerCharisma: 76,
                rulerTraits: ["Patient", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "venice_1618", name: "威尼斯共和国", shortName: "威", color: "#C84B31",
                culture: "italian", religion: "catholic", polity: "Republic", style: "parliamentary",
                capitalLon: 12.32, capitalLat: 45.44, capitalName: "威尼斯",
                anchors: [
                    HistoricalAnchor(lon: 15.98, lat: 45.81, provinceName: "达尔马提亚", weight: 1.04),
                    HistoricalAnchor(lon: 10.99, lat: 45.44, provinceName: "维罗纳", weight: 0.96),
                ],
                rulerName: "安东尼奥·普里乌利", rulerTitle: "威尼斯总督",
                rulerMilitary: 72, rulerAdmin: 86, rulerDiplo: 88, rulerCharisma: 82,
                rulerTraits: ["Financier", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "papal_1618", name: "教皇国与意邦", shortName: "教", color: "#E8D5B7",
                culture: "italian", religion: "catholic", polity: "Theocracy", style: "lamaism",
                capitalLon: 12.5, capitalLat: 41.9, capitalName: "罗马",
                anchors: [
                    HistoricalAnchor(lon: 11.25, lat: 43.77, provinceName: "佛罗伦萨", weight: 1.04),
                    HistoricalAnchor(lon: 7.69, lat: 45.07, provinceName: "都灵", weight: 1.05),
                ],
                rulerName: "保禄五世", rulerTitle: "教宗",
                rulerMilitary: 62, rulerAdmin: 84, rulerDiplo: 92, rulerCharisma: 86,
                rulerTraits: ["Diplomatic", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "switzerland_1618", name: "瑞士联邦", shortName: "瑞邦", color: "#D9534F",
                culture: "german", religion: "protestant", polity: "Federation", style: "confederation",
                capitalLon: 7.45, capitalLat: 46.95, capitalName: "伯尔尼",
                anchors: [
                    HistoricalAnchor(lon: 8.54, lat: 47.37, provinceName: "苏黎世", weight: 0.96),
                    HistoricalAnchor(lon: 6.14, lat: 46.2, provinceName: "日内瓦", weight: 0.94),
                ],
                rulerName: "约翰·鲁道夫·韦特施泰因", rulerTitle: "联邦议长",
                rulerMilitary: 74, rulerAdmin: 88, rulerDiplo: 94, rulerCharisma: 86,
                rulerTraits: ["Diplomatic", "Just", "Patient"]
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "habsburg", defenderId: "bohemia", casusBelli: "布拉格掷窗事件·平定波希米亚"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "哈布斯堡天主教同盟", memberIds: ["habsburg", "spain", "bavaria"]),
            HistoricalAllianceSpec(name: "新教同盟核心", memberIds: ["bohemia", "netherlands"]),
        ],
        tags: ["火器", "欧洲", "宗教大战", "威斯特伐利亚"],
        eraOverride: "gunpowder"
    )

    private static let sc_seven_years_1756 = HistoricalScenario(
        id: "seven_years_1756",
        title: "七年战争 · 欧陆铁血",
        subtitle: "公元1756年 · 腓特烈大帝以一敌三与第一次全球争霸 · 16势力",
        region: .europe,
        year: 1756,
        startMonth: 8,
        startDay: 29,
        eraName: "启蒙铁血纪",
        description: "1756年8月，面对奥地利、法兰西、俄罗斯、瑞典组成的反普大包围网，普鲁士腓特烈大帝先发制人奇袭萨克森！斜行阵法横扫罗斯巴赫与洛伊滕，海上大不列颠与波旁法西决战大西洋，近代第一次真正的世界大战全面爆发！",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 320,
        nations: [
            HistoricalNationSpec(
                id: "prussia", name: "普鲁士王国", shortName: "普", color: "#2F3E4E",
                culture: "german", religion: "protestant", polity: "Kingdom", style: "absolute",
                capitalLon: 13.4, capitalLat: 52.52, capitalName: "柏林",
                anchors: [
                    HistoricalAnchor(lon: 17.03, lat: 51.11, provinceName: "布雷斯劳", weight: 1.12),
                    HistoricalAnchor(lon: 20.51, lat: 54.71, provinceName: "柯尼斯堡", weight: 1.1),
                    HistoricalAnchor(lon: 14.55, lat: 53.43, provinceName: "什切青", weight: 1.04),
                    HistoricalAnchor(lon: 11.63, lat: 52.12, provinceName: "马格德堡", weight: 1.04),
                ],
                rulerName: "腓特烈二世", rulerTitle: "腓特烈大帝",
                rulerMilitary: 99, rulerAdmin: 94, rulerDiplo: 88, rulerCharisma: 95,
                rulerTraits: ["Genius", "Strategist", "Tactician", "IronFist"]
            ),
            HistoricalNationSpec(
                id: "britain", name: "大不列颠王国", shortName: "英", color: "#C83E4D",
                culture: "english", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: -0.13, capitalLat: 51.51, capitalName: "伦敦",
                anchors: [
                    HistoricalAnchor(lon: -3.19, lat: 55.95, provinceName: "爱丁堡", weight: 1.18),
                    HistoricalAnchor(lon: -6.26, lat: 53.35, provinceName: "都柏林", weight: 1.16),
                    HistoricalAnchor(lon: 9.73, lat: 52.37, provinceName: "汉诺威", weight: 1.04),
                    HistoricalAnchor(lon: -2.59, lat: 51.45, provinceName: "朴茨茅斯", weight: 1.12),
                ],
                rulerName: "乔治二世", rulerTitle: "大不列颠国王",
                rulerMilitary: 76, rulerAdmin: 78, rulerDiplo: 80, rulerCharisma: 78,
                rulerTraits: ["Brave", "Veteran"]
            ),
            HistoricalNationSpec(
                id: "france", name: "法兰西王国", shortName: "法", color: "#2B5B9E",
                culture: "french", religion: "catholic", polity: "Kingdom", style: "absolute",
                capitalLon: 2.35, capitalLat: 48.86, capitalName: "巴黎",
                anchors: [
                    HistoricalAnchor(lon: 4.83, lat: 45.76, provinceName: "里昂", weight: 1.14),
                    HistoricalAnchor(lon: -0.58, lat: 44.84, provinceName: "波尔多", weight: 1.14),
                    HistoricalAnchor(lon: 5.37, lat: 43.3, provinceName: "土伦", weight: 1.12),
                    HistoricalAnchor(lon: -4.49, lat: 48.39, provinceName: "布雷斯特", weight: 1.1),
                    HistoricalAnchor(lon: 7.75, lat: 48.57, provinceName: "斯特拉斯堡", weight: 1.06),
                ],
                rulerName: "路易十五", rulerTitle: "法兰西国王",
                rulerMilitary: 68, rulerAdmin: 72, rulerDiplo: 78, rulerCharisma: 76,
                rulerTraits: ["Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "austria", name: "哈布斯堡奥地利", shortName: "奥", color: "#E2C264",
                culture: "german", religion: "catholic", polity: "Empire", style: "absolute",
                capitalLon: 16.37, capitalLat: 48.21, capitalName: "维也纳",
                anchors: [
                    HistoricalAnchor(lon: 14.43, lat: 50.08, provinceName: "布拉格", weight: 1.12),
                    HistoricalAnchor(lon: 19.04, lat: 47.5, provinceName: "布达佩斯", weight: 1.18),
                    HistoricalAnchor(lon: 4.35, lat: 50.85, provinceName: "布鲁塞尔", weight: 1.02),
                    HistoricalAnchor(lon: 9.19, lat: 45.46, provinceName: "米兰", weight: 1.06),
                    HistoricalAnchor(lon: 15.44, lat: 47.07, provinceName: "格拉茨", weight: 1.08),
                ],
                rulerName: "玛丽亚·特蕾莎", rulerTitle: "奥地利女大公",
                rulerMilitary: 80, rulerAdmin: 94, rulerDiplo: 92, rulerCharisma: 94,
                rulerTraits: ["Administrator", "Beloved", "Stubborn", "Visionary"]
            ),
            HistoricalNationSpec(
                id: "russia", name: "俄罗斯帝国", shortName: "俄", color: "#38764D",
                culture: "slavic", religion: "orthodox", polity: "Empire", style: "absolute",
                capitalLon: 30.33, capitalLat: 59.93, capitalName: "圣彼得堡",
                anchors: [
                    HistoricalAnchor(lon: 37.62, lat: 55.75, provinceName: "莫斯科", weight: 1.25),
                    HistoricalAnchor(lon: 30.52, lat: 50.45, provinceName: "基辅", weight: 1.18),
                    HistoricalAnchor(lon: 24.11, lat: 56.95, provinceName: "里加", weight: 1.15),
                    HistoricalAnchor(lon: 44, lat: 56.33, provinceName: "下诺夫哥罗德", weight: 1.22),
                    HistoricalAnchor(lon: 39.7, lat: 47.23, provinceName: "顿河罗斯托夫", weight: 1.18),
                ],
                rulerName: "伊丽莎白·彼得罗芙娜", rulerTitle: "全俄女皇",
                rulerMilitary: 78, rulerAdmin: 84, rulerDiplo: 84, rulerCharisma: 88,
                rulerTraits: ["Stubborn", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "spain_1756", name: "西班牙帝国", shortName: "西", color: "#D9A520",
                culture: "spanish", religion: "catholic", polity: "Empire", style: "absolute",
                capitalLon: -3.7, capitalLat: 40.42, capitalName: "马德里",
                anchors: [
                    HistoricalAnchor(lon: -5.98, lat: 37.39, provinceName: "塞维利亚", weight: 1.15),
                    HistoricalAnchor(lon: 2.17, lat: 41.39, provinceName: "巴塞罗那", weight: 1.12),
                    HistoricalAnchor(lon: -0.38, lat: 39.47, provinceName: "瓦伦西亚", weight: 1.1),
                ],
                rulerName: "斐迪南六世", rulerTitle: "西班牙国王",
                rulerMilitary: 68, rulerAdmin: 82, rulerDiplo: 84, rulerCharisma: 80,
                rulerTraits: ["Patient", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "sweden", name: "瑞典王国", shortName: "瑞", color: "#2F7EC0",
                culture: "norse", religion: "protestant", polity: "Kingdom", style: "parliamentary",
                capitalLon: 18.07, capitalLat: 59.33, capitalName: "斯德哥尔摩",
                anchors: [
                    HistoricalAnchor(lon: 11.97, lat: 57.71, provinceName: "哥德堡", weight: 1.14),
                    HistoricalAnchor(lon: 24.94, lat: 60.17, provinceName: "芬兰", weight: 1.2),
                    HistoricalAnchor(lon: 13.09, lat: 54.31, provinceName: "施特拉尔松", weight: 0.96),
                ],
                rulerName: "阿道夫·腓特烈", rulerTitle: "瑞典国王",
                rulerMilitary: 72, rulerAdmin: 74, rulerDiplo: 78, rulerCharisma: 76,
                rulerTraits: ["Patient"]
            ),
            HistoricalNationSpec(
                id: "poland_saxony", name: "波兰-萨克森", shortName: "波萨", color: "#D67085",
                culture: "polish", religion: "catholic", polity: "Federation", style: "parliamentary",
                capitalLon: 21.01, capitalLat: 52.23, capitalName: "华沙",
                anchors: [
                    HistoricalAnchor(lon: 13.74, lat: 51.05, provinceName: "德累斯顿", weight: 1.04),
                    HistoricalAnchor(lon: 19.94, lat: 50.06, provinceName: "克拉科夫", weight: 1.14),
                    HistoricalAnchor(lon: 25.28, lat: 54.69, provinceName: "维尔纽斯", weight: 1.18),
                    HistoricalAnchor(lon: 24.03, lat: 49.84, provinceName: "利沃夫", weight: 1.14),
                ],
                rulerName: "奥古斯特三世", rulerTitle: "波兰国王·萨克森选侯",
                rulerMilitary: 66, rulerAdmin: 72, rulerDiplo: 76, rulerCharisma: 74,
                rulerTraits: ["Patient"]
            ),
            HistoricalNationSpec(
                id: "ottoman_1756", name: "奥斯曼帝国", shortName: "奥斯曼", color: "#458B42",
                culture: "turkic", religion: "islam", polity: "Empire", style: "sultanate",
                capitalLon: 28.98, capitalLat: 41.01, capitalName: "君士坦丁堡",
                anchors: [
                    HistoricalAnchor(lon: 20.45, lat: 44.79, provinceName: "贝尔格莱德", weight: 1.12),
                    HistoricalAnchor(lon: 26.1, lat: 44.43, provinceName: "布加勒斯特", weight: 1.12),
                    HistoricalAnchor(lon: 23.73, lat: 37.98, provinceName: "雅典", weight: 1.12),
                    HistoricalAnchor(lon: 32.86, lat: 39.93, provinceName: "安卡拉", weight: 1.2),
                    HistoricalAnchor(lon: 34.1, lat: 44.95, provinceName: "克里米亚", weight: 1.12),
                ],
                rulerName: "奥斯曼三世", rulerTitle: "苏丹",
                rulerMilitary: 66, rulerAdmin: 72, rulerDiplo: 74, rulerCharisma: 72,
                rulerTraits: ["Patient"]
            ),
            HistoricalNationSpec(
                id: "netherlands_1756", name: "荷兰共和国", shortName: "荷", color: "#E8832E",
                culture: "dutch", religion: "protestant", polity: "Republic", style: "parliamentary",
                capitalLon: 4.9, capitalLat: 52.37, capitalName: "阿姆斯特丹",
                anchors: [
                    HistoricalAnchor(lon: 4.48, lat: 51.92, provinceName: "海牙", weight: 0.96),
                    HistoricalAnchor(lon: 6.57, lat: 53.22, provinceName: "格罗宁根", weight: 0.98),
                ],
                rulerName: "威廉五世", rulerTitle: "联省执政",
                rulerMilitary: 70, rulerAdmin: 76, rulerDiplo: 80, rulerCharisma: 76,
                rulerTraits: ["Patient"]
            ),
            HistoricalNationSpec(
                id: "denmark_1756", name: "丹麦-挪威", shortName: "丹", color: "#BC4749",
                culture: "norse", religion: "protestant", polity: "Kingdom", style: "absolute",
                capitalLon: 12.57, capitalLat: 55.68, capitalName: "哥本哈根",
                anchors: [
                    HistoricalAnchor(lon: 10.75, lat: 59.91, provinceName: "克里斯蒂安尼亚", weight: 1.2),
                    HistoricalAnchor(lon: 5.32, lat: 60.39, provinceName: "卑尔根", weight: 1.18),
                ],
                rulerName: "腓特烈五世", rulerTitle: "丹麦-挪威国王",
                rulerMilitary: 70, rulerAdmin: 82, rulerDiplo: 86, rulerCharisma: 84,
                rulerTraits: ["Diplomatic", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "portugal_1756", name: "葡萄牙王国", shortName: "葡", color: "#2A7F62",
                culture: "portuguese", religion: "catholic", polity: "Kingdom", style: "absolute",
                capitalLon: -9.14, capitalLat: 38.72, capitalName: "里斯本",
                anchors: [
                    HistoricalAnchor(lon: -8.61, lat: 41.15, provinceName: "波尔图", weight: 1.06),
                    HistoricalAnchor(lon: -7.93, lat: 37.02, provinceName: "法鲁", weight: 1.02),
                ],
                rulerName: "若泽一世", rulerTitle: "葡萄牙国王",
                rulerMilitary: 70, rulerAdmin: 80, rulerDiplo: 80, rulerCharisma: 78,
                rulerTraits: ["Patient"]
            ),
            HistoricalNationSpec(
                id: "sardinia_1756", name: "撒丁-皮埃蒙特", shortName: "撒", color: "#5D8AA8",
                culture: "italian", religion: "catholic", polity: "Kingdom", style: "absolute",
                capitalLon: 7.69, capitalLat: 45.07, capitalName: "都灵",
                anchors: [
                    HistoricalAnchor(lon: 8.93, lat: 44.41, provinceName: "热那亚", weight: 1.02),
                    HistoricalAnchor(lon: 9.12, lat: 39.22, provinceName: "卡利亚里", weight: 1.08),
                ],
                rulerName: "卡洛·埃马努埃莱三世", rulerTitle: "撒丁国王",
                rulerMilitary: 86, rulerAdmin: 88, rulerDiplo: 84, rulerCharisma: 84,
                rulerTraits: ["Administrator", "BattleHardened"]
            ),
            HistoricalNationSpec(
                id: "naples_1756", name: "两西西里王国", shortName: "那", color: "#8E6C88",
                culture: "italian", religion: "catholic", polity: "Kingdom", style: "absolute",
                capitalLon: 14.27, capitalLat: 40.85, capitalName: "那不勒斯",
                anchors: [
                    HistoricalAnchor(lon: 13.36, lat: 38.12, provinceName: "巴勒莫", weight: 1.12),
                    HistoricalAnchor(lon: 12.5, lat: 41.9, provinceName: "罗马教廷", weight: 1.06),
                ],
                rulerName: "卡洛七世", rulerTitle: "两西西里国王",
                rulerMilitary: 78, rulerAdmin: 88, rulerDiplo: 86, rulerCharisma: 86,
                rulerTraits: ["Administrator", "Visionary", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "bavaria_1756", name: "巴伐利亚与德意志诸侯", shortName: "巴", color: "#6195C9",
                culture: "german", religion: "catholic", polity: "Kingdom", style: "feudal",
                capitalLon: 11.58, capitalLat: 48.14, capitalName: "慕尼黑",
                anchors: [
                    HistoricalAnchor(lon: 9.18, lat: 48.78, provinceName: "斯图加特", weight: 1.04),
                    HistoricalAnchor(lon: 8.68, lat: 50.11, provinceName: "法兰克福", weight: 1.05),
                ],
                rulerName: "马克西米利安三世", rulerTitle: "巴伐利亚选侯",
                rulerMilitary: 72, rulerAdmin: 84, rulerDiplo: 82, rulerCharisma: 82,
                rulerTraits: ["Just", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "switzerland_1756", name: "瑞士联邦", shortName: "瑞邦", color: "#D9534F",
                culture: "german", religion: "protestant", polity: "Federation", style: "confederation",
                capitalLon: 7.45, capitalLat: 46.95, capitalName: "伯尔尼",
                anchors: [
                    HistoricalAnchor(lon: 8.54, lat: 47.37, provinceName: "苏黎世", weight: 0.96),
                ],
                rulerName: "阿尔布雷希特·冯·哈勒", rulerTitle: "伯尔尼学者执政",
                rulerMilitary: 68, rulerAdmin: 90, rulerDiplo: 90, rulerCharisma: 88,
                rulerTraits: ["Genius", "Just", "Patient"]
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "prussia", defenderId: "austria", casusBelli: "西里西亚存亡决战"),
            HistoricalWarSpec(attackerId: "britain", defenderId: "france", casusBelli: "七年战争海权与殖民霸权"),
            HistoricalWarSpec(attackerId: "russia", defenderId: "prussia", casusBelli: "反普同盟东线夹击"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "英普同盟", memberIds: ["prussia", "britain"]),
            HistoricalAllianceSpec(name: "法奥俄反普同盟", memberIds: ["austria", "france", "russia", "sweden"]),
        ],
        tags: ["火器", "欧洲", "普鲁士", "线列决战"],
        eraOverride: "gunpowder"
    )

    private static let sc_victorian_1836 = HistoricalScenario(
        id: "victorian_1836",
        title: "维多利亚时代 · 工业争霸",
        subtitle: "公元1836年 · 蒸汽革命、全球殖民与东方大变局 · 22势力",
        region: .world,
        year: 1836,
        startMonth: 1,
        startDay: 1,
        eraName: "蒸汽大时代",
        description: "1836年，工业革命浪潮席卷全球！日不落大英帝国以蒸汽铁甲舰称霸七海，欧陆法俄奥普维也纳体系暗流涌动，大清尚在天朝迷梦，美利坚向西狂飙，德川幕府黑船将至，埃及阿里、巴西帝国与锡克雄狮各显峥嵘！",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 380,
        nations: [
            HistoricalNationSpec(
                id: "britain", name: "大英帝国", shortName: "英", color: "#C83E4D",
                culture: "english", religion: "protestant", polity: "Empire", style: "constitutional",
                capitalLon: -0.13, capitalLat: 51.51, capitalName: "伦敦",
                anchors: [
                    HistoricalAnchor(lon: -75.7, lat: 45.42, provinceName: "渥太华", weight: 1.28),
                    HistoricalAnchor(lon: 77.21, lat: 28.61, provinceName: "加尔各答", weight: 1.38),
                    HistoricalAnchor(lon: 72.88, lat: 19.08, provinceName: "孟买", weight: 1.3),
                    HistoricalAnchor(lon: 151.21, lat: -33.87, provinceName: "悉尼", weight: 1.35),
                    HistoricalAnchor(lon: 18.42, lat: -33.92, provinceName: "开普敦", weight: 1.3),
                    HistoricalAnchor(lon: 103.82, lat: 1.35, provinceName: "新加坡", weight: 1.15),
                ],
                rulerName: "威廉四世", rulerTitle: "大英帝国国王",
                rulerMilitary: 74, rulerAdmin: 78, rulerDiplo: 80, rulerCharisma: 80,
                rulerTraits: ["ShipMaster", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "france", name: "法兰西王国", shortName: "法", color: "#2B5B9E",
                culture: "french", religion: "catholic", polity: "Kingdom", style: "constitutional",
                capitalLon: 2.35, capitalLat: 48.86, capitalName: "巴黎",
                anchors: [
                    HistoricalAnchor(lon: 4.83, lat: 45.76, provinceName: "里昂", weight: 1.15),
                    HistoricalAnchor(lon: 3.06, lat: 36.75, provinceName: "阿尔及尔", weight: 1.28),
                    HistoricalAnchor(lon: 5.37, lat: 43.3, provinceName: "马赛", weight: 1.12),
                ],
                rulerName: "路易-菲利普一世", rulerTitle: "公民国王",
                rulerMilitary: 76, rulerAdmin: 86, rulerDiplo: 84, rulerCharisma: 80,
                rulerTraits: ["Financier", "Patient"]
            ),
            HistoricalNationSpec(
                id: "russia", name: "俄罗斯帝国", shortName: "俄", color: "#38764D",
                culture: "slavic", religion: "orthodox", polity: "Empire", style: "absolute",
                capitalLon: 30.33, capitalLat: 59.93, capitalName: "圣彼得堡",
                anchors: [
                    HistoricalAnchor(lon: 37.62, lat: 55.75, provinceName: "莫斯科", weight: 1.32),
                    HistoricalAnchor(lon: 21.01, lat: 52.23, provinceName: "华沙", weight: 1.18),
                    HistoricalAnchor(lon: 30.52, lat: 50.45, provinceName: "基辅", weight: 1.24),
                    HistoricalAnchor(lon: 60.61, lat: 56.84, provinceName: "叶卡捷琳堡", weight: 1.35),
                    HistoricalAnchor(lon: 82.92, lat: 55.01, provinceName: "西伯利亚", weight: 1.4),
                    HistoricalAnchor(lon: 104.3, lat: 52.28, provinceName: "伊尔库茨克", weight: 1.4),
                    HistoricalAnchor(lon: 44.79, lat: 41.72, provinceName: "第比利斯", weight: 1.22),
                    HistoricalAnchor(lon: -135.33, lat: 57.05, provinceName: "俄属阿拉斯加", weight: 1.3),
                ],
                rulerName: "尼古拉一世", rulerTitle: "欧洲宪兵沙皇",
                rulerMilitary: 84, rulerAdmin: 82, rulerDiplo: 76, rulerCharisma: 82,
                rulerTraits: ["IronFist", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "austria", name: "奥地利帝国", shortName: "奥", color: "#E2C264",
                culture: "german", religion: "catholic", polity: "Empire", style: "absolute",
                capitalLon: 16.37, capitalLat: 48.21, capitalName: "维也纳",
                anchors: [
                    HistoricalAnchor(lon: 14.43, lat: 50.08, provinceName: "布拉格", weight: 1.12),
                    HistoricalAnchor(lon: 19.04, lat: 47.5, provinceName: "布达佩斯", weight: 1.18),
                    HistoricalAnchor(lon: 9.19, lat: 45.46, provinceName: "米兰", weight: 1.1),
                    HistoricalAnchor(lon: 24.03, lat: 49.84, provinceName: "利沃夫", weight: 1.14),
                ],
                rulerName: "斐迪南一世", rulerTitle: "奥地利皇帝",
                rulerMilitary: 58, rulerAdmin: 66, rulerDiplo: 74, rulerCharisma: 76,
                rulerTraits: ["Patient"]
            ),
            HistoricalNationSpec(
                id: "prussia", name: "普鲁士王国", shortName: "普", color: "#2E3B4E",
                culture: "german", religion: "protestant", polity: "Kingdom", style: "absolute",
                capitalLon: 13.4, capitalLat: 52.52, capitalName: "柏林",
                anchors: [
                    HistoricalAnchor(lon: 6.96, lat: 50.94, provinceName: "科隆", weight: 1.1),
                    HistoricalAnchor(lon: 17.03, lat: 51.11, provinceName: "布雷斯劳", weight: 1.1),
                    HistoricalAnchor(lon: 20.51, lat: 54.71, provinceName: "柯尼斯堡", weight: 1.1),
                    HistoricalAnchor(lon: 11.58, lat: 48.14, provinceName: "德意志邦联南", weight: 1.12),
                ],
                rulerName: "腓特烈·威廉三世", rulerTitle: "普鲁士国王",
                rulerMilitary: 74, rulerAdmin: 84, rulerDiplo: 80, rulerCharisma: 80,
                rulerTraits: ["Patient", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "ottoman", name: "奥斯曼帝国", shortName: "奥斯曼", color: "#458B42",
                culture: "turkic", religion: "islam", polity: "Empire", style: "sultanate",
                capitalLon: 28.98, capitalLat: 41.01, capitalName: "君士坦丁堡",
                anchors: [
                    HistoricalAnchor(lon: 32.86, lat: 39.93, provinceName: "安卡拉", weight: 1.24),
                    HistoricalAnchor(lon: 44.37, lat: 33.31, provinceName: "巴格达", weight: 1.25),
                    HistoricalAnchor(lon: 20.45, lat: 44.79, provinceName: "巴尔干", weight: 1.15),
                    HistoricalAnchor(lon: 13.19, lat: 32.89, provinceName: "的黎波里", weight: 1.25),
                ],
                rulerName: "马哈茂德二世", rulerTitle: "改革苏丹",
                rulerMilitary: 80, rulerAdmin: 86, rulerDiplo: 80, rulerCharisma: 82,
                rulerTraits: ["IronFist", "Visionary"]
            ),
            HistoricalNationSpec(
                id: "qing", name: "大清帝国", shortName: "清", color: "#E2B33C",
                culture: "chinese", religion: "confucian", polity: "Empire", style: "dynasty",
                capitalLon: 116.4, capitalLat: 39.9, capitalName: "北京",
                anchors: [
                    HistoricalAnchor(lon: 118.8, lat: 32.06, provinceName: "江宁", weight: 1.25),
                    HistoricalAnchor(lon: 113.26, lat: 23.13, provinceName: "广州", weight: 1.25),
                    HistoricalAnchor(lon: 114.3, lat: 30.59, provinceName: "武昌", weight: 1.25),
                    HistoricalAnchor(lon: 104.07, lat: 30.67, provinceName: "成都", weight: 1.25),
                    HistoricalAnchor(lon: 123.43, lat: 41.8, provinceName: "盛京", weight: 1.28),
                    HistoricalAnchor(lon: 106.92, lat: 47.92, provinceName: "库伦", weight: 1.35),
                    HistoricalAnchor(lon: 87.62, lat: 43.82, provinceName: "迪化", weight: 1.35),
                    HistoricalAnchor(lon: 91.13, lat: 29.65, provinceName: "拉萨", weight: 1.35),
                    HistoricalAnchor(lon: 127, lat: 37.57, provinceName: "朝鲜藩属", weight: 1.15),
                ],
                rulerName: "旻宁", rulerTitle: "道光皇帝",
                rulerMilitary: 66, rulerAdmin: 76, rulerDiplo: 70, rulerCharisma: 76,
                rulerTraits: ["Patient", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "usa", name: "美利坚合众国", shortName: "美", color: "#3B75A9",
                culture: "english", religion: "protestant", polity: "Republic", style: "presidential",
                capitalLon: -77.04, capitalLat: 38.91, capitalName: "华盛顿",
                anchors: [
                    HistoricalAnchor(lon: -74.01, lat: 40.71, provinceName: "纽约", weight: 1.25),
                    HistoricalAnchor(lon: -87.63, lat: 41.88, provinceName: "芝加哥", weight: 1.28),
                    HistoricalAnchor(lon: -90.07, lat: 29.95, provinceName: "新奥尔良", weight: 1.25),
                    HistoricalAnchor(lon: -94.58, lat: 39.1, provinceName: "密苏里", weight: 1.28),
                    HistoricalAnchor(lon: -122.68, lat: 45.52, provinceName: "俄勒冈", weight: 1.22),
                ],
                rulerName: "安德鲁·杰克逊", rulerTitle: "美国总统",
                rulerMilitary: 88, rulerAdmin: 82, rulerDiplo: 76, rulerCharisma: 88,
                rulerTraits: ["IronFist", "Brave", "BattleHardened"]
            ),
            HistoricalNationSpec(
                id: "japan", name: "德川幕府", shortName: "日", color: "#D47B6A",
                culture: "japanese", religion: "shinto", polity: "Empire", style: "feudal",
                capitalLon: 139.69, capitalLat: 35.69, capitalName: "江户",
                anchors: [
                    HistoricalAnchor(lon: 135.5, lat: 34.69, provinceName: "大阪", weight: 1.18),
                    HistoricalAnchor(lon: 130.4, lat: 33.59, provinceName: "长崎", weight: 1.18),
                    HistoricalAnchor(lon: 141.35, lat: 43.06, provinceName: "虾夷", weight: 1.2),
                ],
                rulerName: "德川家齐", rulerTitle: "第十一代将军",
                rulerMilitary: 66, rulerAdmin: 76, rulerDiplo: 72, rulerCharisma: 76,
                rulerTraits: ["Patient"]
            ),
            HistoricalNationSpec(
                id: "spain_1836", name: "西班牙王国", shortName: "西", color: "#D4A024",
                culture: "spanish", religion: "catholic", polity: "Kingdom", style: "constitutional",
                capitalLon: -3.7, capitalLat: 40.42, capitalName: "马德里",
                anchors: [
                    HistoricalAnchor(lon: -82.37, lat: 23.11, provinceName: "哈瓦那", weight: 1.2),
                    HistoricalAnchor(lon: 120.98, lat: 14.6, provinceName: "马尼拉", weight: 1.22),
                    HistoricalAnchor(lon: 2.17, lat: 41.39, provinceName: "巴塞罗那", weight: 1.08),
                ],
                rulerName: "伊莎贝拉二世", rulerTitle: "西班牙女王",
                rulerMilitary: 62, rulerAdmin: 72, rulerDiplo: 76, rulerCharisma: 76,
                rulerTraits: ["Patient"]
            ),
            HistoricalNationSpec(
                id: "portugal", name: "葡萄牙王国", shortName: "葡", color: "#2A7F62",
                culture: "portuguese", religion: "catholic", polity: "Kingdom", style: "constitutional",
                capitalLon: -9.14, capitalLat: 38.72, capitalName: "里斯本",
                anchors: [
                    HistoricalAnchor(lon: 13.23, lat: -8.84, provinceName: "罗安达", weight: 1.25),
                    HistoricalAnchor(lon: 32.57, lat: -25.97, provinceName: "莫桑比克", weight: 1.25),
                ],
                rulerName: "玛丽亚二世", rulerTitle: "葡萄牙女王",
                rulerMilitary: 68, rulerAdmin: 80, rulerDiplo: 82, rulerCharisma: 82,
                rulerTraits: ["Just", "Patient"]
            ),
            HistoricalNationSpec(
                id: "netherlands_1836", name: "荷兰王国", shortName: "荷", color: "#E8832E",
                culture: "dutch", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: 4.9, capitalLat: 52.37, capitalName: "阿姆斯特丹",
                anchors: [
                    HistoricalAnchor(lon: 106.85, lat: -6.21, provinceName: "巴达维亚", weight: 1.35),
                    HistoricalAnchor(lon: 112.75, lat: -7.25, provinceName: "泗水", weight: 1.28),
                    HistoricalAnchor(lon: 100.35, lat: -0.95, provinceName: "苏门答腊", weight: 1.28),
                ],
                rulerName: "威廉一世", rulerTitle: "荷兰国王",
                rulerMilitary: 78, rulerAdmin: 88, rulerDiplo: 80, rulerCharisma: 80,
                rulerTraits: ["Financier", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "sweden_1836", name: "瑞典-挪威联合王国", shortName: "瑞", color: "#2F7EC0",
                culture: "norse", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: 18.07, capitalLat: 59.33, capitalName: "斯德哥尔摩",
                anchors: [
                    HistoricalAnchor(lon: 10.75, lat: 59.91, provinceName: "奥斯陆", weight: 1.22),
                    HistoricalAnchor(lon: 12.57, lat: 55.68, provinceName: "哥本哈根", weight: 1.15),
                ],
                rulerName: "卡尔十四世·贝尔纳多特", rulerTitle: "拿破仑元帅国王",
                rulerMilitary: 90, rulerAdmin: 86, rulerDiplo: 88, rulerCharisma: 86,
                rulerTraits: ["Strategist", "Diplomatic", "Veteran"]
            ),
            HistoricalNationSpec(
                id: "italy_1836", name: "撒丁与意大利邦联", shortName: "意", color: "#5D9B6B",
                culture: "italian", religion: "catholic", polity: "Kingdom", style: "constitutional",
                capitalLon: 7.69, capitalLat: 45.07, capitalName: "都灵",
                anchors: [
                    HistoricalAnchor(lon: 12.5, lat: 41.9, provinceName: "罗马", weight: 1.14),
                    HistoricalAnchor(lon: 14.27, lat: 40.85, provinceName: "那不勒斯", weight: 1.16),
                ],
                rulerName: "卡洛·阿尔贝托", rulerTitle: "撒丁国王",
                rulerMilitary: 78, rulerAdmin: 80, rulerDiplo: 78, rulerCharisma: 80,
                rulerTraits: ["Ambitious", "Brave"]
            ),
            HistoricalNationSpec(
                id: "mexico_1836", name: "墨西哥共和国", shortName: "墨", color: "#3E8E41",
                culture: "spanish", religion: "catholic", polity: "Republic", style: "presidential",
                capitalLon: -99.13, capitalLat: 19.43, capitalName: "墨西哥城",
                anchors: [
                    HistoricalAnchor(lon: -103.35, lat: 20.66, provinceName: "瓜达拉哈拉", weight: 1.25),
                    HistoricalAnchor(lon: -100.31, lat: 25.69, provinceName: "蒙特雷", weight: 1.25),
                    HistoricalAnchor(lon: -118.24, lat: 34.05, provinceName: "上加利福尼亚", weight: 1.32),
                    HistoricalAnchor(lon: -97.74, lat: 30.27, provinceName: "得克萨斯", weight: 1.22),
                ],
                rulerName: "安东尼奥·圣安纳", rulerTitle: "墨西哥总统",
                rulerMilitary: 82, rulerAdmin: 70, rulerDiplo: 72, rulerCharisma: 84,
                rulerTraits: ["Ambitious", "Brave"]
            ),
            HistoricalNationSpec(
                id: "brazil_1836", name: "巴西帝国", shortName: "巴", color: "#2D8A4E",
                culture: "portuguese", religion: "catholic", polity: "Empire", style: "constitutional",
                capitalLon: -43.17, capitalLat: -22.91, capitalName: "里约热内卢",
                anchors: [
                    HistoricalAnchor(lon: -46.63, lat: -23.55, provinceName: "圣保罗", weight: 1.3),
                    HistoricalAnchor(lon: -38.5, lat: -12.97, provinceName: "萨尔瓦多", weight: 1.35),
                    HistoricalAnchor(lon: -60.02, lat: -3.12, provinceName: "马瑙斯", weight: 1.4),
                    HistoricalAnchor(lon: -51.23, lat: -30.03, provinceName: "阿雷格里港", weight: 1.3),
                ],
                rulerName: "佩德罗二世", rulerTitle: "巴西贤君",
                rulerMilitary: 78, rulerAdmin: 94, rulerDiplo: 92, rulerCharisma: 94,
                rulerTraits: ["Genius", "Just", "Visionary", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "argentina_1836", name: "阿根廷与南美诸国", shortName: "阿", color: "#6CA6CD",
                culture: "spanish", religion: "catholic", polity: "Federation", style: "presidential",
                capitalLon: -58.38, capitalLat: -34.6, capitalName: "布宜诺斯艾利斯",
                anchors: [
                    HistoricalAnchor(lon: -70.67, lat: -33.45, provinceName: "圣地亚哥", weight: 1.3),
                    HistoricalAnchor(lon: -77.04, lat: -12.05, provinceName: "利马", weight: 1.35),
                    HistoricalAnchor(lon: -74.07, lat: 4.71, provinceName: "波哥大", weight: 1.35),
                ],
                rulerName: "胡安·曼努埃尔·罗萨斯", rulerTitle: "布宜诺斯艾利斯总督",
                rulerMilitary: 84, rulerAdmin: 82, rulerDiplo: 78, rulerCharisma: 84,
                rulerTraits: ["IronFist", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "egypt", name: "埃及阿里王朝", shortName: "埃", color: "#C29B61",
                culture: "egyptian", religion: "islam", polity: "Kingdom", style: "sultanate",
                capitalLon: 31.24, capitalLat: 30.04, capitalName: "开罗",
                anchors: [
                    HistoricalAnchor(lon: 36.29, lat: 33.51, provinceName: "大马士革", weight: 1.2),
                    HistoricalAnchor(lon: 32.56, lat: 15.5, provinceName: "喀土穆", weight: 1.3),
                    HistoricalAnchor(lon: 39.19, lat: 21.49, provinceName: "麦加汉志", weight: 1.25),
                ],
                rulerName: "穆罕默德·阿里帕夏", rulerTitle: "近代埃及之父",
                rulerMilitary: 92, rulerAdmin: 94, rulerDiplo: 86, rulerCharisma: 90,
                rulerTraits: ["Genius", "Administrator", "IronFist"]
            ),
            HistoricalNationSpec(
                id: "persia_1836", name: "波斯恺加帝国", shortName: "波斯", color: "#6A4C93",
                culture: "persian", religion: "shia", polity: "Empire", style: "sultanate",
                capitalLon: 51.39, capitalLat: 35.69, capitalName: "德黑兰",
                anchors: [
                    HistoricalAnchor(lon: 46.29, lat: 38.08, provinceName: "大不里士", weight: 1.2),
                    HistoricalAnchor(lon: 51.67, lat: 32.65, provinceName: "伊斯法罕", weight: 1.25),
                    HistoricalAnchor(lon: 59.61, lat: 36.26, provinceName: "马什哈德", weight: 1.22),
                ],
                rulerName: "穆罕默德沙·恺加", rulerTitle: "波斯沙阿",
                rulerMilitary: 76, rulerAdmin: 74, rulerDiplo: 72, rulerCharisma: 76,
                rulerTraits: ["Ambitious", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "sikh_1836", name: "锡克帝国与阿富汗", shortName: "锡", color: "#E07A5F",
                culture: "indian", religion: "hinduism", polity: "Empire", style: "empire",
                capitalLon: 74.35, capitalLat: 31.52, capitalName: "拉合尔",
                anchors: [
                    HistoricalAnchor(lon: 69.17, lat: 34.55, provinceName: "喀布尔", weight: 1.25),
                    HistoricalAnchor(lon: 74.8, lat: 34.08, provinceName: "克什米尔", weight: 1.2),
                ],
                rulerName: "兰吉特·辛格", rulerTitle: "旁遮普雄狮",
                rulerMilitary: 94, rulerAdmin: 90, rulerDiplo: 86, rulerCharisma: 92,
                rulerTraits: ["Genius", "BattleHardened", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "siam_1836", name: "暹罗与东南亚诸国", shortName: "暹", color: "#70A9A1",
                culture: "vietnamese", religion: "buddhism", polity: "Kingdom", style: "dynasty",
                capitalLon: 100.5, capitalLat: 13.76, capitalName: "曼谷",
                anchors: [
                    HistoricalAnchor(lon: 105.85, lat: 21.03, provinceName: "河内大南", weight: 1.25),
                    HistoricalAnchor(lon: 96.15, lat: 16.84, provinceName: "仰光缅甸", weight: 1.22),
                    HistoricalAnchor(lon: 104.92, lat: 11.56, provinceName: "金边", weight: 1.18),
                ],
                rulerName: "拉玛三世", rulerTitle: "暹罗国王",
                rulerMilitary: 82, rulerAdmin: 88, rulerDiplo: 84, rulerCharisma: 84,
                rulerTraits: ["Financier", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "africa_ethiopia", name: "埃塞俄比亚与非洲诸国", shortName: "阿比", color: "#8C5E3C",
                culture: "egyptian", religion: "orthodox", polity: "Empire", style: "feudal",
                capitalLon: 37.47, capitalLat: 12.6, capitalName: "贡德尔",
                anchors: [
                    HistoricalAnchor(lon: 3.38, lat: 6.52, provinceName: "索科托西非", weight: 1.4),
                    HistoricalAnchor(lon: 39.21, lat: -6.16, provinceName: "桑给巴尔", weight: 1.35),
                    HistoricalAnchor(lon: 47.51, lat: -18.88, provinceName: "马达加斯加", weight: 1.3),
                ],
                rulerName: "萨赫勒·塞拉西", rulerTitle: "绍阿贤王",
                rulerMilitary: 84, rulerAdmin: 84, rulerDiplo: 84, rulerCharisma: 86,
                rulerTraits: ["Administrator", "Diplomatic", "Brave"]
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "ottoman", defenderId: "egypt", casusBelli: "叙利亚霸权与东方危机"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "神圣同盟保守阵线", memberIds: ["russia", "austria", "prussia"]),
            HistoricalAllianceSpec(name: "英葡传统海权盟约", memberIds: ["britain", "portugal"]),
        ],
        tags: ["近代", "世界", "工业革命", "大航海"],
        eraOverride: "gunpowder"
    )

    private static let sc_warlords_1920 = HistoricalScenario(
        id: "warlords_1920",
        title: "民国军阀 · 直皖奉争雄",
        subtitle: "1920年7月 · 直皖大战爆发与北洋群雄纵横 · 15势力",
        region: .china,
        year: 1920,
        startMonth: 7,
        startDay: 14,
        eraName: "民国九年",
        description: "1920年盛夏，直皖大战在京畿打响！曹锟、吴佩孚联合关外奉系张作霖合击段祺瑞皖系边防军；南方孙中山护法军政府积蓄革命力量，晋系阎锡山、滇系唐继尧、桂系陆荣廷、川康各部与西北马氏各据一方。民国群雄鹿死谁手？",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 330,
        nations: [
            HistoricalNationSpec(
                id: "anhui", name: "皖系北京政府", shortName: "皖", color: "#5E6472",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "junta",
                capitalLon: 116.4, capitalLat: 39.9, capitalName: "北京",
                anchors: [
                    HistoricalAnchor(lon: 117.2, lat: 39.12, provinceName: "天津", weight: 1.02),
                    HistoricalAnchor(lon: 117, lat: 36.67, provinceName: "济南", weight: 1.05),
                    HistoricalAnchor(lon: 117.28, lat: 31.86, provinceName: "合肥", weight: 1.08),
                    HistoricalAnchor(lon: 120.15, lat: 30.28, provinceName: "杭州", weight: 1.08),
                    HistoricalAnchor(lon: 119.3, lat: 26.07, provinceName: "福州", weight: 1.08),
                    HistoricalAnchor(lon: 108.94, lat: 34.27, provinceName: "西安", weight: 1.04),
                ],
                rulerName: "段祺瑞", rulerTitle: "国务总理·皖系魁首",
                rulerMilitary: 84, rulerAdmin: 82, rulerDiplo: 78, rulerCharisma: 82,
                rulerTraits: ["Stubborn", "IronFist", "Veteran"]
            ),
            HistoricalNationSpec(
                id: "zhili", name: "直系军政集团", shortName: "直", color: "#2B6CB0",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "junta",
                capitalLon: 115.46, capitalLat: 38.87, capitalName: "保定",
                anchors: [
                    HistoricalAnchor(lon: 112.45, lat: 34.62, provinceName: "洛阳", weight: 1.15),
                    HistoricalAnchor(lon: 114.3, lat: 30.59, provinceName: "武汉", weight: 1.15),
                    HistoricalAnchor(lon: 118.8, lat: 32.06, provinceName: "南京", weight: 1.14),
                    HistoricalAnchor(lon: 121.47, lat: 31.23, provinceName: "上海", weight: 1.06),
                    HistoricalAnchor(lon: 115.86, lat: 28.68, provinceName: "南昌", weight: 1.08),
                ],
                rulerName: "曹锟", rulerTitle: "直鲁豫巡阅使",
                rulerMilitary: 76, rulerAdmin: 78, rulerDiplo: 82, rulerCharisma: 78,
                rulerTraits: ["Financier", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "fengtian", name: "奉系东北政权", shortName: "奉", color: "#D4A024",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "junta",
                capitalLon: 123.43, capitalLat: 41.8, capitalName: "奉天",
                anchors: [
                    HistoricalAnchor(lon: 125.32, lat: 43.88, provinceName: "长春", weight: 1.12),
                    HistoricalAnchor(lon: 126.64, lat: 45.75, provinceName: "哈尔滨", weight: 1.24),
                    HistoricalAnchor(lon: 123.95, lat: 47.34, provinceName: "齐齐哈尔", weight: 1.2),
                    HistoricalAnchor(lon: 121.13, lat: 41.11, provinceName: "锦州", weight: 1.06),
                    HistoricalAnchor(lon: 117.93, lat: 40.97, provinceName: "承德", weight: 1.02),
                    HistoricalAnchor(lon: 119.76, lat: 49.21, provinceName: "呼伦贝尔", weight: 1.15),
                ],
                rulerName: "张作霖", rulerTitle: "东三省巡阅使·东北王",
                rulerMilitary: 88, rulerAdmin: 86, rulerDiplo: 86, rulerCharisma: 88,
                rulerTraits: ["Ambitious", "BattleHardened", "Financier"]
            ),
            HistoricalNationSpec(
                id: "kmt_gz", name: "广州护法军政府", shortName: "粤", color: "#2F80ED",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "presidential",
                capitalLon: 113.26, capitalLat: 23.13, capitalName: "广州",
                anchors: [
                    HistoricalAnchor(lon: 116.68, lat: 23.35, provinceName: "汕头", weight: 1.05),
                    HistoricalAnchor(lon: 110.32, lat: 20.03, provinceName: "海南", weight: 1.04),
                    HistoricalAnchor(lon: 112.94, lat: 28.23, provinceName: "湘潭护法区", weight: 1.04),
                ],
                rulerName: "孙中山", rulerTitle: "非常大总统",
                rulerMilitary: 78, rulerAdmin: 88, rulerDiplo: 94, rulerCharisma: 98,
                rulerTraits: ["Visionary", "Beloved", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "shanxi_1920", name: "晋系山西政权", shortName: "晋", color: "#8B6C42",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "junta",
                capitalLon: 112.55, capitalLat: 37.87, capitalName: "太原",
                anchors: [
                    HistoricalAnchor(lon: 113.3, lat: 40.08, provinceName: "大同", weight: 1.02),
                    HistoricalAnchor(lon: 111.67, lat: 40.84, provinceName: "归绥", weight: 1.06),
                    HistoricalAnchor(lon: 111.52, lat: 36.09, provinceName: "临汾", weight: 0.98),
                ],
                rulerName: "阎锡山", rulerTitle: "山西督军·模范省长",
                rulerMilitary: 82, rulerAdmin: 90, rulerDiplo: 86, rulerCharisma: 80,
                rulerTraits: ["Financier", "Administrator", "Patient"]
            ),
            HistoricalNationSpec(
                id: "guangxi_1920", name: "旧桂系政权", shortName: "桂", color: "#2D8A68",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "junta",
                capitalLon: 108.37, capitalLat: 22.82, capitalName: "南宁",
                anchors: [
                    HistoricalAnchor(lon: 110.29, lat: 25.27, provinceName: "桂林", weight: 1.08),
                    HistoricalAnchor(lon: 109.41, lat: 24.33, provinceName: "柳州", weight: 1.04),
                ],
                rulerName: "陆荣廷", rulerTitle: "两广巡阅使",
                rulerMilitary: 84, rulerAdmin: 78, rulerDiplo: 80, rulerCharisma: 82,
                rulerTraits: ["Veteran", "BattleHardened"]
            ),
            HistoricalNationSpec(
                id: "yunnan_1920", name: "滇系云南政权", shortName: "滇", color: "#6A8E4E",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "junta",
                capitalLon: 102.71, capitalLat: 25.04, capitalName: "昆明",
                anchors: [
                    HistoricalAnchor(lon: 100.23, lat: 25.6, provinceName: "大理", weight: 1.18),
                    HistoricalAnchor(lon: 106.71, lat: 26.57, provinceName: "贵阳", weight: 1.15),
                ],
                rulerName: "唐继尧", rulerTitle: "东大陆主人·云南督军",
                rulerMilitary: 84, rulerAdmin: 82, rulerDiplo: 80, rulerCharisma: 84,
                rulerTraits: ["Ambitious", "BattleHardened"]
            ),
            HistoricalNationSpec(
                id: "sichuan_1920", name: "川康防区各部", shortName: "川", color: "#C68B2C",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "junta",
                capitalLon: 104.07, capitalLat: 30.67, capitalName: "成都",
                anchors: [
                    HistoricalAnchor(lon: 106.55, lat: 29.56, provinceName: "重庆", weight: 1.16),
                    HistoricalAnchor(lon: 104.64, lat: 28.75, provinceName: "宜宾", weight: 1.05),
                    HistoricalAnchor(lon: 101.96, lat: 30.05, provinceName: "康定", weight: 1.1),
                ],
                rulerName: "熊克武", rulerTitle: "四川督军",
                rulerMilitary: 84, rulerAdmin: 82, rulerDiplo: 80, rulerCharisma: 84,
                rulerTraits: ["Brave", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "ma_1920", name: "甘宁青马氏", shortName: "马", color: "#A85632",
                culture: "chinese", religion: "islam", polity: "Republic", style: "junta",
                capitalLon: 103.83, capitalLat: 36.06, capitalName: "兰州",
                anchors: [
                    HistoricalAnchor(lon: 101.78, lat: 36.62, provinceName: "西宁", weight: 1.25),
                    HistoricalAnchor(lon: 106.27, lat: 38.47, provinceName: "银川", weight: 1.18),
                    HistoricalAnchor(lon: 98.49, lat: 39.73, provinceName: "酒泉", weight: 1.26),
                ],
                rulerName: "马福祥", rulerTitle: "宁夏护军使",
                rulerMilitary: 84, rulerAdmin: 82, rulerDiplo: 84, rulerCharisma: 84,
                rulerTraits: ["Diplomatic", "BattleHardened"]
            ),
            HistoricalNationSpec(
                id: "xinjiang_1920", name: "新疆政权", shortName: "新", color: "#8E5A9E",
                culture: "chinese", religion: "islam", polity: "Republic", style: "junta",
                capitalLon: 87.62, capitalLat: 43.82, capitalName: "迪化",
                anchors: [
                    HistoricalAnchor(lon: 75.99, lat: 39.47, provinceName: "喀什", weight: 1.35),
                    HistoricalAnchor(lon: 81.33, lat: 43.92, provinceName: "伊犁", weight: 1.28),
                    HistoricalAnchor(lon: 93.51, lat: 42.82, provinceName: "哈密", weight: 1.25),
                ],
                rulerName: "杨增新", rulerTitle: "新疆督军兼省长",
                rulerMilitary: 82, rulerAdmin: 92, rulerDiplo: 90, rulerCharisma: 84,
                rulerTraits: ["Administrator", "Patient", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "tibet_1920", name: "西藏地方政府", shortName: "藏", color: "#55828B",
                culture: "tibetan", religion: "tantric", polity: "Theocracy", style: "lamaism",
                capitalLon: 91.13, capitalLat: 29.65, capitalName: "拉萨",
                anchors: [
                    HistoricalAnchor(lon: 88.88, lat: 29.27, provinceName: "日喀则", weight: 1.32),
                    HistoricalAnchor(lon: 94.36, lat: 29.65, provinceName: "林芝", weight: 1.25),
                    HistoricalAnchor(lon: 97.17, lat: 31.14, provinceName: "昌都", weight: 1.2),
                    HistoricalAnchor(lon: 80.1, lat: 32.5, provinceName: "阿里", weight: 1.35),
                ],
                rulerName: "土登嘉措", rulerTitle: "十三世达赖喇嘛",
                rulerMilitary: 72, rulerAdmin: 86, rulerDiplo: 86, rulerCharisma: 90,
                rulerTraits: ["Diplomatic", "Visionary"]
            ),
            HistoricalNationSpec(
                id: "mongolia_1920", name: "外蒙古自治政权", shortName: "蒙", color: "#6E7F5E",
                culture: "mongol", religion: "buddhism", polity: "Kingdom", style: "lamaism",
                capitalLon: 106.92, capitalLat: 47.92, capitalName: "库伦",
                anchors: [
                    HistoricalAnchor(lon: 91.64, lat: 48.01, provinceName: "科布多", weight: 1.3),
                    HistoricalAnchor(lon: 114.5, lat: 48.07, provinceName: "乔巴山", weight: 1.25),
                ],
                rulerName: "博克多格根", rulerTitle: "哲布尊丹巴呼图克图",
                rulerMilitary: 64, rulerAdmin: 74, rulerDiplo: 78, rulerCharisma: 84,
                rulerTraits: ["Patient"]
            ),
            HistoricalNationSpec(
                id: "japan_1920", name: "大日本帝国", shortName: "日", color: "#D48166",
                culture: "japanese", religion: "shinto", polity: "Empire", style: "dualMonarchy",
                capitalLon: 139.69, capitalLat: 35.69, capitalName: "东京",
                anchors: [
                    HistoricalAnchor(lon: 135.5, lat: 34.69, provinceName: "大阪", weight: 1.25),
                    HistoricalAnchor(lon: 130.4, lat: 33.59, provinceName: "福冈", weight: 1.22),
                    HistoricalAnchor(lon: 141.35, lat: 43.06, provinceName: "札幌", weight: 1.22),
                    HistoricalAnchor(lon: 127, lat: 37.57, provinceName: "京城", weight: 1.2),
                    HistoricalAnchor(lon: 125.75, lat: 39.02, provinceName: "平壤", weight: 1.15),
                    HistoricalAnchor(lon: 121.56, lat: 25.03, provinceName: "台北", weight: 1.22),
                    HistoricalAnchor(lon: 121.62, lat: 38.91, provinceName: "旅顺", weight: 0.9),
                ],
                rulerName: "嘉仁", rulerTitle: "大正天皇",
                rulerMilitary: 64, rulerAdmin: 72, rulerDiplo: 74, rulerCharisma: 76,
                rulerTraits: ["Patient"]
            ),
            HistoricalNationSpec(
                id: "rsfsr_1920", name: "苏俄与远东共和国", shortName: "苏", color: "#A62B2B",
                culture: "slavic", religion: "none", polity: "Republic", style: "communist",
                capitalLon: 113.5, capitalLat: 52.03, capitalName: "赤塔",
                anchors: [
                    HistoricalAnchor(lon: 104.3, lat: 52.28, provinceName: "伊尔库茨克", weight: 1.32),
                    HistoricalAnchor(lon: 135.08, lat: 48.48, provinceName: "伯力", weight: 1.32),
                    HistoricalAnchor(lon: 131.88, lat: 43.12, provinceName: "海参崴", weight: 1.25),
                    HistoricalAnchor(lon: 82.92, lat: 53.5, provinceName: "阿尔泰北", weight: 1.32),
                ],
                rulerName: "弗拉基米尔·列宁", rulerTitle: "人民委员会主席",
                rulerMilitary: 84, rulerAdmin: 94, rulerDiplo: 92, rulerCharisma: 96,
                rulerTraits: ["Genius", "Visionary", "IronFist"]
            ),
            HistoricalNationSpec(
                id: "colonial_south_1920", name: "英属缅印与法属印支", shortName: "南洋", color: "#5885AF",
                culture: "english", religion: "protestant", polity: "Republic", style: "protectorate",
                capitalLon: 105.85, capitalLat: 21.03, capitalName: "河内",
                anchors: [
                    HistoricalAnchor(lon: 96.08, lat: 21.97, provinceName: "曼德勒", weight: 1.28),
                    HistoricalAnchor(lon: 88.36, lat: 22.57, provinceName: "加尔各答", weight: 1.32),
                    HistoricalAnchor(lon: 114.17, lat: 22.32, provinceName: "香港", weight: 0.9),
                ],
                rulerName: "莫里斯·朗", rulerTitle: "印支总督",
                rulerMilitary: 72, rulerAdmin: 84, rulerDiplo: 82, rulerCharisma: 78,
                rulerTraits: ["Administrator"]
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "zhili", defenderId: "anhui", casusBelli: "直皖大战·争夺京畿中枢"),
            HistoricalWarSpec(attackerId: "fengtian", defenderId: "anhui", casusBelli: "奉军入关助直讨皖"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "直奉倒皖同盟", memberIds: ["zhili", "fengtian"]),
            HistoricalAllianceSpec(name: "西南护法旧盟", memberIds: ["kmt_gz", "yunnan_1920"]),
        ],
        tags: ["民国", "中国", "北洋军阀", "群雄混战"],
        eraOverride: "ww1"
    )

    private static let sc_barbarossa_1941 = HistoricalScenario(
        id: "barbarossa_1941",
        title: "巴巴罗萨 · 苏德铁幕",
        subtitle: "1941年6月22日 · 史上最大规模陆战与苏德生死决战 · 18势力",
        region: .europe,
        year: 1941,
        startMonth: 6,
        startDay: 22,
        eraName: "卫国铁血纪",
        description: "1941年6月22日凌晨，纳粹德国携罗马尼亚、匈牙利、芬兰、意大利等仆从国，投入三百万大军与四个装甲集群突袭苏联！从波罗的海到黑海，明斯克、基辅、斯摩棱斯克、列宁格勒与莫斯科城下的钢铁洪流决战即刻引爆！",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 360,
        nations: [
            HistoricalNationSpec(
                id: "germany", name: "德意志第三帝国", shortName: "德", color: "#4A4E54",
                culture: "german", religion: "protestant", polity: "Empire", style: "fascist",
                capitalLon: 13.4, capitalLat: 52.52, capitalName: "柏林",
                anchors: [
                    HistoricalAnchor(lon: 2.35, lat: 48.86, provinceName: "巴黎占领区", weight: 1.15),
                    HistoricalAnchor(lon: 4.35, lat: 50.85, provinceName: "布鲁塞尔", weight: 1.05),
                    HistoricalAnchor(lon: 4.9, lat: 52.37, provinceName: "阿姆斯特丹", weight: 1.05),
                    HistoricalAnchor(lon: 12.57, lat: 55.68, provinceName: "哥本哈根", weight: 1.08),
                    HistoricalAnchor(lon: 10.75, lat: 59.91, provinceName: "奥斯陆", weight: 1.18),
                    HistoricalAnchor(lon: 16.37, lat: 48.21, provinceName: "维也纳", weight: 1.12),
                    HistoricalAnchor(lon: 14.43, lat: 50.08, provinceName: "布拉格", weight: 1.08),
                    HistoricalAnchor(lon: 21.01, lat: 52.23, provinceName: "华沙", weight: 1.14),
                    HistoricalAnchor(lon: 11.58, lat: 48.14, provinceName: "慕尼黑", weight: 1.1),
                    HistoricalAnchor(lon: 20.45, lat: 44.79, provinceName: "贝尔格莱德", weight: 1.06),
                    HistoricalAnchor(lon: 23.73, lat: 37.98, provinceName: "雅典", weight: 1.06),
                ],
                rulerName: "阿道夫·希特勒", rulerTitle: "元首",
                rulerMilitary: 74, rulerAdmin: 72, rulerDiplo: 66, rulerCharisma: 86,
                rulerTraits: ["Hawkish", "Stubborn", "IronFist"]
            ),
            HistoricalNationSpec(
                id: "ussr", name: "苏维埃社会主义共和国联盟", shortName: "苏", color: "#B22222",
                culture: "slavic", religion: "none", polity: "Republic", style: "communist",
                capitalLon: 37.62, capitalLat: 55.75, capitalName: "莫斯科",
                anchors: [
                    HistoricalAnchor(lon: 30.33, lat: 59.93, provinceName: "列宁格勒", weight: 1.24),
                    HistoricalAnchor(lon: 27.57, lat: 53.9, provinceName: "明斯克", weight: 1.15),
                    HistoricalAnchor(lon: 30.52, lat: 50.45, provinceName: "基辅", weight: 1.2),
                    HistoricalAnchor(lon: 36.23, lat: 49.99, provinceName: "哈尔科夫", weight: 1.18),
                    HistoricalAnchor(lon: 44.51, lat: 48.71, provinceName: "斯大林格勒", weight: 1.24),
                    HistoricalAnchor(lon: 39.7, lat: 47.23, provinceName: "罗斯托夫", weight: 1.16),
                    HistoricalAnchor(lon: 33.52, lat: 44.61, provinceName: "塞瓦斯托波尔", weight: 1.1),
                    HistoricalAnchor(lon: 24.11, lat: 56.95, provinceName: "里加", weight: 1.12),
                    HistoricalAnchor(lon: 44, lat: 56.33, provinceName: "高尔基城", weight: 1.25),
                    HistoricalAnchor(lon: 33.08, lat: 67.1, provinceName: "摩尔曼斯克", weight: 1.2),
                    HistoricalAnchor(lon: 44.79, lat: 41.72, provinceName: "第比利斯", weight: 1.22),
                ],
                rulerName: "约瑟夫·斯大林", rulerTitle: "最高统帅",
                rulerMilitary: 84, rulerAdmin: 92, rulerDiplo: 86, rulerCharisma: 88,
                rulerTraits: ["IronFist", "Stubborn", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "uk", name: "联合王国", shortName: "英", color: "#C84B55",
                culture: "english", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: -0.13, capitalLat: 51.51, capitalName: "伦敦",
                anchors: [
                    HistoricalAnchor(lon: -3.19, lat: 55.95, provinceName: "爱丁堡", weight: 1.2),
                    HistoricalAnchor(lon: -2.24, lat: 53.48, provinceName: "曼彻斯特", weight: 1.14),
                    HistoricalAnchor(lon: -5.93, lat: 54.6, provinceName: "贝尔法斯特", weight: 1.08),
                    HistoricalAnchor(lon: -5.35, lat: 36.14, provinceName: "直布罗陀", weight: 0.9),
                ],
                rulerName: "乔治六世", rulerTitle: "国王",
                rulerMilitary: 72, rulerAdmin: 82, rulerDiplo: 84, rulerCharisma: 90,
                rulerTraits: ["Beloved", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "italy", name: "意大利王国", shortName: "意", color: "#5A9A66",
                culture: "italian", religion: "catholic", polity: "Kingdom", style: "fascist",
                capitalLon: 12.5, capitalLat: 41.9, capitalName: "罗马",
                anchors: [
                    HistoricalAnchor(lon: 9.19, lat: 45.46, provinceName: "米兰", weight: 1.12),
                    HistoricalAnchor(lon: 14.27, lat: 40.85, provinceName: "那不勒斯", weight: 1.12),
                    HistoricalAnchor(lon: 13.36, lat: 38.12, provinceName: "巴勒莫", weight: 1.1),
                    HistoricalAnchor(lon: 19.82, lat: 41.33, provinceName: "地拉那", weight: 1.02),
                ],
                rulerName: "贝尼托·墨索里尼", rulerTitle: "领袖",
                rulerMilitary: 68, rulerAdmin: 72, rulerDiplo: 70, rulerCharisma: 78,
                rulerTraits: ["Ambitious", "Hawkish"]
            ),
            HistoricalNationSpec(
                id: "vichy_france", name: "维希法国", shortName: "维希", color: "#5A7DA0",
                culture: "french", religion: "catholic", polity: "Republic", style: "protectorate",
                capitalLon: 3.43, capitalLat: 46.13, capitalName: "维希",
                anchors: [
                    HistoricalAnchor(lon: 4.83, lat: 45.76, provinceName: "里昂", weight: 1.06),
                    HistoricalAnchor(lon: 5.37, lat: 43.3, provinceName: "马赛土伦", weight: 1.08),
                    HistoricalAnchor(lon: 1.44, lat: 43.6, provinceName: "图卢兹", weight: 1.06),
                ],
                rulerName: "菲利普·贝当", rulerTitle: "法国元首",
                rulerMilitary: 82, rulerAdmin: 74, rulerDiplo: 70, rulerCharisma: 78,
                rulerTraits: ["Veteran", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "romania", name: "罗马尼亚王国", shortName: "罗", color: "#D4A843",
                culture: "italian", religion: "orthodox", polity: "Kingdom", style: "junta",
                capitalLon: 26.1, capitalLat: 44.43, capitalName: "布加勒斯特",
                anchors: [
                    HistoricalAnchor(lon: 27.6, lat: 47.16, provinceName: "雅西", weight: 1.08),
                    HistoricalAnchor(lon: 28.63, lat: 44.17, provinceName: "康斯坦察", weight: 1.04),
                    HistoricalAnchor(lon: 21.23, lat: 45.75, provinceName: "蒂米什瓦拉", weight: 1.02),
                ],
                rulerName: "扬·安东内斯库", rulerTitle: "国家领袖元帅",
                rulerMilitary: 84, rulerAdmin: 82, rulerDiplo: 74, rulerCharisma: 80,
                rulerTraits: ["IronFist", "Hawkish", "Veteran"]
            ),
            HistoricalNationSpec(
                id: "hungary", name: "匈牙利王国", shortName: "匈", color: "#B85D3B",
                culture: "hungarian", religion: "catholic", polity: "Kingdom", style: "junta",
                capitalLon: 19.04, capitalLat: 47.5, capitalName: "布达佩斯",
                anchors: [
                    HistoricalAnchor(lon: 21.63, lat: 47.53, provinceName: "德布勒森", weight: 1.04),
                    HistoricalAnchor(lon: 23.59, lat: 46.77, provinceName: "克卢日", weight: 1.04),
                ],
                rulerName: "米克洛什·霍尔蒂", rulerTitle: "摄政海军上将",
                rulerMilitary: 82, rulerAdmin: 80, rulerDiplo: 78, rulerCharisma: 82,
                rulerTraits: ["ShipMaster", "Stubborn", "Veteran"]
            ),
            HistoricalNationSpec(
                id: "finland", name: "芬兰共和国", shortName: "芬", color: "#7FA8C9",
                culture: "norse", religion: "protestant", polity: "Republic", style: "parliamentary",
                capitalLon: 24.94, capitalLat: 60.17, capitalName: "赫尔辛基",
                anchors: [
                    HistoricalAnchor(lon: 23.76, lat: 61.5, provinceName: "坦佩雷", weight: 1.15),
                    HistoricalAnchor(lon: 25.47, lat: 65.01, provinceName: "奥卢", weight: 1.2),
                    HistoricalAnchor(lon: 27.68, lat: 62.89, provinceName: "库奥皮奥", weight: 1.14),
                ],
                rulerName: "里斯托·吕蒂", rulerTitle: "芬兰总统",
                rulerMilitary: 72, rulerAdmin: 90, rulerDiplo: 88, rulerCharisma: 84,
                rulerTraits: ["Financier", "Just", "Patient"]
            ),
            HistoricalNationSpec(
                id: "bulgaria", name: "保加利亚王国", shortName: "保", color: "#6E8B5B",
                culture: "slavic", religion: "orthodox", polity: "Kingdom", style: "constitutional",
                capitalLon: 23.32, capitalLat: 42.7, capitalName: "索非亚",
                anchors: [
                    HistoricalAnchor(lon: 27.91, lat: 43.21, provinceName: "瓦尔纳", weight: 1.05),
                    HistoricalAnchor(lon: 21.43, lat: 41.99, provinceName: "斯科普里", weight: 1.02),
                ],
                rulerName: "鲍里斯三世", rulerTitle: "保加利亚沙皇",
                rulerMilitary: 78, rulerAdmin: 86, rulerDiplo: 90, rulerCharisma: 88,
                rulerTraits: ["Diplomatic", "Beloved", "Patient"]
            ),
            HistoricalNationSpec(
                id: "slovakia", name: "斯洛伐克共和国", shortName: "斯", color: "#84A9C0",
                culture: "slavic", religion: "catholic", polity: "Republic", style: "protectorate",
                capitalLon: 17.11, capitalLat: 48.15, capitalName: "布拉迪斯拉发",
                anchors: [
                    HistoricalAnchor(lon: 21.26, lat: 48.72, provinceName: "科希策", weight: 0.96),
                ],
                rulerName: "约瑟夫·蒂索", rulerTitle: "斯洛伐克总统",
                rulerMilitary: 64, rulerAdmin: 76, rulerDiplo: 74, rulerCharisma: 74,
                rulerTraits: ["Stubborn"]
            ),
            HistoricalNationSpec(
                id: "croatia", name: "克罗地亚独立国", shortName: "克", color: "#9D6B53",
                culture: "slavic", religion: "catholic", polity: "Republic", style: "protectorate",
                capitalLon: 15.98, capitalLat: 45.81, capitalName: "萨格勒布",
                anchors: [
                    HistoricalAnchor(lon: 18.41, lat: 43.86, provinceName: "萨拉热窝", weight: 1.04),
                ],
                rulerName: "安特·帕韦利奇", rulerTitle: "首脑",
                rulerMilitary: 70, rulerAdmin: 70, rulerDiplo: 64, rulerCharisma: 72,
                rulerTraits: ["IronFist", "Hawkish"]
            ),
            HistoricalNationSpec(
                id: "spain_1941", name: "西班牙国", shortName: "西", color: "#D4A024",
                culture: "spanish", religion: "catholic", polity: "Republic", style: "junta",
                capitalLon: -3.7, capitalLat: 40.42, capitalName: "马德里",
                anchors: [
                    HistoricalAnchor(lon: -5.98, lat: 37.39, provinceName: "塞维利亚", weight: 1.15),
                    HistoricalAnchor(lon: 2.17, lat: 41.39, provinceName: "巴塞罗那", weight: 1.12),
                    HistoricalAnchor(lon: -8.4, lat: 43.36, provinceName: "拉科鲁尼亚", weight: 1.08),
                ],
                rulerName: "弗朗西斯科·佛朗哥", rulerTitle: "大元帅",
                rulerMilitary: 84, rulerAdmin: 82, rulerDiplo: 86, rulerCharisma: 80,
                rulerTraits: ["Patient", "IronFist", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "portugal_1941", name: "葡萄牙共和国", shortName: "葡", color: "#2A7F62",
                culture: "portuguese", religion: "catholic", polity: "Republic", style: "junta",
                capitalLon: -9.14, capitalLat: 38.72, capitalName: "里斯本",
                anchors: [
                    HistoricalAnchor(lon: -8.61, lat: 41.15, provinceName: "波尔图", weight: 1.06),
                ],
                rulerName: "安东尼奥·萨拉查", rulerTitle: "部长会议主席",
                rulerMilitary: 68, rulerAdmin: 90, rulerDiplo: 90, rulerCharisma: 80,
                rulerTraits: ["Financier", "Patient", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "sweden_1941", name: "瑞典王国", shortName: "瑞", color: "#2F7EC0",
                culture: "norse", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: 18.07, capitalLat: 59.33, capitalName: "斯德哥尔摩",
                anchors: [
                    HistoricalAnchor(lon: 11.97, lat: 57.71, provinceName: "哥德堡", weight: 1.14),
                    HistoricalAnchor(lon: 13, lat: 55.6, provinceName: "马尔默", weight: 1.06),
                    HistoricalAnchor(lon: 20.26, lat: 63.83, provinceName: "于默奥", weight: 1.2),
                ],
                rulerName: "古斯塔夫五世", rulerTitle: "瑞典国王",
                rulerMilitary: 70, rulerAdmin: 82, rulerDiplo: 88, rulerCharisma: 84,
                rulerTraits: ["Patient", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "switzerland_1941", name: "瑞士联邦", shortName: "瑞邦", color: "#D9534F",
                culture: "german", religion: "protestant", polity: "Federation", style: "confederation",
                capitalLon: 7.45, capitalLat: 46.95, capitalName: "伯尔尼",
                anchors: [
                    HistoricalAnchor(lon: 8.54, lat: 47.37, provinceName: "苏黎世", weight: 0.96),
                ],
                rulerName: "亨利·吉桑", rulerTitle: "联邦总司令上将",
                rulerMilitary: 90, rulerAdmin: 86, rulerDiplo: 84, rulerCharisma: 92,
                rulerTraits: ["Stubborn", "Beloved", "Tactician"]
            ),
            HistoricalNationSpec(
                id: "turkey_1941", name: "土耳其共和国", shortName: "土", color: "#C05640",
                culture: "turkic", religion: "islam", polity: "Republic", style: "presidential",
                capitalLon: 32.86, capitalLat: 39.93, capitalName: "安卡拉",
                anchors: [
                    HistoricalAnchor(lon: 28.98, lat: 41.01, provinceName: "伊斯坦布尔", weight: 1.15),
                    HistoricalAnchor(lon: 27.14, lat: 38.42, provinceName: "伊兹密尔", weight: 1.12),
                    HistoricalAnchor(lon: 41.28, lat: 39.9, provinceName: "埃尔祖鲁姆", weight: 1.2),
                ],
                rulerName: "伊斯梅特·伊纳尼", rulerTitle: "土耳其总统",
                rulerMilitary: 86, rulerAdmin: 88, rulerDiplo: 94, rulerCharisma: 86,
                rulerTraits: ["Diplomatic", "Patient", "Veteran"]
            ),
            HistoricalNationSpec(
                id: "ireland_1941", name: "爱尔兰自由邦", shortName: "爱", color: "#4E9A51",
                culture: "english", religion: "catholic", polity: "Republic", style: "parliamentary",
                capitalLon: -6.26, capitalLat: 53.35, capitalName: "都柏林",
                anchors: [
                    HistoricalAnchor(lon: -8.47, lat: 51.9, provinceName: "科克", weight: 1.05),
                ],
                rulerName: "埃蒙·德·瓦莱拉", rulerTitle: "爱尔兰总理",
                rulerMilitary: 76, rulerAdmin: 86, rulerDiplo: 90, rulerCharisma: 88,
                rulerTraits: ["Stubborn", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "french_africa_1941", name: "北非沿岸政权", shortName: "北非", color: "#9E856B",
                culture: "arab", religion: "islam", polity: "Republic", style: "protectorate",
                capitalLon: 3.06, capitalLat: 36.75, capitalName: "阿尔及尔",
                anchors: [
                    HistoricalAnchor(lon: 10.18, lat: 36.81, provinceName: "突尼斯", weight: 1.15),
                    HistoricalAnchor(lon: -5.81, lat: 35.76, provinceName: "丹吉尔", weight: 1.12),
                ],
                rulerName: "夏尔·诺盖斯", rulerTitle: "北非总督",
                rulerMilitary: 80, rulerAdmin: 80, rulerDiplo: 78, rulerCharisma: 76,
                rulerTraits: ["Veteran", "Patient"]
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "germany", defenderId: "ussr", casusBelli: "巴巴罗萨行动·闪击苏联"),
            HistoricalWarSpec(attackerId: "germany", defenderId: "uk", casusBelli: "第二次世界大战西线海空战"),
            HistoricalWarSpec(attackerId: "romania", defenderId: "ussr", casusBelli: "收复比萨拉比亚"),
            HistoricalWarSpec(attackerId: "finland", defenderId: "ussr", casusBelli: "继续战争·收复卡累利阿"),
            HistoricalWarSpec(attackerId: "italy", defenderId: "uk", casusBelli: "地中海与北非争霸"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "轴心国东线联军", memberIds: ["germany", "italy", "romania", "hungary", "finland", "slovakia", "bulgaria", "croatia"]),
            HistoricalAllianceSpec(name: "反法西斯同盟", memberIds: ["ussr", "uk"]),
        ],
        openingVassals: [
            HistoricalVassalSpec(overlordId: "germany", vassalId: "slovakia", tributeRate: 0.15),
            HistoricalVassalSpec(overlordId: "germany", vassalId: "croatia", tributeRate: 0.15),
        ],
        tags: ["二战", "欧洲", "苏德东线", "装甲合围"],
        eraOverride: "ww2"
    )

    private static let sc_pacific_1941 = HistoricalScenario(
        id: "pacific_1941",
        title: "太平洋战争 · 珍珠港风暴",
        subtitle: "1941年12月7日 · 虎虎虎奇袭与南洋海空大决战 · 14势力",
        region: .eastAsiaJapan,
        year: 1941,
        startMonth: 12,
        startDay: 7,
        eraName: "昭和十六年",
        description: "1941年12月7日，日本第一航空舰队奇袭珍珠港，山下奉文铁骑南下马来亚、吕宋与荷属东印度！美军太平洋战区自菲律宾与关岛顽强迎战，中国重庆国民政府与延安敌后战场牵制日军主力，史上最壮阔的跨洋海空决战就此拉开帷幕！",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 340,
        nations: [
            HistoricalNationSpec(
                id: "japan", name: "大日本帝国", shortName: "日", color: "#D47B6A",
                culture: "japanese", religion: "shinto", polity: "Empire", style: "dualMonarchy",
                capitalLon: 139.69, capitalLat: 35.69, capitalName: "东京",
                anchors: [
                    HistoricalAnchor(lon: 135.5, lat: 34.69, provinceName: "大阪", weight: 1.24),
                    HistoricalAnchor(lon: 130.4, lat: 33.59, provinceName: "佐世保", weight: 1.22),
                    HistoricalAnchor(lon: 141.35, lat: 43.06, provinceName: "札幌", weight: 1.22),
                    HistoricalAnchor(lon: 127, lat: 37.57, provinceName: "汉城", weight: 1.18),
                    HistoricalAnchor(lon: 125.75, lat: 39.02, provinceName: "平壤", weight: 1.15),
                    HistoricalAnchor(lon: 121.56, lat: 25.03, provinceName: "台北", weight: 1.22),
                    HistoricalAnchor(lon: 116.4, lat: 39.9, provinceName: "北平占领区", weight: 1.08),
                    HistoricalAnchor(lon: 121.47, lat: 31.23, provinceName: "上海占领区", weight: 1.1),
                    HistoricalAnchor(lon: 118.8, lat: 32.06, provinceName: "南京占领区", weight: 1.08),
                    HistoricalAnchor(lon: 114.3, lat: 30.59, provinceName: "武汉占领区", weight: 1.06),
                    HistoricalAnchor(lon: 113.26, lat: 23.13, provinceName: "广州占领区", weight: 1.05),
                    HistoricalAnchor(lon: 145.75, lat: 15.18, provinceName: "塞班岛", weight: 1.15),
                ],
                rulerName: "裕仁", rulerTitle: "昭和天皇",
                rulerMilitary: 76, rulerAdmin: 80, rulerDiplo: 72, rulerCharisma: 84,
                rulerTraits: ["Stubborn", "Patient"]
            ),
            HistoricalNationSpec(
                id: "usa", name: "美利坚合众国", shortName: "美", color: "#2F6FB0",
                culture: "english", religion: "protestant", polity: "Republic", style: "presidential",
                capitalLon: 120.98, capitalLat: 14.6, capitalName: "马尼拉",
                anchors: [
                    HistoricalAnchor(lon: 123.89, lat: 10.32, provinceName: "宿务", weight: 1.18),
                    HistoricalAnchor(lon: 125.61, lat: 7.19, provinceName: "达沃棉兰老", weight: 1.18),
                    HistoricalAnchor(lon: 144.79, lat: 13.44, provinceName: "关岛", weight: 1.12),
                ],
                rulerName: "富兰克林·罗斯福", rulerTitle: "美国总统",
                rulerMilitary: 84, rulerAdmin: 96, rulerDiplo: 98, rulerCharisma: 96,
                rulerTraits: ["Genius", "Visionary", "Beloved", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "roc", name: "中华民国国民政府", shortName: "国", color: "#2E6DA4",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "presidential",
                capitalLon: 106.55, capitalLat: 29.56, capitalName: "重庆",
                anchors: [
                    HistoricalAnchor(lon: 104.07, lat: 30.67, provinceName: "成都", weight: 1.18),
                    HistoricalAnchor(lon: 112.94, lat: 28.23, provinceName: "长沙", weight: 1.15),
                    HistoricalAnchor(lon: 110.29, lat: 25.27, provinceName: "桂林", weight: 1.12),
                    HistoricalAnchor(lon: 102.71, lat: 25.04, provinceName: "昆明", weight: 1.16),
                    HistoricalAnchor(lon: 108.94, lat: 34.27, provinceName: "西安", weight: 1.14),
                    HistoricalAnchor(lon: 103.83, lat: 36.06, provinceName: "兰州", weight: 1.18),
                    HistoricalAnchor(lon: 119.3, lat: 26.07, provinceName: "福建大后方", weight: 1.06),
                    HistoricalAnchor(lon: 106.71, lat: 26.57, provinceName: "贵阳", weight: 1.08),
                ],
                rulerName: "蒋中正", rulerTitle: "中国战区最高统帅",
                rulerMilitary: 82, rulerAdmin: 82, rulerDiplo: 88, rulerCharisma: 86,
                rulerTraits: ["Stubborn", "Diplomatic", "IronFist"]
            ),
            HistoricalNationSpec(
                id: "cpc_1941", name: "陕甘宁与敌后抗日根据地", shortName: "共", color: "#C82829",
                culture: "chinese", religion: "chineseFolk", polity: "Republic", style: "communist",
                capitalLon: 109.49, capitalLat: 36.59, capitalName: "延安",
                anchors: [
                    HistoricalAnchor(lon: 113.11, lat: 36.2, provinceName: "太行根据地", weight: 1.02),
                    HistoricalAnchor(lon: 117.65, lat: 35.8, provinceName: "沂蒙根据地", weight: 1),
                ],
                rulerName: "毛泽东", rulerTitle: "中央军委主席",
                rulerMilitary: 97, rulerAdmin: 94, rulerDiplo: 90, rulerCharisma: 96,
                rulerTraits: ["Genius", "Strategist", "Visionary", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "manchukuo_1941", name: "伪满洲国", shortName: "满", color: "#D9B44A",
                culture: "chinese", religion: "confucian", polity: "Empire", style: "protectorate",
                capitalLon: 125.32, capitalLat: 43.88, capitalName: "长春",
                anchors: [
                    HistoricalAnchor(lon: 123.43, lat: 41.8, provinceName: "沈阳", weight: 1.15),
                    HistoricalAnchor(lon: 126.64, lat: 45.75, provinceName: "哈尔滨", weight: 1.24),
                    HistoricalAnchor(lon: 123.95, lat: 47.34, provinceName: "齐齐哈尔", weight: 1.2),
                ],
                rulerName: "爱新觉罗·溥仪", rulerTitle: "傀儡皇帝",
                rulerMilitary: 42, rulerAdmin: 50, rulerDiplo: 52, rulerCharisma: 54,
                rulerTraits: ["Stubborn"]
            ),
            HistoricalNationSpec(
                id: "thailand_1941", name: "泰王国", shortName: "泰", color: "#789A84",
                culture: "vietnamese", religion: "buddhism", polity: "Kingdom", style: "junta",
                capitalLon: 100.5, capitalLat: 13.76, capitalName: "曼谷",
                anchors: [
                    HistoricalAnchor(lon: 98.98, lat: 18.79, provinceName: "清迈", weight: 1.15),
                    HistoricalAnchor(lon: 100.47, lat: 7.01, provinceName: "宋卡", weight: 1.08),
                ],
                rulerName: "銮披汶·颂堪", rulerTitle: "泰国总理元帅",
                rulerMilitary: 80, rulerAdmin: 82, rulerDiplo: 80, rulerCharisma: 80,
                rulerTraits: ["Ambitious", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "malaya_uk", name: "英属马来亚与新加坡", shortName: "新马", color: "#C84B55",
                culture: "english", religion: "protestant", polity: "Republic", style: "protectorate",
                capitalLon: 103.82, capitalLat: 1.35, capitalName: "新加坡",
                anchors: [
                    HistoricalAnchor(lon: 101.69, lat: 3.14, provinceName: "吉隆坡", weight: 1.12),
                    HistoricalAnchor(lon: 110.36, lat: 1.55, provinceName: "古晋北婆罗洲", weight: 1.18),
                ],
                rulerName: "阿瑟·珀西瓦尔", rulerTitle: "马来亚陆军司令",
                rulerMilitary: 76, rulerAdmin: 78, rulerDiplo: 74, rulerCharisma: 74,
                rulerTraits: ["Patient"]
            ),
            HistoricalNationSpec(
                id: "dutch_ei", name: "荷属东印度群岛", shortName: "荷印", color: "#E8832E",
                culture: "dutch", religion: "islam", polity: "Republic", style: "protectorate",
                capitalLon: 106.85, capitalLat: -6.21, capitalName: "巴达维亚",
                anchors: [
                    HistoricalAnchor(lon: 112.75, lat: -7.25, provinceName: "泗水", weight: 1.2),
                    HistoricalAnchor(lon: 100.35, lat: -0.95, provinceName: "苏门答腊", weight: 1.25),
                    HistoricalAnchor(lon: 116.83, lat: -1.24, provinceName: "巴厘巴板油田", weight: 1.25),
                    HistoricalAnchor(lon: 119.43, lat: -5.14, provinceName: "望加锡", weight: 1.2),
                ],
                rulerName: "阿尔达斯·范·斯塔肯博格", rulerTitle: "东印度总督",
                rulerMilitary: 72, rulerAdmin: 84, rulerDiplo: 82, rulerCharisma: 78,
                rulerTraits: ["Stubborn", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "india_uk", name: "英属印度", shortName: "印", color: "#D48A72",
                culture: "indian", religion: "hinduism", polity: "Empire", style: "protectorate",
                capitalLon: 88.36, capitalLat: 22.57, capitalName: "加尔各答",
                anchors: [
                    HistoricalAnchor(lon: 91.74, lat: 26.14, provinceName: "阿萨姆英帕尔", weight: 1.22),
                ],
                rulerName: "阿奇博尔德·韦维尔", rulerTitle: "驻印总司令元帅",
                rulerMilitary: 88, rulerAdmin: 84, rulerDiplo: 80, rulerCharisma: 84,
                rulerTraits: ["Strategist", "Veteran", "Patient"]
            ),
            HistoricalNationSpec(
                id: "burma_uk", name: "英属缅甸战区", shortName: "缅", color: "#B06A5E",
                culture: "indian", religion: "buddhism", polity: "Republic", style: "protectorate",
                capitalLon: 96.15, capitalLat: 16.84, capitalName: "仰光",
                anchors: [
                    HistoricalAnchor(lon: 96.08, lat: 21.97, provinceName: "曼德勒", weight: 1.18),
                    HistoricalAnchor(lon: 97.4, lat: 25.38, provinceName: "密支那", weight: 1.16),
                ],
                rulerName: "哈罗德·亚历山大", rulerTitle: "缅甸军团总司令",
                rulerMilitary: 90, rulerAdmin: 84, rulerDiplo: 84, rulerCharisma: 88,
                rulerTraits: ["Tactician", "Diplomatic", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "australia_ng", name: "澳大利亚新几内亚前线", shortName: "澳", color: "#4A8E6F",
                culture: "english", religion: "protestant", polity: "Federation", style: "parliamentary",
                capitalLon: 147.18, capitalLat: -6.72, capitalName: "莱城莫尔兹比",
                anchors: [
                    HistoricalAnchor(lon: 140.71, lat: -2.53, provinceName: "荷兰迪亚", weight: 1.25),
                    HistoricalAnchor(lon: 134.08, lat: -0.86, provinceName: "鸟头半岛", weight: 1.22),
                ],
                rulerName: "约翰·柯廷", rulerTitle: "澳大利亚总理",
                rulerMilitary: 78, rulerAdmin: 90, rulerDiplo: 88, rulerCharisma: 90,
                rulerTraits: ["Stubborn", "Beloved", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "ussr_east_1941", name: "苏维埃社会主义共和国联盟", shortName: "苏", color: "#B22222",
                culture: "slavic", religion: "none", polity: "Republic", style: "communist",
                capitalLon: 135.08, capitalLat: 48.48, capitalName: "伯力",
                anchors: [
                    HistoricalAnchor(lon: 131.88, lat: 43.12, provinceName: "符拉迪沃斯托克", weight: 1.25),
                    HistoricalAnchor(lon: 104.3, lat: 52.28, provinceName: "伊尔库茨克", weight: 1.32),
                    HistoricalAnchor(lon: 113.5, lat: 52.03, provinceName: "赤塔", weight: 1.3),
                    HistoricalAnchor(lon: 106.92, lat: 47.92, provinceName: "乌兰巴托盟邦", weight: 1.32),
                ],
                rulerName: "约瑟夫·斯大林", rulerTitle: "最高统帅",
                rulerMilitary: 84, rulerAdmin: 92, rulerDiplo: 86, rulerCharisma: 88,
                rulerTraits: ["IronFist", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "indochina_1941", name: "法属印度支那", shortName: "印支", color: "#7D8FA3",
                culture: "vietnamese", religion: "buddhism", polity: "Republic", style: "protectorate",
                capitalLon: 105.85, capitalLat: 21.03, capitalName: "河内",
                anchors: [
                    HistoricalAnchor(lon: 106.66, lat: 10.82, provinceName: "西贡", weight: 1.2),
                    HistoricalAnchor(lon: 104.92, lat: 11.56, provinceName: "金边", weight: 1.12),
                ],
                rulerName: "让·德古", rulerTitle: "印支总督海军上将",
                rulerMilitary: 78, rulerAdmin: 80, rulerDiplo: 78, rulerCharisma: 76,
                rulerTraits: ["ShipMaster", "Patient"]
            ),
            HistoricalNationSpec(
                id: "tibet_1941", name: "西藏地方政府", shortName: "藏", color: "#55828B",
                culture: "tibetan", religion: "tantric", polity: "Theocracy", style: "lamaism",
                capitalLon: 91.13, capitalLat: 29.65, capitalName: "拉萨",
                anchors: [
                    HistoricalAnchor(lon: 94.36, lat: 29.65, provinceName: "林芝", weight: 1.25),
                    HistoricalAnchor(lon: 97.17, lat: 31.14, provinceName: "昌都", weight: 1.2),
                ],
                rulerName: "达扎·阿旺松绕", rulerTitle: "西藏摄政",
                rulerMilitary: 62, rulerAdmin: 76, rulerDiplo: 76, rulerCharisma: 78,
                rulerTraits: ["Stubborn"]
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "japan", defenderId: "usa", casusBelli: "珍珠港奇袭·太平洋全面开战"),
            HistoricalWarSpec(attackerId: "japan", defenderId: "roc", casusBelli: "中国抗日战争全面相持"),
            HistoricalWarSpec(attackerId: "japan", defenderId: "cpc_1941", casusBelli: "华北敌后大扫荡与反扫荡"),
            HistoricalWarSpec(attackerId: "japan", defenderId: "malaya_uk", casusBelli: "闪击马来亚与新加坡"),
            HistoricalWarSpec(attackerId: "japan", defenderId: "dutch_ei", casusBelli: "夺取南洋石油生命线"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "亚太反法西斯同盟", memberIds: ["usa", "roc", "cpc_1941", "malaya_uk", "dutch_ei", "india_uk", "burma_uk", "australia_ng"]),
            HistoricalAllianceSpec(name: "东亚轴心联军", memberIds: ["japan", "manchukuo_1941", "thailand_1941", "indochina_1941"]),
        ],
        openingVassals: [
            HistoricalVassalSpec(overlordId: "japan", vassalId: "manchukuo_1941", tributeRate: 0.2),
            HistoricalVassalSpec(overlordId: "japan", vassalId: "indochina_1941", tributeRate: 0.15),
        ],
        tags: ["二战", "太平洋", "海空大战", "抗日战争"],
        eraOverride: "ww2"
    )

    private static let sc_europe_1944 = HistoricalScenario(
        id: "europe_1944",
        title: "霸王行动 · 诺曼底大反攻",
        subtitle: "1944年6月6日 · D日抢滩登陆与巴格拉季昂两面铁钳 · 16势力",
        region: .europe,
        year: 1944,
        startMonth: 6,
        startDay: 6,
        eraName: "解放决战年",
        description: "1944年6月6日，盟军数千艘战舰与万架战机扑向诺曼底海滩，开辟欧洲第二战场；东线苏联红军即将发动毁灭性的「巴格拉季昂行动」！困兽犹斗的德意志第三帝国在东西南三线铁钳夹击下迎来终局决战！",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 360,
        nations: [
            HistoricalNationSpec(
                id: "germany", name: "德意志第三帝国", shortName: "德", color: "#4A4E54",
                culture: "german", religion: "protestant", polity: "Empire", style: "fascist",
                capitalLon: 13.4, capitalLat: 52.52, capitalName: "柏林",
                anchors: [
                    HistoricalAnchor(lon: 2.35, lat: 48.86, provinceName: "巴黎占领区", weight: 1.12),
                    HistoricalAnchor(lon: 4.35, lat: 50.85, provinceName: "布鲁塞尔", weight: 1.05),
                    HistoricalAnchor(lon: 4.9, lat: 52.37, provinceName: "阿姆斯特丹", weight: 1.05),
                    HistoricalAnchor(lon: 12.57, lat: 55.68, provinceName: "哥本哈根", weight: 1.08),
                    HistoricalAnchor(lon: 10.75, lat: 59.91, provinceName: "奥斯陆", weight: 1.18),
                    HistoricalAnchor(lon: 16.37, lat: 48.21, provinceName: "维也纳", weight: 1.14),
                    HistoricalAnchor(lon: 14.43, lat: 50.08, provinceName: "布拉格", weight: 1.08),
                    HistoricalAnchor(lon: 21.01, lat: 52.23, provinceName: "华沙", weight: 1.14),
                    HistoricalAnchor(lon: 27.57, lat: 53.9, provinceName: "明斯克前线", weight: 1.1),
                    HistoricalAnchor(lon: 24.11, lat: 56.95, provinceName: "里加", weight: 1.12),
                    HistoricalAnchor(lon: 23.73, lat: 37.98, provinceName: "雅典驻军", weight: 1.05),
                    HistoricalAnchor(lon: 11.58, lat: 48.14, provinceName: "慕尼黑", weight: 1.1),
                ],
                rulerName: "阿道夫·希特勒", rulerTitle: "元首",
                rulerMilitary: 68, rulerAdmin: 68, rulerDiplo: 58, rulerCharisma: 78,
                rulerTraits: ["Stubborn", "IronFist"]
            ),
            HistoricalNationSpec(
                id: "ussr", name: "苏维埃社会主义共和国联盟", shortName: "苏", color: "#B22222",
                culture: "slavic", religion: "none", polity: "Republic", style: "communist",
                capitalLon: 37.62, capitalLat: 55.75, capitalName: "莫斯科",
                anchors: [
                    HistoricalAnchor(lon: 30.33, lat: 59.93, provinceName: "列宁格勒", weight: 1.24),
                    HistoricalAnchor(lon: 30.52, lat: 50.45, provinceName: "基辅", weight: 1.22),
                    HistoricalAnchor(lon: 36.23, lat: 49.99, provinceName: "哈尔科夫", weight: 1.18),
                    HistoricalAnchor(lon: 30.72, lat: 46.48, provinceName: "敖德萨", weight: 1.16),
                    HistoricalAnchor(lon: 44.51, lat: 48.71, provinceName: "斯大林格勒", weight: 1.24),
                    HistoricalAnchor(lon: 44, lat: 56.33, provinceName: "高尔基城", weight: 1.25),
                    HistoricalAnchor(lon: 33.52, lat: 44.61, provinceName: "塞瓦斯托波尔", weight: 1.12),
                    HistoricalAnchor(lon: 33.08, lat: 67.1, provinceName: "摩尔曼斯克", weight: 1.2),
                    HistoricalAnchor(lon: 44.79, lat: 41.72, provinceName: "第比利斯", weight: 1.2),
                ],
                rulerName: "约瑟夫·斯大林", rulerTitle: "最高统帅",
                rulerMilitary: 88, rulerAdmin: 94, rulerDiplo: 90, rulerCharisma: 90,
                rulerTraits: ["IronFist", "Stubborn", "Strategist"]
            ),
            HistoricalNationSpec(
                id: "usa", name: "美利坚西欧远征军", shortName: "美", color: "#2F6FB0",
                culture: "english", religion: "protestant", polity: "Republic", style: "presidential",
                capitalLon: -0.9, capitalLat: 49.35, capitalName: "诺曼底滩头",
                anchors: [
                    HistoricalAnchor(lon: -1.62, lat: 49.64, provinceName: "瑟堡半岛", weight: 0.98),
                    HistoricalAnchor(lon: 13.36, lat: 38.12, provinceName: "西西里盟军基地", weight: 1.06),
                ],
                rulerName: "德怀特·艾森豪威尔", rulerTitle: "欧洲盟军最高司令",
                rulerMilitary: 94, rulerAdmin: 94, rulerDiplo: 96, rulerCharisma: 94,
                rulerTraits: ["Diplomatic", "Strategist", "NaturalLeader"]
            ),
            HistoricalNationSpec(
                id: "uk", name: "联合王国", shortName: "英", color: "#C84B55",
                culture: "english", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: -0.13, capitalLat: 51.51, capitalName: "伦敦",
                anchors: [
                    HistoricalAnchor(lon: -3.19, lat: 55.95, provinceName: "爱丁堡", weight: 1.2),
                    HistoricalAnchor(lon: -2.24, lat: 53.48, provinceName: "曼彻斯特", weight: 1.14),
                    HistoricalAnchor(lon: -5.35, lat: 36.14, provinceName: "直布罗陀", weight: 0.9),
                ],
                rulerName: "温斯顿·丘吉尔", rulerTitle: "联合王国首相",
                rulerMilitary: 86, rulerAdmin: 92, rulerDiplo: 96, rulerCharisma: 96,
                rulerTraits: ["Genius", "Stubborn", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "free_france", name: "自由法兰西", shortName: "法", color: "#2B5B9E",
                culture: "french", religion: "catholic", polity: "Republic", style: "presidential",
                capitalLon: 3.06, capitalLat: 36.75, capitalName: "阿尔及尔",
                anchors: [
                    HistoricalAnchor(lon: 10.18, lat: 36.81, provinceName: "突尼斯", weight: 1.15),
                    HistoricalAnchor(lon: 9, lat: 42.15, provinceName: "科西嘉岛", weight: 1.02),
                ],
                rulerName: "夏尔·戴高乐", rulerTitle: "法兰西临时政府主席",
                rulerMilitary: 88, rulerAdmin: 88, rulerDiplo: 90, rulerCharisma: 94,
                rulerTraits: ["Stubborn", "Visionary", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "italy_south", name: "意大利王国（盟军）", shortName: "南意", color: "#5D9B6B",
                culture: "italian", religion: "catholic", polity: "Kingdom", style: "constitutional",
                capitalLon: 12.5, capitalLat: 41.9, capitalName: "罗马",
                anchors: [
                    HistoricalAnchor(lon: 14.27, lat: 40.85, provinceName: "那不勒斯", weight: 1.12),
                    HistoricalAnchor(lon: 16.87, lat: 41.12, provinceName: "巴里", weight: 1.08),
                ],
                rulerName: "翁贝托二世", rulerTitle: "王国摄政",
                rulerMilitary: 72, rulerAdmin: 78, rulerDiplo: 82, rulerCharisma: 82,
                rulerTraits: ["Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "rsi_italy", name: "意大利社会共和国", shortName: "萨洛", color: "#6E7F5E",
                culture: "italian", religion: "catholic", polity: "Republic", style: "protectorate",
                capitalLon: 9.19, capitalLat: 45.46, capitalName: "米兰",
                anchors: [
                    HistoricalAnchor(lon: 12.32, lat: 45.44, provinceName: "威尼斯", weight: 1.04),
                    HistoricalAnchor(lon: 11.34, lat: 44.49, provinceName: "博洛尼亚", weight: 1.02),
                ],
                rulerName: "贝尼托·墨索里尼", rulerTitle: "萨洛领袖",
                rulerMilitary: 62, rulerAdmin: 64, rulerDiplo: 58, rulerCharisma: 68,
                rulerTraits: ["Stubborn"]
            ),
            HistoricalNationSpec(
                id: "romania_1944", name: "罗马尼亚王国", shortName: "罗", color: "#D4A843",
                culture: "italian", religion: "orthodox", polity: "Kingdom", style: "junta",
                capitalLon: 26.1, capitalLat: 44.43, capitalName: "布加勒斯特",
                anchors: [
                    HistoricalAnchor(lon: 27.6, lat: 47.16, provinceName: "雅西前线", weight: 1.08),
                    HistoricalAnchor(lon: 28.63, lat: 44.17, provinceName: "康斯坦察", weight: 1.04),
                ],
                rulerName: "米哈伊一世", rulerTitle: "国王",
                rulerMilitary: 76, rulerAdmin: 82, rulerDiplo: 90, rulerCharisma: 90,
                rulerTraits: ["Brave", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "hungary_1944", name: "匈牙利王国", shortName: "匈", color: "#B85D3B",
                culture: "hungarian", religion: "catholic", polity: "Kingdom", style: "junta",
                capitalLon: 19.04, capitalLat: 47.5, capitalName: "布达佩斯",
                anchors: [
                    HistoricalAnchor(lon: 21.63, lat: 47.53, provinceName: "德布勒森", weight: 1.06),
                    HistoricalAnchor(lon: 23.59, lat: 46.77, provinceName: "北特兰西瓦尼亚", weight: 1.06),
                ],
                rulerName: "米克洛什·霍尔蒂", rulerTitle: "摄政",
                rulerMilitary: 80, rulerAdmin: 80, rulerDiplo: 78, rulerCharisma: 80,
                rulerTraits: ["Stubborn", "Veteran"]
            ),
            HistoricalNationSpec(
                id: "finland_1944", name: "芬兰共和国", shortName: "芬", color: "#7FA8C9",
                culture: "norse", religion: "protestant", polity: "Republic", style: "parliamentary",
                capitalLon: 24.94, capitalLat: 60.17, capitalName: "赫尔辛基",
                anchors: [
                    HistoricalAnchor(lon: 23.76, lat: 61.5, provinceName: "坦佩雷", weight: 1.15),
                    HistoricalAnchor(lon: 25.47, lat: 65.01, provinceName: "奥卢", weight: 1.2),
                    HistoricalAnchor(lon: 28.75, lat: 60.71, provinceName: "卡累利阿地峡", weight: 1.1),
                ],
                rulerName: "卡尔·曼纳海姆", rulerTitle: "大元帅·总统",
                rulerMilitary: 96, rulerAdmin: 90, rulerDiplo: 90, rulerCharisma: 96,
                rulerTraits: ["Genius", "Strategist", "Beloved", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "bulgaria_1944", name: "保加利亚王国", shortName: "保", color: "#6E8B5B",
                culture: "slavic", religion: "orthodox", polity: "Kingdom", style: "constitutional",
                capitalLon: 23.32, capitalLat: 42.7, capitalName: "索非亚",
                anchors: [
                    HistoricalAnchor(lon: 27.91, lat: 43.21, provinceName: "瓦尔纳", weight: 1.06),
                ],
                rulerName: "基里尔摄政亲王", rulerTitle: "王国摄政",
                rulerMilitary: 72, rulerAdmin: 78, rulerDiplo: 80, rulerCharisma: 78,
                rulerTraits: ["Patient"]
            ),
            HistoricalNationSpec(
                id: "yugoslav_part", name: "南斯拉夫人民解放军", shortName: "南", color: "#B03A48",
                culture: "slavic", religion: "orthodox", polity: "Federation", style: "communist",
                capitalLon: 18.41, capitalLat: 43.86, capitalName: "波斯尼亚解放区",
                anchors: [
                    HistoricalAnchor(lon: 19.26, lat: 42.44, provinceName: "黑山解放区", weight: 1.04),
                    HistoricalAnchor(lon: 20.45, lat: 44.79, provinceName: "塞尔维亚游击区", weight: 1.05),
                ],
                rulerName: "约瑟普·布罗兹·铁托", rulerTitle: "南斯拉夫元帅",
                rulerMilitary: 95, rulerAdmin: 88, rulerDiplo: 90, rulerCharisma: 94,
                rulerTraits: ["Genius", "Brave", "Tactician", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "spain_1944", name: "西班牙国", shortName: "西", color: "#D4A024",
                culture: "spanish", religion: "catholic", polity: "Republic", style: "junta",
                capitalLon: -3.7, capitalLat: 40.42, capitalName: "马德里",
                anchors: [
                    HistoricalAnchor(lon: -5.98, lat: 37.39, provinceName: "塞维利亚", weight: 1.15),
                    HistoricalAnchor(lon: 2.17, lat: 41.39, provinceName: "巴塞罗那", weight: 1.12),
                    HistoricalAnchor(lon: -9.14, lat: 38.72, provinceName: "伊比利亚西", weight: 1.1),
                ],
                rulerName: "弗朗西斯科·佛朗哥", rulerTitle: "国家元首",
                rulerMilitary: 84, rulerAdmin: 84, rulerDiplo: 88, rulerCharisma: 80,
                rulerTraits: ["Patient", "Diplomatic", "IronFist"]
            ),
            HistoricalNationSpec(
                id: "sweden_1944", name: "瑞典王国", shortName: "瑞", color: "#2F7EC0",
                culture: "norse", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: 18.07, capitalLat: 59.33, capitalName: "斯德哥尔摩",
                anchors: [
                    HistoricalAnchor(lon: 11.97, lat: 57.71, provinceName: "哥德堡", weight: 1.15),
                    HistoricalAnchor(lon: 20.26, lat: 63.83, provinceName: "于默奥", weight: 1.2),
                ],
                rulerName: "佩尔·阿尔宾·汉松", rulerTitle: "战时首相",
                rulerMilitary: 72, rulerAdmin: 92, rulerDiplo: 92, rulerCharisma: 90,
                rulerTraits: ["Administrator", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "switzerland_1944", name: "瑞士联邦", shortName: "瑞邦", color: "#D9534F",
                culture: "german", religion: "protestant", polity: "Federation", style: "confederation",
                capitalLon: 7.45, capitalLat: 46.95, capitalName: "伯尔尼",
                anchors: [
                    HistoricalAnchor(lon: 8.54, lat: 47.37, provinceName: "苏黎世", weight: 0.96),
                ],
                rulerName: "亨利·吉桑", rulerTitle: "联邦总司令",
                rulerMilitary: 90, rulerAdmin: 86, rulerDiplo: 86, rulerCharisma: 92,
                rulerTraits: ["Stubborn", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "turkey_1944", name: "土耳其共和国", shortName: "土", color: "#C05640",
                culture: "turkic", religion: "islam", polity: "Republic", style: "presidential",
                capitalLon: 32.86, capitalLat: 39.93, capitalName: "安卡拉",
                anchors: [
                    HistoricalAnchor(lon: 28.98, lat: 41.01, provinceName: "伊斯坦布尔", weight: 1.15),
                    HistoricalAnchor(lon: 27.14, lat: 38.42, provinceName: "伊兹密尔", weight: 1.12),
                    HistoricalAnchor(lon: 41.28, lat: 39.9, provinceName: "埃尔祖鲁姆", weight: 1.2),
                ],
                rulerName: "伊斯梅特·伊纳尼", rulerTitle: "土耳其总统",
                rulerMilitary: 86, rulerAdmin: 88, rulerDiplo: 94, rulerCharisma: 86,
                rulerTraits: ["Diplomatic", "Patient"]
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "usa", defenderId: "germany", casusBelli: "霸王行动·诺曼底登陆解放西欧"),
            HistoricalWarSpec(attackerId: "uk", defenderId: "germany", casusBelli: "反法西斯西欧登陆决战"),
            HistoricalWarSpec(attackerId: "ussr", defenderId: "germany", casusBelli: "巴格拉季昂行动·直捣柏林"),
            HistoricalWarSpec(attackerId: "free_france", defenderId: "germany", casusBelli: "解放法兰西本土"),
            HistoricalWarSpec(attackerId: "yugoslav_part", defenderId: "germany", casusBelli: "巴尔干反法西斯大反攻"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "反法西斯欧洲联军", memberIds: ["usa", "uk", "ussr", "free_france", "italy_south", "yugoslav_part"]),
            HistoricalAllianceSpec(name: "轴心国残存阵线", memberIds: ["germany", "rsi_italy", "hungary_1944", "romania_1944", "finland_1944", "bulgaria_1944"]),
        ],
        openingVassals: [
            HistoricalVassalSpec(overlordId: "germany", vassalId: "rsi_italy", tributeRate: 0.15),
        ],
        tags: ["二战", "欧洲", "诺曼底登陆", "终局大反攻"],
        eraOverride: "ww2"
    )

    private static let sc_korean_1950 = HistoricalScenario(
        id: "korean_1950",
        title: "抗美援朝 · 鸭绿江风云",
        subtitle: "1950年10月19日 · 志愿军雄赳赳气昂昂跨过鸭绿江 · 12势力",
        region: .china,
        year: 1950,
        startMonth: 10,
        startDay: 19,
        eraName: "立国之战",
        description: "1950年10月19日夜，彭德怀率中国人民志愿军秘密跨过鸭绿江！仁川登陆后美军与联合国军直逼鸭绿江畔，朝鲜半岛危在旦夕。云山首战、清川江大穿插、长津湖冰雪血战与上甘岭铁壁防御，新中国以一场惊天动地的立国之战重塑东亚战略格局！",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 340,
        nations: [
            HistoricalNationSpec(
                id: "prc", name: "中华人民共和国", shortName: "中", color: "#C82829",
                culture: "chinese", religion: "none", polity: "Republic", style: "communist",
                capitalLon: 116.4, capitalLat: 39.9, capitalName: "北京",
                anchors: [
                    HistoricalAnchor(lon: 123.43, lat: 41.8, provinceName: "沈阳", weight: 1.24),
                    HistoricalAnchor(lon: 124.38, lat: 40.13, provinceName: "安东", weight: 1.15),
                    HistoricalAnchor(lon: 126.64, lat: 45.75, provinceName: "哈尔滨", weight: 1.24),
                    HistoricalAnchor(lon: 121.47, lat: 31.23, provinceName: "上海", weight: 1.22),
                    HistoricalAnchor(lon: 118.8, lat: 32.06, provinceName: "南京", weight: 1.16),
                    HistoricalAnchor(lon: 114.3, lat: 30.59, provinceName: "武汉", weight: 1.2),
                    HistoricalAnchor(lon: 113.26, lat: 23.13, provinceName: "广州", weight: 1.2),
                    HistoricalAnchor(lon: 106.55, lat: 29.56, provinceName: "重庆", weight: 1.2),
                    HistoricalAnchor(lon: 104.07, lat: 30.67, provinceName: "成都", weight: 1.2),
                    HistoricalAnchor(lon: 108.94, lat: 34.27, provinceName: "西安", weight: 1.18),
                    HistoricalAnchor(lon: 103.83, lat: 36.06, provinceName: "兰州", weight: 1.22),
                    HistoricalAnchor(lon: 87.62, lat: 43.82, provinceName: "乌鲁木齐", weight: 1.32),
                    HistoricalAnchor(lon: 91.13, lat: 29.65, provinceName: "拉萨和平进驻", weight: 1.32),
                ],
                rulerName: "毛泽东", rulerTitle: "中央人民政府主席",
                rulerMilitary: 98, rulerAdmin: 95, rulerDiplo: 94, rulerCharisma: 98,
                rulerTraits: ["Genius", "Strategist", "Visionary", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "dprk", name: "朝鲜民主主义人民共和国", shortName: "朝", color: "#D44D5C",
                culture: "korean", religion: "none", polity: "Republic", style: "communist",
                capitalLon: 125.75, capitalLat: 39.02, capitalName: "江界平壤北",
                anchors: [
                    HistoricalAnchor(lon: 126.59, lat: 40.97, provinceName: "慈江道", weight: 1.05),
                    HistoricalAnchor(lon: 129.77, lat: 41.8, provinceName: "清津咸镜北", weight: 1.08),
                ],
                rulerName: "金日成", rulerTitle: "内阁首相·人民军总司令",
                rulerMilitary: 84, rulerAdmin: 82, rulerDiplo: 80, rulerCharisma: 86,
                rulerTraits: ["Stubborn", "Brave"]
            ),
            HistoricalNationSpec(
                id: "usa_un", name: "美利坚联合国军", shortName: "美", color: "#2F6FB0",
                culture: "english", religion: "protestant", polity: "Republic", style: "presidential",
                capitalLon: 126.98, capitalLat: 37.57, capitalName: "仁川汉城指挥部",
                anchors: [
                    HistoricalAnchor(lon: 127.49, lat: 39.92, provinceName: "兴南元山滩头", weight: 1),
                    HistoricalAnchor(lon: 125.6, lat: 39.55, provinceName: "清川江前线", weight: 0.98),
                ],
                rulerName: "哈里·杜鲁门", rulerTitle: "美国总统",
                rulerMilitary: 82, rulerAdmin: 90, rulerDiplo: 88, rulerCharisma: 86,
                rulerTraits: ["Stubborn", "IronFist"]
            ),
            HistoricalNationSpec(
                id: "rok", name: "大韩民国", shortName: "韩", color: "#4B86B4",
                culture: "korean", religion: "protestant", polity: "Republic", style: "presidential",
                capitalLon: 129.04, capitalLat: 35.18, capitalName: "釜山",
                anchors: [
                    HistoricalAnchor(lon: 128.6, lat: 35.87, provinceName: "大邱", weight: 1.06),
                    HistoricalAnchor(lon: 127.38, lat: 36.35, provinceName: "大田", weight: 1.04),
                ],
                rulerName: "李承晚", rulerTitle: "韩国总统",
                rulerMilitary: 72, rulerAdmin: 78, rulerDiplo: 82, rulerCharisma: 78,
                rulerTraits: ["Stubborn", "Hawkish"]
            ),
            HistoricalNationSpec(
                id: "ussr", name: "苏维埃社会主义共和国联盟", shortName: "苏", color: "#A62B2B",
                culture: "slavic", religion: "none", polity: "Republic", style: "communist",
                capitalLon: 135.08, capitalLat: 48.48, capitalName: "伯力",
                anchors: [
                    HistoricalAnchor(lon: 131.88, lat: 43.12, provinceName: "符拉迪沃斯托克", weight: 1.25),
                    HistoricalAnchor(lon: 104.3, lat: 52.28, provinceName: "伊尔库茨克", weight: 1.32),
                    HistoricalAnchor(lon: 113.5, lat: 52.03, provinceName: "赤塔", weight: 1.3),
                    HistoricalAnchor(lon: 82.92, lat: 53.5, provinceName: "新西伯利亚南", weight: 1.32),
                ],
                rulerName: "约瑟夫·斯大林", rulerTitle: "苏联部长会议主席",
                rulerMilitary: 88, rulerAdmin: 94, rulerDiplo: 90, rulerCharisma: 90,
                rulerTraits: ["IronFist", "Strategist"]
            ),
            HistoricalNationSpec(
                id: "japan_sc", name: "日本（驻日盟军后勤基地）", shortName: "日", color: "#D48166",
                culture: "japanese", religion: "shinto", polity: "Empire", style: "constitutional",
                capitalLon: 139.69, capitalLat: 35.69, capitalName: "东京",
                anchors: [
                    HistoricalAnchor(lon: 135.5, lat: 34.69, provinceName: "大阪", weight: 1.24),
                    HistoricalAnchor(lon: 130.4, lat: 33.59, provinceName: "佐世保", weight: 1.24),
                    HistoricalAnchor(lon: 141.35, lat: 43.06, provinceName: "札幌", weight: 1.24),
                    HistoricalAnchor(lon: 127.68, lat: 26.21, provinceName: "冲绳嘉手纳", weight: 1.15),
                ],
                rulerName: "吉田茂", rulerTitle: "内阁总理大臣",
                rulerMilitary: 68, rulerAdmin: 92, rulerDiplo: 92, rulerCharisma: 86,
                rulerTraits: ["Financier", "Diplomatic", "Visionary"]
            ),
            HistoricalNationSpec(
                id: "taiwan_1950", name: "台湾国民党当局", shortName: "台", color: "#3B75A9",
                culture: "chinese", religion: "confucian", polity: "Republic", style: "presidential",
                capitalLon: 121.56, capitalLat: 25.03, capitalName: "台北",
                anchors: [
                    HistoricalAnchor(lon: 120.3, lat: 22.63, provinceName: "高雄", weight: 1.12),
                ],
                rulerName: "蒋中正", rulerTitle: "总统",
                rulerMilitary: 82, rulerAdmin: 82, rulerDiplo: 84, rulerCharisma: 82,
                rulerTraits: ["Stubborn", "IronFist"]
            ),
            HistoricalNationSpec(
                id: "mongolia_1950", name: "蒙古人民共和国", shortName: "蒙", color: "#6E7F5E",
                culture: "mongol", religion: "none", polity: "Republic", style: "communist",
                capitalLon: 106.92, capitalLat: 47.92, capitalName: "乌兰巴托",
                anchors: [
                    HistoricalAnchor(lon: 91.64, lat: 48.01, provinceName: "科布多", weight: 1.3),
                    HistoricalAnchor(lon: 114.5, lat: 48.07, provinceName: "乔巴山", weight: 1.25),
                ],
                rulerName: "霍尔洛·乔巴山", rulerTitle: "总理元帅",
                rulerMilitary: 84, rulerAdmin: 82, rulerDiplo: 80, rulerCharisma: 82,
                rulerTraits: ["IronFist", "Veteran"]
            ),
            HistoricalNationSpec(
                id: "vietminh_1950", name: "越南民主共和国", shortName: "越", color: "#D45D3B",
                culture: "vietnamese", religion: "none", polity: "Republic", style: "communist",
                capitalLon: 105.84, capitalLat: 21.84, capitalName: "越北高平",
                anchors: [
                    HistoricalAnchor(lon: 105.78, lat: 19.8, provinceName: "清化解放区", weight: 1.1),
                ],
                rulerName: "胡志明", rulerTitle: "越盟主席",
                rulerMilitary: 88, rulerAdmin: 90, rulerDiplo: 94, rulerCharisma: 96,
                rulerTraits: ["Genius", "Visionary", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "french_ic_1950", name: "法属印度支那", shortName: "印支", color: "#6082B6",
                culture: "french", religion: "catholic", polity: "Republic", style: "protectorate",
                capitalLon: 105.85, capitalLat: 21.03, capitalName: "河内",
                anchors: [
                    HistoricalAnchor(lon: 106.68, lat: 20.84, provinceName: "海防", weight: 1.05),
                    HistoricalAnchor(lon: 105.68, lat: 18.68, provinceName: "荣市", weight: 1.12),
                ],
                rulerName: "让·德·拉特尔", rulerTitle: "法军总司令元帅",
                rulerMilitary: 93, rulerAdmin: 84, rulerDiplo: 80, rulerCharisma: 88,
                rulerTraits: ["Brave", "Tactician", "Veteran"]
            ),
            HistoricalNationSpec(
                id: "hongkong_1950", name: "英属香港与远东英军", shortName: "港英", color: "#C84B55",
                culture: "english", religion: "protestant", polity: "Republic", style: "protectorate",
                capitalLon: 114.17, capitalLat: 22.32, capitalName: "香港",
                anchors: [
                    HistoricalAnchor(lon: 113.54, lat: 22.19, provinceName: "九龙新界", weight: 0.85),
                ],
                rulerName: "葛量洪", rulerTitle: "香港总督",
                rulerMilitary: 70, rulerAdmin: 90, rulerDiplo: 88, rulerCharisma: 84,
                rulerTraits: ["Financier", "Administrator", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "india_burma_1950", name: "印度共和国与缅甸联邦", shortName: "印缅", color: "#D48A5A",
                culture: "indian", religion: "hinduism", polity: "Republic", style: "parliamentary",
                capitalLon: 88.36, capitalLat: 22.57, capitalName: "加尔各答",
                anchors: [
                    HistoricalAnchor(lon: 77.21, lat: 28.61, provinceName: "新德里", weight: 1.32),
                    HistoricalAnchor(lon: 96.08, lat: 21.97, provinceName: "曼德勒", weight: 1.25),
                    HistoricalAnchor(lon: 91.74, lat: 26.14, provinceName: "阿萨姆", weight: 1.2),
                ],
                rulerName: "贾瓦哈拉尔·尼赫鲁", rulerTitle: "印度总理",
                rulerMilitary: 70, rulerAdmin: 90, rulerDiplo: 94, rulerCharisma: 94,
                rulerTraits: ["Diplomatic", "Visionary", "Beloved"]
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "prc", defenderId: "usa_un", casusBelli: "抗美援朝·保家卫国"),
            HistoricalWarSpec(attackerId: "prc", defenderId: "rok", casusBelli: "抗美援朝·支援朝鲜半岛"),
            HistoricalWarSpec(attackerId: "dprk", defenderId: "usa_un", casusBelli: "朝鲜战争全面交锋"),
            HistoricalWarSpec(attackerId: "dprk", defenderId: "rok", casusBelli: "朝鲜半岛统一决战"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "中朝苏东方互助同盟", memberIds: ["prc", "dprk", "ussr"]),
            HistoricalAllianceSpec(name: "美韩西太平洋联防", memberIds: ["usa_un", "rok", "japan_sc"]),
        ],
        tags: ["冷战", "中国", "抗美援朝", "现代战争"],
        eraOverride: "modern"
    )

    private static let sc_modern_2025 = HistoricalScenario(
        id: "modern_2025",
        title: "当代格局 · 2025 多极世界",
        subtitle: "2025年1月1日 · 航母双洋、多极博弈与信息化联合作战 · 25大国",
        region: .world,
        year: 2025,
        startMonth: 1,
        startDay: 1,
        eraName: "二十一世纪",
        description: "2025年，世界步入百年未有之大变局！中美欧俄印五大战略力量在全球海陆空天多维博弈，航母打击群巡弋太平洋与大西洋，东欧、中东与印太热点暗流涌动。25 个当代核心大国与地区强权齐聚世界全图，开启高自由度现代大战略推演！",
        author: "列国纪官方",
        isOfficial: true,
        provinceCount: 400,
        nations: [
            HistoricalNationSpec(
                id: "china", name: "中华人民共和国", shortName: "中", color: "#C82829",
                culture: "chinese", religion: "none", polity: "Republic", style: "communist",
                capitalLon: 116.4, capitalLat: 39.9, capitalName: "北京",
                anchors: [
                    HistoricalAnchor(lon: 121.47, lat: 31.23, provinceName: "上海", weight: 1.32),
                    HistoricalAnchor(lon: 113.26, lat: 23.13, provinceName: "广州深圳", weight: 1.3),
                    HistoricalAnchor(lon: 104.07, lat: 30.67, provinceName: "成都重庆", weight: 1.3),
                    HistoricalAnchor(lon: 114.3, lat: 30.59, provinceName: "武汉", weight: 1.25),
                    HistoricalAnchor(lon: 123.43, lat: 41.8, provinceName: "沈阳", weight: 1.25),
                    HistoricalAnchor(lon: 87.62, lat: 43.82, provinceName: "乌鲁木齐", weight: 1.35),
                    HistoricalAnchor(lon: 91.13, lat: 29.65, provinceName: "拉萨", weight: 1.32),
                    HistoricalAnchor(lon: 121.56, lat: 25.03, provinceName: "台北", weight: 1.15),
                ],
                rulerName: "中华当代执政中枢", rulerTitle: "最高统帅部",
                rulerMilitary: 92, rulerAdmin: 96, rulerDiplo: 94, rulerCharisma: 92,
                rulerTraits: ["Visionary", "Administrator", "Strategist"]
            ),
            HistoricalNationSpec(
                id: "usa", name: "美利坚合众国", shortName: "美", color: "#2F6FB0",
                culture: "english", religion: "protestant", polity: "Republic", style: "presidential",
                capitalLon: -77.04, capitalLat: 38.91, capitalName: "华盛顿",
                anchors: [
                    HistoricalAnchor(lon: -74.01, lat: 40.71, provinceName: "纽约", weight: 1.32),
                    HistoricalAnchor(lon: -118.24, lat: 34.05, provinceName: "洛杉矶", weight: 1.35),
                    HistoricalAnchor(lon: -87.63, lat: 41.88, provinceName: "芝加哥", weight: 1.3),
                    HistoricalAnchor(lon: -95.37, lat: 29.76, provinceName: "休斯敦", weight: 1.28),
                    HistoricalAnchor(lon: -122.33, lat: 47.61, provinceName: "西雅图", weight: 1.28),
                    HistoricalAnchor(lon: -149.9, lat: 61.22, provinceName: "安克雷奇", weight: 1.35),
                    HistoricalAnchor(lon: -157.86, lat: 21.31, provinceName: "檀香山", weight: 1.25),
                ],
                rulerName: "白宫最高执政中枢", rulerTitle: "合众国总统",
                rulerMilitary: 90, rulerAdmin: 94, rulerDiplo: 94, rulerCharisma: 90,
                rulerTraits: ["Ambitious", "Diplomatic", "Financier"]
            ),
            HistoricalNationSpec(
                id: "russia", name: "俄罗斯联邦", shortName: "俄", color: "#38764D",
                culture: "slavic", religion: "orthodox", polity: "Federation", style: "presidential",
                capitalLon: 37.62, capitalLat: 55.75, capitalName: "莫斯科",
                anchors: [
                    HistoricalAnchor(lon: 30.33, lat: 59.93, provinceName: "圣彼得堡", weight: 1.28),
                    HistoricalAnchor(lon: 60.61, lat: 56.84, provinceName: "叶卡捷琳堡", weight: 1.38),
                    HistoricalAnchor(lon: 82.92, lat: 55.01, provinceName: "新西伯利亚", weight: 1.42),
                    HistoricalAnchor(lon: 104.3, lat: 52.28, provinceName: "伊尔库茨克", weight: 1.42),
                    HistoricalAnchor(lon: 131.88, lat: 43.12, provinceName: "符拉迪沃斯托克", weight: 1.35),
                    HistoricalAnchor(lon: 39.7, lat: 47.23, provinceName: "顿河罗斯托夫", weight: 1.25),
                    HistoricalAnchor(lon: 71.45, lat: 51.16, provinceName: "中亚协作走廊", weight: 1.38),
                ],
                rulerName: "克里姆林宫最高统帅", rulerTitle: "俄罗斯联邦总统",
                rulerMilitary: 90, rulerAdmin: 90, rulerDiplo: 88, rulerCharisma: 88,
                rulerTraits: ["IronFist", "Stubborn", "Strategist"]
            ),
            HistoricalNationSpec(
                id: "eu", name: "欧洲联盟核心（法德意西）", shortName: "欧", color: "#2B5B9E",
                culture: "french", religion: "catholic", polity: "Federation", style: "parliamentary",
                capitalLon: 4.35, capitalLat: 50.85, capitalName: "布鲁塞尔",
                anchors: [
                    HistoricalAnchor(lon: 2.35, lat: 48.86, provinceName: "巴黎", weight: 1.24),
                    HistoricalAnchor(lon: 13.4, lat: 52.52, provinceName: "柏林", weight: 1.24),
                    HistoricalAnchor(lon: 12.5, lat: 41.9, provinceName: "罗马", weight: 1.22),
                    HistoricalAnchor(lon: -3.7, lat: 40.42, provinceName: "马德里", weight: 1.22),
                    HistoricalAnchor(lon: 18.07, lat: 59.33, provinceName: "斯德哥尔摩", weight: 1.25),
                    HistoricalAnchor(lon: 16.37, lat: 48.21, provinceName: "维也纳", weight: 1.15),
                ],
                rulerName: "欧盟战略理事会", rulerTitle: "欧陆联合主席团",
                rulerMilitary: 82, rulerAdmin: 94, rulerDiplo: 96, rulerCharisma: 88,
                rulerTraits: ["Diplomatic", "Financier", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "uk", name: "联合王国", shortName: "英", color: "#C84B55",
                culture: "english", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: -0.13, capitalLat: 51.51, capitalName: "伦敦",
                anchors: [
                    HistoricalAnchor(lon: -3.19, lat: 55.95, provinceName: "爱丁堡", weight: 1.2),
                    HistoricalAnchor(lon: -2.24, lat: 53.48, provinceName: "曼彻斯特", weight: 1.14),
                ],
                rulerName: "唐宁街内阁政府", rulerTitle: "联合王国首相",
                rulerMilitary: 80, rulerAdmin: 90, rulerDiplo: 92, rulerCharisma: 86,
                rulerTraits: ["Diplomatic", "Financier"]
            ),
            HistoricalNationSpec(
                id: "india", name: "印度共和国", shortName: "印", color: "#E07A3F",
                culture: "indian", religion: "hinduism", polity: "Republic", style: "parliamentary",
                capitalLon: 77.21, capitalLat: 28.61, capitalName: "新德里",
                anchors: [
                    HistoricalAnchor(lon: 72.88, lat: 19.08, provinceName: "孟买", weight: 1.32),
                    HistoricalAnchor(lon: 88.36, lat: 22.57, provinceName: "加尔各答", weight: 1.28),
                    HistoricalAnchor(lon: 77.59, lat: 12.97, provinceName: "班加罗尔", weight: 1.32),
                    HistoricalAnchor(lon: 80.27, lat: 13.08, provinceName: "金奈", weight: 1.25),
                ],
                rulerName: "新德里内阁中枢", rulerTitle: "印度联邦总理",
                rulerMilitary: 82, rulerAdmin: 92, rulerDiplo: 92, rulerCharisma: 92,
                rulerTraits: ["Ambitious", "Diplomatic", "Visionary"]
            ),
            HistoricalNationSpec(
                id: "japan", name: "日本国", shortName: "日", color: "#D47B6A",
                culture: "japanese", religion: "shinto", polity: "Empire", style: "constitutional",
                capitalLon: 139.69, capitalLat: 35.69, capitalName: "东京",
                anchors: [
                    HistoricalAnchor(lon: 135.5, lat: 34.69, provinceName: "大阪", weight: 1.22),
                    HistoricalAnchor(lon: 130.4, lat: 33.59, provinceName: "福冈", weight: 1.2),
                    HistoricalAnchor(lon: 141.35, lat: 43.06, provinceName: "札幌", weight: 1.22),
                ],
                rulerName: "永田町内阁政府", rulerTitle: "内阁总理大臣",
                rulerMilitary: 78, rulerAdmin: 92, rulerDiplo: 90, rulerCharisma: 84,
                rulerTraits: ["Administrator", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "south_korea", name: "大韩民国", shortName: "韩", color: "#4B86B4",
                culture: "korean", religion: "protestant", polity: "Republic", style: "presidential",
                capitalLon: 126.98, capitalLat: 37.57, capitalName: "首尔",
                anchors: [
                    HistoricalAnchor(lon: 129.04, lat: 35.18, provinceName: "釜山", weight: 1.12),
                    HistoricalAnchor(lon: 125.75, lat: 39.02, provinceName: "半岛北疆", weight: 1.1),
                ],
                rulerName: "首尔执政中枢", rulerTitle: "韩国总统",
                rulerMilitary: 80, rulerAdmin: 90, rulerDiplo: 88, rulerCharisma: 84,
                rulerTraits: ["Administrator", "Financier"]
            ),
            HistoricalNationSpec(
                id: "brazil", name: "巴西联邦共和国", shortName: "巴", color: "#2D8A4E",
                culture: "portuguese", religion: "catholic", polity: "Federation", style: "presidential",
                capitalLon: -47.93, capitalLat: -15.79, capitalName: "巴西利亚",
                anchors: [
                    HistoricalAnchor(lon: -46.63, lat: -23.55, provinceName: "圣保罗", weight: 1.35),
                    HistoricalAnchor(lon: -43.17, lat: -22.91, provinceName: "里约热内卢", weight: 1.3),
                    HistoricalAnchor(lon: -60.02, lat: -3.12, provinceName: "马瑙斯", weight: 1.4),
                    HistoricalAnchor(lon: -38.5, lat: -12.97, provinceName: "萨尔瓦多", weight: 1.32),
                ],
                rulerName: "巴西利亚联邦总统", rulerTitle: "联邦总统",
                rulerMilitary: 76, rulerAdmin: 88, rulerDiplo: 92, rulerCharisma: 90,
                rulerTraits: ["Diplomatic", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "canada", name: "加拿大联邦", shortName: "加", color: "#D95D5D",
                culture: "english", religion: "protestant", polity: "Federation", style: "parliamentary",
                capitalLon: -75.7, capitalLat: 45.42, capitalName: "渥太华",
                anchors: [
                    HistoricalAnchor(lon: -79.38, lat: 43.65, provinceName: "多伦多", weight: 1.3),
                    HistoricalAnchor(lon: -123.12, lat: 49.28, provinceName: "温哥华", weight: 1.35),
                    HistoricalAnchor(lon: -114.07, lat: 51.05, provinceName: "卡尔加里", weight: 1.35),
                    HistoricalAnchor(lon: -73.57, lat: 45.5, provinceName: "蒙特利尔", weight: 1.28),
                ],
                rulerName: "渥太华联邦内阁", rulerTitle: "加拿大总理",
                rulerMilitary: 74, rulerAdmin: 88, rulerDiplo: 90, rulerCharisma: 86,
                rulerTraits: ["Diplomatic", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "australia", name: "澳大利亚联邦", shortName: "澳", color: "#4A8E6F",
                culture: "english", religion: "protestant", polity: "Federation", style: "parliamentary",
                capitalLon: 149.13, capitalLat: -35.28, capitalName: "堪培拉",
                anchors: [
                    HistoricalAnchor(lon: 151.21, lat: -33.87, provinceName: "悉尼", weight: 1.35),
                    HistoricalAnchor(lon: 144.96, lat: -37.81, provinceName: "墨尔本", weight: 1.32),
                    HistoricalAnchor(lon: 115.86, lat: -31.95, provinceName: "珀斯", weight: 1.4),
                    HistoricalAnchor(lon: 130.84, lat: -12.46, provinceName: "达尔文", weight: 1.38),
                    HistoricalAnchor(lon: 174.78, lat: -41.29, provinceName: "新西兰盟邦", weight: 1.3),
                ],
                rulerName: "堪培拉联邦内阁", rulerTitle: "澳大利亚总理",
                rulerMilitary: 78, rulerAdmin: 90, rulerDiplo: 88, rulerCharisma: 86,
                rulerTraits: ["Administrator", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "turkey", name: "土耳其共和国", shortName: "土", color: "#C05640",
                culture: "turkic", religion: "islam", polity: "Republic", style: "presidential",
                capitalLon: 32.86, capitalLat: 39.93, capitalName: "安卡拉",
                anchors: [
                    HistoricalAnchor(lon: 28.98, lat: 41.01, provinceName: "伊斯坦布尔", weight: 1.2),
                    HistoricalAnchor(lon: 27.14, lat: 38.42, provinceName: "伊兹密尔", weight: 1.15),
                ],
                rulerName: "安卡拉总统府", rulerTitle: "土耳其总统",
                rulerMilitary: 84, rulerAdmin: 86, rulerDiplo: 92, rulerCharisma: 88,
                rulerTraits: ["Ambitious", "Diplomatic", "IronFist"]
            ),
            HistoricalNationSpec(
                id: "saudi", name: "沙特阿拉伯与海湾合作", shortName: "沙", color: "#2A7F54",
                culture: "arab", religion: "sunni", polity: "Kingdom", style: "absolute",
                capitalLon: 46.68, capitalLat: 24.71, capitalName: "利雅得",
                anchors: [
                    HistoricalAnchor(lon: 39.19, lat: 21.49, provinceName: "吉达", weight: 1.28),
                    HistoricalAnchor(lon: 55.27, lat: 25.2, provinceName: "迪拜阿布扎比", weight: 1.22),
                    HistoricalAnchor(lon: 44.2, lat: 15.37, provinceName: "阿拉伯半岛南", weight: 1.25),
                ],
                rulerName: "利雅得王室中枢", rulerTitle: "海湾改革王储",
                rulerMilitary: 80, rulerAdmin: 92, rulerDiplo: 92, rulerCharisma: 88,
                rulerTraits: ["Visionary", "Financier", "Ambitious"]
            ),
            HistoricalNationSpec(
                id: "iran", name: "伊朗伊斯兰共和国", shortName: "伊", color: "#4E825E",
                culture: "persian", religion: "shia", polity: "Theocracy", style: "lamaism",
                capitalLon: 51.39, capitalLat: 35.69, capitalName: "德黑兰",
                anchors: [
                    HistoricalAnchor(lon: 51.67, lat: 32.65, provinceName: "伊斯法罕", weight: 1.25),
                    HistoricalAnchor(lon: 59.61, lat: 36.26, provinceName: "马什哈德", weight: 1.24),
                    HistoricalAnchor(lon: 44.37, lat: 33.31, provinceName: "巴格达走廊", weight: 1.24),
                ],
                rulerName: "德黑兰最高战略议会", rulerTitle: "最高决策中枢",
                rulerMilitary: 84, rulerAdmin: 84, rulerDiplo: 84, rulerCharisma: 84,
                rulerTraits: ["Stubborn", "IronFist"]
            ),
            HistoricalNationSpec(
                id: "israel", name: "以色列国", shortName: "以", color: "#4A89DC",
                culture: "arab", religion: "judaism", polity: "Republic", style: "parliamentary",
                capitalLon: 35.21, capitalLat: 31.77, capitalName: "耶路撒冷",
                anchors: [
                    HistoricalAnchor(lon: 34.78, lat: 32.09, provinceName: "特拉维夫", weight: 0.96),
                ],
                rulerName: "以色列战时内阁", rulerTitle: "总理内阁",
                rulerMilitary: 86, rulerAdmin: 90, rulerDiplo: 84, rulerCharisma: 84,
                rulerTraits: ["Hawkish", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "egypt_2025", name: "阿拉伯埃及共和国", shortName: "埃", color: "#C29B61",
                culture: "egyptian", religion: "sunni", polity: "Republic", style: "presidential",
                capitalLon: 31.24, capitalLat: 30.04, capitalName: "开罗",
                anchors: [
                    HistoricalAnchor(lon: 29.92, lat: 31.2, provinceName: "亚历山大", weight: 1.18),
                    HistoricalAnchor(lon: 32.56, lat: 15.5, provinceName: "尼罗河上游", weight: 1.32),
                    HistoricalAnchor(lon: 13.19, lat: 32.89, provinceName: "的黎波里马格里布", weight: 1.32),
                ],
                rulerName: "开罗总统府", rulerTitle: "埃及总统",
                rulerMilitary: 84, rulerAdmin: 86, rulerDiplo: 88, rulerCharisma: 84,
                rulerTraits: ["IronFist", "Diplomatic"]
            ),
            HistoricalNationSpec(
                id: "south_africa", name: "南非与南部非洲共同体", shortName: "南非", color: "#5A8A5E",
                culture: "english", religion: "protestant", polity: "Republic", style: "parliamentary",
                capitalLon: 28.23, capitalLat: -25.75, capitalName: "比勒陀利亚",
                anchors: [
                    HistoricalAnchor(lon: 18.42, lat: -33.92, provinceName: "开普敦", weight: 1.35),
                    HistoricalAnchor(lon: 31.02, lat: -29.86, provinceName: "德班", weight: 1.3),
                    HistoricalAnchor(lon: 13.23, lat: -8.84, provinceName: "安哥拉纳米比亚", weight: 1.38),
                ],
                rulerName: "比勒陀利亚联合内阁", rulerTitle: "南非总统",
                rulerMilitary: 74, rulerAdmin: 84, rulerDiplo: 90, rulerCharisma: 86,
                rulerTraits: ["Diplomatic", "Financier"]
            ),
            HistoricalNationSpec(
                id: "nigeria", name: "尼日利亚与中西非共同体", shortName: "尼", color: "#3E8A57",
                culture: "egyptian", religion: "islam", polity: "Federation", style: "presidential",
                capitalLon: 7.49, capitalLat: 9.06, capitalName: "阿布贾",
                anchors: [
                    HistoricalAnchor(lon: 3.38, lat: 6.52, provinceName: "拉各斯", weight: 1.38),
                    HistoricalAnchor(lon: 38.75, lat: 9.01, provinceName: "亚的斯亚贝巴", weight: 1.4),
                    HistoricalAnchor(lon: 36.82, lat: -1.29, provinceName: "内罗毕东非", weight: 1.4),
                ],
                rulerName: "阿布贾联邦总统", rulerTitle: "西非共同体主席",
                rulerMilitary: 76, rulerAdmin: 84, rulerDiplo: 86, rulerCharisma: 84,
                rulerTraits: ["Diplomatic", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "indonesia", name: "印度尼西亚与东盟海疆", shortName: "印尼", color: "#D4624B",
                culture: "vietnamese", religion: "sunni", polity: "Republic", style: "presidential",
                capitalLon: 106.85, capitalLat: -6.21, capitalName: "雅加达",
                anchors: [
                    HistoricalAnchor(lon: 112.75, lat: -7.25, provinceName: "泗水", weight: 1.28),
                    HistoricalAnchor(lon: 103.82, lat: 1.35, provinceName: "马六甲新马", weight: 1.25),
                    HistoricalAnchor(lon: 120.98, lat: 14.6, provinceName: "马尼拉", weight: 1.28),
                    HistoricalAnchor(lon: 116.83, lat: -1.24, provinceName: "努山塔拉", weight: 1.28),
                ],
                rulerName: "雅加达千岛总统府", rulerTitle: "印尼总统",
                rulerMilitary: 84, rulerAdmin: 86, rulerDiplo: 88, rulerCharisma: 88,
                rulerTraits: ["Stubborn", "Diplomatic", "Veteran"]
            ),
            HistoricalNationSpec(
                id: "vietnam", name: "越南与中南半岛", shortName: "越", color: "#D45D3B",
                culture: "vietnamese", religion: "none", polity: "Republic", style: "communist",
                capitalLon: 105.85, capitalLat: 21.03, capitalName: "河内",
                anchors: [
                    HistoricalAnchor(lon: 106.66, lat: 10.82, provinceName: "胡志明市", weight: 1.22),
                    HistoricalAnchor(lon: 100.5, lat: 13.76, provinceName: "曼谷暹罗", weight: 1.25),
                    HistoricalAnchor(lon: 96.15, lat: 16.84, provinceName: "仰光", weight: 1.22),
                ],
                rulerName: "河内中央执政中枢", rulerTitle: "越共中央决策层",
                rulerMilitary: 84, rulerAdmin: 90, rulerDiplo: 92, rulerCharisma: 86,
                rulerTraits: ["Diplomatic", "Administrator"]
            ),
            HistoricalNationSpec(
                id: "pakistan", name: "巴基斯坦伊斯兰共和国", shortName: "巴铁", color: "#3E7A4D",
                culture: "indian", religion: "sunni", polity: "Republic", style: "parliamentary",
                capitalLon: 73.05, capitalLat: 33.68, capitalName: "伊斯兰堡",
                anchors: [
                    HistoricalAnchor(lon: 67.01, lat: 24.86, provinceName: "卡拉奇", weight: 1.25),
                    HistoricalAnchor(lon: 74.35, lat: 31.52, provinceName: "拉合尔", weight: 1.2),
                    HistoricalAnchor(lon: 69.17, lat: 34.55, provinceName: "喀布尔高原", weight: 1.25),
                ],
                rulerName: "伊斯兰堡战略内阁", rulerTitle: "巴基斯坦总理府",
                rulerMilitary: 80, rulerAdmin: 82, rulerDiplo: 86, rulerCharisma: 82,
                rulerTraits: ["Diplomatic", "Stubborn"]
            ),
            HistoricalNationSpec(
                id: "mexico_2025", name: "墨西哥与中美洲", shortName: "墨", color: "#3E8E41",
                culture: "spanish", religion: "catholic", polity: "Federation", style: "presidential",
                capitalLon: -99.13, capitalLat: 19.43, capitalName: "墨西哥城",
                anchors: [
                    HistoricalAnchor(lon: -100.31, lat: 25.69, provinceName: "蒙特雷", weight: 1.25),
                    HistoricalAnchor(lon: -103.35, lat: 20.66, provinceName: "瓜达拉哈拉", weight: 1.25),
                    HistoricalAnchor(lon: -79.52, lat: 8.98, provinceName: "巴拿马运河", weight: 1.25),
                ],
                rulerName: "墨西哥城国家宫", rulerTitle: "墨西哥总统",
                rulerMilitary: 74, rulerAdmin: 88, rulerDiplo: 88, rulerCharisma: 88,
                rulerTraits: ["Administrator", "Beloved"]
            ),
            HistoricalNationSpec(
                id: "argentina_2025", name: "阿根廷与安第斯诸国", shortName: "阿", color: "#6CA6CD",
                culture: "spanish", religion: "catholic", polity: "Federation", style: "presidential",
                capitalLon: -58.38, capitalLat: -34.6, capitalName: "布宜诺斯艾利斯",
                anchors: [
                    HistoricalAnchor(lon: -70.67, lat: -33.45, provinceName: "圣地亚哥", weight: 1.32),
                    HistoricalAnchor(lon: -77.04, lat: -12.05, provinceName: "利马", weight: 1.35),
                    HistoricalAnchor(lon: -74.07, lat: 4.71, provinceName: "波哥大", weight: 1.35),
                ],
                rulerName: "玫瑰宫改革内阁", rulerTitle: "阿根廷总统",
                rulerMilitary: 74, rulerAdmin: 84, rulerDiplo: 84, rulerCharisma: 86,
                rulerTraits: ["Visionary", "Ambitious"]
            ),
            HistoricalNationSpec(
                id: "ukraine", name: "乌克兰", shortName: "乌", color: "#E0B83C",
                culture: "slavic", religion: "orthodox", polity: "Republic", style: "presidential",
                capitalLon: 30.52, capitalLat: 50.45, capitalName: "基辅",
                anchors: [
                    HistoricalAnchor(lon: 24.03, lat: 49.84, provinceName: "利沃夫", weight: 1.12),
                    HistoricalAnchor(lon: 30.72, lat: 46.48, provinceName: "敖德萨", weight: 1.1),
                    HistoricalAnchor(lon: 35.05, lat: 48.46, provinceName: "第聂伯罗", weight: 1.1),
                ],
                rulerName: "基辅战时总统府", rulerTitle: "乌克兰总统",
                rulerMilitary: 82, rulerAdmin: 84, rulerDiplo: 92, rulerCharisma: 92,
                rulerTraits: ["Stubborn", "Diplomatic", "Brave"]
            ),
            HistoricalNationSpec(
                id: "poland", name: "波兰与中东欧防务", shortName: "波", color: "#D6687A",
                culture: "polish", religion: "catholic", polity: "Republic", style: "parliamentary",
                capitalLon: 21.01, capitalLat: 52.23, capitalName: "华沙",
                anchors: [
                    HistoricalAnchor(lon: 19.94, lat: 50.06, provinceName: "克拉科夫", weight: 1.15),
                    HistoricalAnchor(lon: 14.43, lat: 50.08, provinceName: "布拉格中欧", weight: 1.15),
                    HistoricalAnchor(lon: 26.1, lat: 44.43, provinceName: "布加勒斯特东翼", weight: 1.18),
                ],
                rulerName: "华沙总理内阁", rulerTitle: "波兰总理",
                rulerMilitary: 80, rulerAdmin: 90, rulerDiplo: 92, rulerCharisma: 86,
                rulerTraits: ["Diplomatic", "Administrator"]
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "russia", defenderId: "ukraine", casusBelli: "东欧地缘安全冲突"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "跨大西洋安全同盟", memberIds: ["usa", "uk", "eu", "canada", "poland", "turkey", "australia", "japan", "south_korea"]),
            HistoricalAllianceSpec(name: "上合与金砖协作网络", memberIds: ["china", "russia", "iran", "brazil", "south_africa"]),
        ],
        tags: ["当代", "世界", "2025", "信息化战争", "航母核威慑"],
        eraOverride: "modern"
    )

}
