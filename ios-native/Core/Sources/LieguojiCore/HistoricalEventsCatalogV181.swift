import Foundation

/// v18.1.0 深度多维国家精神与史实阶段演进事件库（26 条高密度多分支长文史实事件）：
/// - 完整打通「九一八 1931 → 东北速陷 → 伪满建国 → 华北危机 → 全面抗战 → 迁都重庆 → 武汉转入战略相持 → 敌后破袭与驼峰反攻」的真实历史弧线；
/// - 同步深化二战欧洲（马奇诺防线僵化、敦刻尔克奇迹、雷达防空、乌拉尔东迁、两线燃油枯竭）、二战亚太与古典史诗剧本的多维国家精神动态切换；
/// - 全部插图键与国家 ID 严格通过 `V9OverhaulTests` 静态强校验零死链。
extension HistoricalEvents {

    static let expandedEventsV181: [EventSpec] = [

        // MARK: - 1. 民国危局 · 九一八 1931（10 条阶段演进与多维国家精神深度事件）

        EventSpec(
            id: "v181_jinzhou_retreat_1931",
            scenarioIds: ["china_1931"],
            triggerYear: 1931, triggerMonth: 10, minDay: 18,
            title: "锦州撤防 · 辽西门户洞开",
            headline: "关东军沿南满、北宁两路疾进，锦州守军仓促撤入山海关内",
            dateLabel: "1931 年 12 月 31 日",
            body: "沈阳失陷后，东北边防军将临时省府迁至辽西重镇锦州。然关东军凭借装甲列车与航空队压顶猛攻，加上南京寄望国联调停、严令避免事态扩大，锦州守军奉命撤往关内，东三省西南门户遂告洞开，日军顺势挥师直指长春、吉林与哈尔滨！",
            effectSummary: "史实：辽西锦州失守、关东军速占铁路干线并获【南满铁道先手】延续；架空：就地死守锦州解除【不抵抗令】，血战辽西！",
            illustration: "event_mukden_1931",
            actorSpecId: "japan", targetSpecId: "northeast",
            choices: [
                Choice(
                    title: "遵令撤入关内 · 辽西速陷（史实）",
                    subtitle: "关东军兵不血刃推进辽西锦州与辽河平原，破城与机动大幅领先",
                    isHistorical: true,
                    effectCode: "cede_region:northeast:japan:锦州/营口/辽阳:3|spirit:japan:spirit_kwantung_rail_blitz:220|spirit:northeast:spirit_non_resistance_1931:150|deploy_army:japan:沈阳/长春/锦州:22000:Infantry:关东军铁道突击兵团|morale:northeast:-14|tension:10"
                ),
                Choice(
                    title: "抗命死守锦州 · 废除不抵抗令（架空）",
                    subtitle: "立即解除【不抵抗令】，关内精锐星夜出关与关东军在辽西决战！",
                    isHistorical: false,
                    effectCode: "remove_spirit:northeast:spirit_non_resistance_1931|spirit:northeast:spirit_northeast_anti_japan_volunteers:240|deploy_army:northeast:锦州/山海关/承德:20000:Infantry:东北军出关复土旅|war:japan:northeast:0|lock_war:japan:northeast:1937|morale:northeast:24|gold_months:northeast:-1.5"
                ),
            ],
            conditions: [
                .eventFired("mukden_1931"),
                .nationAlive("northeast"),
                .occupiedRatio(attackerSpec: "japan", victimSpec: "northeast", minRatio: 0.15),
            ],
            maxYear: 1935
        ),

        EventSpec(
            id: "v181_harbin_defense_1932",
            scenarioIds: ["china_1931"],
            triggerYear: 1932, triggerMonth: 2, minDay: 68,
            title: "哈尔滨保卫战与东北义勇军蜂起",
            headline: "李杜、丁超率部孤军血战松花江畔，白山黑水燃起抗日烽火",
            dateLabel: "1932 年 2 月 5 日",
            body: "关东军沿中东铁路北扑哈尔滨之际，吉林自卫军李杜、丁超率部冒零下三十度严寒在松花江南岸殊死阻击。虽终因孤立无援、装备悬殊而失守，但从此点燃了马占山、杨靖宇、赵尚志等数十万东北义勇军与抗联长期游击破袭之火。",
            effectSummary: "解除【不抵抗令】并赋予东北余部【东北抗日义勇军】游击精神；日军夺取北满粮仓获工业与国库补给。",
            illustration: "event_manchukuo_1932",
            actorSpecId: "northeast", targetSpecId: "japan",
            choices: [
                Choice(
                    title: "转入林海雪原 · 长期抗联游击（史实）",
                    subtitle: "彻底摘除【不抵抗令】，东北余部转为敌后抗联持续拖耗日军后勤",
                    isHistorical: true,
                    effectCode: "remove_spirit:northeast:spirit_non_resistance_1931|spirit:northeast:spirit_northeast_anti_japan_volunteers:0|cede_region:northeast:japan:哈尔滨/吉林:2|ic:japan:14|gold:japan:220|morale:northeast:22"
                ),
                Choice(
                    title: "集中北满残部在松花江背水反击（架空）",
                    subtitle: "倾囊募勇死守哈尔滨与齐齐哈尔，争取拖住关东军北进脚步",
                    isHistorical: false,
                    effectCode: "remove_spirit:northeast:spirit_non_resistance_1931|spirit:northeast:spirit_fortress_homeland:180|deploy_army:northeast:哈尔滨/齐齐哈尔:16000:Infantry:吉林自卫军松花江纵队|fortify:northeast:4|morale:northeast:26|gold_months:northeast:-2"
                ),
            ],
            conditions: [
                .eventFired("mukden_1931"),
                .nationAlive("northeast"),
                .occupiedRatio(attackerSpec: "japan", victimSpec: "northeast", minRatio: 0.30),
            ],
            maxYear: 1936
        ),

        EventSpec(
            id: "v181_tanggu_truce_1933",
            scenarioIds: ["china_1931"],
            triggerYear: 1933, triggerMonth: 5, minDay: 215,
            title: "热河陷落与《塘沽协定》之耻",
            headline: "日军蚕食长城各口逼近平津，华北被迫划出非武装缓冲带",
            dateLabel: "1933 年 5 月 31 日",
            body: "热河迅速失守、长城各口浴血苦战后，日军前锋已抵通州顺义，平津危在旦夕。南京方面权衡军备与内忧，面临签署《塘沽协定》换取三年整军备战时间，抑或就此破釜沉舟全面决战的艰难抉择。",
            effectSummary: "史实：暂签停战换取德械整编与工业缓冲，但国运安定受挫；架空：拒签屈辱协定，华北立即进入总体动员决战！",
            illustration: "event_marco_polo_1937",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(
                    title: "忍辱暂签《塘沽协定》 · 争取整军时间（史实）",
                    subtitle: "短期止戈换取三年国防建设与经济整顿，但华北防务门户洞开",
                    isHistorical: true,
                    effectCode: "cede_region:roc:japan:承德/山海关:1|spirit:roc:spirit_economic_boom:220|ic:roc:18|tech:roc:military:45|stability:roc:-10|war_support:roc:12|tension:8"
                ),
                Choice(
                    title: "撕毁协定 · 平津即刻进入全面国防动员（架空）",
                    subtitle: "激活【战时总体动员】并提前解除派系割据，联合晋绥死守平津！",
                    isHistorical: false,
                    effectCode: "remove_spirit:roc:spirit_warlord_fragmentation_1931|spirit:roc:spirit_total_war_mobilization:260|ally:roc:shanxi|war:japan:roc:0|lock_war:japan:roc:1945|deploy_army:roc:北平/天津:22000:Infantry:华北守土先遣军|war_support:roc:22|tension:16"
                ),
            ],
            conditions: [.eventFired("great_wall_1933")],
            maxYear: 1937
        ),

