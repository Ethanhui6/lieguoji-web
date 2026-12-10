import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 22C：火药、拿破仑、一战、二战与现代 36 套战役兵法剧本总库（Gunpowder to Modern Playbooks）。
/// 完整覆盖近现代经典战争艺术：拿破仑中央位置与大军团纵深、普鲁士斜行阵与施里芬/闪击战、苏俄大纵深战役与反攻合围、
/// 华夏抗战天炉与持久游击、太平洋跳岛海空决战、马奇诺/曼纳海姆纵深要塞、冷战空地一体战与现代多域精确斩首！
extension HistoricalCampaignPlaybooksAI {

    public static let gunpowderAndModernPlaybooks: [HistoricalPlaybook] = [
        // ============================================================
        // 一、火药与拿破仑时代经典战法（1600–1870）
        // ============================================================
        HistoricalPlaybook(
            id: "fr_napoleon_central_pos", title: "拿破仑·中央位置内线连破", family: .napoleonicInterior,
            eras: [.gunpowder], cultureAffinities: ["french", "italian", "polish", "universal"],
            primaryDoctrine: .interiorLinesDefeatInDetail, preferredFormation: "wedge", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 0.75, maxPowerRatio: 1.90, openTerrainBias: 0.55, roughTerrainBias: 0.1, maritimeBias: -0.2,
            reserveRatioTarget: 0.22, siegeVsBypassBias: -0.45, concentrationOddsMult: 0.96,
            countersFamilies: [.legionMethodical, .deepBattleEchelon],
            historicalSummary: "抢占敌多路联军结合部中央位置，留偏师牵制一翼，集中绝对主力与大炮群急行各各击破。"
        ),
        HistoricalPlaybook(
            id: "fr_austerlitz_baited_flank", title: "奥斯特里茨·示弱诱翼腰斩高地", family: .napoleonicInterior,
            eras: [.gunpowder], cultureAffinities: ["french", "universal"],
            primaryDoctrine: .fabianLureAndCounterPocket, preferredFormation: "wedge", preferredFieldOrder: "normal",
            minPowerRatio: 0.75, maxPowerRatio: 1.55, openTerrainBias: 0.50, roughTerrainBias: 0.25, maritimeBias: -0.2,
            reserveRatioTarget: 0.28, siegeVsBypassBias: -0.35, concentrationOddsMult: 1.02,
            countersFamilies: [.sengokuShock, .legionMethodical],
            historicalSummary: "刻意示弱一翼诱敌抽空中央高地来包抄，随即投入满编近卫总预备队劈开敌中军并反卷两翼。"
        ),
        HistoricalPlaybook(
            id: "pr_frederick_oblique", title: "洛伊滕·斜行阵集中破一翼", family: .napoleonicInterior,
            eras: [.gunpowder], cultureAffinities: ["german", "polish", "norse"],
            primaryDoctrine: .feintAndMainAxisSurprise, preferredFormation: "wedge", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 0.55, maxPowerRatio: 1.45, openTerrainBias: 0.70, roughTerrainBias: -0.15, maritimeBias: -0.2,
            reserveRatioTarget: 0.18, siegeVsBypassBias: -0.30, concentrationOddsMult: 0.98,
            countersFamilies: [.legionMethodical, .fortressAttrition],
            historicalSummary: "拒止次要翼侧避免全面接触，将全军精锐与炮兵高度集中在敌最脆弱的外翼以局部三倍优势横卷全线。"
        ),
        HistoricalPlaybook(
            id: "pr_moltke_kesselschlacht", title: "色当·分进合击大口径包围战", family: .blitzkriegPincer,
            eras: [.gunpowder, .ww1], cultureAffinities: ["german"],
            primaryDoctrine: .cannaeDoubleEnvelopment, preferredFormation: "crane", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 0.95, maxPowerRatio: 2.30, openTerrainBias: 0.65, roughTerrainBias: 0.0, maritimeBias: -0.2,
            reserveRatioTarget: 0.20, siegeVsBypassBias: -0.25, concentrationOddsMult: 1.04,
            countersFamilies: [.fortressAttrition, .napoleonicInterior],
            historicalSummary: "各集团军沿铁路网分道疾进，在决战战区外翼合拢封死退路，辅以后装重炮火力网逼降大股敌军。"
        ),
        HistoricalPlaybook(
            id: "en_nelson_blockade_amphib", title: "特拉法加·远洋封锁与半岛登陆", family: .maritimeProjection,
            eras: [.gunpowder], cultureAffinities: ["english", "dutch", "portuguese", "spanish"],
            primaryDoctrine: .feintAndMainAxisSurprise, preferredFormation: "phalanx", preferredFieldOrder: "normal",
            minPowerRatio: 0.70, maxPowerRatio: 2.00, openTerrainBias: 0.1, roughTerrainBias: 0.2, maritimeBias: 1.00,
            reserveRatioTarget: 0.22, siegeVsBypassBias: 0.15, concentrationOddsMult: 1.12,
            countersFamilies: [.napoleonicInterior, .fortressAttrition],
            historicalSummary: "以绝对制海权死死封锁大陆敌国全部港口窒息其财源，再择沿海软肋登陆开辟第二战场拖垮对手。"
        ),
        HistoricalPlaybook(
            id: "en_wellington_reverse_slope", title: "托雷斯韦德拉斯·反斜面要塞消耗", family: .fortressAttrition,
            eras: [.gunpowder], cultureAffinities: ["english", "portuguese", "spanish"],
            primaryDoctrine: .echelonRiverMountainDefense, preferredFormation: "phalanx", preferredFieldOrder: "entrench",
            minPowerRatio: 0.45, maxPowerRatio: 1.25, openTerrainBias: -0.2, roughTerrainBias: 0.75, maritimeBias: 0.75,
            reserveRatioTarget: 0.26, siegeVsBypassBias: 0.35, concentrationOddsMult: 1.22,
            countersFamilies: [.napoleonicInterior, .sengokuShock],
            historicalSummary: "背靠海港补给线构筑多重星堡与山地反斜面防线，辅以焦土清野耗尽法式急行军粮草后再转入反攻。"
        ),
        HistoricalPlaybook(
            id: "ru_kutuzov_borodino_scorch", title: "库图佐夫·坚壁深退冬季追歼", family: .asymmetricPartisan,
            eras: [.gunpowder], cultureAffinities: ["slavic"],
            primaryDoctrine: .scorchedEarthAttrition, preferredFormation: "skirmish", preferredFieldOrder: "scorched",
            minPowerRatio: 0.45, maxPowerRatio: 1.25, openTerrainBias: 0.35, roughTerrainBias: 0.45, maritimeBias: -0.4,
            reserveRatioTarget: 0.30, siegeVsBypassBias: -0.50, concentrationOddsMult: 1.20,
            countersFamilies: [.napoleonicInterior, .blitzkriegPincer],
            historicalSummary: "保存野战主力完整胜于死守一城，沿途焦土与哥萨克游击不断割裂敌补给线，严冬降临后全线反扑。"
        ),
        HistoricalPlaybook(
            id: "cn_qing_banner_pincer", title: "八旗铁骑·合围破关长驱定鼎", family: .steppeFeignedRetreat,
            eras: [.gunpowder], cultureAffinities: ["chinese", "mongol", "turkic"],
            primaryDoctrine: .cannaeDoubleEnvelopment, preferredFormation: "wedge", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 0.90, maxPowerRatio: 2.30, openTerrainBias: 0.75, roughTerrainBias: -0.1, maritimeBias: -0.3,
            reserveRatioTarget: 0.20, siegeVsBypassBias: 0.20, concentrationOddsMult: 1.02,
            countersFamilies: [.fortressAttrition, .legionMethodical],
            historicalSummary: "红衣大炮轰破关城防线，精锐铁骑两翼包抄切断援军，顺势快速招抚巩固新占州郡。"
        ),
        HistoricalPlaybook(
            id: "cn_xiang_steady_trench", title: "结硬寨打呆仗·稳扎掘壕困城", family: .legionMethodical,
            eras: [.gunpowder], cultureAffinities: ["chinese"],
            primaryDoctrine: .schwerpunktBreakthrough, preferredFormation: "phalanx", preferredFieldOrder: "entrench",
            minPowerRatio: 0.85, maxPowerRatio: 2.00, openTerrainBias: 0.2, roughTerrainBias: 0.45, maritimeBias: 0.2,
            reserveRatioTarget: 0.26, siegeVsBypassBias: 0.75, concentrationOddsMult: 1.28,
            countersFamilies: [.asymmetricPartisan, .sengokuShock],
            historicalSummary: "绝不贪功轻进、杜绝反复拉锯！逐城构筑严密围壕与水师封锁断粮，先立于不败之地再稳吃重镇。"
        ),
        HistoricalPlaybook(
            id: "es_peninsula_guerrilla", title: "半岛人民游击·处处袭扰断供", family: .asymmetricPartisan,
            eras: [.gunpowder], cultureAffinities: ["spanish", "portuguese", "vietnamese"],
            primaryDoctrine: .deepGuerrillaRaiding, preferredFormation: "skirmish", preferredFieldOrder: "scorched",
            minPowerRatio: 0.25, maxPowerRatio: 0.90, openTerrainBias: -0.4, roughTerrainBias: 0.85, maritimeBias: 0.2,
            reserveRatioTarget: 0.22, siegeVsBypassBias: -0.75, concentrationOddsMult: 1.18,
            countersFamilies: [.napoleonicInterior, .legionMethodical],
            historicalSummary: "化整为零专打敌补给车队、通信站与巩固期弱守小城，令占领军首尾难顾陷入消耗泥潭。"
        ),

        // ============================================================
        // 二、第一次世界大战战役兵法（1914–1918）
        // ============================================================
        HistoricalPlaybook(
            id: "ww1_schlieffen_right_hook", title: "施里芬·巨型右翼外钩包抄", family: .blitzkriegPincer,
            eras: [.ww1], cultureAffinities: ["german"],
            primaryDoctrine: .feintAndMainAxisSurprise, preferredFormation: "wedge", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 0.95, maxPowerRatio: 2.10, openTerrainBias: 0.65, roughTerrainBias: -0.2, maritimeBias: -0.2,
            reserveRatioTarget: 0.16, siegeVsBypassBias: -0.55, concentrationOddsMult: 1.04,
            countersFamilies: [.fortressAttrition, .legionMethodical],
            historicalSummary: "以左翼偏师牵制敌正面重垒，集中重兵于右翼走廊高速卷击敌军侧后并合围敌都城。"
        ),
        HistoricalPlaybook(
            id: "ww1_tannenberg_interior", title: "坦能堡·铁路内线合围东线", family: .napoleonicInterior,
            eras: [.ww1], cultureAffinities: ["german", "hungarian", "polish"],
            primaryDoctrine: .interiorLinesDefeatInDetail, preferredFormation: "crane", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 0.65, maxPowerRatio: 1.45, openTerrainBias: 0.45, roughTerrainBias: 0.2, maritimeBias: -0.3,
            reserveRatioTarget: 0.20, siegeVsBypassBias: -0.45, concentrationOddsMult: 1.06,
            countersFamilies: [.deepBattleEchelon, .legionMethodical],
            historicalSummary: "依托内线铁路网在敌两路大军尚未汇合前，极速抽调兵力合围并全歼其中孤立一路。"
        ),
        HistoricalPlaybook(
            id: "ww1_verdun_elastic_defense", title: "纵深弹性堑壕·炮火绞肉消耗", family: .fortressAttrition,
            eras: [.ww1], cultureAffinities: ["french", "german", "italian", "english"],
            primaryDoctrine: .echelonRiverMountainDefense, preferredFormation: "phalanx", preferredFieldOrder: "entrench",
            minPowerRatio: 0.55, maxPowerRatio: 1.35, openTerrainBias: -0.2, roughTerrainBias: 0.65, maritimeBias: 0.0,
            reserveRatioTarget: 0.30, siegeVsBypassBias: 0.60, concentrationOddsMult: 1.36,
            countersFamilies: [.sengokuShock, .napoleonicInterior],
            historicalSummary: "构筑三道深壕与反击预备带，高频轮换前线师团保持满编士气，以密集重炮持续放血敌进攻集群。"
        ),
        HistoricalPlaybook(
            id: "ww1_brusilov_wide_shock", title: "布鲁西洛夫·宽正面多点突击", family: .deepBattleEchelon,
            eras: [.ww1], cultureAffinities: ["slavic", "universal"],
            primaryDoctrine: .schwerpunktBreakthrough, preferredFormation: "crane", preferredFieldOrder: "normal",
            minPowerRatio: 0.90, maxPowerRatio: 2.10, openTerrainBias: 0.55, roughTerrainBias: 0.1, maritimeBias: -0.3,
            reserveRatioTarget: 0.22, siegeVsBypassBias: 0.30, concentrationOddsMult: 1.14,
            countersFamilies: [.fortressAttrition],
            historicalSummary: "短促精准炮火准备后在宽大正面多点同时发起突击，令敌战略预备队无从判断真主攻点而被撕裂。"
        ),
        HistoricalPlaybook(
            id: "ww1_hutier_stormtrooper", title: "暴风突击队·渗透绕点破壕", family: .blitzkriegPincer,
            eras: [.ww1], cultureAffinities: ["german", "italian", "french"],
            primaryDoctrine: .schwerpunktBreakthrough, preferredFormation: "wedge", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 0.95, maxPowerRatio: 1.90, openTerrainBias: 0.45, roughTerrainBias: 0.15, maritimeBias: -0.1,
            reserveRatioTarget: 0.20, siegeVsBypassBias: -0.50, concentrationOddsMult: 1.08,
            countersFamilies: [.fortressAttrition, .legionMethodical],
            historicalSummary: "精锐突击集群避开坚固堡垒正面，沿薄弱结合部快速渗透敌炮兵与指挥后方，交由二梯队清扫孤垒。"
        ),
        HistoricalPlaybook(
            id: "ww1_hundred_days_combined", title: "百日攻势·坦步炮空联合平推", family: .deepBattleEchelon,
            eras: [.ww1], cultureAffinities: ["english", "french", "american"],
            primaryDoctrine: .schwerpunktBreakthrough, preferredFormation: "crane", preferredFieldOrder: "normal",
            minPowerRatio: 1.15, maxPowerRatio: 2.80, openTerrainBias: 0.50, roughTerrainBias: 0.0, maritimeBias: 0.3,
            reserveRatioTarget: 0.22, siegeVsBypassBias: 0.45, concentrationOddsMult: 1.12,
            countersFamilies: [.fortressAttrition, .napoleonicInterior],
            historicalSummary: "装甲、重炮徐进弹幕与空中支援紧密协同，攻势受阻即迅速转轴另辟新点，连续不断击穿敌防线。"
        ),
        HistoricalPlaybook(
            id: "ww1_gallipoli_sea_blockade", title: "海峡远洋封锁·扼杀敌海运命脉", family: .maritimeProjection,
            eras: [.ww1], cultureAffinities: ["english", "japanese", "american", "french"],
            primaryDoctrine: .feintAndMainAxisSurprise, preferredFormation: "phalanx", preferredFieldOrder: "normal",
            minPowerRatio: 0.85, maxPowerRatio: 2.40, openTerrainBias: 0.0, roughTerrainBias: 0.1, maritimeBias: 1.00,
            reserveRatioTarget: 0.22, siegeVsBypassBias: 0.20, concentrationOddsMult: 1.18,
            countersFamilies: [.fortressAttrition, .deepBattleEchelon],
            historicalSummary: "以远洋主力舰队锁死关键海峡与敌商港，切断战略物资与海外补给，并配合登陆部队夺取海咽喉。"
        ),

        // ============================================================
        // 三、第二次世界大战巅峰机械化战役兵法（1937–1945）
        // ============================================================
        HistoricalPlaybook(
            id: "ww2_sichelschnitt_blitz", title: "镰刀收割·装甲集群穿林合围", family: .blitzkriegPincer,
            eras: [.ww2], cultureAffinities: ["german"],
            primaryDoctrine: .cannaeDoubleEnvelopment, preferredFormation: "wedge", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 0.85, maxPowerRatio: 2.30, openTerrainBias: 0.70, roughTerrainBias: 0.1, maritimeBias: 0.0,
            reserveRatioTarget: 0.18, siegeVsBypassBias: -0.75, concentrationOddsMult: 0.96,
            countersFamilies: [.fortressAttrition, .legionMethodical],
            historicalSummary: "绕开敌重兵要塞线，在空军俯冲密接支援掩护下，装甲矛头撕开薄弱翼侧直插敌后海岸封闭巨型口袋！"
        ),
        HistoricalPlaybook(
            id: "ww2_barbarossa_cauldrons", title: "多路装甲大钳·连续合围歼灭", family: .blitzkriegPincer,
            eras: [.ww2], cultureAffinities: ["german", "italian", "hungarian"],
            primaryDoctrine: .cannaeDoubleEnvelopment, preferredFormation: "wedge", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 1.05, maxPowerRatio: 2.60, openTerrainBias: 0.85, roughTerrainBias: -0.25, maritimeBias: -0.3,
            reserveRatioTarget: 0.18, siegeVsBypassBias: -0.60, concentrationOddsMult: 0.94,
            countersFamilies: [.legionMethodical, .fortressAttrition],
            historicalSummary: "两个装甲集群同步从两翼穿插会师，将敌大股前沿野战军封成断供饺子，步兵集群紧随合围肃清。"
        ),
        HistoricalPlaybook(
            id: "ww2_manstein_backhand_blow", title: "反手一击·诱敌拉长侧翼反包", family: .napoleonicInterior,
            eras: [.ww2], cultureAffinities: ["german", "universal"],
            primaryDoctrine: .fabianLureAndCounterPocket, preferredFormation: "wedge", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 0.55, maxPowerRatio: 1.25, openTerrainBias: 0.65, roughTerrainBias: 0.1, maritimeBias: -0.2,
            reserveRatioTarget: 0.28, siegeVsBypassBias: -0.65, concentrationOddsMult: 1.06,
            countersFamilies: [.deepBattleEchelon, .blitzkriegPincer],
            historicalSummary: "在劣势防线上主动弹性后撤，诱使追击敌装甲前锋脱节断油，随即以预备装甲师狠劈其暴露侧翼反包歼灭！"
        ),
        HistoricalPlaybook(
            id: "ww2_uranus_stalingrad", title: "天王星·死守牵制两翼反攻封袋", family: .deepBattleEchelon,
            eras: [.ww2], cultureAffinities: ["slavic"],
            primaryDoctrine: .cannaeDoubleEnvelopment, preferredFormation: "crane", preferredFieldOrder: "normal",
            minPowerRatio: 0.85, maxPowerRatio: 2.20, openTerrainBias: 0.60, roughTerrainBias: 0.25, maritimeBias: -0.3,
            reserveRatioTarget: 0.26, siegeVsBypassBias: -0.45, concentrationOddsMult: 1.08,
            countersFamilies: [.blitzkriegPincer],
            historicalSummary: "中路以钢铁意志死守要城吸干敌主力与预备队，同时于南北两翼秘密集结重兵重炮，一举击穿敌弱翼完成大合围！"
        ),
        HistoricalPlaybook(
            id: "ww2_bagration_deep_battle", title: "巴格拉季昂·大纵深连续突击", family: .deepBattleEchelon,
            eras: [.ww2], cultureAffinities: ["slavic", "chinese"],
            primaryDoctrine: .schwerpunktBreakthrough, preferredFormation: "crane", preferredFieldOrder: "normal",
            minPowerRatio: 1.15, maxPowerRatio: 3.00, openTerrainBias: 0.75, roughTerrainBias: 0.0, maritimeBias: -0.2,
            reserveRatioTarget: 0.24, siegeVsBypassBias: -0.30, concentrationOddsMult: 1.05,
            countersFamilies: [.blitzkriegPincer, .fortressAttrition],
            historicalSummary: "实施严格战略欺骗迷惑敌情，以压倒性重炮与空军同步撕开多处防线，机械化预备队投入纵深连续合围！"
        ),
        HistoricalPlaybook(
            id: "ww2_kursk_defense_counter", title: "库尔斯克·三道纵深反坦后发制人", family: .fortressAttrition,
            eras: [.ww2], cultureAffinities: ["slavic", "universal"],
            primaryDoctrine: .echelonRiverMountainDefense, preferredFormation: "phalanx", preferredFieldOrder: "entrench",
            minPowerRatio: 0.70, maxPowerRatio: 1.60, openTerrainBias: 0.35, roughTerrainBias: 0.45, maritimeBias: -0.3,
            reserveRatioTarget: 0.30, siegeVsBypassBias: 0.15, concentrationOddsMult: 1.18,
            countersFamilies: [.blitzkriegPincer, .sengokuShock],
            historicalSummary: "在敌必然主攻的突出部构筑三道严密反装甲纵深防线，保留完整草原方面军总预备队，待敌铁甲耗竭后立刻全线大反攻！"
        ),
        HistoricalPlaybook(
            id: "ww2_cn_tianlu_magnetic", title: "天炉磁铁战法·后退决战反合围", family: .asymmetricPartisan,
            eras: [.ww2], cultureAffinities: ["chinese"],
            primaryDoctrine: .fabianLureAndCounterPocket, preferredFormation: "skirmish", preferredFieldOrder: "scorched",
            minPowerRatio: 0.30, maxPowerRatio: 1.10, openTerrainBias: -0.3, roughTerrainBias: 0.85, maritimeBias: -0.2,
            reserveRatioTarget: 0.26, siegeVsBypassBias: -0.50, concentrationOddsMult: 1.22,
            countersFamilies: [.blitzkriegPincer, .sengokuShock, .legionMethodical],
            historicalSummary: "借山川河网层层迟滞破路断粮，把强敌主力吸入预设山地决战天炉，再调外线伏兵四面收口反攻收复失地！"
        ),
        HistoricalPlaybook(
            id: "ww2_cn_protracted_guerrilla", title: "敌后持久游击·破袭交通消耗", family: .asymmetricPartisan,
            eras: [.ww2, .modern], cultureAffinities: ["chinese", "vietnamese", "slavic"],
            primaryDoctrine: .deepGuerrillaRaiding, preferredFormation: "skirmish", preferredFieldOrder: "scorched",
            minPowerRatio: 0.20, maxPowerRatio: 0.95, openTerrainBias: -0.4, roughTerrainBias: 0.90, maritimeBias: -0.2,
            reserveRatioTarget: 0.24, siegeVsBypassBias: -0.80, concentrationOddsMult: 1.24,
            countersFamilies: [.blitzkriegPincer, .deepBattleEchelon, .legionMethodical],
            historicalSummary: "避敌重炮装甲锋芒，广布敌后机动纵队专剪补给桥梁、孤立小城与巩固期守军，积小胜为大胜逆转战局！"
        ),
        HistoricalPlaybook(
            id: "ww2_us_island_hopping", title: "太平洋蛙跳·海空制权越岛突击", family: .maritimeProjection,
            eras: [.ww2], cultureAffinities: ["american", "english", "japanese", "australian"],
            primaryDoctrine: .feintAndMainAxisSurprise, preferredFormation: "wedge", preferredFieldOrder: "normal",
            minPowerRatio: 1.00, maxPowerRatio: 3.00, openTerrainBias: 0.1, roughTerrainBias: 0.0, maritimeBias: 1.00,
            reserveRatioTarget: 0.20, siegeVsBypassBias: -0.60, concentrationOddsMult: 1.06,
            countersFamilies: [.fortressAttrition, .sengokuShock],
            historicalSummary: "绕过敌重兵死守的坚固孤岛任其断粮枯死，以航母制空与主力舰岸轰直取关键前进机场与深水良港！"
        ),
        HistoricalPlaybook(
            id: "ww2_us_overlord_broad_front", title: "霸王·海空压制登陆宽正面平推", family: .deepBattleEchelon,
            eras: [.ww2], cultureAffinities: ["american", "english", "french", "canadian"],
            primaryDoctrine: .schwerpunktBreakthrough, preferredFormation: "crane", preferredFieldOrder: "normal",
            minPowerRatio: 1.15, maxPowerRatio: 3.00, openTerrainBias: 0.55, roughTerrainBias: 0.0, maritimeBias: 0.85,
            reserveRatioTarget: 0.24, siegeVsBypassBias: 0.25, concentrationOddsMult: 1.12,
            countersFamilies: [.blitzkriegPincer, .fortressAttrition],
            historicalSummary: "先以压倒性空军夺取绝对制空并炸毁敌交通桥梁，随后在舰炮掩护下建立稳固滩头，以雄厚后勤稳步推进碾压！"
        ),
        HistoricalPlaybook(
            id: "ww2_jp_kantai_kessen", title: "舰队决战·海空突袭速夺南洋", family: .maritimeProjection,
            eras: [.ww2], cultureAffinities: ["japanese"],
            primaryDoctrine: .schwerpunktBreakthrough, preferredFormation: "wedge", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 0.70, maxPowerRatio: 1.90, openTerrainBias: 0.1, roughTerrainBias: 0.2, maritimeBias: 1.00,
            reserveRatioTarget: 0.16, siegeVsBypassBias: -0.35, concentrationOddsMult: 0.94,
            countersFamilies: [.legionMethodical, .fortressAttrition],
            historicalSummary: "先发制人集中主力舰队与海航突袭敌海权枢纽，多路快船闪电抢占外围要港与资源岛链构建绝对海防圈。"
        ),
        HistoricalPlaybook(
            id: "ww2_fi_mannerheim_motti", title: "莫蒂战术·严寒林海分割歼敌", family: .fortressAttrition,
            eras: [.ww2], cultureAffinities: ["norse", "polish", "hungarian", "universal"],
            primaryDoctrine: .fabianLureAndCounterPocket, preferredFormation: "skirmish", preferredFieldOrder: "entrench",
            minPowerRatio: 0.20, maxPowerRatio: 0.85, openTerrainBias: -0.7, roughTerrainBias: 0.95, maritimeBias: 0.0,
            reserveRatioTarget: 0.26, siegeVsBypassBias: -0.55, concentrationOddsMult: 1.24,
            countersFamilies: [.deepBattleEchelon, .blitzkriegPincer],
            historicalSummary: "依托林海雪原与狭窄公路死守主防线，轻装滑雪/机动小队沿翼侧将绵长敌纵队切分成无数孤立小口袋逐个冻饿吃掉！"
        ),
        HistoricalPlaybook(
            id: "ww2_fr_maginot_methodical", title: "严密堡垒阵地·炮火决战步步推", family: .fortressAttrition,
            eras: [.ww2], cultureAffinities: ["french", "dutch", "italian"],
            primaryDoctrine: .echelonRiverMountainDefense, preferredFormation: "phalanx", preferredFieldOrder: "entrench",
            minPowerRatio: 0.65, maxPowerRatio: 1.50, openTerrainBias: -0.1, roughTerrainBias: 0.65, maritimeBias: 0.2,
            reserveRatioTarget: 0.26, siegeVsBypassBias: 0.65, concentrationOddsMult: 1.28,
            countersFamilies: [.legionMethodical, .sengokuShock],
            historicalSummary: "以超级要塞带封锁正面对峙，强调步炮严密协同与高兵力门槛，绝不冒进。"
        ),

        // ============================================================
        // 四、冷战与现代多域合成战役兵法（1946–当代）
        // ============================================================
        HistoricalPlaybook(
            id: "mod_airland_battle", title: "空地一体战·制空遮断装甲疾进", family: .blitzkriegPincer,
            eras: [.modern], cultureAffinities: ["american", "english", "german", "french", "japanese", "korean", "universal"],
            primaryDoctrine: .schwerpunktBreakthrough, preferredFormation: "wedge", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 0.95, maxPowerRatio: 3.00, openTerrainBias: 0.70, roughTerrainBias: 0.1, maritimeBias: 0.65,
            reserveRatioTarget: 0.20, siegeVsBypassBias: -0.55, concentrationOddsMult: 0.98,
            countersFamilies: [.deepBattleEchelon, .fortressAttrition],
            historicalSummary: "以绝对制空与纵深精准打击瘫痪敌二梯队与补给节点，地面重装合成旅与空降力量同步合击瞬间瓦解防线！"
        ),
        HistoricalPlaybook(
            id: "mod_soviet_omg_deep", title: "战役机动群·立体纵深合围", family: .deepBattleEchelon,
            eras: [.modern], cultureAffinities: ["slavic", "chinese"],
            primaryDoctrine: .cannaeDoubleEnvelopment, preferredFormation: "wedge", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 1.00, maxPowerRatio: 2.80, openTerrainBias: 0.80, roughTerrainBias: -0.1, maritimeBias: 0.1,
            reserveRatioTarget: 0.22, siegeVsBypassBias: -0.45, concentrationOddsMult: 1.02,
            countersFamilies: [.fortressAttrition, .legionMethodical],
            historicalSummary: "重炮火力准备撕开口子后，即刻向纵深投入独立合成战役机动群（OMG），席卷敌后机场、指挥所与渡口！"
        ),
        HistoricalPlaybook(
            id: "mod_a2ad_maritime_denial", title: "反介入区域拒止·岸海空一体抗登", family: .maritimeProjection,
            eras: [.modern], cultureAffinities: ["chinese", "japanese", "korean", "persian", "turkic"],
            primaryDoctrine: .echelonRiverMountainDefense, preferredFormation: "phalanx", preferredFieldOrder: "entrench",
            minPowerRatio: 0.45, maxPowerRatio: 1.60, openTerrainBias: 0.0, roughTerrainBias: 0.35, maritimeBias: 0.95,
            reserveRatioTarget: 0.26, siegeVsBypassBias: 0.10, concentrationOddsMult: 1.18,
            countersFamilies: [.maritimeProjection, .blitzkriegPincer],
            historicalSummary: "整合岸基航空兵、近海主力舰队与防空雷达网锁死近海通道，重点绞杀敌跨海登陆船团与前进补给港。"
        ),
        HistoricalPlaybook(
            id: "mod_shock_and_awe_decap", title: "震慑斩首·多域精准瘫痪中枢", family: .blitzkriegPincer,
            eras: [.modern], cultureAffinities: ["american", "english", "french", "universal"],
            primaryDoctrine: .feintAndMainAxisSurprise, preferredFormation: "wedge", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 1.25, maxPowerRatio: 4.00, openTerrainBias: 0.65, roughTerrainBias: 0.1, maritimeBias: 0.80,
            reserveRatioTarget: 0.18, siegeVsBypassBias: -0.70, concentrationOddsMult: 0.94,
            countersFamilies: [.fortressAttrition, .deepBattleEchelon, .legionMethodical],
            historicalSummary: "声东佯动海上两栖威胁，同时以压倒性空优与装甲高速突击直捣敌首都中枢，极速终结战争。"
        ),
        HistoricalPlaybook(
            id: "mod_hybrid_asymmetric_defense", title: "现代不对称韧性防御·无人机袭扰", family: .asymmetricPartisan,
            eras: [.modern], cultureAffinities: ["universal", "vietnamese", "persian", "arab", "slavic"],
            primaryDoctrine: .scorchedEarthAttrition, preferredFormation: "skirmish", preferredFieldOrder: "entrench",
            minPowerRatio: 0.20, maxPowerRatio: 0.95, openTerrainBias: -0.3, roughTerrainBias: 0.85, maritimeBias: 0.2,
            reserveRatioTarget: 0.28, siegeVsBypassBias: -0.60, concentrationOddsMult: 1.26,
            countersFamilies: [.blitzkriegPincer, .deepBattleEchelon],
            historicalSummary: "依托城市群与复杂地形分散防空反装甲，持续猎杀敌拉长补给车队，待敌进攻抵达胜利顶点后精准反击！"
        ),
        HistoricalPlaybook(
            id: "mod_joint_amphibious_corps", title: "现代立体两栖·海空陆垂直包抄", family: .maritimeProjection,
            eras: [.modern], cultureAffinities: ["american", "chinese", "japanese", "english", "french"],
            primaryDoctrine: .cannaeDoubleEnvelopment, preferredFormation: "wedge", preferredFieldOrder: "forcedMarch",
            minPowerRatio: 0.95, maxPowerRatio: 3.00, openTerrainBias: 0.25, roughTerrainBias: 0.1, maritimeBias: 1.00,
            reserveRatioTarget: 0.20, siegeVsBypassBias: -0.35, concentrationOddsMult: 1.04,
            countersFamilies: [.fortressAttrition, .asymmetricPartisan],
            historicalSummary: "海空一体夺取登岸区绝对制海制空，机降/伞兵卡死敌增援咽喉，两栖主力迅速上陆并稳步扩大纵深桥头堡！"
        )
    ]
}
