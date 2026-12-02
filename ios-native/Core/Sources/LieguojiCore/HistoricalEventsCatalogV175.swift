import Foundation

/// v17.5.0 六部近现代官方剧本全量增量事件库（+72 条形势驱动史实与架空事件，总库突破 340+）：
/// - `china_1931`（+14 → 50 条）：局部抗战 9 环 + 全面抗战 11 大会战 + 迁厂工业 + 敌后游击 + 架空终局
/// - `ww2_eve_1936`（+8 → 83 条）：战前外交危机 + 军备爬坡法案 + 小协约国/英法苏三国同盟架空大线
/// - `ww2_europe_1939`（+12 → 73 条）：西线/北非/东线史诗会战 + 大西洋破交 + 战略轰炸 + 瓦尔基里/雅尔塔终局
/// - `ww2_asia_1941`（+12 → 43 条）：马来/爪哇/驼峰/铁底湾/跳岛/马里亚纳/冲绳 + 东南亚游击 + 中途岛日胜/北进架空
/// - `ww1_1914`（+12 → 38 条）：加利西亚/北海封锁/阿拉伯起义/二月十月革命/萨洛尼卡 + 凡尔赛 vs 中欧霸权双终局
/// - `coldwar_1950`（+14 → 36 条）：长津湖/西德入约/加加林/越战/六日战争/阿波罗登月/乒乓外交/SALT/阿富汗/柏林墙倒塌
/// 全部插画键、国家 specId 与算子均与 52 幅离线 EventArt 及 `V9OverhaulTests` / `V175OverhaulTests` 100% 对齐！
extension HistoricalEvents {

    static let expandedEventsV175: [EventSpec] =
        v175China1931Events
        + v175Ww2Eve1936Events
        + v175Ww2Europe1939Events
        + v175Ww2Asia1941Events
        + v175Ww1Events
        + v175ColdWar1950Events

    // MARK: - 1. 民国 1931 局部抗战至全面抗战全量增量（+14 条）