        EventSpec(
            id: "v181_dec9_movement_1935",
            scenarioIds: ["china_1931"],
            triggerYear: 1935, triggerMonth: 12, minDay: 365,
            title: "一二·九运动 · 华北之大放不下一张平静书桌",
            headline: "北平数千学子冒寒风高呼「停止内战、一致对外」，全国救亡怒潮席卷大江南北",
            dateLabel: "1935 年 12 月 9 日",
            body: "日本步步紧逼策划「华北五省自治」，民族危亡迫在眉睫。北平大中学生走上街头爆发声势浩大的一二·九抗日救亡运动，迅速引发上海、南京、武汉、广州与西南各界响应，推动全国抗战意志空前高涨！",
            effectSummary: "国民政府与红军战争意志与兵源动员全面跃升，科研与青年参军浪潮高涨。",
            illustration: "event_xian_1936",
            actorSpecId: "roc", targetSpecId: "cpc",
            choices: [
                Choice(
                    title: "顺应民意 · 开放救亡动员与青年从军（史实）",
                    subtitle: "全国战争意志 +20、兵源 +10%、军工与治政科研双线推进",
                    isHistorical: true,
                    effectCode: "war_support:roc:20|war_support:cpc:22|manpower:roc:10|manpower:cpc:10|tech:roc:statecraft:40|tech:cpc:military:40|stability:roc:8"
                ),
                Choice(
                    title: "立即倡议国共与各省停战共商国防大计（架空）",
                    subtitle: "提前消弭【派系割据】精神，提早一年凝聚全国抗日统一战线",
                    isHistorical: false,
                    effectCode: "remove_spirit:roc:spirit_warlord_fragmentation_1931|peace:roc:cpc|ally:roc:cpc|war_support:roc:24|stability:roc:12|morale:roc:16|morale:cpc:16"
                ),
            ],
            maxYear: 1938
        ),

