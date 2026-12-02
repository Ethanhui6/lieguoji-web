import Foundation

/// v17.6.0 六部古典与近代官方剧本全量增量事件库（+66 条形势驱动史实与架空事件，总库突破 409 条！）：
/// - `napoleon_1812`（+10 → 28 条）：涅曼→维尔纽斯→马洛亚罗斯拉韦茨→吕岑包岑→六日战役→厄尔巴逃归→滑铁卢→维也纳体系
/// - `sengoku_1560`（+12 → 25 条）：清洲同盟→岐阜→上洛拥立幕府→信长包围网→铁甲船→耳川→山崎→贱岳→关原决战
/// - `song_jin_1142`（+11 → 22 条）：海陵南侵→采石矶→隆兴北伐→开禧北伐→铁木真称汗→野狐岭→联蒙灭金→钓鱼城→襄阳血战
/// - `tang_755`（+11 → 22 条）：常山义举→马嵬坡→灵武中兴→香积寺收复两京→河朔藩镇→安西孤军→元和平淮西→归义军收复河西
/// - `sanguo_208`（+11 → 25 条）：长坂坡→舌战群儒→取荆南→葭萌关→逍遥津→水淹七军→白帝托孤→七擒孟获→五丈原北伐
/// - `zhanguo_260bce`（+11 → 25 条）：远交近攻→长平绝粮→窃符救赵→邯郸破秦→合纵函谷→郑国渠→李牧北击匈奴→王翦平楚→一统天下
extension HistoricalEvents {

    static let expandedEventsV176: [EventSpec] =
        v176NapoleonEvents
        + v176SengokuEvents
        + v176SongJinEvents
        + v176TangEvents
        + v176SanguoEvents
        + v176ZhanguoEvents

    // MARK: - 1. 拿破仑 1812 帝国黄昏与百日传奇（+10 条）

    private static let v176NapoleonEvents: [EventSpec] = [
        EventSpec(
            id: "vilnius_entry_1812",
            scenarioIds: ["napoleon_1812"],
            triggerYear: 1812, triggerMonth: 7, minDay: 26,
            title: "进军维尔纽斯 · 立陶宛补给警报",
            headline: "大军团暴雨泥泞长驱立陶宛，俄军步步后撤避战令法军辎重马匹损失惨重！",
            dateLabel: "1812 年 7 月",
            body: "拿破仑兵不血刃进入维尔纽斯，却发现库图佐夫与巴克莱刻意拉长法军后勤线，夏日暴雨与痢疾已令大军团前锋非战斗减员。",
            effectSummary: "史实：法军推进提速但补给承压；架空：在维尔纽斯整顿波兰立陶宛自治军稳固后方。",
            illustration: "scroll_austerlitz_1805",
            actorSpecId: "france", targetSpecId: "russia",
            choices: [
                Choice(title: "继续轻装急进寻歼俄军主力（史实）", subtitle: "法军行军 ×1.20、突击 +16%，但耗费 1.5 月军费", isHistorical: true, effectCode: "buff:france:轻装急追俄军:16:0:1.20:0:110|gold_months:france:-1.5"),
                Choice(title: "在维尔纽斯休整建仓、武装立陶宛近卫军（架空）", subtitle: "增编波兰立陶宛轻骑兵并夯实东线补给基地", isHistorical: false, effectCode: "deploy_army:france:华沙/维尔纽斯:18000:Cavalry:波兰枪骑兵近卫军|fortify:france:4"),
            ],
            conditions: [.atWar("france", "russia")],
            maxYear: 1814
        ),
        EventSpec(
            id: "maloyaroslavets_1812",
            scenarioIds: ["napoleon_1812"],
            triggerYear: 1812, triggerMonth: 10, minDay: 122,
            title: "马洛亚罗斯拉韦茨血战 · 封死南撤粮道",
            headline: "库图佐夫死堵卡卢加南道！法军被迫沿早已化作焦土的斯摩棱斯克旧路西撤",
            dateLabel: "1812 年 10 月 24 日",
            body: "拿破仑撤出莫斯科后企图南下富庶的卡卢加省寻粮，但俄军在马洛亚罗斯拉韦茨浴血死守，迫使法军重返荒芜雪原旧道。",
            effectSummary: "史实：俄军锁死粮道、法军士气 −16；架空：老近卫军奋力破阵打开南线通路。",
            illustration: "scroll_borodino_1812",
            actorSpecId: "russia", targetSpecId: "france",
            choices: [
                Choice(title: "死堵卡卢加南道逼法军走焦土旧道（史实）", subtitle: "俄军阻击加成、重创法军士气与补给", isHistorical: true, effectCode: "buff:russia:卡卢加铁壁封锁:18:28:1.10:0:140|morale:france:-16|scorch_province:斯摩棱斯克/莫斯科:35"),
                Choice(title: "拿破仑投入帝国近卫军强行冲开南道（架空）", subtitle: "法军付出代价后打开乌克兰方向撤退通道", isHistorical: false, effectCode: "buff:france:近卫军突围开道:22:12:1.15:0:120|gold_months:france:-2"),
            ],
            conditions: [.atWar("france", "russia"), .anyOf([.eventFired("moscow_fire_1812"), .occupiedRatio(attackerSpec: "france", victimSpec: "russia", minRatio: 0.12)])],
            maxYear: 1815
        ),
        EventSpec(
            id: "lutzen_bautzen_1813",
            scenarioIds: ["napoleon_1812"],
            triggerYear: 1813, triggerMonth: 5, minDay: 325,
            title: "吕岑与包岑双捷 · 帝国新军奇迹复苏",
            headline: "拿破仑仅用四月重编二十万新军，在萨克森连挫俄普联军令全欧震骇！",
            dateLabel: "1813 年 5 月",
            body: "虽然俄国远征损失惨重，但法兰西皇帝凭借无与伦比的组织力与炮兵战术重返中欧，在吕岑与包岑连战连捷。",
            effectSummary: "史实：法国紧急征募新兵团并获 120 日炮兵突击加成。",
            illustration: "scroll_austerlitz_1805",
            actorSpecId: "france", targetSpecId: "prussia",
            choices: [
                Choice(title: "组建萨克森新军团发起中欧反击（史实）", subtitle: "法军部署 2.4 万新锐并获炮兵突击加成", isHistorical: true, effectCode: "deploy_army:france:巴黎/德累斯顿/莱比锡:24000:Infantry:帝国萨克森新军团|buff:france:吕岑大炮群威慑:24:14:1.14:0:120|morale:france:16"),
                Choice(title: "借大捷契机向俄普抛出体面停战建议（架空）", subtitle: "缓和德意志战线压力、补充国库", isHistorical: false, effectCode: "gold_months:france:2.5|stability:france:12|tension:-8"),
            ],
            conditions: [.anyOf([.atWar("france", "russia"), .atWar("france", "prussia")])],
            maxYear: 1816
        ),
        EventSpec(
            id: "armistice_plaswitz_1813",
            scenarioIds: ["napoleon_1812"],
            triggerYear: 1813, triggerMonth: 6, minDay: 355,
            title: "普莱斯维茨休战与梅特涅调停",
            headline: "奥地利首相梅特涅在德累斯顿与拿破仑密谈九小时！中欧和平最后关口",
            dateLabel: "1813 年 6 月",
            body: "奥地利提出让法国保留莱茵河天然疆界的折中方案。若拿破仑断然拒绝，维也纳将正式倒向第六次反法同盟！",
            effectSummary: "史实：和谈破裂奥地利加紧备战；架空：接受莱茵河折中和约换取中欧喘息。",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "austria", targetSpecId: "france",
            choices: [
                Choice(title: "法兰西拒绝妥协 · 奥地利加速武装干涉（史实）", subtitle: "奥地利扩充大军并提升反法同盟战意", isHistorical: true, effectCode: "spawn_army:austria:26000:波希米亚帝国主力军|war_support:austria:18|morale:austria:14"),
                Choice(title: "接受梅特涅莱茵河折中框架 · 帝国保土止战（架空）", subtitle: "法奥缔结五年互不侵犯并大幅恢复国力", isHistorical: false, effectCode: "pact:france:austria:5|peace:france:austria|stability:france:16|gold_months:france:3"),
            ],
            conditions: [.nationAlive("austria"), .nationAlive("france")],
            maxYear: 1816
        ),
        EventSpec(
            id: "pyrenees_peninsula_1813",
            scenarioIds: ["napoleon_1812"],
            triggerYear: 1813, triggerMonth: 7, minDay: 385,
            title: "比利牛斯山血战 · 威灵顿叩响法兰西西南门",
            headline: "英西葡联军横扫伊比利亚半岛，威灵顿公爵率军越过比利牛斯雪峰！",
            dateLabel: "1813 年 7 月",
            body: "历时五年的半岛「西班牙溃疡」终于迎来了总清算，英葡西联军逼近法国南部图卢兹与波尔多，迫使巴黎两线告急。",
            effectSummary: "史实：英西联军攻势大涨、牵制法兰西西南重兵。",
            illustration: "scroll_austerlitz_1805",
            actorSpecId: "britain", targetSpecId: "france",
            choices: [
                Choice(title: "威灵顿强越比利牛斯山直插法南（史实）", subtitle: "英西联军山地突破 +24%，重挫法南士气", isHistorical: true, effectCode: "buff:britain:比利牛斯雄师:24:16:1.15:0:150|buff:spain:半岛光复意志:18:18:1.08:0:150|morale:france:-10"),
                Choice(title: "巩固西班牙海岸港口以皇家海军封锁法南（架空）", subtitle: "提升英国海战与军费收益", isHistorical: false, effectCode: "buff:britain:比斯开湾封锁:8:12:1.0:24:180|gold_months:britain:2"),
            ],
            conditions: [.atWar("britain", "france"), .nationAlive("spain")],
            maxYear: 1816
        ),
        EventSpec(
            id: "six_days_campaign_1814",
            scenarioIds: ["napoleon_1812"],
            triggerYear: 1814, triggerMonth: 2, minDay: 540,
            title: "六日战役奇迹 · 皇帝最后的战术巅峰",
            headline: "以三万残兵六日四捷击溃布吕歇尔大军！拿破仑在香槟平原重演意大利奇迹",
            dateLabel: "1814 年 2 月",
            body: "当反法联军攻入法兰西本土，拿破仑以惊世骇俗的闪电内线机动在尚波贝尔、蒙米赖连破普俄联军，震慑全欧！",
            effectSummary: "史实：法国获 120 日本土神级机动与攻防加成，死守巴黎。",
            illustration: "scroll_austerlitz_1805",
            actorSpecId: "france", targetSpecId: "prussia",
            choices: [
                Choice(title: "香槟平原闪电四连捷 · 誓死捍卫巴黎（史实）", subtitle: "法军攻 +32%、防 +28%、行军 ×1.30", isHistorical: true, effectCode: "buff:france:六日战役神迹:32:28:1.30:0:120|morale:france:24|morale:prussia:-14"),
                Choice(title: "趁胜在沙蒂永和会接受 1792 年法国疆界（架空）", subtitle: "体面止战保全法兰西第一帝国国祚", isHistorical: false, effectCode: "unlock_war:france:russia|unlock_war:france:prussia|peace:france:russia|peace:france:prussia|stability:france:14"),
            ],
            conditions: [.anyOf([.atWar("france", "prussia"), .atWar("france", "russia")]), .anyOf([.occupiedRatio(attackerSpec: "russia", victimSpec: "france", minRatio: 0.10), .occupiedRatio(attackerSpec: "prussia", victimSpec: "france", minRatio: 0.10), .armyNearCity(specId: "prussia", keywords: ["巴黎", "兰斯", "梅斯"], maxHops: 2)])],
            maxYear: 1817
        ),
        EventSpec(
            id: "elba_return_1815",
            scenarioIds: ["napoleon_1812"],
            triggerYear: 1815, triggerMonth: 3, minDay: 720,
            title: "飞鹰归来 · 从厄尔巴岛直抵杜伊勒里宫",
            headline: "「士兵们，如果你们想射杀你们的皇帝，我就在这里！」老兵纷纷倒戈高呼皇帝万岁！",
            dateLabel: "1815 年 3 月 20 日",
            body: "拿破仑率千名老近卫军登陆儒昂湾，不放一枪重返巴黎，百日王朝的惊天传奇震撼维也纳会议！",
            effectSummary: "史实：老近卫军重聚巴黎、全军士气与战意满格，开启百日终局。",
            illustration: "scroll_austerlitz_1805",
            actorSpecId: "france", targetSpecId: "britain",
            choices: [
                Choice(title: "重举帝国鹰旗 · 老近卫军誓死追随（史实）", subtitle: "在巴黎编组帝国老近卫军、士气 +28", isHistorical: true, effectCode: "deploy_army:france:巴黎:26000:Infantry:法兰西帝国老近卫军|morale:france:28|war_support:france:24|buff:france:百日飞鹰归来:24:18:1.18:0:140"),
                Choice(title: "颁布自由宪章以和平改革争取列强承认（架空）", subtitle: "稳定国内财政与民心、缓解外敌攻势", isHistorical: false, effectCode: "stability:france:20|gold_months:france:3|tension:-12"),
            ],
            conditions: [.nationAlive("france")],
            maxYear: 1818
        ),
        EventSpec(
            id: "ligny_quatre_bras_1815",
            scenarioIds: ["napoleon_1812"],
            triggerYear: 1815, triggerMonth: 6, minDay: 760,
            title: "利尼与四臂村之战 · 滑铁卢前奏",
            headline: "拿破仑抢先在比利时重创布吕歇尔普军，但格鲁希追击迟缓埋下千古遗憾！",
            dateLabel: "1815 年 6 月 16 日",
            body: "拿破仑试图在英普联军会师前逐个击破，在利尼取得生平最后一场胜利，却未能彻底歼灭普军退路。",
            effectSummary: "史实：法军首战告捷但英普依然保持夹击态势；架空：格鲁希铁骑截断普军改写滑铁卢！",
            illustration: "scroll_borodino_1812",
            actorSpecId: "france", targetSpecId: "prussia",
            choices: [
                Choice(title: "利尼挫普军 · 移师迎战威灵顿方阵（史实）", subtitle: "普军士气受挫但英普仍协同联战", isHistorical: true, effectCode: "morale:prussia:-14|buff:france:中央楔形突破:20:10:1.12:0:90|buff:britain:圣让山方阵死守:12:26:1.0:0:120"),
                Choice(title: "格鲁希提前闻炮驰援截断布吕歇尔！（架空）", subtitle: "法军彻底粉碎英普会师，重演奥斯特里茨神威！", isHistorical: false, effectCode: "buff:france:滑铁卢逆转大捷:34:20:1.22:0:180|morale:britain:-18|morale:prussia:-20"),
            ],
            conditions: [.anyOf([.atWar("france", "britain"), .atWar("france", "prussia")])],
            maxYear: 1818
        ),
        EventSpec(
            id: "holy_alliance_1815",
            scenarioIds: ["napoleon_1812"],
            triggerYear: 1815, triggerMonth: 9, minDay: 820,
            title: "神圣同盟与欧洲均势百年秩序",
            headline: "俄普奥英四大列强缔结维也纳协调体系，拿破仑时代波澜壮阔落幕！",
            dateLabel: "1815 年 9 月",
            body: "历经二十三年烽火，欧洲列强在维也纳重建均势外交机制，确立长达半世纪的大国协调时代。",
            effectSummary: "史实：俄普奥巩固同盟与国内安定；架空：欧洲诸国竞相推行宪政工业革新。",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "russia", targetSpecId: "austria",
            choices: [
                Choice(title: "缔结俄普奥神圣同盟维护欧陆秩序（史实）", subtitle: "三国安定与军政协调提升", isHistorical: true, effectCode: "ally:russia:austria|ally:russia:prussia|stability:russia:14|stability:austria:14|stability:prussia:14"),
                Choice(title: "顺应时代浪潮开启欧洲工业与贸易自由化（架空）", subtitle: "列强经济科技全面跃升", isHistorical: false, effectCode: "tech:britain:economy:60|tech:france:economy:60|tech:prussia:economy:60|gold_months:austria:2"),
            ],
            conditions: [.nationAlive("russia"), .nationAlive("austria")],
            maxYear: 1820
        ),
        EventSpec(
            id: "continental_system_crack_1812",
            scenarioIds: ["napoleon_1812"],
            triggerYear: 1812, triggerMonth: 10, minDay: 95,
            title: "大陆封锁体系动摇 · 北海走私潮",
            headline: "英国皇家海军护航商船涌入波罗的海港口，大陆封锁令在欧洲各港频频破口！",
            dateLabel: "1812 年秋",
            body: "长期禁止对英贸易令欧陆港口商贾怨声载道，瑞典与普鲁士港口暗中恢复对英通商，英国金磅持续输血反法同盟。",
            effectSummary: "史实：英国财力雄厚资助大陆盟国；法军须应对经济消耗。",
            illustration: "scroll_jutland_1916",
            actorSpecId: "britain", targetSpecId: "russia",
            choices: [
                Choice(title: "动用伦敦金融霸权大举金援俄普抗法（史实）", subtitle: "英国向俄国与普鲁士输送巨额战时军费", isHistorical: true, effectCode: "lend_lease:britain:russia:10:3|gold:prussia:400|buff:britain:海洋贸易霸权:6:8:1.0:24:180"),
                Choice(title: "自留巨额商税全力扩建皇家远征陆军（架空）", subtitle: "伦敦增编精锐近卫步兵军团", isHistorical: false, effectCode: "deploy_army:britain:伦敦:24000:Infantry:大英帝国皇家近卫军|gold_months:britain:2"),
            ],
            conditions: [.atWar("britain", "france"), .nationAlive("russia")],
            maxYear: 1816
        ),
    ]

