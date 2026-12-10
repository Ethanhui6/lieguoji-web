import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 22B：古代与中古 36 套全文明历史战役兵法剧本总库（Ancient & Medieval Playbooks）。
/// 覆盖华夏先秦秦汉唐宋、蒙古草原、日本源平与战国、朝鲜、越南、印度、波斯、阿拉伯、拜占庭、罗马、诺斯维京、斯拉夫、
/// 法兰克、英格兰、德意志、西班牙、意大利、波兰、匈牙利等全部文化圈经典冷兵器战役思想。
extension HistoricalCampaignPlaybooksAI {

    public static let ancientAndMedievalPlaybooks: [HistoricalPlaybook] = [
        // ============================================================
        // 一、华夏东亚兵法体系（先秦 / 秦汉 / 唐宋 / 辽金元明）
        // ============================================================
        HistoricalPlaybook(
            id: "cn_sunzi_qizheng", title: "孙子·以正合以奇胜", family: .sunTzuManeuver,
            eras: [.antiquity, .medieval], cultureAffinities: ["chinese", "korean", "vietnamese"],
            primaryDoctrine: .feintAndMainAxisSurprise, preferredFormation: "wedge", preferredFieldOrder: "normal",
            minPowerRatio: 0.80, maxPowerRatio: 1.65, openTerrainBias: 0.4, roughTerrainBias: 0.2, maritimeBias: -0.2,
            reserveRatioTarget: 0.22, siegeVsBypassBias: -0.45, concentrationOddsMult: 1.05,
            countersFamilies: [.legionMethodical, .fortressAttrition],
            historicalSummary: "正面以重步兵堂堂之阵牵制敌锋，暗遣精骑于侧翼虚处突破包抄，出其不意攻其无备。"
        ),
        HistoricalPlaybook(
            id: "cn_changping_pincer", title: "长平·诱敌分兵断粮合围", family: .sunTzuManeuver,
            eras: [.antiquity], cultureAffinities: ["chinese"],
            primaryDoctrine: .cannaeDoubleEnvelopment, preferredFormation: "crane", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 0.95, maxPowerRatio: 2.20, openTerrainBias: 0.3, roughTerrainBias: 0.3, maritimeBias: -0.4,
            reserveRatioTarget: 0.20, siegeVsBypassBias: -0.60, concentrationOddsMult: 1.10,
            countersFamilies: [.sengokuShock, .legionMethodical],
            historicalSummary: "筑垒佯退引敌深入谷地，遣奇兵两翼穿插截断敌军运粮通道，围困断粮后向心聚歼。"
        ),
        HistoricalPlaybook(
            id: "cn_mobei_long_raid", title: "漠北·轻骑千里奔袭合击", family: .steppeFeignedRetreat,
            eras: [.antiquity, .medieval], cultureAffinities: ["chinese", "mongol", "turkic"],
            primaryDoctrine: .schwerpunktBreakthrough, preferredFormation: "wedge", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 1.05, maxPowerRatio: 2.50, openTerrainBias: 0.9, roughTerrainBias: -0.5, maritimeBias: -0.6,
            reserveRatioTarget: 0.16, siegeVsBypassBias: -0.75, concentrationOddsMult: 0.96,
            countersFamilies: [.asymmetricPartisan, .steppeFeignedRetreat],
            historicalSummary: "集中精锐骑兵分道疾进，直扑敌汗庭王帐与水草补给中枢，以快制快打崩敌机动主力。"
        ),
        HistoricalPlaybook(
            id: "cn_chibi_river_defense", title: "赤壁·据江天堑水火破敌", family: .fortressAttrition,
            eras: [.antiquity, .medieval], cultureAffinities: ["chinese", "vietnamese"],
            primaryDoctrine: .echelonRiverMountainDefense, preferredFormation: "phalanx", preferredFieldOrder: "entrench",
            minPowerRatio: 0.35, maxPowerRatio: 1.05, openTerrainBias: -0.3, roughTerrainBias: 0.8, maritimeBias: 0.6,
            reserveRatioTarget: 0.26, siegeVsBypassBias: 0.20, concentrationOddsMult: 1.24,
            countersFamilies: [.blitzkriegPincer, .sengokuShock],
            historicalSummary: "依托大江重镇与水师封锁江面，挫敌强渡锐气，待敌疫病粮疲之时顺流反攻。"
        ),
        HistoricalPlaybook(
            id: "cn_hanxin_chencang", title: "明修栈道·暗度陈仓", family: .sunTzuManeuver,
            eras: [.antiquity, .medieval], cultureAffinities: ["chinese"],
            primaryDoctrine: .feintAndMainAxisSurprise, preferredFormation: "skirmish", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 0.70, maxPowerRatio: 1.45, openTerrainBias: 0.1, roughTerrainBias: 0.7, maritimeBias: -0.2,
            reserveRatioTarget: 0.20, siegeVsBypassBias: -0.70, concentrationOddsMult: 1.02,
            countersFamilies: [.fortressAttrition, .legionMethodical],
            historicalSummary: "大张旗鼓修复正面雄关道路迷惑敌军，暗中绕过峻岭险隘奇袭敌后薄弱粮仓腹地。"
        ),
        HistoricalPlaybook(
            id: "cn_tang_anxi_pincer", title: "盛唐·步骑双翼大开大合", family: .napoleonicInterior,
            eras: [.medieval], cultureAffinities: ["chinese"],
            primaryDoctrine: .cannaeDoubleEnvelopment, preferredFormation: "wedge", preferredFieldOrder: "normal",
            minPowerRatio: 1.00, maxPowerRatio: 2.30, openTerrainBias: 0.7, roughTerrainBias: 0.1, maritimeBias: 0.0,
            reserveRatioTarget: 0.20, siegeVsBypassBias: 0.10, concentrationOddsMult: 1.02,
            countersFamilies: [.steppeFeignedRetreat, .legionMethodical],
            historicalSummary: "陌刀重步居中如墙推进，重甲玄甲骑兵与胡骑居两翼高速包抄，兼顾野战决胜与拔城。"
        ),
        HistoricalPlaybook(
            id: "cn_song_shanchuan_forts", title: "川陕·山城水寨纵深联防", family: .fortressAttrition,
            eras: [.medieval], cultureAffinities: ["chinese", "korean"],
            primaryDoctrine: .echelonRiverMountainDefense, preferredFormation: "phalanx", preferredFieldOrder: "entrench",
            minPowerRatio: 0.30, maxPowerRatio: 1.00, openTerrainBias: -0.6, roughTerrainBias: 0.95, maritimeBias: 0.1,
            reserveRatioTarget: 0.28, siegeVsBypassBias: 0.55, concentrationOddsMult: 1.32,
            countersFamilies: [.steppeFeignedRetreat, .sengokuShock],
            historicalSummary: "依托钓渔城式山地堡垒与江河链式要塞群，令敌铁骑失去冲锋空间，层层耗干攻城锐气。"
        ),
        HistoricalPlaybook(
            id: "cn_ming_qi_mandarin", title: "鸳鸯阵·诸兵协同克倭破骑", family: .legionMethodical,
            eras: [.medieval, .gunpowder], cultureAffinities: ["chinese", "korean"],
            primaryDoctrine: .schwerpunktBreakthrough, preferredFormation: "phalanx", preferredFieldOrder: "normal",
            minPowerRatio: 0.75, maxPowerRatio: 1.60, openTerrainBias: 0.2, roughTerrainBias: 0.5, maritimeBias: 0.4,
            reserveRatioTarget: 0.22, siegeVsBypassBias: 0.25, concentrationOddsMult: 1.12,
            countersFamilies: [.sengokuShock, .asymmetricPartisan],
            historicalSummary: "盾牌、长枪、狼筅与火器严密配伍，步步稳扎稳打压缩敌浪战与游击空间，追求极高战损比。"
        ),

        // ============================================================
        // 二、日本战国与东亚海疆体系
        // ============================================================
        HistoricalPlaybook(
            id: "jp_okehazama_decap", title: "桶狭间·雷霆疾袭斩首本阵", family: .sengokuShock,
            eras: [.medieval, .gunpowder], cultureAffinities: ["japanese"],
            primaryDoctrine: .schwerpunktBreakthrough, preferredFormation: "wedge", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 0.55, maxPowerRatio: 1.35, openTerrainBias: 0.2, roughTerrainBias: 0.5, maritimeBias: 0.1,
            reserveRatioTarget: 0.14, siegeVsBypassBias: -0.65, concentrationOddsMult: 0.92,
            countersFamilies: [.legionMethodical, .napoleonicInterior],
            historicalSummary: "放弃全面布防，集结精锐死士借地形与天候掩护直刺敌主帅本阵与中枢咽喉，以小博大。"
        ),
        HistoricalPlaybook(
            id: "jp_kawanakajima_woodpecker", title: "啄木鸟·分兵驱赶渡口伏击", family: .sunTzuManeuver,
            eras: [.medieval, .gunpowder], cultureAffinities: ["japanese"],
            primaryDoctrine: .cannaeDoubleEnvelopment, preferredFormation: "crane", preferredFieldOrder: "normal",
            minPowerRatio: 0.85, maxPowerRatio: 1.55, openTerrainBias: 0.2, roughTerrainBias: 0.6, maritimeBias: -0.2,
            reserveRatioTarget: 0.24, siegeVsBypassBias: -0.35, concentrationOddsMult: 1.08,
            countersFamilies: [.fortressAttrition, .sengokuShock],
            historicalSummary: "别动队绕后敲山震虎逼敌弃险下山，本队于川津渡口以鹤翼阵严阵以待，半渡聚歼。"
        ),
        HistoricalPlaybook(
            id: "jp_uesugi_kuruma_wheel", title: "车悬阵·波次轮番突击碾压", family: .sengokuShock,
            eras: [.medieval, .gunpowder], cultureAffinities: ["japanese"],
            primaryDoctrine: .interiorLinesDefeatInDetail, preferredFormation: "wedge", preferredFieldOrder: "normal",
            minPowerRatio: 0.80, maxPowerRatio: 1.75, openTerrainBias: 0.5, roughTerrainBias: 0.2, maritimeBias: 0.0,
            reserveRatioTarget: 0.28, siegeVsBypassBias: 0.05, concentrationOddsMult: 1.04,
            countersFamilies: [.sunTzuManeuver, .fortressAttrition],
            historicalSummary: "主力按车轮般连续波次轮换冲锋，既保持高强度正面压力，又让疲惫部队及时退下回气。"
        ),
        HistoricalPlaybook(
            id: "jp_nagashino_palisade", title: "长篠·拒马火枪三段破骑", family: .fortressAttrition,
            eras: [.gunpowder, .medieval], cultureAffinities: ["japanese"],
            primaryDoctrine: .echelonRiverMountainDefense, preferredFormation: "phalanx", preferredFieldOrder: "entrench",
            minPowerRatio: 0.65, maxPowerRatio: 1.50, openTerrainBias: 0.2, roughTerrainBias: 0.5, maritimeBias: 0.0,
            reserveRatioTarget: 0.24, siegeVsBypassBias: 0.45, concentrationOddsMult: 1.20,
            countersFamilies: [.steppeFeignedRetreat, .sengokuShock],
            historicalSummary: "依川布设多重防马栅与火力纵深，以密集远程齐射彻底瓦解敌高速精锐骑兵突击。"
        ),
        HistoricalPlaybook(
            id: "kr_yi_turtle_strangle", title: "闲山鹤翼·断航绞杀海陆协同", family: .maritimeProjection,
            eras: [.medieval, .gunpowder], cultureAffinities: ["korean", "japanese", "chinese"],
            primaryDoctrine: .fabianLureAndCounterPocket, preferredFormation: "crane", preferredFieldOrder: "normal",
            minPowerRatio: 0.45, maxPowerRatio: 1.30, openTerrainBias: -0.1, roughTerrainBias: 0.4, maritimeBias: 0.95,
            reserveRatioTarget: 0.22, siegeVsBypassBias: -0.20, concentrationOddsMult: 1.15,
            countersFamilies: [.maritimeProjection, .sengokuShock],
            historicalSummary: "凭借主力战舰扼守海峡航道切断敌跨海运粮线，令登岸敌军补给枯竭后由陆上反攻聚歼。"
        ),
        HistoricalPlaybook(
            id: "vn_bachdang_guerrilla", title: "白藤江·坚壁清野诱敌反杀", family: .asymmetricPartisan,
            eras: [.antiquity, .medieval], cultureAffinities: ["vietnamese", "southeast_asian"],
            primaryDoctrine: .scorchedEarthAttrition, preferredFormation: "skirmish", preferredFieldOrder: "scorched",
            minPowerRatio: 0.25, maxPowerRatio: 0.95, openTerrainBias: -0.6, roughTerrainBias: 0.9, maritimeBias: 0.3,
            reserveRatioTarget: 0.26, siegeVsBypassBias: -0.55, concentrationOddsMult: 1.28,
            countersFamilies: [.legionMethodical, .napoleonicInterior, .steppeFeignedRetreat],
            historicalSummary: "主动放弃难以固守的平原都城并清野断粮，借丛林湿地与潮汐江口设伏，拖垮远征大军后全线反击。"
        ),

        // ============================================================
        // 三、草原游牧与中亚伊朗体系（蒙古 / 突厥 / 波斯 / 印度）
        // ============================================================
        HistoricalPlaybook(
            id: "mn_mangudai_feigned", title: "曼古歹·诈败诱敌反身合围", family: .steppeFeignedRetreat,
            eras: [.antiquity, .medieval], cultureAffinities: ["mongol", "turkic", "hungarian"],
            primaryDoctrine: .fabianLureAndCounterPocket, preferredFormation: "skirmish", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 0.65, maxPowerRatio: 1.85, openTerrainBias: 0.95, roughTerrainBias: -0.55, maritimeBias: -0.7,
            reserveRatioTarget: 0.22, siegeVsBypassBias: -0.80, concentrationOddsMult: 0.98,
            countersFamilies: [.legionMethodical, .sengokuShock],
            historicalSummary: "轻骑前锋接战即退引诱敌主力追击拉散阵型，待敌步骑脱节后两侧重装突骑合围歼灭。"
        ),
        HistoricalPlaybook(
            id: "mn_subutai_double_arc", title: "速不台·千里分进大钳合击", family: .steppeFeignedRetreat,
            eras: [.medieval], cultureAffinities: ["mongol", "turkic"],
            primaryDoctrine: .cannaeDoubleEnvelopment, preferredFormation: "wedge", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 0.90, maxPowerRatio: 2.50, openTerrainBias: 0.85, roughTerrainBias: -0.2, maritimeBias: -0.5,
            reserveRatioTarget: 0.18, siegeVsBypassBias: -0.30, concentrationOddsMult: 0.95,
            countersFamilies: [.napoleonicInterior, .legionMethodical, .fortressAttrition],
            historicalSummary: "多路万人队分进牵制敌邦诸侯，按严格时辰跨越千山同步会师决战地，包抄全歼。"
        ),
        HistoricalPlaybook(
            id: "mn_siege_engineer_corps", title: "回回炮·重械合围断援拔城", family: .legionMethodical,
            eras: [.medieval, .gunpowder], cultureAffinities: ["mongol", "turkic", "persian", "chinese"],
            primaryDoctrine: .schwerpunktBreakthrough, preferredFormation: "crane", preferredFieldOrder: "normal",
            minPowerRatio: 1.15, maxPowerRatio: 2.60, openTerrainBias: 0.3, roughTerrainBias: 0.1, maritimeBias: -0.3,
            reserveRatioTarget: 0.18, siegeVsBypassBias: 0.85, concentrationOddsMult: 1.15,
            countersFamilies: [.fortressAttrition],
            historicalSummary: "集中回回炮与工程攻城队猛轰坚城咽喉，另派轻骑扫清外围援军断绝里应外合之机。"
        ),
        HistoricalPlaybook(
            id: "pr_parthian_cataphract", title: "安息·弓骑消耗重甲终结", family: .steppeFeignedRetreat,
            eras: [.antiquity, .medieval], cultureAffinities: ["persian", "arab", "turkic"],
            primaryDoctrine: .fabianLureAndCounterPocket, preferredFormation: "skirmish", preferredFieldOrder: "normal",
            minPowerRatio: 0.70, maxPowerRatio: 1.65, openTerrainBias: 0.85, roughTerrainBias: -0.3, maritimeBias: -0.4,
            reserveRatioTarget: 0.24, siegeVsBypassBias: -0.50, concentrationOddsMult: 1.06,
            countersFamilies: [.legionMethodical],
            historicalSummary: "在荒漠平畴以弓骑回马箭持续消耗敌重装方阵补给与士气，再由具装铁骑雷霆冲垮。"
        ),
        HistoricalPlaybook(
            id: "ar_khalid_desert_lightning", title: "神剑·穿沙奇袭内线连破", family: .napoleonicInterior,
            eras: [.medieval], cultureAffinities: ["arab", "egyptian", "persian"],
            primaryDoctrine: .interiorLinesDefeatInDetail, preferredFormation: "wedge", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 0.65, maxPowerRatio: 1.75, openTerrainBias: 0.75, roughTerrainBias: 0.1, maritimeBias: 0.0,
            reserveRatioTarget: 0.18, siegeVsBypassBias: -0.55, concentrationOddsMult: 0.94,
            countersFamilies: [.legionMethodical, .fortressAttrition],
            historicalSummary: "善借荒漠边缘高速行军绕过正面重兵，在多路强敌合流前于内线连续各各击破。"
        ),
        HistoricalPlaybook(
            id: "in_maurya_elephant_anvil", title: "四兵战象·重阵碾压破防", family: .legionMethodical,
            eras: [.antiquity, .medieval], cultureAffinities: ["indian", "southeast_asian"],
            primaryDoctrine: .schwerpunktBreakthrough, preferredFormation: "crane", preferredFieldOrder: "normal",
            minPowerRatio: 1.00, maxPowerRatio: 2.30, openTerrainBias: 0.4, roughTerrainBias: 0.2, maritimeBias: 0.0,
            reserveRatioTarget: 0.20, siegeVsBypassBias: 0.45, concentrationOddsMult: 1.08,
            countersFamilies: [.sengokuShock, .fortressAttrition],
            historicalSummary: "战象、重步、弓手与战车四兵齐进，正面强行碾碎敌军防线与城门工事。"
        ),

        // ============================================================
        // 四、地中海古典与拜占庭 / 维京 / 斯拉夫体系
        // ============================================================
        HistoricalPlaybook(
            id: "rm_cannae_double_envelop", title: "坎尼·弹性中阵双翼铁钳", family: .sunTzuManeuver,
            eras: [.antiquity], cultureAffinities: ["roman", "greek", "italian", "spanish", "universal"],
            primaryDoctrine: .cannaeDoubleEnvelopment, preferredFormation: "crane", preferredFieldOrder: "normal",
            minPowerRatio: 0.75, maxPowerRatio: 1.70, openTerrainBias: 0.8, roughTerrainBias: -0.2, maritimeBias: 0.0,
            reserveRatioTarget: 0.18, siegeVsBypassBias: -0.40, concentrationOddsMult: 1.04,
            countersFamilies: [.legionMethodical, .sengokuShock],
            historicalSummary: "中路柔性后缩诱敌重装挤入袋底，两翼精锐步骑扫清敌侧后合拢封口，创造完美歼灭战。"
        ),
        HistoricalPlaybook(
            id: "rm_marian_legion_advance", title: "罗马军团·筑垒推进步步为营", family: .legionMethodical,
            eras: [.antiquity], cultureAffinities: ["roman", "italian", "greek"],
            primaryDoctrine: .schwerpunktBreakthrough, preferredFormation: "phalanx", preferredFieldOrder: "entrench",
            minPowerRatio: 0.90, maxPowerRatio: 2.40, openTerrainBias: 0.4, roughTerrainBias: 0.3, maritimeBias: 0.2,
            reserveRatioTarget: 0.24, siegeVsBypassBias: 0.65, concentrationOddsMult: 1.14,
            countersFamilies: [.sengokuShock, .asymmetricPartisan],
            historicalSummary: "每日行军即扎深沟高垒野战营盘，辅以三列阵梯次轮换与工程围城，令敌无隙可乘。"
        ),
        HistoricalPlaybook(
            id: "rm_fabian_delay_shield", title: "费边盾牌·避战断粮拖垮强敌", family: .fortressAttrition,
            eras: [.antiquity, .medieval], cultureAffinities: ["roman", "italian", "greek", "universal"],
            primaryDoctrine: .fabianLureAndCounterPocket, preferredFormation: "skirmish", preferredFieldOrder: "entrench",
            minPowerRatio: 0.40, maxPowerRatio: 1.05, openTerrainBias: -0.3, roughTerrainBias: 0.75, maritimeBias: 0.1,
            reserveRatioTarget: 0.28, siegeVsBypassBias: -0.30, concentrationOddsMult: 1.26,
            countersFamilies: [.sengokuShock, .napoleonicInterior, .blitzkriegPincer],
            historicalSummary: "绝不在敌锋最盛时打决战，依山地高地尾随袭扰敌粮道并收复空城，耗尽敌锐后一举反扑。"
        ),
        HistoricalPlaybook(
            id: "gr_alexander_hammer_anvil", title: "马其顿·方阵铁砧伙伴骑锤", family: .sunTzuManeuver,
            eras: [.antiquity], cultureAffinities: ["greek", "roman"],
            primaryDoctrine: .cannaeDoubleEnvelopment, preferredFormation: "wedge", preferredFieldOrder: "normal",
            minPowerRatio: 0.85, maxPowerRatio: 2.20, openTerrainBias: 0.75, roughTerrainBias: -0.25, maritimeBias: 0.1,
            reserveRatioTarget: 0.18, siegeVsBypassBias: 0.15, concentrationOddsMult: 1.00,
            countersFamilies: [.legionMethodical, .fortressAttrition],
            historicalSummary: "长矛方阵居中如铁砧牢牢钉住敌阵正面，精锐重骑斜行刺入敌阵结合部后反身砸碎中枢。"
        ),
        HistoricalPlaybook(
            id: "byz_theme_shadow_war", title: "拜占庭军区·山口影战消耗", family: .fortressAttrition,
            eras: [.medieval], cultureAffinities: ["greek", "roman", "slavic", "hungarian"],
            primaryDoctrine: .echelonRiverMountainDefense, preferredFormation: "skirmish", preferredFieldOrder: "scorched",
            minPowerRatio: 0.35, maxPowerRatio: 1.10, openTerrainBias: -0.4, roughTerrainBias: 0.85, maritimeBias: 0.3,
            reserveRatioTarget: 0.26, siegeVsBypassBias: -0.35, concentrationOddsMult: 1.22,
            countersFamilies: [.steppeFeignedRetreat, .legionMethodical],
            historicalSummary: "遵《战略学》坚壁保民，放敌入境后卡死归途山口与粮道，在敌满载而归时伏击收复失地。"
        ),
        HistoricalPlaybook(
            id: "no_viking_coastal_raid", title: "诺斯长船·沿海闪电劫港", family: .maritimeProjection,
            eras: [.medieval], cultureAffinities: ["norse", "english", "dutch"],
            primaryDoctrine: .deepGuerrillaRaiding, preferredFormation: "skirmish", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 0.45, maxPowerRatio: 1.45, openTerrainBias: 0.1, roughTerrainBias: 0.1, maritimeBias: 0.95,
            reserveRatioTarget: 0.16, siegeVsBypassBias: -0.60, concentrationOddsMult: 0.94,
            countersFamilies: [.fortressAttrition, .legionMethodical],
            historicalSummary: "依托制海与航速避开敌陆路重兵，多点突袭防守空虚的沿海商港与岛屿建立前进据点。"
        ),

        // ============================================================
        // 五、中古欧陆骑士、长弓、翼骑兵与罗斯冬防体系
        // ============================================================
        HistoricalPlaybook(
            id: "en_agincourt_longbow", title: "阿金库尔·泥泞窄地长弓拒骑", family: .fortressAttrition,
            eras: [.medieval], cultureAffinities: ["english", "scottish", "welsh"],
            primaryDoctrine: .echelonRiverMountainDefense, preferredFormation: "phalanx", preferredFieldOrder: "entrench",
            minPowerRatio: 0.45, maxPowerRatio: 1.20, openTerrainBias: -0.3, roughTerrainBias: 0.85, maritimeBias: 0.3,
            reserveRatioTarget: 0.24, siegeVsBypassBias: 0.10, concentrationOddsMult: 1.20,
            countersFamilies: [.sengokuShock, .steppeFeignedRetreat],
            historicalSummary: "择林地湿地窄正面设防，以高密度远程火力迎头痛击盲目冲锋的重装骑士团。"
        ),
        HistoricalPlaybook(
            id: "fr_gendarmes_lance", title: "法兰西重骑·雷霆正面破阵", family: .sengokuShock,
            eras: [.medieval], cultureAffinities: ["french", "german", "italian"],
            primaryDoctrine: .schwerpunktBreakthrough, preferredFormation: "wedge", preferredFieldOrder: "normal",
            minPowerRatio: 1.05, maxPowerRatio: 2.30, openTerrainBias: 0.8, roughTerrainBias: -0.45, maritimeBias: -0.2,
            reserveRatioTarget: 0.18, siegeVsBypassBias: 0.20, concentrationOddsMult: 0.98,
            countersFamilies: [.asymmetricPartisan, .napoleonicInterior],
            historicalSummary: "集结精锐板甲骑士与重步主力在平畴正面发起决定性突击，迅速瓦解敌野战主力。"
        ),
        HistoricalPlaybook(
            id: "pl_winged_hussar_relief", title: "翼骑兵·高地雷霆解围冲锋", family: .sengokuShock,
            eras: [.medieval, .gunpowder], cultureAffinities: ["polish", "hungarian", "slavic"],
            primaryDoctrine: .cannaeDoubleEnvelopment, preferredFormation: "wedge", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 0.80, maxPowerRatio: 1.90, openTerrainBias: 0.85, roughTerrainBias: -0.25, maritimeBias: -0.4,
            reserveRatioTarget: 0.22, siegeVsBypassBias: -0.35, concentrationOddsMult: 0.96,
            countersFamilies: [.fortressAttrition, .legionMethodical],
            historicalSummary: "如维也纳解围之战般保留高速精锐骑兵集群，趁敌围城拉长或侧翼暴露时发起雷霆总攻。"
        ),
        HistoricalPlaybook(
            id: "ru_general_winter_scorch", title: "罗斯冬将军·纵深清野反攻", family: .asymmetricPartisan,
            eras: [.medieval, .gunpowder], cultureAffinities: ["slavic"],
            primaryDoctrine: .scorchedEarthAttrition, preferredFormation: "skirmish", preferredFieldOrder: "scorched",
            minPowerRatio: 0.35, maxPowerRatio: 1.15, openTerrainBias: 0.3, roughTerrainBias: 0.5, maritimeBias: -0.3,
            reserveRatioTarget: 0.30, siegeVsBypassBias: -0.40, concentrationOddsMult: 1.24,
            countersFamilies: [.napoleonicInterior, .blitzkriegPincer, .sengokuShock],
            historicalSummary: "以辽阔国土空间换取时间，清野拉长敌补给线，待严冬冻饿耗尽敌锋时发动大规模反攻。"
        ),
        HistoricalPlaybook(
            id: "es_tercio_pike_shot", title: "西班牙大方阵·步枪炮协同稳推", family: .legionMethodical,
            eras: [.medieval, .gunpowder], cultureAffinities: ["spanish", "portuguese", "german", "italian"],
            primaryDoctrine: .schwerpunktBreakthrough, preferredFormation: "phalanx", preferredFieldOrder: "normal",
            minPowerRatio: 0.85, maxPowerRatio: 2.10, openTerrainBias: 0.4, roughTerrainBias: 0.2, maritimeBias: 0.4,
            reserveRatioTarget: 0.22, siegeVsBypassBias: 0.55, concentrationOddsMult: 1.14,
            countersFamilies: [.steppeFeignedRetreat, .sengokuShock],
            historicalSummary: "长矛大方阵与火绳枪手互为掩护，抗骑极强、围城稳健，辅以舰队跨海投送远征。"
        ),
        HistoricalPlaybook(
            id: "ot_janissary_bombard", title: "奥斯曼大炮·星罗围城强破名城", family: .legionMethodical,
            eras: [.medieval, .gunpowder], cultureAffinities: ["turkic", "arab", "persian"],
            primaryDoctrine: .schwerpunktBreakthrough, preferredFormation: "crane", preferredFieldOrder: "normal",
            minPowerRatio: 1.10, maxPowerRatio: 2.50, openTerrainBias: 0.4, roughTerrainBias: 0.1, maritimeBias: 0.3,
            reserveRatioTarget: 0.20, siegeVsBypassBias: 0.90, concentrationOddsMult: 1.12,
            countersFamilies: [.fortressAttrition],
            historicalSummary: "巨型攻城炮集群集中轰开坚固城垣，精锐近卫步兵突入决口，同时海陆封锁断绝敌城外援。"
        ),
        HistoricalPlaybook(
            id: "de_teutonic_wedge", title: "条顿铁楔·重装破冰突击", family: .sengokuShock,
            eras: [.medieval], cultureAffinities: ["german", "norse", "polish"],
            primaryDoctrine: .schwerpunktBreakthrough, preferredFormation: "wedge", preferredFieldOrder: "normal",
            minPowerRatio: 0.95, maxPowerRatio: 2.00, openTerrainBias: 0.55, roughTerrainBias: -0.2, maritimeBias: 0.2,
            reserveRatioTarget: 0.20, siegeVsBypassBias: 0.30, concentrationOddsMult: 1.04,
            countersFamilies: [.asymmetricPartisan, .sunTzuManeuver],
            historicalSummary: "以极厚重的楔形重甲阵型劈开敌中军防线，分割两翼逐一碾碎。"
        ),
        HistoricalPlaybook(
            id: "nl_waterline_bastion", title: "低地星堡水线·借水拒敌海贸持久", family: .fortressAttrition,
            eras: [.medieval, .gunpowder], cultureAffinities: ["dutch", "italian", "portuguese"],
            primaryDoctrine: .echelonRiverMountainDefense, preferredFormation: "phalanx", preferredFieldOrder: "entrench",
            minPowerRatio: 0.35, maxPowerRatio: 1.15, openTerrainBias: -0.4, roughTerrainBias: 0.7, maritimeBias: 0.85,
            reserveRatioTarget: 0.26, siegeVsBypassBias: 0.45, concentrationOddsMult: 1.26,
            countersFamilies: [.legionMethodical, .sengokuShock],
            historicalSummary: "依托河网、湿地与星形要塞死守本土门户，同时靠强大舰队封锁敌港以商养战拖垮陆权强敌。"
        ),
        HistoricalPlaybook(
            id: "univ_ancient_counter_siege", title: "古法解围·集结优势同步反扑", family: .sunTzuManeuver,
            eras: [.antiquity, .medieval], cultureAffinities: ["universal"],
            primaryDoctrine: .interiorLinesDefeatInDetail, preferredFormation: "wedge", preferredFieldOrder: "normal",
            minPowerRatio: 0.75, maxPowerRatio: 1.75, openTerrainBias: 0.3, roughTerrainBias: 0.3, maritimeBias: 0.1,
            reserveRatioTarget: 0.24, siegeVsBypassBias: 0.00, concentrationOddsMult: 1.18,
            countersFamilies: [.sengokuShock, .fortressAttrition],
            historicalSummary: "严禁零散援军逐次送死，必于邻州汇聚优势兵力后同步进军解围或发起反攻围城。"
        ),
        HistoricalPlaybook(
            id: "univ_medieval_border_march", title: "边镇节度·梯次换防稳固疆界", family: .legionMethodical,
            eras: [.antiquity, .medieval], cultureAffinities: ["universal"],
            primaryDoctrine: .echelonRiverMountainDefense, preferredFormation: "phalanx", preferredFieldOrder: "entrench",
            minPowerRatio: 0.55, maxPowerRatio: 1.35, openTerrainBias: 0.1, roughTerrainBias: 0.4, maritimeBias: 0.0,
            reserveRatioTarget: 0.25, siegeVsBypassBias: 0.20, concentrationOddsMult: 1.20,
            countersFamilies: [.steppeFeignedRetreat, .asymmetricPartisan],
            historicalSummary: "边镇设重兵与要塞锁匙，新占州郡必派巩固警戒军护航至城防稳固，杜绝反复拉锯失地。"
        )
    ]
}