        EventSpec(
            id: "v181_nanjing_chongqing_1937",
            scenarioIds: ["china_1931"],
            triggerYear: 1937, triggerMonth: 12, minDay: 640,
            title: "南京血战与西迁陪都重庆",
            headline: "绝不屈膝求和！国民政府宣告移驻重庆，誓以西南大后方坚持持久抗战",
            dateLabel: "1937 年 12 月 1 日",
            body: "淞沪血战后京沪防线承受日军海陆空重压。面对首都告急，中国军民发出「宁为玉碎、不为瓦全」之誓言：一边在南京外围阻击掩护，一边将千余家厂矿、大学与战略中枢溯江迁入巴蜀山城重庆，以空间换时间，彻底打破日本「速战速决逼降」企图！",
            effectSummary: "国民政府获得永久精神【陪都重庆 · 愈炸愈强】（城防 +30%、工业 +24%、抵抗意志 +50%）；川军与大后方全面动员。",
            illustration: "scroll_songhu_1937",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(
                    title: "移驻陪都重庆 · 巴蜀筑垒坚持持久战（史实）",
                    subtitle: "激活【陪都重庆 · 愈炸愈强】，西南大后方工业与防御全面固化",
                    isHistorical: true,
                    effectCode: "spirit:roc:spirit_chongqing_war_capital:0|ally:roc:sichuan|ic:roc:26|ic:sichuan:22|fortify:roc:5|war_support:roc:24|morale:roc:18|gold_months:roc:2"
                ),
                Choice(
                    title: "集中全军主力在长江下游与日军决一死战（架空）",
                    subtitle: "孤注一掷死守江宁，短期防御暴涨但后方迁厂延缓",
                    isHistorical: false,
                    effectCode: "spirit:roc:spirit_fortress_homeland:240|deploy_army:roc:南京/武汉:26000:Infantry:京沪铁血卫戍总队|fortify:roc:6|morale:roc:26|gold_months:roc:-2"
                ),
            ],
            conditions: [.eventFired("songhu_1937"), .atWar("japan", "roc")],
            maxYear: 1942
        ),

        EventSpec(
            id: "v181_wuhan_stalemate_1938",
            scenarioIds: ["china_1931"],
            triggerYear: 1938, triggerMonth: 10, minDay: 790,
            title: "武汉会战 · 抗战转入战略相持阶段",
            headline: "百万大军鏖战大别山与长江两岸四月半，日军战线彻底透支陷入持久泥潭！",
            dateLabel: "1938 年 10 月 25 日",
            body: "武汉会战成为抗日战争规模最大的战略转折点。中国军队以百万兵力层层节节消耗日军精锐九个师团二十余万人，虽然武汉与广州相继易手，但日军已彻底丧失继续大规模战略进攻的机动兵力与后勤余力——从此全面侵华战争正式陷入「战线过长、补给枯竭、敌后烽火四起」的战略相持泥潭！",
            effectSummary: "历史大转折：日本解除【南满铁道先手】并挂上永久负面精神【战线过长 · 华中持久泥潭】（补给消耗 +52%、破城 -20%、征兵 -18%）！中国全面进入持久消耗反攻期！",
            illustration: "scroll_changsha_1939",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(
                    title: "全面转入战略相持 · 拖垮日军后勤（史实）",
                    subtitle: "日军深陷【华中持久泥潭】，中国正面战场与敌后游击协同消耗强敌",
                    isHistorical: true,
                    effectCode: "remove_spirit:japan:spirit_kwantung_rail_blitz|spirit:japan:spirit_overextended_china_quagmire:0|spirit:roc:spirit_united_front_1937:0|spirit:cpc:spirit_protracted_war_guerrilla:0|morale:roc:20|morale:cpc:22|war_support:japan:-18"
                ),
                Choice(
                    title: "日军孤注一掷强攻宜昌入川（架空）",
                    subtitle: "日军强行透支国库与兵员保持攻势，但补给损耗进一步恶化",
                    isHistorical: false,
                    effectCode: "spirit:japan:spirit_ichigo_last_gasp:180|spirit:japan:spirit_overextended_china_quagmire:0|gold_months:japan:-3|war_support:japan:-16|fortify:roc:5"
                ),
            ],
            conditions: [.eventFired("marco_polo_1937"), .atWar("japan", "roc")],
            maxYear: 1944
        ),

        EventSpec(
            id: "v181_changsha_furnace_1939",
            scenarioIds: ["china_1931"],
            triggerYear: 1939, triggerMonth: 10, minDay: 930,
            title: "长沙大会战 · 薛岳「天炉战法」痛击日军",
            headline: "后退决战、诱敌深入、四周合围！湘北三战三捷铸就东方马其诺神话",
            dateLabel: "1939 年 10 月 6 日",
            body: "第九战区司令长官薛岳依托湘北幕阜山、新墙河、汨罗江与浏阳河水网稻田，独创「天炉战法」：破路毁桥断敌重炮补给、诱日军主力深入长沙外围预设袋形阵地后四面合围猛击，连续三次粉碎日军夺取长沙企图，震动全球盟国！",
            effectSummary: "国民政府获 220 日【天炉战法】铁壁反击修正，敌占区补给损耗暴增，日军士气重挫。",
            illustration: "scroll_changsha_1939",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(
                    title: "展开天炉战法 · 湘北合围歼敌（史实）",
                    subtitle: "诱敌深入断其粮道，防御 +32%、进攻 +22%、重创日军士气",
                    isHistorical: true,
                    effectCode: "buff:roc:长沙天炉战法:22:32:1.08:0:220|spirit:roc:spirit_fortress_homeland:220|deploy_army:roc:长沙/衡阳/常德:24000:Infantry:第九战区湘北决战兵团|morale:roc:24|morale:japan:-18|gold:roc:380"
                ),
                Choice(
                    title: "乘胜北出洞庭直捣武汉反攻（架空）",
                    subtitle: "以攻代守发动华中大反攻，进攻 +30% 但战线损耗加大",
                    isHistorical: false,
                    effectCode: "buff:roc:湘鄂反攻锐师:30:14:1.15:0:180|deploy_army:roc:长沙/岳阳:22000:Infantry:第九战区反攻纵队|morale:roc:22|gold_months:roc:-1.5"
                ),
            ],
            conditions: [.eventFired("marco_polo_1937"), .atWar("japan", "roc")],
            maxYear: 1945
        ),

        EventSpec(
            id: "v181_hundred_regiments_1940",
            scenarioIds: ["china_1931"],
            triggerYear: 1940, triggerMonth: 8, minDay: 1050,
            title: "百团大战 · 华北交通总破袭",
            headline: "彭德怀指挥一百零五个团同时出击，炸毁正太、同蒲、平汉铁路数百公里！",
            dateLabel: "1940 年 8 月 20 日",
            body: "针对日军在华北推行的「铁路为柱、公路为链、碉堡为锁」囚笼政策，八路军总部秘密集结晋察冀、一二〇师、一二九师共一百零五个团二十余万人，在一夜之间对华北全部主要铁路干线与煤矿井陉矿区展开总破袭，毙伤俘日伪军四万余人，沉重打击了日军华北战略枢纽！",
            effectSummary: "八路军激活精神【百团大战 · 交通总破袭】（进攻 +24%、破城 +22%、敌军补给拖耗 +40%），日军工业与华北士气双降。",
            illustration: "scroll_hundred_regiments",
            actorSpecId: "cpc", targetSpecId: "japan",
            choices: [
                Choice(
                    title: "百团齐发 · 全面破袭华北铁路网（史实）",
                    subtitle: "重创日军华北命脉与军工产能，全民族抗战信心大振",
                    isHistorical: true,
                    effectCode: "spirit:cpc:spirit_hundred_regiments_sabotage:260|deploy_army:cpc:太原/延安/石家庄:26000:Infantry:八路军百团破袭主力|ic:japan:-18|morale:cpc:26|morale:japan:-16|war_support:roc:14"
                ),
                Choice(
                    title: "稳步游击破袭 · 蓄力扩编华北根据地（架空）",
                    subtitle: "减少硬攻坚消耗，侧重兵源扩编与长期后勤消耗",
                    isHistorical: false,
                    effectCode: "spirit:cpc:spirit_protracted_war_guerrilla:0|manpower:cpc:16|ic:cpc:16|gold:cpc:360|morale:cpc:18"
                ),
            ],
            conditions: [.eventFired("marco_polo_1937"), .atWar("japan", "cpc")],
            maxYear: 1945
        ),

        EventSpec(
            id: "v181_hump_expedition_1942",
            scenarioIds: ["china_1931", "ww2_asia_1941"],
            triggerYear: 1942, triggerMonth: 5, minDay: 1180,
            title: "驼峰航线与驻印远征军反攻缅北",
            headline: "飞越喜马拉雅雪峰的空中生命线贯通，美械中国远征军血战松山腾冲！",
            dateLabel: "1942 年 5 月",
            body: "滇缅公路一度被切断后，中美飞行员驾机穿越海拔五千余米的喜马拉雅「驼峰」峡谷，运来超过七十万吨航空燃油、火炮、弹药与医药；与此同时，新编第一军、新六军与滇西远征军换装全套现代重炮与冲锋枪，强渡怒江收复松山、腾冲与龙陵，重新打通中印公路！",
            effectSummary: "国民政府激活永久精神【驼峰航线与滇缅援华】（进攻 +18%、破城 +24%、补给消耗 -18%、工业 +22%、科研 +18%）。",
            illustration: "scroll_changsha_1939",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(
                    title: "开辟驼峰航线 · 编组美械远征军反攻（史实）",
                    subtitle: "获得【驼峰航线与滇缅援华】永久精神，西南前线列装精锐反攻兵团",
                    isHistorical: true,
                    effectCode: "spirit:roc:spirit_hump_airlift_lend_lease:0|deploy_army:roc:昆明/保山/重庆:26000:Infantry:中国驻印美械远征军|ic:roc:24|tech:roc:military:60|morale:roc:22"
                ),
                Choice(
                    title: "援华物资优先倾注陪都重工与空军（架空）",
                    subtitle: "重点扩建西南兵工与防空力量，产能与科技跃升",
                    isHistorical: false,
                    effectCode: "spirit:roc:spirit_hump_airlift_lend_lease:0|ic:roc:36|tech:roc:economy:60|tech:roc:military:45|gold:roc:500"
                ),
            ],
            conditions: [.atWar("japan", "roc")],
            maxYear: 1946
        ),

        EventSpec(
            id: "v181_xuefeng_victory_1945",
            scenarioIds: ["china_1931", "ww2_asia_1941"],
            triggerYear: 1945, triggerMonth: 5, minDay: 1420,
            title: "湘西雪峰山大捷 · 抗日战略总反攻",
            headline: "芷江前线全线告捷！日军最后一次大规模进攻在雪峰山麓彻底覆灭",
            dateLabel: "1945 年 5 月",
            body: "日军企图夺取中美空军重要基地芷江机场，集结八万余人向湘西雪峰山进犯。配备美式重炮与制空掩护的中国陆军第四方面军依托崇山峻岭展开立体围歼，毙伤日军近三万人，随后全线转入桂柳反攻与全国大反攻，抗日战争曙光已现！",
            effectSummary: "中国抗战阵营获【战略总反攻】全线突击加成，日军士气崩溃并陷入最终枯竭。",
            illustration: "scroll_taierzhuang_1938",
            actorSpecId: "roc", targetSpecId: "japan",
            choices: [
                Choice(
                    title: "雪峰山全线反攻 · 驱逐倭寇光复山河（史实）",
                    subtitle: "全线吹响战略总反攻号角，日军士气暴跌并陷入最终枯竭",
                    isHistorical: true,
                    effectCode: "buff:roc:湘西雪峰山大反攻:34:18:1.22:0:240|spirit:japan:spirit_war_exhaustion_unrest:240|morale:roc:28|morale:japan:-26"
                ),
                Choice(
                    title: "稳扎稳打先收复湘桂粤沿海出海口（架空）",
                    subtitle: "优先恢复华南工业与补给通道，稳步挤压日军占领区",
                    isHistorical: false,
                    effectCode: "buff:roc:桂柳沿海反攻:24:24:1.14:0:240|ic:roc:24|gold:roc:420|morale:roc:22|morale:japan:-18"
                ),
            ],
            conditions: [.atWar("japan", "roc")],
            maxYear: 1948
        ),

        // MARK: - 2. 二战欧洲 1936 / 1939（8 条国家精神阶段转折事件）

        EventSpec(
            id: "v181_dunkirk_miracle_1940",
            scenarioIds: ["ww2_europe_1939", "ww2_eve_1936"],
            triggerYear: 1940, triggerMonth: 5, minDay: 240,
            title: "发电机行动 · 敦刻尔克奇迹大撤退",
            headline: "八百艘民船渔艇冒死横渡多佛尔海峡，三十三万盟军精锐成功撤回英伦！",
            dateLabel: "1940 年 5 月 26 日",
            body: "德军装甲集群突破阿登直抵英吉利海峡，将英法联军压缩在敦刻尔克海滩。危急关头，英国动员皇家海军驱逐舰与数百艘民间小船冒着斯图卡轰炸日夜抢运，奇迹般撤出三十三万八千名官兵，保住了反攻欧洲大陆的核心骨干力量。",
            effectSummary: "英国激活永久精神【敦刻尔克奇迹 · 决不投降】（防御 +18%、征兵 +22%、抵抗意志 +50%），并战略转移前线部队保卫本土。",
            illustration: "scroll_dunkirk_1940",
            actorSpecId: "uk", targetSpecId: "germany",
            choices: [
                Choice(
                    title: "执行发电机行动 · 保存远征军火种（史实）",
                    subtitle: "激活【敦刻尔克奇迹】，本土动员与海军防卫全面拉满",
                    isHistorical: true,
                    effectCode: "spirit:uk:spirit_dunkirk_spirit:0|transfer_front_army:uk:伦敦/朴茨茅斯:2|manpower:uk:12|morale:uk:24|war_support:uk:20"
                ),
                Choice(
                    title: "联军在法兰德斯拼死反突击装甲侧翼（架空）",
                    subtitle: "孤注一掷试图切断德军补给矛头，胜负系于一线",
                    isHistorical: false,
                    effectCode: "buff:uk:阿拉斯装甲反击:26:16:1.12:0:120|buff:france:索姆河拼死阻击:20:22:1.06:0:120|morale:uk:18|morale:france:18"
                ),
            ],
            conditions: [.atWar("germany", "uk")],
            maxYear: 1943
        ),

        EventSpec(
            id: "v181_battle_of_britain_radar_1940",
            scenarioIds: ["ww2_europe_1939", "ww2_eve_1936"],
            triggerYear: 1940, triggerMonth: 8, minDay: 310,
            title: "鹰日空战 · 本土雷达链守护不列颠",
            headline: "「在人类冲突史上，从未有如此之多的人对如此之少的人欠下如此之多的恩情。」",
            dateLabel: "1940 年 9 月 15 日",
            body: "德国空军倾巢出动试图摧毁皇家空军以掩护「海狮计划」渡海登陆。凭借全球领先的本土链式雷达早期预警网与喷火式战机拼死拦截，皇家空军在英伦上空挫败纳粹空中攻势，彻底迫使德国无限期搁置登陆英国本土计划。",
            effectSummary: "英国强化【不列颠之盾】、海空与科研大进；德国对英海狮进攻受挫。",
            illustration: "scroll_britain_1940",
            actorSpecId: "uk", targetSpecId: "germany",
            choices: [
                Choice(
                    title: "全力构筑链式雷达与喷火防空网（史实）",
                    subtitle: "激活【不列颠之盾】，制海防空固若金汤",
                    isHistorical: true,
                    effectCode: "spirit:uk:spirit_battle_of_britain_radar:0|fortify:uk:5|tech:uk:military:50|tech:uk:naval:40|morale:uk:22|morale:germany:-10"
                ),
                Choice(
                    title: "皇家海军与轰炸机司令部立即反袭鲁尔工业区（架空）",
                    subtitle: "以攻代守消耗德国战时产能",
                    isHistorical: false,
                    effectCode: "spirit:uk:spirit_battle_of_britain_radar:0|ic:germany:-16|buff:uk:战略夜袭鲁尔:18:10:1.05:18:150"
                ),
            ],
            conditions: [.atWar("germany", "uk")],
            maxYear: 1943
        ),

        EventSpec(
            id: "v181_soviet_ural_relocation_1941",
            scenarioIds: ["ww2_europe_1939", "ww2_eve_1936"],
            triggerYear: 1941, triggerMonth: 8, minDay: 645,
            title: "史诗大东迁 · 千座军工厂移师乌拉尔",
            headline: "拆解整座坦克厂装上闷罐列车昼夜东运，在西伯利亚雪原露天支起生产线！",
            dateLabel: "1941 年 8 月",
            body: "面对巴巴罗萨行动初期的狂飙突进，苏联国防委员会在数月内将西部一千五百余座大型重工业与军工厂拆解装车，沿着铁路奇迹般迁往乌拉尔与西伯利亚腹地。仅数周后，成千上万辆 T-34 坦克与喀秋莎火箭炮便从乌拉尔轰鸣驶出，奠定了反攻柏林的钢铁底盘！",
            effectSummary: "苏联解除【大清洗创伤】并激活永久精神【伟大卫国战争 · 钢铁洪流】（进攻 +26%、防御 +32%、工业 +38%、兵源 +55%）！",
            illustration: "event_barbarossa_1941",
            actorSpecId: "ussr", targetSpecId: "germany",
            choices: [
                Choice(
                    title: "全速东迁乌拉尔 · 启动伟大卫国战争（史实）",
                    subtitle: "彻底摘除【大清洗创伤】，激活【钢铁洪流】与工业产能大跃升",
                    isHistorical: true,
                    effectCode: "remove_spirit:ussr:spirit_great_purge_aftermath|spirit:ussr:spirit_great_patriotic_war:0|ic:ussr:42|manpower:ussr:14|deploy_army:ussr:莫斯科/斯大林格勒/高尔基:30000:Infantry:乌拉尔近卫坦克集团军|morale:ussr:24"
                ),
                Choice(
                    title: "就地死守第聂伯河工业带（架空）",
                    subtitle: "力保乌克兰重工不失，但承受更高前线伤亡风险",
                    isHistorical: false,
                    effectCode: "remove_spirit:ussr:spirit_great_purge_aftermath|spirit:ussr:spirit_fortress_homeland:240|fortify:ussr:6|ic:ussr:22|morale:ussr:20"
                ),
            ],
            conditions: [.atWar("germany", "ussr")],
            maxYear: 1944
        ),

        EventSpec(
            id: "v181_general_winter_1941",
            scenarioIds: ["ww2_europe_1939", "ww2_eve_1936"],
            triggerYear: 1941, triggerMonth: 11, minDay: 725,
            title: "冬将军降临 · 莫斯科城下零下四十度",
            headline: "德军坦克燃油冻结、单衣御寒，西伯利亚劲旅乘暴风雪发起莫斯科大反攻！",
            dateLabel: "1941 年 12 月 5 日",
            body: "严酷的俄国寒冬骤然降临莫斯科外围，缺乏防寒棉衣与防冻液的德军中央集团军群寸步难行、机械故障频发；而熟悉极寒作战的苏联西伯利亚生力军在朱可夫指挥下从莫斯科两翼雷霆反击，彻底粉碎了纳粹「三个月灭亡苏联」的闪电战神话！",
            effectSummary: "苏联激活【俄国严冬 · 焦土断供】（敌军补给拖耗 +85%）；德国解除前期闪电精神并遭遇冬季补给危机。",
            illustration: "event_moscow_winter",
            actorSpecId: "ussr", targetSpecId: "germany",
            choices: [
                Choice(
                    title: "西伯利亚军团风雪反击 · 粉碎台风行动（史实）",
                    subtitle: "苏联获严冬补给拖耗加成与反攻劲旅，德军装甲锋芒受挫",
                    isHistorical: true,
                    effectCode: "spirit:ussr:spirit_general_winter_russia:180|remove_spirit:germany:spirit_wehrmacht_blitzkrieg|deploy_army:ussr:莫斯科:28000:Infantry:西伯利亚雪原反击军团|morale:ussr:24|morale:germany:-18"
                ),
                Choice(
                    title: "依托莫斯科近郊要塞群稳健消耗德军冬防（架空）",
                    subtitle: "不急于冒雪强攻，以纵深工事与焦土严冬慢慢拖垮中央集团军群",
                    isHistorical: false,
                    effectCode: "spirit:ussr:spirit_general_winter_russia:220|spirit:ussr:spirit_fortress_homeland:200|fortify:ussr:5|morale:ussr:18|morale:germany:-14"
                ),
            ],
            conditions: [.atWar("germany", "ussr")],
            maxYear: 1944
        ),

        EventSpec(
            id: "v181_free_france_resistance_1941",
            scenarioIds: ["ww2_europe_1939", "ww2_eve_1936"],
            triggerYear: 1941, triggerMonth: 3, minDay: 520,
            title: "六一八号召 · 自由法国与敌后抵抗网",
            headline: "「法兰西输掉了一场战役，但绝没有输掉整场战争！」",
            dateLabel: "1941 年 3 月",
            body: "戴高乐在伦敦向全法发出不屈广播，彻底涤荡战前【马奇诺守势迷思】。法国内地军（FFI）与自由法国装甲师在北非、地中海与法国本土铁路网全面展开破袭与反攻准备。",
            effectSummary: "法国摘除【马奇诺守势迷思】并激活【自由法国与敌后抵抗运动】。",
            illustration: "scroll_normandy_1944",
            actorSpecId: "france", targetSpecId: "germany",
            choices: [
                Choice(
                    title: "组建自由法国军团 · 涤荡守势迷思（史实）",
                    subtitle: "解除负面【马奇诺迷思】，激活敌后抵抗与反攻意志",
                    isHistorical: true,
                    effectCode: "remove_spirit:france:spirit_maginot_mentality|spirit:france:spirit_french_resistance_ff:0|morale:france:26|war_support:france:22"
                ),
                Choice(
                    title: "依托海外帝国与舰队转向持久抗战（架空）",
                    subtitle: "解除【马奇诺迷思】并优先整备海军与战时工业蓄力反攻",
                    isHistorical: false,
                    effectCode: "remove_spirit:france:spirit_maginot_mentality|spirit:france:spirit_total_war_mobilization:220|ic:france:18|tech:france:naval:40|morale:france:20"
                ),
            ],
            conditions: [.nationAlive("france"), .atWar("germany", "france")],
            maxYear: 1945
        ),

        EventSpec(
            id: "v181_germany_two_front_oil_1943",
            scenarioIds: ["ww2_europe_1939", "ww2_eve_1936"],
            triggerYear: 1943, triggerMonth: 7, minDay: 1180,
            title: "两线夹击与战略燃油危机",
            headline: "盟军昼夜战略轰炸鲁尔与普洛耶什蒂油田，德军装甲师陷入断油困局",
            dateLabel: "1943 年 8 月",
            body: "东线红军百万大军步步西推，西线与地中海盟军重轰炸机群持续轰炸德国合成燃油工厂与航空工业，德国战争机器进入两线透支、兵员与燃料双双告罄的严峻困境。",
            effectSummary: "德国挂上负面精神【两线作战 · 燃油告罄】（补给消耗 +45%、工业 -18%、征兵 -22%），除非倾力推行总体战动员对冲。",
            illustration: "scroll_kursk_1943",
            actorSpecId: "germany", targetSpecId: "ussr",
            choices: [
                Choice(
                    title: "宣布总体战动员 · 勉力维系两线战局（史实）",
                    subtitle: "同时承受【燃油告罄】与【战时总体动员】双重剧烈拉扯",
                    isHistorical: true,
                    effectCode: "spirit:germany:spirit_two_front_attrition:0|spirit:germany:spirit_total_war_mobilization:240|war_support:germany:-14"
                ),
                Choice(
                    title: "放弃次要战区 · 收缩防线固守本土要塞（架空）",
                    subtitle: "转向本土防御与节油战法，削减进攻以保全工业",
                    isHistorical: false,
                    effectCode: "spirit:germany:spirit_two_front_attrition:200|spirit:germany:spirit_fortress_homeland:240|fortify:germany:5"
                ),
            ],
            conditions: [.atWar("germany", "ussr"), .atWar("germany", "uk")],
            maxYear: 1946
        ),

        EventSpec(
            id: "v181_arsenal_lend_lease_1941",
            scenarioIds: ["ww2_eve_1936"],
            triggerYear: 1941, triggerMonth: 3, minDay: 1200,
            title: "《租借法案》与大西洋援盟船队全开",
            headline: "北美兵工厂源源输血大西洋与北冰洋航线，海量卡车战机驰援英苏！",
            dateLabel: "1941 年 3 月 11 日",
            body: "跨大西洋《租借法案》全面落地，源源不断的谢尔曼坦克、卡车、航空汽油与雷达物资经北大西洋与摩尔曼斯克北极航线运抵英国与苏联，极大强化了反法西斯盟国的机动后勤与工业底盘。",
            effectSummary: "英国激活【民主国家兵工厂】援盟输血，并与苏联共同获得巨量工业产能与军事科研跃升。",
            illustration: "scroll_dunkirk_1940",
            actorSpecId: "uk", targetSpecId: "ussr",
            choices: [
                Choice(
                    title: "畅通大西洋与北极航线 · 全面援英援苏（史实）",
                    subtitle: "英苏工业与科研全线跃升，奠定欧陆反攻物质基础",
                    isHistorical: true,
                    effectCode: "spirit:uk:spirit_arsenal_of_democracy:0|lend_lease:uk:ussr:22:2|ic:uk:28|ic:ussr:26|tech:uk:economy:50|tech:uk:military:40"
                ),
                Choice(
                    title: "优先将租借船队倾注皇家海军与本土航空工业（架空）",
                    subtitle: "英国自身制海与本土产能暴涨，暂缓北极航线援苏",
                    isHistorical: false,
                    effectCode: "spirit:uk:spirit_arsenal_of_democracy:0|ic:uk:38|tech:uk:naval:65|gold:uk:500"
                ),
            ],
            maxYear: 1945
        ),

        EventSpec(
            id: "v181_fall_of_benelux_shock_1940",
            scenarioIds: ["ww2_europe_1939", "ww2_eve_1936"],
            triggerYear: 1940, triggerMonth: 5, minDay: 220,
            title: "黄色方案 · 阿登闪击与低地防线瓦解",
            headline: "德军空降兵奇袭埃本-埃美尔要塞，装甲集群穿过阿登密林直插色当！",
            dateLabel: "1940 年 5 月 10 日",
            body: "德军出人意料地以伞兵滑翔机夺取比利时号称不可攻破的要塞，同时古德里安、隆美尔装甲集群奇迹般穿越阿登森林强渡马斯河，令拘泥马奇诺防线正面的盟军防线瞬间侧翼洞开！",
            effectSummary: "德国强化【闪电战装甲集群】；法国与低地国家承受【守势迷思/军备薄弱】冲击。",
            illustration: "event_fall_gelb_1940",
            actorSpecId: "germany", targetSpecId: "france",
            choices: [
                Choice(
                    title: "曼施坦因镰刀闪击 · 突破阿登色当（史实）",
                    subtitle: "德军装甲与破城效率暴涨，法国与低地防线急剧承压",
                    isHistorical: true,
                    effectCode: "spirit:germany:spirit_wehrmacht_blitzkrieg:240|spirit:france:spirit_maginot_mentality:200|spirit:belgium:spirit_benelux_unprepared:180|assault_city:germany:france:色当/巴黎/里尔:26000:Infantry:古德里安第十九装甲军|morale:germany:18"
                ),
                Choice(
                    title: "法军提前识破阿登诡计 · 重兵阻击马斯河（架空）",
                    subtitle: "法国提前摘除【马奇诺迷思】，在阿登迎头痛击德军装甲矛头",
                    isHistorical: false,
                    effectCode: "remove_spirit:france:spirit_maginot_mentality|spirit:france:spirit_fortress_homeland:200|deploy_army:france:巴黎/梅斯/里尔:24000:Infantry:法军装甲预备兵团|morale:france:22"
                ),
            ],
            conditions: [.atWar("germany", "france")],
            maxYear: 1943
        ),

        // MARK: - 3. 二战亚太 1941（4 条海空与大陆战区转折事件）

        EventSpec(
            id: "v181_pacific_southward_blitz_1941",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1941, triggerMonth: 12, minDay: 12,
            title: "南方作战 · 联合舰队横扫南洋资源带",
            headline: "新加坡、马来、荷属东印度与吕宋同时遇袭，日军抢占石油橡胶命脉",
            dateLabel: "1941 年 12 月 10 日",
            body: "偷袭珍珠港后，日本南方军与南云机动舰队以压倒性海空先手展开立体两栖登陆，短期内直扑马来半岛、荷印巴邻旁油田与马尼拉，试图建立所谓「绝对国防圈」。",
            effectSummary: "日本激活【南云机动舰队 · 太平洋奇袭】（海空 +40%、破城 +40%、进攻 +24%），但对华战线仍背负【华中泥潭】。",
            illustration: "scroll_singapore_1942",
            actorSpecId: "japan", targetSpecId: "usa_pacific",
            choices: [
                Choice(
                    title: "海空一体南进 · 抢占南洋油田（史实）",
                    subtitle: "激活 210 日太平洋奇袭精神，海空与两栖破城锐不可当",
                    isHistorical: true,
                    effectCode: "spirit:japan:spirit_pacific_tora_blitz:210|ic:japan:24|gold:japan:360|morale:japan:18"
                ),
                Choice(
                    title: "集中兵力先定西南大后方再图南洋（架空）",
                    subtitle: "陆军进攻增强但海空攻势放缓",
                    isHistorical: false,
                    effectCode: "buff:japan:大陆决战总攻:24:10:1.12:0:180|morale:japan:14"
                ),
            ],
            maxYear: 1943
        ),

        EventSpec(
            id: "v181_midway_island_hopping_1942",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1942, triggerMonth: 6, minDay: 180,
            title: "中途岛转折 · 美军启动太平洋蛙跳反攻",
            headline: "魔术密码破译奇功！四艘日军主力航母沉没太平洋，制海权彻底易手！",
            dateLabel: "1942 年 6 月 4 日",
            body: "美军成功破译日本海军 JN-25 密电，在中途岛外海伏击重创南云机动舰队。从此太平洋战争攻守彻底易势，美国太平洋舰队凭借【民主国家兵工厂】爆造海量埃塞克斯级航母，以「蛙跳战术」越岛直逼琉球与日本本土！",
            effectSummary: "日本解除【南云机动舰队奇袭】；美军太平洋舰队激活永久精神【蛙跳战术 · 制海反攻】（海空 +38%、进攻 +26%、破城 +35%）！",
            illustration: "event_midway_1942",
            actorSpecId: "usa_pacific", targetSpecId: "japan",
            choices: [
                Choice(
                    title: "破译密码伏击中途岛 · 展开蛙跳反攻（史实）",
                    subtitle: "彻底折断联合舰队航母锋芒，美军掌握绝对制海制空权",
                    isHistorical: true,
                    effectCode: "remove_spirit:japan:spirit_pacific_tora_blitz|spirit:usa_pacific:spirit_midway_island_hopping:0|tech:usa_pacific:naval:65|morale:usa_pacific:26|morale:japan:-22"
                ),
                Choice(
                    title: "优先推进西南太平洋 · 协同澳新与美菲逐岛反攻（架空）",
                    subtitle: "陆海协同稳步收复西南太平洋与菲律宾，后勤消耗更低",
                    isHistorical: false,
                    effectCode: "remove_spirit:japan:spirit_pacific_tora_blitz|spirit:usa_pacific:spirit_midway_island_hopping:0|ic:usa_pacific:24|morale:usa_pacific:20|morale:philippines:24|morale:japan:-16"
                ),
            ],
            conditions: [.atWar("usa_pacific", "japan")],
            maxYear: 1945
        ),

        EventSpec(
            id: "v181_ichigo_campaign_1944",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1944, triggerMonth: 4, minDay: 830,
            title: "豫湘桂一号作战 · 大陆交通线最后搏命",
            headline: "海上生命线濒临断绝，日军倾尽五十万在华机动兵力孤注一掷",
            dateLabel: "1944 年 4 月 17 日",
            body: "随着美军潜艇与航母基本封锁南中国海航道，日本大本营孤注一掷发动侵华以来兵力最庞大的一号作战，企图打通平汉、粤汉、湘桂大陆交通线并摧毁盟军华南机场。衡阳保卫战中国守军血战四十七天，彻底耗尽了日军最后一口进攻元气。",
            effectSummary: "日军挂上双刃精神【一号作战 · 孤注一掷】（短期进攻 +26%，但防御 -14%、补给消耗 +35%）；中国衡阳血战激发全军抵抗意志。",
            illustration: "scroll_changsha_1939",
            actorSpecId: "japan", targetSpecId: "roc",
            choices: [
                Choice(
                    title: "发动一号作战 · 孤注一掷打通陆线（史实）",
                    subtitle: "短期陆军突击增强，但防御空虚与后勤恶化埋下总崩溃伏笔",
                    isHistorical: true,
                    effectCode: "spirit:japan:spirit_ichigo_last_gasp:180|spirit:roc:spirit_fortress_homeland:180|morale:roc:18|war_support:japan:-12"
                ),
                Choice(
                    title: "放弃透支进攻 · 抽调精锐回防本土海岸（架空）",
                    subtitle: "转为本土决战防御态势，缓解后勤压力",
                    isHistorical: false,
                    effectCode: "spirit:japan:spirit_fortress_homeland:240|fortify:japan:5"
                ),
            ],
            conditions: [.atWar("japan", "roc")],
            maxYear: 1946
        ),

        EventSpec(
            id: "v181_leyte_oil_blockade_1944",
            scenarioIds: ["ww2_asia_1941"],
            triggerYear: 1944, triggerMonth: 10, minDay: 1010,
            title: "莱特湾大海战 · 联合舰队主力覆灭",
            headline: "人类史上最大规模海战爆发，日本南洋航线彻底腰斩！",
            dateLabel: "1944 年 10 月 25 日",
            body: "美军重返菲律宾莱特湾，日本联合舰队孤注一掷发动捷一号作战，结果主力战列舰与航母编队几乎全军覆没。南洋燃油与橡胶再也无法运回本土，日本帝国战争工业陷入全面枯竭。",
            effectSummary: "日本挂上【两线作战 · 燃油告罄】与工业重创；美军太平洋舰队全面掌控西太平洋。",
            illustration: "scroll_leyte_1944",
            actorSpecId: "usa_pacific", targetSpecId: "japan",
            choices: [
                Choice(
                    title: "决战莱特湾 · 彻底切断南洋航线（史实）",
                    subtitle: "日军海空与燃油彻底枯竭，盟军兵临西太平洋门户",
                    isHistorical: true,
                    effectCode: "spirit:japan:spirit_two_front_attrition:0|ic:japan:-28|morale:usa_pacific:22|morale:japan:-24|war_support:japan:-20"
                ),
                Choice(
                    title: "绕过吕宋直扑琉球与台湾海峡实施饥饿封锁（架空）",
                    subtitle: "以潜艇与远程轰炸窒息日本本土航运，减少两栖登陆伤亡",
                    isHistorical: false,
                    effectCode: "spirit:japan:spirit_two_front_attrition:0|ic:japan:-34|tech:usa_pacific:naval:45|morale:usa_pacific:18|morale:japan:-18"
                ),
            ],
            conditions: [.atWar("usa_pacific", "japan")],
            maxYear: 1947
        ),

        // MARK: - 4. 古典史诗剧本（4 条深度国家精神演化事件）

        EventSpec(
            id: "v181_sanguo_chibi_river_wall_208",
            scenarioIds: ["sanguo_208"],
            triggerYear: 208, triggerMonth: 11, minDay: 65,
            title: "赤壁火起 · 东南风卷长江天堑",
            headline: "周瑜黄盖苦肉诈降、诸葛孔明联吴抗曹，烈焰焚尽连环战船！",
            dateLabel: "建安十三年冬",
            body: "曹操号称八十万大军顺江东下，然北军不习水战、铁索连舟。孙刘联军决意于赤壁乌林以火船奇袭，一举奠定三国鼎立雏形！",
            effectSummary: "孙吴强化【江东水师 · 长江天堑】、刘备强化【兴复汉室 · 仁德民心】，曹魏暂失水师锐气。",
            illustration: "event_chibi_208",
            actorSpecId: "sunwu", targetSpecId: "caowei",
            choices: [
                Choice(
                    title: "火烧赤壁 · 孙刘合兵大破曹军（史实）",
                    subtitle: "江东水师与蜀汉士气大振，孙刘结盟固守荆扬",
                    isHistorical: true,
                    effectCode: "ally:sunwu:liubei|spirit:sunwu:spirit_sunwu_river_navy:0|spirit:liubei:spirit_shu_han_restoration:0|buff:sunwu:赤壁烈焰奇袭:24:20:1.10:30:180|morale:caowei:-18"
                ),
                Choice(
                    title: "曹魏识破连环计 · 分舟强渡江南（架空）",
                    subtitle: "曹魏规避火攻大败，水陆并进压迫江东",
                    isHistorical: false,
                    effectCode: "spirit:caowei:spirit_caowei_tuntian:0|buff:caowei:横槊赋诗南下:24:12:1.12:20:180|morale:caowei:20"
                ),
            ],
            maxYear: 215
        ),

        EventSpec(
            id: "v181_tang_shuofang_rally_756",
            scenarioIds: ["tang_755"],
            triggerYear: 756, triggerMonth: 8, minDay: 140,
            title: "灵武即位 · 郭子仪李光弼朔方勤王",
            headline: "盛唐绝境重振！朔方精骑挥师东进收复两京，扫除承平懈怠！",
            dateLabel: "至德元载七月",
            body: "渔阳鼙鼓惊破长安后，唐肃宗于灵武即位，拜郭子仪、李光弼率领百战朔方铁骑与河西、陇右精锐东下勤王，一举扭转了天宝末年内地州县武备废弛的颓势！",
            effectSummary: "大唐彻底摘除【关中承平久弛】负面精神，强化【盛唐余威 · 朔方节度精骑】并部署勤王铁骑！",
            illustration: "scroll_anshi_755",
            actorSpecId: "tang", targetSpecId: "tibet",
            choices: [
                Choice(
                    title: "拜郭李为帅 · 朔方铁骑收复两京（史实）",
                    subtitle: "解除【关中承平久弛】，大唐野战、城防与国运全面回升",
                    isHistorical: true,
                    effectCode: "remove_spirit:tang:spirit_an_shi_rebellion_shock|spirit:tang:spirit_tang_golden_empire:0|deploy_army:tang:长安/洛阳/太原:26000:Cavalry:朔方勤王铁骑|morale:tang:26|stability:tang:16"
                ),
                Choice(
                    title: "休养生息整饬两税 · 稳固江淮财赋（架空）",
                    subtitle: "解除懈怠并激活【商贸兴盛】，以雄厚财力平定四方",
                    isHistorical: false,
                    effectCode: "remove_spirit:tang:spirit_an_shi_rebellion_shock|spirit:tang:spirit_economic_boom:300|gold_months:tang:4|ic:tang:20"
                ),
            ],
            maxYear: 765
        ),

        EventSpec(
            id: "v181_song_yancheng_counter_1140",
            scenarioIds: ["song_jin_1142"],
            triggerYear: 1143, triggerMonth: 5, minDay: 150,
            title: "背嵬铁军 · 岳家军与南宋市舶中兴",
            headline: "撼山易，撼岳家军难！江淮海贸并兴，南北对峙格局重塑",
            dateLabel: "绍兴年间",
            body: "南宋既坐拥泉州、明州海外市舶巨额财赋，又在江淮练就精锐步骑与火器水师。朝野面临坚守江淮休养生息、抑或挥师北伐中原的千古抉择。",
            effectSummary: "南宋强化【南宋市舶 · 富甲江南】并可选北伐锐气或江淮铁壁防御。",
            illustration: "scroll_yancheng_1140",
            actorSpecId: "nsong", targetSpecId: "jin",
            choices: [
                Choice(
                    title: "固守江淮 · 市舶富国与水师筑垒（史实）",
                    subtitle: "税收、工业与防御全面增强，打造富甲江南格局",
                    isHistorical: true,
                    effectCode: "spirit:nsong:spirit_song_maritime_commerce:0|spirit:nsong:spirit_fortress_homeland:240|fortify:nsong:5|gold_months:nsong:3.5"
                ),
                Choice(
                    title: "厉兵秣马 · 直捣黄龙誓复两京（架空）",
                    subtitle: "激活背嵬北伐锐气，对金发起全面北伐！",
                    isHistorical: false,
                    effectCode: "spirit:nsong:spirit_song_maritime_commerce:0|war:nsong:jin:0|deploy_army:nsong:襄阳/临安/南京:24000:Infantry:岳家背嵬精锐军|buff:nsong:直捣黄龙锐气:30:18:1.18:0:220|morale:nsong:28"
                ),
            ],
            maxYear: 1165
        ),

        EventSpec(
            id: "v181_sengoku_nagashino_guns_1562",
            scenarioIds: ["sengoku_1560"],
            triggerYear: 1562, triggerMonth: 5, minDay: 180,
            title: "乐市乐座与铁炮三段击革新",
            headline: "织田信长打破中世商帮垄断，三千挺种子岛火绳枪列阵改写战国兵法！",
            dateLabel: "永禄五年",
            body: "尾张奇袭桶狭间之后，织田家废除传统座商特权、在岐阜安土推行「乐市乐座」聚敛海量军资，同时大规模采购并编组职业足轻铁炮队，以马防栅与轮射火力硬撼天下无敌的甲斐赤备骑兵！",
            effectSummary: "织田强化【织田铁炮三段击 · 乐市乐座】（进攻 +28%、破城 +35%、岁入 +28%、科研 +20%）。",
            illustration: "event_sengoku_gun",
            actorSpecId: "oda", targetSpecId: "takeda",
            choices: [
                Choice(
                    title: "推行乐市乐座 · 大规模列装铁炮队（史实）",
                    subtitle: "经济军备同步革新，火绳枪火力傲视扶桑诸大名",
                    isHistorical: true,
                    effectCode: "spirit:oda:spirit_oda_matchlock_revolution:0|tech:oda:military:55|tech:oda:economy:45|gold_months:oda:3|morale:oda:20"
                ),
                Choice(
                    title: "与甲斐武田联姻暂结东线同盟（架空）",
                    subtitle: "稳住东线后背，集中主力先行上洛平定近畿",
                    isHistorical: false,
                    effectCode: "spirit:oda:spirit_oda_matchlock_revolution:0|pact:oda:takeda:2|gold:oda:400|stability:oda:14"
                ),
            ],
            maxYear: 1585
        ),
    ]
}