    // MARK: - 2. 日本战国 1560 桶狭间至上洛关原完整链（+12 条）

    private static let v176SengokuEvents: [EventSpec] = [
        EventSpec(
            id: "kiyosu_alliance_1562",
            scenarioIds: ["sengoku_1560"],
            triggerYear: 1562, triggerMonth: 1, minDay: 85,
            title: "清洲同盟 · 织田德川百年铁盟",
            headline: "桶狭间后松平元康独立三河，与织田信长在清洲城缔结坚如磐石的东海道同盟！",
            dateLabel: "永禄五年（1562）正月",
            body: "清洲同盟彻底解除了织田信长东顾之忧，使其得以倾全力攻略美浓与上洛京都，也为松平（德川）家赢得向远江骏河扩张的空间。",
            effectSummary: "史实：织田与松平缔结铁盟、东翼稳固；架空：松平转与武田夹击尾张！",
            illustration: "event_sengoku_gun",
            actorSpecId: "oda", targetSpecId: "matsudaira",
            choices: [
                Choice(title: "缔结清洲攻守同盟 · 织田西进松平东拓（史实）", subtitle: "织田与松平停战锁盟、双方国库与士气齐涨", isHistorical: true, effectCode: "peace:oda:matsudaira|ally:oda:matsudaira|pact:oda:matsudaira:10|morale:oda:16|morale:matsudaira:18"),
                Choice(title: "松平改与甲斐武田联手图谋尾张（架空）", subtitle: "东海道风云突变，织田陷入东西夹击", isHistorical: false, effectCode: "ally:takeda:matsudaira|war:matsudaira:oda:0|morale:takeda:14"),
            ],
            conditions: [.nationAlive("oda"), .nationAlive("matsudaira")],
            maxYear: 1572
        ),
        EventSpec(
            id: "gifu_tenka_fubu_1567",
            scenarioIds: ["sengoku_1560"],
            triggerYear: 1567, triggerMonth: 8, minDay: 235,
            title: "稻叶山城易帜岐阜 · 「天下布武」朱印",
            headline: "信长克定美浓、改稻叶山城为岐阜，正式刻下「天下布武」四字朱印！",
            dateLabel: "永禄十年（1567）八月",
            body: "仿效周文王岐山兴周之志，织田信长施行乐市乐座打破座商垄断，美浓尾张商税暴增，上洛京都的兵马粮草悉数就绪。",
            effectSummary: "史实：织田施行乐市乐座财力与军制跃升，正式向京都进军。",
            illustration: "event_sengoku_gun",
            actorSpecId: "oda", targetSpecId: "saito",
            choices: [
                Choice(title: "推行乐市乐座 · 揭起「天下布武」大旗（史实）", subtitle: "织田财政与铁炮精兵大涨，威震近畿", isHistorical: true, effectCode: "gold_months:oda:4|ic:oda:18|deploy_army:oda:清洲/岐阜/名古屋:18000:Infantry:织田母衣众亲卫军|buff:oda:天下布武锐气:22:14:1.15:0:180"),
                Choice(title: "休养生息先以姻亲稳固近江与伊势（架空）", subtitle: "提升织田外交与后方安定度", isHistorical: false, effectCode: "stability:oda:18|gold_months:oda:3|pact:oda:azai:6"),
            ],
            conditions: [.nationAlive("oda")],
            maxYear: 1576
        ),
        EventSpec(
            id: "kyoto_joraku_1568",
            scenarioIds: ["sengoku_1560"],
            triggerYear: 1568, triggerMonth: 9, minDay: 290,
            title: "上洛京都 · 奉戴足利义昭入主二条御所",
            headline: "织田六万大军旌旗蔽日开进京都！第六天魔王挟幕府大义号令诸国大名",
            dateLabel: "永禄十一年（1568）九月",
            body: "信长以迅雷之势击破六角氏直入京都，拥立足利义昭就任第十五代征夷大将军，成为战国时代首位成功上洛的霸主！",
            effectSummary: "史实：织田与足利结盟控扼近畿、全军声望大振，触发诸侯震动。",
            illustration: "scroll_sekigahara_1600",
            actorSpecId: "oda", targetSpecId: "ashikaga",
            choices: [
                Choice(title: "奉戴幕府上洛京都 · 控扼天下中枢（史实）", subtitle: "织田收编近畿大义、获巨额堺港商税与军心", isHistorical: true, effectCode: "ally:oda:ashikaga|gold_months:oda:4.5|morale:oda:22|buff:oda:上洛霸主威仪:24:18:1.15:0:180|tension:16"),
                Choice(title: "废黜旧幕府径直以尾张织田家号令天下（架空）", subtitle: "威权剧增但引发近畿公卿大名群起反抗", isHistorical: false, effectCode: "war:oda:ashikaga:0|ic:oda:24|morale:oda:18|tension:24"),
            ],
            conditions: [.nationAlive("oda"), .nationAlive("ashikaga")],
            maxYear: 1578
        ),
        EventSpec(
            id: "anti_oda_coalition_1570",
            scenarioIds: ["sengoku_1560"],
            triggerYear: 1570, triggerMonth: 10, minDay: 380,
            title: "第一次反信长包围网 · 群雄合纵夹击近畿",
            headline: "浅井、朝仓、武田、毛利响应幕府密诏四面起兵！织田霸业面临生死大考",
            dateLabel: "元龟元年（1570）十月",
            body: "不满信长专权的足利义昭暗发御内书，浅井朝仓、甲斐武田与本愿寺势力南北呼应，织田家陷入四面楚歌的绝境。",
            effectSummary: "史实：浅井朝仓与武田结盟讨伐织田，织田进入铁血突围战！",
            illustration: "scroll_sekigahara_1600",
            actorSpecId: "ashikaga", targetSpecId: "oda",
            choices: [
                Choice(title: "发御内书号召浅井朝仓武田共结包围网（史实）", subtitle: "反信长阵营联手宣战，战国风云全面爆发", isHistorical: true, effectCode: "ally:azai:asakura|ally:takeda:mori|war:azai:oda:1|war:asakura:oda:1|morale:takeda:16|tension:20"),
                Choice(title: "幕府隐忍妥协暂保近畿表面安宁（架空）", subtitle: "避开全面决裂，织田与幕府维持微妙平衡", isHistorical: false, effectCode: "pact:oda:ashikaga:5|stability:ashikaga:14|gold_months:ashikaga:2"),
            ],
            conditions: [.nationAlive("oda"), .nationAlive("azai"), .nationAlive("asakura")],
            maxYear: 1582
        ),
        EventSpec(
            id: "mt_hiei_1571",
            scenarioIds: ["sengoku_1560"],
            triggerYear: 1571, triggerMonth: 9, minDay: 425,
            title: "火烧比睿山 · 第六天魔王铁腕震动列岛",
            headline: "信长铁血扫荡庇护敌军的比睿山僧兵，彻底终结中世寺院割据武力！",
            dateLabel: "元龟二年（1571）九月",
            body: "面对僧兵屡次截断近江补给线，信长悍然打破千年禁忌，以雷霆手腕确立世俗军权至上。",
            effectSummary: "史实：织田军威与攻城突破暴涨，但国内安定略有波动。",
            illustration: "event_sengoku_gun",
            actorSpecId: "oda", targetSpecId: "asakura",
            choices: [
                Choice(title: "雷霆荡平近江僧兵据点（史实）", subtitle: "织田攻城与突击 +26%、国库充盈，安定 −10", isHistorical: true, effectCode: "buff:oda:第六天魔王威慑:26:10:1.14:0:150|gold_months:oda:2.5|stability:oda:-10"),
                Choice(title: "围而不焚以诏令迫降僧众（架空）", subtitle: "保全名声与安定，稳步整军", isHistorical: false, effectCode: "stability:oda:12|morale:oda:10"),
            ],
            conditions: [.nationAlive("oda"), .anyOf([.atWar("oda", "asakura"), .atWar("oda", "azai")])],
            maxYear: 1580
        ),
        EventSpec(
            id: "shingen_west_march_1572",
            scenarioIds: ["sengoku_1560"],
            triggerYear: 1572, triggerMonth: 10, minDay: 475,
            title: "武田信玄西上作戦 · 甲斐赤备席卷东海",
            headline: "「疾如风，徐如林，侵掠如火，不动如山！」武田大军三万直扑三河京都！",
            dateLabel: "元龟三年（1572）十月",
            body: "甲斐之虎终于率领天下无双的武田骑兵团出阵西上，沿途连破二俣、高天神诸城，直逼德川家康居城滨松！",
            effectSummary: "史实：武田增编赤备精锐直攻松平与织田，东海道战火冲天。",
            illustration: "scroll_sekigahara_1600",
            actorSpecId: "takeda", targetSpecId: "matsudaira",
            choices: [
                Choice(title: "亲率赤备铁骑西上直取三河京都（史实）", subtitle: "武田部署赤备骑兵并向松平宣战，风林火山威震天下", isHistorical: true, effectCode: "deploy_army:takeda:甲府/松本:22000:Cavalry:武田山县赤备骑兵团|war:takeda:matsudaira:1|buff:takeda:风林火山西上:30:18:1.24:0:160"),
                Choice(title: "先平关东北条彻底巩固后方再西进（架空）", subtitle: "武田与北条爆发关东霸权决战", isHistorical: false, effectCode: "war:takeda:hojo:0|buff:takeda:关东制霸突击:22:16:1.15:0:150"),
            ],
            conditions: [.nationAlive("takeda"), .nationAlive("matsudaira")],
            maxYear: 1582
        ),
        EventSpec(
            id: "kizugawaguchi_ironclad_1578",
            scenarioIds: ["sengoku_1560"],
            triggerYear: 1578, triggerMonth: 11, minDay: 670,
            title: "九鬼嘉隆铁甲船 · 木津川口逆转制海权",
            headline: "六艘铁板包裹大筒巨舰横空出世！一举击溃称霸濑户内海的毛利村上水军",
            dateLabel: "天正六年（1578）十一月",
            body: "首战失利后，信长命九鬼嘉隆打造钢铁装甲巨船，以大筒火炮彻底摧毁毛利水军焙烙火矢战术，截断西国海上补给线。",
            effectSummary: "史实：织田海军科技与海战火力暴涨 +34%，压制毛利水军。",
            illustration: "event_sengoku_gun",
            actorSpecId: "oda", targetSpecId: "mori",
            choices: [
                Choice(title: "建造铁甲大安宅船夺取大阪湾制海权（史实）", subtitle: "织田海战 +34%、海军科技跃升，重挫毛利士气", isHistorical: true, effectCode: "buff:oda:九鬼铁甲巨舰:14:12:1.05:34:180|tech:oda:naval:70|morale:mori:-14"),
                Choice(title: "转由陆路派遣羽柴秀吉全力猛攻播磨山阳道（架空）", subtitle: "织田西国陆军突击 +26%", isHistorical: false, effectCode: "buff:oda:山阳道疾风攻略:26:12:1.18:0:160"),
            ],
            conditions: [.nationAlive("oda"), .nationAlive("mori")],
            maxYear: 1588
        ),
        EventSpec(
            id: "mimigawa_shimazu_1578",
            scenarioIds: ["sengoku_1560"],
            triggerYear: 1578, triggerMonth: 11, minDay: 685,
            title: "耳川合战 · 岛津钓野伏横扫九州",
            headline: "萨摩四兄弟布下「钓野伏」绝杀诱伏阵，一举重创大友宗麟精锐奠定九州霸业！",
            dateLabel: "天正六年（1578）十一月",
            body: "在日向耳川畔，岛津义弘与家久诱敌深入后三面铁炮合围，大友家精锐尽丧，九州三分格局彻底倾斜向萨摩岛津！",
            effectSummary: "史实：岛津获钓野伏野战神技、九州扩张势不可挡。",
            illustration: "event_sengoku_gun",
            actorSpecId: "shimazu", targetSpecId: "otomo",
            choices: [
                Choice(title: "布下钓野伏铁炮合围大破大友军（史实）", subtitle: "岛津攻防暴涨、大友士气 −20", isHistorical: true, effectCode: "buff:shimazu:萨摩钓野伏绝阵:30:22:1.15:0:180|war:shimazu:otomo:0|morale:otomo:-20"),
                Choice(title: "专注南蛮贸易与铁炮工坊积蓄九州财力（架空）", subtitle: "萨摩财政与军备科技腾飞", isHistorical: false, effectCode: "gold_months:shimazu:4|tech:shimazu:military:60"),
            ],
            conditions: [.nationAlive("shimazu"), .nationAlive("otomo")],
            maxYear: 1588
        ),
        EventSpec(
            id: "chugoku_ogaeshi_yamazaki_1582",
            scenarioIds: ["sengoku_1560"],
            triggerYear: 1582, triggerMonth: 6, minDay: 830,
            title: "中国大返还与山崎合战 · 天王山决胜",
            headline: "羽柴秀吉十日强行军二百公里神兵回师！天王山下一战奠定丰臣天下",
            dateLabel: "天正十年（1582）六月",
            body: "惊闻本能寺巨变，正在水攻高松城的羽柴秀吉迅速与毛利议和，以鬼神般的行军速度奔袭山崎，抢占天王山制高点！",
            effectSummary: "史实：织田/羽柴与毛利闪电议和并获神速回师加成；架空：毛利追击引发全国大混战。",
            illustration: "scroll_sekigahara_1600",
            actorSpecId: "oda", targetSpecId: "mori",
            choices: [
                Choice(title: "与毛利闪电议和 · 十日神速中国大返还（史实）", subtitle: "西线停火并获行军 ×1.35 天王山决战加成", isHistorical: true, effectCode: "peace:oda:mori|buff:oda:中国大返还疾行:26:18:1.35:0:140|morale:oda:20"),
                Choice(title: "毛利识破军情挥师追击决战播磨（架空）", subtitle: "毛利家乘乱大举东进争霸京都", isHistorical: false, effectCode: "war:mori:oda:0|buff:mori:西国东进争霸:24:16:1.18:0:160"),
            ],
            conditions: [.nationAlive("oda"), .nationAlive("mori"), .eventFired("honnoji_1582")],
            maxYear: 1592
        ),
        EventSpec(
            id: "shizugatake_1583",
            scenarioIds: ["sengoku_1560"],
            triggerYear: 1583, triggerMonth: 4, minDay: 870,
            title: "贱岳七本枪 · 继承织田霸业之战",
            headline: "琵琶湖北岸一夜急袭，加藤清正与福岛正则七杆长枪杀出天下新霸主！",
            dateLabel: "天正十一年（1583）四月",
            body: "贱岳一战彻底终结织田旧部内争，大阪巨城动工兴建，关白太政大臣的统一大业已势不可挡。",
            effectSummary: "史实：近畿中枢统合完成、财政与兵源大幅跃升。",
            illustration: "scroll_sekigahara_1600",
            actorSpecId: "oda", targetSpecId: nil,
            choices: [
                Choice(title: "兴建大阪巨城 · 推行太阁检地与刀狩令（史实）", subtitle: "国库 +4 月岁入、工业与安定全面跃升", isHistorical: true, effectCode: "gold_months:oda:4|ic:oda:24|stability:oda:16|fortify:oda:6"),
                Choice(title: "分封旧勋维持诸侯联席共治格局（架空）", subtitle: "兵源扩充与各地武将忠心大振", isHistorical: false, effectCode: "manpower:oda:15|morale:oda:18"),
            ],
            conditions: [.nationAlive("oda")],
            maxYear: 1595
        ),
        EventSpec(
            id: "odawara_unification_1590",
            scenarioIds: ["sengoku_1560"],
            triggerYear: 1590, triggerMonth: 5, minDay: 1060,
            title: "小田原征伐 · 天下大军云集关东",
            headline: "二十万诸侯联军海陆合围小田原巨城，石垣山一夜城震慑关东五代霸主！",
            dateLabel: "天正十八年（1590）五月",
            body: "延续百年的战国乱世迎来最后一道关口：关东铁壁北条氏能否抵御天下共主的倾国大军？",
            effectSummary: "史实：近畿霸主携松平联合进逼关东，北条筑垒死守。",
            illustration: "scroll_sekigahara_1600",
            actorSpecId: "oda", targetSpecId: "hojo",
            choices: [
                Choice(title: "号令关西与松平大军合围小田原（史实）", subtitle: "织田与松平共讨北条，攻城加成大涨", isHistorical: true, effectCode: "war:oda:hojo:1|buff:oda:石垣山一夜城:26:14:1.12:18:160|fortify:hojo:6"),
                Choice(title: "北条氏政亲赴京都臣服换取关东领地保全（架空）", subtitle: "和平收编关东为附庸，避免生灵涂炭", isHistorical: false, effectCode: "vassal:oda:hojo|peace:oda:hojo|gold:oda:450"),
            ],
            conditions: [.nationAlive("oda"), .nationAlive("hojo")],
            maxYear: 1602
        ),
        EventSpec(
            id: "sekigahara_1600",
            scenarioIds: ["sengoku_1560"],
            triggerYear: 1600, triggerMonth: 10, minDay: 1280,
            title: "关原合战 · 决定江户三百年天下大决战",
            headline: "美浓浓雾散尽，东西两军二十万武士在关原盆地展开决定列岛归属的终极一战！",
            dateLabel: "庆长五年（1600）九月十五日",
            body: "东军德川与西军毛利、岛津、上杉诸侯尽起精锐决战关原，一日之间天下大势尘埃落定！",
            effectSummary: "史实：松平/德川崛起一统列岛；架空：西军联手破敌改写江户幕府史！",
            illustration: "scroll_sekigahara_1600",
            actorSpecId: "matsudaira", targetSpecId: "mori",
            choices: [
                Choice(title: "东军铁血决胜关原 · 开创江户幕府霸业（史实）", subtitle: "松平获终局霸业加成与精锐大军，与毛利/上杉决战", isHistorical: true, effectCode: "deploy_army:matsudaira:冈崎/江户/滨松:28000:Infantry:德川东军旗本精锐|war:matsudaira:mori:1|buff:matsudaira:关原天下决胜:32:22:1.18:0:200|morale:matsudaira:24"),
                Choice(title: "西军齐心死战击溃东军本阵！（架空）", subtitle: "毛利与岛津大军横扫东海道改写历史", isHistorical: false, effectCode: "ally:mori:shimazu|war:mori:matsudaira:1|buff:mori:西军关原逆转:30:22:1.18:0:200|buff:shimazu:萨摩突阵破敌:28:18:1.20:0:180"),
            ],
            conditions: [.nationAlive("matsudaira"), .nationAlive("mori")],
            maxYear: 1615
        ),
    ]

