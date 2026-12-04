import Foundation

/// v23.0.0（Stage M3+）新增 8 部旗舰历史剧本专属 40 条深度战局/因果链事件（每部 5 条）：
/// 全部采用三层触发分类与 `.allOf` / `.atWar` / `.controlsCity` / `.occupiedRatio` / `requiresEvent` 严格门禁，
/// 经三色 DFS DAG 校验保持 0 错误 0 警告。
extension HistoricalScenarios {

    public static let expansionScenarioEventsV23: [HistoricalEvents.EventSpec] = [
        // MARK: - 1. 春秋争霸 · 城濮之战（chunqiu_632bce，5 条）
        HistoricalEvents.EventSpec(
            id: "cq632_retreat_three_she",
            scenarioIds: ["chunqiu_632bce"],
            triggerYear: -632, triggerMonth: 4, minDay: 10,
            title: "退避三舍 · 城濮诱敌",
            headline: "晋文公践昔日之诺后撤九十里，子玉孤军冒进",
            dateLabel: "公元前632年夏",
            body: "晋文公重耳践行当年流亡楚国许下的「退避三舍」之诺，主动令晋军后撤避其锋芒。楚令尹子玉轻敌追击，晋军得以择机以中军精锐合击楚军两翼。",
            effectSummary: "晋国战法士气大振，楚军进攻锋芒受挫",
            illustration: "scroll_changping_260bce",
            actorSpecId: "jin_632", targetSpecId: "chu_632",
            choices: [
                HistoricalEvents.Choice(title: "退避三舍诱敌决战城濮", subtitle: "史实 · 先礼后兵以逸待劳", isHistorical: true, effectCode: "buff:jin_632:120:20:14:退避三舍之威|morale:jin_632:14"),
                HistoricalEvents.Choice(title: "就地列阵与楚军正面硬撼", subtitle: "激进 · 速求中原战果", isHistorical: false, effectCode: "buff:jin_632:80:16:10:晋师急进|gold:jin_632:400"),
            ],
            conditions: [.atWar("jin_632", "chu_632")]
        ),
        HistoricalEvents.EventSpec(
            id: "cq632_jiantu_alliance",
            scenarioIds: ["chunqiu_632bce"],
            triggerYear: -632, triggerMonth: 5, minDay: 65,
            title: "践土会盟 · 晋文称霸",
            headline: "周襄王策命晋文公为侯伯，中原诸侯咸来赴盟",
            dateLabel: "公元前632年五月",
            body: "若晋军已重挫楚师或确保宋、郑咽喉，周天子亲赴践土册命晋侯为霸主，确立晋国百年霸业根基。",
            effectSummary: "晋国威望、财赋与同盟凝聚力全面跃升",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "jin_632", targetSpecId: "zheng_632",
            choices: [
                HistoricalEvents.Choice(title: "践土会盟尊王攘夷", subtitle: "史实 · 确立中原霸主", isHistorical: true, effectCode: "stability:jin_632:16|gold:jin_632:800|ally:jin_632:lu_632"),
                HistoricalEvents.Choice(title: "趁胜南下问鼎江汉", subtitle: "架空 · 彻底压制南楚", isHistorical: false, effectCode: "assault_city:jin_632:chu_632:襄阳|morale:jin_632:12"),
            ],
            requiresEvent: "cq632_retreat_three_she",
            conditions: [.nationAlive("jin_632"), .anyOf([.occupiedRatio(attackerSpec: "jin_632", victimSpec: "chu_632", minRatio: 0.10), .controlsCity(specId: "jin_632", keywords: ["新郑", "商丘", "洛邑"], minMatches: 1)])]
        ),
        HistoricalEvents.EventSpec(
            id: "cq632_qin_xiao_ambush",
            scenarioIds: ["chunqiu_632bce"],
            triggerYear: -627, triggerMonth: 4, minDay: 130,
            title: "崤之战 · 秦晋争锋",
            headline: "秦穆公东窥郑国，晋襄公墨绖伏兵崤山险隘",
            dateLabel: "公元前627年春",
            body: "秦穆公图谋东出函谷问鼎中原，与老盟友晋国在崤函古道爆发剧烈冲突，秦晋之好自此转为世仇。",
            effectSummary: "秦晋可选择爆发崤山大战，或维持旧盟转图西戎",
            illustration: "scroll_guandu_200",
            actorSpecId: "qin_632", targetSpecId: "jin_632",
            choices: [
                HistoricalEvents.Choice(title: "挥师东出决战崤函", subtitle: "史实 · 秦晋争雄河东", isHistorical: true, effectCode: "war:qin_632:jin_632|buff:qin_632:100:16:12:秦师东出"),
                HistoricalEvents.Choice(title: "西霸戎狄暂缓东争", subtitle: "稳健 · 充实关中兵粮", isHistorical: false, effectCode: "gold:qin_632:700|manpower:qin_632:22000|stability:qin_632:10"),
            ],
            conditions: [.nationAlive("qin_632"), .nationAlive("jin_632")]
        ),
        HistoricalEvents.EventSpec(
            id: "cq632_chu_zhuang_reforms",
            scenarioIds: ["chunqiu_632bce"],
            triggerYear: -613, triggerMonth: 8, minDay: 190,
            title: "楚国三年不鸣 · 一鸣惊人",
            headline: "楚廷整顿军政兴修水利，江汉雄狮重整旗鼓",
            dateLabel: "公元前613年",
            body: "城濮失利后楚国痛定思痛，整肃贵族、广纳贤才、兴建芍陂农田，国力再度腾飞并北向问鼎中原。",
            effectSummary: "楚国获得长期战力、人口与内政复兴增益",
            illustration: "scroll_chibi_208",
            actorSpecId: "chu_632", targetSpecId: "jin_632",
            choices: [
                HistoricalEvents.Choice(title: "一鸣惊人重整江汉雄师", subtitle: "史实 · 全面复兴反攻中原", isHistorical: true, effectCode: "buff:chu_632:140:18:12:楚庄问鼎|stability:chu_632:14|manpower:chu_632:28000"),
                HistoricalEvents.Choice(title: "经营淮泗兼并东南小邦", subtitle: "稳健 · 巩固东南财赋", isHistorical: false, effectCode: "gold:chu_632:800|fortify:chu_632:3"),
            ],
            conditions: [.nationAlive("chu_632")]
        ),
        HistoricalEvents.EventSpec(
            id: "cq632_wu_yue_rivalry",
            scenarioIds: ["chunqiu_632bce"],
            triggerYear: -600, triggerMonth: 6, minDay: 240,
            title: "吴越东南争雄",
            headline: "姑苏与会稽水陆扩军，江南两强争夺太湖沃野",
            dateLabel: "春秋中叶",
            body: "随着中原诸侯长年鏖战，东南吴、越两国广铸干将莫邪利剑、兴造楼船水师，成为左右天下大势的新兴力量。",
            effectSummary: "吴国与越国双双扩军，可选择爆发吴越争霸",
            illustration: "scroll_yancheng_1140",
            actorSpecId: "wu_632", targetSpecId: "yue_632",
            choices: [
                HistoricalEvents.Choice(title: "北伐中原兼压越国", subtitle: "史实 · 吴师崛起称雄东南", isHistorical: true, effectCode: "war:wu_632:yue_632|buff:wu_632:100:18:14:姑苏锐士"),
                HistoricalEvents.Choice(title: "吴越结盟共图楚淮", subtitle: "架空 · 东南联手抗楚", isHistorical: false, effectCode: "ally:wu_632:yue_632|war:wu_632:chu_632"),
            ],
            conditions: [.nationAlive("wu_632"), .nationAlive("yue_632")]
        ),

        // MARK: - 2. 汉武大帝 · 漠南决战（hanwu_133bce，5 条）
        HistoricalEvents.EventSpec(
            id: "hw133_wei_qing_henan",
            scenarioIds: ["hanwu_133bce"],
            triggerYear: -127, triggerMonth: 3, minDay: 25,
            title: "卫青奇袭河南地 · 筑朔方城",
            headline: "车骑将军卫青出云中直捣河套，大汉首度收复漠南肥美牧场",
            dateLabel: "元朔二年（前127年）",
            body: "汉武帝破格提拔卫青统领铁骑长驱直入河套河南地，扫清威胁长安数百里的匈奴白羊、楼烦二王，筑朔方重镇奠定北伐前进基地。",
            effectSummary: "大汉获精锐骑兵突破增益与边防固守；匈奴河套承压",
            illustration: "scroll_changping_260bce",
            actorSpecId: "han_133", targetSpecId: "xiongnu_133",
            choices: [
                HistoricalEvents.Choice(title: "出塞收复河南地并筑朔方", subtitle: "史实 · 卫青铁骑大捷", isHistorical: true, effectCode: "buff:han_133:140:20:16:卫青出塞铁骑|fortify:han_133:3|morale:han_133:14"),
                HistoricalEvents.Choice(title: "稳守长城沿线积蓄战马", subtitle: "稳健 · 充实军马钱粮", isHistorical: false, effectCode: "gold:han_133:900|manpower:han_133:35000"),
            ],
            conditions: [.atWar("han_133", "xiongnu_133")]
        ),
        HistoricalEvents.EventSpec(
            id: "hw133_huo_qubing_hexi",
            scenarioIds: ["hanwu_133bce"],
            triggerYear: -121, triggerMonth: 5, minDay: 85,
            title: "霍去病奔袭河西 · 置河西四郡",
            headline: "骠骑将军孤军深入祁连山，斩断匈奴右臂打通丝绸之路",
            dateLabel: "元狩二年（前121年）",
            body: "年仅二十岁的霍去病率轻骑跨越焉支山与祁连山，令匈奴失我祁连山、使我六畜不蕃息！若汉军已推进至河西走廊，武威、张掖、酒泉、敦煌四郡将永入中华版图。",
            effectSummary: "大汉机动与破敌战力大幅跃升并直指河西枢纽",
            illustration: "scroll_austerlitz_1805",
            actorSpecId: "han_133", targetSpecId: "xiongnu_133",
            choices: [
                HistoricalEvents.Choice(title: "骠骑长驱祁连设河西四郡", subtitle: "史实 · 封狼居胥前奏", isHistorical: true, effectCode: "assault_city:han_133:xiongnu_133:武威|buff:han_133:150:24:18:骠骑轻骑奔袭|gold:han_133:800"),
                HistoricalEvents.Choice(title: "招抚浑邪王以德怀远", subtitle: "外交 · 稳定西陲增兵源", isHistorical: false, effectCode: "manpower:han_133:30000|stability:han_133:12"),
            ],
            requiresEvent: "hw133_wei_qing_henan",
            conditions: [.atWar("han_133", "xiongnu_133")]
        ),
        HistoricalEvents.EventSpec(
            id: "hw133_zhang_qian_silkroad",
            scenarioIds: ["hanwu_133bce"],
            triggerYear: -119, triggerMonth: 8, minDay: 145,
            title: "张骞出使乌孙 · 凿空丝绸之路",
            headline: "大汉持节使团西抵伊犁河谷，结盟乌孙共夹匈奴",
            dateLabel: "元狩四年（前119年）",
            body: "河西既通，张骞二使西域联络乌孙与西域诸城邦，西域天马与丝路商队络绎不绝，匈奴陷入东西受敌之局。",
            effectSummary: "大汉与乌孙缔结同盟并收获巨额丝路商税",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "han_133", targetSpecId: "wusun_133",
            choices: [
                HistoricalEvents.Choice(title: "结盟乌孙共开丝路商道", subtitle: "史实 · 西域诸国归心", isHistorical: true, effectCode: "ally:han_133:wusun_133|gold:han_133:1200|stability:han_133:10"),
                HistoricalEvents.Choice(title: "设都护府直接经略西域", subtitle: "激进 · 强力拓土西域", isHistorical: false, effectCode: "buff:han_133:120:16:14:西域都护铁骑|manpower:han_133:25000"),
            ],
            requiresEvent: "hw133_huo_qubing_hexi",
            conditions: [.nationAlive("han_133"), .anyOf([.controlsCity(specId: "han_133", keywords: ["武威", "酒泉", "敦煌"], minMatches: 1), .occupiedRatio(attackerSpec: "han_133", victimSpec: "xiongnu_133", minRatio: 0.14)])]
        ),
        HistoricalEvents.EventSpec(
            id: "hw133_nanyue_campaign",
            scenarioIds: ["hanwu_133bce"],
            triggerYear: -112, triggerMonth: 10, minDay: 205,
            title: "楼船伏波下南越",
            headline: "路博德、杨仆率五路大军水陆南下番禺，岭南九郡尽归汉家",
            dateLabel: "元鼎五年（前112年）",
            body: "漠北战定后，南越丞相吕嘉作乱抗汉。汉武帝遣伏波将军路博德、楼船将军杨仆分道南征，岭南交趾即将并入帝国直辖版图。",
            effectSummary: "大汉挥师南下南越国，或怀柔羁縻保持和平",
            illustration: "scroll_chibi_208",
            actorSpecId: "han_133", targetSpecId: "nanyue_133",
            choices: [
                HistoricalEvents.Choice(title: "遣伏波楼船水陆平南越", subtitle: "史实 · 置南海交趾九郡", isHistorical: true, effectCode: "war:han_133:nanyue_133|assault_city:han_133:nanyue_133:番禺|morale:han_133:10"),
                HistoricalEvents.Choice(title: "册封外藩以通南海互市", subtitle: "架空 · 避免两线消耗", isHistorical: false, effectCode: "ally:han_133:nanyue_133|gold:han_133:700"),
            ],
            conditions: [.nationAlive("han_133"), .nationAlive("nanyue_133")]
        ),
        HistoricalEvents.EventSpec(
            id: "hw133_luntai_edict",
            scenarioIds: ["hanwu_133bce"],
            triggerYear: -89, triggerMonth: 6, minDay: 290,
            title: "轮台罪己诏 · 与民休息",
            headline: "汉武帝晚年反省兵戈过繁，罢轮台屯田重兴农桑",
            dateLabel: "征和四年（前89年）",
            body: "数十年征伐四夷虽铸就犯强汉者虽远必诛之千古威名，亦令海内户口耗半。一纸《轮台罪己诏》将决定帝国是休养生息迎来昭宣中兴，还是继续铁血拓边。",
            effectSummary: "大汉可选休养生息大幅提升稳定与财政，或继续铁血远征",
            illustration: "scroll_yancheng_1140",
            actorSpecId: "han_133", targetSpecId: "xiongnu_133",
            choices: [
                HistoricalEvents.Choice(title: "颁布轮台诏休养生息", subtitle: "史实 · 奠基昭宣中兴", isHistorical: true, effectCode: "stability:han_133:20|gold:han_133:1500|manpower:han_133:45000"),
                HistoricalEvents.Choice(title: "乘胜追击彻底扫清漠北", subtitle: "架空 · 毕其功于一役", isHistorical: false, effectCode: "buff:han_133:150:22:16:汉武铁血余威|morale:han_133:14"),
            ],
            conditions: [.nationAlive("han_133")]
        ),

        // MARK: - 3. 五代十国 · 燕云风云（wudai_936，5 条）
        HistoricalEvents.EventSpec(
            id: "wd936_liao_southward_944",
            scenarioIds: ["wudai_936"],
            triggerYear: 944, triggerMonth: 1, minDay: 45,
            title: "出帝称孙不称臣 · 辽军三度南侵",
            headline: "后晋石重贵拒绝向契丹称臣，耶律德光率铁骑直扑汴梁",
            dateLabel: "开运元年（944年）",
            body: "石敬瑭逝世后，嗣君石重贵改称「孙而不称臣」，彻底激怒辽太宗耶律德光。失去燕云屏障的华北平原顿失险阻，辽晋全面大战一触即发！",
            effectSummary: "辽朝对后晋开战并发动铁骑南下，中原震动",
            illustration: "scroll_yancheng_1140",
            actorSpecId: "liao_936", targetSpecId: "later_jin_936",
            choices: [
                HistoricalEvents.Choice(title: "铁骑南下问罪汴京", subtitle: "史实 · 契丹入主中原之役", isHistorical: true, effectCode: "war:liao_936:later_jin_936|buff:liao_936:120:20:14:契丹铁骑南牧"),
                HistoricalEvents.Choice(title: "稳守燕云十六州岁币羁縻", subtitle: "架空 · 巩固幽云农牧兼治", isHistorical: false, effectCode: "gold:liao_936:1000|fortify:liao_936:3"),
            ],
            conditions: [.nationAlive("liao_936"), .nationAlive("later_jin_936")]
        ),
        HistoricalEvents.EventSpec(
            id: "wd936_southern_tang_expansion",
            scenarioIds: ["wudai_936"],
            triggerYear: 943, triggerMonth: 5, minDay: 80,
            title: "南唐趁乱平闽楚",
            headline: "金陵朝廷遣师南下经略福建与湘楚，江南霸业达至极盛",
            dateLabel: "保大年间（943–951年）",
            body: "闽国与马楚陷入宗室内乱，国富民殷的南唐坐拥江淮财赋，迎来一统江南半壁的绝佳战机。",
            effectSummary: "南唐可挥师兼并闽国或巩固江淮防务",
            illustration: "scroll_chibi_208",
            actorSpecId: "southern_tang_936", targetSpecId: "min_936",
            choices: [
                HistoricalEvents.Choice(title: "挥师南平闽地扩土江南", subtitle: "史实 · 南唐极盛疆域", isHistorical: true, effectCode: "war:southern_tang_936:min_936|buff:southern_tang_936:100:16:12:金陵锐师"),
                HistoricalEvents.Choice(title: "联手吴越共谋北伐收中原", subtitle: "架空 · 江南同盟北伐", isHistorical: false, effectCode: "ally:southern_tang_936:wuyue_936|gold:southern_tang_936:700"),
            ],
            conditions: [.nationAlive("southern_tang_936"), .nationAlive("min_936")]
        ),
        HistoricalEvents.EventSpec(
            id: "wd936_zhongyuan_revival",
            scenarioIds: ["wudai_936"],
            triggerYear: 954, triggerMonth: 3, minDay: 155,
            title: "高平之战 · 中原名主整军经武",
            headline: "中原雄主亲征高平斩将立威，严整禁军开启统一大业",
            dateLabel: "显德元年（954年）",
            body: "经历契丹北返与政局更迭后，中原英主亲临前阵扭转战局、整编殿前精锐禁军，提出「十年开拓天下，十年养百姓，十年致太平」的宏伟国策。",
            effectSummary: "中原朝廷军纪焕然一新，战力、稳定与国力大增",
            illustration: "scroll_guandu_200",
            actorSpecId: "later_jin_936", targetSpecId: "southern_tang_936",
            choices: [
                HistoricalEvents.Choice(title: "整编精锐禁军先南后北", subtitle: "史实 · 柴荣式宏图霸业", isHistorical: true, effectCode: "buff:later_jin_936:150:22:14:殿前精锐禁军|stability:later_jin_936:16|gold:later_jin_936:900"),
                HistoricalEvents.Choice(title: "直指幽云力争收复燕京", subtitle: "豪赌 · 先北伐后南征", isHistorical: false, effectCode: "war:later_jin_936:liao_936|assault_city:later_jin_936:liao_936:燕京"),
            ],
            conditions: [.nationAlive("later_jin_936")]
        ),
        HistoricalEvents.EventSpec(
            id: "wd936_huainan_campaign",
            scenarioIds: ["wudai_936"],
            triggerYear: 956, triggerMonth: 11, minDay: 215,
            title: "三征淮南 · 划江而治",
            headline: "中原大军南破寿州扬州，南唐江北屏障岌岌可危",
            dateLabel: "显德三年（956年）",
            body: "中原王朝三度亲征淮南，水陆并进直抵长江北岸。若南唐失守淮南十四州，江南王朝便从此失去北伐纵深。",
            effectSummary: "中原王朝向南唐发起淮南决战",
            illustration: "scroll_chibi_208",
            actorSpecId: "later_jin_936", targetSpecId: "southern_tang_936",
            choices: [
                HistoricalEvents.Choice(title: "三征淮南饮马长江", subtitle: "史实 · 奠定一统天下之势", isHistorical: true, effectCode: "war:later_jin_936:southern_tang_936|assault_city:later_jin_936:southern_tang_936:扬州|morale:later_jin_936:14"),
                HistoricalEvents.Choice(title: "议和通商休兵养民", subtitle: "架空 · 南北分治", isHistorical: false, effectCode: "peace:later_jin_936:southern_tang_936|gold:later_jin_936:800"),
            ],
            requiresEvent: "wd936_zhongyuan_revival",
            conditions: [.nationAlive("later_jin_936"), .nationAlive("southern_tang_936")]
        ),
        HistoricalEvents.EventSpec(
            id: "wd936_wuyue_peace_policy",
            scenarioIds: ["wudai_936"],
            triggerYear: 950, triggerMonth: 7, minDay: 120,
            title: "钱氏家训 · 保境安民",
            headline: "吴越兴修捍海石塘与西湖水利，两浙仓廪充实免遭兵燹",
            dateLabel: "十国中叶",
            body: "钱氏吴越国秉承「善事中国，保境安民」祖训，兴修钱塘海塘、疏浚太湖水网，在五代乱世中守住江南最富庶的一方净土。",
            effectSummary: "吴越稳定、国库与城防大幅提升",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "wuyue_936", targetSpecId: "later_jin_936",
            choices: [
                HistoricalEvents.Choice(title: "疏浚海塘充盈两浙财赋", subtitle: "史实 · 钱氏富庶安邦", isHistorical: true, effectCode: "gold:wuyue_936:1000|stability:wuyue_936:16|fortify:wuyue_936:3"),
                HistoricalEvents.Choice(title: "联合中原夹击南唐", subtitle: "策略 · 借势扩张太湖西岸", isHistorical: false, effectCode: "ally:wuyue_936:later_jin_936|war:wuyue_936:southern_tang_936"),
            ],
            conditions: [.nationAlive("wuyue_936")]
        ),

        // MARK: - 4. 鸦片战争 · 千年变局（opium_1840，5 条）
        HistoricalEvents.EventSpec(
            id: "op1840_humen_defense",
            scenarioIds: ["opium_1840"],
            triggerYear: 1840, triggerMonth: 8, minDay: 18,
            title: "虎门炮台与三元里抗英",
            headline: "珠江口战火熊熊，关天培血战虎门、粤东民众奋起御侮",
            dateLabel: "道光二十年（1840年）",
            body: "英军舰队封锁珠江口并猛攻虎门炮台。水师提督关天培誓与炮台共存亡，广州郊外三元里乡民揭竿抗击入侵，清廷必须抉择固守海防还是妥协换和。",
            effectSummary: "清朝获得珠江防务韧性与士气激励；英军面临持久海陆消耗",
            illustration: "scroll_pearl_harbor_1941",
            actorSpecId: "qing_1840", targetSpecId: "uk_1840",
            choices: [
                HistoricalEvents.Choice(title: "重兵增援虎门死守岭南", subtitle: "抗战 · 激励军民固守广州", isHistorical: true, effectCode: "fortify:qing_1840:4|morale:qing_1840:14|manpower:qing_1840:30000"),
                HistoricalEvents.Choice(title: "严禁海口并购置西洋火炮", subtitle: "改革 · 师夷长技自强", isHistorical: false, effectCode: "ic:qing_1840:16|buff:qing_1840:120:14:10:仿造西洋新炮"),
            ],
            conditions: [.atWar("uk_1840", "qing_1840")]
        ),
        HistoricalEvents.EventSpec(
            id: "op1840_yangtze_expedition",
            scenarioIds: ["opium_1840"],
            triggerYear: 1841, triggerMonth: 10, minDay: 85,
            title: "英舰北犯定海与长江口",
            headline: "蒸汽武装铁壳舰溯江直逼镇江南京，漕运大动脉受阻",
            dateLabel: "道光二十一至二十二年",
            body: "英军凭借蒸汽明轮战舰与后装线膛步枪优势，绕开陆路重兵直插定海、吴淞与镇江，意图切断大运河漕运逼迫清廷城下之盟。",
            effectSummary: "英军对南京发动突击；清朝若守住江南则可扭转败局",
            illustration: "scroll_midway_1942",
            actorSpecId: "uk_1840", targetSpecId: "qing_1840",
            choices: [
                HistoricalEvents.Choice(title: "蒸汽舰队溯江直逼南京", subtitle: "史实 · 切断运河迫签和约", isHistorical: true, effectCode: "assault_city:uk_1840:qing_1840:南京|buff:uk_1840:120:18:14:蒸汽舰队制海"),
                HistoricalEvents.Choice(title: "巩固香港与东南商埠", subtitle: "稳健 · 巩固远东海权据点", isHistorical: false, effectCode: "gold:uk_1840:1000|fortify:uk_1840:3"),
            ],
            requiresEvent: "op1840_humen_defense",
            conditions: [.atWar("uk_1840", "qing_1840")]
        ),
        HistoricalEvents.EventSpec(
            id: "op1840_treaty_of_nanjing",
            scenarioIds: ["opium_1840"],
            triggerYear: 1842, triggerMonth: 8, minDay: 145,
            title: "江宁议和或抗战到底",
            headline: "英舰兵临下关江面，清廷面临五口通商与变法自强的历史抉择",
            dateLabel: "道光二十二年八月",
            body: "若英军已实质攻占南京/上海/广州等东南重镇或占领清朝东南沿海，清廷将面临签订《南京条约》停战或发愤图强血战到底的抉择。",
            effectSummary: "清英可缔结停战和约，或激起清廷提前自强变法",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "qing_1840", targetSpecId: "uk_1840",
            choices: [
                HistoricalEvents.Choice(title: "含辱签和并开眼看世界", subtitle: "史实 · 停战并启动近代化反思", isHistorical: true, effectCode: "peace:uk_1840:qing_1840|ic:qing_1840:20|stability:qing_1840:-6"),
                HistoricalEvents.Choice(title: "迁都内地号召天下血战到底", subtitle: "架空 · 拒签不平等条约", isHistorical: false, effectCode: "spirit:qing_1840:spirit_fortress_homeland:240|manpower:qing_1840:50000|morale:qing_1840:15"),
            ],
            requiresEvent: "op1840_yangtze_expedition",
            conditions: [.atWar("uk_1840", "qing_1840"), .anyOf([.controlsCity(specId: "uk_1840", keywords: ["南京", "上海", "广州"], minMatches: 2), .occupiedRatio(attackerSpec: "uk_1840", victimSpec: "qing_1840", minRatio: 0.14)])]
        ),
        HistoricalEvents.EventSpec(
            id: "op1840_tokugawa_black_ships_warning",
            scenarioIds: ["opium_1840"],
            triggerYear: 1842, triggerMonth: 6, minDay: 110,
            title: "《海国图志》传东瀛 · 幕府海防警醒",
            headline: "清英战报经长崎传入江户，德川幕府废除异国船打拂令",
            dateLabel: "天保十三年（1842年）",
            body: "大清在坚船利炮下受挫的消息震惊日本朝野，萨摩、长州与幕府改革派纷纷研读《海国图志》、试铸反射炉洋炮，为明治开国埋下伏笔。",
            effectSummary: "江户幕府工业实力与军事改革提前启动",
            illustration: "scroll_sekigahara_1600",
            actorSpecId: "tokugawa_1840", targetSpecId: "uk_1840",
            choices: [
                HistoricalEvents.Choice(title: "广设反射炉兴办洋学海防", subtitle: "史实 · 提前蓄积维新底气", isHistorical: true, effectCode: "ic:tokugawa_1840:22|gold:tokugawa_1840:700|fortify:tokugawa_1840:3"),
                HistoricalEvents.Choice(title: "坚持攘夷锁国整备武士", subtitle: "保守 · 稳固幕府国内威信", isHistorical: false, effectCode: "stability:tokugawa_1840:14|morale:tokugawa_1840:12"),
            ],
            conditions: [.nationAlive("tokugawa_1840")]
        ),
        HistoricalEvents.EventSpec(
            id: "op1840_russia_amur_pressure",
            scenarioIds: ["opium_1840"],
            triggerYear: 1847, triggerMonth: 9, minDay: 220,
            title: "穆拉维约夫经略黑龙江",
            headline: "俄罗斯帝国加紧东进西伯利亚与太平洋不冻港",
            dateLabel: "1847年秋",
            body: "沙俄东西伯利亚总督穆拉维约夫大举向黑龙江流域移民筑垒，窥伺外东北与太平洋出海口，东北边疆危机四伏。",
            effectSummary: "俄罗斯帝国增强远东部署；大清可紧急增兵关外",
            illustration: "scroll_tannenberg_1914",
            actorSpecId: "russia_1840", targetSpecId: "qing_1840",
            choices: [
                HistoricalEvents.Choice(title: "武装移民强化黑龙江要塞", subtitle: "史实 · 沙俄远东扩张", isHistorical: true, effectCode: "fortify:russia_1840:3|gold:russia_1840:800|manpower:russia_1840:25000"),
                HistoricalEvents.Choice(title: "趁清廷南顾挥师叩关东北", subtitle: "架空 · 提前引爆中俄边战", isHistorical: false, effectCode: "war:russia_1840:qing_1840|buff:russia_1840:100:16:12:哥萨克远东铁骑"),
            ],
            conditions: [.nationAlive("russia_1840"), .nationAlive("qing_1840")]
        ),

        // MARK: - 5. 甲午风云 · 黄海决战（jiawu_1894，5 条）
        HistoricalEvents.EventSpec(
            id: "jw1894_yellow_sea_battle",
            scenarioIds: ["jiawu_1894"],
            triggerYear: 1894, triggerMonth: 9, minDay: 22,
            title: "黄海大东沟海战 · 致远舰撞敌",
            headline: "定远、镇远铁甲舰力战联合舰队，邓世昌驾致远舰誓死冲锋",
            dateLabel: "1894年9月17日",
            body: "中日近代主力铁甲舰队在大东沟海域展开五小时惊天炮战。北洋水师巨炮厚甲却苦于弹药失配，联合舰队凭速射炮与高航速环绕猛攻，黄海制海权悬于一线。",
            effectSummary: "中日海陆主力全面交锋，双方可择定激进决战或保船固守",
            illustration: "scroll_midway_1942",
            actorSpecId: "qing_1894", targetSpecId: "japan_1894",
            choices: [
                HistoricalEvents.Choice(title: "破釜沉舟全力补足开花弹决战黄海", subtitle: "逆转 · 提振北洋水师战魂", isHistorical: false, effectCode: "buff:qing_1894:140:18:14:北洋铁甲血战|morale:qing_1894:16|gold:qing_1894:-400"),
                HistoricalEvents.Choice(title: "收拢铁甲舰队退保旅顺威海", subtitle: "史实 · 退守海防要塞", isHistorical: true, effectCode: "fortify:qing_1894:3|buff:japan_1894:120:18:14:黄海制海权"),
            ],
            conditions: [.atWar("japan_1894", "qing_1894")]
        ),
        HistoricalEvents.EventSpec(
            id: "jw1894_pyongyang_yalu_front",
            scenarioIds: ["jiawu_1894"],
            triggerYear: 1894, triggerMonth: 10, minDay: 55,
            title: "平壤失守与鸭绿江防线危机",
            headline: "日军越过朝鲜半岛北上鸭绿江，辽东门户告急",
            dateLabel: "1894年秋",
            body: "若日军夺取平壤或逼近辽东，清军鸭绿江防线与旅顺船坞将直面日军陆海夹击，关外奉天与渤海湾同时拉响警报。",
            effectSummary: "日军直扑旅顺；清朝紧急征调湘淮毅军驰援辽东",
            illustration: "scroll_tannenberg_1914",
            actorSpecId: "japan_1894", targetSpecId: "qing_1894",
            choices: [
                HistoricalEvents.Choice(title: "陆海夹击直取旅顺军港", subtitle: "史实 · 截断渤海北门", isHistorical: true, effectCode: "assault_city:japan_1894:qing_1894:旅顺|morale:japan_1894:12"),
                HistoricalEvents.Choice(title: "稳固朝鲜半岛后勤补给线", subtitle: "稳健 · 巩固朝鲜兵站", isHistorical: false, effectCode: "gold:japan_1894:700|manpower:japan_1894:22000"),
            ],
            requiresEvent: "jw1894_yellow_sea_battle",
            conditions: [.atWar("japan_1894", "qing_1894"), .anyOf([.controlsCity(specId: "japan_1894", keywords: ["平壤", "汉城"], minMatches: 1), .occupiedRatio(attackerSpec: "japan_1894", victimSpec: "qing_1894", minRatio: 0.06)])]
        ),
        HistoricalEvents.EventSpec(
            id: "jw1894_weihaiwei_last_stand",
            scenarioIds: ["jiawu_1894"],
            triggerYear: 1895, triggerMonth: 2, minDay: 115,
            title: "威海卫刘公岛血战",
            headline: "丁汝昌固守刘公岛拒绝劝降，北洋残舰绝境搏命",
            dateLabel: "1895年2月",
            body: "日军登临山东荣成从陆路抄袭威海卫炮台，刘公岛孤悬海外。若清军守住山东半岛则北洋尚可图存，一旦失守则京津门户彻底洞开。",
            effectSummary: "山东半岛与威海卫陷入决定国运的生死攻防",
            illustration: "scroll_pearl_harbor_1941",
            actorSpecId: "qing_1894", targetSpecId: "japan_1894",
            choices: [
                HistoricalEvents.Choice(title: "调集华北重兵星夜解围威海", subtitle: "逆转 · 死保北洋命脉", isHistorical: false, effectCode: "fortify:qing_1894:4|manpower:qing_1894:40000|buff:qing_1894:100:16:12:山东勤王之师"),
                HistoricalEvents.Choice(title: "力保京畿防线准备春帆楼谈判", subtitle: "史实 · 收缩保卫京津", isHistorical: true, effectCode: "fortify:qing_1894:2|morale:qing_1894:-8|morale:japan_1894:10"),
            ],
            requiresEvent: "jw1894_pyongyang_yalu_front",
            conditions: [.atWar("japan_1894", "qing_1894"), .anyOf([.controlsCity(specId: "japan_1894", keywords: ["旅顺", "威海卫", "奉天"], minMatches: 1), .occupiedRatio(attackerSpec: "japan_1894", victimSpec: "qing_1894", minRatio: 0.12)])]
        ),
        HistoricalEvents.EventSpec(
            id: "jw1894_triple_intervention",
            scenarioIds: ["jiawu_1894"],
            triggerYear: 1895, triggerMonth: 4, minDay: 170,
            title: "三国干涉还辽",
            headline: "俄法德联合照会东京，施压日本吐出辽东半岛",
            dateLabel: "1895年4月",
            body: "俄罗斯帝国绝不容忍日本独占辽东旅顺威胁海参崴，联合法兰西第三共和国向日本发出最后通牒。远东列强博弈由此转入瓜分与俄日争霸新阶段。",
            effectSummary: "沙俄威慑日本；日本可选择忍辱还辽或硬撼俄国",
            illustration: "scroll_marne_1914",
            actorSpecId: "russia_1894", targetSpecId: "japan_1894",
            choices: [
                HistoricalEvents.Choice(title: "联合法德施压迫日还辽", subtitle: "史实 · 俄国夺取东北主导权", isHistorical: true, effectCode: "gold:russia_1894:900|stability:russia_1894:12|morale:japan_1894:-8"),
                HistoricalEvents.Choice(title: "直接出兵南满武力驱逐日军", subtitle: "架空 · 俄日战争提前十年爆发", isHistorical: false, effectCode: "war:russia_1894:japan_1894|ally:russia_1894:qing_1894"),
            ],
            requiresEvent: "jw1894_weihaiwei_last_stand",
            conditions: [.nationAlive("russia_1894"), .nationAlive("japan_1894")]
        ),
        HistoricalEvents.EventSpec(
            id: "jw1894_wuxu_modernization",
            scenarioIds: ["jiawu_1894"],
            triggerYear: 1896, triggerMonth: 6, minDay: 240,
            title: "公车上书 · 变法图强",
            headline: "甲午巨创震醒华夏士林，兴学练兵与实业救国浪潮澎湃",
            dateLabel: "1895–1898年",
            body: "战火震撼举国上下，编练新军、兴办铁路矿务与设立新式学堂成为朝野共识，帝国迎来最后一次彻底近代化自救窗口。",
            effectSummary: "大清工业、军制与稳定迎来强力改革加成",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "qing_1894", targetSpecId: "japan_1894",
            choices: [
                HistoricalEvents.Choice(title: "铁腕推行新政重练近代陆海军", subtitle: "变法 · 工业与军力跃升", isHistorical: true, effectCode: "ic:qing_1894:32|buff:qing_1894:160:18:14:近代新军成军|stability:qing_1894:10"),
                HistoricalEvents.Choice(title: "联俄制日稳步经营铁路财赋", subtitle: "外交 · 借外援缓和海防", isHistorical: false, effectCode: "ally:qing_1894:russia_1894|gold:qing_1894:1200"),
            ],
            conditions: [.nationAlive("qing_1894")]
        ),

        // MARK: - 6. 北伐中原 · 龙战于野（beifa_1927，5 条）
        HistoricalEvents.EventSpec(
            id: "bf1927_longtan_decisive_battle",
            scenarioIds: ["beifa_1927"],
            triggerYear: 1927, triggerMonth: 8, minDay: 20,
            title: "龙潭血战 · 南京保卫战",
            headline: "直鲁与联军偷渡长江直逼紫金山，国府精锐六昼夜血战死守首都",
            dateLabel: "1927年8月",
            body: "北方军阀趁宁汉政争之际大举偷渡长江奇袭龙潭，南京危在旦夕。第一、第七军星夜回援浴血反攻，奠定江南政局稳固根基。",
            effectSummary: "国民政府守军士气高涨并夺回津浦线主动权",
            illustration: "scroll_changping_260bce",
            actorSpecId: "nra_1927", targetSpecId: "zhilu_1927",
            choices: [
                HistoricalEvents.Choice(title: "调集桂系与主力血战龙潭反推徐州", subtitle: "史实 · 巩固江南挥师北上", isHistorical: true, effectCode: "buff:nra_1927:120:18:14:龙潭大捷威势|assault_city:nra_1927:zhilu_1927:徐州"),
                HistoricalEvents.Choice(title: "固守长江天险先清内耗", subtitle: "稳健 · 巩固财政与稳定", isHistorical: false, effectCode: "stability:nra_1927:14|gold:nra_1927:800"),
            ],
            conditions: [.atWar("nra_1927", "zhilu_1927")]
        ),
        HistoricalEvents.EventSpec(
            id: "bf1927_shanxi_joins_north_expedition",
            scenarioIds: ["beifa_1927"],
            triggerYear: 1927, triggerMonth: 10, minDay: 65,
            title: "晋绥易帜 · 阎锡山加入北伐",
            headline: "太原高悬青天白日旗，晋绥军东出娘子关侧击京汉线",
            dateLabel: "1927年秋",
            body: "审时度势的阎锡山见北伐大势已成，决定出兵娘子关与大同侧击奉系侧背，北方战场瞬间由单线对峙变为三面合围。",
            effectSummary: "晋绥政权可结盟国民政府北伐奉系，或继续坐山观虎斗",
            illustration: "scroll_guandu_200",
            actorSpecId: "shanxi_1927", targetSpecId: "fengtian_1927",
            choices: [
                HistoricalEvents.Choice(title: "易帜加盟北伐出兵石家庄", subtitle: "史实 · 晋军出关侧击奉系", isHistorical: true, effectCode: "ally:shanxi_1927:nra_1927|war:shanxi_1927:fengtian_1927|morale:shanxi_1927:12"),
                HistoricalEvents.Choice(title: "保境安民严守三晋门户", subtitle: "架空 · 静观中原胜负", isHistorical: false, effectCode: "fortify:shanxi_1927:4|gold:shanxi_1927:800|stability:shanxi_1927:12"),
            ],
            conditions: [.nationAlive("shanxi_1927"), .nationAlive("fengtian_1927"), .nationAlive("nra_1927")]
        ),
        HistoricalEvents.EventSpec(
            id: "bf1927_second_north_expedition",
            scenarioIds: ["beifa_1927"],
            triggerYear: 1928, triggerMonth: 4, minDay: 120,
            title: "四大集团军二次北伐 · 会师京津",
            headline: "津浦、京汉、正太三路齐发，百万大军合围华北平原",
            dateLabel: "1928年春",
            body: "国民政府协同西北冯玉祥、晋绥阎锡山与桂系李宗仁四路总攻，济南、保定、京津一线全面告急。",
            effectSummary: "北伐各集团军士气与机动飙升，直指北京天津",
            illustration: "scroll_marne_1914",
            actorSpecId: "nra_1927", targetSpecId: "fengtian_1927",
            choices: [
                HistoricalEvents.Choice(title: "四路合围直取京津", subtitle: "史实 · 终结北洋割据", isHistorical: true, effectCode: "assault_city:nra_1927:fengtian_1927:北京|buff:nra_1927:120:18:16:二次北伐铁流"),
                HistoricalEvents.Choice(title: "先定山东巩固津浦粮道", subtitle: "稳健 · 步步为营推进", isHistorical: false, effectCode: "gold:nra_1927:900|manpower:nra_1927:30000"),
            ],
            requiresEvent: "bf1927_longtan_decisive_battle",
            conditions: [.atWar("nra_1927", "fengtian_1927")]
        ),
        HistoricalEvents.EventSpec(
            id: "bf1927_northeast_flag_replacement",
            scenarioIds: ["beifa_1927"],
            triggerYear: 1928, triggerMonth: 12, minDay: 190,
            title: "东北易帜 · 形式统一",
            headline: "皇姑屯事变后少帅顶住日方威逼，宣布东北服从国民政府",
            dateLabel: "1928年12月29日",
            body: "当北伐军已克复京津或重创安国军主力，关外面临日本拉拢分裂的危局。和平易帜将令民国达成形式统一，或选择关外割据继续南北对峙。",
            effectSummary: "安国军与国民政府停战缔盟，或孤注一掷坚守关外",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "fengtian_1927", targetSpecId: "nra_1927",
            choices: [
                HistoricalEvents.Choice(title: "顶住外压宣布东北易帜", subtitle: "史实 · 停战归附共御外侮", isHistorical: true, effectCode: "peace:fengtian_1927:nra_1927|ally:fengtian_1927:nra_1927|stability:nra_1927:16|stability:fengtian_1927:14"),
                HistoricalEvents.Choice(title: "固守山海关维持东北割据", subtitle: "架空 · 关内外长期对峙", isHistorical: false, effectCode: "fortify:fengtian_1927:4|buff:fengtian_1927:120:16:10:东北兵工厂动员"),
            ],
            requiresEvent: "bf1927_second_north_expedition",
            conditions: [.nationAlive("fengtian_1927"), .anyOf([.controlsCity(specId: "nra_1927", keywords: ["北京", "北平", "天津", "济南"], minMatches: 1), .occupiedRatio(attackerSpec: "nra_1927", victimSpec: "fengtian_1927", minRatio: 0.16)])]
        ),
        HistoricalEvents.EventSpec(
            id: "bf1927_central_plains_rivalry",
            scenarioIds: ["beifa_1927"],
            triggerYear: 1930, triggerMonth: 5, minDay: 270,
            title: "编遣风波 · 中原大战危机",
            headline: "裁军编遣触动各系命脉，西北晋桂酝酿中原总决战",
            dateLabel: "1930年夏",
            body: "北伐告一段落后，中央集权编遣与地方实力派矛盾激化。能否和平协商化解干戈，还是在中原铁道线爆发百万大军混战，将决定国家元气。",
            effectSummary: "可选和平协商休养生息，或引爆民国规模最大的中原大战",
            illustration: "scroll_tannenberg_1914",
            actorSpecId: "guominjun_1927", targetSpecId: "nra_1927",
            choices: [
                HistoricalEvents.Choice(title: "联合晋桂反蒋引爆中原大战", subtitle: "史实 · 百万大军中原激战", isHistorical: true, effectCode: "war:guominjun_1927:nra_1927|ally:guominjun_1927:shanxi_1927|buff:guominjun_1927:120:16:12:西北大刀铁军"),
                HistoricalEvents.Choice(title: "和平妥协共保国防工业", subtitle: "架空 · 避免内耗蓄力抗日", isHistorical: false, effectCode: "stability:nra_1927:15|stability:guominjun_1927:15|ic:nra_1927:20"),
            ],
            conditions: [.nationAlive("guominjun_1927"), .nationAlive("nra_1927")]
        ),

        // MARK: - 7. 解放战争 · 决战中原（liberation_1946，5 条）
        HistoricalEvents.EventSpec(
            id: "lb1946_menglianggu_victory",
            scenarioIds: ["liberation_1946"],
            triggerYear: 1947, triggerMonth: 5, minDay: 45,
            title: "孟良崮大捷 · 粉碎重点进攻",
            headline: "华东野战军百万军中取上将首级，扭转华东战局天平",
            dateLabel: "1947年5月",
            body: "解放军坚持集中优势兵力各个歼灭敌人的运动战方针，在沂蒙山区合围歼灭国军王牌整编第七十四师，彻底打破重点进攻部署。",
            effectSummary: "解放区战力与士气飙升，国府主力锋芒受挫",
            illustration: "scroll_changping_260bce",
            actorSpecId: "cpc_1946", targetSpecId: "roc_1946",
            choices: [
                HistoricalEvents.Choice(title: "集中优势兵力运动歼敌", subtitle: "史实 · 粉碎重点进攻", isHistorical: true, effectCode: "buff:cpc_1946:140:20:16:华野运动歼灭战|morale:cpc_1946:16|morale:roc_1946:-10"),
                HistoricalEvents.Choice(title: "稳固山东与东北土改后方", subtitle: "稳健 · 大幅扩充兵源粮秣", isHistorical: false, effectCode: "manpower:cpc_1946:60000|stability:cpc_1946:14"),
            ],
            conditions: [.atWar("roc_1946", "cpc_1946")]
        ),
        HistoricalEvents.EventSpec(
            id: "lb1946_dabie_mountains_leap",
            scenarioIds: ["liberation_1946"],
            triggerYear: 1947, triggerMonth: 8, minDay: 95,
            title: "千里跃进大别山 · 战略反攻序幕",
            headline: "晋冀鲁豫野战军强渡黄河直插江淮腹心，威逼武汉南京",
            dateLabel: "1947年夏秋",
            body: "人民解放军果断实施外线出击，如一把尖刀插进国民政府统治腹地大别山，将战火全面引向国统区，全国战局由战略防御正式转入战略进攻！",
            effectSummary: "解放军机动突击能力跃升，全国战场全面转守为攻",
            illustration: "scroll_austerlitz_1805",
            actorSpecId: "cpc_1946", targetSpecId: "roc_1946",
            choices: [
                HistoricalEvents.Choice(title: "千里跃进大别山直插江淮", subtitle: "史实 · 揭开战略进攻大幕", isHistorical: true, effectCode: "buff:cpc_1946:150:20:18:千里跃进大别山|assault_city:cpc_1946:roc_1946:徐州"),
                HistoricalEvents.Choice(title: "先在华北东北积聚绝对兵力", subtitle: "稳健 · 强化重炮与后勤", isHistorical: false, effectCode: "ic:cpc_1946:24|gold:cpc_1946:1000"),
            ],
            requiresEvent: "lb1946_menglianggu_victory",
            conditions: [.atWar("roc_1946", "cpc_1946")]
        ),
        HistoricalEvents.EventSpec(
            id: "lb1946_liaoshen_campaign",
            scenarioIds: ["liberation_1946"],
            triggerYear: 1948, triggerMonth: 9, minDay: 155,
            title: "辽沈战役 · 关门打狗决战锦州",
            headline: "东北野战军奇袭锦州截断北宁线，长春沈阳守军尽入铁网",
            dateLabel: "1948年秋",
            body: "东北解放区依托完整工业基地与百万野战军，果断南下攻克咽喉锦州，形成「关门打狗」之势，东北全境解放指日可待。",
            effectSummary: "解放军直扑沈阳并获得东北重工业爆发加成",
            illustration: "scroll_tannenberg_1914",
            actorSpecId: "cpc_1946", targetSpecId: "roc_1946",
            choices: [
                HistoricalEvents.Choice(title: "先克锦州关门打狗定辽沈", subtitle: "史实 · 解放东北重工基地", isHistorical: true, effectCode: "assault_city:cpc_1946:roc_1946:沈阳|ic:cpc_1946:35|morale:cpc_1946:16"),
                HistoricalEvents.Choice(title: "稳步围困长春沈阳步步推进", subtitle: "稳健 · 减少伤亡稳收关外", isHistorical: false, effectCode: "manpower:cpc_1946:50000|gold:cpc_1946:1200"),
            ],
            requiresEvent: "lb1946_dabie_mountains_leap",
            conditions: [.atWar("roc_1946", "cpc_1946"), .anyOf([.controlsCity(specId: "cpc_1946", keywords: ["哈尔滨", "齐齐哈尔", "长春", "沈阳"], minMatches: 1), .occupiedRatio(attackerSpec: "cpc_1946", victimSpec: "roc_1946", minRatio: 0.14)])]
        ),
        HistoricalEvents.EventSpec(
            id: "lb1946_huaihai_pingjin_campaigns",
            scenarioIds: ["liberation_1946"],
            triggerYear: 1948, triggerMonth: 11, minDay: 210,
            title: "淮海平津决战 · 支前小推车洪流",
            headline: "六十万对八十万的中原大决战打响，五百余万支前民工汇成钢铁补给线",
            dateLabel: "1948年冬",
            body: "华东与中原两大野战军会师徐州外围，同时东北大军秘密入关分割包围平津。若解放军已夺取沈阳/石家庄或深入华北中原，三大战役总决战将彻底决定中国命运。",
            effectSummary: "解放军全线总攻，国府防线面临决定性崩溃考验",
            illustration: "scroll_stalingrad_1942",
            actorSpecId: "cpc_1946", targetSpecId: "roc_1946",
            choices: [
                HistoricalEvents.Choice(title: "淮海平津同步合围决胜中原", subtitle: "史实 · 三大战役锁定胜局", isHistorical: true, effectCode: "assault_city:cpc_1946:roc_1946:北平|buff:cpc_1946:160:24:18:三大战役铁流|morale:roc_1946:-15"),
                HistoricalEvents.Choice(title: "和平谈判促成北平绥远起义", subtitle: "智取 · 保存古都并增稳定", isHistorical: false, effectCode: "stability:cpc_1946:18|gold:cpc_1946:1400|morale:cpc_1946:12"),
            ],
            requiresEvent: "lb1946_liaoshen_campaign",
            conditions: [.atWar("roc_1946", "cpc_1946"), .anyOf([.controlsCity(specId: "cpc_1946", keywords: ["沈阳", "徐州", "北平", "石家庄"], minMatches: 2), .occupiedRatio(attackerSpec: "cpc_1946", victimSpec: "roc_1946", minRatio: 0.28)])]
        ),
        HistoricalEvents.EventSpec(
            id: "lb1946_yangtze_crossing_1949",
            scenarioIds: ["liberation_1946"],
            triggerYear: 1949, triggerMonth: 4, minDay: 270,
            title: "百万雄师过大江 · 钟山风雨",
            headline: "千里江防一夜突破，红旗插上南京总统府与十里洋场",
            dateLabel: "1949年4月",
            body: "当北方与中原战局已定，百万大军在西起湖口、东至江阴的千里江面上万船齐发。渡过天堑长江后，改天换地的新纪元即将在东方升起！",
            effectSummary: "解放军强渡长江直取南京并宣告改号建国",
            illustration: "scroll_normandy_1944",
            actorSpecId: "cpc_1946", targetSpecId: "roc_1946",
            choices: [
                HistoricalEvents.Choice(title: "宜将剩勇追穷寇·强渡长江克南京", subtitle: "史实 · 百万雄师定鼎神州", isHistorical: true, effectCode: "assault_city:cpc_1946:roc_1946:南京|rename:cpc_1946:中华人民共和国|stability:cpc_1946:20|morale:cpc_1946:20"),
                HistoricalEvents.Choice(title: "先整顿北方工业再稳步南下", subtitle: "稳健 · 巩固后方工业经济", isHistorical: false, effectCode: "ic:cpc_1946:30|gold:cpc_1946:1500"),
            ],
            requiresEvent: "lb1946_huaihai_pingjin_campaigns",
            conditions: [.atWar("roc_1946", "cpc_1946"), .anyOf([.controlsCity(specId: "cpc_1946", keywords: ["北平", "徐州", "南京"], minMatches: 1), .occupiedRatio(attackerSpec: "cpc_1946", victimSpec: "roc_1946", minRatio: 0.42)])]
        ),

        // MARK: - 8. 古巴导弹危机 · 十三日悬崖（cuban_1962，5 条）
        HistoricalEvents.EventSpec(
            id: "cb1962_quarantine_blockade",
            scenarioIds: ["cuban_1962"],
            triggerYear: 1962, triggerMonth: 10, minDay: 12,
            title: "加勒比海「隔离」封锁令",
            headline: "肯尼迪发表电视讲话，美国大西洋舰队封锁古巴海域，DEFCON 2 警报拉响",
            dateLabel: "1962年10月22日",
            body: "U-2侦察机证实苏联正在古巴部署 R-12 中程核导弹。白宫执委会激烈交锋：采取严密海上隔离外交施压，还是立即空袭登岛引发第三次世界大战？",
            effectSummary: "美国可选择海上隔离外交博弈，或孤注一掷对古巴动武",
            illustration: "scroll_midway_1942",
            actorSpecId: "usa_1962", targetSpecId: "cuba_1962",
            choices: [
                HistoricalEvents.Choice(title: "宣布海上隔离并与莫斯科紧急密谈", subtitle: "史实 · 强硬施压留外交退路", isHistorical: true, effectCode: "stability:usa_1962:10|buff:usa_1962:120:16:14:加勒比海封锁舰队|gold:usa_1962:800"),
                HistoricalEvents.Choice(title: "立即实施全面空袭与登陆古巴！", subtitle: "架空 · 引爆美苏核冷战热化", isHistorical: false, effectCode: "war:usa_1962:cuba_1962|war:usa_1962:ussr_1962|morale:usa_1962:12"),
            ],
            conditions: [.nationAlive("usa_1962"), .nationAlive("cuba_1962"), .nationAlive("ussr_1962")]
        ),
        HistoricalEvents.EventSpec(
            id: "cb1962_black_saturday_deal",
            scenarioIds: ["cuban_1962"],
            triggerYear: 1962, triggerMonth: 10, minDay: 45,
            title: "黑色星期六 · 美苏热线秘密交易",
            headline: "导弹危机滑向核深渊之际，美苏密商以土耳其朱庇特导弹换取古巴撤弹",
            dateLabel: "1962年10月27日",
            body: "一架 U-2 在古巴上空被击落，核战仅差一指之遥。赫鲁晓夫与肯尼迪在最后关头面临抉择：秘密互撤古巴与土耳其导弹并架设美苏直通热线，还是彻底决裂走向全面战争？",
            effectSummary: "美苏可选理性降温停火并获稳定红利，或令冷战彻底热化",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "ussr_1962", targetSpecId: "usa_1962",
            choices: [
                HistoricalEvents.Choice(title: "达成撤弹密约架设美苏红色热线", subtitle: "史实 · 悬崖勒马避免核浩劫", isHistorical: true, effectCode: "peace:ussr_1962:usa_1962|peace:usa_1962:cuba_1962|stability:ussr_1962:14|stability:usa_1962:14"),
                HistoricalEvents.Choice(title: "强行冲破封锁线与北约决战欧陆！", subtitle: "架空 · 铁幕全面开战", isHistorical: false, effectCode: "war:ussr_1962:usa_1962|war:ussr_1962:wger_1962|buff:ussr_1962:140:20:14:华约钢铁洪流"),
            ],
            requiresEvent: "cb1962_quarantine_blockade",
            conditions: [.nationAlive("ussr_1962"), .nationAlive("usa_1962")]
        ),
        HistoricalEvents.EventSpec(
            id: "cb1962_sino_indian_border",
            scenarioIds: ["cuban_1962"],
            triggerYear: 1962, triggerMonth: 10, minDay: 30,
            title: "喜马拉雅烽火 · 中印边境自卫反击",
            headline: "世界目光紧盯加勒比海之际，高原东段与西段防线骤然打响",
            dateLabel: "1962年10月20日",
            body: "面对印军在麦克马洪线与阿克赛钦不断推行的「前进政策」，中国边防部队在海拔四千余米雪域高原展开凌厉反击，速战速决后主动后撤以求边境长久安宁。",
            effectSummary: "中国可选发动高原自卫反击或外交威慑守土",
            illustration: "scroll_stalingrad_1942",
            actorSpecId: "prc_1962", targetSpecId: "india_1962",
            choices: [
                HistoricalEvents.Choice(title: "雪域闪电自卫反击打出数十年和平", subtitle: "史实 · 高原精兵神速克敌", isHistorical: true, effectCode: "war:prc_1962:india_1962|buff:prc_1962:100:22:16:雪域雄师|morale:prc_1962:16"),
                HistoricalEvents.Choice(title: "增兵边防严阵以待外交施压", subtitle: "稳健 · 集中资源突破两弹一星", isHistorical: false, effectCode: "fortify:prc_1962:3|ic:prc_1962:20|stability:prc_1962:10"),
            ],
            conditions: [.nationAlive("prc_1962"), .nationAlive("india_1962")]
        ),
        HistoricalEvents.EventSpec(
            id: "cb1962_prc_two_bombs_breakthrough",
            scenarioIds: ["cuban_1962"],
            triggerYear: 1964, triggerMonth: 10, minDay: 150,
            title: "罗布泊东方巨响 · 两弹一星突破",
            headline: "大漠戈壁升起璀璨蘑菇云，中国打破超级大国核垄断",
            dateLabel: "1964年10月16日",
            body: "广大科研功勋隐姓埋名扎根西北戈壁，凭自力更生攻克原子弹核心难关。东方大国自此挺直战略脊梁，世界两极格局加速向大三角演进！",
            effectSummary: "中华人民共和国国力、工业、稳定与威望大幅跃升",
            illustration: "event_anschluss_1938",
            actorSpecId: "prc_1962", targetSpecId: "ussr_1962",
            choices: [
                HistoricalEvents.Choice(title: "成功引爆第一颗原子弹震撼世界", subtitle: "史实 · 打破核垄断跃升大极", isHistorical: true, effectCode: "ic:prc_1962:40|stability:prc_1962:18|buff:prc_1962:180:20:14:两弹一星国威"),
                HistoricalEvents.Choice(title: "同步加速重工与远洋舰船建设", subtitle: "稳健 · 全面补强工业底盘", isHistorical: false, effectCode: "ic:prc_1962:30|gold:prc_1962:1500"),
            ],
            conditions: [.nationAlive("prc_1962")]
        ),
        HistoricalEvents.EventSpec(
            id: "cb1962_de_gaulle_independent_europe",
            scenarioIds: ["cuban_1962"],
            triggerYear: 1963, triggerMonth: 1, minDay: 115,
            title: "爱丽舍条约 · 法德和解与欧洲自主",
            headline: "戴高乐与阿登纳握手言和，法兰西坚持独立核威慑与中法建交前奏",
            dateLabel: "1963年1月",
            body: "戴高乐力主「欧洲人的欧洲」，与阿登纳签署《法德友好条约》化百年宿怨为欧陆核心引擎，同时拒绝盲从华盛顿、酝酿率先与新中国建交。",
            effectSummary: "法国与西德工业与外交影响力同步跃升",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "france_1962", targetSpecId: "wger_1962",
            choices: [
                HistoricalEvents.Choice(title: "签署爱丽舍条约共塑自主欧陆", subtitle: "史实 · 法德和解欧洲崛起", isHistorical: true, effectCode: "ally:france_1962:wger_1962|ic:france_1962:24|ic:wger_1962:24|stability:france_1962:12"),
                HistoricalEvents.Choice(title: "强化法兰西独立核打击力量", subtitle: "自主 · 军备与国威双增", isHistorical: false, effectCode: "buff:france_1962:140:18:12:法兰西独立威慑|gold:france_1962:900"),
            ],
            conditions: [.nationAlive("france_1962"), .nationAlive("wger_1962")]
        ),
    ]
}
