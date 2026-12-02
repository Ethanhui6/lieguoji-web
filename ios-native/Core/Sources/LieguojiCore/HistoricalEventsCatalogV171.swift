import Foundation

/// v17.1.0 重大因果历史事件大扩展（新增 110 条交互多分支因果事件，全目录突破 271 条）：
/// - 覆盖全部 12 大官方剧本（二战欧洲 1936/1939、民国抗战 1931、二战亚太 1941、一战 1914、拿破仑 1812、冷战 1950、战国/三国/盛唐/宋金/日本战国）；
/// - 全部采用新因果算子（`create_puppet` / `cede_region` / `fortify` / `neutral` / `tech` / `rename` / `manpower`）与传统外交军事算子，确保每一项历史抉择都在地图、政权、城防、科技与兵势上落地真实因果；
/// - 100% 满足史实+架空双分支（≥2 项选择）、有效 `actorSpecId`/`targetSpecId` 与 52 幅内置高清回退插图键（联网时优先加载服务器专属高清史图）。
extension HistoricalEvents {

    static let expandedEventsV171: [EventSpec] =
        v171WW2EuropeEvents
        + v171China1931Events
        + v171WW2AsiaEvents
        + v171WW1AndNapoleonEvents
        + v171ColdWarEvents
        + v171AncientAndSengokuEvents

    // MARK: - 1. 二战欧洲 1936 / 1939 新增 28 条因果事件