    // MARK: - 3. 宋金 1142 采石矶至蒙古崛起与襄阳血战（+11 条）

    private static let v176SongJinEvents: [EventSpec] = [
        EventSpec(
            id: "hailing_south_invasion_1161",
            scenarioIds: ["song_jin_1142"],
            triggerYear: 1161, triggerMonth: 9, minDay: 340,
            title: "完颜亮迁都南侵 · 百万铁骑饮马长江",
            headline: "海陵王大举撕毁绍兴和议，六十万金军水陆四路直扑淮河长江！",
            dateLabel: "绍兴三十一年（1161）九月",
            body: "金帝完颜亮野心勃勃企图「立马吴山第一峰」，尽起女真猛安谋克南下，南宋水师与江淮守军迎来建炎以来最严峻考验。",
            effectSummary: "史实：金军全面南侵，南宋水师与荆襄防线全面动员！",
            illustration: "scroll_yancheng_1140",
            actorSpecId: "jin", targetSpecId: "nsong",
            choices: [
                Choice(title: "水陆四路南侵直指临安（史实）", subtitle: "金向南宋宣战并部署铁浮屠先锋，但国内安定受压", isHistorical: true, effectCode: "war:jin:nsong:0|lock_war:jin:nsong:1165|deploy_army:jin:开封/北京:26000:Cavalry:大金铁浮屠南征军|buff:jin:饮马长江攻势:24:8:1.16:0:140|stability:jin:-12"),
                Choice(title: "暂守淮北专注经略漠北防范草原（架空）", subtitle: "稳固北方边塞防线、积蓄国库", isHistorical: false, effectCode: "fortify:jin:6|gold_months:jin:3|pact:jin:nsong:5"),
            ],
            conditions: [.nationAlive("jin"), .nationAlive("nsong")],
            maxYear: 1172
        ),
        EventSpec(
            id: "longxing_north_1163",
            scenarioIds: ["song_jin_1142"],
            triggerYear: 1163, triggerMonth: 5, minDay: 430,
            title: "隆兴北伐 · 宋孝宗起用老将张浚",
            headline: "采石大捷鼓舞天下士气，孝宗锐意恢复中原、挥师渡淮直指符离宿州！",
            dateLabel: "隆兴元年（1163）五月",
            body: "宋孝宗继位后立志雪靖康之耻、平反岳飞冤狱，命李显忠与邵宏渊率宋军渡淮北伐，直逼徐州开封！",
            effectSummary: "史实：南宋士气大振发起北伐；架空：统筹粮草水陆并进稳步收复两淮！",
            illustration: "scroll_yancheng_1140",
            actorSpecId: "nsong", targetSpecId: "jin",
            choices: [
                Choice(title: "平反岳武穆 · 兴师隆兴北伐收复中原（史实）", subtitle: "南宋士气 +24、部署背嵬新军北上争锋", isHistorical: true, effectCode: "war:nsong:jin:0|deploy_army:nsong:临安/南京/襄阳:22000:Infantry:大宋新编背嵬北伐军|buff:nsong:孝宗锐意恢复:24:16:1.14:0:160|morale:nsong:24"),
                Choice(title: "先整顿茶盐市舶财政、铸造神臂弓与战船（架空）", subtitle: "宋朝工业、国库与军备科技大幅跃升", isHistorical: false, effectCode: "gold_months:nsong:4|tech:nsong:military:55|tech:nsong:naval:55"),
            ],
            conditions: [.nationAlive("nsong"), .nationAlive("jin")],
            maxYear: 1178
        ),
        EventSpec(
            id: "kaixi_north_1206",
            scenarioIds: ["song_jin_1142"],
            triggerYear: 1168, triggerMonth: 4, minDay: 560,
            title: "辛弃疾《美芹十论》与江淮练兵",
            headline: "「醉里挑灯看剑，梦回吹角连营！」稼轩上书筹划收复山河大略",
            dateLabel: "乾道年间",
            body: "南渡义军豪杰辛弃疾在江淮荆湖广募飞虎精兵、力主革新军政，为南宋保留了纵横百年的精锐火种。",
            effectSummary: "史实：南宋组建湖南飞虎军并强化荆襄江淮城防。",
            illustration: "scroll_yancheng_1140",
            actorSpecId: "nsong", targetSpecId: nil,
            choices: [
                Choice(title: "采纳《美芹十论》编练飞虎精兵（史实）", subtitle: "编成飞虎精锐并巩固襄阳建康防务", isHistorical: true, effectCode: "deploy_army:nsong:襄阳/武汉/临安:20000:Cavalry:湖南飞虎精锐军|fortify:nsong:6|war_support:nsong:14"),
                Choice(title: "广开泉州广州海外市舶贸易富国（架空）", subtitle: "南宋海商国库暴增 +5 月岁入", isHistorical: false, effectCode: "gold_months:nsong:5|ic:nsong:16"),
            ],
            conditions: [.nationAlive("nsong")],
            maxYear: 1185
        ),
        EventSpec(
            id: "temujin_khan_1172",
            scenarioIds: ["song_jin_1142"],
            triggerYear: 1172, triggerMonth: 5, minDay: 660,
            title: "斡难河大会 · 漠北黄金家族大汗崛起",
            headline: "九旒白纛迎风招展！漠北各部统一于铁骑雄主麾下，欧亚百年风云骤变！",
            dateLabel: "漠北统合纪元",
            body: "草原各部结束百年内斗，千户军制与怯薛亲卫精骑成型，南望金朝长城与西夏贺兰山，震天马蹄声已响彻大漠！",
            effectSummary: "史实：蒙古实力与骑兵机动爆发跃升、增编怯薛铁骑集群！",
            illustration: "scroll_guandu_200",
            actorSpecId: "mongol", targetSpecId: "jin",
            choices: [
                Choice(title: "推行千户军制 · 编组怯薛重甲铁骑（史实）", subtitle: "蒙古增编怯薛军团、骑兵攻势 ×1.30 席卷草原", isHistorical: true, effectCode: "deploy_army:mongol:乌兰巴托/哈拉和林:28000:Cavalry:大蒙古怯薛铁骑军团|buff:mongol:黄金家族天骄:32:18:1.30:0:220|ic:mongol:20|morale:mongol:26"),
                Choice(title: "先沿草原丝路收服西夏与河西商道（架空）", subtitle: "蒙古挥师直取西夏贺兰山", isHistorical: false, effectCode: "war:mongol:xixia:0|buff:mongol:河西闪电席卷:28:14:1.25:0:180"),
            ],
            conditions: [.nationAlive("mongol")],
            maxYear: 1195
        ),
        EventSpec(
            id: "yehuling_1175",
            scenarioIds: ["song_jin_1142"],
            triggerYear: 1175, triggerMonth: 8, minDay: 760,
            title: "野狐岭大决战 · 铁骑震碎大金长城防线",
            headline: "草原精骑突破乌沙堡直扑野狐岭，大金四十万野战主力迎来生死大决战！",
            dateLabel: "漠南风云变局",
            body: "蒙古铁骑越过阴山南下张家口咽喉野狐岭，以凌厉迂回包抄撕裂金军精锐防线，燕京中都门户危在旦夕！",
            effectSummary: "史实：蒙古向大金全面宣战并获野战奇袭加成，大金退守燕京黄河。",
            illustration: "scroll_guandu_200",
            actorSpecId: "mongol", targetSpecId: "jin",
            choices: [
                Choice(title: "铁骑直扑野狐岭 · 决战大金精锐（史实）", subtitle: "蒙金全面开战并锁战，蒙古攻势 +30%", isHistorical: true, effectCode: "war:mongol:jin:0|lock_war:mongol:jin:1190|buff:mongol:野狐岭铁骑破阵:30:14:1.24:0:180|morale:jin:-14"),
                Choice(title: "金军依托长城关隘坚壁固守以重步破骑（架空）", subtitle: "大金筑垒 7 级稳守燕京门户", isHistorical: false, effectCode: "war:mongol:jin:0|fortify:jin:7|buff:jin:长城重甲铁壁:16:30:1.02:0:180"),
            ],
            conditions: [.nationAlive("mongol"), .nationAlive("jin")],
            maxYear: 1200
        ),
        EventSpec(
            id: "xixia_siege_1177",
            scenarioIds: ["song_jin_1142"],
            triggerYear: 1177, triggerMonth: 4, minDay: 820,
            title: "黑水城与兴庆府之围 · 党项铁鹞子死战",
            headline: "蒙古铁骑三度叩关贺兰山，西夏铁鹞子与步跋子誓死捍卫丝路咽喉！",
            dateLabel: "西夏保卫战",
            body: "面对蒙古南下，西夏向大金求援屡遭冷遇，党项勇士依托黄河渠网与贺兰天险展开悲壮抗争。",
            effectSummary: "史实：西夏与蒙古激战、铁鹞子死守兴庆；架空：金夏重修旧好唇齿相依！",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "xixia", targetSpecId: "mongol",
            choices: [
                Choice(title: "依托黄河灌渠决水护城 · 死战贺兰山（史实）", subtitle: "西夏防御 +30%，但国库损耗", isHistorical: true, effectCode: "fortify:xixia:6|buff:xixia:铁鹞子贺兰死守:18:30:1.05:0:180|gold_months:xixia:-2"),
                Choice(title: "金夏捐弃前嫌缔结「唇亡齿寒」西北同盟（架空）", subtitle: "大金与西夏锁盟共抗蒙古铁骑！", isHistorical: false, effectCode: "peace:jin:xixia|ally:jin:xixia|morale:xixia:20|morale:jin:14"),
            ],
            conditions: [.nationAlive("xixia"), .nationAlive("mongol")],
            maxYear: 1205
        ),
        EventSpec(
            id: "mongol_zhongdu_1180",
            scenarioIds: ["song_jin_1142"],
            triggerYear: 1180, triggerMonth: 6, minDay: 910,
            title: "中都围城与金室南迁汴京",
            headline: "燕京烽火漫天！金宣宗仓皇南迁开封，黄河以北广袤膏腴几尽易手",
            dateLabel: "金室南渡危局",
            body: "当草原铁骑逼近燕京中都，金廷被迫南迁开封，河北精锐丧失殆尽，东亚力量对比彻底倒向漠北。",
            effectSummary: "史实：大金安定受挫但在开封重整防线；蒙古获中原匠人与攻城火炮！",
            illustration: "scroll_yancheng_1140",
            actorSpecId: "mongol", targetSpecId: "jin",
            choices: [
                Choice(title: "收编燕京汉世侯与回回攻城匠人（史实）", subtitle: "蒙古攻城与科技大进、产能 +22", isHistorical: true, effectCode: "ic:mongol:22|tech:mongol:military:65|buff:mongol:燕京火炮攻城队:28:12:1.12:0:180"),
                Choice(title: "金主誓与燕京共存亡死守中都！（架空）", subtitle: "女真诸部死战到底、士气飙升", isHistorical: false, effectCode: "fortify:jin:7|buff:jin:燕京死战孤忠:20:32:1.05:0:180|morale:jin:20"),
            ],
            conditions: [.atWar("mongol", "jin"), .anyOf([.occupiedRatio(attackerSpec: "mongol", victimSpec: "jin", minRatio: 0.20), .armyNearCity(specId: "mongol", keywords: ["北京", "燕京", "开封"], maxHops: 2)])],
            maxYear: 1210
        ),
        EventSpec(
            id: "alliance_destroy_jin_1184",
            scenarioIds: ["song_jin_1142"],
            triggerYear: 1184, triggerMonth: 1, minDay: 1020,
            title: "联蒙灭金 · 蔡州血战还是唇亡齿寒？",
            headline: "蒙古遣使临安邀约南北夹击灭金！南宋君臣在百年国仇与北境隐忧间艰难抉择",
            dateLabel: "蔡州终局抉择",
            body: "大金已成强弩之末，孟珙率两万精兵北上会师蔡州即可雪靖康百年奇耻，但也有远见老臣警示「唇亡齿寒、强敌在门」！",
            effectSummary: "史实：宋蒙联手夹击大金；架空：南宋抢先固守淮汉并扶持残金作北方缓冲！",
            illustration: "scroll_yancheng_1140",
            actorSpecId: "nsong", targetSpecId: "jin",
            choices: [
                Choice(title: "遣孟珙联蒙灭金 · 一雪靖康百年奇耻！（史实）", subtitle: "南宋向金宣战并获大胜士气，收复荆襄门户", isHistorical: true, effectCode: "war:nsong:jin:0|deploy_army:nsong:襄阳/武汉:22000:Infantry:孟珙忠顺精锐军|buff:nsong:蔡州雪耻奇功:26:18:1.15:0:180|morale:nsong:22"),
                Choice(title: "深谋唇亡齿寒 · 停战援粮以残金为北方屏障（架空）", subtitle: "宋金化敌为友共筑黄河防线抵御蒙古！", isHistorical: false, effectCode: "peace:nsong:jin|ally:nsong:jin|lend_lease:nsong:jin:10:2|fortify:jin:6|fortify:nsong:6"),
            ],
            conditions: [.nationAlive("nsong"), .nationAlive("jin"), .nationAlive("mongol")],
            maxYear: 1218
        ),
        EventSpec(
            id: "duanping_luoyang_1186",
            scenarioIds: ["song_jin_1142"],
            triggerYear: 1186, triggerMonth: 7, minDay: 1100,
            title: "端平入洛 · 宋蒙蜜月破裂",
            headline: "宋军北上收复东京开封与西京洛阳，蒙古铁骑随即决黄河之水全线反扑！",
            dateLabel: "端平入洛变局",
            body: "随着缓冲屏障消失，南宋与蒙古两大帝国直接在漫长淮汉战线正面对峙，长达四十五年的宋蒙史诗大战正式爆发！",
            effectSummary: "史实：宋蒙全面开战并锁战，双方在荆襄川蜀展开世纪拉锯。",
            illustration: "scroll_yancheng_1140",
            actorSpecId: "mongol", targetSpecId: "nsong",
            choices: [
                Choice(title: "宋蒙决裂 · 全面南下攻略荆襄川蜀（史实）", subtitle: "蒙宋全面宣战锁战，展开史诗攻防", isHistorical: true, effectCode: "war:mongol:nsong:0|lock_war:mongol:nsong:1220|buff:mongol:南下总攻势:24:14:1.18:0:180|buff:nsong:山城水师防御:14:28:1.04:18:180"),
                Choice(title: "南宋稳守淮河汉水绝不轻进孤城（架空）", subtitle: "宋朝保全主力、筑牢江淮钢铁水城", isHistorical: false, effectCode: "fortify:nsong:7|gold_months:nsong:3|morale:nsong:16"),
            ],
            conditions: [.nationAlive("mongol"), .nationAlive("nsong")],
            maxYear: 1225
        ),
        EventSpec(
            id: "diaoyucheng_1190",
            scenarioIds: ["song_jin_1142"],
            triggerYear: 1190, triggerMonth: 6, minDay: 1210,
            title: "合州钓鱼城 · 折鞭上帝之鞭",
            headline: "王坚依托嘉陵江绝壁孤城死守数月，重创蒙古大汗亲征大军震动欧亚！",
            dateLabel: "钓鱼城奇迹",
            body: "余玠与王坚在四川构筑的山城防御体系创造世界军事史奇迹，横扫欧亚大陆的蒙古铁骑在巴蜀嘉陵江畔折戟沉沙！",
            effectSummary: "史实：南宋川蜀防线铜墙铁壁、重挫蒙古攻势士气 −20。",
            illustration: "scroll_yancheng_1140",
            actorSpecId: "nsong", targetSpecId: "mongol",
            choices: [
                Choice(title: "依托巴蜀八柱山城死守钓鱼城（史实）", subtitle: "南宋防御暴涨 +34%、蒙古士气重创 −20", isHistorical: true, effectCode: "fortify:nsong:8|buff:nsong:钓鱼城上帝折鞭:18:34:1.02:0:220|morale:mongol:-20|war_support:nsong:20"),
                Choice(title: "借大胜契机联手大理高丽北伐关中（架空）", subtitle: "南宋反守为攻发动全面反击", isHistorical: false, effectCode: "ally:nsong:dali|buff:nsong:川陕大反攻:28:20:1.16:0:180"),
            ],
            conditions: [.atWar("mongol", "nsong")],
            maxYear: 1230
        ),
        EventSpec(
            id: "xiangyang_siege_1194",
            scenarioIds: ["song_jin_1142"],
            triggerYear: 1194, triggerMonth: 9, minDay: 1320,
            title: "襄阳樊城六年血战 · 华夏南朝咽喉",
            headline: "汉水南北铁锁横江！吕文焕孤城苦守与回回炮轰鸣奏响大宋最后悲歌",
            dateLabel: "襄樊世纪围城",
            body: "襄阳乃南宋半壁江山之锁钥，蒙古调集水师与西域回回巨炮围困数载，城存则江淮安，城破则江南危！",
            effectSummary: "史实：襄阳爆发终极围城攻防，胜负直接决定大宋与大元命运。",
            illustration: "scroll_yancheng_1140",
            actorSpecId: "nsong", targetSpecId: "mongol",
            choices: [
                Choice(title: "张顺张贵血战汉水死援襄阳（史实）", subtitle: "南宋举国驰援襄阳，全军死战加成", isHistorical: true, effectCode: "deploy_army:nsong:襄阳/武汉:24000:Infantry:汉水援襄死士军|buff:nsong:襄樊铁血孤城:20:32:1.06:16:200|morale:nsong:22"),
                Choice(title: "蒙古调集西域回回炮强破樊城外郭（架空）", subtitle: "蒙古攻城火力大涨强攻汉水防线", isHistorical: false, effectCode: "buff:mongol:回回巨炮破城:32:12:1.10:14:180|tech:mongol:military:60"),
            ],
            conditions: [.atWar("mongol", "nsong"), .anyOf([.armyNearCity(specId: "mongol", keywords: ["襄阳", "武汉", "荆州"], maxHops: 2), .occupiedRatio(attackerSpec: "mongol", victimSpec: "nsong", minRatio: 0.15)])],
            maxYear: 1240
        ),
    ]