    private static let v175China1931Events: [EventSpec] = [
        EventSpec(
            id: "rehe_gubeikou_1933",
            scenarioIds: ["china_1931"],
            triggerYear: 1933, triggerMonth: 2, minDay: 205,
            title: "热河危局与古北口血战",
            headline: "关东军大举进犯承德，中央军第十七军星夜北上死守长城古北口！",
            dateLabel: "1933 年 2 月",
            body: "日军越过辽西直扑热河省会承德，长城沿线告急。关麟征、黄杰率中央军精锐急驰古北口，与第二十九军大刀队南北呼应，以血肉之躯阻击日军机械化纵队。",
            effectSummary: "史实：华北前线增援精锐 1.8 万并修筑长城工事；架空：东北军与晋绥军联手反攻锦州热河。",
            illustration: "event_mukden_1931",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(title: "星夜增援古北口 · 依托长城阻击（史实）", subtitle: "在北平/天津部署中央军第十七军并筑垒长城防线", isHistorical: true, effectCode: "deploy_army:roc:北平/天津:18000:Infantry:中央军第十七军|fortify:roc:5|buff:roc:长城古北口血战:12:26:1.02:0:140|tension:8"),
                Choice(title: "联合东北军与晋绥军出关反攻热河（架空）", subtitle: "提前打破局部忍让，三路合兵反击关东军侧翼", isHistorical: false, effectCode: "war:roc:japan:0|lock_war:japan:roc:1945|ally:roc:northeast|ally:roc:shanxi|deploy_army:shanxi:太原/北平:15000:Infantry:晋绥援热纵队|tension:16"),
            ],
            conditions: [
                .anyOf([
                    .atWar("japan", "northeast"),
                    .atWar("japan", "roc"),
                    .eventFired("manchukuo_1932"),
                ]),
            ],
            maxYear: 1938
        ),
        EventSpec(
            id: "northeast_kanglian_1934",
            scenarioIds: ["china_1931"],
            triggerYear: 1934, triggerMonth: 11, minDay: 340,
            title: "东北抗日联军 · 白山黑水烽火",
            headline: "杨靖宇、赵尚志、周保中擎起抗联大旗，林海雪原牵制关东军十万精锐！",
            dateLabel: "1934 年 11 月",
            body: "东北虽遭强敌盘踞，但长白山与大小兴安岭密林深处燃起熊熊抗日烽火。东北抗日联军频频破袭满铁干线、伏击日军讨伐队，使侵略者后方寝食难安。",
            effectSummary: "史实：破坏日军满洲补给线并提升中方抗战意志；架空：苏俄远东秘密军援东北抗联。",
            illustration: "event_manchukuo_1932",
            actorSpecId: "cpc", targetSpecId: "japan",
            choices: [
                Choice(title: "依托林海雪原持久破袭满铁（史实）", subtitle: "焦土破袭长春/沈阳日军后勤并鼓舞全军士气", isHistorical: true, effectCode: "scorch_province:长春/哈尔滨:28|buff:cpc:抗联雪原游击:16:28:1.14:0:180|morale:northeast:16|war_support:roc:8"),
                Choice(title: "联络苏联远东秘密输送枪械弹药（架空）", subtitle: "以抗联为支点在黑龙江北岸开辟正规反攻旅", isHistorical: false, effectCode: "lend_lease:ussr_fe:cpc:6:2|spawn_army:cpc:14000:东北抗日联军第一路军|morale:cpc:18|tension:6"),
            ],
            conditions: [
                .anyOf([
                    .eventFired("manchukuo_1932"),
                    .occupiedRatio(attackerSpec: "japan", victimSpec: "northeast", minRatio: 0.45),
                ]),
            ],
            maxYear: 1944
        ),
        EventSpec(
            id: "early_united_front_1934",
            scenarioIds: ["china_1931"],
            triggerYear: 1934, triggerMonth: 6, minDay: 310,
            title: "危局反思 · 停止内战一致对外？",
            headline: "若华北与东北局势恶化，各派系面临「先行攘外」还是「继续内耗」的历史抉择",
            dateLabel: "1934 年 6 月",
            body: "面对日军步步蚕食，民间抗日救亡呼声震天。若国民政府提前停止内战并与红军及地方实力派共商国防，中国的抗战工业与军力整合将提前三年启动！",
            effectSummary: "史实：维持既有格局待局势演变；架空：提前三年组建抗日联合阵线，大幅增强军工产能。",
            illustration: "event_xian_1936",
            actorSpecId: "roc", targetSpecId: "cpc",
            choices: [
                Choice(title: "暂缓联合 · 优先整肃内部防务（史实）", subtitle: "按既有步调整编德械师与后方财政", isHistorical: true, effectCode: "gold_months:roc:1.5|ic:roc:8|fortify:roc:4"),
                Choice(title: "捐弃前嫌 · 提前三年缔结抗日救国同盟（架空）", subtitle: "国共停火结盟并联合晋桂川各军共建国防工业", isHistorical: false, effectCode: "peace:roc:cpc|ally:roc:cpc|ally:roc:shanxi|ally:roc:guangxi|ic:roc:18|ic:cpc:10|war_support:roc:15|tension:10"),
            ],
            conditions: [
                .nationAlive("roc"),
                .nationAlive("cpc"),
                .eventNotFired("xian_incident_1936"),
            ],
            maxYear: 1936
        ),
        EventSpec(
            id: "kanglian_alt_victory_1936",
            scenarioIds: ["china_1931"],
            triggerYear: 1936, triggerMonth: 8, minDay: 360,
            title: "白山黑水大捷 · 东北反攻光复契机",
            headline: "我军已重创关东军并收复东北核心要城！白山黑水即将重归版图",
            dateLabel: "1936 年 8 月",
            body: "出乎东京大本营意料，中国守军不仅顶住了关东军的凌厉攻势，更在东北战场打响绝地反击，沈阳与长春重见青天白日与抗日义旗！",
            effectSummary: "东北军与国民政府声威大震、收回东北重工业产能 +28、全军士气飙升。",
            illustration: "event_mukden_1931",
            actorSpecId: "northeast", targetSpecId: "japan",
            choices: [
                Choice(title: "乘胜光复东北三省 · 重振沈阳兵工厂", subtitle: "东北工业与士气暴涨，构筑关外钢铁防线", isHistorical: false, effectCode: "ic:northeast:28|ic:roc:16|morale:northeast:26|morale:roc:22|fortify:northeast:6|war_support:japan:-18"),
                Choice(title: "稳固辽西防线 · 整编陆海空现代化新军", subtitle: "吸收缴获日械装备提升军事科研", isHistorical: true, effectCode: "tech:northeast:military:60|tech:roc:military:45|gold_months:northeast:3|morale:northeast:18"),
            ],
            conditions: [
                .controlsCity(specId: "northeast", keywords: ["沈阳", "长春", "哈尔滨"], minMatches: 2),
                .atWar("japan", "northeast"),
            ],
            maxYear: 1945
        ),
        EventSpec(
            id: "bailingmiao_1936",
            scenarioIds: ["china_1931"],
            triggerYear: 1936, triggerMonth: 11, minDay: 425,
            title: "百灵庙大捷 · 绥远雪夜奇袭",
            headline: "傅作义冒零下二十度奇袭百灵庙，全歼伪蒙军粉碎日军西进阴谋！",
            dateLabel: "1936 年 11 月 24 日",
            body: "日军策动伪蒙军进犯绥远，傅作义率第三十五军精锐踏雪奔袭百灵庙，以装甲汽车冲破敌阵，一举收复重镇，全国欢腾！",
            effectSummary: "史实：晋绥军声威暴涨、华北抗战意志高昂；架空：晋绥军乘胜东出察哈尔截断日军侧翼。",
            illustration: "scroll_taierzhuang_1938",
            actorSpecId: "shanxi", targetSpecId: "japan",
            choices: [
                Choice(title: "雪夜奇袭百灵庙 · 筑牢绥远防线（史实）", subtitle: "傅作义部获 150 日野战奇袭加成并提升抗战支持度", isHistorical: true, effectCode: "deploy_army:shanxi:太原/呼和浩特:15000:Infantry:第三十五军精锐师|buff:shanxi:百灵庙奇袭:22:24:1.15:0:150|war_support:roc:10|morale:shanxi:20"),
                Choice(title: "乘胜反攻察哈尔 · 进逼张家口（架空）", subtitle: "晋绥与国府提前在塞外向关东军亮剑", isHistorical: false, effectCode: "war:shanxi:japan:0|lock_war:japan:shanxi:1945|buff:shanxi:塞外反击:24:18:1.18:0:160|tension:14"),
            ],
            conditions: [.nationAlive("shanxi"), .nationAlive("japan")],
            maxYear: 1940
        ),
        EventSpec(
            id: "chongqing_factory_move_1937",
            scenarioIds: ["china_1931"],
            triggerYear: 1937, triggerMonth: 11, minDay: 525,
            title: "宜昌大撤退 · 汉阳沈阳兵工西迁重庆",
            headline: "卢作孚民生轮船冒轰炸抢运十万吨机器入川！陪都重庆撑起抗战工业脊梁",
            dateLabel: "1937 年 11 月",
            body: "面对东南沿海与华中相继告急，中国实业家与工人在长江三峡展开史诗级工业大西迁，将沪宁与汉阳兵工厂、炼钢设备抢运至大后方重庆、昆明与贵阳，保留了民族抗战的工业火种。",
            effectSummary: "史实：国民政府与西南大后方工业产能 +24、重庆构筑防空要塞、锁战持久抗战。",
            illustration: "scroll_songhu_1937",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(title: "全力西迁重庆与大后方 · 奠定持久战工业根基（史实）", subtitle: "国府与川军工业产能跃升，后方要塞化", isHistorical: true, effectCode: "ic:roc:24|ic:sichuan:16|fortify:roc:6|gold_months:roc:-1.5|war_support:roc:14"),
                Choice(title: "就地分散迁入湘赣桂山地兵工点（架空）", subtitle: "贴近华南前线供应弹药，缩短补给线", isHistorical: false, effectCode: "ic:roc:18|ic:guangxi:14|buff:roc:前线弹药直供:14:18:1.06:0:180|morale:roc:12"),
            ],
            conditions: [.atWar("japan", "roc")],
            maxYear: 1942
        ),
        EventSpec(
            id: "jinchaji_guerrilla_1938",
            scenarioIds: ["china_1931"],
            triggerYear: 1938, triggerMonth: 1, minDay: 555,
            title: "晋察冀与敌后抗日根据地崛起",
            headline: "八路军深入华北敌后发动群众，把日军占领区变成汪洋大海！",
            dateLabel: "1938 年 1 月",
            body: "聂荣臻、彭德怀、刘伯承、贺龙分率八路军主力挺进太行、五台与冀中平原，开辟晋察冀、晋冀鲁豫等敌后抗日根据地，夜袭铁路炮楼，令日军补给线寸步难行。",
            effectSummary: "史实：编组敌后游击主力、重创日军华北补给线并解锁长期人民战争加成。",
            illustration: "scroll_hundred_regiments",
            actorSpecId: "cpc", targetSpecId: "japan",
            choices: [
                Choice(title: "深入太行华北开辟敌后根据地（史实）", subtitle: "增编敌后主力、破袭北平/天津周边日军补给", isHistorical: true, effectCode: "deploy_army:cpc:太原/延安/西安:20000:Infantry:晋察冀抗日纵队|scorch_province:北平/天津:30|buff:cpc:太行敌后游击:22:34:1.20:0:240|ic:cpc:14"),
                Choice(title: "集中野战兵团协同正面战场大反攻（架空）", subtitle: "在华北平原与日军展开大兵团运动战", isHistorical: false, effectCode: "deploy_army:cpc:太原/延安:24000:Infantry:八路军野战纵队|buff:cpc:华北运动歼敌:28:18:1.22:0:180|gold_months:cpc:-1.5"),
            ],
            conditions: [.anyOf([.atWar("japan", "cpc"), .atWar("japan", "roc")]), .nationAlive("cpc")],
            maxYear: 1944
        ),
        EventSpec(
            id: "new_fourth_army_1939",
            scenarioIds: ["china_1931"],
            triggerYear: 1939, triggerMonth: 3, minDay: 675,
            title: "新四军挺进江南 · 铁军威震大江南北",
            headline: "叶挺、陈毅率新四军东进苏南皖南，直插日军京沪宁核心腹地！",
            dateLabel: "1939 年 3 月",
            body: "江南敌后风云激荡，新四军健儿穿梭于太湖水网与宁沪铁路沿线，频袭日伪据点，牵制华中派遣军大量兵力。",
            effectSummary: "史实：江南敌后增兵并削弱日军沪宁后勤补给；架空：开辟淮海皖东根据地。",
            illustration: "scroll_hundred_regiments",
            actorSpecId: "cpc", targetSpecId: "japan",
            choices: [
                Choice(title: "东进江南水网破袭沪宁线（史实）", subtitle: "编组新四军主力并消耗沪宁日军补给", isHistorical: true, effectCode: "spawn_army:cpc:16000:国民革命军新编第四军|scorch_province:南京/上海:25|buff:cpc:江南铁军破袭:18:26:1.15:0:180"),
                Choice(title: "向江北苏北发展壮大抗日兵源（架空）", subtitle: "扩充后方兵源与军工产能", isHistorical: false, effectCode: "manpower:cpc:12|ic:cpc:10|morale:cpc:14"),
            ],
            conditions: [.anyOf([.atWar("japan", "cpc"), .atWar("japan", "roc")]), .nationAlive("cpc")],
            maxYear: 1945
        ),
        EventSpec(
            id: "suizao_1939",
            scenarioIds: ["china_1931"],
            triggerYear: 1939, triggerMonth: 5, minDay: 705,
            title: "随枣会战 · 第五战区扼守鄂北门户",
            headline: "李宗仁、汤恩伯在桐柏大洪山之间反击日军第十一军，挫败西进襄阳企图！",
            dateLabel: "1939 年 5 月",
            body: "武汉会战后日军企图西扫第五战区主力，中国守军依托大洪山地形展开顽强反击，守住了通往重庆东大门的鄂北屏障。",
            effectSummary: "史实：第五战区与桂系部队防御大增、保卫襄阳武汉外围。",
            illustration: "scroll_changsha_1939",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(title: "依托大洪山反击挫敌锋芒（史实）", subtitle: "第五战区防御 +26%，全军士气提振", isHistorical: true, effectCode: "buff:roc:随枣鄂北防线:16:26:1.06:0:150|morale:guangxi:16|morale:roc:14"),
                Choice(title: "集中桂川精锐反攻武汉外围（架空）", subtitle: "以攻为守争夺江汉平原主动权", isHistorical: false, effectCode: "deploy_army:guangxi:武汉/长沙/南宁:18000:Infantry:桂系反攻兵团|buff:guangxi:江汉反攻:24:14:1.12:0:140"),
            ],
            conditions: [.atWar("japan", "roc")],
            maxYear: 1945
        ),
        EventSpec(
            id: "yenangyaung_1942",
            scenarioIds: ["china_1931"],
            triggerYear: 1942, triggerMonth: 4, minDay: 1120,
            title: "中国远征军入缅 · 仁安羌大捷",
            headline: "孙立人新三十八师以一团孤军夜破强敌，解救七千英军扬威国际！",
            dateLabel: "1942 年 4 月 19 日",
            body: "为保卫中国最后一条国际陆路生命线滇缅公路，十万中国远征军翻越横断山脉入缅作战。新三十八师在仁安羌以少胜多救出被围英军，举世震惊。",
            effectSummary: "史实：获盟军英印军援与远征军精锐加成；架空：巩固怒江天险守卫滇西。",
            illustration: "scroll_singapore_1942",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(title: "精锐出征滇缅 · 仁安羌扬威（史实）", subtitle: "获英印跨洋军援并部署远征军新三十八师", isHistorical: true, effectCode: "lend_lease:uk_india:roc:14:2.5|deploy_army:roc:昆明/重庆:20000:Infantry:中国远征军新三十八师|buff:roc:仁安羌之威:22:20:1.14:0:180"),
                Choice(title: "重兵扼守怒江高黎贡山天险（架空）", subtitle: "滇军与国府共筑西南钢铁屏障", isHistorical: false, effectCode: "fortify:yunnan:6|fortify:roc:5|buff:yunnan:怒江天险:14:32:1.0:0:200"),
            ],
            conditions: [.atWar("japan", "roc"), .nationAlive("uk_india")],
            maxYear: 1946
        ),
        EventSpec(
            id: "yuxianggui_1944",
            scenarioIds: ["china_1931"],
            triggerYear: 1944, triggerMonth: 4, minDay: 1360,
            title: "豫湘桂会战 · 日军打通大陆交通线",
            headline: "日军孤注一掷发动一号作战，洛阳、衡阳、桂林相继爆发惨烈保卫战！",
            dateLabel: "1944 年 4 月",
            body: "太平洋制海权尽失的日军在中国战场发动空前规模的「一号作战」，妄图贯通平汉、粤汉与湘桂铁路。方先觉衡阳孤军死守四十七昼夜，震动中外。",
            effectSummary: "史实：日军发起最后突击但后勤严重拉长；中方坚守湘桂核心城池。",
            illustration: "scroll_changsha_1939",
            actorSpecId: "japan", targetSpecId: "roc",
            choices: [
                Choice(title: "孤注一掷发动一号大攻势（史实）", subtitle: "日军获 120 日突击加成，但兵力与国库深度透支", isHistorical: true, effectCode: "buff:japan:一号作战攻势:24:-6:1.14:0:120|gold_months:japan:-3|buff:roc:衡阳四十七日血战:12:30:1.0:0:150"),
                Choice(title: "转入战略守势收缩兵力保本土（架空）", subtitle: "放弃南下冒险，固守华北华东既有占领区", isHistorical: false, effectCode: "fortify:japan:5|buff:japan:华东固守:8:22:0.96:0:160"),
            ],
            conditions: [.atWar("japan", "roc")],
            maxYear: 1946
        ),
        EventSpec(
            id: "xuefeng_1945",
            scenarioIds: ["china_1931"],
            triggerYear: 1945, triggerMonth: 4, minDay: 1510,
            title: "湘西雪峰山会战 · 正面战场战略大反攻",
            headline: "王耀武第四方面军在雪峰山天险合围全歼日军突击纵队，扭转华南战局！",
            dateLabel: "1945 年 4 月",
            body: "日军企图夺取芷江空军基地，却一头撞进雪峰山崇山峻岭与美械精锐的立体火力网。中国军队自此由持久防御正式转入全线反攻！",
            effectSummary: "史实：国府与八路军获全面反攻加成、日军士气大跌。",
            illustration: "scroll_changsha_1939",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(title: "雪峰山口袋阵合围歼敌 · 转入大反攻（史实）", subtitle: "中方全面反攻 +28% 攻击、日军士气 −20", isHistorical: true, effectCode: "buff:roc:雪峰山战略大反攻:28:22:1.18:0:210|buff:cpc:解放区大反攻:26:20:1.20:0:210|morale:japan:-20|war_support:roc:18"),
                Choice(title: "优先整补美械重炮纵队稳步推进（架空）", subtitle: "提升重炮科技与补给储备", isHistorical: false, effectCode: "tech:roc:military:70|ic:roc:16|buff:roc:美械步炮协同:22:24:1.10:0:180"),
            ],
            conditions: [.atWar("japan", "roc")],
            maxYear: 1947
        ),
        EventSpec(
            id: "guiliu_counter_1945",
            scenarioIds: ["china_1931"],
            triggerYear: 1945, triggerMonth: 6, minDay: 1560,
            title: "桂柳大反攻 · 凯歌收复华南重镇",
            headline: "第三方面军与桂军连克南宁、柳州、桂林，日军华南战线全线溃退！",
            dateLabel: "1945 年 6 月",
            body: "在雪峰山大捷鼓舞下，中国军队向桂柳走廊发起总攻，连续光复华南战略枢纽，为全面光复国土拉开序幕。",
            effectSummary: "史实：中方与桂军乘胜追击、华南失地陆续回归。",
            illustration: "scroll_taierzhuang_1938",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(title: "三路猛攻收复桂林柳州与华南海岸（史实）", subtitle: "国府与桂军获突击加成，迫近华南海港", isHistorical: true, effectCode: "buff:roc:桂柳凯歌追击:26:16:1.20:0:180|buff:guangxi:光复八桂:28:18:1.22:0:180|morale:roc:18"),
                Choice(title: "南北夹击同步推进华北与江南（架空）", subtitle: "全战线发起总攻，缩短抗战进程", isHistorical: false, effectCode: "buff:roc:全战线总反攻:24:14:1.18:0:180|buff:cpc:华北全面反攻:26:16:1.20:0:180"),
            ],
            conditions: [.atWar("japan", "roc")],
            maxYear: 1948
        ),
        EventSpec(
            id: "northeast_liberation_1945",
            scenarioIds: ["china_1931"],
            triggerYear: 1945, triggerMonth: 8, minDay: 1620,
            title: "远东风暴 · 苏军出兵与抗战最终胜利",
            headline: "苏联远东军跨越黑龙江横扫关东军，十四年浴血抗战迎来曙光！",
            dateLabel: "1945 年 8 月 9 日",
            body: "苏联红军百万大军从东西北三面向关东军发起雷霆突击，中国正面战场与敌后解放区同步总攻，侵略者穷途末路！",
            effectSummary: "史实：苏联远东对日宣战并重创关东军，中日全线进入终局决战。",
            illustration: "event_august_storm_1945",
            actorSpecId: "ussr_fe", targetSpecId: "japan",
            choices: [
                Choice(title: "百万红军跨江横扫关东军（史实）", subtitle: "苏联远东对日宣战，重挫日军士气与战意", isHistorical: true, effectCode: "war:ussr_fe:japan:1|deploy_army:ussr_fe:海参崴/伯力:36000:Tank:远东方面军近卫坦克军|buff:ussr_fe:八月风暴雷霆:34:18:1.28:0:160|morale:japan:-28|war_support:japan:-30"),
                Choice(title: "苏联按兵不动、由中国军队独立收复东北（架空）", subtitle: "中方获全军总反攻加成与盟军物资支援", isHistorical: false, effectCode: "lend_lease:ussr_fe:cpc:12:2|buff:roc:独立光复山河:28:20:1.22:0:200|buff:cpc:挺进东北光复:28:20:1.24:0:200"),
            ],
            conditions: [.nationAlive("ussr_fe"), .nationAlive("japan")],
            maxYear: 1949
        ),
    ]

    // MARK: - 2. 二战前夜 1936 战前外交与架空大线增量（+8 条）

    private static let v175Ww2Eve1936Events: [EventSpec] = [
        EventSpec(
            id: "abyssinia_1936",
            scenarioIds: ["ww2_eve_1936"],
            triggerYear: 1936, triggerMonth: 5, minDay: 24,
            title: "阿比西尼亚危机与国联制裁破产",
            headline: "罗马宣布建立东非帝国，英法绥靖令国联集体安全彻底名存实亡！",
            dateLabel: "1936 年 5 月",
            body: "意大利在东非得手后与柏林迅速靠拢，国联半心半意的经济制裁不仅未能遏制扩张，反而彻底暴露了欧洲列强的外强中干。",
            effectSummary: "史实：意大利军心大振、德意靠拢；架空：英法实施石油禁运令地中海骤紧。",
            illustration: "event_anschluss_1938",
            actorSpecId: "italy", targetSpecId: "uk",
            choices: [
                Choice(title: "国联制裁流产 · 罗马柏林轴心初现（史实）", subtitle: "意大利工业与士气提升，紧张度 +8", isHistorical: true, effectCode: "ic:italy:12|morale:italy:14|tension:8"),
                Choice(title: "英法果断实施石油封锁与舰队威慑（架空）", subtitle: "意大利经济受挫，英法战备支持度提升", isHistorical: false, effectCode: "gold_months:italy:-2.5|war_support:uk:10|war_support:france:10|tension:12"),
            ],
            maxYear: 1939
        ),
        EventSpec(
            id: "berlin_olympics_1936",
            scenarioIds: ["ww2_eve_1936"],
            triggerYear: 1936, triggerMonth: 8, minDay: 45,
            title: "柏林奥运与国防军机械化扩编",
            headline: "盛大仪典掩盖不住重工业轰鸣，古德里安正式组建首批装甲师！",
            dateLabel: "1936 年 8 月",
            body: "在宏大宣传外衣下，柏林全力扩建克虏伯军工与装甲部队，首批三个装甲师成型，欧洲陆战形态即将改写。",
            effectSummary: "史实：德国组建第一装甲师并提升装甲科研；架空：偏重民用经济换取国库充盈。",
            illustration: "event_anschluss_1938",
            actorSpecId: "germany", targetSpecId: nil,
            choices: [
                Choice(title: "全力扩编装甲师与俯冲轰炸机队（史实）", subtitle: "柏林部署第一装甲师，军事科技大进", isHistorical: true, effectCode: "deploy_army:germany:柏林:24000:Tank:德国国防军第一装甲师|tech:germany:military:55|ic:germany:14|tension:6"),
                Choice(title: "放缓扩军步伐、夯实外贸与黄金储备（架空）", subtitle: "国库大幅充盈，外交紧张缓和", isHistorical: false, effectCode: "gold_months:germany:4|ic:germany:8|tension:-4"),
            ],
            maxYear: 1939
        ),
        EventSpec(
            id: "ruhr_rearm_1937",
            scenarioIds: ["ww2_eve_1936"],
            triggerYear: 1937, triggerMonth: 4, minDay: 120,
            title: "鲁尔军工法案与四年战备计划",
            headline: "莱茵—鲁尔高炉昼夜不息，合成燃油与重坦生产线全速运转！",
            dateLabel: "1937 年 4 月",
            body: "德国以国家指令推动全面军备爬坡，同步带动全欧各国进入军工竞赛周期。",
            effectSummary: "史实：德国工业产能 +22、启动早期战备动员；英法同步警觉扩军。",
            illustration: "event_munich_1938",
            actorSpecId: "germany", targetSpecId: "france",
            choices: [
                Choice(title: "全面推进鲁尔重工与合成燃料计划（史实）", subtitle: "德国产能暴涨，全球紧张度攀升", isHistorical: true, effectCode: "ic:germany:22|law:germany:econ_early|war_support:germany:10|tension:10"),
                Choice(title: "转向海军 Z 计划与远洋破交舰队（架空）", subtitle: "德国海军科技大进，威胁大西洋航道", isHistorical: false, effectCode: "tech:germany:naval:75|ic:germany:14|tension:8"),
            ],
            maxYear: 1940
        ),
        EventSpec(
            id: "europe_rearmament_1938",
            scenarioIds: ["ww2_eve_1936"],
            triggerYear: 1938, triggerMonth: 5, minDay: 205,
            title: "欧陆军备大爬坡 · 飓风战机与 T-34 蓝图",
            headline: "面对迫近的战争阴云，英法苏波四国同步通过紧急国防扩军预算！",
            dateLabel: "1938 年 5 月",
            body: "皇家空军加速量产喷火与飓风战机，苏联在哈尔科夫加紧研制新一代倾斜装甲坦克，法国升级马奇诺防线与夏尔 B1 重坦。",
            effectSummary: "史实：英、法、苏、波四国工业与国防科技全面提速。",
            illustration: "scroll_britain_1940",
            actorSpecId: "uk", targetSpecId: "germany",
            choices: [
                Choice(title: "签署欧洲防务应急法案 · 全速扩产（史实）", subtitle: "英法苏工业提升、法国补强边境工事", isHistorical: true, effectCode: "ic:uk:18|ic:france:14|ic:ussr:22|fortify:france:5|tech:uk:military:45|tech:ussr:military:45"),
                Choice(title: "英国优先扩充本土雷达链与皇家海军（架空）", subtitle: "英伦海空防御固若金汤", isHistorical: false, effectCode: "tech:uk:naval:70|fortify:uk:6|ic:uk:16|gold_months:uk:2"),
            ],
            maxYear: 1941
        ),
        EventSpec(
            id: "little_entente_stand_1938",
            scenarioIds: ["ww2_eve_1936"],
            triggerYear: 1938, triggerMonth: 9, minDay: 245,
            title: "捷克要塞决意 · 小协约国提前抗德？",
            headline: "波希米亚山地要塞百万大军枕戈待旦，捷克斯洛伐克发出最后求援电！",
            dateLabel: "1938 年 9 月",
            body: "捷克斯洛伐克拥有欧洲最精良的斯柯达军工厂与苏台德坚固要塞。若英法拒绝绥靖或小协约国联手死战，二战将在 1938 年于中欧提前爆发！",
            effectSummary: "史实：捷克孤立无援被迫隐忍；架空：捷法英联手拒绝慕尼黑绥靖，提前决战柏林！",
            illustration: "event_munich_1938",
            actorSpecId: "czechoslovakia", targetSpecId: "germany",
            choices: [
                Choice(title: "迫于外交孤立忍痛接受既成压力（史实）", subtitle: "保留元气但士气低迷", isHistorical: true, effectCode: "war_support:czechoslovakia:-12|fortify:czechoslovakia:4"),
                Choice(title: "拒绝出卖苏台德 · 捷法英提前对德亮剑！（架空）", subtitle: "捷克筑垒死守并拉动法国、英国、波兰提前开战", isHistorical: false, effectCode: "fortify:czechoslovakia:7|ally:czechoslovakia:france|ally:czechoslovakia:uk|war:germany:czechoslovakia:1|war:france:germany:1|lock_war:germany:france:1944|tension:28"),
            ],
            conditions: [.nationAlive("czechoslovakia"), .nationAlive("germany"), .eventNotFired("bohemia_1939")],
            maxYear: 1939
        ),
        EventSpec(
            id: "albania_1939",
            scenarioIds: ["ww2_eve_1936"],
            triggerYear: 1939, triggerMonth: 4, minDay: 295,
            title: "意大利跨越亚得里亚海 · 巴尔干警报",
            headline: "墨索里尼进军地拉那控制奥特朗托海峡，巴尔干火药桶再度升温！",
            dateLabel: "1939 年 4 月 7 日",
            body: "眼见柏林连连扩张，罗马迅速渡海控制巴尔干西岸桥头堡，希腊与南斯拉夫被迫紧急动员备战。",
            effectSummary: "史实：意大利海军与士气提升，希腊与南斯拉夫筑垒备战、紧张度 +10。",
            illustration: "event_bohemia_1939",
            actorSpecId: "italy", targetSpecId: "greece",
            choices: [
                Choice(title: "确立亚得里亚海控制权 · 威慑巴尔干（史实）", subtitle: "意军获海军加成，希腊与南斯拉夫修筑边防", isHistorical: true, effectCode: "buff:italy:亚得里亚海门户:10:6:1.05:18:150|fortify:greece:5|fortify:yugoslavia:4|tension:10"),
                Choice(title: "克制扩张专注地中海舰队现代化（架空）", subtitle: "稳固工业与海军科技", isHistorical: false, effectCode: "ic:italy:12|tech:italy:naval:50"),
            ],
            conditions: [.nationAlive("italy"), .nationAlive("greece")],
            maxYear: 1941
        ),
        EventSpec(
            id: "anglo_polish_pact_1939",
            scenarioIds: ["ww2_eve_1936"],
            triggerYear: 1939, triggerMonth: 5, minDay: 308,
            title: "《英波互助条约》与但泽走廊危机",
            headline: "伦敦与巴黎正式向华沙作出武力安全保证，波兰全军进入一级戒备！",
            dateLabel: "1939 年 5 月",
            body: "绥靖政策在捷克被吞并后彻底破产。英国首相下院宣誓保障波兰独立，英法波同盟成型，欧洲和平进入最后倒计时。",
            effectSummary: "史实：英法波锁盟并在华沙增编守军；架空：波兰尝试与德妥协换取喘息。",
            illustration: "event_fall_weiss_1939",
            actorSpecId: "uk", targetSpecId: "poland",
            choices: [
                Choice(title: "缔结英法波互助同盟 · 保证华沙安全（史实）", subtitle: "波兰加入盟军阵营并紧急编组华沙守军", isHistorical: true, effectCode: "ally:uk:poland|ally:uk:france|deploy_army:poland:华沙/克拉科夫:20000:Infantry:波兰莫德林集团军|war_support:uk:14|tension:12"),
                Choice(title: "促成波德自由市谈判暂缓危机（架空）", subtitle: "华沙避开首波锋芒，局势暂缓", isHistorical: false, effectCode: "pact:germany:poland:2|gold:poland:260|tension:-6"),
            ],
            conditions: [.nationAlive("poland"), .nationAlive("uk"), .eventNotFired("fall_weiss_1939")],
            maxYear: 1940
        ),
        EventSpec(
            id: "moscow_triple_alliance_1939",
            scenarioIds: ["ww2_eve_1936"],
            triggerYear: 1939, triggerMonth: 8, minDay: 325,
            title: "莫斯科三方军事谈判 · 反法西斯提前结盟？",
            headline: "英法代表团乘慢船抵莫斯科，决定人类命运的三方会谈进入最后关头！",
            dateLabel: "1939 年 8 月",
            body: "在苏德密约签字前夕，莫斯科仍在等待英法是否愿意赋予红军过境协同抗德的明确承诺。一念之差，欧陆格局将彻底分叉！",
            effectSummary: "史实：三方谈判破裂转向苏德互不侵犯；架空：英法苏达成铁血三国同盟双向夹击德国！",
            illustration: "event_molotov_ribbentrop",
            actorSpecId: "ussr", targetSpecId: "uk",
            choices: [
                Choice(title: "谈判因互信破产而告吹（史实）", subtitle: "苏联转向争取备战缓冲时间", isHistorical: true, effectCode: "ic:ussr:14|fortify:ussr:4|tension:8"),
                Choice(title: "缔结英法苏反侵略三国同盟！（架空）", subtitle: "苏联提前与英法结盟并向西部集结红军重兵", isHistorical: false, effectCode: "ally:uk:ussr|ally:uk:france|deploy_army:ussr:明斯克/基辅/莫斯科:32000:Tank:苏联西部战略预备方面军|war_support:ussr:16|tension:20"),
            ],
            conditions: [.nationAlive("ussr"), .nationAlive("uk"), .eventNotFired("molotov_ribbentrop_1939")],
            maxYear: 1940
        ),
    ]

    // MARK: - 3. 二战欧洲 1939 西线/北非/东线与终局增量（+12 条）

    private static let v175Ww2Europe1939Events: [EventSpec] = [
        EventSpec(
            id: "sedan_breakthrough_1940",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1940, triggerMonth: 5, minDay: 235,
            title: "色当强渡默兹河 · 镰刀收割大穿插",
            headline: "古德里安与隆美尔装甲集群钻出阿登密林，直扑英吉利海峡切断盟军退路！",
            dateLabel: "1940 年 5 月 14 日",
            body: "曼施坦因奇谋大获成功，德军装甲师避开坚固的马奇诺正面，从阿登森林神兵天降，在色当强渡默兹河疾驰海滨。",
            effectSummary: "史实：德军装甲集群获高速穿插加成并部署古德里安纵队；架空：法军戴高乐装甲师在蒙科尔内实施反击。",
            illustration: "event_fall_gelb_1940",
            actorSpecId: "germany", targetSpecId: "france",
            choices: [
                Choice(title: "装甲集群全力狂飙冲向海峡（史实）", subtitle: "古德里安装甲军高速推进、法军防线震动", isHistorical: true, effectCode: "deploy_army:germany:科隆/布鲁塞尔/柏林:24000:Tank:古德里安第十九装甲军|buff:germany:镰刀收割穿插:30:0:1.35:0:110|morale:france:-14"),
                Choice(title: "戴高乐装甲师在阿登南翼强力反突击（架空）", subtitle: "法军稳住默兹河战线、反攻德军侧翼", isHistorical: false, effectCode: "deploy_army:france:巴黎/梅斯:22000:Tank:戴高乐第四装甲师|buff:france:默兹河装甲反击:24:24:1.15:0:140|morale:france:16"),
            ],
            conditions: [.atWar("germany", "france")],
            maxYear: 1943
        ),
        EventSpec(
            id: "tobruk_afrika_1941",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1941, triggerMonth: 3, minDay: 455,
            title: "沙漠之狐出征 · 隆美尔非洲军团",
            headline: "隆美尔率德军轻装甲纵队驰援利比亚，北非沙漠战局瞬间逆转！",
            dateLabel: "1941 年 3 月",
            body: "面对意军在北非溃败，柏林紧急空运隆美尔与非洲军团驰援地中海，沙漠机动战传奇就此拉开帷幕。",
            effectSummary: "史实：德意北非战力回升、英国强化地中海防御。",
            illustration: "scroll_el_alamein_1942",
            actorSpecId: "germany", targetSpecId: "uk",
            choices: [
                Choice(title: "派遣隆美尔非洲军团机动突击（史实）", subtitle: "德意联军机动与突击显著增强", isHistorical: true, effectCode: "buff:germany:沙漠之狐机动:18:10:1.20:0:150|buff:italy:非洲军团协防:16:18:1.10:0:150|morale:italy:16"),
                Choice(title: "留存装甲精锐全力筹备东线大战（架空）", subtitle: "德国本土重装甲产能 +14", isHistorical: false, effectCode: "ic:germany:14|gold_months:germany:1.5"),
            ],
            conditions: [.atWar("germany", "uk"), .nationAlive("italy")],
            maxYear: 1944
        ),
        EventSpec(
            id: "kiev_encirclement_1941",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1941, triggerMonth: 9, minDay: 615,
            title: "乌克兰大合围 · 基辅血战",
            headline: "德军南北钳形夹击乌克兰粮仓，红军西南方面军陷入惨烈突围战！",
            dateLabel: "1941 年 9 月",
            body: "巴巴罗萨开战三月，德军在南翼发起大规模合围直取基辅，虽然重创红军前线部队，却也耽搁了向莫斯科总攻的黄金秋日。",
            effectSummary: "史实：德军夺取乌克兰粮饷与突击势能，但莫斯科方向获得宝贵喘息筑垒期。",
            illustration: "event_barbarossa_1941",
            actorSpecId: "germany", targetSpecId: "ussr",
            choices: [
                Choice(title: "南下合围基辅夺取乌克兰粮仓（史实）", subtitle: "德军掠获军费并重挫苏军士气，但苏军加紧筑垒莫斯科", isHistorical: true, effectCode: "gold_months:germany:3|morale:ussr:-12|fortify:ussr:6|buff:germany:乌克兰钳形合围:20:6:1.12:0:100"),
                Choice(title: "古德里安力主直扑莫斯科不南转（架空）", subtitle: "德军装甲兵团全力猛攻莫斯科中路", isHistorical: false, effectCode: "buff:germany:直取莫斯科台风:28:-4:1.25:0:110|war_support:ussr:10"),
            ],
            conditions: [
                .atWar("germany", "ussr"),
                .anyOf([
                    .occupiedRatio(attackerSpec: "germany", victimSpec: "ussr", minRatio: 0.08),
                    .armyNearCity(specId: "germany", keywords: ["基辅", "明斯克", "斯摩棱斯克"], maxHops: 2),
                ]),
            ],
            maxYear: 1944
        ),
        EventSpec(
            id: "atlantic_wolfpack_1942",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1942, triggerMonth: 3, minDay: 730,
            title: "大西洋海战 · 邓尼茨狼群破交战",
            headline: "数百艘 U 型潜艇游弋北大西洋绞杀盟军护航船队，伦敦海上补给线岌岌可危！",
            dateLabel: "1942 年 3 月",
            body: "德国潜艇部队在大西洋展开凶猛的狼群战术，而英国依靠破译恩尼格玛密码、声纳与护航航母展开生死反潜保卫战。",
            effectSummary: "史实：狼群重创英国海上贸易与战争支持度；英军突破反潜科技扭转海权。",
            illustration: "scroll_jutland_1916",
            actorSpecId: "germany", targetSpecId: "uk",
            choices: [
                Choice(title: "全面升级 U 艇狼群封锁大西洋航道（史实）", subtitle: "德军海战破交 +28%，削减英国军费与战争支持度", isHistorical: true, effectCode: "buff:germany:大西洋狼群破交:4:0:1.0:28:180|gold_months:uk:-2.5|war_support:uk:-8|tech:uk:naval:55"),
                Choice(title: "皇家海军破译恩尼格玛全面反潜清剿（架空）", subtitle: "盟军牢牢掌控大西洋补给命脉", isHistorical: false, effectCode: "buff:uk:大西洋反潜护航:6:8:1.0:30:180|ic:uk:14|war_support:uk:10"),
            ],
            conditions: [.atWar("germany", "uk")],
            maxYear: 1945
        ),
        EventSpec(
            id: "rzhev_meatgrinder_1942",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1942, triggerMonth: 8, minDay: 815,
            title: "勒热夫突出部血战 · 中央集团军绞肉机",
            headline: "莫斯科以西百里拉锯整整十四个月，牵制德军精锐无法南援伏尔加河！",
            dateLabel: "1942 年 8 月",
            body: "勒热夫—维亚济马突出部成为东线最残酷的消耗战战场，苏军顽强牵制德国中央集团军群，为南线斯大林格勒大反攻创造了战略条件。",
            effectSummary: "史实：双方在中路激烈消耗，苏军后备产能持续反超。",
            illustration: "scroll_stalingrad_1942",
            actorSpecId: "ussr", targetSpecId: "germany",
            choices: [
                Choice(title: "持续牵制德军中央集团军群主力（史实）", subtitle: "苏军工业增产 +16、消耗德军国库与兵源", isHistorical: true, effectCode: "ic:ussr:16|gold_months:germany:-2|buff:ussr:中路铁血牵制:14:22:1.0:0:150"),
                Choice(title: "集中预备坦克军直捣斯摩棱斯克（架空）", subtitle: "冒险发动中路大反击争夺战略主动权", isHistorical: false, effectCode: "deploy_army:ussr:莫斯科/斯摩棱斯克:28000:Tank:红军西部反攻坦克军|buff:ussr:中路装甲突击:26:10:1.18:0:130"),
            ],
            conditions: [.atWar("germany", "ussr")],
            maxYear: 1945
        ),
        EventSpec(
            id: "operation_torch_1942",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1942, triggerMonth: 11, minDay: 870,
            title: "火炬行动 · 盟军两栖登陆北非",
            headline: "英美联军跨洋登陆卡萨布兰卡与阿尔及尔，从西侧合围地中海轴心军团！",
            dateLabel: "1942 年 11 月 8 日",
            body: "盟军首次大规模联合两栖登陆大获全胜，彻底打开地中海南岸通道，轴心国在非洲的补给线瞬间濒临崩溃。",
            effectSummary: "史实：英国获跨洋军援与两栖作战加成，意大利战意受挫。",
            illustration: "scroll_el_alamein_1942",
            actorSpecId: "uk", targetSpecId: "italy",
            choices: [
                Choice(title: "实施火炬两栖登陆 · 两面夹击北非（史实）", subtitle: "英军海陆两栖突击暴涨、意军士气重挫", isHistorical: true, effectCode: "buff:uk:火炬两栖行动:20:14:1.15:24:160|ic:uk:14|morale:italy:-16|war_support:italy:-14"),
                Choice(title: "直接加强本土大西洋舰队准备反攻欧陆（架空）", subtitle: "提前积蓄跨海反攻力量", isHistorical: false, effectCode: "ic:uk:20|tech:uk:naval:60|gold_months:uk:2.5"),
            ],
            conditions: [.anyOf([.atWar("uk", "italy"), .atWar("uk", "germany")])],
            maxYear: 1945
        ),
        EventSpec(
            id: "ruhr_strategic_bombing_1943",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1943, triggerMonth: 5, minDay: 960,
            title: "盟军昼夜战略轰炸 · 鲁尔工业区火海",
            headline: "千架重型轰炸机昼夜突袭鲁尔兵工厂与水坝，德军军工产能面临严峻考验！",
            dateLabel: "1943 年 5 月",
            body: "盟军夺取西欧制空权后对德国本土工业枢纽发起持续战略轰炸，迫使德军将大批高射炮与战斗机撤回本土防空。",
            effectSummary: "史实：削减德国工业产能 −18 与柏林/鲁尔补给，提升盟军火力优势。",
            illustration: "scroll_britain_1940",
            actorSpecId: "uk", targetSpecId: "germany",
            choices: [
                Choice(title: "昼夜轮番战略轰炸鲁尔军工与铁路（史实）", subtitle: "削弱德国 IC −18 并摧毁西线补给", isHistorical: true, effectCode: "ic:germany:-18|scorch_province:科隆/柏林:35|war_support:germany:-10|buff:uk:制空战略轰炸:20:10:1.05:14:180"),
                Choice(title: "专注护航援助苏联与准备西线登陆（架空）", subtitle: "向苏联输送重型军援提升东线产能", isHistorical: false, effectCode: "lend_lease:uk:ussr:18:2.5|war_support:ussr:12"),
            ],
            conditions: [.atWar("uk", "germany")],
            maxYear: 1946
        ),
        EventSpec(
            id: "sicily_husky_1943",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1943, triggerMonth: 7, minDay: 1000,
            title: "哈士奇行动 · 盟军登陆西西里直逼罗马",
            headline: "盟军大军踏上意大利本土，罗马法西斯大委员会酝酿倒戈巨变！",
            dateLabel: "1943 年 7 月 10 日",
            body: "西西里岛沦陷彻底震撼了亚平宁半岛，意大利国内反战浪潮汹涌，轴心国软肋全面洞开。",
            effectSummary: "史实：英国跨海直取南欧，意大利战争支持度剧跌。",
            illustration: "scroll_normandy_1944",
            actorSpecId: "uk", targetSpecId: "italy",
            choices: [
                Choice(title: "强登西西里岛 · 叩击轴心国软肋（史实）", subtitle: "英军部署地中海远征军，重创意大利战意", isHistorical: true, effectCode: "deploy_army:uk:伦敦/直布罗陀/马耳他:24000:Infantry:英军第八集团军|buff:uk:西西里两栖突破:22:14:1.15:20:150|war_support:italy:-22|morale:italy:-18"),
                Choice(title: "转攻巴尔干爱琴海切断轴心石油线（架空）", subtitle: "声援希腊与巴尔干游击队", isHistorical: false, effectCode: "buff:uk:巴尔干侧翼登陆:18:16:1.12:18:160|morale:greece:22"),
            ],
            conditions: [.atWar("uk", "italy")],
            maxYear: 1946
        ),
        EventSpec(
            id: "dnieper_crossing_1943",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1943, triggerMonth: 10, minDay: 1055,
            title: "强渡第聂伯河 · 解放基辅",
            headline: "红军百万大军踏波强渡天险第聂伯河，德国「东方壁垒」轰然崩塌！",
            dateLabel: "1943 年 10 月",
            body: "库尔斯克大捷后，红军乘胜追击强渡第聂伯河并光复基辅，乌克兰大平原重回苏军掌控，德军彻底丧失在东线稳住战线的可能。",
            effectSummary: "史实：苏军工业与兵源全面恢复、获 180 日大纵深追击加成。",
            illustration: "scroll_kursk_1943",
            actorSpecId: "ussr", targetSpecId: "germany",
            choices: [
                Choice(title: "全线强渡第聂伯河 · 光复基辅（史实）", subtitle: "苏军获强渡突击与乌克兰产能恢复", isHistorical: true, effectCode: "buff:ussr:强渡第聂伯河:28:18:1.22:0:180|ic:ussr:22|manpower:ussr:10|morale:germany:-14"),
                Choice(title: "稳步整补重型坦克集团军准备春季总攻（架空）", subtitle: "蓄势重装集群，降低前线损耗", isHistorical: false, effectCode: "deploy_army:ussr:莫斯科/基辅:32000:Tank:红军近卫坦克集团军|gold_months:ussr:2"),
            ],
            conditions: [.atWar("germany", "ussr")],
            maxYear: 1946
        ),
        EventSpec(
            id: "valkyrie_plot_1944",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1944, triggerMonth: 7, minDay: 1210,
            title: "7·20 瓦尔基里密谋 · 狼穴惊雷",
            headline: "东普鲁士狼穴大本营响起爆炸声！国防军密谋派企图接管柏林谋求体面停战",
            dateLabel: "1944 年 7 月 20 日",
            body: "随着东西两线全面告急，施陶芬贝格等国防军军官发动「瓦尔基里行动」，企图推翻狂热高层并与西方盟国议和。",
            effectSummary: "史实：密谋失败引发大清洗、德军高阶将领动摇；架空：政变成功解除西线锁战并谋求议和！",
            illustration: "scroll_berlin_1945",
            actorSpecId: "germany", targetSpecId: "uk",
            choices: [
                Choice(title: "密谋挫败 · 全面整肃死战到底（史实）", subtitle: "战争支持度震荡但实施最后总动员", isHistorical: true, effectCode: "stability:germany:-16|morale:germany:-12|law:germany:econ_total|spawn_army:germany:20000:柏林国民掷弹兵军"),
                Choice(title: "瓦尔基里成功 · 解锁西线停战与英美议和（架空）", subtitle: "柏林新政府解除西线停战锁并向英国抛出和约", isHistorical: false, effectCode: "unlock_war:germany:uk|unlock_war:germany:france|peace:germany:uk|stability:germany:-10|war_support:germany:-15"),
            ],
            conditions: [
                .anyOf([.atWar("germany", "ussr"), .atWar("germany", "uk")]),
                .anyOf([
                    .occupiedRatio(attackerSpec: "ussr", victimSpec: "germany", minRatio: 0.08),
                    .occupiedRatio(attackerSpec: "uk", victimSpec: "germany", minRatio: 0.08),
                    .minWarExhaustion(specId: "germany", threshold: 35),
                ]),
            ],
            maxYear: 1947
        ),
        EventSpec(
            id: "vistula_oder_1945",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1945, triggerMonth: 1, minDay: 1320,
            title: "维斯瓦—奥得河雷霆攻势",
            headline: "朱可夫与科涅夫两百万大军二十天狂飙五百公里，铁流直抵柏林城下！",
            dateLabel: "1945 年 1 月 12 日",
            body: "白俄罗斯第一方面军与乌克兰第一方面军从维斯瓦河桥头堡雷霆出击，横扫波兰平原直逼奥得河畔，距离柏林仅剩六十公里。",
            effectSummary: "史实：苏军获终局突击加成并增编近卫坦克集群，德军士气剧跌。",
            illustration: "scroll_bagration_1944",
            actorSpecId: "ussr", targetSpecId: "germany",
            choices: [
                Choice(title: "百万铁流横扫波兰直扑柏林（史实）", subtitle: "苏军攻势 +34%、行军 ×1.28，德军士气重挫", isHistorical: true, effectCode: "deploy_army:ussr:华沙/明斯克/莫斯科:36000:Tank:白俄罗斯第一方面军近卫军|buff:ussr:维斯瓦奥得河雷霆:34:16:1.28:0:180|morale:germany:-22"),
                Choice(title: "先清剿东普鲁士与波美拉尼亚翼侧（架空）", subtitle: "稳扎稳打确保后勤补给线绝对安全", isHistorical: false, effectCode: "buff:ussr:翼侧稳步清剿:22:26:1.12:0:180|gold_months:ussr:2"),
            ],
            conditions: [.atWar("germany", "ussr")],
            maxYear: 1948
        ),
        EventSpec(
            id: "yalta_conference_1945",
            scenarioIds: ["ww2_eve_1936", "ww2_europe_1939"],
            triggerYear: 1945, triggerMonth: 2, minDay: 1350,
            title: "雅尔塔会议 · 战后欧洲新秩序划界",
            headline: "克里米亚三巨头擘画战后世界蓝图，德国分区与联合国框架正式奠基！",
            dateLabel: "1945 年 2 月",
            body: "胜利曙光已现，同盟国三巨头齐聚雅尔塔，敲定彻底打垮轴心国、重绘中东欧版图与创立联合国的历史方案。",
            effectSummary: "史实：苏英双方同盟协同强化、战争支持度大涨，迈向战后格局。",
            illustration: "scroll_berlin_1945",
            actorSpecId: "ussr", targetSpecId: "uk",
            choices: [
                Choice(title: "签署《雅尔塔协定》 · 协同收官欧战（史实）", subtitle: "苏英同盟巩固、工业与战争意志全面提振", isHistorical: true, effectCode: "ally:ussr:uk|war_support:ussr:15|war_support:uk:15|ic:ussr:14|ic:uk:14"),
                Choice(title: "丘吉尔秘密酝酿「不可思议行动」警觉东欧（架空）", subtitle: "东西方裂痕提前浮现，紧张度飙升", isHistorical: false, effectCode: "fortify:uk:6|tech:uk:military:55|tension:18"),
            ],
            conditions: [.anyOf([.atWar("ussr", "germany"), .atWar("uk", "germany")])],
            maxYear: 1949
        ),
    ]

    // MARK: - 4. 二战亚太 1941 太平洋跳岛与架空大线增量（+12 条）

    private static let v175Ww2Asia1941Events: [EventSpec] = [
        EventSpec(
            id: "malaya_force_z_1941",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1941, triggerMonth: 12, minDay: 18,
            title: "马来海战 · 威尔士亲王号折戟南海",
            headline: "岸基鱼雷机击沉英国远东主力战列舰，大舰巨炮时代宣告终结！",
            dateLabel: "1941 年 12 月 10 日",
            body: "英国 Z 舰队在缺乏空中掩护下强行出击拦截日军登陆船队，遭日军陆攻机群饱和雷击沉没，东南亚海权瞬间易手。",
            effectSummary: "史实：日军制海与南下登陆势能大涨，英属马来士气受挫。",
            illustration: "scroll_singapore_1942",
            actorSpecId: "japan", targetSpecId: "uk_malaya",
            choices: [
                Choice(title: "岸基航空兵奇袭歼灭 Z 舰队（史实）", subtitle: "日军海战 +26%、推进新加坡防线", isHistorical: true, effectCode: "buff:japan:马来制海制空:16:0:1.12:26:120|morale:uk_malaya:-18|war_support:uk_malaya:-12"),
                Choice(title: "英军及时派出岸基战机护航保住战列舰（架空）", subtitle: "英属马来稳住海面防线、挫败首轮登陆", isHistorical: false, effectCode: "buff:uk_malaya:远东舰队存续:12:22:1.05:24:150|morale:uk_malaya:14"),
            ],
            conditions: [.atWar("japan", "uk_malaya")],
            maxYear: 1944
        ),
        EventSpec(
            id: "dutch_ei_oil_1942",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1942, triggerMonth: 3, minDay: 88,
            title: "爪哇海战役与南洋石油命脉",
            headline: "日军突袭巨港与巴厘巴板油田，企图以南洋石油维系漫长太平洋战争！",
            dateLabel: "1942 年 3 月",
            body: "荷属东印度拥有亚洲最丰富的石油资源。荷军在撤退前炸毁部分炼油设备，但日军依然全力抢修以支撑联合舰队燃油消耗。",
            effectSummary: "史实：日军获石油工业产能 +22、荷属东印度进入焦土抵抗。",
            illustration: "scroll_singapore_1942",
            actorSpecId: "japan", targetSpecId: "dutch_ei",
            choices: [
                Choice(title: "伞兵急袭抢占巨港炼油厂（史实）", subtitle: "日军工业产能 +22、军费 +2 月岁入", isHistorical: true, effectCode: "ic:japan:22|gold_months:japan:2|buff:japan:南洋油田补给:14:8:1.10:16:150"),
                Choice(title: "荷澳联军彻底焦土炸毁油井与港口（架空）", subtitle: "日军未能获取预期产能，后勤告急", isHistorical: false, effectCode: "scorch_province:雅加达/泗水:55|gold_months:japan:-2|morale:dutch_ei:16"),
            ],
            conditions: [.atWar("japan", "dutch_ei")],
            maxYear: 1945
        ),
        EventSpec(
            id: "hump_airlift_1942",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1942, triggerMonth: 5, minDay: 145,
            title: "驼峰航线 · 飞越喜马拉雅死亡之谷",
            headline: "滇缅公路中断后，中美运输机群冒狂风雷暴跨越五千米雪峰架起空中生命线！",
            dateLabel: "1942 年 5 月",
            body: "在东南亚海陆交通被全面封锁的至暗时刻，数百架运输机在喜马拉雅山脊开辟出人类航空史上最惨烈的战略空运走廊，源源不断为重庆输送汽油与弹药。",
            effectSummary: "史实：美国向重庆输送驼峰军援工业 +16、提升中国持久抗战韧性。",
            illustration: "scroll_changsha_1939",
            actorSpecId: "usa_pacific", targetSpecId: "roc",
            choices: [
                Choice(title: "全力开辟驼峰战略空运走廊（史实）", subtitle: "美军跨山军援重庆（IC +16、军费 +2.5 月）", isHistorical: true, effectCode: "lend_lease:usa_pacific:roc:16:2.5|morale:roc:16|war_support:roc:12"),
                Choice(title: "将空运运力优先投入澳新南太平洋岛链（架空）", subtitle: "美军南太平洋跳岛攻势提前提速", isHistorical: false, effectCode: "ic:usa_pacific:16|buff:usa_pacific:南太平洋补给充盈:18:10:1.14:18:150"),
            ],
            conditions: [.atWar("japan", "roc"), .nationAlive("usa_pacific")],
            maxYear: 1946
        ),
        EventSpec(
            id: "midway_japan_alt_1942",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1942, triggerMonth: 7, minDay: 185,
            title: "联合舰队制霸中太平洋？（架空转折）",
            headline: "若日军在中途岛避开伏击并稳守太平洋岛链，夏威夷与澳洲航线将面临空前危机！",
            dateLabel: "1942 年 7 月",
            body: "若南云机动部队果断规避换弹延误并保住主力航母，太平洋战争将拖入更加漫长惨烈的舰队决战。",
            effectSummary: "史实：美军以雄厚工业船厂优势迅速反超；架空：联合舰队维持半年海空压制。",
            illustration: "event_midway_1942",
            actorSpecId: "japan", targetSpecId: "usa_pacific",
            choices: [
                Choice(title: "美军埃塞克斯级航母下水迅速反超（史实）", subtitle: "美国工业产能暴涨 +26、扭转海权天平", isHistorical: true, effectCode: "ic:usa_pacific:26|tech:usa_pacific:naval:60|buff:usa_pacific:工业海权反超:16:12:1.10:28:180"),
                Choice(title: "联合舰队乘势南断澳美生命线（架空）", subtitle: "日军海战与登陆加成激增，美军陷入苦战", isHistorical: false, effectCode: "buff:japan:机动舰队霸权:20:8:1.16:32:180|gold_months:usa_pacific:-2"),
            ],
            conditions: [.atWar("japan", "usa_pacific"), .eventFired("midway_1942")],
            maxYear: 1945
        ),
        EventSpec(
            id: "kantokuen_north_alt_1942",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1942, triggerMonth: 8, minDay: 215,
            title: "关东军特演 · 北进西伯利亚抉择",
            headline: "苏德东线胶着之际，东京参谋本部激辩是否发动「关特演」北袭远东！",
            dateLabel: "1942 年 8 月",
            body: "关东军在东北边境囤积重兵。若遵守《苏日中立条约》可稳住北翼；若贸然北进海参崴，则将引爆远东全面陆战！",
            effectSummary: "史实：严守北翼中立专注太平洋；架空：日军与伪满北伐苏联远东，引爆双线大战！",
            illustration: "event_august_storm_1945",
            actorSpecId: "japan", targetSpecId: "ussr_fe",
            choices: [
                Choice(title: "严守《苏日中立条约》 · 抽调关东军南援太平洋（史实）", subtitle: "维持北翼和平并获得兵源与军费整补", isHistorical: true, effectCode: "pact:japan:ussr_fe:3|gold_months:japan:1.5|fortify:manchukuo:4"),
                Choice(title: "发动「关特演」北伐西伯利亚！（架空）", subtitle: "日本与伪满突袭苏联远东，苏军远东铁流迎战", isHistorical: false, effectCode: "war:japan:ussr_fe:1|lock_war:japan:ussr_fe:1946|deploy_army:japan:哈尔滨/长春/沈阳:24000:Infantry:关东军北进方面军|tension:20"),
            ],
            conditions: [.nationAlive("japan"), .nationAlive("ussr_fe"), .atPeace("japan", "ussr_fe")],
            maxYear: 1945
        ),
        EventSpec(
            id: "ironbottom_sound_1942",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1942, triggerMonth: 11, minDay: 280,
            title: "所罗门铁底湾夜战 · 瓜岛生死消耗",
            headline: "数十艘战舰沉睡海峡海底，美日围绕亨德森机场展开半年血腥拉锯！",
            dateLabel: "1942 年 11 月",
            body: "日军「东京快车」夜航补给屡遭美军雷达舰队截杀，日军精锐飞行员与驱逐舰群在所罗门群岛消耗殆尽。",
            effectSummary: "史实：美军赢得制海消耗战、日军补给与海军损耗剧增。",
            illustration: "event_midway_1942",
            actorSpecId: "usa_pacific", targetSpecId: "japan",
            choices: [
                Choice(title: "凭借雷达与工业优势打赢铁底湾消耗战（史实）", subtitle: "美军海战与登陆加成上升，日军补给承压", isHistorical: true, effectCode: "buff:usa_pacific:铁底湾雷达海战:18:16:1.10:26:160|gold_months:japan:-2|morale:japan:-12"),
                Choice(title: "美军改以潜艇封锁线绞杀日军运输船队（架空）", subtitle: "大幅削减日本战时产能 −14", isHistorical: false, effectCode: "ic:japan:-14|buff:usa_pacific:太平洋破交潜艇:10:8:1.05:24:180"),
            ],
            conditions: [.atWar("japan", "usa_pacific")],
            maxYear: 1945
        ),
        EventSpec(
            id: "seasia_resistance_1943",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1943, triggerMonth: 6, minDay: 420,
            title: "东南亚抗日游击烽火 · 菲律宾与印支敌后",
            headline: "从吕宋丛林到马来半岛，各地抗日游击队遍地开花牵制日军占领军！",
            dateLabel: "1943 年 6 月",
            body: "日军残酷统治激起东南亚各族猛烈反抗，菲律宾游击队、马来抗日军与越盟部队在密林中频频伏击日军后勤车队。",
            effectSummary: "史实：消耗日军东南亚补给与战意，支持菲印支敌后反攻。",
            illustration: "scroll_singapore_1942",
            actorSpecId: "usa_pacific", targetSpecId: "japan",
            choices: [
                Choice(title: "空投武器支援东南亚各地抗日游击队（史实）", subtitle: "破袭马尼拉/西贡日军补给、削弱日军支持度", isHistorical: true, effectCode: "scorch_province:马尼拉/西贡:32|war_support:japan:-10|morale:philippines:20|morale:indochina:18"),
                Choice(title: "集中资源武装中国驻印军反攻缅北（架空）", subtitle: "中印缅战区全面提速", isHistorical: false, effectCode: "lend_lease:usa_pacific:roc:14:2|buff:roc:缅北反攻精锐:22:18:1.16:0:180"),
            ],
            conditions: [.atWar("japan", "usa_pacific")],
            maxYear: 1946
        ),
        EventSpec(
            id: "tarawa_leapfrog_1943",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1943, triggerMonth: 11, minDay: 520,
            title: "蛙跳战略 · 塔拉瓦环礁强行登陆",
            headline: "绕过重兵孤岛、直取核心机场！美军两栖陆战队打通中太平洋通道",
            dateLabel: "1943 年 11 月 20 日",
            body: "尼米兹与麦克阿瑟全面推行「跳岛战术」，以压倒性航母舰队切断日军孤岛补给，直插马绍尔与马里亚纳群岛。",
            effectSummary: "史实：美军两栖登陆与补给半径大增，加速逼近日本本土防圈。",
            illustration: "scroll_leyte_1944",
            actorSpecId: "usa_pacific", targetSpecId: "japan",
            choices: [
                Choice(title: "推行蛙跳战术 · 绕强打弱直插绝对国防圈（史实）", subtitle: "美军海陆突击 +24%、行军 ×1.20", isHistorical: true, effectCode: "buff:usa_pacific:太平洋蛙跳战略:24:14:1.20:28:180|tech:usa_pacific:naval:55"),
                Choice(title: "稳步逐岛清剿肃清全部日军孤岛基地（架空）", subtitle: "伤亡更低但推进节奏放缓", isHistorical: false, effectCode: "buff:usa_pacific:稳健逐岛清剿:14:24:1.04:20:200|war_support:usa_pacific:10"),
            ],
            conditions: [.atWar("japan", "usa_pacific")],
            maxYear: 1946
        ),
        EventSpec(
            id: "marianas_turkey_shoot_1944",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1944, triggerMonth: 6, minDay: 670,
            title: "菲律宾海大海战 · 马里亚纳射火鸡",
            headline: "日本舰载航空兵主力一役全军覆没！B-29 超级堡垒进驻塞班岛直指东京",
            dateLabel: "1944 年 6 月 19 日",
            body: "日军企图以舰队决战挽回颓势，却在美军雷达与地狱猫战机拦截下惨遭一边倒屠杀。塞班岛易手后，日本本土彻底暴露在战略轰炸机航程内。",
            effectSummary: "史实：日本海军战力与产能遭重创，美军获制空轰炸优势。",
            illustration: "scroll_leyte_1944",
            actorSpecId: "usa_pacific", targetSpecId: "japan",
            choices: [
                Choice(title: "决战菲律宾海 · 夺取塞班 B-29 机场（史实）", subtitle: "美军海空霸权确立、重创日本工业 −16 与士气", isHistorical: true, effectCode: "buff:usa_pacific:马里亚纳制空霸权:24:14:1.15:32:180|ic:japan:-16|morale:japan:-18|war_support:japan:-14"),
                Choice(title: "直接绕过马里亚纳奔袭台湾海峡（架空）", subtitle: "打通华南沿海与重庆直接海空联系", isHistorical: false, effectCode: "lend_lease:usa_pacific:roc:20:3|buff:usa_pacific:台湾海峡奇袭:22:10:1.20:24:160"),
            ],
            conditions: [.atWar("japan", "usa_pacific")],
            maxYear: 1947
        ),
        EventSpec(
            id: "kamikaze_leyte_1944",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1944, triggerMonth: 10, minDay: 760,
            title: "莱特湾神风特攻 · 帝国海军绝唱",
            headline: "联合舰队倾巢出动在莱特湾背水一战，绝望之下祭出神风特攻队！",
            dateLabel: "1944 年 10 月",
            body: "美军重返菲律宾切断日本与南洋的最后海上动脉，日军在绝望中投入特攻战术，却无法阻挡钢铁洪流滚滚西进。",
            effectSummary: "史实：日军拼死抵抗但海军彻底丧失远洋作战能力；美军解放菲律宾。",
            illustration: "scroll_leyte_1944",
            actorSpecId: "japan", targetSpecId: "usa_pacific",
            choices: [
                Choice(title: "联合舰队背水决战莱特湾（史实）", subtitle: "短期防卫惨烈但日本战意与产能深陷绝境", isHistorical: true, effectCode: "buff:japan:莱特湾背水阻击:14:24:1.0:12:120|war_support:japan:-16|morale:usa_pacific:12"),
                Choice(title: "保存残余舰队退守本土九州海防（架空）", subtitle: "构筑本土防线延缓终局", isHistorical: false, effectCode: "fortify:japan:7|buff:japan:本土决战预备:8:28:0.95:0:160"),
            ],
            conditions: [.atWar("japan", "usa_pacific")],
            maxYear: 1947
        ),
        EventSpec(
            id: "okinawa_kikusui_1945",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1945, triggerMonth: 4, minDay: 890,
            title: "冲绳菊水特攻 · 大和号沉没东海",
            headline: "世界最大战列舰孤身出海遭三百舰载机击沉，日本本土门户彻底洞开！",
            dateLabel: "1945 年 4 月 7 日",
            body: "冲绳岛爆发太平洋战争最惨烈的登陆血战，巨舰大和号单程出海玉碎，标志着日本最后的海空屏障土崩瓦解。",
            effectSummary: "史实：美军逼近日本本土、日军战争支持度骤降 −22。",
            illustration: "scroll_leyte_1944",
            actorSpecId: "usa_pacific", targetSpecId: "japan",
            choices: [
                Choice(title: "舰载机群击沉大和号 · 攻克冲绳门户（史实）", subtitle: "美军终局海空压制、日本战争支持度 −22", isHistorical: true, effectCode: "buff:usa_pacific:冲绳铁雨攻势:28:18:1.18:30:180|war_support:japan:-22|morale:japan:-20"),
                Choice(title: "严密封锁日本列岛海岸逼降（架空）", subtitle: "以全面饥荒封锁取代强攻本土", isHistorical: false, effectCode: "ic:japan:-22|scorch_province:东京/大阪:40|war_support:japan:-20"),
            ],
            conditions: [.atWar("japan", "usa_pacific")],
            maxYear: 1948
        ),
        EventSpec(
            id: "borneo_oboe_1945",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1945, triggerMonth: 5, minDay: 915,
            title: "双簧管行动 · 盟军光复婆罗洲油田",
            headline: "澳美联合两栖部队横扫加里曼丹，彻底拔除日军南洋最后能源据点！",
            dateLabel: "1945 年 5 月",
            body: "在太平洋大反攻尾声，盟军多路登陆婆罗洲与马来半岛，彻底光复东南亚并恢复战区经济命脉。",
            effectSummary: "史实：盟军东南亚收官推进，荷属东印度与英属马来光复提速。",
            illustration: "scroll_singapore_1942",
            actorSpecId: "usa_pacific", targetSpecId: "japan",
            choices: [
                Choice(title: "两栖光复婆罗洲与南洋港口（史实）", subtitle: "美英荷联军协同总攻，切断日军南洋残部", isHistorical: true, effectCode: "buff:usa_pacific:南洋收官大捷:20:14:1.16:20:150|morale:uk_malaya:20|morale:dutch_ei:20|ic:japan:-10"),
                Choice(title: "全军直扑朝鲜海峡与日本九州（架空）", subtitle: "集中全部两栖力量直指东京核心", isHistorical: false, effectCode: "buff:usa_pacific:直捣本土奇兵:28:10:1.22:22:150"),
            ],
            conditions: [.atWar("japan", "usa_pacific")],
            maxYear: 1948
        ),
    ]

    // MARK: - 5. 第一次世界大战 1914 堑壕/封锁/革命与双终局增量（+12 条）

    private static let v175Ww1Events: [EventSpec] = [
        EventSpec(
            id: "galicia_1914",
            scenarioIds: ["ww1_1914"],
            triggerYear: 1914, triggerMonth: 9, minDay: 38,
            title: "加利西亚大会战 · 俄军压垮奥匈东线",
            headline: "俄军西南方面军在伦贝格重创奥匈主力，柏林被迫急调西线援军东救盟友！",
            dateLabel: "1914 年 9 月",
            body: "尽管俄军在坦能堡失利，但在南翼加利西亚却对奥匈帝国取得压倒性胜利，彻底打乱了同盟国先西后东的速胜如意算盘。",
            effectSummary: "史实：俄军东线南翼攻势大涨、奥匈士气重挫。",
            illustration: "scroll_tannenberg_1914",
            actorSpecId: "russia", targetSpecId: "austria_hungary",
            choices: [
                Choice(title: "西南方面军乘胜席卷加利西亚（史实）", subtitle: "俄军攻势 +22%，奥匈士气 −18", isHistorical: true, effectCode: "buff:russia:加利西亚大捷:22:10:1.12:0:140|morale:austria_hungary:-18|war_support:russia:10"),
                Choice(title: "收缩战线全力援助北翼防范德军（架空）", subtitle: "俄军巩固华沙与波兰中部防线", isHistorical: false, effectCode: "fortify:russia:5|buff:russia:维斯瓦防线稳固:10:24:1.0:0:160"),
            ],
            conditions: [.atWar("russia", "austria_hungary")],
            maxYear: 1917
        ),
        EventSpec(
            id: "masurian_lakes_1914",
            scenarioIds: ["ww1_1914"],
            triggerYear: 1914, triggerMonth: 9, minDay: 52,
            title: "马祖里湖战役 · 兴登堡稳固东普鲁士",
            headline: "德军第八集团军乘坦能堡余威横扫马祖里湖，彻底肃清东普鲁士俄军！",
            dateLabel: "1914 年 9 月",
            body: "兴登堡与鲁登道夫凭铁路内线机动连克俄军两支集团军，东线战场从此转入德军主导节奏。",
            effectSummary: "史实：德军东线防御与机动显著增强，士气大振。",
            illustration: "scroll_tannenberg_1914",
            actorSpecId: "germany", targetSpecId: "russia",
            choices: [
                Choice(title: "依托铁路内线横扫东普鲁士（史实）", subtitle: "德军士气 +16、东线反击加成", isHistorical: true, effectCode: "buff:germany:东普鲁士铁血防卫:20:20:1.14:0:140|morale:germany:16|fortify:germany:5"),
                Choice(title: "挥师南下解救奥匈喀尔巴阡防线（架空）", subtitle: "稳住奥匈军心，联合作战", isHistorical: false, effectCode: "morale:austria_hungary:18|buff:austria_hungary:德奥联军协防:16:18:1.06:0:150"),
            ],
            conditions: [.atWar("germany", "russia")],
            maxYear: 1917
        ),
        EventSpec(
            id: "north_sea_blockade_1915",
            scenarioIds: ["ww1_1914"],
            triggerYear: 1915, triggerMonth: 3, minDay: 185,
            title: "北海远距离海上封锁 · 「萝卜之冬」危机",
            headline: "皇家海军大舰队铁壁封锁北海海峡，同盟国粮食与军工原料日渐枯竭！",
            dateLabel: "1915 年 3 月",
            body: "英国依托斯卡帕湾基地截断通往汉堡与不来梅的一切远洋商船。漫长的海上封锁成为压垮德奥后方民心与战争支持度的无形绞索。",
            effectSummary: "史实：德国与奥匈战争支持度与民粮持续受创，海权封锁生效。",
            illustration: "scroll_jutland_1916",
            actorSpecId: "britain", targetSpecId: "germany",
            choices: [
                Choice(title: "全面封锁北海航道 · 实施战略饥荒绞杀（史实）", subtitle: "削减德奥战争支持度与国库、英军制海增强", isHistorical: true, effectCode: "war_support:germany:-14|war_support:austria_hungary:-14|gold_months:germany:-2|scorch_province:汉堡/柏林:25|buff:britain:北海铁壁封锁:8:12:1.0:24:220"),
                Choice(title: "允许中立国人道商船通行换取国际声望（架空）", subtitle: "外交声誉大增，减少美欧摩擦", isHistorical: false, effectCode: "gold_months:britain:2|war_support:britain:8|tension:-6"),
            ],
            conditions: [.atWar("britain", "germany")],
            maxYear: 1919
        ),
        EventSpec(
            id: "sarikamish_1915",
            scenarioIds: ["ww1_1914"],
            triggerYear: 1915, triggerMonth: 1, minDay: 140,
            title: "高加索萨利卡米什雪战",
            headline: "奥斯曼第三集团军寒冬强翻安纳托利亚雪峰，在冰天雪地中折戟沉沙！",
            dateLabel: "1915 年 1 月",
            body: "恩维尔帕夏不顾隆冬严寒强攻俄属高加索，结果奥斯曼军队在零下二十度暴雪中损失惨重，高加索主动权彻底落入俄军手中。",
            effectSummary: "史实：奥斯曼高加索受挫士气下跌，俄军南翼稳固。",
            illustration: "event_winter_1812",
            actorSpecId: "russia", targetSpecId: "ottoman",
            choices: [
                Choice(title: "借高加索严冬反击重创奥斯曼主力（史实）", subtitle: "俄军山地防守大胜、奥斯曼士气 −18", isHistorical: true, effectCode: "buff:russia:高加索雪山反击:18:24:1.06:0:150|morale:ottoman:-18"),
                Choice(title: "奥斯曼按兵不动待春季补给就绪再战（架空）", subtitle: "保全奥斯曼军团元气并筑牢安纳托利亚防线", isHistorical: false, effectCode: "fortify:ottoman:5|morale:ottoman:12"),
            ],
            conditions: [.atWar("russia", "ottoman")],
            maxYear: 1918
        ),
        EventSpec(
            id: "arab_revolt_1916",
            scenarioIds: ["ww1_1914"],
            triggerYear: 1916, triggerMonth: 6, minDay: 410,
            title: "阿拉伯大起义 · 沙漠劳伦斯炸毁汉志铁路",
            headline: "沙漠骑兵神出鬼没破袭铁路据点，奥斯曼帝国中东后方全面起火！",
            dateLabel: "1916 年 6 月",
            body: "在英国军援与情报军官劳伦斯策应下，阿拉伯部族起兵反抗奥斯曼统治，屡屡炸断汉志铁路，迫使奥斯曼将大量兵力锁死在沙漠补给线上。",
            effectSummary: "史实：破袭奥斯曼补给与稳定度、英军中东攻势大增。",
            illustration: "scroll_verdun_1916",
            actorSpecId: "britain", targetSpecId: "ottoman",
            choices: [
                Choice(title: "资助阿拉伯起义破袭汉志铁路（史实）", subtitle: "奥斯曼稳定度 −16、补给受创，英军进攻提速", isHistorical: true, effectCode: "stability:ottoman:-16|war_support:ottoman:-12|buff:britain:中东沙漠协同:20:10:1.16:0:180|gold_months:britain:-1"),
                Choice(title: "集中英军主力直接增援西线索姆河（架空）", subtitle: "西线英军火力与兵源大幅增强", isHistorical: false, effectCode: "deploy_army:britain:伦敦/巴黎:26000:Infantry:英国远征军西线预备军|morale:britain:14"),
            ],
            conditions: [.atWar("britain", "ottoman")],
            maxYear: 1919
        ),
        EventSpec(
            id: "isonzo_trenches_1916",
            scenarioIds: ["ww1_1914"],
            triggerYear: 1916, triggerMonth: 8, minDay: 445,
            title: "伊松佐河十二次血战 · 阿尔卑斯堑壕绞肉",
            headline: "意奥两军在石灰岩雪峰之间反复拉锯，每一次冲锋都要付出数万条生命！",
            dateLabel: "1916 年 8 月",
            body: "阿尔卑斯南麓的伊松佐河成为一战最冷酷的山地消耗战战场，双方在严酷地形中苦战不休，各自战争支持度剧烈消耗。",
            effectSummary: "史实：意奥双方山地堑壕固守并产生深度厌战。",
            illustration: "scroll_verdun_1916",
            actorSpecId: "italy", targetSpecId: "austria_hungary",
            choices: [
                Choice(title: "持续发动伊松佐河攻坚消耗奥匈主力（史实）", subtitle: "双方筑垒死守、消耗彼此厌战与军费", isHistorical: true, effectCode: "fortify:italy:5|fortify:austria_hungary:5|war_support:italy:-10|war_support:austria_hungary:-12|buff:italy:山地堑壕韧性:10:24:0.95:0:160"),
                Choice(title: "转入战略防御休养生息积蓄重炮力量（架空）", subtitle: "保存意大利兵源并加速军备科技", isHistorical: false, effectCode: "tech:italy:military:55|war_support:italy:8|fortify:italy:6"),
            ],
            conditions: [.atWar("italy", "austria_hungary")],
            maxYear: 1919
        ),
        EventSpec(
            id: "unrestricted_uboat_1917",
            scenarioIds: ["ww1_1914"],
            triggerYear: 1917, triggerMonth: 2, minDay: 560,
            title: "无限制潜艇战 · 大西洋豪赌与协约国军援潮",
            headline: "柏林宣布击沉一切驶向协约国港口的商船，彻底引爆跨大西洋连锁反应！",
            dateLabel: "1917 年 2 月 1 日",
            body: "面临海上封锁绝境，德国海军豪赌无限制潜艇战，虽在短期重创英法海运，却彻底激怒大洋彼岸的新兴工业巨人，令巨量跨洋物资与援兵倾泻至西线！",
            effectSummary: "史实：德军短期破交凶猛，但英法获得巨额跨洋工业军援与新鲜生力军！",
            illustration: "scroll_jutland_1916",
            actorSpecId: "germany", targetSpecId: "britain",
            choices: [
                Choice(title: "孤注一掷重启无限制潜艇战（史实）", subtitle: "德军海战大涨但触发协约国海量跨洋增援", isHistorical: true, effectCode: "buff:germany:无限制潜艇破交:6:0:1.0:28:150|ic:britain:24|ic:france:20|deploy_army:france:巴黎/马赛:28000:Infantry:协约国远征生力军|war_support:britain:16"),
                Choice(title: "恪守海战法避免激怒大西洋中立大国（架空）", subtitle: "防止协约国获得额外生力军，专注东线决胜", isHistorical: false, effectCode: "buff:germany:东线战略专注:18:16:1.08:0:180|tension:-8"),
            ],
            conditions: [.atWar("germany", "britain")],
            maxYear: 1919
        ),
        EventSpec(
            id: "february_revolution_1917",
            scenarioIds: ["ww1_1914"],
            triggerYear: 1917, triggerMonth: 3, minDay: 590,
            title: "彼得格勒二月风暴 · 沙皇帝国倾覆",
            headline: "面包饥荒与东线惨败引爆首都起义，延续三百年的罗曼诺夫王朝轰然倒台！",
            dateLabel: "1917 年 3 月",
            body: "连年大战令俄罗斯经济与交通彻底崩溃，临时政府在动荡中勉力维持战线，东线军心已至崩溃边缘。",
            effectSummary: "史实：俄国稳定度与士气大跌，改号「俄罗斯共和国」；若战线大优则沙皇幸免。",
            illustration: "scroll_tannenberg_1914",
            actorSpecId: "russia", targetSpecId: "germany",
            choices: [
                Choice(title: "罗曼诺夫退位 · 成立临时政府勉力应战（史实）", subtitle: "改号俄罗斯共和国，国内安定与军心剧震", isHistorical: true, effectCode: "rename:russia:俄罗斯共和国|stability:russia:-22|morale:russia:-16|war_support:russia:-18"),
                Choice(title: "颁布土地与议会大赦强行稳住国内局势（架空）", subtitle: "耗费巨额国库平息动乱，重振前线防御", isHistorical: false, effectCode: "gold_months:russia:-4|stability:russia:10|buff:russia:宪政保卫战:12:20:1.0:0:150"),
            ],
            conditions: [
                .atWar("germany", "russia"),
                .anyOf([
                    .occupiedRatio(attackerSpec: "germany", victimSpec: "russia", minRatio: 0.10),
                    .minWarExhaustion(specId: "russia", threshold: 30),
                ]),
            ],
            maxYear: 1920
        ),
        EventSpec(
            id: "october_revolution_ww1_1917",
            scenarioIds: ["ww1_1914"],
            triggerYear: 1917, triggerMonth: 11, minDay: 720,
            title: "阿芙乐尔号炮声 · 十月革命与苏俄诞生",
            headline: "布尔什维克夺取冬宫颁布《和平法令》，东线大战即将画上句号！",
            dateLabel: "1917 年 11 月 7 日",
            body: "饱受战火涂炭的俄罗斯爆发十月革命，苏维埃政权宣布立即寻求东线停火以拯救新生国家。",
            effectSummary: "史实：改号「苏维埃俄国」、解除德俄停战锁并准备停战谈判。",
            illustration: "scroll_tannenberg_1914",
            actorSpecId: "russia", targetSpecId: "germany",
            choices: [
                Choice(title: "建立苏维埃政权 · 颁布《和平法令》（史实）", subtitle: "改号苏维埃俄国并解除东线锁战", isHistorical: true, effectCode: "rename:russia:苏维埃俄国|unlock_war:germany:russia|stability:russia:12|morale:russia:14"),
                Choice(title: "组建红军卫国纵队誓死抗击德军到底（架空）", subtitle: "东线战火续燃，苏俄进入全面革命战争", isHistorical: false, effectCode: "rename:russia:苏维埃俄国|spawn_army:russia:30000:工农红军第一集团军|buff:russia:革命卫国血战:24:22:1.14:0:180"),
            ],
            conditions: [
                .atWar("germany", "russia"),
                .anyOf([
                    .eventFired("february_revolution_1917"),
                    .occupiedRatio(attackerSpec: "germany", victimSpec: "russia", minRatio: 0.14),
                    .minWarExhaustion(specId: "russia", threshold: 38),
                ]),
            ],
            maxYear: 1920
        ),
        EventSpec(
            id: "salonika_breakthrough_1918",
            scenarioIds: ["ww1_1914"],
            triggerYear: 1918, triggerMonth: 9, minDay: 880,
            title: "萨洛尼卡大突破 · 巴尔干战线崩盘",
            headline: "协约国东方军团与塞尔维亚铁军冲破马其顿防线，保加利亚率先崩塌！",
            dateLabel: "1918 年 9 月",
            body: "协约国从希腊萨洛尼卡发起闪电式山地总攻，迅速撕裂保加利亚防线并直逼奥匈南腹，同盟国多米诺骨牌瞬间倒下！",
            effectSummary: "史实：协约国巴尔干全面突破、保加利亚与奥匈战意崩溃。",
            illustration: "scroll_marne_1914",
            actorSpecId: "france", targetSpecId: "bulgaria",
            choices: [
                Choice(title: "协约国联合猛攻瓦尔达尔河谷（史实）", subtitle: "法希塞联军大进、重挫保奥战意", isHistorical: true, effectCode: "buff:france:萨洛尼卡大突破:24:14:1.20:0:140|morale:serbia:24|war_support:bulgaria:-28|war_support:austria_hungary:-18"),
                Choice(title: "优先增援西线法比战场一锤定音（架空）", subtitle: "集中协约全部力量在西线决胜", isHistorical: false, effectCode: "buff:france:西线最后总攻:26:16:1.15:0:150|morale:france:16"),
            ],
            conditions: [.anyOf([.atWar("france", "bulgaria"), .atWar("france", "germany")]), .nationAlive("bulgaria")],
            maxYear: 1921
        ),
        EventSpec(
            id: "versailles_treaty_1919",
            scenarioIds: ["ww1_1914"],
            triggerYear: 1919, triggerMonth: 6, minDay: 960,
            title: "凡尔赛镜厅终局 · 帝国解体与新欧洲",
            headline: "昔日四大帝国分崩离析，协约国在巴黎和会重塑欧陆版图！",
            dateLabel: "1919 年 6 月 28 日",
            body: "当德国与奥匈在漫长消耗战中失血殆尽，协约国在凡尔赛宫签下严苛和约，阿尔萨斯回归、帝国解体，却也在中欧埋下了二十年后风暴的种子。",
            effectSummary: "史实：德法停战划界、德国更名魏玛共和国并赔款，协约国迎来终局胜利。",
            illustration: "scroll_marne_1914",
            actorSpecId: "france", targetSpecId: "germany",
            choices: [
                Choice(title: "签署《凡尔赛和约》 · 收复失地与重额赔款（史实）", subtitle: "德割边境予法并赔款、改号魏玛共和国、解除锁战停火", isHistorical: true, effectCode: "unlock_war:germany:france|unlock_war:germany:britain|cede:germany:france:15|gold:france:800|gold:britain:600|rename:germany:魏玛共和国|peace:france:germany|peace:britain:germany"),
                Choice(title: "推行十四点宽和和约 · 筹建持久欧陆集体安全（架空）", subtitle: "各方体面停火、和平重建欧洲", isHistorical: false, effectCode: "unlock_war:germany:france|unlock_war:germany:britain|peace:france:germany|peace:britain:germany|stability:france:15|stability:germany:15|tension:-25"),
            ],
            conditions: [
                .atWar("germany", "france"),
                .anyOf([
                    .occupiedRatio(attackerSpec: "france", victimSpec: "germany", minRatio: 0.14),
                    .occupiedRatio(attackerSpec: "britain", victimSpec: "germany", minRatio: 0.14),
                    .minWarExhaustion(specId: "germany", threshold: 45),
                ]),
            ],
            maxYear: 1923
        ),
        EventSpec(
            id: "mitteleuropa_victory_1918",
            scenarioIds: ["ww1_1914"],
            triggerYear: 1918, triggerMonth: 6, minDay: 760,
            title: "中欧霸权终局 · 皇帝凯旋巴黎！（架空终局）",
            headline: "施里芬的梦想终成现实！德意志帝国铁骑踏入巴黎确立中欧霸权体系",
            dateLabel: "1918 年夏（架空）",
            body: "若德军攻克巴黎或击垮法国大半疆域，协约国将被迫签署屈辱的法兰克福新约，一个由柏林主导的「中欧关税与军事霸权帝国」将傲立二十世纪！",
            effectSummary: "架空终局：德国获巨额赔款、工业霸权与法兰西附庸格局，欧战以同盟国完胜落幕！",
            illustration: "event_schlieffen_1914",
            actorSpecId: "germany", targetSpecId: "france",
            choices: [
                Choice(title: "缔结中欧霸权体系 · 凯旋欧陆（架空终局）", subtitle: "德国吞并边疆要地、工业 +35 并与法国停战称霸", isHistorical: false, effectCode: "unlock_war:germany:france|cede:france:germany:28|ic:germany:35|gold:germany:1200|peace:germany:france|morale:germany:30"),
                Choice(title: "乘胜跨海压迫英伦彻底终结协约国（架空）", subtitle: "德军全力猛攻大不列颠", isHistorical: false, effectCode: "buff:germany:帝国海陆总决战:28:18:1.18:28:200|ic:germany:20"),
            ],
            conditions: [
                .atWar("germany", "france"),
                .anyOf([
                    .controlsCity(specId: "germany", keywords: ["巴黎", "Paris"], minMatches: 1),
                    .occupiedRatio(attackerSpec: "germany", victimSpec: "france", minRatio: 0.38),
                ]),
            ],
            maxYear: 1923
        ),
    ]

    // MARK: - 6. 冷战 1950 核威慑/太空竞赛/代理人危机增量（+14 条）

    private static let v175ColdWar1950Events: [EventSpec] = [
        EventSpec(
            id: "changjin_lake_1950",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1950, triggerMonth: 11, minDay: 85,
            title: "长津湖严寒决战 · 冰雕连震动世界",
            headline: "零下三十度盖马高原爆发史诗级雪原血战，志愿军奇迹扭转半岛战局！",
            dateLabel: "1950 年 11 月",
            body: "在冰封雪窖的朝鲜北部，装备悬殊的志愿军以钢铁意志穿插分割强敌，将战线一举推回三八线，令世界重新审视东方大国！",
            effectSummary: "史实：中国军威与严寒韧性暴涨，朝鲜战线趋于三八线均势。",
            illustration: "event_korean_war_1950",
            actorSpecId: "prc", targetSpecId: "usa",
            choices: [
                Choice(title: "冰天雪地穿插反击 · 奠定立国之战威名（史实）", subtitle: "中国军团寒冬突击与防御大增、战争支持度 +18", isHistorical: true, effectCode: "buff:prc:冰血长津湖意志:26:30:1.18:0:180|morale:prc:22|war_support:prc:18"),
                Choice(title: "依托鸭绿江与清川江构筑纵深防线（架空）", subtitle: "减少严寒减员、稳步推进国防现代化", isHistorical: false, effectCode: "fortify:prc:6|tech:prc:military:50|morale:prc:14"),
            ],
            conditions: [.nationAlive("prc"), .nationAlive("usa")],
            maxYear: 1955
        ),
        EventSpec(
            id: "nato_west_germany_1955",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1955, triggerMonth: 5, minDay: 420,
            title: "西德重整军备入约 · 欧洲铁幕彻底成型",
            headline: "北约接纳联邦德国重建联邦国防军，中欧莱茵河畔重兵云集！",
            dateLabel: "1955 年 5 月",
            body: "西欧联邦国防军重建并与北约一体化布防，随即触发东方阵营组建华沙条约组织，冷战欧洲进入长达四十年的钢铁对峙。",
            effectSummary: "史实：西欧工业与军力跃升、美欧锁盟稳固。",
            illustration: "scroll_nato_warsaw_1955",
            actorSpecId: "west_europe", targetSpecId: "warsaw_east",
            choices: [
                Choice(title: "西欧重整军备融入北约防务体系（史实）", subtitle: "西欧工业 +20、筑垒中欧防线并增编装甲师", isHistorical: true, effectCode: "ic:west_europe:20|fortify:west_europe:6|deploy_army:west_europe:柏林/波恩/法兰克福:24000:Tank:北约中欧装甲集团军|ally:usa:west_europe|tension:10"),
                Choice(title: "试探「斯大林照会」促成德国武装中立统一（架空）", subtitle: "中欧紧张度剧降，欧洲迎来缓和窗口", isHistorical: false, effectCode: "pact:west_europe:warsaw_east:5|ic:west_europe:14|tension:-16"),
            ],
            conditions: [.nationAlive("west_europe"), .nationAlive("warsaw_east")],
            maxYear: 1962
        ),
        EventSpec(
            id: "suez_escalation_1956",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1956, triggerMonth: 11, minDay: 520,
            title: "苏伊士危机余波 · 旧日英法霸权谢幕",
            headline: "美苏罕见联手施压叫停苏伊士军事行动，世界正式步入两极格局！",
            dateLabel: "1956 年 11 月",
            body: "在核威胁与金融施压双重夹击下，英法被迫从运河区撤军，全球地缘主导权彻底交棒美苏两大超级大国。",
            effectSummary: "史实：美苏声望与中东影响力攀升，不结盟与中东力量崛起。",
            illustration: "scroll_berlin_airlift_1948",
            actorSpecId: "yugo_mideast", targetSpecId: "uk",
            choices: [
                Choice(title: "运河国有化胜利 · 亚非拉民族独立浪潮高涨（史实）", subtitle: "中东/不结盟阵营声望与财政大增", isHistorical: true, effectCode: "gold_months:yugo_mideast:3.5|ic:yugo_mideast:14|war_support:yugo_mideast:16|morale:uk:-10"),
                Choice(title: "英法顶住压力强行维持运河国际共管（架空）", subtitle: "西欧能源畅通但激怒中东与美苏", isHistorical: false, effectCode: "ic:uk:14|ic:france:14|tension:14"),
            ],
            conditions: [.nationAlive("yugo_mideast"), .nationAlive("uk")],
            maxYear: 1962
        ),
        EventSpec(
            id: "gagarin_vostok_1961",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1961, triggerMonth: 4, minDay: 780,
            title: "东方一号升空 · 加加林开创人类太空纪元",
            headline: "「地球是蓝色的！」苏联宇航员尤里·加加林成功绕地飞行震动白宫！",
            dateLabel: "1961 年 4 月 12 日",
            body: "苏联在人造卫星后再夺载人航天头筹，太空竞赛声望直线飙升，直接迫使华盛顿立下十年登月的世纪誓言！",
            effectSummary: "史实：苏联太空竞赛积分 +35、全线科研跃升，美国启动阿波罗登月工程。",
            illustration: "scroll_cuban_1962",
            actorSpecId: "ussr", targetSpecId: "usa",
            choices: [
                Choice(title: "东方一号凯旋 · 太空竞赛强势领跑（史实）", subtitle: "苏联太空积分 +35、全线科技突破，全球瞩目", isHistorical: true, effectCode: "space:ussr:35|tech:ussr:economy:60|tech:ussr:military:50|war_support:ussr:14|space:usa:10"),
                Choice(title: "将火箭产能优先倾斜至洲际核威慑（架空）", subtitle: "苏联核武库扩张 +2 枚战略核弹", isHistorical: false, effectCode: "nuke:ussr:2|space:ussr:15|tension:12"),
            ],
            conditions: [.nationAlive("ussr")],
            maxYear: 1968
        ),
        EventSpec(
            id: "vietnam_tonkin_1964",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1964, triggerMonth: 8, minDay: 960,
            title: "北部湾危机 · 越南战争代理人泥潭",
            headline: "美军大举增兵中南半岛，陷入长达十年的丛林消耗战与反战风暴！",
            dateLabel: "1964 年 8 月",
            body: "冷战进入典型的「核威慑下的代理人热战」阶段：两大超级大国避免直接核交锋，却在东南亚丛林投入天文数字军费。",
            effectSummary: "史实：美国战争支持度与军费承压、中苏后勤援越消耗对手。",
            illustration: "event_korean_war_1950",
            actorSpecId: "usa", targetSpecId: "prc",
            choices: [
                Choice(title: "大举投入东南亚反游击作战（史实）", subtitle: "美国军工运转但军费与国内厌战承压", isHistorical: true, effectCode: "gold_months:usa:-3|war_support:usa:-14|buff:usa:直升机空中骑兵:18:10:1.16:0:180|war_support:prc:10|tension:14"),
                Choice(title: "克制地面投入 · 改以海空威慑与经济援助维持（架空）", subtitle: "保全国库与国内民心，专注太空与科技竞赛", isHistorical: false, effectCode: "gold_months:usa:2|space:usa:18|war_support:usa:8|tension:-6"),
            ],
            conditions: [.nationAlive("usa"), .nationAlive("prc")],
            maxYear: 1974
        ),
        EventSpec(
            id: "six_day_war_1967",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1967, triggerMonth: 6, minDay: 1110,
            title: "中东六日战争 · 沙漠先发空袭震动世界",
            headline: "中东热点骤然引爆，美苏紧急启用红线热线防止局势滑向核大战！",
            dateLabel: "1967 年 6 月",
            body: "中东火药桶瞬间炸裂，六天之内战局剧变，超级大国借助莫斯科—华盛顿热线全力管控危机、防止局部冲突外溢。",
            effectSummary: "史实：中东战备飙升、全球紧张度骤涨 +12。",
            illustration: "scroll_cuban_1962",
            actorSpecId: "yugo_mideast", targetSpecId: "usa",
            choices: [
                Choice(title: "紧急动员中东防务与石油杠杆（史实）", subtitle: "中东军备科技提升，全球紧张度上升", isHistorical: true, effectCode: "tech:yugo_mideast:military:55|war_support:yugo_mideast:14|tension:12"),
                Choice(title: "推动联合国停火维和与区域缓和（架空）", subtitle: "中东贸易恢复、国库增收", isHistorical: false, effectCode: "gold_months:yugo_mideast:2.5|tension:-8"),
            ],
            conditions: [.nationAlive("yugo_mideast")],
            maxYear: 1973
        ),
        EventSpec(
            id: "zhenbao_island_1969",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1969, triggerMonth: 3, minDay: 1210,
            title: "珍宝岛冰面冲突 · 战略大三角酝酿重构",
            headline: "乌苏里江冰面爆发激烈边境交火，冷战两大阵营内部格局发生历史性裂变！",
            dateLabel: "1969 年 3 月",
            body: "中苏分歧达到顶点，百万大军陈兵漫长北方边界。面对严峻安全环境，北京开始构思「深挖洞、广积粮」与破冰外交新格局。",
            effectSummary: "史实：中国强化三线国防要塞与独立威慑，为中美破冰埋下伏笔；架空：中苏重归于好。",
            illustration: "scroll_nato_warsaw_1955",
            actorSpecId: "prc", targetSpecId: "ussr",
            choices: [
                Choice(title: "深挖洞广积粮 · 独立自主筑牢国防（史实）", subtitle: "中国边防要塞与三线工业增强，战略灵活度大开", isHistorical: true, effectCode: "fortify:prc:7|ic:prc:16|space:prc:18|war_support:prc:14|tension:10"),
                Choice(title: "边界谈判重修中苏战略互信（架空）", subtitle: "东方阵营再度携手，工业与科技共享", isHistorical: false, effectCode: "pact:prc:ussr:8|ally:prc:ussr|ic:prc:18|tech:prc:economy:50|tension:-8"),
            ],
            conditions: [.nationAlive("prc"), .nationAlive("ussr")],
            maxYear: 1976
        ),
        EventSpec(
            id: "apollo_11_moon_1969",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1969, triggerMonth: 7, minDay: 1245,
            title: "阿波罗十一号登月 · 人类的一大步",
            headline: "鹰号登月舱平稳降落静海基地，阿姆斯特朗在月球留下人类首个足迹！",
            dateLabel: "1969 年 7 月 20 日",
            body: "全球六亿观众通过电视直播屏息见证人类首次踏上地外天体，美国在太空竞赛赛道实现惊天逆转！",
            effectSummary: "史实：美国太空竞赛积分 +45、科技与声望全面登顶。",
            illustration: "scroll_cuban_1962",
            actorSpecId: "usa", targetSpecId: "ussr",
            choices: [
                Choice(title: "静海基地胜利插旗 · 登顶太空竞赛（史实）", subtitle: "美国太空积分 +45、经济与治政科技大进", isHistorical: true, effectCode: "space:usa:45|tech:usa:economy:75|tech:usa:state:60|war_support:usa:16|ic:usa:16"),
                Choice(title: "乘势启动永久月球基地与火星载人工程（架空）", subtitle: "再投巨资将太空优势推向新纪元", isHistorical: false, effectCode: "space:usa:60|gold_months:usa:-3|tech:usa:economy:90"),
            ],
            conditions: [.nationAlive("usa")],
            maxYear: 1978
        ),
        EventSpec(
            id: "pingpong_diplomacy_1972",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1972, triggerMonth: 2, minDay: 1380,
            title: "乒乓外交 · 跨越太平洋的破冰握手",
            headline: "小球转动大球！尼克松访华发表《上海公报》，全球冷战天平彻底改写",
            dateLabel: "1972 年 2 月",
            body: "历经二十二年隔绝后，北京与华盛顿实现震撼世界的破冰握手，中国开启融入全球经贸体系与现代化的宏大序章。",
            effectSummary: "史实：中美签署和平缓和框架、双方工业与国库大涨、全球紧张度 −18。",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "prc", targetSpecId: "usa",
            choices: [
                Choice(title: "破冰握手 · 发表《上海公报》重构大三角（史实）", subtitle: "中美缔结缓和条约，工业与经济科技腾飞", isHistorical: true, effectCode: "pact:prc:usa:10|peace:prc:usa|ic:prc:26|tech:prc:economy:75|gold_months:prc:3|gold_months:usa:2|tension:-18"),
                Choice(title: "坚持独立闭环自力更生路线（架空）", subtitle: "强化自主军工与重工业体系", isHistorical: false, effectCode: "ic:prc:16|tech:prc:military:60|nuke:prc:1"),
            ],
            conditions: [.nationAlive("prc"), .nationAlive("usa")],
            maxYear: 1982
        ),
        EventSpec(
            id: "salt_detente_1972",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1972, triggerMonth: 5, minDay: 1410,
            title: "战略核裁军《SALT I》 · 相互确保摧毁的理性妥协",
            headline: "美苏签署《反导条约》与战略武器限制协定，冷战迎来黄金缓和期！",
            dateLabel: "1972 年 5 月",
            body: "在「相互确保摧毁（MAD）」核恐怖平衡下，两大核超级大国首次坐上谈判桌限制洲际导弹与反导部署，为人类争取了宝贵的和平喘息。",
            effectSummary: "史实：美苏缔结 8 年缓和条约、全球紧张度 −22、双方节省巨额军费。",
            illustration: "scroll_cuban_1962",
            actorSpecId: "usa", targetSpecId: "ussr",
            choices: [
                Choice(title: "签署 SALT 核裁军与缓和协定（史实）", subtitle: "美苏缓和 8 年、国库增收、紧张度 −22", isHistorical: true, effectCode: "pact:usa:ussr:8|gold_months:usa:2.5|gold_months:ussr:2.5|stability:usa:10|stability:ussr:10|tension:-22"),
                Choice(title: "拒绝核限额继续扩张多弹头洲际导弹（架空）", subtitle: "双方核武库各增 2 枚、紧张度飙升", isHistorical: false, effectCode: "nuke:usa:2|nuke:ussr:2|tension:18"),
            ],
            conditions: [.nationAlive("usa"), .nationAlive("ussr"), .atPeace("usa", "ussr")],
            maxYear: 1982
        ),
        EventSpec(
            id: "yom_kippur_oil_1973",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1973, triggerMonth: 10, minDay: 1480,
            title: "第一次石油危机 · 黑金重塑世界经济",
            headline: "中东石油禁运引发油价暴涨四倍，西方工业国滞胀而产油国财源滚滚！",
            dateLabel: "1973 年 10 月",
            body: "第四次中东战争触发欧佩克石油禁运，全球能源格局剧变，节能工业与核电、新能源研发成为世界经济新赛道。",
            effectSummary: "史实：中东财库暴涨、西方与日本加速节能产业升级。",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "yugo_mideast", targetSpecId: "west_europe",
            choices: [
                Choice(title: "动用石油武器重塑全球定价权（史实）", subtitle: "中东国库暴增 +5 月岁入、西方工业承压后转向科技升级", isHistorical: true, effectCode: "gold_months:yugo_mideast:5|ic:yugo_mideast:16|gold_months:west_europe:-2|tech:japan:economy:70|tech:west_europe:economy:55"),
                Choice(title: "维持稳定原油供应换取西方工业技术转让（架空）", subtitle: "双方互利共赢，中东科技快速跃升", isHistorical: false, effectCode: "tech:yugo_mideast:economy:75|ic:yugo_mideast:18|gold_months:west_europe:1.5"),
            ],
            conditions: [.nationAlive("yugo_mideast")],
            maxYear: 1982
        ),
        EventSpec(
            id: "afghanistan_1979",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1979, triggerMonth: 12, minDay: 1710,
            title: "兴都库什山泥潭 · 苏联出兵阿富汗",
            headline: "苏军第 40 集团军越过阿姆河进入喀布尔，冷战缓和宣告终结！",
            dateLabel: "1979 年 12 月",
            body: "苏联深陷阿富汗山地游击消耗战长达十年，巨额军费与人员损耗沉重拖垮了莫斯科本已僵化的计划经济。",
            effectSummary: "史实：苏联军费与战争支持度持续失血、冷战紧张度再度飙升。",
            illustration: "scroll_nato_warsaw_1955",
            actorSpecId: "ussr", targetSpecId: "usa",
            choices: [
                Choice(title: "强行军事干预阿富汗山地战区（史实）", subtitle: "苏联陷入漫长消耗，国库 −4 月、安定 −14、紧张度 +18", isHistorical: true, effectCode: "gold_months:ussr:-4|war_support:ussr:-16|stability:ussr:-14|tension:18"),
                Choice(title: "采纳克制建议拒绝出兵 · 专注国内经济改革（架空）", subtitle: "苏联避开财政黑洞，工业与科技稳步复苏", isHistorical: false, effectCode: "ic:ussr:20|tech:ussr:economy:60|stability:ussr:12|tension:-10"),
            ],
            conditions: [.nationAlive("ussr")],
            maxYear: 1988
        ),
        EventSpec(
            id: "sdi_star_wars_1983",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1983, triggerMonth: 3, minDay: 1840,
            title: "星球大战计划 · 高科技与信息时代大决战",
            headline: "华盛顿推出天基导弹防御构想，冷战全面转向半导体、计算机与航天高精尖较量！",
            dateLabel: "1983 年 3 月",
            body: "激光拦截卫星与信息革命将冷战竞赛推向空前昂贵的科技巅峰，西方与日本借助微电子革命拉开了与传统重工业体制的代差。",
            effectSummary: "史实：美国、日本、西欧科技与太空积分大跃升，苏联面临沉重军备财政压力。",
            illustration: "scroll_cuban_1962",
            actorSpecId: "usa", targetSpecId: "ussr",
            choices: [
                Choice(title: "全力推进星球大战与信息技术革命（史实）", subtitle: "美国太空 +30、美日欧经济科技腾飞，苏联军费承压", isHistorical: true, effectCode: "space:usa:30|tech:usa:economy:80|tech:japan:economy:80|ic:usa:22|gold_months:ussr:-3|tension:12"),
                Choice(title: "与莫斯科重启雷克雅未克全面核裁军会谈（架空）", subtitle: "提前实现核紧张大幅降温", isHistorical: false, effectCode: "pact:usa:ussr:10|gold_months:usa:2|gold_months:ussr:2|tension:-20"),
            ],
            conditions: [.nationAlive("usa"), .nationAlive("ussr")],
            maxYear: 1991
        ),
        EventSpec(
            id: "berlin_wall_fall_1989",
            scenarioIds: ["coldwar_1950"],
            triggerYear: 1989, triggerMonth: 11, minDay: 2050,
            title: "柏林墙倒塌 · 铁幕落幕与冷战终结",
            headline: "勃兰登堡门前欢声雷动！横亘二十八年的柏林墙化作历史碎石",
            dateLabel: "1989 年 11 月 9 日",
            body: "随着东欧剧变与铁幕消融，持续近半个世纪的两极冷战走向尾声，全球化与多极世界的大幕徐徐拉开。",
            effectSummary: "史实：欧洲统一与经济繁荣提速、全球紧张度归于和平；架空：东欧维持联邦化改革。",
            illustration: "scroll_berlin_airlift_1948",
            actorSpecId: "west_europe", targetSpecId: "warsaw_east",
            choices: [
                Choice(title: "推倒柏林墙 · 迈向欧洲一体化新纪元（史实）", subtitle: "西欧与东欧和平和解、产能与稳定大涨，紧张度 −35", isHistorical: true, effectCode: "peace:west_europe:warsaw_east|pact:west_europe:warsaw_east:12|ic:west_europe:30|stability:west_europe:18|tension:-35"),
                Choice(title: "东欧推行联邦制新联盟继续多极制衡（架空）", subtitle: "华约转型为邦联共同体稳住东方格局", isHistorical: false, effectCode: "ic:warsaw_east:22|stability:warsaw_east:16|pact:west_europe:warsaw_east:6|tension:-18"),
            ],
            conditions: [.nationAlive("west_europe"), .nationAlive("warsaw_east")],
            maxYear: 1995
        ),
    ]
}