    private static let v171WW2EuropeEvents: [EventSpec] = [
        EventSpec(
            id: "german_four_year_plan_1936",
            scenarioIds: ["ww2_eve_1936"],
            triggerYear: 1936, triggerMonth: 10, minDay: 65,
            title: "德国「四年计划」与重工业总动员",
            headline: "鲁尔与莱茵河畔高炉昼夜不息，合成燃油与坦克产线全面提速",
            dateLabel: "1936 年 10 月",
            body: "柏林正式颁布《四年计划》，将全国外汇与钢铁优先倾注于合成橡胶、人造石油与机械化装甲兵工厂，力求在四年内让国防军具备打赢大规模欧陆战争的工业底盘。",
            effectSummary: "史实：德国工业产能 +20、军备科技 +45；架空：均衡民用财政积累国库并稳固民生。",
            illustration: "event_anschluss_1938",
            actorSpecId: "germany", targetSpecId: nil,
            choices: [
                Choice(title: "倾力推进重工军备四年计划（史实）", subtitle: "工业产能 +20、军备科技进度 +45，但消耗国库并推升紧张度", isHistorical: true, effectCode: "ic:germany:20|tech:germany:military:45|gold_months:germany:-1|tension:6"),
                Choice(title: "兼顾民用工业与外汇储备（架空）", subtitle: "农商科技 +40、国库大增，温和扩军避免过早刺激英法", isHistorical: false, effectCode: "tech:germany:economy:40|gold:germany:550|stability:germany:6|tension:-2"),
            ]
        ),
        EventSpec(
            id: "france_popular_front_1936",
            scenarioIds: ["ww2_eve_1936"],
            triggerYear: 1936, triggerMonth: 6, minDay: 38,
            title: "法国人民阵线与兵工国有化",
            headline: "勃鲁姆内阁重组全国军工与航空制造，巴黎左右翼围绕国防路线激烈交锋",
            dateLabel: "1936 年 6 月",
            body: "法国人民阵线组阁后推行带薪休假与兵工厂国有化，同时启动四年重整军备预算。巴黎面临抉择：是以社会改革稳定后方，还是优先砸钱打造机械化快速兵团？",
            effectSummary: "史实：法国国有化军工增产 +14 IC、安定 +8；架空：提拔戴高乐革新装甲部队，军备科技 +50。",
            illustration: "scroll_verdun_1916",
            actorSpecId: "france", targetSpecId: nil,
            choices: [
                Choice(title: "推进兵工国有化与民生法案（史实）", subtitle: "法国工业产能 +14、国内安定 +8", isHistorical: true, effectCode: "ic:france:14|stability:france:8|tech:france:economy:30"),
                Choice(title: "紧急拨款组建重装甲机动军（架空）", subtitle: "军备科技 +50 并新增装甲师，财政略有压力", isHistorical: false, effectCode: "tech:france:military:50|spawn_army:france:14000:法兰西第一装甲师|gold_months:france:-2"),
            ]
        ),
        EventSpec(
            id: "soviet_great_purge_1937",
            scenarioIds: ["ww2_eve_1936"],
            triggerYear: 1937, triggerMonth: 6, minDay: 130,
            title: "红军高层肃反与指挥体系重塑",
            headline: "莫斯科军事法庭震动红军，大纵深学说与年轻将领命运悬于一线",
            dateLabel: "1937 年 6 月",
            body: "克里姆林宫对红军高级军官团展开大清洗，图哈切夫斯基等大批大纵深理论奠基人蒙难。此举虽强化中央控制，却短期内重创了红军指挥效能。",
            effectSummary: "史实：苏联安定 +10、短期士气 −12；架空：保留大纵深军官团，红军科技与战力大幅领先！",
            illustration: "event_moscow_winter",
            actorSpecId: "ussr", targetSpecId: nil,
            choices: [
                Choice(title: "铁腕整肃高层巩固中央权威（史实）", subtitle: "国内安定 +10，红军短期士气受挫但逐步提拔朱可夫新秀", isHistorical: true, effectCode: "stability:ussr:10|morale:ussr:-12|tech:ussr:statecraft:35"),
                Choice(title: "中止清洗 · 保留图哈切夫斯基大纵深军团（架空）", subtitle: "红军军备科技 +60、士气 +14，但国内政治波动安定 −8", isHistorical: false, effectCode: "tech:ussr:military:60|morale:ussr:14|stability:ussr:-8|buff:ussr:大纵深机械化先驱:14:10:1.10:0:240"),
            ]
        ),
        EventSpec(
            id: "nuremberg_autarky_1937",
            scenarioIds: ["ww2_eve_1936"],
            triggerYear: 1937, triggerMonth: 9, minDay: 158,
            title: "德意志人造石油与合成橡胶工厂投产",
            headline: "洛伊纳化工厂日夜运转，德国力图打破海上石油封锁",
            dateLabel: "1937 年 9 月",
            body: "缺乏天然油田的德国大力发展煤制油与丁纳合成橡胶工业，减轻一旦遭到英国皇家海军封锁后的能源窒息风险。",
            effectSummary: "史实：德国经济科技 +40、工业产能 +12；架空：转向巴尔干与罗马尼亚签署长期石油贸易协定。",
            illustration: "event_anschluss_1938",
            actorSpecId: "germany", targetSpecId: "romania",
            choices: [
                Choice(title: "全力扩建煤制油与合成化工（史实）", subtitle: "德国经济科技 +40、IC +12，抗封锁能力显著提升", isHistorical: true, effectCode: "tech:germany:economy:40|ic:germany:12|gold_months:germany:-1"),
                Choice(title: "与罗马尼亚缔结能源互利协定（架空）", subtitle: "两国国库齐增、缔结互不侵犯与商业纽带", isHistorical: false, effectCode: "pact:germany:romania:4|gold:germany:300|gold:romania:360|ic:romania:10"),
            ]
        ),
        EventSpec(
            id: "polish_central_industrial_1937",
            scenarioIds: ["ww2_eve_1936"],
            triggerYear: 1937, triggerMonth: 4, minDay: 112,
            title: "波兰中央工业区（COP）启动",
            headline: "桑多梅日三角地带兴建军工厂与飞机制造厂，华沙力图自立强军",
            dateLabel: "1937 年 4 月",
            body: "夹在德苏两大强邻之间的波兰第二共和国决定在国土中南部兴建远离边境的中央工业区，加速生产反坦克炮与现代战机。",
            effectSummary: "史实：波兰工业产能 +16、维斯瓦防线城防强化；架空：全力采购英法重装组建机械化骑兵旅。",
            illustration: "event_fall_weiss_1939",
            actorSpecId: "poland", targetSpecId: "germany",
            choices: [
                Choice(title: "兴建中央工业区与维斯瓦筑垒（史实）", subtitle: "波兰 IC +16、边境城防升级至 4 级", isHistorical: true, effectCode: "ic:poland:16|fortify:poland:4|tech:poland:economy:35"),
                Choice(title: "紧急整编机械化装甲旅与反坦克师（架空）", subtitle: "新增华沙机械化兵团、军备科技 +45", isHistorical: false, effectCode: "spawn_army:poland:12000:华沙机械化旅|tech:poland:military:45|gold_months:poland:-2"),
            ]
        ),
        EventSpec(
            id: "belgium_armed_neutrality_1936",
            scenarioIds: ["ww2_eve_1936"],
            triggerYear: 1936, triggerMonth: 10, minDay: 72,
            title: "比利时宣布武装中立与埃本-埃美尔要塞",
            headline: "利奥波德三世坚持独立中立防务，阿尔伯特运河沿岸修筑巨型堡垒",
            dateLabel: "1936 年 10 月 14 日",
            body: "眼见英法对莱茵兰事变软弱无力，比利时宣布退出法比军事同盟转为独立武装中立，全力修筑号称坚不可摧的埃本-埃美尔要塞。",
            effectSummary: "史实：比利时修筑 5 级边境要塞并获防御加成；架空：与法国将马奇诺防线延伸至北海海岸！",
            illustration: "scroll_verdun_1916",
            actorSpecId: "belgium", targetSpecId: "france",
            choices: [
                Choice(title: "宣布武装中立并加固埃本-埃美尔要塞（史实）", subtitle: "比利时边境升至 5 级要塞，但与法军缺乏联合布防", isHistorical: true, effectCode: "fortify:belgium:5|buff:belgium:运河要塞防线:0:24:1.0:0:240|stability:belgium:6"),
                Choice(title: "与法国深化联防 · 马奇诺延伸至北海（架空）", subtitle: "法比提前结盟并双双筑垒，阿登缺口大幅收窄！", isHistorical: false, effectCode: "ally:france:belgium|fortify:belgium:5|fortify:france:5|tension:8"),
            ]
        ),
        EventSpec(
            id: "siegfried_line_1938",
            scenarioIds: ["ww2_eve_1936"],
            triggerYear: 1938, triggerMonth: 5, minDay: 235,
            title: "德意志「西墙」齐格菲防线动工",
            headline: "五十万托特组织劳工沿莱茵河赶工修筑绵延六百公里的反坦克龙牙与暗堡",
            dateLabel: "1938 年 5 月",
            body: "为确保东线用兵时法军无法轻易跨过莱茵河直捣鲁尔工业区，柏林下令沿德法边境抢建庞大的齐格菲防线。",
            effectSummary: "史实：德国边境城防升至 5 级，大幅稳固西线守势；架空：节省水泥钢材全部转投装甲师扩编。",
            illustration: "event_anschluss_1938",
            actorSpecId: "germany", targetSpecId: "france",
            choices: [
                Choice(title: "抢建齐格菲西墙防线（史实）", subtitle: "德国边境修筑 5 级防御工事，保障先东后西战略", isHistorical: true, effectCode: "fortify:germany:5|gold_months:germany:-1|buff:germany:西墙纵深阻击:0:20:1.0:0:240"),
                Choice(title: "放弃重金筑垒 · 全力扩编装甲集群（架空）", subtitle: "德国提前增编装甲突击军并提升军备科技", isHistorical: false, effectCode: "spawn_army:germany:16000:莱茵装甲预备军|tech:germany:military:40|tension:6"),
            ]
        ),
        EventSpec(
            id: "italian_albania_1939",
            scenarioIds: ["ww2_eve_1936"],
            triggerYear: 1939, triggerMonth: 4, minDay: 356,
            title: "意大利跨海登陆地拉那 · 控制亚得里亚海口",
            headline: "罗马进占阿尔巴尼亚海岸，巴尔干半岛战云骤紧",
            dateLabel: "1939 年 4 月 7 日",
            body: "见德国相继吞并奥地利与波希米亚，墨索里尼出动海空部队跨海控制阿尔巴尼亚，意图将亚得里亚海化为意大利内湖并威慑希腊与南斯拉夫。",
            effectSummary: "史实：意大利海军与工业小幅提升，紧张度 +8；架空：专注地中海舰队现代化与本土经济建设。",
            illustration: "scroll_el_alamein_1942",
            actorSpecId: "italy", targetSpecId: "greece",
            choices: [
                Choice(title: "巩固亚得里亚海东岸桥头堡（史实）", subtitle: "意大利工业产能 +10、海军科技 +35、紧张度 +8", isHistorical: true, effectCode: "ic:italy:10|tech:italy:naval:35|war_support:italy:8|tension:8"),
                Choice(title: "暂缓巴尔干扩张 · 优先扩建地中海舰队（架空）", subtitle: "海军科技 +55、国库增裕，避免过早惊动希腊与英国", isHistorical: false, effectCode: "tech:italy:naval:55|gold:italy:400|stability:italy:6"),
            ]
        ),
        EventSpec(
            id: "warsaw_siege_1939",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1939, triggerMonth: 9, minDay: 14,
            title: "华沙保卫战 · 维斯瓦河畔的悲壮死守",
            headline: "波兰军民在华沙街头构筑街垒，誓死抵抗装甲集群与俯冲轰炸",
            dateLabel: "1939 年 9 月 12 日",
            body: "德军南北钳形合围逼近华沙之际，市长斯塔任斯基通过电台号召市民挖掘反坦克壕死守首都，波兰守军在布祖拉河发起殊死反突击。",
            effectSummary: "史实：波兰首都筑垒 5 级并获 90 日【华沙死守】加成；架空：波军主力提前南撤罗马尼亚桥头堡保存力量。",
            illustration: "event_fall_weiss_1939",
            actorSpecId: "poland", targetSpecId: "germany",
            choices: [
                Choice(title: "死守华沙与布祖拉反击（史实）", subtitle: "首都强化城防至 5 级，全军士气 +22 死战到底", isHistorical: true, effectCode: "fortify:poland:5|buff:poland:华沙悲壮守城:14:30:1.0:0:90|morale:poland:22"),
                Choice(title: "收缩至东南喀尔巴阡桥头堡持久待援（架空）", subtitle: "保存建制并紧急征召预备师，等待英法西线支援", isHistorical: false, effectCode: "spawn_army:poland:12000:喀尔巴阡预备师|buff:poland:桥头堡纵深阻击:10:26:1.08:0:120|gold:uk:-120|gold:poland:240"),
            ],
            requireAtWar: ("germany", "poland")
        ),
        EventSpec(
            id: "katyn_polish_underground_1940",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1940, triggerMonth: 2, minDay: 142,
            title: "伦敦波兰流亡政府与地下家乡军",
            headline: "西科尔斯基将军在同盟国重整波兰空军与地下抵抗网络",
            dateLabel: "1940 年 2 月",
            body: "十余万波兰军人与飞行员经罗马尼亚、匈牙利辗转抵达英法重组自由波兰军团，并在后续不列颠空战与卡西诺战役中屡建奇功。",
            effectSummary: "史实：英国获波兰流亡精锐增援与军备科技 +35；架空：资助欧洲地下抵抗组织削弱德军后勤。",
            illustration: "scroll_britain_1940",
            actorSpecId: "uk", targetSpecId: "germany",
            choices: [
                Choice(title: "在英国整编自由波兰军团与第 303 中队（史实）", subtitle: "英国获流亡志愿兵团与空战科技加成", isHistorical: true, effectCode: "spawn_army:uk:10000:自由波兰军团|tech:uk:military:35|morale:uk:10"),
                Choice(title: "全力空投武器武装东欧地下抵抗网（架空）", subtitle: "消耗国库牵制德军后方稳定并提振盟军士气", isHistorical: false, effectCode: "gold_months:uk:-1|stability:germany:-6|war_support:uk:10"),
            ]
        ),
        EventSpec(
            id: "narvik_battle_1940",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1940, triggerMonth: 4, minDay: 196,
            title: "纳尔维克峡湾决战",
            headline: "厌战号战列舰冲入冰封峡湾！皇家海军与德军山地师争夺极地不冻港",
            dateLabel: "1940 年 4 月 13 日",
            body: "威瑟演习打响后，英国皇家海军在纳尔维克海峡两次痛击德军驱逐舰编队，盟军与挪威军队联手反攻这座战略铁矿输出港。",
            effectSummary: "史实：英国海战科技 +40、挪威获 90 日极地阻击加成；架空：英法派重兵在挪威开辟长期北方战线。",
            illustration: "event_weserubung_1940",
            actorSpecId: "uk", targetSpecId: "germany",
            choices: [
                Choice(title: "皇家海军猛袭纳尔维克峡湾（史实）", subtitle: "重创德军水面舰艇，英国海军科技 +40，挪威顽强抵抗", isHistorical: true, effectCode: "tech:uk:naval:40|buff:uk:纳尔维克制海权:8:12:1.0:28:120|buff:norway:极地山地阻击:10:28:1.0:0:90"),
                Choice(title: "英法抽调主力远征挪威死守峡湾（架空）", subtitle: "增派北方远征师重创德军登陆线，但消耗海运与财政", isHistorical: false, effectCode: "spawn_army:norway:12000:盟军挪威远征师|gold_months:uk:-2|buff:norway:盟军联合反攻:20:24:1.08:16:120"),
            ],
            requireAtWar: ("germany", "norway")
        ),
        EventSpec(
            id: "rotterdam_netherlands_1940",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1940, triggerMonth: 5, minDay: 232,
            title: "鹿特丹战役与低地水闸防线",
            headline: "荷兰守军打开运河水闸迟滞德军伞兵，威廉明娜女王坚持流亡抗战",
            dateLabel: "1940 年 5 月 14 日",
            body: "德军空降部队奇袭鹿特丹与海牙桥梁，荷兰守军依托水网顽强抗击五昼夜后，女王率政府与庞大商船队迁往伦敦继续抗战。",
            effectSummary: "史实：荷兰水网拖延德军并向英国转移商船财富；架空：荷兰全线死守泽兰岛依托英军增援血战。",
            illustration: "event_fall_gelb_1940",
            actorSpecId: "netherlands", targetSpecId: "germany",
            choices: [
                Choice(title: "女王迁往伦敦 · 商船队并入盟军护航（史实）", subtitle: "荷兰商船队增强英国财力与海运，鹿特丹守军英勇迟滞敌锋", isHistorical: true, effectCode: "gold:uk:380|tech:uk:naval:30|buff:netherlands:低地水网阻击:6:24:1.0:0:60"),
                Choice(title: "固守泽兰堡垒与英法海军协同死战（架空）", subtitle: "荷兰沿岸筑垒 5 级并动员民兵师拖住德军右翼", isHistorical: false, effectCode: "fortify:netherlands:5|spawn_army:netherlands:10000:泽兰海防师|buff:netherlands:运河死守:14:32:1.0:12:120"),
            ],
            requireAtWar: ("germany", "netherlands")
        ),
        EventSpec(
            id: "mers_el_kebir_1940",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1940, triggerMonth: 7, minDay: 286,
            title: "弩炮行动 · 地中海舰队去向危机",
            headline: "丘吉尔下令确保法国主力舰绝不落入轴心之手，地中海制海权迎大考",
            dateLabel: "1940 年 7 月 3 日",
            body: "法国停战后，英国担忧庞大的法国海军主力舰队被德国接管从而威胁本土补给线，皇家海军 H 舰队紧急驶抵北非军港发出最后通牒。",
            effectSummary: "史实：英国巩固地中海制海权（海军科技 +35、海战 +20%）；架空：与法国海军达成和平封存协定。",
            illustration: "scroll_dunkirk_1940",
            actorSpecId: "uk", targetSpecId: "france",
            choices: [
                Choice(title: "执行弩炮行动 · 决绝确保绝对制海权（史实）", subtitle: "皇家海军士气与海战优势大增，但英法关系受创", isHistorical: true, effectCode: "tech:uk:naval:35|buff:uk:地中海制海威慑:6:12:1.0:24:180|war_support:uk:8"),
                Choice(title: "外交谈判争取法国舰队和平封存或归附（架空）", subtitle: "维系同盟道义与未来解放法国的民心基础", isHistorical: false, effectCode: "stability:uk:6|gold:uk:200|morale:france:10"),
            ]
        ),
        EventSpec(
            id: "swiss_guisan_rutli_1940",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1940, triggerMonth: 8, minDay: 318,
            title: "吕特利草地誓师 · 瑞士永久武装中立",
            headline: "全联邦军官齐聚建国圣地，宣誓绝不向任何强权屈服亦绝不对外兴兵",
            dateLabel: "1940 年 8 月",
            body: "亨利·吉桑在瑞士建国圣地吕特利草地召集全部高级军官发表历史性演说，重申瑞士永久武装中立国策：绝不加入任何军事集团，同时在阿尔卑斯群山布满永备工事，令任何潜在入侵者知难而退。",
            effectSummary: "史实：锁定瑞士永久武装中立、边境要塞升至 8 级；架空：扩编山地民兵加强边境巡逻并维持中立。",
            illustration: "scroll_verdun_1916",
            actorSpecId: "switzerland", targetSpecId: nil,
            choices: [
                Choice(title: "吕特利誓师 · 永守武装中立（史实）", subtitle: "锁定瑞士永久中立、全境筑垒 8 级、国运与士气大振", isHistorical: true, effectCode: "neutral:switzerland:1|fortify:switzerland:8|stability:switzerland:12|morale:switzerland:20"),
                Choice(title: "强化阿尔卑斯山地军备与战时自给储备（架空）", subtitle: "保持永久中立同时增进军工科技与国库储备", isHistorical: false, effectCode: "neutral:switzerland:1|fortify:switzerland:6|tech:switzerland:military:35|gold:switzerland:380"),
            ]
        ),
        EventSpec(
            id: "tripartite_pact_1940",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1940, triggerMonth: 11, minDay: 405,
            title: "匈牙利与罗马尼亚加入轴心阵营",
            headline: "中东欧多瑙河国家相继签署《三国同盟条约》，轴心南翼合拢",
            dateLabel: "1940 年 11 月 20 日",
            body: "在第二次维也纳仲裁之后，匈牙利、罗马尼亚与斯洛伐克先后加入轴心体系，罗马尼亚普洛耶什蒂油田成为德国东征的能源命脉。",
            effectSummary: "史实：匈牙利、罗马尼亚与德国锁定轴心同盟，德军工业产能 +16；架空：两国保持观望维持多瑙河中立。",
            illustration: "event_molotov_ribbentrop",
            actorSpecId: "germany", targetSpecId: "hungary",
            choices: [
                Choice(title: "接纳匈牙利与罗马尼亚加入轴心国（史实）", subtitle: "多瑙河盟友入列，德国获石油与工业产能 +16", isHistorical: true, effectCode: "ally:germany:hungary|ally:germany:romania|ic:germany:16|tension:10"),
                Choice(title: "仅签署经济与原油贸易条约（架空）", subtitle: "避免过早把巴尔干拖入全面战火，换取长期财政红利", isHistorical: false, effectCode: "pact:germany:hungary:4|pact:germany:romania:4|gold:germany:420|gold:romania:320"),
            ]
        ),
        EventSpec(
            id: "hendaye_meeting_1940",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1940, triggerMonth: 10, minDay: 378,
            title: "昂代会晤 · 西班牙是否参战夺取直布罗陀？",
            headline: "西法边境专列密谈九小时！佛朗哥以严苛条件婉拒参战",
            dateLabel: "1940 年 10 月 23 日",
            body: "德国希望借道西班牙执行「菲利克斯行动」攻占直布罗陀以封闭地中海，但内战后满目疮痍的西班牙要求巨额粮油与北非领土，双方不欢而散，西班牙继续保持中立。",
            effectSummary: "史实：西班牙维持永久中立、休养生息；架空：西班牙解除中立加入轴心对英宣战！",
            illustration: "event_munich_1938",
            actorSpecId: "spain", targetSpecId: "uk",
            choices: [
                Choice(title: "佛朗哥婉拒参战 · 坚持中立重建（史实）", subtitle: "锁定西班牙中立，国库 +320、国内安定 +10", isHistorical: true, effectCode: "neutral:spain:1|gold:spain:320|stability:spain:10"),
                Choice(title: "启动「菲利克斯行动」· 加入轴心攻向直布罗陀（架空）", subtitle: "西班牙解除中立加入轴心对英宣战，地中海大变局！", isHistorical: false, effectCode: "neutral:spain:0|ally:germany:spain|war:spain:uk:0|buff:spain:菲利克斯突击:22:12:1.14:15:150|tension:14"),
            ]
        ),
        EventSpec(
            id: "crete_mercury_1941",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1941, triggerMonth: 5, minDay: 552,
            title: "水星行动 · 克里特岛空降奇袭",
            headline: "漫天伞花笼罩爱琴海！德军空降猎兵血战克里特岛机场",
            dateLabel: "1941 年 5 月 20 日",
            body: "巴尔干战役尾声，德军发动人类史上首次纯空降夺岛战役进攻克里特岛。尽管付出惨重伤亡，空降部队终究夺下机场控制东地中海咽喉。",
            effectSummary: "史实：德军获空降突击科技 +40 与东地中海海空加成；架空：英希联军严密布防粉碎空降奇袭！",
            illustration: "scroll_el_alamein_1942",
            actorSpecId: "germany", targetSpecId: "greece",
            choices: [
                Choice(title: "发动水星行动 · 空降强夺克里特（史实）", subtitle: "德国军备科技 +40、爱琴海制空制海增强", isHistorical: true, effectCode: "tech:germany:military:40|buff:germany:水星空降突击:20:8:1.16:18:120|gold_months:germany:-1"),
                Choice(title: "英希海军死守克里特机场反击伞兵（架空）", subtitle: "希腊与英国守军士气大振，保住东地中海支点", isHistorical: false, effectCode: "fortify:greece:5|buff:greece:克里特岛反空降:16:30:1.05:18:140|morale:uk:12"),
            ],
            requireAtWar: ("germany", "greece")
        ),
        EventSpec(
            id: "croatia_puppet_1941",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1941, triggerMonth: 4, minDay: 525,
            title: "巴尔干剧变 · 萨格勒布独立政权成立",
            headline: "轴心铁蹄横扫巴尔干之际，克罗地亚在萨格勒布宣告成立傀儡政权",
            dateLabel: "1941 年 4 月 10 日",
            body: "南斯拉夫王国遭多路夹击陷入危局之际，德意在萨格勒布扶植起「克罗地亚独立国」傀儡政权，同时南斯拉夫各地反法西斯游击队随即揭竿而起。",
            effectSummary: "史实：地图上从南斯拉夫西部划出【克罗地亚独立国】成为德国附庸；架空：南斯拉夫动员全民游击顽抗。",
            illustration: "event_bohemia_1939",
            actorSpecId: "germany", targetSpecId: "yugoslavia",
            choices: [
                Choice(title: "在萨格勒布扶植「克罗地亚独立国」（史实）", subtitle: "地图上独立出克罗地亚傀儡政权归附轴心", isHistorical: true, effectCode: "create_puppet:germany:yugoslavia:croatia:克罗地亚独立国:#9E6B43:萨格勒布/萨拉热窝:42:安特·帕韦利奇:领袖|tension:8"),
                Choice(title: "南斯拉夫启动巴尔干山地人民抵抗（架空）", subtitle: "拒绝分裂，南斯拉夫山地增兵并获顽强游击防御加成", isHistorical: false, effectCode: "spawn_army:yugoslavia:14000:巴尔干人民游击纵队|buff:yugoslavia:铁托山地游击战:16:32:1.12:0:180|morale:yugoslavia:20"),
            ],
            requireAtWar: ("germany", "yugoslavia")
        ),
        EventSpec(
            id: "leningrad_siege_1941",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1941, triggerMonth: 9, minDay: 660,
            title: "列宁格勒保卫战与拉多加湖「生命之路」",
            headline: "严寒与炮火封锁九百日，英雄城市依靠冰面补给线屹立不倒！",
            dateLabel: "1941 年 9 月 8 日",
            body: "北方集团军群合围列宁格勒后，全城军民在朱可夫整顿防务下修筑层层反坦克壕，冬季更在结冰的拉多加湖上开辟汽车「生命之路」输送粮弹。",
            effectSummary: "史实：苏联边境与要塞筑垒至 6 级并获 180 日【列宁格勒死守】加成；架空：苏军调集重兵强行北路解围。",
            illustration: "event_moscow_winter",
            actorSpecId: "ussr", targetSpecId: "germany",
            choices: [
                Choice(title: "构筑拉多加生命之路 · 誓死捍卫列宁格勒（史实）", subtitle: "苏联城防升至 6 级、防御 +28%、士气 +18", isHistorical: true, effectCode: "fortify:ussr:6|buff:ussr:列宁格勒九百日死守:12:28:1.0:0:180|morale:ussr:18"),
                Choice(title: "从腹地急调突击集团军强攻解围（架空）", subtitle: "发动高风险进攻反突击，争夺波罗的海战略主动权", isHistorical: false, effectCode: "spawn_army:ussr:18000:沃尔霍夫解围集团军|buff:ussr:北线强袭解围:24:12:1.12:0:120|gold_months:ussr:-2"),
            ],
            requireAtWar: ("germany", "ussr")
        ),
        EventSpec(
            id: "soviet_siberian_divisions_1941",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1941, triggerMonth: 11, minDay: 720,
            title: "西伯利亚雪地精锐师急调莫斯科前线",
            headline: "情报证实日本决定南进，数十个满编远东步兵与滑雪师日夜西运！",
            dateLabel: "1941 年 11 月",
            body: "确信远东暂无日军北犯之忧后，苏联最高统帅部果断将久经沙场、配备齐全冬装的西伯利亚精锐师通过西伯利亚大铁路急调莫斯科城下，成为冬季大反攻的铁拳。",
            effectSummary: "史实：苏联增编两支西伯利亚主力精锐师并大幅提升士气；架空：强化莫斯科民兵防线与军工生产。",
            illustration: "event_moscow_winter",
            actorSpecId: "ussr", targetSpecId: "germany",
            choices: [
                Choice(title: "急调西伯利亚雪地精锐投入莫斯科反攻（史实）", subtitle: "立即增援精锐主力 24,000 人并获严寒突击加成", isHistorical: true, effectCode: "spawn_army:ussr:24000:西伯利亚近卫突击军|buff:ussr:莫斯科冬季反攻铁拳:26:18:1.18:0:140|morale:ussr:20"),
                Choice(title: "半数留守后方 · 优先扩建乌拉尔坦克产线（架空）", subtitle: "工业产能 +26、军备科技 +45，蓄力明年大反攻", isHistorical: false, effectCode: "ic:ussr:26|tech:ussr:military:45|spawn_army:ussr:12000:莫斯科近卫师"),
            ],
            requireAtWar: ("germany", "ussr")
        ),
        EventSpec(
            id: "dieppe_atlantic_wall_1942",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1942, triggerMonth: 8, minDay: 980,
            title: "迪耶普试探登陆与「大西洋壁垒」构筑",
            headline: "英加突击队强攻法国海港检验两栖战术，柏林加紧沿海峡浇筑混凝土堡垒",
            dateLabel: "1942 年 8 月 19 日",
            body: "盟军在迪耶普发起代价惨重的大规模两栖登陆侦察，虽未夺港却摸清了未来诺曼底登陆的关键教训；德军则顺势动员全欧水泥钢筋狂筑大西洋壁垒。",
            effectSummary: "史实：德国海岸城防升至 6 级、英国海军两栖科技 +55；架空：德军将资源转投装甲机动预备队。",
            illustration: "scroll_normandy_1944",
            actorSpecId: "germany", targetSpecId: "uk",
            choices: [
                Choice(title: "倾力构筑「大西洋壁垒」海岸要塞（史实）", subtitle: "德国海防城防升至 6 级，英国则总结教训海军科技 +55", isHistorical: true, effectCode: "fortify:germany:6|tech:uk:naval:55|gold_months:germany:-1"),
                Choice(title: "采纳龙德施泰特主张 · 组建西线装甲总预备队（架空）", subtitle: "放弃全面死守滩头，在内陆组建机动装甲反击集群", isHistorical: false, effectCode: "spawn_army:germany:18000:西线装甲总预备军|buff:germany:内陆装甲机动反击:22:14:1.16:0:180"),
            ],
            requireAtWar: ("germany", "uk")
        ),
        EventSpec(
            id: "stalingrad_order_227_1942",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1942, triggerMonth: 7, minDay: 955,
            title: "第 227 号命令 ·「一步也不许后退！」",
            headline: "伏尔加河背后已无退路！红军将士在断壁残垣中誓死捍卫斯大林格勒",
            dateLabel: "1942 年 7 月 28 日",
            body: "德军「蓝色方案」横扫顿河草原兵临伏尔加河畔之际，苏联最高统帅部颁布著名的第 227 号命令，严令全军寸土必争，并紧急将 T-34 坦克直接从拖拉机厂开上火线！",
            effectSummary: "史实：苏联全军防御 +30%、士气 +20 并紧急征召近卫第 62 集团军；架空：以空间换时间保存装甲反攻主力。",
            illustration: "scroll_stalingrad_1942",
            actorSpecId: "ussr", targetSpecId: "germany",
            choices: [
                Choice(title: "颁布第 227 号命令 · 死守伏尔加河每一寸焦土（史实）", subtitle: "紧急编组第 62 集团军、防御 +30%、战争支持度 +16", isHistorical: true, effectCode: "spawn_army:ussr:22000:斯大林格勒第62集团军|buff:ussr:一步也不许后退:16:30:1.0:0:160|war_support:ussr:16|morale:ussr:20"),
                Choice(title: "弹性撤至伏尔加东岸蓄力反渡（架空）", subtitle: "保存兵力并优先扩产工业产能 +24，减少巷战折损", isHistorical: false, effectCode: "ic:ussr:24|manpower:ussr:5|buff:ussr:伏尔加机动反击:24:14:1.15:0:150"),
            ],
            requireAtWar: ("germany", "ussr")
        ),
        EventSpec(
            id: "sweden_ball_bearings_1943",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1943, triggerMonth: 6, minDay: 1260,
            title: "瑞典武装中立与滚珠轴承外交",
            headline: "斯德哥尔摩巧妙周旋两大阵营，既保北欧净土又悄然向盟军释放善意",
            dateLabel: "1943 年 6 月",
            body: "随着欧陆战局逆转，坚持永久中立的瑞典逐步收紧对德战略矿石与滚珠轴承出口，同时借道收容北欧难民、扩建现代防空与航空工业。",
            effectSummary: "史实：维持瑞典永久中立、农商科技 +45、国库 +420；架空：向盟军全面禁运柏林并靠拢英国。",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "sweden", targetSpecId: "uk",
            choices: [
                Choice(title: "恪守武装中立 · 发展北欧现代实业（史实）", subtitle: "锁定瑞典中立，农商科技 +45、工业产能 +14、国库大增", isHistorical: true, effectCode: "neutral:sweden:1|tech:sweden:economy:45|ic:sweden:14|gold:sweden:420"),
                Choice(title: "终止对德军品出口 · 秘密援英（架空）", subtitle: "英国获得工业与资金补给，瑞典维持中立但对德关系降温", isHistorical: false, effectCode: "neutral:sweden:1|ic:uk:14|gold:uk:300|ic:germany:-10"),
            ]
        ),
        EventSpec(
            id: "warsaw_uprising_1944",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1944, triggerMonth: 8, minDay: 1650,
            title: "华沙大起义 · 维斯瓦河西岸的烈火",
            headline: "反法西斯战线推进至东欧腹地，波兰抵抗力量与红军迎来最后曙光",
            dateLabel: "1944 年 8 月 1 日",
            body: "巴格拉季昂攻势横扫白俄罗斯直抵维斯瓦河之际，波兰地下抵抗组织发动震撼全欧的华沙大起义，与德军展开长达六十三昼夜的浴血巷战。",
            effectSummary: "史实：苏军获 120 日【维斯瓦解放攻势】、德军后方安定 −10；架空：盟军空投联合强渡维斯瓦河！",
            illustration: "scroll_bagration_1944",
            actorSpecId: "ussr", targetSpecId: "germany",
            choices: [
                Choice(title: "整顿维斯瓦桥头堡 · 蓄力发动维斯瓦-奥得河攻势（史实）", subtitle: "苏军获 120 日强攻加成，德军东线后方安定受挫", isHistorical: true, effectCode: "buff:ussr:维斯瓦解放攻势:26:12:1.18:0:120|stability:germany:-10|morale:ussr:14"),
                Choice(title: "苏英空地协同立即强渡援助起义（架空）", subtitle: "东西盟军罕见紧密协同，加速中欧战线崩溃", isHistorical: false, effectCode: "buff:ussr:维斯瓦闪电强渡:30:8:1.22:0:120|buff:uk:波兰空投协同:18:10:1.10:12:120|gold_months:uk:-1"),
            ],
            requireAtWar: ("germany", "ussr")
        ),
        EventSpec(
            id: "falaise_paris_liberation_1944",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1944, triggerMonth: 8, minDay: 1672,
            title: "法莱斯包围战与巴黎解放",
            headline: "香榭丽舍大街响起《马赛曲》！戴高乐率自由法国第 2 装甲师凯旋入城",
            dateLabel: "1944 年 8 月 25 日",
            body: "盟军突破诺曼底海滩并在法莱斯口袋重创德军西线集团军群，巴黎市民起义与自由法军里应外合，法兰西终于重见自由曙光！",
            effectSummary: "史实：法国重正国号为【法兰西临时政府】、英法士气大振并获推进加成；架空：盟军绕过巴黎直插莱茵河！",
            illustration: "scroll_normandy_1944",
            actorSpecId: "uk", targetSpecId: "germany",
            choices: [
                Choice(title: "光复巴黎 · 重建法兰西临时政府（史实）", subtitle: "法国更名「法兰西临时政府」重燃斗志，盟军获西线追击加成", isHistorical: true, effectCode: "rename:france:法兰西临时政府|buff:uk:法莱斯合围追击:26:12:1.20:0:140|morale:uk:20|morale:france:28"),
                Choice(title: "不停顿直扑鲁尔与莱茵河渡口（架空）", subtitle: "英军高速装甲矛头倍增，力求在冬前打入德国腹地", isHistorical: false, effectCode: "buff:uk:直插莱茵河闪击:32:6:1.28:0:120|gold_months:uk:-1"),
            ],
            requireAtWar: ("germany", "uk")
        ),
        EventSpec(
            id: "market_garden_1944",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1944, triggerMonth: 9, minDay: 1705,
            title: "市场花园行动 · 莱茵河上的「遥远的桥」",
            headline: "三万五千名盟军伞兵白昼空降荷兰走廊，力图在圣诞节前结束欧战",
            dateLabel: "1944 年 9 月 17 日",
            body: "蒙哥马利拟定大胆的「市场花园」空降突袭计划，试图连续夺取埃因霍温、奈梅亨与阿纳姆大桥跨越莱茵河天险，直接绕过齐格菲防线北端。",
            effectSummary: "史实：英军激进空降获高机动突击加成；架空：稳步扫清斯海尔德河口打通安特卫普深水港补给线。",
            illustration: "scroll_normandy_1944",
            actorSpecId: "uk", targetSpecId: "germany",
            choices: [
                Choice(title: "孤注一掷执行「市场花园」大空降（史实）", subtitle: "英军速度 ×1.25、进攻 +24%，战局成败系于阿纳姆一桥", isHistorical: true, effectCode: "buff:uk:市场花园空降奇袭:24:6:1.25:0:100|tech:uk:military:35|gold_months:uk:-1"),
                Choice(title: "先扫清安特卫普航道稳固深水港补给（架空）", subtitle: "英国工业产能 +18、防御与补给稳健推进", isHistorical: false, effectCode: "ic:uk:18|buff:uk:安特卫普重装稳推:18:20:1.10:15:160"),
            ],
            requireAtWar: ("germany", "uk")
        ),
        EventSpec(
            id: "ardennes_bulge_1944",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1944, triggerMonth: 12, minDay: 1795,
            title: "守望莱茵 · 阿登突出部最后反扑",
            headline: "大雪漫天遮蔽空军，虎王坦克群再度从阿登森林呼啸而出！",
            dateLabel: "1944 年 12 月 16 日",
            body: "趁冬季浓雾令盟军战机无法起飞，德军集结最后残存的装甲精锐在阿登森林发动孤注一掷的反攻，企图重演 1940 年直插安特卫普的奇迹。",
            effectSummary: "史实：德军发动最后装甲反攻（进攻 +32%、耗尽预备财政）；架空：收缩精锐固守莱茵与奥得河防线。",
            illustration: "scroll_kursk_1943",
            actorSpecId: "germany", targetSpecId: "uk",
            choices: [
                Choice(title: "发动「守望莱茵」阿登最后总反扑（史实）", subtitle: "德军倾尽最后油料与坦克突击西线（攻 +32%、速 ×1.20）", isHistorical: true, effectCode: "buff:germany:阿登最后反扑:32:4:1.20:0:90|gold_months:germany:-2|morale:germany:14"),
                Choice(title: "将最后装甲师全部转入莱茵-奥得河死守（架空）", subtitle: "德军全境筑垒 6 级、防御 +30% 拖延终战", isHistorical: false, effectCode: "fortify:germany:6|buff:germany:本土双河死守:10:30:1.0:0:150"),
            ],
            requireAtWar: ("germany", "uk")
        ),
        EventSpec(
            id: "elbe_day_1945",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1945, triggerMonth: 4, minDay: 1925,
            title: "易北河会师 · 反法西斯欧战终章",
            headline: "托尔高断桥上的历史握手！东西两线大军在中欧胜利会师",
            dateLabel: "1945 年 4 月 25 日",
            body: "苏联乌克兰第一方面军与西方盟军先头部队在易北河畔托尔高胜利会师，将法西斯残余彻底拦腰斩断，欧洲和平与战后新秩序的帷幕徐徐拉开。",
            effectSummary: "史实：英苏两军士气与安定大幅提升，共迎胜利曙光；架空：两大阵营暗中抢占中欧战略支点。",
            illustration: "scroll_berlin_1945",
            actorSpecId: "ussr", targetSpecId: "uk",
            choices: [
                Choice(title: "托尔高胜利会师 · 共迎欧洲和平（史实）", subtitle: "苏英两国安定与士气齐升，全球紧张度回落", isHistorical: true, effectCode: "stability:ussr:14|stability:uk:14|morale:ussr:18|morale:uk:18|tension:-12"),
                Choice(title: "各自疾进抢占柏林与中欧重镇（架空）", subtitle: "冷战阴影提前笼罩，苏英双双激活疾进加速加成", isHistorical: false, effectCode: "buff:ussr:中欧抢点疾进:20:10:1.20:0:90|buff:uk:抢渡易北河:20:10:1.20:0:90|tension:14"),
            ]
        ),
    ]