    // MARK: - 4. 盛唐 755 安史之乱至藩镇与中兴（+11 条）

    private static let v176TangEvents: [EventSpec] = [
        EventSpec(
            id: "changshan_yan_756",
            scenarioIds: ["tang_755"],
            triggerYear: 756, triggerMonth: 1, minDay: 32,
            title: "颜杲卿颜真卿河北义举 · 十七郡同日归唐",
            headline: "「贼臣何在！」河北义军断绝叛军归路，震撼洛阳叛军后方！",
            dateLabel: "天宝十五载（756）正月",
            body: "当叛军铁蹄席卷中原之际，颜真卿在平原、颜杲卿在常山擎起忠义大旗，河北十七郡纷纷响应，极大拖延了叛军西进长安的步伐！",
            effectSummary: "史实：大唐河北义军牵制叛乱、士气与战争支持度大振！",
            illustration: "scroll_anshi_755",
            actorSpecId: "tang", targetSpecId: nil,
            choices: [
                Choice(title: "嘉奖颜氏河北义军 · 激励天下勤王（史实）", subtitle: "大唐全军士气 +20、部署河东朔方勤王铁骑", isHistorical: true, effectCode: "deploy_army:tang:太原/长安:22000:Cavalry:朔方郭子仪勤王军|morale:tang:20|war_support:tang:18|buff:tang:河北忠义星火:18:22:1.10:0:150"),
                Choice(title: "命哥舒翰坚守潼关绝不轻出野战（架空）", subtitle: "潼关筑垒 8 级保长安无虞！", isHistorical: false, effectCode: "fortify:tang:8|buff:tang:潼关天险固守:12:34:1.0:0:180|stability:tang:14"),
            ],
            conditions: [.nationAlive("tang")],
            maxYear: 762
        ),
        EventSpec(
            id: "mawei_mutiny_756",
            scenarioIds: ["tang_755"],
            triggerYear: 756, triggerMonth: 7, minDay: 78,
            title: "马嵬坡之变与灵武即位 · 大唐中枢再造",
            headline: "龙武禁军哗变马嵬驿，太子李亨北上灵武登基吹响收复两京总号角！",
            dateLabel: "至德元载（756）七月",
            body: "西幸入蜀途中禁军震荡，肃宗在西北重镇灵武集结朔方与安西精锐，重整朝纲，大唐帝国绝境重生！",
            effectSummary: "史实：大唐虽经历短暂动荡但重获朔方精锐与强力军心。",
            illustration: "scroll_anshi_755",
            actorSpecId: "tang", targetSpecId: nil,
            choices: [
                Choice(title: "灵武即位总揽朔方安西铁骑平叛（史实）", subtitle: "召回西北边军精锐反攻长安，安定微降但军力飙升", isHistorical: true, effectCode: "deploy_army:tang:西安/长安/兰州:28000:Cavalry:朔方安西联军主力|stability:tang:-8|buff:tang:灵武中兴锐气:26:20:1.18:0:180|morale:tang:20"),
                Choice(title: "玄宗坐镇成都遥控天下维持旧制（架空）", subtitle: "稳固巴蜀江淮财赋，国库充盈", isHistorical: false, effectCode: "gold_months:tang:4|stability:tang:10|fortify:tang:5"),
            ],
            conditions: [.nationAlive("tang")],
            maxYear: 763
        ),
        EventSpec(
            id: "xiangjisi_changan_757",
            scenarioIds: ["tang_755"],
            triggerYear: 757, triggerMonth: 10, minDay: 165,
            title: "香积寺血战 · 陌刀如墙收复长安！",
            headline: "李嗣业袒胸挥陌刀大呼「今日不以身饵贼，军无孑遗！」一战光复大唐帝都！",
            dateLabel: "至德二载（757）九月",
            body: "香积寺南十里血战，安西陌刀队如铁墙推进，配合回纥轻骑侧翼包抄，一举粉碎十万叛军，长安城百姓夹道痛哭迎王师！",
            effectSummary: "史实：大唐陌刀重步威震天下、长安与关中财赋光复！",
            illustration: "scroll_anshi_755",
            actorSpecId: "tang", targetSpecId: nil,
            choices: [
                Choice(title: "李嗣业陌刀冲阵收复西京长安（史实）", subtitle: "大唐攻防暴涨、国库与安定大幅回升", isHistorical: true, effectCode: "buff:tang:安西陌刀如墙:30:24:1.14:0:180|gold_months:tang:3.5|stability:tang:18|morale:tang:24"),
                Choice(title: "重金犒赏回纥骑兵乘胜横扫洛阳（架空）", subtitle: "联军行军提速 ×1.24 加速平定东都", isHistorical: false, effectCode: "ally:tang:uyghur|gold_months:tang:-2|buff:tang:唐回铁骑追击:26:14:1.24:0:160"),
            ],
            conditions: [.nationAlive("tang")],
            maxYear: 765
        ),
        EventSpec(
            id: "luoyang_recovery_757",
            scenarioIds: ["tang_755"],
            triggerYear: 757, triggerMonth: 12, minDay: 195,
            title: "收复东都洛阳 · 郭子仪再造唐室",
            headline: "王师乘胜克复东都洛阳！南北大运河与江淮漕运重新贯通帝京",
            dateLabel: "至德二载（757）冬",
            body: "随着长安洛阳相继光复，刘晏整顿江南漕运与盐政，大唐财赋与军事补给再度充满生机。",
            effectSummary: "史实：大唐工业产能 +20、漕运畅通、国运稳步回升。",
            illustration: "scroll_anshi_755",
            actorSpecId: "tang", targetSpecId: nil,
            choices: [
                Choice(title: "任刘晏整顿江淮漕运与两京重建（史实）", subtitle: "大唐产能 +20、国库 +4 月岁入", isHistorical: true, effectCode: "ic:tang:20|gold_months:tang:4|stability:tang:14"),
                Choice(title: "一鼓作气挥师北渡黄河尽平范阳（架空）", subtitle: "绝不姑息河朔残敌，彻底根除藩镇隐患", isHistorical: false, effectCode: "buff:tang:渡河尽平范阳:28:18:1.18:0:180|morale:tang:18"),
            ],
            conditions: [.nationAlive("tang")],
            maxYear: 766
        ),
        EventSpec(
            id: "tibet_hexi_crisis_760",
            scenarioIds: ["tang_755"],
            triggerYear: 760, triggerMonth: 8, minDay: 360,
            title: "吐蕃东进陇右 · 河西走廊告急",
            headline: "趁中原兵马东调平叛，赤松德赞亲统高原铁骑横扫陇右逼近泾原！",
            dateLabel: "上元元年（760）八月",
            body: "吐蕃帝国迎来鼎盛黄金期，东取凉州秦州、威胁关中腹地，大唐不得不在东平残叛与西御强蕃之间双线苦战。",
            effectSummary: "史实：吐蕃大举东进攻势凌厉，大唐边防面临空前压力。",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "tibet", targetSpecId: "tang",
            choices: [
                Choice(title: "挥师东取陇右河西问鼎长安门户（史实）", subtitle: "吐蕃向大唐宣战并增编高原重骑", isHistorical: true, effectCode: "war:tibet:tang:0|deploy_army:tibet:拉萨/西宁:24000:Cavalry:吐蕃逻些铁甲精骑|buff:tibet:赤松德赞盛世:26:18:1.16:0:180"),
                Choice(title: "与大唐缔结清水会盟共保丝路贸易（架空）", subtitle: "唐蕃和平通商、双方国库齐涨", isHistorical: false, effectCode: "peace:tibet:tang|pact:tibet:tang:8|gold_months:tibet:3|gold_months:tang:2.5"),
            ],
            conditions: [.nationAlive("tibet"), .nationAlive("tang")],
            maxYear: 775
        ),
        EventSpec(
            id: "heishuo_fanzhen_763",
            scenarioIds: ["tang_755"],
            triggerYear: 763, triggerMonth: 3, minDay: 495,
            title: "安史平定与河朔三镇割据遗患",
            headline: "历时八载大乱终于落幕，然河北藩镇拥兵自重开启中晚唐百年博弈！",
            dateLabel: "广德元年（763）春",
            body: "连年血战令国力大耗，朝廷暂以姑息之策册封降将节度使换取和平，但中枢与强藩的较量才刚刚开始。",
            effectSummary: "史实：大唐兵源恢复但中枢财政分流；架空：借郭子仪李光弼之威强行削藩！",
            illustration: "scroll_anshi_755",
            actorSpecId: "tang", targetSpecId: nil,
            choices: [
                Choice(title: "暂抚河朔息兵养民 · 徐图元和中兴（史实）", subtitle: "恢复人口兵源与民力，国库稳步充实", isHistorical: true, effectCode: "manpower:tang:14|gold_months:tang:3|stability:tang:10"),
                Choice(title: "趁胜以朔方军铁腕改土归流彻底削藩（架空）", subtitle: "短期动荡但换来大唐中央集权产能 +26", isHistorical: false, effectCode: "ic:tang:26|stability:tang:-10|buff:tang:天子亲军削藩:22:22:1.10:0:180"),
            ],
            conditions: [.nationAlive("tang")],
            maxYear: 780
        ),
        EventSpec(
            id: "anxi_lonely_army_766",
            scenarioIds: ["tang_755"],
            triggerYear: 766, triggerMonth: 9, minDay: 610,
            title: "白发安西孤军 · 郭昕死守龟兹四十载",
            headline: "河西断绝音讯杳然，西域安西都护府满头白发的老兵仍高举大唐旗帜铸「大历元宝」！",
            dateLabel: "大历元年（766）",
            body: "即使与长安万里音讯隔绝，郭昕与西域唐军将士依旧在天山南北血战吐蕃数十年，誓死不降，成为中华史册最悲壮的一页。",
            effectSummary: "史实：大唐全军士气与防御信念大涨，牵制吐蕃西线兵力。",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "tang", targetSpecId: "tibet",
            choices: [
                Choice(title: "绕道回纥草原密诏嘉奖安西孤军（史实）", subtitle: "联结回纥牵制吐蕃，大唐军魂士气 +24", isHistorical: true, effectCode: "ally:tang:uyghur|morale:tang:24|buff:tang:安西白发孤忠:20:30:1.08:0:200|war_support:tang:16"),
                Choice(title: "全力整编河西精兵西出凉州打通丝路（架空）", subtitle: "在西北部署反攻主力直指河西走廊", isHistorical: false, effectCode: "deploy_army:tang:兰州/西安:24000:Cavalry:河西光复铁骑军|buff:tang:重开丝绸之路:26:16:1.18:0:180"),
            ],
            conditions: [.nationAlive("tang"), .nationAlive("tibet")],
            maxYear: 790
        ),
        EventSpec(
            id: "nanzhao_reconcile_768",
            scenarioIds: ["tang_755"],
            triggerYear: 768, triggerMonth: 5, minDay: 690,
            title: "韦皋镇蜀 · 苍山会盟唐诏重归于好",
            headline: "剑南西川节度使韦皋以诚招抚南诏异牟寻，西南苍山洱海重归大唐阵营！",
            dateLabel: "西南外交大逆转",
            body: "吐蕃横征暴敛激怒南诏王室，大唐名臣韦皋抓住良机促成「点苍山会盟」，化西南劲敌为夹击吐蕃的铁杆盟友！",
            effectSummary: "史实：大唐与南诏停战结盟，反戈一击重创吐蕃南翼！",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "tang", targetSpecId: "nanzhao",
            choices: [
                Choice(title: "点苍山会盟 · 唐诏结盟南北夹击吐蕃（史实）", subtitle: "唐诏和解锁盟，大唐西南彻底稳固", isHistorical: true, effectCode: "peace:tang:nanzhao|ally:tang:nanzhao|morale:nanzhao:18|war_support:tibet:-12"),
                Choice(title: "南诏继续联蕃抗唐争夺成都平原（架空）", subtitle: "西南战火再起，南诏获山地攻防加成", isHistorical: false, effectCode: "ally:nanzhao:tibet|war:nanzhao:tang:0|buff:nanzhao:苍山劲旅:20:22:1.12:0:160"),
            ],
            conditions: [.nationAlive("tang"), .nationAlive("nanzhao")],
            maxYear: 795
        ),
        EventSpec(
            id: "abbasid_baghdad_trade_765",
            scenarioIds: ["tang_755"],
            triggerYear: 765, triggerMonth: 4, minDay: 560,
            title: "巴格达百年翻译与海上香料之路",
            headline: "阿拔斯王朝定都巴格达筑智慧宫，波斯湾至广州泉州万里海商帆影相望！",
            dateLabel: "阿拔斯黄金纪元",
            body: "怛罗斯之后唐与大食重修丝路旧好，中国造纸术与瓷器西传巴格达，开启阿拉伯帝国的百年学术黄金时代。",
            effectSummary: "史实：阿拔斯与大唐科技、商税同步腾飞。",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "abbasid", targetSpecId: "tang",
            choices: [
                Choice(title: "营建巴格达智慧宫 · 广通大唐海陆商路（史实）", subtitle: "阿拔斯与大唐科研、国库双双大涨", isHistorical: true, effectCode: "pact:abbasid:tang:10|tech:abbasid:economy:70|tech:abbasid:state:60|gold_months:abbasid:4|gold_months:tang:3"),
                Choice(title: "大食重兵东出呼罗珊经略中亚丝路（架空）", subtitle: "阿拔斯在中亚部署重骑军团", isHistorical: false, effectCode: "deploy_army:abbasid:巴格达/撒马尔罕:26000:Cavalry:呼罗珊黑旗铁骑军|buff:abbasid:黑旗东进:22:14:1.15:0:160"),
            ],
            conditions: [.nationAlive("abbasid"), .nationAlive("tang")],
            maxYear: 795
        ),
        EventSpec(
            id: "yuanhe_revival_772",
            scenarioIds: ["tang_755"],
            triggerYear: 772, triggerMonth: 10, minDay: 840,
            title: "李愬雪夜入蔡州 · 元和中兴铁血削藩",
            headline: "大雪封城鹅鸭鸣噪掩铁蹄！李愬奇袭生擒叛帅吴元济，大唐再现中兴气象！",
            dateLabel: "元和中兴传奇",
            body: "裴度督师、李愬奇袭，大唐神策军与忠武军荡平淮西强藩，天下震慑，大唐帝国再度焕发强汉盛唐余晖！",
            effectSummary: "史实：大唐中央产能 +26、安定与军威重回巅峰。",
            illustration: "scroll_anshi_755",
            actorSpecId: "tang", targetSpecId: nil,
            choices: [
                Choice(title: "雪夜袭蔡州 · 敕令天下重振皇纲（史实）", subtitle: "大唐工业 +26、安定 +20、精兵强将气贯长虹", isHistorical: true, effectCode: "ic:tang:26|stability:tang:20|morale:tang:24|buff:tang:元和中兴王师:26:24:1.18:0:200"),
                Choice(title: "轻徭薄赋与民休息延续盛世文风（架空）", subtitle: "大唐文化治政科技大跃升", isHistorical: false, effectCode: "tech:tang:state:75|gold_months:tang:4|stability:tang:18"),
            ],
            conditions: [.nationAlive("tang")],
            maxYear: 810
        ),
        EventSpec(
            id: "guiyijun_hexi_776",
            scenarioIds: ["tang_755"],
            triggerYear: 776, triggerMonth: 6, minDay: 960,
            title: "张议潮敦煌起义 · 归义军光复河西十一州！",
            headline: "沙州义军高举大唐赤旗收复瓜沙甘肃凉州！遣使绕道万里献河西图籍于长安",
            dateLabel: "归义军光复河西",
            body: "当吐蕃内乱国势倾颓，敦煌豪杰张议潮率河西汉胡军民奋起逐蕃，沉寂近百年的河西走廊重回华夏怀抱！",
            effectSummary: "史实：大唐在西北收复战略重镇、吐蕃国运受挫。",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "tang", targetSpecId: "tibet",
            choices: [
                Choice(title: "封张议潮归义军节度使 · 全力收复河西（史实）", subtitle: "西北增编归义军精锐、吐蕃士气 −18", isHistorical: true, effectCode: "deploy_army:tang:敦煌/兰州/西安:24000:Cavalry:敦煌归义军铁骑|buff:tang:归义军光复河西:26:20:1.18:0:180|morale:tibet:-18"),
                Choice(title: "与吐蕃划定河西商贸共管区永息边烽（架空）", subtitle: "唐蕃百年停战互市，国库大增", isHistorical: false, effectCode: "peace:tang:tibet|pact:tang:tibet:10|gold_months:tang:3|gold_months:tibet:3"),
            ],
            conditions: [.nationAlive("tang"), .nationAlive("tibet")],
            maxYear: 820
        ),
    ]

    // MARK: - 5. 三国 208 赤壁风云至北伐归晋完整链（+11 条）

    private static let v176SanguoEvents: [EventSpec] = [
        EventSpec(
            id: "changban_zhaoyun_208",
            scenarioIds: ["sanguo_208"],
            triggerYear: 208, triggerMonth: 10, minDay: 14,
            title: "当阳长坂坡 · 赵云单骑救主与张飞喝断桥梁",
            headline: "五千虎豹骑星夜急追！常山赵子龙七进七出护幼主，燕人张翼德横矛当阳桥！",
            dateLabel: "建安十三年（208）十月",
            body: "曹操率精骑昼夜三百里奇袭当阳，刘备军民危在旦夕。赵云奋勇血战保得中枢血脉，张飞断桥疑兵阻住曹军追锋！",
            effectSummary: "史实：刘备保全精锐骨干部队、士气飙升；曹操虎豹骑威震荆襄。",
            illustration: "event_chibi_208",
            actorSpecId: "liubei", targetSpecId: "caowei",
            choices: [
                Choice(title: "赵云血战突围 · 张飞横矛保江夏（史实）", subtitle: "刘备获坚韧防御加成、编组江夏白毦精兵", isHistorical: true, effectCode: "deploy_army:liubei:江夏/武汉/荆州:16000:Infantry:昭烈白毦亲卫军|buff:liubei:长坂忠勇军魂:18:28:1.12:0:140|morale:liubei:22"),
                Choice(title: "曹操遣虎豹骑全力合围不给刘备喘息（架空）", subtitle: "曹魏精骑疾行 ×1.25 猛攻江夏", isHistorical: false, effectCode: "deploy_army:caowei:襄阳/许昌:22000:Cavalry:大魏虎豹铁骑|buff:caowei:虎豹急追:26:10:1.25:0:120"),
            ],
            conditions: [.nationAlive("liubei"), .nationAlive("caowei")],
            maxYear: 214
        ),
        EventSpec(
            id: "zhuge_sun_alliance_208",
            scenarioIds: ["sanguo_208"],
            triggerYear: 208, triggerMonth: 11, minDay: 24,
            title: "舌战群儒 · 孙刘联盟共拒强曹",
            headline: "诸葛亮单骑渡江激周瑜、鲁肃力排降议！孙权拔剑砍案誓言「再言降曹者如此案」！",
            dateLabel: "建安十三年（208）十一月",
            body: "面对曹操八十万大军压境的威吓书，江东文臣主降者众。诸葛亮与鲁肃、周瑜共定联手抗曹大计，决定三足鼎立命运的孙刘铁盟由此诞生！",
            effectSummary: "史实：孙吴与刘备缔结抗曹铁盟、水陆军势大涨；架空：孙权观望保江东！",
            illustration: "event_chibi_208",
            actorSpecId: "sunwu", targetSpecId: "caowei",
            choices: [
                Choice(title: "拔剑砍案 · 缔结孙刘联盟决战赤壁！（史实）", subtitle: "孙刘锁盟并共向曹魏宣战，江东楼船水师出击", isHistorical: true, effectCode: "peace:sunwu:liubei|ally:sunwu:liubei|war:sunwu:caowei:1|lock_war:caowei:sunwu:212|buff:sunwu:江东决战楼船:20:20:1.10:30:160|morale:sunwu:22"),
                Choice(title: "张昭主和 · 孙权保境安民静观荆襄之变（架空）", subtitle: "江东免于大战损耗、财赋大增", isHistorical: false, effectCode: "pact:sunwu:caowei:4|gold_months:sunwu:4|fortify:sunwu:6"),
            ],
            conditions: [.nationAlive("sunwu"), .nationAlive("liubei"), .nationAlive("caowei")],
            maxYear: 214
        ),
        EventSpec(
            id: "jingnan_four_commanderies_209",
            scenarioIds: ["sanguo_208"],
            triggerYear: 209, triggerMonth: 3, minDay: 110,
            title: "智取荆南四郡 · 刘备初获立足之本",
            headline: "赤壁烽烟未散，诸葛亮率关张赵闪电收服武陵、长沙、桂阳、零陵四郡！",
            dateLabel: "建安十四年（209）春",
            body: "趁曹军北退、周瑜与曹仁激战南郡之际，刘备迅速平定荆南四郡并收降黄忠魏延，终于拥有了自己的第一块稳固基业。",
            effectSummary: "史实：刘备财赋兵源与工业产能大幅跃升，隆中对迈出关键一步。",
            illustration: "event_chibi_208",
            actorSpecId: "liubei", targetSpecId: nil,
            choices: [
                Choice(title: "收编荆南四郡 · 拔擢黄忠魏延壮大主力（史实）", subtitle: "刘备产能 +18、国库 +3.5 月、兵源大增", isHistorical: true, effectCode: "ic:liubei:18|gold_months:liubei:3.5|manpower:liubei:16|deploy_army:liubei:长沙/荆州/江夏:18000:Infantry:荆南神射精锐军"),
                Choice(title: "借江陵通道与孙吴共分荆州永修盟好（架空）", subtitle: "孙刘深度互信、长期同盟不裂", isHistorical: false, effectCode: "pact:liubei:sunwu:10|ally:liubei:sunwu|gold_months:liubei:2|gold_months:sunwu:2"),
            ],
            conditions: [.nationAlive("liubei")],
            maxYear: 216
        ),
        EventSpec(
            id: "zhouyu_two_kingdoms_210",
            scenarioIds: ["sanguo_208"],
            triggerYear: 210, triggerMonth: 10, minDay: 245,
            title: "二分天下策 · 巴丘星陨还是西取巴蜀？",
            headline: "大都督周瑜力主假道伐蜀、跨有长江全流与曹操二分天下！",
            dateLabel: "建安十五年（210）",
            body: "周瑜深谋远虑，欲先吞益州再联马超北伐曹操。历史中周瑜英年早逝于巴丘，但若周郎健在挥师西进，三国将瞬间变为南北二朝！",
            effectSummary: "史实：鲁肃接任都督维持孙刘抗曹大局；架空：周瑜健在率江东精锐西伐益州！",
            illustration: "event_chibi_208",
            actorSpecId: "sunwu", targetSpecId: "liuzhang",
            choices: [
                Choice(title: "鲁肃代督 · 借荆州稳固孙刘抗曹大局（史实）", subtitle: "孙吴与刘备稳固同盟、治政与水师齐进", isHistorical: true, effectCode: "ally:sunwu:liubei|tech:sunwu:naval:55|stability:sunwu:14"),
                Choice(title: "周瑜力排众议 · 亲率水陆精锐西进夺蜀！（架空）", subtitle: "孙吴向益州刘璋宣战，开启二分天下雄图", isHistorical: false, effectCode: "war:sunwu:liuzhang:0|buff:sunwu:周郎二分天下:28:18:1.20:24:180|morale:sunwu:22"),
            ],
            conditions: [.nationAlive("sunwu"), .nationAlive("liuzhang")],
            maxYear: 218
        ),
        EventSpec(
            id: "jiameng_pass_machao_214",
            scenarioIds: ["sanguo_208"],
            triggerYear: 214, triggerMonth: 5, minDay: 490,
            title: "葭萌关挑灯夜战 · 锦马超归附西蜀",
            headline: "张飞马超百回合大战葭萌关！神威天将军率西凉铁骑归降，成都望风开城！",
            dateLabel: "建安十九年（214）五月",
            body: "西凉勇将马超归附刘备后兵临成都城下，益州震动，刘备终成跨有荆益之势，天下三分格局正式定型！",
            effectSummary: "史实：刘备收编西凉铁骑精锐并极大提升西线战力。",
            illustration: "scroll_guandu_200",
            actorSpecId: "liubei", targetSpecId: "liuzhang",
            choices: [
                Choice(title: "招抚锦马超 · 整编西凉铁骑震慑成都（史实）", subtitle: "刘备部署西凉铁骑精锐、攻城与士气暴涨", isHistorical: true, effectCode: "deploy_army:liubei:成都/汉中/重庆:20000:Cavalry:神威西凉铁骑军|buff:liubei:锦马超归汉:24:16:1.18:0:160|morale:liuzhang:-18"),
                Choice(title: "怀柔蜀中士族和平受降安抚巴蜀（架空）", subtitle: "益州民心归附、财政与产能大涨", isHistorical: false, effectCode: "ic:liubei:20|gold_months:liubei:3.5|stability:liubei:16"),
            ],
            conditions: [.nationAlive("liubei")],
            maxYear: 222
        ),
        EventSpec(
            id: "xiaoyaojin_215",
            scenarioIds: ["sanguo_208"],
            triggerYear: 215, triggerMonth: 8, minDay: 565,
            title: "张辽威震逍遥津 · 八百死士破十万江东军",
            headline: "「江东小儿闻张辽之名不敢夜啼！」合肥城下八百铁骑两度突阵杀穿中军！",
            dateLabel: "建安二十年（215）八月",
            body: "趁曹操西征汉中，孙权亲率十万大军围攻合肥。张辽与李典、乐进齐心死战，以八百敢死队破晓奇袭，铸就冷兵器时代以少胜多巅峰传奇！",
            effectSummary: "史实：曹魏江淮防线固若金汤、张辽威震逍遥津；架空：孙权亲军强克合肥直指中原！",
            illustration: "scroll_guandu_200",
            actorSpecId: "caowei", targetSpecId: "sunwu",
            choices: [
                Choice(title: "张辽八百勇士破晓突袭逍遥津（史实）", subtitle: "曹魏防御与突击暴涨、重挫孙吴士气 −18", isHistorical: true, effectCode: "fortify:caowei:7|buff:caowei:张文远威震逍遥津:28:30:1.18:0:160|morale:sunwu:-18"),
                Choice(title: "江东重盾水陆并进强攻克复合肥（架空）", subtitle: "孙吴突破淮南防线、士气大振", isHistorical: false, effectCode: "buff:sunwu:江东克合肥:24:16:1.14:0:150|morale:sunwu:18"),
            ],
            conditions: [.atWar("caowei", "sunwu")],
            maxYear: 225
        ),
        EventSpec(
            id: "flood_seven_armies_219",
            scenarioIds: ["sanguo_208"],
            triggerYear: 219, triggerMonth: 8, minDay: 790,
            title: "水淹七军 · 关羽威震华夏！",
            headline: "汉水秋霖暴涨！关云长乘大船尽降于禁七军、斩庞德围樊城，曹操震恐议迁许都！",
            dateLabel: "建安二十四年（219）八月",
            body: "刘备进位汉中王后，关羽自江陵北伐襄樊，借天时大水全歼曹魏援军三万，威震华夏！曹魏君臣大骇，司马懿献计暗联江东袭取荆州后背！",
            effectSummary: "史实：关羽威震中原攻势登顶，但孙吴暗中窥伺江陵后方！",
            illustration: "scroll_guandu_200",
            actorSpecId: "liubei", targetSpecId: "caowei",
            choices: [
                Choice(title: "借汉水秋汛水淹七军 · 进逼许昌！（史实）", subtitle: "蜀汉攻势 +32%、重挫曹魏士气 −18", isHistorical: true, effectCode: "buff:liubei:武圣威震华夏:32:18:1.18:0:160|morale:caowei:-18|war_support:liubei:18"),
                Choice(title: "见好就收巩固襄樊并严防江东偷袭（架空）", subtitle: "荆州筑垒 7 级绝不给吕蒙可乘之机！", isHistorical: false, effectCode: "fortify:liubei:7|buff:liubei:荆襄铜墙铁壁:16:32:1.05:0:180"),
            ],
            conditions: [.atWar("liubei", "caowei")],
            maxYear: 228
        ),
        EventSpec(
            id: "baidi_entrustment_223",
            scenarioIds: ["sanguo_208"],
            triggerYear: 223, triggerMonth: 4, minDay: 1020,
            title: "白帝城托孤 · 诸葛亮重修吴好专事中原",
            headline: "「鞠躬尽瘁，死而后已！」丞相独撑蜀汉江山，遣邓芝出使江东重续孙刘联盟！",
            dateLabel: "章武三年（223）四月",
            body: "夷陵之败后蜀汉元气大伤，诸葛亮秉政励精图治、务农殖谷，复派邓芝出使东吴重结盟好，以一州之力图谋北伐中原。",
            effectSummary: "史实：蜀吴停战复盟、蜀汉内政产能与安定强势复苏。",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "liubei", targetSpecId: "sunwu",
            choices: [
                Choice(title: "邓芝使吴复盟 · 务农殖谷闭境息民（史实）", subtitle: "蜀吴停战结盟、蜀汉财政产能与安定大复", isHistorical: true, effectCode: "peace:liubei:sunwu|ally:liubei:sunwu|ic:liubei:20|gold_months:liubei:3.5|stability:liubei:18"),
                Choice(title: "重整白毦与无当飞军再讨江东雪耻（架空）", subtitle: "蜀吴续战，蜀汉悲愤死战加成", isHistorical: false, effectCode: "war:liubei:sunwu:0|buff:liubei:白帝雪耻死战:26:20:1.12:0:180"),
            ],
            conditions: [.nationAlive("liubei"), .nationAlive("sunwu")],
            maxYear: 235
        ),
        EventSpec(
            id: "nanman_seven_captures_225",
            scenarioIds: ["sanguo_208"],
            triggerYear: 225, triggerMonth: 5, minDay: 1120,
            title: "五月渡泸 · 诸葛亮七擒孟获平定南中",
            headline: "攻心为上、攻城为下！平定南中后蜀汉尽收金银丹漆战马与无当飞军！",
            dateLabel: "建兴三年（225）",
            body: "诸葛亮南征深入不毛，以宽仁怀柔收服南中豪强，编组精锐「无当飞军」，为连续北伐曹魏彻底稳固大后方。",
            effectSummary: "史实：蜀汉编成无当飞军、财赋与兵源大增。",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "liubei", targetSpecId: nil,
            choices: [
                Choice(title: "攻心怀柔收服南中 · 编成无当飞军（史实）", subtitle: "部署无当飞军、国库 +4 月、兵源 +14%", isHistorical: true, effectCode: "deploy_army:liubei:昆明/成都:20000:Infantry:蜀汉无当飞军|gold_months:liubei:4|manpower:liubei:14|stability:liubei:14"),
                Choice(title: "在南中兴建铁冶盐井全力扩军备战（架空）", subtitle: "蜀汉军工产能 +22", isHistorical: false, effectCode: "ic:liubei:22|tech:liubei:military:55"),
            ],
            conditions: [.nationAlive("liubei")],
            maxYear: 238
        ),
        EventSpec(
            id: "northern_expedition_qishan_228",
            scenarioIds: ["sanguo_208"],
            triggerYear: 228, triggerMonth: 2, minDay: 1240,
            title: "《出师表》六出祁山 · 木牛流马连弩北伐",
            headline: "「北定中原，庶竭驽钝，兴复汉室，还于旧都！」诸葛亮统十万大军兵出祁山震动关中！",
            dateLabel: "建兴六年（228）春",
            body: "天水、南安、安定三郡望风响应！曹魏朝野大震，急调张郃与司马懿驰援陇右，汉魏宿命决战在秦岭祁山间熊熊燃起！",
            effectSummary: "史实：蜀汉北伐曹魏、连弩精锐与军魂拉满；曹魏司马懿重兵迎战。",
            illustration: "scroll_guandu_200",
            actorSpecId: "liubei", targetSpecId: "caowei",
            choices: [
                Choice(title: "亲颁《出师表》 · 兵出祁山北伐中原（史实）", subtitle: "蜀汉向曹魏宣战并获元戎连弩突击加成", isHistorical: true, effectCode: "war:liubei:caowei:0|lock_war:liubei:caowei:236|buff:liubei:出师表祁山北伐:26:22:1.16:0:200|tech:liubei:military:55|morale:liubei:24"),
                Choice(title: "采纳魏延子午谷奇谋五千精兵直袭长安！（架空）", subtitle: "高风险极速奔袭关中，攻势 +34% 行军 ×1.30！", isHistorical: false, effectCode: "war:liubei:caowei:0|deploy_army:liubei:汉中/成都:18000:Cavalry:魏延子午谷奇兵|buff:liubei:子午谷惊天奇袭:34:8:1.30:0:150"),
            ],
            conditions: [.nationAlive("liubei"), .nationAlive("caowei")],
            maxYear: 245
        ),
        EventSpec(
            id: "wuzhangyuan_234",
            scenarioIds: ["sanguo_208"],
            triggerYear: 234, triggerMonth: 8, minDay: 1460,
            title: "秋风五丈原 · 渭南屯田终局对峙",
            headline: "渭水南北十万大军屯田死峙！武侯遣使赠巾帼激战，仲达坚壁不出耗尽蜀汉粮草",
            dateLabel: "建兴十二年（234）秋",
            body: "诸葛亮与司马懿在五丈原展开决定三国最终归属的巅峰智力较量：是蜀汉克复关中兴复汉室，还是曹魏稳守待变开启西晋一统？",
            effectSummary: "史实：双方进入大决战巅峰，曹魏防御厚重而蜀汉士气悲壮。",
            illustration: "scroll_guandu_200",
            actorSpecId: "caowei", targetSpecId: "liubei",
            choices: [
                Choice(title: "司马懿深沟高垒坚壁拒战 · 消耗蜀军（史实）", subtitle: "曹魏关中筑垒防御 +30%，蜀汉后勤承压", isHistorical: true, effectCode: "fortify:caowei:7|buff:caowei:仲达渭南坚壁:14:30:1.0:0:200|gold_months:liubei:-2"),
                Choice(title: "天佑武侯克复长安 · 汉室中兴！（架空）", subtitle: "蜀汉大军如破竹冲垮渭水防线", isHistorical: false, effectCode: "buff:liubei:五丈原星光不灭:34:24:1.20:0:200|morale:liubei:28"),
            ],
            conditions: [.atWar("liubei", "caowei")],
            maxYear: 250
        ),
    ]