    // MARK: - 2. 1931 民国危局 · 十四年抗战新增 18 条因果事件

    private static let v171China1931Events: [EventSpec] = [
        EventSpec(
            id: "tanggu_truce_1933",
            scenarioIds: ["china_1931"],
            triggerYear: 1933, triggerMonth: 5, minDay: 245,
            title: "《塘沽协定》与冀东危机",
            headline: "长城抗战后中日签订临时停战协定，华北门户骤然洞开",
            dateLabel: "1933 年 5 月 31 日",
            body: "长城各口血战后，南京政府为争取整军备战时间与日军签署《塘沽协定》，划定冀东非武装区；此举虽换得数年喘息，却引发全国舆论强烈愤慨。",
            effectSummary: "史实：中日暂获短暂缓冲，国府借机整军增产 +14 IC；架空：拒签屈辱协定，华北全线死守抗敌！",
            illustration: "event_marco_polo_1937",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(title: "签署塘沽停战换取整军时间（史实）", subtitle: "暂缓战火，国民政府加速国防工业与德械整训（IC +14、安定 −6）", isHistorical: true, effectCode: "peace:roc:japan|ic:roc:14|tech:roc:military:35|stability:roc:-6"),
                Choice(title: "拒签城下之盟 · 华北全线筑垒抗战（架空）", subtitle: "民心激昂战争支持度飙升，华北提前构筑 5 级防线", isHistorical: false, effectCode: "war:roc:japan:0|fortify:roc:5|war_support:roc:18|buff:roc:绝不妥协抗敌:18:24:1.05:0:150"),
            ]
        ),
        EventSpec(
            id: "chahar_anti_japan_1933",
            scenarioIds: ["china_1931"],
            triggerYear: 1933, triggerMonth: 6, minDay: 262,
            title: "察哈尔民众抗日同盟军 · 吉鸿昌收复多伦",
            headline: "「恨不抗日死，留作今日羞！」爱国将士血战收复察东四县！",
            dateLabel: "1933 年 7 月",
            body: "冯玉祥、吉鸿昌与方振武在张家口高举察哈尔民众抗日同盟军大旗，一举击溃日伪军连克康保、宝昌、沽源与多伦，成为九一八以来中国军队首次收复大片失地！",
            effectSummary: "史实：华北抗日士气高涨，东北/晋绥军收复察东边境并增援抗日义勇军；架空：全国资助同盟军北上反攻热河。",
            illustration: "event_mukden_1931",
            actorSpecId: "shanxi", targetSpecId: "japan",
            choices: [
                Choice(title: "血战克复多伦 · 振奋全国抗日军心（史实）", subtitle: "晋绥与东北军士气大振，关外抗日义勇军编组壮大", isHistorical: true, effectCode: "spawn_army:shanxi:12000:察哈尔抗日同盟军|buff:shanxi:克复多伦壮气:20:20:1.10:0:120|morale:roc:14|morale:northeast:18"),
                Choice(title: "倾力接济同盟军大举反攻热河承德（架空）", subtitle: "晋绥与国民政府联合出资支持北进，全面抗战提前升温", isHistorical: false, effectCode: "gold:shanxi:300|ally:roc:shanxi|war:shanxi:japan:0|buff:shanxi:长城北伐反攻:26:16:1.14:0:150|tension:14"),
            ]
        ),
        EventSpec(
            id: "fujian_incident_1933",
            scenarioIds: ["china_1931"],
            triggerYear: 1933, triggerMonth: 11, minDay: 282,
            title: "福建事变与抗日救国呼声",
            headline: "十九路军将领在福州发表抗日反内战宣言，东南政局一度震荡",
            dateLabel: "1933 年 11 月 20 日",
            body: "曾在一·二八淞沪血战立功的第十九路军因不满「攘外必先安内」在福州另立政府，全国各界急切呼唤停止内耗、一致对外。",
            effectSummary: "史实：国府平息东南动荡、安定波动后重整东南防务；架空：南京顺应民意采纳十九路军抗日主张停止内战！",
            illustration: "scroll_songhu_1937",
            actorSpecId: "roc", targetSpecId: "cpc",
            choices: [
                Choice(title: "稳控东南局势 · 整编福建守军（史实）", subtitle: "安定短期 −6，国府巩固东南沿海要塞", isHistorical: true, effectCode: "stability:roc:-6|fortify:roc:4|morale:roc:6"),
                Choice(title: "顺应民意与闽军红军达成停火协议（架空）", subtitle: "国共提前停火共议抗日，全国团结安定 +14！", isHistorical: false, effectCode: "peace:roc:cpc|stability:roc:14|stability:cpc:14|war_support:roc:12"),
            ]
        ),
        EventSpec(
            id: "he_umezu_north_china_1935",
            scenarioIds: ["china_1931"],
            triggerYear: 1935, triggerMonth: 12, minDay: 378,
            title: "华北自治危机与「一二·九」学生运动",
            headline: "「华北之大，已经安放不得一张平静的书桌了！」北平万名学子冒雪游行",
            dateLabel: "1935 年 12 月 9 日",
            body: "日本策划所谓「华北五省防共自治运动」步步紧逼，北平大中学生冒着严寒高呼「停止内战、一致抗日」走上街头，掀起席卷全国的抗日救亡新高潮！",
            effectSummary: "史实：全国抗日战争支持度飙升、民众募捐助军；架空：各路地方实力派当场通电结成华北抗日联防。",
            illustration: "event_xian_1936",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(title: "全国救亡浪潮澎湃 · 备战意志空前高涨（史实）", subtitle: "国民政府与各方战争支持度大升，加紧备战", isHistorical: true, effectCode: "war_support:roc:16|war_support:shanxi:14|war_support:northeast:16|morale:cpc:14|tension:8"),
                Choice(title: "晋绥桂川东北通电组成国防联合阵线（架空）", subtitle: "各大地方实力派提前捐弃前嫌，统一归附抗战大局", isHistorical: false, effectCode: "ally:roc:shanxi|ally:roc:guangxi|ally:roc:sichuan|stability:roc:12|tension:12"),
            ]
        ),
        EventSpec(
            id: "sichuan_unification_1935",
            scenarioIds: ["china_1931"],
            triggerYear: 1935, triggerMonth: 9, minDay: 365,
            title: "整顿巴蜀防务 · 奠定西南抗战大后方",
            headline: "天府之国修筑川湘川黔干线公路，兵工厂与粮仓悄然西布",
            dateLabel: "1935 年 9 月",
            body: "面对日军不断南逼华北，国防规划已将山险地肥的四川盆地定为持久抗战的最后总根据地。川军与中央开始协同整修川陕、川黔公路与重庆兵工基地。",
            effectSummary: "史实：川军与国府工业产能双升、西南后方筑垒稳固；架空：川军率先出川北上备战，获山地精兵加成。",
            illustration: "scroll_changsha_1939",
            actorSpecId: "sichuan", targetSpecId: "roc",
            choices: [
                Choice(title: "协同建设巴蜀抗战大后方基地（史实）", subtitle: "四川与国民政府工业产能齐增，巴蜀要隘加固", isHistorical: true, effectCode: "ic:sichuan:14|ic:roc:12|fortify:sichuan:4|ally:roc:sichuan"),
                Choice(title: "川军提前扩编出川抗日先锋师（架空）", subtitle: "增编草鞋川军精锐 16,000 人并大幅提升士气", isHistorical: false, effectCode: "spawn_army:sichuan:16000:川军抗日先锋军|morale:sichuan:22|war_support:sichuan:16"),
            ]
        ),
        EventSpec(
            id: "guangxi_june1_1936",
            scenarioIds: ["china_1931"],
            triggerYear: 1936, triggerMonth: 6, minDay: 412,
            title: "两广「六一事变」与桂系北上请缨",
            headline: "李宗仁、白崇禧通电请求北上抗日，和平化解后桂军成为抗战钢铁主力",
            dateLabel: "1936 年 6 月 1 日",
            body: "两广将领高举「抗日救国军」旗号通电全国要求立即对日抗战，危机关头双方克制和平化解，桂系精锐随即纳入全国国防体系，后来在淞沪与台儿庄立下不世功勋。",
            effectSummary: "史实：桂系与国民政府和平联手锁盟，桂军士气与军备大振；架空：桂系强硬自立扩军备战华南。",
            illustration: "scroll_taierzhuang_1938",
            actorSpecId: "guangxi", targetSpecId: "roc",
            choices: [
                Choice(title: "和平化解 · 桂系钢铁狼兵共赴国难（史实）", subtitle: "新桂系与国民政府结盟，全军士气 +20、军备科技 +35", isHistorical: true, effectCode: "ally:roc:guangxi|morale:guangxi:20|tech:guangxi:military:35|stability:roc:8"),
                Choice(title: "桂系独力建设华南模范省与兵工体系（架空）", subtitle: "广西工业产能 +16、筑垒 5 级，固守岭南待变", isHistorical: false, effectCode: "ic:guangxi:16|fortify:guangxi:5|gold:guangxi:350"),
            ]
        ),
        EventSpec(
            id: "taiyuan_xinkou_1937",
            scenarioIds: ["china_1931"],
            triggerYear: 1937, triggerMonth: 10, minDay: 558,
            title: "忻口会战 · 晋绥军与八路军并肩血战太原",
            headline: "郝梦龄将军阵前殉国，八路军夜袭阳明堡机场烧毁敌机二十四架！",
            dateLabel: "1937 年 10 月 13 日",
            body: "全面抗战爆发后，日军板垣师团猛扑晋北，国共两军首次在华北大规模紧密配合作战：正面晋绥与中央军血守忻口二十余日，八路军深入敌后夜袭阳明堡机场重创日军航空兵！",
            effectSummary: "史实：山西筑垒 5 级，晋绥军与根据地双双获 140 日【国共忻口协同】加成；架空：全线集中反击娘子关收复大同。",
            illustration: "scroll_hundred_regiments",
            actorSpecId: "shanxi", targetSpecId: "japan",
            choices: [
                Choice(title: "正面忻口血战 · 敌后夜袭阳明堡（史实）", subtitle: "晋绥与红军协同重创日军，山西城防升至 5 级", isHistorical: true, effectCode: "fortify:shanxi:5|buff:shanxi:忻口血战固守:18:28:1.05:0:140|buff:cpc:夜袭阳明堡奇功:24:20:1.18:0:140|morale:shanxi:20"),
                Choice(title: "抽调晋陕主力合围反攻雁门关（架空）", subtitle: "主动出击力争守住太原与晋北铁路枢纽", isHistorical: false, effectCode: "spawn_army:shanxi:14000:晋北反攻突击军|buff:shanxi:雁门关反攻:26:16:1.12:0:120|gold_months:shanxi:-2"),
            ],
            requireAtWar: ("japan", "roc")
        ),
        EventSpec(
            id: "nanjing_chongqing_relocation_1937",
            scenarioIds: ["china_1931"],
            triggerYear: 1937, triggerMonth: 11, minDay: 575,
            title: "国民政府移驻重庆与实业西迁",
            headline: "卢作孚民生轮船冒死抢运千余家工厂入川，奠定八年持久抗战血脉！",
            dateLabel: "1937 年 11 月 20 日",
            body: "淞沪战局转危之际，国民政府正式宣告移驻山城重庆，爱国实业家与数十万工匠冒着日机轰炸将汉阳兵工厂、江南机器厂及高校典籍抢运入川，创造了世界战争史上的工业大迁徙奇迹！",
            effectSummary: "史实：国民政府与川军工业产能 +26、农商科技 +40、重庆防线筑垒；架空：孤注一掷将机器留守武汉长江一线决战。",
            illustration: "scroll_changsha_1939",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(title: "抢运工厂高校入川 · 移驻重庆持久抗战（史实）", subtitle: "工业产能 +26、西南城防加固、全民持久抗战意志高涨", isHistorical: true, effectCode: "ic:roc:26|ic:sichuan:14|fortify:sichuan:5|tech:roc:economy:40|war_support:roc:14"),
                Choice(title: "留守武汉长江重镇倾力决战（架空）", subtitle: "武汉工业产能激增，紧急武装江防主力师死守中原", isHistorical: false, effectCode: "spawn_army:roc:18000:江防决战总队|buff:roc:死守江汉重镇:20:26:1.0:0:150|gold_months:roc:-2"),
            ],
            requireAtWar: ("japan", "roc")
        ),
        EventSpec(
            id: "nanjing_defense_1937",
            scenarioIds: ["china_1931"],
            triggerYear: 1937, triggerMonth: 12, minDay: 590,
            title: "南京保卫战与全民族悲愤觉醒",
            headline: "雨花台与中华门血战不屈，国殇浩劫激起四万万同胞绝不投降之志！",
            dateLabel: "1937 年 12 月",
            body: "教导总队与各路守军在紫金山与光华门浴血死战。尽管南京最终失陷、惨绝人寰的大屠杀震惊世界，却彻底粉碎了日寇「三个月灭亡中国」的狂梦，四万万中华儿女誓死抗战到底！",
            effectSummary: "史实：全国战争支持度与士气剧增，抗战决心坚不可摧；架空：有序撤出守军主力保存德械骨干退守皖赣。",
            illustration: "scroll_songhu_1937",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(title: "悲愤誓师 · 四万万同胞绝不屈服（史实）", subtitle: "国民政府战争支持度 +24、全军士气 +22，抗战彻底持久化", isHistorical: true, effectCode: "war_support:roc:24|morale:roc:22|law:roc:econ_war|buff:roc:国难雪耻血战:18:24:1.05:0:180"),
                Choice(title: "有序梯次撤离 · 完整保全德械精锐骨干（架空）", subtitle: "减少主力折损、立即重整皖赣防线并提升军备科技", isHistorical: false, effectCode: "fortify:roc:5|tech:roc:military:35|spawn_army:roc:14000:重组德械教导总队"),
            ],
            requireAtWar: ("japan", "roc")
        ),
        EventSpec(
            id: "xuzhou_yellow_river_1938",
            scenarioIds: ["china_1931"],
            triggerYear: 1938, triggerMonth: 5, minDay: 645,
            title: "徐州会战大突围 · 六十万大军跳出合围",
            headline: "李宗仁妙计金蝉脱壳，主力安然撤出苏鲁转进大别山与武汉外围",
            dateLabel: "1938 年 5 月 19 日",
            body: "台儿庄大捷后日军调集三十万重兵南北夹击徐州，中国军队在完成迟滞任务后分五路成功跳出合围圈，粉碎了日军歼灭中国野战主力的企图。",
            effectSummary: "史实：国府与桂系保存野战主力获 120 日机动转移加成；架空：依托鲁南山区反击日军侧翼。",
            illustration: "scroll_taierzhuang_1938",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(title: "五路大突围转进武汉外围（史实）", subtitle: "保存野战主力并获机动与防御加成，成功拖入相持阶段", isHistorical: true, effectCode: "buff:roc:徐州大突围重整:12:22:1.18:0:120|buff:guangxi:大别山机动阻击:16:24:1.15:0:120"),
                Choice(title: "集结汤恩伯与桂系兵团在淮北反突击（架空）", subtitle: "以攻代守痛击日军华北南下纵队，但损耗军费", isHistorical: false, effectCode: "buff:roc:淮北反合围决战:28:12:1.12:0:110|gold_months:roc:-2"),
            ],
            requireAtWar: ("japan", "roc")
        ),
        EventSpec(
            id: "wuhan_wanjialing_1938",
            scenarioIds: ["china_1931"],
            triggerYear: 1938, triggerMonth: 10, minDay: 688,
            title: "武汉会战 · 万家岭大捷",
            headline: "薛岳「反八字阵」合围重创日军第 106 师团，抗战自此转入战略相持！",
            dateLabel: "1938 年 10 月 10 日",
            body: "抗战规模最大的武汉会战历时四月半，薛岳指挥第 9 战区在赣北万家岭几乎全歼日军第 106 师团，日军攻势彻底沦为强弩之末，战局正式步入相持阶段！",
            effectSummary: "史实：国府士气 +24、获 160 日【万家岭铁血反击】加成，日军士气受挫；架空：趁胜追击收复九江。",
            illustration: "scroll_changsha_1939",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(title: "万家岭合围痛击 · 迫敌陷入战略相持（史实）", subtitle: "全军士气 +24、防御 +26%，日军攻势锐减", isHistorical: true, effectCode: "buff:roc:万家岭大捷军威:22:26:1.08:0:160|morale:roc:24|morale:japan:-14"),
                Choice(title: "乘胜全线反攻九江与鄱阳湖防线（架空）", subtitle: "集结精锐猛攻长江南岸，力图扭转华中态势", isHistorical: false, effectCode: "buff:roc:鄱阳湖大反攻:30:14:1.16:0:130|spawn_army:roc:14000:薛岳兵团预备军"),
            ],
            requireAtWar: ("japan", "roc")
        ),
        EventSpec(
            id: "kunlun_pass_1939",
            scenarioIds: ["china_1931"],
            triggerYear: 1939, triggerMonth: 12, minDay: 795,
            title: "桂南会战 · 昆仑关大捷",
            headline: "杜聿明第五军机械化精锐血战群峰，击毙日军「钢军」中村旅团长！",
            dateLabel: "1939 年 12 月 31 日",
            body: "为保卫通往印度支那的国际补给通道，中国唯一的机械化第五军配属桂系部队在昆仑关冒雨仰攻，以血肉之躯攻克险关、重创号称「钢军」的日军第五师团！",
            effectSummary: "史实：国府与桂系军备科技 +40、进攻 +24%、士气大振；架空：顺势收复南宁彻底肃清桂南日军。",
            illustration: "scroll_taierzhuang_1938",
            actorSpecId: "guangxi", targetSpecId: "japan",
            choices: [
                Choice(title: "第五军血战克复昆仑关（史实）", subtitle: "击溃日军钢军旅团，国府与桂军军备科技与士气跃升", isHistorical: true, effectCode: "tech:roc:military:40|buff:roc:昆仑关破敌铁军:24:18:1.10:0:140|buff:guangxi:桂南保卫血战:22:22:1.08:0:140|morale:guangxi:22"),
                Choice(title: "集结西南全军直扑北海海口断敌退路（架空）", subtitle: "乘胜追击重创日军华南登陆军团", isHistorical: false, effectCode: "buff:guangxi:追击桂南日寇:28:14:1.18:0:120|gold_months:guangxi:-1"),
            ],
            requireAtWar: ("japan", "roc")
        ),
        EventSpec(
            id: "wang_puppet_regime_1940",
            scenarioIds: ["china_1931"],
            triggerYear: 1940, triggerMonth: 3, minDay: 830,
            title: "敌后反扫荡与粉碎「以华制华」阴谋",
            headline: "日军在沦陷区拼凑伪政权推行清乡，军民齐声痛斥汉奸卖国行径",
            dateLabel: "1940 年 3 月 30 日",
            body: "深陷中国战场的日军试图扶植汉奸傀儡政权推行「以华制华」，却激起全国军民更大义愤，敌后根据地与正面战场展开更猛烈的破袭反扫荡。",
            effectSummary: "史实：日军后方动荡安定 −8，正面与敌后抗战意志齐升；架空：敌后全面破袭瘫痪华东华北交通线。",
            illustration: "scroll_hundred_regiments",
            actorSpecId: "cpc", targetSpecId: "japan",
            choices: [
                Choice(title: "粉碎伪政权阴谋 · 坚持全面反扫荡（史实）", subtitle: "抗日统一战线士气高涨，根据地防御与游击效率大增", isHistorical: true, effectCode: "buff:cpc:敌后反扫荡铁网:20:30:1.15:0:160|war_support:roc:12|stability:japan:-8"),
                Choice(title: "敌后大破袭并增编华东华北游击纵队（架空）", subtitle: "立即增编敌后主力部队并削弱日军工业补给", isHistorical: false, effectCode: "spawn_army:cpc:16000:敌后抗日反扫荡纵队|ic:japan:-12|morale:cpc:20"),
            ]
        ),
        EventSpec(
            id: "zaoyi_zhang_zizhong_1940",
            scenarioIds: ["china_1931"],
            triggerYear: 1940, triggerMonth: 5, minDay: 860,
            title: "枣宜会战 · 张自忠将军以身殉国",
            headline: "「为国家民族死之决心，海不清，石不烂，决不半点改变！」",
            dateLabel: "1940 年 5 月 16 日",
            body: "枣宜会战中，第三十三集团军总司令张自忠将军亲率少数卫队渡河督战，在南瓜店身中数弹壮烈殉国，成为二战同盟国阵亡的最高军阶将领。重庆十万民众痛哭迎灵，全军誓死守住三峡门户！",
            effectSummary: "史实：国府筑垒鄂西石牌防线、全军士气 +26、战争支持度 +18；架空：援军及时赶到突围并反攻襄樊。",
            illustration: "scroll_changsha_1939",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(title: "哀兵必胜 · 誓死筑垒保卫三峡石牌（史实）", subtitle: "全军悲愤士气 +26、鄂西筑垒 5 级，日军再难西进一步", isHistorical: true, effectCode: "fortify:roc:5|morale:roc:26|war_support:roc:18|buff:roc:忠烈卫国石牌防线:16:30:1.05:0:180"),
                Choice(title: "急调第五战区主力昼夜驰援反攻襄阳（架空）", subtitle: "集中兵力反击汉水两岸，力保襄樊与宜昌门户", isHistorical: false, effectCode: "buff:roc:汉水悲愤反击:28:18:1.16:0:140|spawn_army:roc:12000:鄂北忠勇救援军"),
            ],
            requireAtWar: ("japan", "roc")
        ),
        EventSpec(
            id: "shangaoning_guerrilla_1941",
            scenarioIds: ["china_1931"],
            triggerYear: 1941, triggerMonth: 5, minDay: 960,
            title: "地道战、地雷战与大生产运动",
            headline: "「自己动手，丰衣足食！」敌后军民以人民战争汪洋大海困死侵略者",
            dateLabel: "1941 年 5 月",
            body: "面对残酷封锁与扫荡，敌后根据地开展轰轰烈烈的大生产运动，同时在冀中平原创造地道战、地雷战、麻雀战，让侵华日军陷入寸步难行的人民战争汪洋。",
            effectSummary: "史实：根据地工业产能 +18、农商科技 +45、防御 +32%；架空：抽调精锐民兵升级为正规野战纵队。",
            illustration: "scroll_hundred_regiments",
            actorSpecId: "cpc", targetSpecId: "japan",
            choices: [
                Choice(title: "大生产运动结合地道战地雷战（史实）", subtitle: "自给自足 IC +18、农商科技 +45、本土防御固若金汤", isHistorical: true, effectCode: "ic:cpc:18|tech:cpc:economy:45|fortify:cpc:5|buff:cpc:人民战争地道网:16:32:1.12:0:200"),
                Choice(title: "将基干民兵集中升编为华北野战师（架空）", subtitle: "立即增编 18,000 正规抗日主力转入外线攻势", isHistorical: false, effectCode: "spawn_army:cpc:18000:华北抗日野战纵队|buff:cpc:外线出击扫荡:26:18:1.18:0:160"),
            ]
        ),
        EventSpec(
            id: "yunnan_dianchi_front_1942",
            scenarioIds: ["china_1931"],
            triggerYear: 1942, triggerMonth: 5, minDay: 1080,
            title: "怒江惠通桥血战 · 滇西锁钥死守西南门户",
            headline: "千钧一发炸断惠通桥！滇军与中央军依托怒江峡谷粉碎日军直扑昆明阴谋",
            dateLabel: "1942 年 5 月 5 日",
            body: "日军攻陷缅甸腊戌后企图长驱直入滇西直捣昆明与重庆后院。危急关头守军果断炸毁怒江惠通桥，将日军死死挡在怒江西岸整整两年！",
            effectSummary: "史实：云南筑垒 6 级并获 200 日【怒江天险阻击】加成；架空：云南联合川军提前强渡反攻缅北。",
            illustration: "scroll_changsha_1939",
            actorSpecId: "yunnan", targetSpecId: "japan",
            choices: [
                Choice(title: "炸桥扼守怒江天险 · 保卫西南大后方（史实）", subtitle: "云南边境筑垒 6 级，滇军死守怒江令敌难越雷池一步", isHistorical: true, effectCode: "fortify:yunnan:6|ally:roc:yunnan|buff:yunnan:怒江天险锁钥:16:34:1.05:0:200|morale:yunnan:22"),
                Choice(title: "滇川联军主动出击反攻滇缅公路（架空）", subtitle: "增编滇军精锐并与英印军协同反攻缅甸北部", isHistorical: false, effectCode: "spawn_army:yunnan:14000:滇西反攻远征军|ally:yunnan:uk_india|buff:yunnan:打通滇缅血路:26:18:1.14:0:160"),
            ]
        ),
        EventSpec(
            id: "changde_defense_1943",
            scenarioIds: ["china_1931"],
            triggerYear: 1943, triggerMonth: 11, minDay: 1230,
            title: "常德会战 ·「虎贲」第五十七师血战孤城",
            headline: "「弹尽、援绝、人无、城已破！」八千虎贲将士血战十六昼夜震惊世界",
            dateLabel: "1943 年 11 月 18 日",
            body: "日军重兵进犯湘北粮仓常德，余程万率第八千虎贲将士死守孤城十六昼夜，巷战拼至最后百余人，为外线主力反攻合围赢得宝贵战机！",
            effectSummary: "史实：国民政府士气 +24、获 140 日【虎贲孤城壮气】加成，日军耗损惨重；架空：外线援军提前突入解围。",
            illustration: "scroll_changsha_1939",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(title: "虎贲死守常德 · 外线主力合围反克（史实）", subtitle: "全军斗志昂扬（攻 +22%、防 +28%），日军湘北攻势破产", isHistorical: true, effectCode: "buff:roc:常德虎贲血战:22:28:1.08:0:140|morale:roc:24|morale:japan:-12"),
                Choice(title: "第六、第九战区提前双路合击解常德之围（架空）", subtitle: "及时保全虎贲主力并重创日军华中派遣军", isHistorical: false, effectCode: "spawn_army:roc:14000:湘北解围精锐军|buff:roc:湘北解围反击:28:18:1.15:0:140|gold_months:roc:-1"),
            ],
            requireAtWar: ("japan", "roc")
        ),
        EventSpec(
            id: "hengyang_defense_1944",
            scenarioIds: ["china_1931"],
            triggerYear: 1944, triggerMonth: 6, minDay: 1360,
            title: "衡阳保卫战 · 四十七昼夜孤城血歌",
            headline: "第十军一万七千孤军硬撼日军十万大军四十七昼夜，震动东京内阁倒台！",
            dateLabel: "1944 年 6 月 23 日",
            body: "日军孤注一掷发动「一号作战」企图打通大陆交通线，方先觉率第十军在衡阳筑起「方先觉壕」以弱抗强死守四十七天，毙伤日军数万，成为中国抗战史最惨烈壮丽的守城史诗。",
            effectSummary: "史实：国府与桂系战争支持度与防御大幅跃升，重挫日军战略锐气；架空：西南各系倾力驰援解衡阳之围。",
            illustration: "scroll_changsha_1939",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(title: "血战衡阳四十七日 · 消耗日军最后锐气（史实）", subtitle: "国民政府筑垒加固、士气大振，日军士气暴跌 −18", isHistorical: true, effectCode: "fortify:roc:5|buff:roc:衡阳孤城血歌:18:32:1.04:0:160|morale:japan:-18|war_support:roc:16"),
                Choice(title: "湘桂川粤各军打破门户合力解围（架空）", subtitle: "多方联军齐赴湘南，粉碎日军一号作战企图", isHistorical: false, effectCode: "buff:roc:湘南大解围:26:20:1.15:0:150|buff:guangxi:桂军驰援衡阳:24:20:1.15:0:150|gold_months:roc:-2"),
            ],
            requireAtWar: ("japan", "roc")
        ),
    ]

    // MARK: - 3. 1941 二战亚太风暴新增 12 条因果事件

    private static let v171WW2AsiaEvents: [EventSpec] = [
        EventSpec(
            id: "bataan_corregidor_1942",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1942, triggerMonth: 1, minDay: 35,
            title: "巴丹半岛与科雷希多要塞死守",
            headline: "「我将回来！」美菲守军死守马尼拉湾要塞拖延日军整整五月",
            dateLabel: "1942 年 1 月",
            body: "日军登陆吕宋岛后，美菲联军退入丛林密布的巴丹半岛与岩石要塞科雷希多顽强坚守，打乱了日军原定五十天征服菲律宾的时间表。",
            effectSummary: "史实：菲律宾筑垒 5 级并获 120 日顽强守备，美军太平洋战意大涨；架空：美太舰队冒险突破封锁抢运补给。",
            illustration: "scroll_singapore_1942",
            actorSpecId: "philippines", targetSpecId: "japan",
            choices: [
                Choice(title: "死守巴丹与科雷希多拖延敌军时间表（史实）", subtitle: "菲律宾城防升至 5 级、防御 +30%，美太战争支持度 +14", isHistorical: true, effectCode: "fortify:philippines:5|buff:philippines:巴丹要塞死守:10:30:1.0:0:120|war_support:usa_pacific:14"),
                Choice(title: "美军潜艇与驱逐舰冒死强行补给马尼拉湾（架空）", subtitle: "为菲律宾注入粮饷与援兵，但美军舰队承担风险", isHistorical: false, effectCode: "spawn_army:philippines:10000:巴丹援军纵队|gold:philippines:320|gold_months:usa_pacific:-1"),
            ]
        ),
        EventSpec(
            id: "java_sea_dutch_ei_1942",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1942, triggerMonth: 2, minDay: 72,
            title: "爪哇海海战与巴厘巴板油田焦土",
            headline: "ABDA 联合舰队血战爪哇海，荷印守军炸毁油井不留资敌",
            dateLabel: "1942 年 2 月 27 日",
            body: "日军剑指南洋石油命脉荷属东印度，美英荷澳联合舰队在爪哇海殊死迎战。面对敌众我寡，荷印当局果断实施焦土破坏，将大批炼油厂付之一炬。",
            effectSummary: "史实：荷属东印度焦土抗敌削弱日本战利品产能；架空：荷印联合马来守军集结泗水与巴达维亚决战。",
            illustration: "scroll_singapore_1942",
            actorSpecId: "dutch_ei", targetSpecId: "japan",
            choices: [
                Choice(title: "焦土破坏油田 · 血战爪哇海峡（史实）", subtitle: "日军工业掠夺受挫（IC −12），荷印舰队与守军死战到底", isHistorical: true, effectCode: "ic:japan:-12|buff:dutch_ei:爪哇海联合迎击:14:24:1.0:22:120|morale:dutch_ei:16"),
                Choice(title: "集中英荷海陆残部死守爪哇核心岛（架空）", subtitle: "爪哇岛修筑 5 级海防工事并扩编海防纵队", isHistorical: false, effectCode: "fortify:dutch_ei:5|spawn_army:dutch_ei:12000:巴达维亚海防师|buff:dutch_ei:爪哇岛铁壁:16:28:1.0:16:150"),
            ]
        ),
        EventSpec(
            id: "kokoda_new_guinea_1942",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1942, triggerMonth: 8, minDay: 242,
            title: "科科达小径与莫尔兹比港保卫战",
            headline: "新几内亚雨林血战！盟军彻底粉碎日军南进澳大利亚的野心",
            dateLabel: "1942 年 8 月",
            body: "日军试图翻越崎岖的欧文·斯坦利山脉直取莫尔兹比港，美澳守军在泥泞丛林的科科达小径寸步不让，最终将补给断绝的日军逐回北海岸。",
            effectSummary: "史实：美军太平洋战区获 150 日【雨林反攻】加成与城防巩固；架空：跳过新几内亚直接奇袭拉包尔。",
            illustration: "event_midway_1942",
            actorSpecId: "usa_pacific", targetSpecId: "japan",
            choices: [
                Choice(title: "科科达雨林反击 · 保卫莫尔兹比港（史实）", subtitle: "美军太平洋前哨筑垒 5 级、攻防与士气大增", isHistorical: true, effectCode: "fortify:usa_pacific:5|buff:usa_pacific:科科达雨林反攻:22:24:1.10:15:150|morale:usa_pacific:18"),
                Choice(title: "海空联合直扑拉包尔日军枢纽（架空）", subtitle: "发动高风险两栖奇袭，速度与海战大幅提速", isHistorical: false, effectCode: "buff:usa_pacific:奇袭拉包尔:28:10:1.20:26:120|gold_months:usa_pacific:-2"),
            ]
        ),
        EventSpec(
            id: "salween_counteroffensive_1944",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1944, triggerMonth: 5, minDay: 855,
            title: "滇西大反攻 · 血战松山与腾冲光复",
            headline: "中国远征军强渡怒江！全歼日军拉孟守备队、收复滇西焦土焦城",
            dateLabel: "1944 年 5 月 11 日",
            body: "卫立煌率二十万换装美械的中国远征军强渡怒江，历经三个月血战攻克号称「东方直布罗陀」的松山要塞与腾冲古城，打响中国正面战场首次大规模战略反攻！",
            effectSummary: "史实：国民政府军备科技 +45、获 160 日【滇西反攻血军】加成、国库外援增加；架空：抽调远征军回援豫湘桂正面战线。",
            illustration: "scroll_changsha_1939",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(title: "强渡怒江克复松山腾冲（史实）", subtitle: "正面战场首次大规模战略反攻大胜，科技 +45、攻 +28%", isHistorical: true, effectCode: "tech:roc:military:45|buff:roc:滇西血战大反攻:28:18:1.15:0:160|gold:roc:380|morale:roc:24"),
                Choice(title: "转调精锐美械师急援湘桂正面防线（架空）", subtitle: "放弃急攻松山，优先挡住日军一号作战南下洪流", isHistorical: false, effectCode: "spawn_army:roc:18000:美械湘桂应急军|fortify:roc:5|buff:roc:湘桂铁壁阻击:20:28:1.08:0:160"),
            ]
        ),
        EventSpec(
            id: "saipan_marianas_1944",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1944, triggerMonth: 6, minDay: 895,
            title: "马里亚纳海战与塞班岛决战",
            headline: "「马里亚纳射火鸡！」日本联合舰队航空兵精锐尽丧，绝对国防圈崩塌",
            dateLabel: "1944 年 6 月 19 日",
            body: "美军第 5 舰队携十五艘航母强攻塞班岛，在马里亚纳海空大战中击落数百架日机，从此日本本土彻底暴露在 B-29 战略轰炸机航程之内，东条英机内阁垮台！",
            effectSummary: "史实：美军海军科技 +55、海空压制大增，日本工业与安定重创；架空：联合舰队避战保全舰体转入本土决战。",
            illustration: "scroll_leyte_1944",
            actorSpecId: "usa_pacific", targetSpecId: "japan",
            choices: [
                Choice(title: "强夺塞班岛 · 击溃联合舰队航空兵（史实）", subtitle: "美军海空优势无敌（海 +35%），日本安定 −12、IC −18", isHistorical: true, effectCode: "tech:usa_pacific:naval:55|buff:usa_pacific:马里亚纳绝对制海:24:14:1.15:35:180|ic:japan:-18|stability:japan:-12"),
                Choice(title: "稳步跳岛封锁 · 压缩东京海运生命线（架空）", subtitle: "以潜艇与远程空袭绞杀日本工业，减少登陆伤亡", isHistorical: false, effectCode: "ic:japan:-26|gold:usa_pacific:420|buff:usa_pacific:大洋绞杀封锁:16:18:1.10:30:200"),
            ]
        ),
        EventSpec(
            id: "burma_myitkyina_1944",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1944, triggerMonth: 8, minDay: 935,
            title: "密支那大捷 · 史迪威中印公路贯通",
            headline: "中国驻印军新一军、新六军横扫胡康河谷，大卡车车队欢呼驶入昆明！",
            dateLabel: "1944 年 8 月 3 日",
            body: "孙立人、廖耀湘率中国驻印军与盟军并肩攻克缅北重镇密支那，彻底打破日军对中国的陆上封锁，中印公路与输油管重新贯通西南大后方！",
            effectSummary: "史实：国民政府与英属缅甸工业产能双升、美援物资直通重庆；架空：驻印军顺势南攻仰光解放全缅。",
            illustration: "scroll_taierzhuang_1938",
            actorSpecId: "uk_burma", targetSpecId: "japan",
            choices: [
                Choice(title: "攻克密支那 · 贯通中印公路补给线（史实）", subtitle: "重庆工业产能 +24、国库 +450，英缅与国府协同反攻", isHistorical: true, effectCode: "ic:roc:24|gold:roc:450|ic:uk_burma:16|buff:uk_burma:印缅反攻连捷:24:16:1.16:0:150"),
                Choice(title: "中英美联合精锐乘胜直扑仰光港（架空）", subtitle: "全速南下切断中南半岛日军归路，军心振奋", isHistorical: false, effectCode: "buff:uk_burma:奔袭仰光:30:12:1.22:14:140|buff:roc:新一军南征:26:16:1.18:0:140"),
            ]
        ),
        EventSpec(
            id: "xiangxi_xuefeng_1945",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1945, triggerMonth: 4, minDay: 1185,
            title: "湘西雪峰山会战 · 正面战场最后一役大胜",
            headline: "王耀武第四方面军依托雪峰天险与中美空军合围痛击日军，芷江终迎受降曙光！",
            dateLabel: "1945 年 4 月 9 日",
            body: "日军企图夺取中美空军芷江机场发起最后一次大规模攻势，中国守军在雪峰山丛林深谷设伏反击并获完全制空权掩护，歼敌数万大获全胜！",
            effectSummary: "史实：国府士气 +26、获 140 日【雪峰大捷全面反攻】加成；架空：国共两军同步向华中华北发动总反攻。",
            illustration: "scroll_changsha_1939",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(title: "雪峰山围歼日军 · 保卫芷江胜利门户（史实）", subtitle: "正面战场大获全胜（攻 +30%、士气 +26），日军彻底失去进攻能力", isHistorical: true, effectCode: "buff:roc:雪峰山大捷:30:22:1.18:0:140|morale:roc:26|morale:japan:-18"),
                Choice(title: "正面与敌后同步发动全国总反攻（架空）", subtitle: "重庆与延安同时大举推进，加速收复华中华北名城", isHistorical: false, effectCode: "buff:roc:华中总反攻:28:16:1.20:0:150|buff:yanan:华北大反攻:28:18:1.22:0:150"),
            ]
        ),
        EventSpec(
            id: "tokyo_firebombing_blockade_1945",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1945, triggerMonth: 3, minDay: 1160,
            title: "「饥饿行动」· 水雷封锁与战略大轰炸",
            headline: "关门海峡与濑户内海布满万枚水雷，日本战争机器濒临彻底停摆",
            dateLabel: "1945 年 3 月",
            body: "美军动用 B-29 机群对日本港口航道实施代号「饥饿行动」的大规模空投布雷，彻底切断本土与朝鲜、中国大陆之间的粮煤海运。",
            effectSummary: "史实：日本工业产能 −30、财政锐减，美军海空压制满格；架空：集中兵力提前筹备九州登陆战役。",
            illustration: "scroll_leyte_1944",
            actorSpecId: "usa_pacific", targetSpecId: "japan",
            choices: [
                Choice(title: "全面实施「饥饿行动」海上水雷封锁（史实）", subtitle: "日本工业产能骤降 −30、海运窒息，迫使其走向崩溃", isHistorical: true, effectCode: "ic:japan:-30|gold_months:japan:-2|buff:usa_pacific:大洋水雷封锁网:18:16:1.08:36:180"),
                Choice(title: "提前集结太平洋两栖舰队直逼本土（架空）", subtitle: "美军增编陆战精锐并提升两栖进攻火力", isHistorical: false, effectCode: "spawn_army:usa_pacific:20000:奥林匹克两栖突击军|buff:usa_pacific:两栖强袭准备:30:12:1.20:30:150"),
            ]
        ),
        EventSpec(
            id: "manchukuo_collapse_1945",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1945, triggerMonth: 8, minDay: 1325,
            title: "东北光复 · 关东军与伪满洲国土崩瓦解",
            headline: "白山黑水重回祖国怀抱！抗联战士与红军铁流并肩解放沈阳长春",
            dateLabel: "1945 年 8 月 18 日",
            body: "在苏联远东红军与东北抗日联军凌厉夹击下，伪满洲国傀儡政权宣告彻底垮台，爱新觉罗·溥仪宣布退位，沦陷十四载的东北三省终于迎来光复！",
            effectSummary: "史实：苏联远东与延安/国府协同瓦解伪满，东北抗日军民士气高涨；架空：伪满残部退入长白山负隅顽抗。",
            illustration: "event_august_storm_1945",
            actorSpecId: "ussr_fe", targetSpecId: "manchukuo",
            choices: [
                Choice(title: "粉碎伪满政权 · 光复东北全境（史实）", subtitle: "苏军与抗联势如破竹，伪满士气崩解、安定暴跌", isHistorical: true, effectCode: "war:ussr_fe:manchukuo:0|buff:ussr_fe:光复白山黑水:32:14:1.25:0:120|morale:manchukuo:-35|stability:manchukuo:-30"),
                Choice(title: "延安抗联主力抢先挺进沈阳哈尔滨（架空）", subtitle: "东北抗联快速扩军北进，抢先接管东北重工基地", isHistorical: false, effectCode: "spawn_army:yanan:20000:东北民主联军先锋|buff:yanan:挺进东北工业区:26:16:1.24:0:140|ic:yanan:22"),
            ]
        ),
        EventSpec(
            id: "thailand_free_thai_1944",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1944, triggerMonth: 7, minDay: 915,
            title: "自由泰运动与曼谷政局转向",
            headline: "比里·帕侬荣领导自由泰地下网络联络盟军，暹罗悄然抽身轴心",
            dateLabel: "1944 年 7 月",
            body: "眼见轴心国败象已露，泰国国会迫使亲日军政府下台，自由泰地下组织秘密向盟军传递情报并准备倒戈，力保战后国家独立。",
            effectSummary: "史实：泰国转入中立观望并与英缅停火；架空：泰国彻底倒向同盟国向日军后勤线开火！",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "thailand", targetSpecId: "uk_burma",
            choices: [
                Choice(title: "自由泰掌权 · 停火抽身保全中立（史实）", subtitle: "泰国与英缅停火并转为中立，安定 +10", isHistorical: true, effectCode: "peace:thailand:uk_burma|peace:thailand:roc|neutral:thailand:1|stability:thailand:10"),
                Choice(title: "自由泰公开起义倒向同盟国（架空）", subtitle: "泰国加入同盟并切断日军中南半岛陆上补给", isHistorical: false, effectCode: "ally:uk_burma:thailand|war:thailand:japan:0|buff:thailand:自由泰起义军:20:20:1.12:0:140"),
            ]
        ),
        EventSpec(
            id: "indochina_coup_1945",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1945, triggerMonth: 3, minDay: 1145,
            title: "明号作战与印度支那独立风云",
            headline: "河内与西贡局势剧变，越盟游击队在北部山区迅速壮大",
            dateLabel: "1945 年 3 月 9 日",
            body: "日军发动「明号作战」解除法属印支殖民当局武装，反倒造成殖民统治真空，本土抵抗力量趁势崛起掌控北部山区。",
            effectSummary: "史实：印度支那爆发抵抗运动消耗日军兵力；架空：法印守军提前联合国民政府固守红河三角洲。",
            illustration: "scroll_singapore_1942",
            actorSpecId: "indochina", targetSpecId: "japan",
            choices: [
                Choice(title: "北部山区游击崛起 · 阻击日军控制（史实）", subtitle: "印支增编游击纵队并获山地防御加成，牵制日军南翼", isHistorical: true, effectCode: "spawn_army:indochina:12000:越北独立游击队|buff:indochina:丛林游击抗日:18:28:1.12:0:150|stability:japan:-6"),
                Choice(title: "与重庆联防共守滇越边境（架空）", subtitle: "印支与国民政府结盟协同反击华南日军", isHistorical: false, effectCode: "ally:roc:indochina|fortify:indochina:4|morale:indochina:18"),
            ]
        ),
        EventSpec(
            id: "potsdam_surrender_1945",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1945, triggerMonth: 7, minDay: 1295,
            title: "《波茨坦公告》与反法西斯终战曙光",
            headline: "中美英三国联合敦促日本无条件投降，十四年抗战迎来最后凯歌！",
            dateLabel: "1945 年 7 月 26 日",
            body: "波茨坦公告庄严宣示《开罗宣言》条款必将实施，台湾、澎湖与东北全境必归还中国！反法西斯同盟在亚洲太平洋战场进入最后胜利总清算。",
            effectSummary: "史实：同盟各国士气与安定暴涨，日本战争支持度崩盘；架空：日本本土发动绝望总玉碎顽抗。",
            illustration: "event_august_storm_1945",
            actorSpecId: "usa_pacific", targetSpecId: "japan",
            choices: [
                Choice(title: "颁布波茨坦公告 · 迎接抗战最后胜利（史实）", subtitle: "中、美、苏盟军士气全满，日本战争支持度崩溃 −35", isHistorical: true, effectCode: "morale:roc:30|morale:yanan:30|morale:usa_pacific:28|war_support:japan:-35|stability:roc:14"),
                Choice(title: "日本拒绝公告 · 启动「本土决战」总动员（架空）", subtitle: "日本全境筑垒 7 级展开惨烈本土死守", isHistorical: false, effectCode: "fortify:japan:7|law:japan:econ_total|buff:japan:本土决战死守:14:34:1.0:0:150|tension:10"),
            ]
        ),
    ]

    // MARK: - 4. 一战 1914 & 拿破仑 1812 新增 18 条因果事件

    private static let v171WW1AndNapoleonEvents: [EventSpec] = [
        EventSpec(
            id: "liege_belgium_1914",
            scenarioIds: ["ww1_1914"],
            triggerYear: 1914, triggerMonth: 8, minDay: 10,
            title: "列日要塞阻击战 · 比利时誓死拒借道",
            headline: "「比利时是一个国家，不是一条道路！」十二座环形要塞死扛德军重炮",
            dateLabel: "1914 年 8 月 5 日",
            body: "面对德国要求无条件借道进攻法国的最后通牒，阿尔贝一世断然拒绝。列日要塞在 420 毫米巨炮轰击下死守十一天，彻底打乱了德军施里芬计划的精密时间表！",
            effectSummary: "史实：比利时筑垒 5 级拖延德军并促使英国参战；架空：比利时屈从借道避免国土化为焦土。",
            illustration: "event_schlieffen_1914",
            actorSpecId: "belgium", targetSpecId: "germany",
            choices: [
                Choice(title: "誓死捍卫中立 · 血守列日要塞（史实）", subtitle: "比利时筑垒 5 级并获英法声援，为马恩河赢得宝贵十日", isHistorical: true, effectCode: "fortify:belgium:5|buff:belgium:列日要塞死守:10:34:1.0:0:90|ally:britain:belgium|morale:france:12"),
                Choice(title: "抗议但被迫开放铁路借道（架空）", subtitle: "德军提速直扑巴黎，但比利时保全城池转为中立", isHistorical: false, effectCode: "peace:belgium:germany|neutral:belgium:1|buff:germany:施里芬无阻疾进:20:0:1.25:0:90"),
            ]
        ),
        EventSpec(
            id: "swiss_ww1_neutrality_1914",
            scenarioIds: ["ww1_1914"],
            triggerYear: 1914, triggerMonth: 8, minDay: 18,
            title: "欧陆大浩劫中的瑞士永久中立",
            headline: "瑞士联邦宣布严守武装中立并承担红十字战俘人道救济重任",
            dateLabel: "1914 年 8 月",
            body: "在德、法、奥、意四大交战国环伺的欧陆中心，瑞士紧急动员二十二万边防民兵驻守圣哥达山口，严守永久中立并成为红十字国际人道救援中心。",
            effectSummary: "史实：锁定瑞士永久武装中立、阿尔卑斯筑垒 6 级；架空：加强财政金融建设与边境警戒。",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "switzerland", targetSpecId: nil,
            choices: [
                Choice(title: "武装驻守山口 · 永守红十字中立（史实）", subtitle: "锁定瑞士永久中立，全境筑垒 6 级、安定 +12", isHistorical: true, effectCode: "neutral:switzerland:1|fortify:switzerland:6|stability:switzerland:12|gold:switzerland:260"),
                Choice(title: "扩建阿尔卑斯军工与商贸枢纽（架空）", subtitle: "保持永久中立同时推进经济与防务现代化", isHistorical: false, effectCode: "neutral:switzerland:1|ic:switzerland:12|tech:switzerland:economy:40|gold:switzerland:380"),
            ]
        ),
        EventSpec(
            id: "ypres_trench_1914",
            scenarioIds: ["ww1_1914"],
            triggerYear: 1914, triggerMonth: 10, minDay: 78,
            title: "奔向大海与西线堑壕体系定型",
            headline: "从北海海岸一直延伸至瑞士边境，七百公里铁丝网与战壕锁死西线",
            dateLabel: "1914 年 10 月",
            body: "马恩河奇迹后双方互相向北包抄直至北海海岸，第一次伊普尔战役耗尽了战前职业老兵，西线彻底转入长达四年的残酷堑壕消耗战。",
            effectSummary: "史实：法德双方边境全线筑垒至 6 级，战线防御暴增；架空：德军倾力猛攻海峡港口力求速决。",
            illustration: "scroll_verdun_1916",
            actorSpecId: "france", targetSpecId: "germany",
            choices: [
                Choice(title: "构筑七百公里铁丝网堑壕防线（史实）", subtitle: "法德边境齐升 6 级工事，西线进入惨烈阵地消耗", isHistorical: true, effectCode: "fortify:france:6|fortify:germany:6|buff:france:西线堑壕铁壁:6:28:0.94:0:180|buff:germany:西线纵深堑壕:6:28:0.94:0:180"),
                Choice(title: "双方放弃死守 · 孤注一掷决战佛兰德斯（架空）", subtitle: "西线保持激烈运动战，进攻火力上升但伤亡加剧", isHistorical: false, effectCode: "buff:france:佛兰德斯反攻:24:8:1.12:0:120|buff:germany:海峡港口强攻:24:8:1.12:0:120"),
            ],
            requireAtWar: ("germany", "france")
        ),
        EventSpec(
            id: "suez_sinai_ottoman_1915",
            scenarioIds: ["ww1_1914"],
            triggerYear: 1915, triggerMonth: 2, minDay: 190,
            title: "中东战线 · 苏伊士运河攻防与沙漠风暴",
            headline: "奥斯曼远征军横越西奈沙漠，大英帝国急调殖民军团守卫运河命脉",
            dateLabel: "1915 年 2 月",
            body: "奥斯曼帝国加入同盟国后立即向英帝国生命线苏伊士运河发动突袭；英国则暗中联络阿拉伯部落策动沙漠起义牵制奥斯曼南翼。",
            effectSummary: "史实：英国守住海运命脉并削弱奥斯曼后方安定；架空：奥斯曼重兵封锁运河重创英国岁入。",
            illustration: "scroll_el_alamein_1942",
            actorSpecId: "ottoman", targetSpecId: "britain",
            choices: [
                Choice(title: "英军扼守运河 · 策动中东沙漠袭扰（史实）", subtitle: "英国海军与经济稳固，奥斯曼后方安定 −10", isHistorical: true, effectCode: "buff:britain:运河护航防线:12:22:1.0:18:160|stability:ottoman:-10|gold:britain:300"),
                Choice(title: "奥斯曼倾力强渡西奈切断运河航运（架空）", subtitle: "奥斯曼士气高涨、进攻 +24%，重创英国财政", isHistorical: false, effectCode: "buff:ottoman:西奈沙漠奇袭:24:12:1.12:0:140|gold_months:britain:-2|morale:ottoman:18"),
            ],
            requireAtWar: ("ottoman", "britain")
        ),
        EventSpec(
            id: "serbia_salonika_1915",
            scenarioIds: ["ww1_1914"],
            triggerYear: 1915, triggerMonth: 10, minDay: 420,
            title: "塞尔维亚大撤退与萨洛尼卡战线开辟",
            headline: "塞尔维亚军队翻越冰封阿尔巴尼亚雪山，英法联军登陆希腊开辟巴尔干新战线",
            dateLabel: "1915 年 10 月",
            body: "在德奥保三面夹击下，塞尔维亚军队奇迹般撤至科孚岛休整，随后随英法联军重返萨洛尼卡战线，最终在 1918 年成为击垮同盟国南翼的致命利刃！",
            effectSummary: "史实：塞尔维亚顽强重整获防御与士气加成，英法援助军费；架空：德奥保联军加速肃清巴尔干。",
            illustration: "scroll_tannenberg_1914",
            actorSpecId: "serbia", targetSpecId: "austria_hungary",
            choices: [
                Choice(title: "保存骨干 · 联合英法开辟萨洛尼卡战线（史实）", subtitle: "塞尔维亚重获援军与高昂士气，巴尔干战火不熄", isHistorical: true, effectCode: "spawn_army:serbia:12000:萨洛尼卡复国军团|buff:serbia:巴尔干不屈雄狮:20:28:1.08:0:180|gold:serbia:300|morale:serbia:24"),
                Choice(title: "德奥保铁腕封锁多瑙河彻底压制南翼（架空）", subtitle: "奥匈帝国士气提振、工业产能 +12", isHistorical: false, effectCode: "buff:austria_hungary:多瑙河联军攻势:22:14:1.12:0:140|ic:austria_hungary:12"),
            ]
        ),
        EventSpec(
            id: "romania_entry_1916",
            scenarioIds: ["ww1_1914"],
            triggerYear: 1916, triggerMonth: 8, minDay: 725,
            title: "罗马尼亚加入协约国 · 喀尔巴阡风云",
            headline: "勃鲁西洛夫攻势鼓舞布加勒斯特，罗马尼亚剑指特兰西瓦尼亚",
            dateLabel: "1916 年 8 月 27 日",
            body: "见俄军在东线重创奥匈，罗马尼亚王国毅然结束中立向奥匈帝国宣战，试图收复特兰西瓦尼亚，却立刻招致德军法金汉与马肯森集团的猛烈反扑。",
            effectSummary: "史实：罗马尼亚加入协约国对奥匈宣战；架空：罗马尼亚维持中立高价出口石油粮草。",
            illustration: "scroll_tannenberg_1914",
            actorSpecId: "romania", targetSpecId: "austria_hungary",
            choices: [
                Choice(title: "加入协约国进军特兰西瓦尼亚（史实）", subtitle: "罗马尼亚与俄法结盟并对奥匈宣战，东线再添变数", isHistorical: true, effectCode: "ally:russia:romania|war:romania:austria_hungary:1|buff:romania:收复特兰西瓦尼亚:20:14:1.10:0:120"),
                Choice(title: "继续保持武装中立、两边通商获利（架空）", subtitle: "锁定罗马尼亚中立、国库大增 +450、安定 +10", isHistorical: false, effectCode: "neutral:romania:1|gold:romania:450|stability:romania:10"),
            ]
        ),
        EventSpec(
            id: "zimmermann_submarine_1917",
            scenarioIds: ["ww1_1914"],
            triggerYear: 1917, triggerMonth: 2, minDay: 895,
            title: "无限制潜艇战 · 大西洋窒息赌局",
            headline: "德国潜艇击沉数百万吨商船，英国陷入粮荒危机却迎来全面反潜革新",
            dateLabel: "1917 年 2 月 1 日",
            body: "为打破英国北海封锁，德国宣布重启无限制潜艇战，数月间英国海上补给险些崩盘；危急之际皇家海军推行「护航船队制」，终将潜艇威胁压制。",
            effectSummary: "史实：德军海战突击大增、英国短期失血后海军科技大跃升；架空：德国避免过激潜艇战保全外交空间。",
            illustration: "scroll_jutland_1916",
            actorSpecId: "germany", targetSpecId: "britain",
            choices: [
                Choice(title: "重启无限制潜艇战窒息英伦航道（史实）", subtitle: "德军海战 +26% 并削弱英国财政，英国则革新护航科技 +45", isHistorical: true, effectCode: "buff:germany:无限制潜艇破交:8:0:1.0:26:160|gold_months:britain:-2|tech:britain:naval:45"),
                Choice(title: "遵守海上捕拿法 · 集中资源决战陆地（架空）", subtitle: "德国稳定外交与财政，陆军军备科技 +40", isHistorical: false, effectCode: "tech:germany:military:40|stability:germany:8|gold:germany:320"),
            ],
            requireAtWar: ("germany", "britain")
        ),
        EventSpec(
            id: "caporetto_piave_1917",
            scenarioIds: ["ww1_1914"],
            triggerYear: 1917, triggerMonth: 10, minDay: 1140,
            title: "卡波雷托大溃败与皮亚韦河重整",
            headline: "奥德渗透战术突破伊松佐河防线，意大利全民总动员死守皮亚韦河！",
            dateLabel: "1917 年 10 月 24 日",
            body: "德奥联军采用全新暴风突击渗透战术在卡波雷托重创意军，然而面临亡国危机的意大利痛定思痛更换统帅迪亚兹，在皮亚韦河畔奇迹般稳住战线！",
            effectSummary: "史实：奥德获短期突破加成，意大利在皮亚韦河筑垒 5 级重整士气；架空：英法重兵紧急南下稳住阿尔卑斯。",
            illustration: "scroll_verdun_1916",
            actorSpecId: "italy", targetSpecId: "austria_hungary",
            choices: [
                Choice(title: "撤换统帅 · 死守皮亚韦河奇迹稳线（史实）", subtitle: "意大利边境筑垒 5 级、全民奋起防御 +28%", isHistorical: true, effectCode: "fortify:italy:5|buff:italy:皮亚韦河卫国防线:12:28:1.04:0:160|morale:italy:18"),
                Choice(title: "英法紧急抽调精锐军团入意协同反攻（架空）", subtitle: "协约国联合增援亚平宁，反挫奥匈攻势", isHistorical: false, effectCode: "spawn_army:italy:14000:协约国援意军团|gold:britain:-200|buff:italy:阿尔卑斯反突击:22:22:1.10:0:140"),
            ],
            requireAtWar: ("italy", "austria_hungary")
        ),
        EventSpec(
            id: "passchendaele_cambrai_1917",
            scenarioIds: ["ww1_1914"],
            triggerYear: 1917, triggerMonth: 11, minDay: 1175,
            title: "康布雷战役 · 人类首次大规模坦克集群突破",
            headline: "四百七十六辆菱形坦克碾碎铁丝网与战壕！装甲战争时代正式开启",
            dateLabel: "1917 年 11 月 20 日",
            body: "在没有冗长炮火准备的黎明，英军在康布雷一次性投入近五百辆坦克与步兵协同突击，半日内便撕开兴登堡防线八公里纵深，彻底颠覆了人类陆战形态！",
            effectSummary: "史实：英国军备科技 +65 并获 140 日【坦克集群破垒】加成；架空：英法联手大规模量产雷诺轻型坦克。",
            illustration: "scroll_marne_1914",
            actorSpecId: "britain", targetSpecId: "germany",
            choices: [
                Choice(title: "发动康布雷坦克集群奇袭（史实）", subtitle: "英国军备科技跃升 +65，获 140 日破垒装甲加成", isHistorical: true, effectCode: "tech:britain:military:65|buff:britain:康布雷坦克破垒:28:12:1.14:0:140|morale:britain:16"),
                Choice(title: "英法联合量产雷诺 FT 旋转炮塔坦克（架空）", subtitle: "英法两国双双获得军备科技 +45 与工业产能 +12", isHistorical: false, effectCode: "tech:britain:military:45|tech:france:military:45|ic:france:12|ic:britain:12"),
            ],
            requireAtWar: ("britain", "germany")
        ),
        EventSpec(
            id: "kaiserschlacht_1918",
            scenarioIds: ["ww1_1914"],
            triggerYear: 1918, triggerMonth: 3, minDay: 1295,
            title: "皇帝会战 · 鲁登道夫春季总攻势",
            headline: "东线停火释放百万德军西调！暴风突击队向巴黎发起最后豪赌",
            dateLabel: "1918 年 3 月 21 日",
            body: "《布列斯特和约》生效后，德军将东线数十个精锐师倾巢调往西线，发动旨在彻底击垮英法联军的「皇帝会战」。暴风突击队一度打到距巴黎仅六十公里，却也耗尽了帝国最后一口气。",
            effectSummary: "史实：德军发动 100 日凌厉总攻（攻 +32%、速 ×1.20），但耗尽财政与安定；架空：依托兴登堡防线寻求体面和谈。",
            illustration: "event_schlieffen_1914",
            actorSpecId: "germany", targetSpecId: "france",
            choices: [
                Choice(title: "发动「皇帝会战」背水一战（史实）", subtitle: "暴风突击队攻势凌厉（攻 +32%、速 ×1.20），耗尽国库预备", isHistorical: true, effectCode: "buff:germany:暴风突击总攻:32:4:1.20:0:100|gold_months:germany:-2|stability:germany:-8"),
                Choice(title: "依托兴登堡防线固守以战迫和（架空）", subtitle: "德军边境筑垒 7 级、稳守国境保留帝国实力", isHistorical: false, effectCode: "fortify:germany:7|buff:germany:兴登堡防线死守:10:32:1.0:0:180|stability:germany:6"),
            ],
            requireAtWar: ("germany", "france")
        ),
        // --- 拿破仑 1812 新增 8 条 ---
        EventSpec(
            id: "smolensk_scorched_1812",
            scenarioIds: ["napoleon_1812"],
            triggerYear: 1812, triggerMonth: 8, minDay: 52,
            title: "斯摩棱斯克焦土战 · 巴克莱诱敌深入",
            headline: "熊熊烈焰吞没古城粮仓，俄军保存有生力量继续东撤引诱大军团深入腹地",
            dateLabel: "1812 年 8 月 17 日",
            body: "斯摩棱斯克激战三日后，俄军果断烧毁桥梁与补给库秩序东撤，使拿破仑苦苦追寻的决定性歼灭战一再落空，法军补给线越拉越长。",
            effectSummary: "史实：俄军获 120 日【焦土纵深消耗】防御与机动加成；架空：俄军在斯摩棱斯克与法军提前总决战。",
            illustration: "scroll_borodino_1812",
            actorSpecId: "russia", targetSpecId: "france",
            choices: [
                Choice(title: "实施坚壁清野 · 诱敌深入俄罗斯腹地（史实）", subtitle: "俄军防御 +26%、机动 ×1.14，法军士气与补给受挫", isHistorical: true, effectCode: "buff:russia:坚壁清野纵深诱敌:10:26:1.14:0:120|morale:france:-10|stability:russia:6"),
                Choice(title: "提前在第聂伯河畔与拿破仑正面决战（架空）", subtitle: "俄军斗志昂扬展开反攻，不愿再弃名城", isHistorical: false, effectCode: "buff:russia:斯摩棱斯克决战:24:18:1.06:0:100|morale:russia:18"),
            ],
            requireAtWar: ("france", "russia")
        ),
        EventSpec(
            id: "moscow_fire_1812",
            scenarioIds: ["napoleon_1812"],
            triggerYear: 1812, triggerMonth: 9, minDay: 50,
            title: "莫斯科大火 · 空城焦土",
            headline: "「放弃莫斯科，但保全了俄罗斯军队！」克里姆林宫外火海连天",
            dateLabel: "1812 年 9 月 14 日",
            body: "博罗季诺血战后，库图佐夫在菲利军事会议毅然决定放弃莫斯科并实行彻底坚壁清野。法军刚逼近莫斯科便遭遇冲天大火与粮秣尽毁的绝境，沙皇亚历山大一世拒绝一切和谈！",
            effectSummary: "史实：焦土烧毁莫斯科周边 65% 粮储与补给、俄法锁战至 1814、俄军在塔鲁季诺整补增编哥萨克；架空：法军南下乌克兰富庶粮仓过冬。",
            illustration: "event_winter_1812",
            actorSpecId: "russia", targetSpecId: "france",
            choices: [
                Choice(title: "弃城焚都 · 绝不与入侵者议和（史实）", subtitle: "莫斯科化作焦土空城，切断法军补给并在塔鲁季诺增编哥萨克", isHistorical: true, effectCode: "scorch_province:莫斯科/斯摩棱斯克:65|lock_war:france:russia:1814|spawn_army:russia:14000:塔鲁季诺哥萨克兵团|morale:russia:24|morale:france:-20|buff:russia:卫国誓死不和:20:28:1.12:0:150"),
                Choice(title: "拿破仑提前南下乌克兰富庶粮仓过冬（架空）", subtitle: "法军避开焦土旧道，保全大军团元气并补充军饷", isHistorical: false, effectCode: "gold:france:380|buff:france:南线粮仓整军:18:18:1.12:0:140"),
            ],
            requireAtWar: ("france", "russia"),
            conditions: [
                .atWar("france", "russia"),
                .anyOf([
                    .controlsCity(specId: "france", keywords: ["莫斯科", "Moscow"], minMatches: 1),
                    .armyNearCity(specId: "france", keywords: ["莫斯科", "Moscow"], maxHops: 1),
                ]),
            ],
            maxYear: 1815
        ),
        EventSpec(
            id: "berezina_crossing_1812",
            scenarioIds: ["napoleon_1812"],
            triggerYear: 1812, triggerMonth: 11, minDay: 150,
            title: "别列津纳河血战突围",
            headline: "工兵浸泡在冰河中架起浮桥，拿破仑率老近卫军奇迹跳出三路合围",
            dateLabel: "1812 年 11 月 26 日",
            body: "在零下二十度严寒与三路俄军合围绝境下，法国工兵以生命在冰冷的别列津纳河架起浮桥，内伊元帅亲自断后，掩护皇帝与骨干将领惊险突围西返。",
            effectSummary: "史实：法军老近卫军突围重整军备，俄军获 120 日乘胜西追加成；架空：俄军彻底截断浮桥重创法军主力。",
            illustration: "event_winter_1812",
            actorSpecId: "france", targetSpecId: "russia",
            choices: [
                Choice(title: "工兵浴血架桥 · 保全帝国核心将领团（史实）", subtitle: "法军保存指挥骨干，俄军乘胜西追进入中欧", isHistorical: true, effectCode: "buff:france:老近卫军绝境突围:18:20:1.16:0:90|buff:russia:追击大军团:24:12:1.18:0:120"),
                Choice(title: "库图佐夫全力猛攻河岸扩大战果（架空）", subtitle: "俄军士气飙升 +22、法军安定受创", isHistorical: false, effectCode: "buff:russia:冰河合围歼敌:30:10:1.20:0:100|morale:russia:22|stability:france:-10"),
            ],
            requireAtWar: ("france", "russia")
        ),
        EventSpec(
            id: "vitoria_spain_1813",
            scenarioIds: ["napoleon_1812"],
            triggerYear: 1813, triggerMonth: 6, minDay: 345,
            title: "维多利亚大捷 · 威灵顿横扫伊比利亚",
            headline: "英西葡联军在维多利亚击溃法军，缴获元帅权杖直逼比利牛斯山！",
            dateLabel: "1813 年 6 月 21 日",
            body: "威灵顿公爵统率英、西、葡三国联军在维多利亚大破约瑟夫·波拿巴，一举瓦解法国在西班牙的统治，并将战火推至法国本土南大门！",
            effectSummary: "史实：英国与西班牙获 150 日【伊比利亚凯歌】攻防加成、缴获巨额军资；架空：苏尔特元帅退守比利牛斯险隘。",
            illustration: "scroll_austerlitz_1805",
            actorSpecId: "britain", targetSpecId: "france",
            choices: [
                Choice(title: "英西葡三军齐进越过比利牛斯山（史实）", subtitle: "英西联军士气 +22、进攻 +26%，法军南翼告急", isHistorical: true, effectCode: "buff:britain:维多利亚凯歌:26:16:1.16:10:150|buff:spain:光复伊比利亚:22:20:1.12:0:150|gold:britain:400"),
                Choice(title: "苏尔特抢修比利牛斯山关隘死守法南（架空）", subtitle: "法军南方边境筑垒 5 级，顶住威灵顿北上锋芒", isHistorical: false, effectCode: "fortify:france:5|buff:france:比利牛斯山防线:12:26:1.0:0:150"),
            ]
        ),
        EventSpec(
            id: "dresden_1813",
            scenarioIds: ["napoleon_1812"],
            triggerYear: 1813, triggerMonth: 8, minDay: 410,
            title: "德累斯顿大捷 · 皇帝中欧绝地回响",
            headline: "倾盆大雨中拿破仑以少胜多大破反法联军，中欧战神雄风犹在！",
            dateLabel: "1813 年 8 月 26 日",
            body: "奥地利加入第六次反法同盟后，联军二十余万大军直扑萨克森首府德累斯顿。拿破仑亲率近卫军冒雨急行军驰援，以十二万之师大破二十万联军！",
            effectSummary: "史实：法军获 100 日【德累斯顿神威】（攻 +30%、速 ×1.22）；架空：反法联军严格执行特拉亨堡避战计划消耗法军。",
            illustration: "scroll_austerlitz_1805",
            actorSpecId: "france", targetSpecId: "austria",
            choices: [
                Choice(title: "皇帝亲临德累斯顿痛击联军主力（史实）", subtitle: "法军战神威严再现（攻 +30%、速 ×1.22、士气 +22）", isHistorical: true, effectCode: "buff:france:德累斯顿神威:30:14:1.22:0:100|morale:france:22"),
                Choice(title: "联军坚守特拉亨堡计划避战袭扰元帅分队（架空）", subtitle: "普奥俄三军稳健消耗法军两翼，提升联军协同战力", isHistorical: false, effectCode: "buff:prussia:特拉亨堡合围:20:20:1.14:0:140|buff:austria:波希米亚侧击:18:20:1.10:0:140"),
            ]
        ),
        EventSpec(
            id: "paris_defense_1814",
            scenarioIds: ["napoleon_1812"],
            triggerYear: 1814, triggerMonth: 2, minDay: 580,
            title: "1814 六日战役 · 香槟绝地反击",
            headline: "拿破仑重现意大利战役般的神出鬼没，六日之内连破普俄四支军团！",
            dateLabel: "1814 年 2 月 10 日",
            body: "反法联军跨过莱茵河直逼巴黎，拿破仑仅率数万新兵与老近卫军在马恩河与塞纳河之间神速穿插，六日连战连捷，堪称军事史上内线作战的登峰造极之作。",
            effectSummary: "史实：法军获 100 日【内线作战奇迹】（速 ×1.28、攻 +30%）；架空：法兰西接受法兰克福和议以莱茵河为自然国界！",
            illustration: "scroll_austerlitz_1805",
            actorSpecId: "france", targetSpecId: "prussia",
            choices: [
                Choice(title: "发动香槟六日内线闪电反击（史实）", subtitle: "法军速度 ×1.28、进攻 +30%，奇迹般迟滞联军入巴黎", isHistorical: true, effectCode: "buff:france:六日内线神迹:30:18:1.28:0:100|morale:france:24"),
                Choice(title: "接受法兰克福和约 · 退守莱茵河自然国界（架空）", subtitle: "法国与奥普停火保全帝国体面与国土安定", isHistorical: false, effectCode: "peace:france:austria|peace:france:prussia|stability:france:12|gold:france:350"),
            ]
        ),
        EventSpec(
            id: "congress_of_vienna_1814",
            scenarioIds: ["napoleon_1812"],
            triggerYear: 1814, triggerMonth: 10, minDay: 810,
            title: "维也纳会议与欧洲均势新秩序",
            headline: "梅特涅、卡斯尔雷与塔列朗纵横捭阖，大国重划后拿破仑时代欧陆版图",
            dateLabel: "1814 年 10 月",
            body: "欧陆列强齐聚维也纳商讨战后格局，英奥俄普围绕波兰与萨克森归属展开激烈外交博弈，奠定了长达百年的欧洲协调均势体制。",
            effectSummary: "史实：奥地利、英国治政科技与国库大增，欧陆暂趋缓和；架空：俄普结盟强推东欧扩张引发新裂痕。",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "austria", targetSpecId: "russia",
            choices: [
                Choice(title: "梅特涅主导欧洲均势协调体制（史实）", subtitle: "奥英治政科技 +45、各国安定提升，欧陆迎来均势格局", isHistorical: true, effectCode: "tech:austria:statecraft:45|tech:britain:statecraft:45|stability:austria:12|gold:austria:420"),
                Choice(title: "俄普联手强硬改划中欧版图（架空）", subtitle: "俄普缔结北方军事轴心，英奥紧急戒备", isHistorical: false, effectCode: "ally:russia:prussia|war_support:russia:12|buff:prussia:中欧铁血军势:18:16:1.10:0:180"),
            ]
        ),
        EventSpec(
            id: "ottoman_danube_1812",
            scenarioIds: ["napoleon_1812"],
            triggerYear: 1812, triggerMonth: 6, minDay: 18,
            title: "《布加勒斯特和约》与奥斯曼抉择",
            headline: "俄土抢在拿破仑渡河前夕停火，巴尔干局势系于苏丹一念之间",
            dateLabel: "1812 年 5 月 28 日",
            body: "库图佐夫以高超外交手腕在法军渡过涅曼河前夕与奥斯曼帝国缔结《布加勒斯特和约》，释放了整支俄国多瑙河军团北上夹击拿破仑退路。",
            effectSummary: "史实：俄土缔结互不侵犯，俄国释放南方军团增援；架空：奥斯曼撕约北伐乘虚夺取黑海北岸！",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "ottoman", targetSpecId: "russia",
            choices: [
                Choice(title: "履行布加勒斯特和约 · 暂息黑海干戈（史实）", subtitle: "俄土缔结 4 年互不侵犯条约，奥斯曼休养生息", isHistorical: true, effectCode: "pact:ottoman:russia:4|gold:ottoman:360|spawn_army:russia:14000:多瑙河回援军团"),
                Choice(title: "响应巴黎密使 · 奥斯曼铁骑北伐黑海（架空）", subtitle: "俄国陷入南北两线夹击，奥斯曼向俄宣战并获攻势加成", isHistorical: false, effectCode: "war:ottoman:russia:0|ally:france:ottoman|buff:ottoman:多瑙河北伐铁骑:24:12:1.14:14:150"),
            ]
        ),
    ]

    // MARK: - 5. 1950 冷战风雷新增 10 条因果事件

    private static let v171ColdWarEvents: [EventSpec] = [
        EventSpec(
            id: "inchon_yalu_1950",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1950, triggerMonth: 10, minDay: 120,
            title: "雄赳赳跨过鸭绿江 · 抗美援朝保家卫国",
            headline: "彭德怀率志愿军秘密入朝，长津湖与上甘岭铸就钢铁长城！",
            dateLabel: "1950 年 10 月 19 日",
            body: "战火烧至鸭绿江边之际，中国人民志愿军毅然跨江出征，以惊人意志与夜战穿插战术将战线一路推回三八线附近，打出了新中国数十年的和平建设环境！",
            effectSummary: "史实：新中国增编志愿军精锐、士气 +28、军备科技 +45；架空：各方紧急在板门店开启早期停战谈判。",
            illustration: "event_korean_war_1950",
            actorSpecId: "prc", targetSpecId: "usa",
            choices: [
                Choice(title: "志愿军跨江出征 · 穿插痛击稳固三八线（史实）", subtitle: "新中国增编精锐主力并获 180 日【抗美援朝铁军】加成", isHistorical: true, effectCode: "spawn_army:prc:26000:中国人民志愿军精锐|buff:prc:抗美援朝钢铁意志:26:30:1.18:0:180|tech:prc:military:45|morale:prc:28"),
                Choice(title: "沿鸭绿江严密筑垒戒备 · 优先工业一五计划（架空）", subtitle: "新中国边境筑垒 6 级、工业产能 +26，加速重工业奠基", isHistorical: false, effectCode: "fortify:prc:6|ic:prc:26|tech:prc:economy:50|peace:prc:usa"),
            ]
        ),
        EventSpec(
            id: "schuman_ecsc_1951",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1951, triggerMonth: 4, minDay: 245,
            title: "《舒曼计划》与欧洲煤钢共同体",
            headline: "法德握手把战争命脉煤钢纳入共同管理，欧洲一体化正式启航！",
            dateLabel: "1951 年 4 月 18 日",
            body: "法国外长舒曼倡议将法德及西欧煤钢工业置于共同超国家机构管理之下，化百年宿仇为经济繁荣引擎，为日后欧盟奠定基石。",
            effectSummary: "史实：法国与西欧工业产能双升 +22、农商科技 +45；架空：各国强化民族关税壁垒优先重整常规军备。",
            illustration: "scroll_berlin_airlift_1948",
            actorSpecId: "france", targetSpecId: "west_europe",
            choices: [
                Choice(title: "签署巴黎条约 · 成立欧洲煤钢共同体（史实）", subtitle: "法德西欧经济起飞（IC 各 +22、农商科技 +45、安定 +10）", isHistorical: true, effectCode: "ic:france:22|ic:west_europe:22|tech:france:economy:45|tech:west_europe:economy:45|stability:france:10"),
                Choice(title: "优先推进欧洲防务共同体武装一体（架空）", subtitle: "西欧军备科技 +55、边境筑垒 5 级，强化对东线威慑", isHistorical: false, effectCode: "tech:west_europe:military:55|fortify:west_europe:5|ally:france:west_europe|tension:8"),
            ]
        ),
        EventSpec(
            id: "iran_oil_mideast_1953",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1953, triggerMonth: 8, minDay: 520,
            title: "中东石油国有化与能源版图博弈",
            headline: "波斯湾与运河油轮川流不息，谁掌握中东石油谁就握住了工业世界血脉",
            dateLabel: "1953 年 8 月",
            body: "中东民族主义浪潮高涨，要求收回外国石油租让权；美英与苏联围绕波斯湾与巴格达防务条约展开激烈能源角力。",
            effectSummary: "史实：美英稳住中东石油供应链获工业与财力增援；架空：中东与不结盟国家掌控能源自主，工业跃升！",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "yugo_mideast", targetSpecId: "uk",
            choices: [
                Choice(title: "美英主导中东能源协作格局（史实）", subtitle: "美英财政与工业稳固，中东局势暗流涌动", isHistorical: true, effectCode: "gold:usa:500|gold:uk:420|ic:uk:14|tension:6"),
                Choice(title: "中东石油全面国有化 · 自主工业起飞（架空）", subtitle: "中东与不结盟阵营工业产能 +28、国库暴增 +650！", isHistorical: false, effectCode: "ic:yugo_mideast:28|gold:yugo_mideast:650|tech:yugo_mideast:economy:45|tension:10"),
            ]
        ),
        EventSpec(
            id: "dien_bien_phu_1954",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1954, triggerMonth: 5, minDay: 645,
            title: "奠边府战役与日内瓦和平会议",
            headline: "殖民旧秩序轰然倒塌，亚非拉民族解放浪潮席卷全球！",
            dateLabel: "1954 年 5 月 7 日",
            body: "历经五十六昼夜激战，奠边府法军要塞宣告陷落。日内瓦会议随即召开，标志着欧洲在亚洲数百年的传统殖民体系步入尾声。",
            effectSummary: "史实：法国转向本土现代化改革、新中国与亚非国家声望大涨；架空：西方加大东南亚军事部署引发局势紧张。",
            illustration: "scroll_singapore_1942",
            actorSpecId: "france", targetSpecId: "prc",
            choices: [
                Choice(title: "签署日内瓦协议 · 结束殖民泥潭聚焦本土复兴（史实）", subtitle: "法国节省巨额军费转为经济建设，新中国外交声望大振", isHistorical: true, effectCode: "ic:france:18|stability:france:10|tech:prc:statecraft:50|tension:-6"),
                Choice(title: "美法在东南亚加派远征军强硬介入（架空）", subtitle: "冷战亚洲热战升级，紧张度飙升 +14", isHistorical: false, effectCode: "buff:usa:东南亚远征介入:20:14:1.12:18:180|gold_months:france:-2|tension:14"),
            ]
        ),
        EventSpec(
            id: "hungary_1956_crisis",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1956, triggerMonth: 11, minDay: 880,
            title: "东欧十月风波与华约阵营整固",
            headline: "多瑙河畔风云突变，苏联与华约面临铁腕维稳还是温和改革的抉择",
            dateLabel: "1956 年 11 月",
            body: "苏共二十大之后东欧多国爆发要求改革的浪潮，布达佩斯局势陡然升温。莫斯科权衡铁幕安全与阵营凝聚力，做出了深刻影响冷战走向的决断。",
            effectSummary: "史实：苏联铁腕稳固华约安全带、紧张度 +10；架空：推行温和经互会自主改革换取东欧长期繁荣。",
            illustration: "scroll_nato_warsaw_1955",
            actorSpecId: "ussr", targetSpecId: "warsaw_east",
            choices: [
                Choice(title: "华约联合维稳 · 筑牢东欧战略安全带（史实）", subtitle: "华约同盟铁板一块、边境筑垒 6 级，紧张度 +10", isHistorical: true, effectCode: "ally:ussr:warsaw_east|fortify:warsaw_east:6|stability:ussr:8|tension:10"),
                Choice(title: "允许华约各国推行经济自主与温和改革（架空）", subtitle: "东欧工业产能 +24、安定大增 +14，冷战气氛缓和", isHistorical: false, effectCode: "ic:warsaw_east:24|stability:warsaw_east:14|tech:warsaw_east:economy:45|tension:-6"),
            ]
        ),
        EventSpec(
            id: "india_five_year_1956",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1956, triggerMonth: 4, minDay: 815,
            title: "印度重工业五年计划与不结盟外交",
            headline: "比莱与杜尔加布尔钢铁厂拔地而起，新德里在美苏之间左右逢源",
            dateLabel: "1956 年 4 月",
            body: "尼赫鲁政府推行以重工业与大坝水利为核心的第二个五年计划，同时在美苏冷战间坚持不结盟，两边吸收技术与工业贷款。",
            effectSummary: "史实：印度工业产能 +24、农商科技 +50、国库增裕；架空：印度加速推进核能与国防科研计划。",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "india", targetSpecId: nil,
            choices: [
                Choice(title: "实施重工业五年计划 · 广纳东西方援建（史实）", subtitle: "印度工业产能 +24、经济科技 +50、国库 +420", isHistorical: true, effectCode: "ic:india:24|tech:india:economy:50|gold:india:420|stability:india:8"),
                Choice(title: "优先投资塔塔原子能与陆海国防科研（架空）", subtitle: "印度军备与海军科技双双跃升 +45", isHistorical: false, effectCode: "tech:india:military:45|tech:india:naval:45|ic:india:14"),
            ]
        ),
        EventSpec(
            id: "france_force_de_frappe_1960",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1960, triggerMonth: 2, minDay: 1185,
            title: "「蓝色跳鼠」核爆 · 法兰西独立核威慑",
            headline: "撒哈拉沙漠升起蘑菇云！戴高乐宣告法国跻身世界第四核大国",
            dateLabel: "1960 年 2 月 13 日",
            body: "戴高乐重掌法国政局后坚持防务独立自主，绝不完全依赖美国核保护伞。随着「蓝色跳鼠」原子弹试爆成功，法兰西拥有了令大国敬畏的独立核打击力量！",
            effectSummary: "史实：法国获 2 枚战略核弹、军备科技 +60、全球紧张度 +8；架空：依托北约共享核伞把巨额资金投入西欧航天与民用工业。",
            illustration: "event_uk_hurricane_1952",
            actorSpecId: "france", targetSpecId: nil,
            choices: [
                Choice(title: "引爆「蓝色跳鼠」· 建立独立核打击力量（史实）", subtitle: "法国核武库 +2 枚、军备科技 +60、国际威望大振", isHistorical: true, effectCode: "nuke:france:2|tech:france:military:60|war_support:france:14|tension:8"),
                Choice(title: "依托北约核保护伞 · 巨资投入欧洲工业与航天（架空）", subtitle: "法国工业产能 +28、农商科技 +55、国库 +500", isHistorical: false, effectCode: "ic:france:28|tech:france:economy:55|gold:france:500|stability:france:10"),
            ]
        ),
        EventSpec(
            id: "berlin_wall_1961",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1961, triggerMonth: 8, minDay: 1350,
            title: "柏林墙矗立与查理检查站坦克对峙",
            headline: "美苏主战坦克炮口相距百米对峙十六小时，冷战铁幕彻底实体化",
            dateLabel: "1961 年 8 月 13 日",
            body: "一夜之间铁丝网与混凝土墙将柏林一分为二，随后美苏主战坦克在查理检查站炮口相向。危急时刻双方高层通过秘密渠道各退一步，避免了第三次世界大战。",
            effectSummary: "史实：东西德与华约/西欧双双筑垒 7 级，紧张度 +14；架空：美苏外长意外达成中欧非核缓冲区协定。",
            illustration: "scroll_berlin_airlift_1948",
            actorSpecId: "warsaw_east", targetSpecId: "west_europe",
            choices: [
                Choice(title: "筑起柏林防线 · 双方克制化解坦克对峙（史实）", subtitle: "东西欧洲防线齐升 7 级，冷战进入严密对峙期", isHistorical: true, effectCode: "fortify:warsaw_east:7|fortify:west_europe:7|tension:14|war_support:usa:8|war_support:ussr:8"),
                Choice(title: "签署柏林中立缓和协定 · 缩减前沿重兵（架空）", subtitle: "紧张度大幅回落 −14，东西欧经贸与安定齐升", isHistorical: false, effectCode: "pact:warsaw_east:west_europe:4|tension:-14|gold:west_europe:450|gold:warsaw_east:450"),
            ]
        ),
        EventSpec(
            id: "apollo_space_race_1962",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1962, triggerMonth: 9, minDay: 1475,
            title: "「我们选择登月！」美苏太空与导弹巅峰竞赛",
            headline: "土星五号与 N1 巨型火箭蓄势待发，人类科技在冷战角逐中实现百年飞跃",
            dateLabel: "1962 年 9 月 12 日",
            body: "加加林首飞太空后，肯尼迪在莱斯大学发表震撼世界的登月演说，美苏两国把最顶尖的科学家与千亿美元预算投入航天、电子计算机与洲际运载工程。",
            effectSummary: "史实：美苏军备与经济科技双双飙升 +55、工业产能齐增；架空：开启联合太空探索与战略裁军缓和。",
            illustration: "scroll_cuban_1962",
            actorSpecId: "usa", targetSpecId: "ussr",
            choices: [
                Choice(title: "全速冲刺阿波罗登月与航天军工竞赛（史实）", subtitle: "美苏军备与经济科技各 +55、工业产能 +24", isHistorical: true, effectCode: "tech:usa:military:55|tech:usa:economy:55|tech:ussr:military:55|tech:ussr:economy:55|ic:usa:24|ic:ussr:24"),
                Choice(title: "倡议美苏联合登月与核裁军条约（架空）", subtitle: "全球紧张度骤降 −18，美苏国库与民生大为改善", isHistorical: false, effectCode: "tension:-18|gold:usa:800|gold:ussr:800|stability:usa:12|stability:ussr:12"),
            ]
        ),
        EventSpec(
            id: "japan_shinkansen_1964",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1964, triggerMonth: 10, minDay: 1690,
            title: "东海道新干线与日本经济腾飞奇迹",
            headline: "时速二百一十公里子弹头列车呼啸贯通东京大阪，东亚制造业强势崛起！",
            dateLabel: "1964 年 10 月 1 日",
            body: "伴随东京奥运会开幕与世界首条高速铁路东海道新干线通车，日本电子、造船与汽车工业横扫全球市场，跃居世界经济前列。",
            effectSummary: "史实：日本工业产能 +32、农商与海军造船科技 +55、国库大增；架空：日本扩编远洋舰队强化西太防务。",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "japan", targetSpecId: nil,
            choices: [
                Choice(title: "新干线与制造业奇迹 · 全面经济腾飞（史实）", subtitle: "日本工业产能 +32、经济与造船科技 +55、国库 +750", isHistorical: true, effectCode: "ic:japan:32|tech:japan:economy:55|tech:japan:naval:45|gold:japan:750|stability:japan:12"),
                Choice(title: "经济红利转投海上舰队与航空防务（架空）", subtitle: "日本军备科技 +50、海战实力显著增强", isHistorical: false, effectCode: "tech:japan:military:50|tech:japan:naval:60|ic:japan:18|buff:japan:西太海空防卫:16:22:1.10:28:240"),
            ]
        ),
    ]

    // MARK: - 6. 古典六大剧本（战国 / 三国 / 盛唐 / 宋金 / 战国日本）新增 24 条因果事件

    private static let v171AncientAndSengokuEvents: [EventSpec] = [
        // --- 战国 260 BCE（6 条） ---
        EventSpec(
            id: "shang_yang_military_258bce",
            scenarioIds: ["zhanguo_260bce"],
            triggerYear: -258, triggerMonth: 4, minDay: 45,
            title: "秦行军功爵 · 关中耕战富强",
            headline: "「怯于私斗，勇于公战！」虎狼秦师披甲锐士令关东六国胆寒",
            dateLabel: "周赧王五十七年（前 258 年）",
            body: "秦昭襄王重申商鞅耕战法度，大兴关中水利屯田，凡阵斩敌首者即授爵赏田，使秦国在长平大战后迅速恢复充沛兵源与粮草。",
            effectSummary: "史实：秦国人口增长 +8%、军备科技 +45、攻防加成；架空：秦国宽减赋役休养关中民生。",
            illustration: "scroll_changping_260bce",
            actorSpecId: "qin", targetSpecId: nil,
            choices: [
                Choice(title: "严行军功爵与关中耕战之策（史实）", subtitle: "秦国兵源人口 +8%、军备科技 +45、士气 +18", isHistorical: true, effectCode: "manpower:qin:8|tech:qin:military:45|morale:qin:18|buff:qin:虎狼锐士耕战:22:12:1.10:0:180"),
                Choice(title: "减税宽民 · 充实关中仓廪府库（架空）", subtitle: "秦国国库 +520、安定 +12、农商科技 +45", isHistorical: false, effectCode: "gold:qin:520|stability:qin:12|tech:qin:economy:45"),
            ]
        ),
        EventSpec(
            id: "xinlingjun_qiefu_257bce",
            scenarioIds: ["zhanguo_260bce"],
            triggerYear: -257, triggerMonth: 12, minDay: 125,
            title: "信陵君窃符救赵 · 魏楚合纵大破秦师",
            headline: "朱亥锤杀晋鄙夺兵符，魏无忌率八万精锐联楚春申君解邯郸之围！",
            dateLabel: "前 257 年冬",
            body: "秦军围困赵都邯郸已逾两载，魏王畏秦徘徊观望。信陵君魏无忌纳侯嬴奇计盗取虎符、矫夺邺城大军，协同楚军内外夹击大破秦师，力挽山东六国于既倒！",
            effectSummary: "史实：魏赵楚合纵锁盟并获 150 日解围破秦加成；架空：魏国按兵不动坐视邯郸苦战。",
            illustration: "scroll_changping_260bce",
            actorSpecId: "wei", targetSpecId: "qin",
            choices: [
                Choice(title: "信陵君窃符救赵 · 魏楚合纵破秦（史实）", subtitle: "魏赵楚结盟破秦，获 150 日【窃符救赵】强攻加成", isHistorical: true, effectCode: "ally:wei:zhao|ally:wei:chu|war:wei:qin:0|buff:wei:信陵君合纵破秦:28:18:1.18:0:150|morale:zhao:24"),
                Choice(title: "魏王畏秦固守大梁观望（架空）", subtitle: "魏国保全府库与边城要塞，但山东合纵陷入危局", isHistorical: false, effectCode: "fortify:wei:5|gold:wei:420|stability:wei:6"),
            ]
        ),
        EventSpec(
            id: "yan_zhao_border_251bce",
            scenarioIds: ["zhanguo_260bce"],
            triggerYear: -251, triggerMonth: 6, minDay: 290,
            title: "栗腹伐赵 · 廉颇老当益壮大破燕军",
            headline: "燕王喜轻信赵国长平新败发兵六十万南下，廉颇鄗城一战反围蓟都！",
            dateLabel: "前 251 年",
            body: "燕相栗腹误判赵国壮丁已绝、鼓动燕王发兵南侵，不料老将廉颇与乐乘奋起迎战，于鄗代二城大破燕军并反攻围困燕都蓟城，迫使燕国割五城求和！",
            effectSummary: "史实：燕赵骤起干戈，赵军廉颇老当益壮大振军威；架空：燕赵冰释前嫌共缔北疆互不侵犯同盟。",
            illustration: "scroll_changping_260bce",
            actorSpecId: "yan", targetSpecId: "zhao",
            choices: [
                Choice(title: "栗腹南伐 · 廉颇奋起反击大破燕师（史实）", subtitle: "燕赵开战，赵国激活【廉颇老当益壮】攻防大振", isHistorical: true, effectCode: "war:yan:zhao:0|buff:zhao:廉颇鄗城反击:26:26:1.14:0:150|morale:zhao:22"),
                Choice(title: "燕赵摒弃旧怨 · 缔结北疆抗秦互助盟约（架空）", subtitle: "两国结盟互补铁骑与粮饷，稳固北方抗秦防线", isHistorical: false, effectCode: "ally:yan:zhao|gold:yan:260|gold:zhao:260|stability:zhao:8"),
            ]
        ),
        EventSpec(
            id: "chu_chunshen_248bce",
            scenarioIds: ["zhanguo_260bce"],
            triggerYear: -248, triggerMonth: 5, minDay: 380,
            title: "春申君经营江东 · 楚国徙都寿春中兴",
            headline: "黄歇开凿申江水利、广养三千门客，楚国在江淮重聚百万大军！",
            dateLabel: "前 248 年",
            body: "春申君黄歇受封江东大兴水利农桑，并主持迁都寿春避开秦锋，使地大物博的楚国重新积蓄起与强秦抗衡的雄厚财力与兵甲。",
            effectSummary: "史实：楚国农商科技 +45、国库 +500、寿春筑垒 5 级；架空：楚国趁秦军疲劳主动出兵收复汉中郢都！",
            illustration: "scroll_guandu_200",
            actorSpecId: "chu", targetSpecId: "qin",
            choices: [
                Choice(title: "兴修江东水利 · 固守寿春中兴楚国（史实）", subtitle: "楚国农商科技 +45、国库 +500、筑垒 5 级", isHistorical: true, effectCode: "tech:chu:economy:45|gold:chu:500|fortify:chu:5|manpower:chu:6"),
                Choice(title: "春申君率江淮精兵西进收复郢都（架空）", subtitle: "楚军士气高涨主动对秦发起战略反攻", isHistorical: false, effectCode: "war:chu:qin:0|buff:chu:楚师西进复郢:26:16:1.16:0:150|morale:chu:20"),
            ]
        ),
        EventSpec(
            id: "qin_lvbui_guanzhong_245bce",
            scenarioIds: ["zhanguo_260bce"],
            triggerYear: -245, triggerMonth: 3, minDay: 455,
            title: "吕不韦著《吕氏春秋》与秦招六国客卿",
            headline: "咸阳城门悬千金改一字！李斯、尉缭等天下奇才齐聚秦廷谋划一统",
            dateLabel: "秦王政二年（前 245 年）",
            body: "秦国打破宗室壁垒广纳六国客卿，李斯献《谏逐客书》与「离间六国、远交近攻」大策，秦廷治政与军谋全面压倒关东列国。",
            effectSummary: "史实：秦国治政科技 +55、国库 +460、安定 +10；架空：秦国重用本土军功宗室强化边防铁军。",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "qin", targetSpecId: nil,
            choices: [
                Choice(title: "广纳天下客卿 · 颁行大一统国策（史实）", subtitle: "秦国治政科技 +55、国库 +460、安定 +10", isHistorical: true, effectCode: "tech:qin:statecraft:55|gold:qin:460|stability:qin:10"),
                Choice(title: "倚重关中老秦世族 · 扩建铁骑精锐（架空）", subtitle: "秦国增编关中锐士军团并提升全军士气", isHistorical: false, effectCode: "spawn_army:qin:16000:老秦锐士军团|morale:qin:20"),
            ]
        ),
        EventSpec(
            id: "zhao_li_mu_feiyi_233bce",
            scenarioIds: ["zhanguo_260bce"],
            triggerYear: -233, triggerMonth: 4, minDay: 685,
            title: "肥下之战 · 李牧北调大破秦将桓齮",
            headline: "战国四大名将最后传奇！李牧以骑步合击阵斩秦军十万震动咸阳",
            dateLabel: "前 233 年",
            body: "秦将桓齮率大军猛扑赵国腹地，赵王急调镇守雁门大破匈奴的名将李牧南下挂帅。李牧在肥下以奇兵袭营一战全歼秦军，受封武安君！",
            effectSummary: "史实：赵国获 180 日【武安君李牧守赵】（防 +34%、攻 +24%）、筑垒 5 级；架空：秦行反间计离间赵庭。",
            illustration: "scroll_changping_260bce",
            actorSpecId: "zhao", targetSpecId: "qin",
            choices: [
                Choice(title: "拜李牧为大将军 · 肥下血战破秦（史实）", subtitle: "赵国激活武安君神威（攻 +24%、防 +34%），力挽狂澜", isHistorical: true, effectCode: "fortify:zhao:5|buff:zhao:武安君李牧破秦:24:34:1.14:0:180|morale:zhao:28"),
                Choice(title: "秦廷重金行反间计动摇赵国君臣（架空）", subtitle: "消耗秦国国库削弱赵国安定与士气", isHistorical: false, effectCode: "gold:qin:-450|stability:zhao:-14|morale:zhao:-16"),
            ]
        ),
        // --- 三国 208（6 条） ---
        EventSpec(
            id: "nan_jun_zhouyu_209",
            scenarioIds: ["sanguo_208"],
            triggerYear: 209, triggerMonth: 10, minDay: 145,
            title: "南郡血战 · 周瑜曹仁激战江陵",
            headline: "大都督中箭犹自巡营破敌！江陵雄城易主奠定江南三分大局",
            dateLabel: "建安十四年（209 年）",
            body: "赤壁之战后周瑜挥师北上猛攻荆州枢纽江陵，与曹仁展开长达一年血战。周瑜中流矢仍勉力督战终克南郡，为孙刘稳固长江中游屏障。",
            effectSummary: "史实：东吴获 150 日【周瑜克南郡】攻防加成并略取荆州要地；架空：曹仁死守江陵反击拖住江东水师。",
            illustration: "event_chibi_208",
            actorSpecId: "sunwu", targetSpecId: "caowei",
            choices: [
                Choice(title: "周瑜奋战克江陵 · 稳固长江中游（史实）", subtitle: "东吴进攻 +26%、士气 +20，荆州格局大定", isHistorical: true, effectCode: "buff:sunwu:大都督血战江陵:26:20:1.14:15:150|morale:sunwu:20"),
                Choice(title: "曹仁坚壁固守江陵反挫吴师（架空）", subtitle: "曹魏在江汉筑垒 5 级，死锁荆州门户", isHistorical: false, effectCode: "fortify:caowei:5|buff:caowei:曹仁铁壁守江陵:16:30:1.0:0:150"),
            ]
        ),
        EventSpec(
            id: "sun_liu_marriage_209",
            scenarioIds: ["sanguo_208"],
            triggerYear: 209, triggerMonth: 12, minDay: 175,
            title: "孙刘联姻与「借荆州」大计",
            headline: "鲁肃力主以荆州资刘备共抗曹操，江东与皇叔结成秦晋之好",
            dateLabel: "建安十四年冬（209 年）",
            body: "鲁肃深谋远虑，力劝孙权将南郡借予刘备分担曹操正面压力，并以孙尚香联姻固盟，使孙刘联盟牢不可破、三分天下雏形初成。",
            effectSummary: "史实：孙刘锁定抗曹同盟、双方安定与军备齐升；架空：孙权采纳周瑜之议扣留荆州独霸江南。",
            illustration: "event_chibi_208",
            actorSpecId: "sunwu", targetSpecId: "liubei",
            choices: [
                Choice(title: "采鲁肃深谋 · 孙刘联姻共抗强曹（史实）", subtitle: "孙刘牢锁同盟，刘备获军资助力图谋益州", isHistorical: true, effectCode: "ally:sunwu:liubei|gold:liubei:360|stability:sunwu:8|stability:liubei:10"),
                Choice(title: "采周瑜强硬策 · 江东尽收荆襄全境（架空）", subtitle: "东吴实力大增，但孙刘裂痕提前显现", isHistorical: false, effectCode: "cede_region:liubei:sunwu:江陵/荆州:1|buff:sunwu:江东独霸荆扬:22:16:1.12:18:150|morale:sunwu:16"),
            ]
        ),
        EventSpec(
            id: "ruxu_dock_213",
            scenarioIds: ["sanguo_208"],
            triggerYear: 213, triggerMonth: 1, minDay: 420,
            title: "濡须口对峙 ·「生子当如孙仲谋」",
            headline: "吕蒙筑濡须坞抗曹四十万大军，曹操叹服东吴舟师军容肃整",
            dateLabel: "建安十八年（213 年）",
            body: "曹操率四十万大军南下濡须口，孙权依托吕蒙构筑的濡须水坞与蒙冲斗舰从容迎战。曹操见吴军船阵严整不禁慨叹「生子当如孙仲谋」，终引兵北还。",
            effectSummary: "史实：东吴筑垒 6 级、海军科技 +45 并获 160 日水师防御加成；架空：曹操集结青徐战船强渡长江！",
            illustration: "event_chibi_208",
            actorSpecId: "sunwu", targetSpecId: "caowei",
            choices: [
                Choice(title: "吕蒙筑濡须水坞 · 从容逼退曹军（史实）", subtitle: "东吴筑垒 6 级、水师科技 +45、防御 +30%", isHistorical: true, effectCode: "fortify:sunwu:6|tech:sunwu:naval:45|buff:sunwu:濡须水坞铁壁:14:30:1.0:28:160|morale:sunwu:20"),
                Choice(title: "曹操水陆并进强渡长江决战建业（架空）", subtitle: "曹魏激活大军强渡攻势，江淮大战白热化", isHistorical: false, effectCode: "buff:caowei:魏武强渡大江:26:12:1.14:22:140|gold_months:caowei:-1"),
            ]
        ),
        EventSpec(
            id: "dingjun_mountain_219",
            scenarioIds: ["sanguo_208"],
            triggerYear: 219, triggerMonth: 1, minDay: 685,
            title: "定军山斩夏侯渊 · 刘备进位汉中王",
            headline: "老将黄忠居高临下金鼓震天！法正妙算助刘备全取汉中威震关陇",
            dateLabel: "建安二十四年（219 年）",
            body: "汉中争夺战进入白热化，法正献计火烧鹿角诱敌，老将黄忠率精兵自定军山俯冲阵斩曹魏征西将军夏侯渊！曹操亲征亦无功而返，刘备进位汉中王，蜀汉国势达于极盛！",
            effectSummary: "史实：刘备军威大振（攻 +28%、士气 +26）并重创曹魏西线；架空：曹操严防阳平关与汉中展开持久消耗。",
            illustration: "scroll_guandu_200",
            actorSpecId: "liubei", targetSpecId: "caowei",
            choices: [
                Choice(title: "黄忠奇袭定军山 · 全取汉中称王（史实）", subtitle: "蜀汉进攻 +28%、士气 +26、安定 +12", isHistorical: true, effectCode: "buff:liubei:定军山大捷军威:28:20:1.16:0:180|morale:liubei:26|stability:liubei:12|morale:caowei:-12"),
                Choice(title: "曹操亲率虎豹骑反攻阳平关（架空）", subtitle: "曹魏投入精锐重骑强攻秦岭南麓", isHistorical: false, effectCode: "buff:caowei:虎豹骑反攻汉中:26:18:1.16:0:140|gold_months:caowei:-1"),
            ]
        ),
        EventSpec(
            id: "bai_yi_du_jiang_219",
            scenarioIds: ["sanguo_208"],
            triggerYear: 219, triggerMonth: 11, minDay: 760,
            title: "吕蒙白衣渡江 · 荆州风云骤变",
            headline: "关羽威震华夏之际，江东精锐扮作商贾夜袭烽火台奇取江陵！",
            dateLabel: "建安二十四年冬（219 年）",
            body: "关羽水淹七军包围襄樊令许都震动，孙权却与曹操密谋，遣吕蒙白衣渡江奇袭荆州后方，彻底改写了三国鼎立的力量天平。",
            effectSummary: "史实：东吴背盟袭占荆州要冲并引发吴蜀大战危机；架空：孙权坚守盟约出兵合肥配合关羽两面夹击曹魏！",
            illustration: "event_chibi_208",
            actorSpecId: "sunwu", targetSpecId: "liubei",
            choices: [
                Choice(title: "吕蒙白衣渡江 · 奇袭夺取荆州（史实）", subtitle: "东吴袭取荆州边境并向刘备开战，孙刘盟约破裂", isHistorical: true, effectCode: "cede_region:liubei:sunwu:江陵/襄阳:2|war:sunwu:liubei:0|buff:sunwu:白衣渡江奇袭:26:16:1.20:18:120"),
                Choice(title: "孙权信守盟约 · 亲征合肥配合关羽北伐（架空）", subtitle: "孙刘携手两路猛攻许都洛阳，曹魏危如累卵！", isHistorical: false, effectCode: "ally:sunwu:liubei|war:sunwu:caowei:0|buff:sunwu:江东协同北伐:24:16:1.14:16:160|buff:liubei:威震华夏北伐:26:16:1.14:0:160"),
            ]
        ),
        EventSpec(
            id: "yiling_fire_222",
            scenarioIds: ["sanguo_208"],
            triggerYear: 222, triggerMonth: 6, minDay: 920,
            title: "夷陵之战 · 陆逊火烧连营七百里",
            headline: "书生拜将后发制人！一把烈火定鼎东吴半壁江山与三国长久均势",
            dateLabel: "黄初三年 / 章武二年（222 年）",
            body: "刘备率大军沿江东下伐吴，陆逊坚壁清野退守夷陵拖至盛夏酷暑，待蜀军密布林间扎下七百里连营之际纵火反攻，大破蜀军奠定三分格局。",
            effectSummary: "史实：东吴陆逊获 160 日【火烧连营】神威、蜀汉士气受挫；架空：刘备纳诸葛亮与黄权忠谏稳步水陆并进！",
            illustration: "event_chibi_208",
            actorSpecId: "sunwu", targetSpecId: "liubei",
            choices: [
                Choice(title: "陆逊后发制人 · 火烧连营保江东（史实）", subtitle: "东吴大捷（攻 +30%、防 +26%），三国鼎立格局稳固", isHistorical: true, effectCode: "buff:sunwu:陆逊火烧连营:30:26:1.18:15:160|morale:sunwu:24|morale:liubei:-18"),
                Choice(title: "刘备谨慎分兵水陆协同 · 稳步压向荆南（架空）", subtitle: "蜀汉避开火攻陷阱，精锐水陆步步紧逼夷陵", isHistorical: false, effectCode: "buff:liubei:三峡稳步东征:24:22:1.10:12:150|tech:liubei:military:40"),
            ]
        ),
        // --- 盛唐 755（4 条） ---
        EventSpec(
            id: "tongguan_lingwu_756",
            scenarioIds: ["tang_755"],
            triggerYear: 756, triggerMonth: 7, minDay: 95,
            title: "灵武即位 · 郭子仪李光弼克复两京",
            headline: "朔方精锐挥师东进！大唐中兴名将誓死收复长安洛阳",
            dateLabel: "至德元载（756 年）",
            body: "安史叛军攻破潼关长安之际，太子李亨在灵武即位重整朝纲，起用郭子仪、李光弼统领朔方百战铁骑反攻关中，大唐中兴之火重燃！",
            effectSummary: "史实：大唐增编朔方精锐并获 180 日【克复两京】攻防加成；架空：依托巴蜀粮饷慢图关中。",
            illustration: "scroll_anshi_755",
            actorSpecId: "tang", targetSpecId: nil,
            choices: [
                Choice(title: "起用郭子仪李光弼 · 朔方精锐克复两京（史实）", subtitle: "大唐立即增编朔方铁骑、士气 +26、攻防齐升", isHistorical: true, effectCode: "spawn_army:tang:20000:朔方中兴铁骑|buff:tang:克复两京壮气:28:22:1.18:0:180|morale:tang:26|stability:tang:10"),
                Choice(title: "经营巴蜀江淮财赋 · 蓄力三年再定中原（架空）", subtitle: "大唐国库 +650、农商科技 +45，后勤无比殷实", isHistorical: false, effectCode: "gold:tang:650|tech:tang:economy:45|fortify:tang:5"),
            ]
        ),
        EventSpec(
            id: "tibet_changan_763",
            scenarioIds: ["tang_755"],
            triggerYear: 763, triggerMonth: 10, minDay: 360,
            title: "郭子仪单骑退回纥 · 稳固关中安危",
            headline: "吐蕃趁乱东下威胁长安，老将郭子仪免胄单骑赴约化解强敌合流！",
            dateLabel: "广德元年（763 年）",
            body: "安史之乱初平而唐军疲惫，吐蕃与回纥一度联军逼近泾阳。年近七旬的郭子仪孤身免胄单骑入回纥大营晓以大义，反联回纥铁骑大破吐蕃，再造大唐！",
            effectSummary: "史实：唐与回纥锁盟共击吐蕃、大唐安定 +14；架空：吐蕃铁骑乘虚鲸吞陇右河西重镇。",
            illustration: "scroll_anshi_755",
            actorSpecId: "tang", targetSpecId: "tibet",
            choices: [
                Choice(title: "郭子仪免胄单骑联回纥破吐蕃（史实）", subtitle: "唐与回纥重修同盟、关中转危为安（防御 +26%、安定 +14）", isHistorical: true, effectCode: "ally:tang:uyghur|buff:tang:单骑退敌再造大唐:22:26:1.12:0:160|stability:tang:14"),
                Choice(title: "吐蕃铁骑疾袭河西陇右抢占丝路咽喉（架空）", subtitle: "吐蕃获 150 日高原铁骑强攻加成，威震西陲", isHistorical: false, effectCode: "war:tibet:tang:0|buff:tibet:赞普东下河陇:28:16:1.18:0:150|morale:tibet:22"),
            ]
        ),
        EventSpec(
            id: "nanzhao_tianbao_756",
            scenarioIds: ["tang_755"],
            triggerYear: 756, triggerMonth: 11, minDay: 165,
            title: "南诏雄踞洱海与剑南边防重整",
            headline: "阁罗凤依托苍山洱海崛起西南，剑南节度使急修大渡河防线",
            dateLabel: "至德元载冬（756 年）",
            body: "南诏在天宝战争后势力日盛，控制云南全境与蜀身毒道商旅。西南边疆在大唐平叛之际面临和战抉择。",
            effectSummary: "史实：南诏兴盛国库与山地防御，大唐加固剑南要隘；架空：南诏趁虚北出大渡河图谋成都。",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "nanzhao", targetSpecId: "tang",
            choices: [
                Choice(title: "经营洱海茶马商道 · 剑南筑垒安边（史实）", subtitle: "南诏国库 +360、农商科技 +40，大唐加固剑南防线", isHistorical: true, effectCode: "gold:nanzhao:360|tech:nanzhao:economy:40|fortify:tang:5|fortify:nanzhao:4"),
                Choice(title: "南诏精兵北渡大渡河图谋西蜀（架空）", subtitle: "西南骤燃战火，南诏获丛林山地攻势加成", isHistorical: false, effectCode: "war:nanzhao:tang:0|buff:nanzhao:苍山铁军北上:24:18:1.14:0:140"),
            ]
        ),
        EventSpec(
            id: "tang_two_tax_760",
            scenarioIds: ["tang_755"],
            triggerYear: 760, triggerMonth: 5, minDay: 245,
            title: "刘晏改革江淮漕运与盐铁专卖",
            headline: "千帆转漕重连东南财赋与关中京畿，大唐岁入由枯竭跃增十倍！",
            dateLabel: "上元元年（760 年）",
            body: "理财奇才刘晏疏浚汴河漕运、推行「官收商销」盐法，在不扰民的前提下迅速恢复东南财赋转输长安，成为大唐延续百五十年国祚的经济支柱！",
            effectSummary: "史实：大唐农商与治政科技 +50、国库 +700；架空：大唐减免州郡赋税笼络藩镇军心。",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "tang", targetSpecId: nil,
            choices: [
                Choice(title: "委任刘晏革新江淮漕运盐铁（史实）", subtitle: "大唐国库 +700、经济与治政科技双升 +50", isHistorical: true, effectCode: "gold:tang:700|tech:tang:economy:50|tech:tang:statecraft:40|stability:tang:10"),
                Choice(title: "大减天下赋税 · 休养生息安抚州县（架空）", subtitle: "人口自然增长 +8%、国内安定 +16", isHistorical: false, effectCode: "manpower:tang:8|stability:tang:16|morale:tang:12"),
            ]
        ),
        // --- 宋金 1142（4 条） ---
        EventSpec(
            id: "nsong_river_navy_1148",
            scenarioIds: ["song_jin_1142"],
            triggerYear: 1148, triggerMonth: 6, minDay: 195,
            title: "南宋车船水师与江淮三大防线",
            headline: "踏车巨舰配霹雳火药炮巡弋大江，江淮铁壁锁死北骑南渡之路！",
            dateLabel: "绍兴十八年（1148 年）",
            body: "南宋依托江南发达造船术与火药工艺，打造出速度如飞的轮桨「车船」舰队与江淮城防体系，令女真骑兵虽强于陆战却望江兴叹。",
            effectSummary: "史实：南宋筑垒 6 级、水师科技 +55、海战江防大幅提升；架空：重启北伐整编岳家旧部图谋中原。",
            illustration: "scroll_yancheng_1140",
            actorSpecId: "nsong", targetSpecId: "jin",
            choices: [
                Choice(title: "大造轮桨车船 · 筑牢江淮水陆铁壁（史实）", subtitle: "南宋城防升至 6 级、水师科技 +55、江防稳如泰山", isHistorical: true, effectCode: "fortify:nsong:6|tech:nsong:naval:55|buff:nsong:车船霹雳水师:16:30:1.06:34:200"),
                Choice(title: "重整忠义北伐军 · 誓复两河故土（架空）", subtitle: "增编北伐精锐并获 160 日凌厉攻势加成", isHistorical: false, effectCode: "spawn_army:nsong:18000:忠义北伐精锐军|buff:nsong:还我河山北伐:28:18:1.14:15:160|morale:nsong:24"),
            ]
        ),
        EventSpec(
            id: "jin_shizong_reform_1161",
            scenarioIds: ["song_jin_1142"],
            triggerYear: 1161, triggerMonth: 11, minDay: 455,
            title: "金世宗「大定之治」· 小尧舜盛世",
            headline: "罢兵息民、重农劝学，海陵南侵挫败后金朝迎来最繁荣的黄金时代",
            dateLabel: "大定元年（1161 年）",
            body: "完颜雍于辽阳即位后立即停止穷兵黩武，整肃吏治、减轻猛安谋克与汉民赋税，开启史称「大定之治」的近三十年太平盛世。",
            effectSummary: "史实：金朝与南宋暂缓兵戈、国库 +600、农商治政科技齐升；架空：金朝继续倾举国铁骑强渡长江！",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "jin", targetSpecId: "nsong",
            choices: [
                Choice(title: "罢兵息民 · 开启大定之治黄金时代（史实）", subtitle: "金朝安定 +16、人口增长 +8%、国库 +600、科技大进", isHistorical: true, effectCode: "peace:jin:nsong|stability:jin:16|manpower:jin:8|gold:jin:600|tech:jin:economy:50"),
                Choice(title: "铁骑不止 · 重整六十万大军再渡长江（架空）", subtitle: "金军激活铁浮屠拐子马强攻加成，宋金再燃决战", isHistorical: false, effectCode: "war:jin:nsong:0|buff:jin:铁浮屠渡江强袭:28:14:1.16:10:150|gold_months:jin:-2"),
            ]
        ),
        EventSpec(
            id: "mongol_steppe_unify_1155",
            scenarioIds: ["song_jin_1142"],
            triggerYear: 1155, triggerMonth: 5, minDay: 325,
            title: "漠北诸部会盟 · 草原苍狼铁骑崛起",
            headline: "斡难河畔万马奔腾，金朝北疆界壕烽烟四起！",
            dateLabel: "1155 年夏",
            body: "漠北蒙古诸部在合不勒汗与俺巴孩汗之后持续壮大，精锐弓骑纵横大漠南北，不断袭扰金朝北疆边堡，预告着未来席卷欧亚的草原风暴。",
            effectSummary: "史实：蒙古军备科技 +50、增编草原弓骑精锐并获机动突击加成；架空：蒙古先与西夏通商互通铁器粮帛。",
            illustration: "scroll_yancheng_1140",
            actorSpecId: "mongol", targetSpecId: "jin",
            choices: [
                Choice(title: "漠北会盟整军 · 弓骑铁流威震阴山（史实）", subtitle: "蒙古增编精锐铁骑并获 180 日【草原苍狼】机动加成", isHistorical: true, effectCode: "spawn_army:mongol:16000:漠北怯薛弓骑|tech:mongol:military:50|buff:mongol:草原苍狼铁骑:28:14:1.26:0:180"),
                Choice(title: "与西夏高丽广开马市换取精铁铠甲（架空）", subtitle: "蒙古国库 +460、农商与军备稳步夯实", isHistorical: false, effectCode: "pact:mongol:xixia:4|gold:mongol:460|tech:mongol:economy:40"),
            ]
        ),
        EventSpec(
            id: "xixia_silk_canal_1152",
            scenarioIds: ["song_jin_1142"],
            triggerYear: 1152, triggerMonth: 4, minDay: 265,
            title: "西夏兴修河套古渠与汉藏文教鼎盛",
            headline: "「塞上江南」渠水纵横，仁宗盛世文治武功臻于顶峰",
            dateLabel: "天盛四年（1152 年）",
            body: "夏仁宗李仁孝整修唐徕、汉延古渠灌溉银川平原，颁行《天盛改旧新定律令》并译印大藏经，使西夏在宋金对峙间坐享丝路繁华。",
            effectSummary: "史实：西夏人口增长 +8%、国库 +440、治政经济科技齐升；架空：西夏整编铁鹞子重骑图谋关陇。",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "xixia", targetSpecId: nil,
            choices: [
                Choice(title: "兴修河套水利 · 颁行天盛律令（史实）", subtitle: "西夏人口 +8%、国库 +440、治政经济科技双升", isHistorical: true, effectCode: "manpower:xixia:8|gold:xixia:440|tech:xixia:economy:45|tech:xixia:statecraft:45|stability:xixia:10"),
                Choice(title: "扩编铁鹞子重甲骑兵经略西域（架空）", subtitle: "西夏增编精锐重骑并获 160 日野战加成", isHistorical: false, effectCode: "spawn_army:xixia:12000:铁鹞子重骑军|buff:xixia:贺兰铁鹞子:26:20:1.16:0:160"),
            ]
        ),
        // --- 日本战国 1560（4 条） ---
        EventSpec(
            id: "anegawa_1570",
            scenarioIds: ["sengoku_1560"],
            triggerYear: 1566, triggerMonth: 7, minDay: 485,
            title: "姊川合战 · 织田德川联军破浅井朝仓",
            headline: "浅井长政背盟突袭险象环生，织田信长与松平家康携手血战北近江！",
            dateLabel: "战国近畿风云",
            body: "织田信长上洛之际遭浅井与朝仓两家前后夹击，危机关头织田与清洲盟友松平家康联军在姊川滩头殊死血战，一举击破近江越前联军，稳固畿内霸权！",
            effectSummary: "史实：织田与松平牢锁清洲同盟并获破敌加成；架空：浅井朝仓联合本愿寺组成坚固信长包围网。",
            illustration: "scroll_sekigahara_1600",
            actorSpecId: "oda", targetSpecId: "asakura",
            choices: [
                Choice(title: "织田松平联军血战姊川大破敌阵（史实）", subtitle: "织田松平锁盟并双获 150 日【姊川联战】加成", isHistorical: true, effectCode: "ally:oda:matsudaira|war:oda:asakura:0|buff:oda:姊川血战克敌:26:18:1.15:0:150|buff:matsudaira:三河武士铁壁:24:22:1.10:0:150"),
                Choice(title: "浅井朝仓紧急筑牢小谷城共抗织田（架空）", subtitle: "浅井朝仓锁盟筑垒 5 级，死守北近江门户", isHistorical: false, effectCode: "ally:azai:asakura|fortify:azai:5|fortify:asakura:5|buff:asakura:北陆合纵死守:18:28:1.05:0:150"),
            ]
        ),
        EventSpec(
            id: "mikata_ga_hara_1572",
            scenarioIds: ["sengoku_1560"],
            triggerYear: 1569, triggerMonth: 12, minDay: 645,
            title: "三方原合战 · 武田信玄风林火山西上",
            headline: "甲斐赤备铁骑踏破远江！武田信玄挥师西进剑指京都上洛",
            dateLabel: "战国风林火山",
            body: "甲斐之虎武田信玄亲率三万精锐赤备骑兵翻越信浓南下远江，在三方原以「鱼鳞阵」大破德川织田援军，令整座近畿为之震动！",
            effectSummary: "史实：武田获 160 日【风林火山西上】（攻 +32%、速 ×1.22）；架空：松平家康死守滨松城待织田重兵回援。",
            illustration: "scroll_sekigahara_1600",
            actorSpecId: "takeda", targetSpecId: "matsudaira",
            choices: [
                Choice(title: "武田赤备风林火山 · 席卷三方原（史实）", subtitle: "武田对松平宣战并获 160 日赤备巅峰战力", isHistorical: true, effectCode: "war:takeda:matsudaira:0|buff:takeda:风林火山西上:32:16:1.22:0:160|morale:takeda:24"),
                Choice(title: "家康紧闭滨松城门实施空城计死守（架空）", subtitle: "松平筑垒 6 级坚守待援，保全三河远江主力", isHistorical: false, effectCode: "fortify:matsudaira:6|buff:matsudaira:滨松空城死守:12:34:1.0:0:150|gold:oda:-150|gold:matsudaira:260"),
            ]
        ),
        EventSpec(
            id: "mori_kizugawaguchi_1576",
            scenarioIds: ["sengoku_1560"],
            triggerYear: 1571, triggerMonth: 7, minDay: 780,
            title: "木津川口海战 · 村上水军与铁甲大安宅船",
            headline: "焙烙火矢照亮大阪湾！中国霸主毛利水军与织田九鬼水军激战濑户内海",
            dateLabel: "濑户内海霸权",
            body: "毛利家派遣威震濑户内海的村上水军运粮驰援大阪湾，以焙烙火矢大破织田船队；织田信长随即命九鬼嘉隆建造包覆铁板的「铁甲大安宅船」反夺制海权！",
            effectSummary: "史实：毛利海军科技 +45、水军强盛，织田亦激发铁甲船革新；架空：毛利水陆夹击播磨直捣京都！",
            illustration: "event_sengoku_gun",
            actorSpecId: "mori", targetSpecId: "oda",
            choices: [
                Choice(title: "村上水军火攻破敌 · 九鬼铁甲船应运而生（史实）", subtitle: "毛利与织田双双获水师科技跃升，海上争霸升级", isHistorical: true, effectCode: "tech:mori:naval:50|buff:mori:村上水军焙烙火矢:16:14:1.08:34:160|tech:oda:naval:45"),
                Choice(title: "毛利联结西国大名水陆并进东征近畿（架空）", subtitle: "毛利全力向织田宣战并获西国联军加成", isHistorical: false, effectCode: "war:mori:oda:0|buff:mori:西国水陆东征:26:16:1.14:26:160|morale:mori:20"),
            ]
        ),
        EventSpec(
            id: "tedorigawa_uesugi_1577",
            scenarioIds: ["sengoku_1560"],
            triggerYear: 1572, triggerMonth: 9, minDay: 840,
            title: "手取川合战 ·「军神」上杉谦信威震北陆",
            headline: "毗沙门天战旗冒暴雨夜渡手取川，越后之龙大破柴田胜家北陆军团！",
            dateLabel: "越后军神传奇",
            body: "上杉谦信平定能登七尾城后，趁秋雨暴涨之夜率越后精兵奇袭渡河中的织田北陆大军，大获全胜，令天下大名无不敬畏「越后之龙」的绝世兵法！",
            effectSummary: "史实：上杉家获 180 日【越后军神毗沙门】（攻 +34%、速 ×1.22）；架空：上杉稳固越后海贸与北陆城防。",
            illustration: "scroll_sekigahara_1600",
            actorSpecId: "uesugi", targetSpecId: "oda",
            choices: [
                Choice(title: "夜渡手取川 · 军神亲征威震北陆（史实）", subtitle: "上杉家获 180 日【越后军神】巅峰战力与士气 +28", isHistorical: true, effectCode: "buff:uesugi:越后军神手取川:34:20:1.22:0:180|morale:uesugi:28|tech:uesugi:military:40"),
                Choice(title: "巩固春日山与北陆海港富国图强（架空）", subtitle: "上杉家国库 +480、城防升至 6 级、经济稳步腾飞", isHistorical: false, effectCode: "gold:uesugi:480|fortify:uesugi:6|tech:uesugi:economy:45"),
            ]
        ),
    ]
}