    // MARK: - 6. 战国 260 BCE 长平血战至秦灭六国完整链（+11 条）

    private static let v176ZhanguoEvents: [EventSpec] = [
        EventSpec(
            id: "fan_ju_strategy_260bce",
            scenarioIds: ["zhanguo_260bce"],
            triggerYear: -260, triggerMonth: 4, minDay: 22,
            title: "范雎「远交近攻」国策 · 秦破关东合纵",
            headline: "「王不如远交而近攻，得寸则王之寸，得尺亦王之尺也！」秦昭襄王定下吞并六国总蓝图",
            dateLabel: "前 260 年春",
            body: "范雎废黜旧贵权柄、确立远交齐楚近攻韩魏赵的铁血大战略，让秦国每一寸扩张都牢牢并入郡县版图！",
            effectSummary: "史实：秦与远方齐国暂修盟好、倾全力猛攻韩赵魏，产能与外交双涨。",
            illustration: "scroll_changping_260bce",
            actorSpecId: "qin", targetSpecId: "qi",
            choices: [
                Choice(title: "推行「远交近攻」 · 结好齐国专攻三晋（史实）", subtitle: "秦齐缔结十年互不侵犯、秦国集权产能 +18", isHistorical: true, effectCode: "pact:qin:qi:10|peace:qin:qi|ic:qin:18|buff:qin:远交近攻国策:20:14:1.12:0:180"),
                Choice(title: "齐国识破秦谋断然拒约联合三晋抗秦（架空）", subtitle: "关东大国警醒，齐赵魏提前联防", isHistorical: false, effectCode: "ally:qi:zhao|ally:qi:wei|morale:qi:16|morale:zhao:14"),
            ],
            conditions: [.nationAlive("qin"), .nationAlive("qi")],
            maxYear: -245
        ),
        EventSpec(
            id: "changping_starve_260bce",
            scenarioIds: ["zhanguo_260bce"],
            triggerYear: -260, triggerMonth: 9, minDay: 68,
            title: "长平绝粮 · 武安君白起合围上党！",
            headline: "秦以反间计令赵括代廉颇出战！白起奇兵两万五千切断赵军粮道四十六日",
            dateLabel: "前 260 年九月",
            body: "秦昭襄王亲赴河内尽发十五岁以上男子充军死堵粮道，长平大决战将直接决定谁能称雄华夏！",
            effectSummary: "史实：白起合围重创赵军补给与士气；架空：廉颇稳守高壁挫败秦军粮耗！",
            illustration: "scroll_changping_260bce",
            actorSpecId: "qin", targetSpecId: "zhao",
            choices: [
                Choice(title: "白起奇兵断粮合围 · 铸就长平大胜（史实）", subtitle: "焦土截断上党粮道、秦锐士攻势 +30%、赵士气 −20", isHistorical: true, effectCode: "scorch_province:太原/邯郸:45|buff:qin:武安君长平绝杀:30:18:1.16:0:160|morale:zhao:-20"),
                Choice(title: "赵王识破反间 · 坚持信任廉颇高壁拒守（架空）", subtitle: "赵军铁壁耗垮秦军后勤，保住四十万关东精锐！", isHistorical: false, effectCode: "fortify:zhao:7|buff:zhao:廉颇老成铁壁:16:32:1.05:0:180|gold_months:qin:-2.5"),
            ],
            conditions: [.atWar("qin", "zhao")],
            maxYear: -250
        ),
        EventSpec(
            id: "handan_siege_relief_257bce",
            scenarioIds: ["zhanguo_260bce"],
            triggerYear: -257, triggerMonth: 12, minDay: 190,
            title: "邯郸城下大破秦军 · 楚魏合纵奇迹救赵",
            headline: "信陵君与春申君十万援军南北齐至！毛遂自荐促成楚赵合盟，秦军大败西退！",
            dateLabel: "前 257 年冬",
            body: "长平惨败后秦军乘胜围攻邯郸长达一年，赵国军民宁死不降，终等来魏国信陵君与楚国春申君联手破秦，为六国续命三十年！",
            effectSummary: "史实：赵魏楚铁盟击退秦军、邯郸转危为安。",
            illustration: "scroll_changping_260bce",
            actorSpecId: "wei", targetSpecId: "qin",
            choices: [
                Choice(title: "魏楚合军破秦于邯郸城下（史实）", subtitle: "赵魏楚联手援救邯郸、秦军攻势受挫", isHistorical: true, effectCode: "ally:zhao:wei|ally:zhao:chu|deploy_army:wei:开封/邯郸:20000:Infantry:魏武卒救赵精兵|buff:zhao:邯郸死守生还:22:28:1.10:0:180|morale:qin:-14"),
                Choice(title: "魏王观望按兵不动 · 坐视秦军强破邯郸（架空）", subtitle: "秦军猛攻关东再无阻挡", isHistorical: false, effectCode: "buff:qin:乘胜席卷三晋:26:12:1.18:0:160"),
            ],
            conditions: [.nationAlive("zhao"), .nationAlive("wei"), .nationAlive("qin")],
            maxYear: -245
        ),
        EventSpec(
            id: "qi_tian_dan_legacy_254bce",
            scenarioIds: ["zhanguo_260bce"],
            triggerYear: -254, triggerMonth: 5, minDay: 295,
            title: "临淄稷下学宫与齐国海盐之富",
            headline: "齐国坐拥渤海鱼盐铁冶与稷下百家文脉，但究竟是坐山观虎还是挥师抗秦？",
            dateLabel: "前 254 年",
            body: "齐国四十年不兴刀兵，国库充盈甲于东方，却因「后胜受秦贿」坐视五国被逐个击破。如今齐王面临最后醒悟契机！",
            effectSummary: "史实：齐国财源滚滚却偏安自保；架空：齐王重振技击之士统率合纵西进！",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "qi", targetSpecId: "qin",
            choices: [
                Choice(title: "崇文息兵 · 坐享临淄海盐巨富（史实）", subtitle: "齐国国库 +5 月岁入、治政科技大进", isHistorical: true, effectCode: "gold_months:qi:5|tech:qi:economy:60|stability:qi:16"),
                Choice(title: "诛杀秦谍后胜 · 齐国技击精兵西出抗秦！（架空）", subtitle: "齐国与楚赵合纵并编组十万技击军！", isHistorical: false, effectCode: "ally:qi:chu|ally:qi:zhao|deploy_army:qi:济南/青岛:26000:Infantry:齐国临淄技击精锐|war:qi:qin:1"),
            ],
            conditions: [.nationAlive("qi"), .nationAlive("qin")],
            maxYear: -230
        ),
        EventSpec(
            id: "hezhong_hanguguan_247bce",
            scenarioIds: ["zhanguo_260bce"],
            triggerYear: -247, triggerMonth: 5, minDay: 495,
            title: "河外大捷 · 信陵君率五国联军逼至函谷关！",
            headline: "魏赵韩楚燕五国合纵最后一搏！信陵君河外大破蒙骜，秦军闭函谷关不敢出！",
            dateLabel: "前 247 年五月",
            body: "这是战国史上六国联军最后一次震撼关中的辉煌大胜：若五国乘胜攻破函谷关，历史将被彻底改写！",
            effectSummary: "史实：五国联军重挫秦军于河外；架空：一举破关入咸阳改写华夏史！",
            illustration: "scroll_changping_260bce",
            actorSpecId: "wei", targetSpecId: "qin",
            choices: [
                Choice(title: "五国合纵大破秦军于河外（史实）", subtitle: "魏赵韩楚联军士气暴涨、秦军暂时退守函谷", isHistorical: true, effectCode: "ally:wei:zhao|ally:wei:han|ally:wei:chu|buff:wei:信陵君河外大捷:28:22:1.18:0:180|morale:qin:-16|fortify:qin:6"),
                Choice(title: "秦用重金行反间计离间魏王罢黜信陵君（架空）", subtitle: "瓦解五国同盟、秦国重掌主动权", isHistorical: false, effectCode: "gold_months:qin:-2|morale:wei:-18|buff:qin:离间破纵:22:14:1.12:0:150"),
            ],
            conditions: [.nationAlive("wei"), .nationAlive("qin")],
            maxYear: -235
        ),
        EventSpec(
            id: "zhengguo_canal_boom_242bce",
            scenarioIds: ["zhanguo_260bce"],
            triggerYear: -242, triggerMonth: 6, minDay: 640,
            title: "郑国渠竣工 · 关中沃野千里无凶年！",
            headline: "韩国疲秦之计反成强秦基业！引泾入洛灌溉四万顷盐碱地，秦国粮产冠绝天下",
            dateLabel: "前 242 年",
            body: "水利工程郑国渠完工后，关中平原彻底成为取之不尽的超级粮仓，为秦王嬴政十年灭六国提供了压倒性的后勤保障。",
            effectSummary: "史实：秦国工业产能 +28、人口兵源 +16%、国库充盈。",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "qin", targetSpecId: "han",
            choices: [
                Choice(title: "大兴郑国渠与都江堰 · 奠定一统粮仓（史实）", subtitle: "秦产能 +28、兵源 +16%、国库 +4 月岁入", isHistorical: true, effectCode: "ic:qin:28|manpower:qin:16|gold_months:qin:4|stability:qin:14"),
                Choice(title: "顺势颁布《逐客令》重用宗室保守派（架空）", subtitle: "丧失部分外客奇才但内部权贵稳固", isHistorical: false, effectCode: "stability:qin:18|ic:qin:8"),
            ],
            conditions: [.nationAlive("qin")],
            maxYear: -225
        ),
        EventSpec(
            id: "limu_north_xiongnu_240bce",
            scenarioIds: ["zhanguo_260bce"],
            triggerYear: -240, triggerMonth: 9, minDay: 720,
            title: "李牧雁门大破匈奴 · 十余岁不敢近赵边城",
            headline: "厚赏养兵、诱敌深入！赵国名将李牧以十三万步骑一战歼匈奴十万余骑！",
            dateLabel: "前 240 年秋",
            body: "在雁门代郡塞外，李牧多年隐忍示弱待敌松懈，终以选车千三百乘、毅骑万三千匹一举击溃单于主力，威震大漠！",
            effectSummary: "史实：赵国边军战神李牧横空出世，大破匈奴并稳固北疆！",
            illustration: "scroll_changping_260bce",
            actorSpecId: "zhao", targetSpecId: "xiongnu",
            choices: [
                Choice(title: "雁门诱敌全歼匈奴精骑（史实）", subtitle: "赵国部署李牧边防骑射军团，威震漠南", isHistorical: true, effectCode: "deploy_army:zhao:太原/呼和浩特/邯郸:22000:Cavalry:李牧雁门边防铁骑|buff:zhao:李牧塞外威震:28:26:1.22:0:180|morale:xiongnu:-20"),
                Choice(title: "匈奴避赵锐锋转而西扰秦国陇西（架空）", subtitle: "匈奴奇袭秦国北翼，牵制秦军东出", isHistorical: false, effectCode: "war:xiongnu:qin:0|buff:xiongnu:漠南铁骑袭秦:24:12:1.24:0:160"),
            ],
            conditions: [.nationAlive("zhao"), .nationAlive("xiongnu")],
            maxYear: -226
        ),
        EventSpec(
            id: "qin_conquer_han_230bce",
            scenarioIds: ["zhanguo_260bce"],
            triggerYear: -230, triggerMonth: 6, minDay: 960,
            title: "内史腾灭韩 · 秦扫六合第一剑！",
            headline: "嬴政亲政发兵十万直取新郑，六国首块多米诺骨牌轰然倒下！",
            dateLabel: "前 230 年",
            body: "养精蓄锐十余载后，秦国终于挥出统一六合的第一记重剑，先拔三晋门户韩国，置颍川郡，剑锋直指邯郸大梁！",
            effectSummary: "史实：秦向韩宣战并获铁血灭国攻势；架空：韩国割地求存拖延时间。",
            illustration: "scroll_changping_260bce",
            actorSpecId: "qin", targetSpecId: "han",
            choices: [
                Choice(title: "内史腾疾攻新郑 · 揭开十年统一序幕（史实）", subtitle: "秦对韩锁战总攻，大秦锐士攻城暴涨", isHistorical: true, effectCode: "war:qin:han:0|lock_war:qin:han:-220|buff:qin:扫六合首剑:28:16:1.20:0:180|morale:qin:20"),
                Choice(title: "韩非使秦说降 · 韩国献南阳城邑称臣（架空）", subtitle: "韩国沦为秦附庸暂保宗庙", isHistorical: false, effectCode: "vassal:qin:han|cede:han:qin:30|peace:qin:han"),
            ],
            conditions: [.nationAlive("qin"), .nationAlive("han")],
            maxYear: -220
        ),
        EventSpec(
            id: "wangjian_chu_600k_224bce",
            scenarioIds: ["zhanguo_260bce"],
            triggerYear: -224, triggerMonth: 5, minDay: 1120,
            title: "王翦六十万大军平楚 · 项燕死战淮南",
            headline: "「非六十万不可！」老将王翦休兵养锐一年一举破楚，终结八百年荆楚雄风！",
            dateLabel: "前 224 年",
            body: "李信二十万轻进遭项燕反杀后，嬴政亲赴频阳请出老将王翦，倾全秦之力六十万大军南下与项燕在蕲南展开战国最终大决战！",
            effectSummary: "史实：秦楚倾国决战锁战，秦增编王翦大军，楚军项燕背水死战！",
            illustration: "scroll_changping_260bce",
            actorSpecId: "qin", targetSpecId: "chu",
            choices: [
                Choice(title: "倾举国六十万托付王翦决战淮南（史实）", subtitle: "秦部署王翦平楚大军并锁战，势如破竹", isHistorical: true, effectCode: "war:qin:chu:0|lock_war:qin:chu:-215|deploy_army:qin:西安/咸阳/洛阳:36000:Infantry:王翦六十万平楚军|buff:qin:王翦老成破楚:32:22:1.16:0:200|buff:chu:项燕亡秦必楚:22:28:1.10:0:180"),
                Choice(title: "项燕联合齐燕残军在淮水大破秦师！（架空）", subtitle: "楚国重演长平反杀奇迹，南北分庭抗礼！", isHistorical: false, effectCode: "ally:chu:qi|buff:chu:淮南逆转破秦:32:26:1.20:0:200|morale:qin:-20"),
            ],
            conditions: [.nationAlive("qin"), .nationAlive("chu")],
            maxYear: -215
        ),
        EventSpec(
            id: "mengtian_north_xiongnu_215bce",
            scenarioIds: ["zhanguo_260bce"],
            triggerYear: -221, triggerMonth: 10, minDay: 1240,
            title: "六王毕四海一 · 书同文车同轨与蒙恬北伐",
            headline: "始皇帝废分封行郡县、筑万里长城！蒙恬三十万铁军北击匈奴收复河南地！",
            dateLabel: "前 221 年",
            body: "历经五百年春秋战国血火洗礼，华夏文明迎来首个大一统郡县帝国，铁骑北却匈奴七百余里，万里长城巍然屹立！",
            effectSummary: "史实：大秦国运、产能与国防工事登顶，并可发兵北击匈奴！",
            illustration: "scroll_changping_260bce",
            actorSpecId: "qin", targetSpecId: "xiongnu",
            choices: [
                Choice(title: "颁行郡县书同文 · 遣蒙恬北逐匈奴收河套（史实）", subtitle: "秦产能 +35、边防筑垒 8 级并向匈奴出击", isHistorical: true, effectCode: "ic:qin:35|fortify:qin:8|deploy_army:qin:咸阳/西安/太原:30000:Cavalry:蒙恬北伐长城军团|war:qin:xiongnu:0|stability:qin:20"),
                Choice(title: "息兵休民推行宽政稳固大一统新朝（架空）", subtitle: "人口财政繁荣，奠定百代长治久安", isHistorical: false, effectCode: "manpower:qin:20|gold_months:qin:5|stability:qin:25"),
            ],
            conditions: [.nationAlive("qin"), .provinceCountAtLeast(specId: "qin", minCount: 12)],
            maxYear: -205
        ),
        EventSpec(
            id: "baiyue_lingnan_219bce",
            scenarioIds: ["zhanguo_260bce"],
            triggerYear: -222, triggerMonth: 4, minDay: 1180,
            title: "开凿灵渠 · 屠睢赵佗南下平定岭南",
            headline: "连通湘江漓江水系！大秦楼船辎重直入百越，岭南自此纳入华夏版图",
            dateLabel: "前 222 年",
            body: "为解决岭南五岭转运之难，史禄巧凿灵渠沟通长江与珠江水系，秦军得以源源不断南下经略百越。",
            effectSummary: "史实：秦国水运与南方攻势大进；百越依托五岭密林顽强阻击。",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "qin", targetSpecId: "baiyue",
            choices: [
                Choice(title: "开凿灵渠连通湘漓 · 南平百越置三郡（史实）", subtitle: "秦对百越宣战并获水陆补给加成", isHistorical: true, effectCode: "war:qin:baiyue:0|buff:qin:灵渠转运平越:24:16:1.16:16:180|tech:qin:economy:45"),
                Choice(title: "百越诸部联合五岭设伏重创南征军（架空）", subtitle: "百越山地密林防御 +32%", isHistorical: false, effectCode: "fortify:baiyue:6|buff:baiyue:五岭丛林伏击:20:32:1.12:0:180"),
            ],
            conditions: [.nationAlive("qin"), .nationAlive("baiyue")],
            maxYear: -210
        ),
    ]
}
