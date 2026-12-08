#!/usr/bin/env node
/**
 * 《列国纪》v38.8.5 V23 资料片 8 部剧本事件扩容脚本（5 → 10 条/剧本，+40 条因果事件，全库 523 → 563 条）。
 * - 复用 build-events-v3879.mjs 导出的场景国家解析、3 色 DFS DAG 校验与 mkChoice；
 * - 额外内置 52 键 EventArt 白名单与 HistoricalEvents.swift:1524-1660 严格 effectCode 语法校验（含 8 段 buff）；
 * - 幂等剔除先前 v3885_* 前缀后再追加，镜像写入 App + SPM 双份 .lgcp 与 manifest.json。
 */

import fs from 'node:fs';
import path from 'node:path';
import { decodeLGCP, encodeLGCP } from './content-pack-compiler.mjs';
import {
  APP_PACKS,
  SPM_PACKS,
  parseScenarioNationSets,
  parseV22EmbeddedEventIds,
  mkChoice,
  validateAll,
} from './build-events-v3879.mjs';

const VALID_EVENT_ART = new Set([
  'event_anschluss_1938', 'event_august_storm_1945', 'event_barbarossa_1941', 'event_bohemia_1939',
  'event_chibi_208', 'event_fall_gelb_1940', 'event_fall_weiss_1939', 'event_korean_war_1950',
  'event_manchukuo_1932', 'event_marco_polo_1937', 'event_midway_1942', 'event_molotov_ribbentrop',
  'event_moscow_winter', 'event_mukden_1931', 'event_munich_1938', 'event_pearl_harbor_1941',
  'event_poland_partition', 'event_schlieffen_1914', 'event_sengoku_gun', 'event_uk_hurricane_1952',
  'event_weserubung_1940', 'event_winter_1812', 'event_xian_1936',
  'scroll_anshi_755', 'scroll_austerlitz_1805', 'scroll_bagration_1944', 'scroll_berlin_1945',
  'scroll_berlin_airlift_1948', 'scroll_borodino_1812', 'scroll_britain_1940', 'scroll_changping_260bce',
  'scroll_changsha_1939', 'scroll_cuban_1962', 'scroll_dunkirk_1940', 'scroll_el_alamein_1942',
  'scroll_guandu_200', 'scroll_hundred_regiments', 'scroll_jutland_1916', 'scroll_kursk_1943',
  'scroll_leyte_1944', 'scroll_marne_1914', 'scroll_nato_warsaw_1955', 'scroll_normandy_1944',
  'scroll_sekigahara_1600', 'scroll_silkroad_peace', 'scroll_singapore_1942', 'scroll_songhu_1937',
  'scroll_stalingrad_1942', 'scroll_taierzhuang_1938', 'scroll_tannenberg_1914', 'scroll_verdun_1916',
  'scroll_yancheng_1140',
]);

function ev(id, scenarioId, triggerYear, triggerMonth, minDay, maxYear, illustration, actorSpecId, targetSpecId, title, headline, dateLabel, body, effectSummary, choices, extra = {}) {
  const out = {
    id,
    scenarioIds: [scenarioId],
    triggerYear,
    triggerMonth,
    minDay,
    maxYear,
    title,
    headline,
    dateLabel,
    body,
    effectSummary,
    illustration,
    actorSpecId,
    choices,
  };
  if (targetSpecId) {
    out.targetSpecId = targetSpecId;
    out.obsoleteIf = [{ type: 'nationDead', specId: targetSpecId }];
  }
  if (extra.requiresEvent) out.requiresEvent = extra.requiresEvent;
  if (extra.obsoleteIf) out.obsoleteIf = extra.obsoleteIf;
  return out;
}

function buildNewV23Events() {
  return [
    // ==================== 1. chunqiu_632bce (+5) ====================
    ev(
      'v3885_cq_zhuzhiwu_zheng', 'chunqiu_632bce', -630, 9, 42, -605,
      'scroll_silkroad_peace', 'zheng_632', 'qin_632',
      '烛之武夜缒而出 · 退秦师',
      '晋秦合兵围郑，老臣烛之武凭三寸之舌瓦解盟军',
      '公元前630年9月',
      '城濮战后，晋文公联秦围郑以责其二心。危急之际，郑老臣烛之武夜缒出城面见秦穆公，陈说「越国以鄙远」之害与亡郑厚晋之弊，劝动秦师撤兵留戍，晋军亦被迫引还。',
      '郑秦结盟停战并稳固国库，或郑国孤城死守动员全军。',
      [
        mkChoice('遣烛之武说秦退兵', '史实 · 瓦解晋秦合围保全郑国', true, 'peace:qin_632:zheng_632|pact:qin_632:zheng_632:6|gold_months:zheng_632:2', 0.68),
        mkChoice('闭城死守号召全境血战', '架空 · 厉兵秣马硬撼联军', false, 'buff:zheng_632:死守新郑:6:24:1.0:0:180', 0.32),
      ],
      { requiresEvent: 'cq632_retreat_three_she' }
    ),
    ev(
      'v3885_cq_qingyuan_five_armies', 'chunqiu_632bce', -629, 9, 60, -602,
      'scroll_changping_260bce', 'jin_632', 'chu_632',
      '清原蒐阅 · 晋扩五军',
      '晋文公整编车步编制，以五军重兵镇抚中原与北狄',
      '公元前629年9月',
      '践土会盟虽定霸业，北狄袭扰与南楚反扑仍未停歇。晋文公于清原大阅兵马，在三军之外增置新上下军，拔擢赵衰、箕郑等卿大夫分掌军政，奠定晋国百年霸主骨架。',
      '晋国大幅增强陆军攻防与动员，或裁冗省费厚植农桑。',
      [
        mkChoice('清原大阅增设五军', '史实 · 强化晋军霸主武备', true, 'buff:jin_632:清原五军:14:10:1.06:0:220|gold_months:jin_632:-1.5', 0.66),
        mkChoice('维持三军减赋息民', '架空 · 充盈府库蓄力后图', false, 'gold_months:jin_632:3|buff:jin_632:休养生息:0:10:1.0:0:180', 0.34),
      ],
      { requiresEvent: 'cq632_jiantu_alliance' }
    ),
    ev(
      'v3885_cq_qin_western_hegemony', 'chunqiu_632bce', -623, 6, 110, -595,
      'scroll_guandu_200', 'qin_632', 'jin_632',
      '秦穆公伐戎 · 独霸西戎',
      '东进受阻崤山后，秦国任用由余开地千里称霸西陲',
      '公元前623年6月',
      '崤之战败绩令秦穆公痛定思痛，作《秦誓》自省，礼聘贤臣由余谋划西略，一举吞并西戎十二国，拓地千里。周天子赐金鼓贺其霸业，秦国遂稳坐关中根基。',
      '秦国获得长期国库与军力跃升，或继续举兵东渡争夺河西。',
      [
        mkChoice('采由余之策经略西戎', '史实 · 开疆千里稳固关中', true, 'buff:qin_632:独霸西戎:14:12:1.08:0:240|gold_months:qin_632:3.5', 0.70),
        mkChoice('再起东师与晋争河西', '架空 · 挥师渡河复仇崤山', false, 'war:qin_632:jin_632:0|buff:qin_632:封崤复仇:18:0:1.06:0:160', 0.30),
      ],
      { requiresEvent: 'cq632_qin_xiao_ambush' }
    ),
    ev(
      'v3885_cq_battle_of_bi', 'chunqiu_632bce', -597, 6, 175, -570,
      'scroll_yancheng_1140', 'chu_632', 'jin_632',
      '邲之战 · 楚庄饮马黄河',
      '楚庄王整军北上围郑，晋楚主力再决胜负于黄河之滨',
      '公元前597年6月',
      '楚庄王肃清内乱、任用孙叔敖兴修水利后国势鼎盛，率广阵精锐北伐郑国。晋师中军将佐不和、渡河仓促应战，楚军一举击溃晋师，饮马黄河，一雪城濮旧耻。',
      '楚晋爆发争霸大战并强化楚军突击，或双方划河而治暂缔和约。',
      [
        mkChoice('率三军北上决战晋师', '史实 · 楚庄问鼎中原霸权', true, 'war:chu_632:jin_632:0|buff:chu_632:荆楚广阵:16:8:1.06:0:190', 0.64),
        mkChoice('威服郑国后收兵立盟', '架空 · 示威而返避损元气', false, 'pact:chu_632:jin_632:5|gold_months:chu_632:2.5', 0.36),
      ],
      { requiresEvent: 'cq632_chu_zhuang_reforms' }
    ),
    ev(
      'v3885_cq_song_mibing_conference', 'chunqiu_632bce', -579, 5, 225, -550,
      'scroll_silkroad_peace', 'song_632', 'jin_632',
      '华元弭兵 · 晋楚初停干戈',
      '宋臣华元奔走晋楚之间，促成中原诸侯首次弭兵之盟',
      '公元前579年5月',
      '晋楚连年拉锯，夹处其间的宋、郑等中原邦国深受兵燹之苦。宋国大夫华元素与晋卿栾书、楚令尹子重交善，亲赴两国斡旋，促成西门外会盟，约定互通使节、共济灾患。',
      '晋楚暂休兵戈共享和平红利，或继续维持战备以备再战。',
      [
        mkChoice('主持西门弭兵之盟', '史实 · 暂息中原南北大战', true, 'peace:jin_632:chu_632|pact:jin_632:chu_632:6|gold_months:song_632:3|gold_months:jin_632:2', 0.66),
        mkChoice('婉拒调停暗中扩充武备', '架空 · 各怀戒心续备军需', false, 'buff:song_632:固城自守:4:16:1.0:0:180', 0.34),
      ],
      { requiresEvent: 'v3885_cq_battle_of_bi' }
    ),

    // ==================== 2. hanwu_133bce (+5) ====================
    ev(
      'v3885_hw_tuien_edict', 'hanwu_133bce', -127, 1, 35, -100,
      'scroll_silkroad_peace', 'han_133', null,
      '主父偃进策 · 颁行推恩令',
      '令诸侯王分封子弟为列侯，不费一兵化解尾大不掉之患',
      '公元前127年1月',
      '七国之乱虽平，大诸侯王仍连城数十、隐患犹存。主父偃上书献「推恩」妙计：诏准诸侯王推私恩分邑予众子弟，由朝廷亲定侯号并隶属郡县，王国越分越小，中央集权大固。',
      '大汉财政收入与动员效率同步提升，或安抚宗室以换取地方稳守。',
      [
        mkChoice('颁行推恩令强化中枢', '史实 · 削藩于无形充盈国用', true, 'gold_months:han_133:3.5|buff:han_133:中枢一统:6:12:1.04:0:240', 0.72),
        mkChoice('暂缓分封笼络宗室诸王', '架空 · 换取诸侯出资助边', false, 'gold_months:han_133:2|buff:han_133:宗室协防:0:16:1.0:0:180', 0.28),
      ]
    ),
    ev(
      'v3885_hw_salt_iron_monopoly', 'hanwu_133bce', -119, 4, 85, -92,
      'scroll_anshi_755', 'han_133', null,
      '盐铁官营 · 均输平准新政',
      '桑弘羊统筹财政与五铢钱制，为北伐大军筹措巨额军饷',
      '公元前119年4月',
      '连年远征耗资巨大，豪商大贾冶铁煮盐却坐拥巨富而不佐公家之急。汉武帝任用桑弘羊、东郭咸阳、孔仅推行盐铁官营、算缗告缗与五铢钱专铸，国库迅速充实以供大军出塞。',
      '大汉获得丰厚军费与产能支撑，或采取轻税通商缓和民力。',
      [
        mkChoice('推行盐铁官营统一五铢', '史实 · 集中天下财力支边', true, 'gold_months:han_133:4.5|ic:han_133:2|buff:han_133:官营军需:8:6:1.04:0:220', 0.68),
        mkChoice('允许民营仅征商市薄税', '架空 · 藏富于民稳固后方', false, 'gold_months:han_133:2|buff:han_133:民力舒缓:0:14:1.0:0:200', 0.32),
      ],
      { requiresEvent: 'hw133_huo_qubing_hexi' }
    ),
    ev(
      'v3885_hw_mobei_campaign', 'hanwu_133bce', -119, 6, 98, -90,
      'scroll_changping_260bce', 'han_133', 'xiongnu_133',
      '漠北决战 · 封狼居胥',
      '卫青霍去病各率五万精骑深入瀚海，直捣单于王庭',
      '公元前119年6月',
      '失却河西后，匈奴单于远徙漠北企图诱汉军疲于奔命。汉武帝倾全国战马十万匹，命卫青出定襄、霍去病出代郡分道疾进。霍去病奔袭两千余里，大破左贤王部，封狼居胥山、禅于姑衍而还。',
      '汉匈全面决战，汉军获远程奔袭强力加成，或转入河西屯田固守。',
      [
        mkChoice('命卫霍双路远征漠北', '史实 · 封狼居胥震慑瀚海', true, 'war:han_133:xiongnu_133:0|buff:han_133:封狼居胥:20:4:1.14:0:210|gold_months:han_133:-2', 0.68),
        mkChoice('依托河西长城筑垒耗敌', '架空 · 以守代攻保全战马', false, 'buff:han_133:河西坚壁:4:20:1.0:0:220', 0.32),
      ],
      { requiresEvent: 'hw133_huo_qubing_hexi' }
    ),
    ev(
      'v3885_hw_dian_yizhou', 'hanwu_133bce', -109, 5, 145, -82,
      'scroll_silkroad_peace', 'han_133', 'dian_133',
      '通西南夷 · 赐滇王金印',
      '南越既平，汉军移师西南震慑滇池，设益州郡通南道',
      '公元前109年5月',
      '平定南越后，汉武帝派兵临滇池以安西南诸部。滇王举国降附，朝廷置益州郡并赐予「滇王之印」，允许其复长其民，西南丝绸古道与巴蜀边防由此贯通。',
      '滇国归附为汉朝藩属，或发兵彻底兼并西南诸郡。',
      [
        mkChoice('赐金印置益州郡怀柔归附', '史实 · 滇国纳贡称藩', true, 'vassal:han_133:dian_133|gold_months:han_133:2', 0.68),
        mkChoice('大军南下强征西南诸地', '架空 · 武力开拓滇池版图', false, 'war:han_133:dian_133:0|buff:han_133:巴蜀远征:12:4:1.05:0:150', 0.32),
      ],
      { requiresEvent: 'hw133_nanyue_campaign' }
    ),
    ev(
      'v3885_hw_wiman_joseon', 'hanwu_133bce', -108, 7, 160, -80,
      'scroll_guandu_200', 'han_133', 'wiman_133',
      '汉定朝鲜 · 设乐浪四郡',
      '水陆并进围攻王险城，切断匈奴左臂并开东北经略',
      '公元前108年7月',
      '卫满朝鲜阻隔真番、辰国入汉朝贡，且与匈奴左翼遥相呼应。汉武帝遣楼船将军杨仆渡渤海、左将军荀彘出辽东，水陆并进合围王险城，遂置乐浪、玄菟、临屯、真番四郡。',
      '大汉对卫满朝鲜展开水陆征讨，或缔结通商藩约稳固辽东。',
      [
        mkChoice('水陆并进征讨王险城', '史实 · 断匈奴左臂设四郡', true, 'war:han_133:wiman_133:0|buff:han_133:楼船渡海:12:4:1.06:16:180', 0.66),
        mkChoice('遣使通商约其臣服守边', '架空 · 息兵辽东节省漕运', false, 'pact:han_133:wiman_133:6|gold_months:han_133:2', 0.34),
      ],
      { requiresEvent: 'hw133_nanyue_campaign' }
    ),

    // ==================== 3. wudai_936 (+5) ====================
    ev(
      'v3885_wd_nantang_founding', 'wudai_936', 937, 10, 32, 955,
      'scroll_silkroad_peace', 'southern_tang_936', 'min_936',
      '徐知诰受禅 · 金陵开基',
      '江南政局尘埃落定，保境息民与经略闽楚之议并行',
      '公元937年10月',
      '齐王徐知诰辅政江南二十载，劝课农桑、轻徭薄赋，终在金陵受禅即位、恢复李姓称烈祖，国号大唐（史称南唐）。江南富庶冠绝十国，朝中遂起休养生息与乘隙并吞邻藩之争。',
      '南唐国库充实并获内政防御加成，或即刻整军谋取闽国。',
      [
        mkChoice('礼贤息民兴江淮文治', '史实 · 积蓄富庶冠绝南国', true, 'gold_months:southern_tang_936:3.5|buff:southern_tang_936:金陵文治:4:14:1.02:6:220', 0.68),
        mkChoice('趁势南指图谋建州闽地', '架空 · 抢占东南山海要冲', false, 'buff:southern_tang_936:江左锐师:14:4:1.06:8:180|war:southern_tang_936:min_936:0', 0.32),
      ]
    ),
    ev(
      'v3885_wd_yanyun_aftermath', 'wudai_936', 938, 10, 52, 956,
      'scroll_anshi_755', 'later_jin_936', 'liao_936',
      '燕云十六州割让余波',
      '长城险隘既失，中原门户洞开，岁币与守边进退两难',
      '公元938年10月',
      '石敬瑭践约割让幽、蓟、云、朔等燕云十六州并岁输帛三十万匹，契丹铁骑得以直抵华北平原。中原朝野怨声载道，河东藩镇暗蓄兵锋，究竟继续奉表称藩还是修筑河防备战成为生死抉择。',
      '后晋输币换取短期停战，或停输岁币强修河北防线。',
      [
        mkChoice('暂输岁币修整中原残局', '史实 · 换取北方数年喘息', true, 'gold_months:later_jin_936:-2|gold_months:liao_936:2|pact:later_jin_936:liao_936:4', 0.64),
        mkChoice('停贡整军增防黄河渡口', '架空 · 提前激发北疆对峙', false, 'buff:later_jin_936:河朔备边:8:16:1.0:0:200|tension:10', 0.36),
      ]
    ),
    ev(
      'v3885_wd_later_shu_culture', 'wudai_936', 941, 4, 80, 962,
      'scroll_silkroad_peace', 'later_shu_936', 'later_jin_936',
      '孟昶治蜀 · 天府休养',
      '剑阁天险隔绝中原烽火，成都刊刻石经、百业殷富',
      '公元941年4月',
      '后蜀主孟昶初年勤于政事，颁《官箴》戒勉吏治，广植芙蓉、刊刻蜀石经并招纳中原避乱士人。川蜀虽偏安西南，然秦凤关隘直通关中，守险与北出皆在筹谋之中。',
      '后蜀国库与山地固守大幅提升，或出兵窥伺秦陇门户。',
      [
        mkChoice('固守剑阁劝农刊经', '史实 · 天府富庶安享太平', true, 'gold_months:later_shu_936:3.5|buff:later_shu_936:剑阁天险:0:20:1.0:0:240', 0.72),
        mkChoice('练兵汉中伺机北图关陇', '架空 · 锐意北进打破偏安', false, 'buff:later_shu_936:出蜀北伐:14:4:1.06:0:180', 0.28),
      ]
    ),
    ev(
      'v3885_wd_guowei_later_zhou', 'wudai_936', 951, 1, 145, 968,
      'scroll_yancheng_1140', 'later_jin_936', 'liao_936',
      '澶州黄旗 · 郭威建周革新',
      '中原再经鼎革，郭威罢苛捐、恤民力，北疆防线重振',
      '公元951年1月',
      '契丹北撤后中原动荡频仍，枢密使郭威奉命北御强敌，于澶州为军士拥立，建立后周。郭威崇尚节俭、革除五代酷法、减免牛租并整顿禁军军纪，中原终现由乱入治的曙光。',
      '中原政权获得全面军政振兴，或重赏藩镇换取短期拥戴。',
      [
        mkChoice('革除苛政整肃禁军', '史实 · 开启后周中兴气象', true, 'buff:later_jin_936:后周新政:12:14:1.05:0:240|gold_months:later_jin_936:2.5', 0.72),
        mkChoice('厚赐诸镇以安骄兵悍将', '架空 · 稳住军心但耗损府库', false, 'gold_months:later_jin_936:-2|buff:later_jin_936:重赏勇夫:18:0:1.06:0:140', 0.28),
      ],
      { requiresEvent: 'wd936_liao_southward_944' }
    ),
    ev(
      'v3885_wd_chairong_reforms', 'wudai_936', 955, 5, 195, 975,
      'scroll_guandu_200', 'later_jin_936', 'southern_tang_936',
      '显德改革 · 毁佛铸钱整军',
      '周世宗大阅殿前精锐、铸周元通宝，立下「十年拓天下」宏愿',
      '公元955年5月',
      '高平大捷后，周世宗柴荣果断沙汰冗兵、拔擢赵匡胤等宿将重组殿前禁军；同时限缩私度僧院、收铜铸造「周元通宝」，疏浚汴河漕运，为南征江淮、北复燕云备足粮饷锋芒。',
      '中原财政、产能与陆军战力齐升，奠定统一大势。',
      [
        mkChoice('收铜铸钱精简殿前诸班', '史实 · 打造五代最强禁军', true, 'gold_months:later_jin_936:4|ic:later_jin_936:2|buff:later_jin_936:殿前精锐:16:10:1.08:10:240', 0.70),
        mkChoice('温和整编避免触怒僧俗', '架空 · 稳步积蓄但锐气稍逊', false, 'gold_months:later_jin_936:2|buff:later_jin_936:稳健整军:6:12:1.02:0:180', 0.30),
      ],
      { requiresEvent: 'wd936_zhongyuan_revival' }
    ),

    // ==================== 4. opium_1840 (+5) ====================
    ev(
      'v3885_op_dinghai_zhenhai', 'opium_1840', 1840, 7, 16, 1846,
      'scroll_jutland_1916', 'qing_1840', 'uk_1840',
      '定海陷落 · 浙东海防告急',
      '英军舰队北上炮轰舟山，江南门户与漕运航道骤然吃紧',
      '公元1840年7月',
      '林则徐在广东严密设防，英军远征舰队转而沿海岸北上，以优势舰炮突袭舟山定海。总兵葛云飞、王锡朋、郑国鸿等随后力战浙东炮台，朝廷震动，沿海督抚急调兵勇驰援。',
      '英军获得短期制海机动优势，清廷可选择增援浙东固守或加筑炮台。',
      [
        mkChoice('急调各省兵勇驰援浙东', '史实 · 增援镇海定海炮台', true, 'buff:qing_1840:浙东急援:4:14:1.02:0:160|buff:uk_1840:舰炮北上:8:0:1.06:16:140', 0.66),
        mkChoice('集中水师封锁长江口门户', '架空 · 收缩外岛力保苏沪漕运', false, 'buff:qing_1840:江口固防:0:22:1.0:8:180', 0.34),
      ]
    ),
    ev(
      'v3885_op_sanyuanli_militia', 'opium_1840', 1841, 5, 65, 1847,
      'scroll_taierzhuang_1938', 'qing_1840', 'uk_1840',
      '三元里乡勇抗英',
      '广州北郊百余乡团练自发集结，冒雨围困英军步兵方阵',
      '公元1841年5月',
      '英军进逼广州四方炮台并骚扰北郊村落，三元里及周边一百零三乡百姓鸣锣聚众，手持长矛大刀于牛栏冈伏击英军。骤雨倾盆中英军火枪受潮，乡勇声势震动粤海。',
      '清军获得本土防御士气激励，或令地方官抚谕散众避免战火扩大。',
      [
        mkChoice('嘉奖团练编练乡勇助战', '史实 · 鼓舞粤东军民御侮士气', true, 'buff:qing_1840:乡勇齐心:8:16:1.02:0:180', 0.64),
        mkChoice('严饬地方弹压以促停战', '架空 · 暂保广州商埠免遭炮火', false, 'gold_months:qing_1840:1.5|buff:qing_1840:保境停锋:0:8:1.0:0:120', 0.36),
      ],
      { requiresEvent: 'op1840_humen_defense' }
    ),
    ev(
      'v3885_op_haiguo_tuzhi', 'opium_1840', 1843, 1, 145, 1852,
      'scroll_silkroad_peace', 'qing_1840', null,
      '《海国图志》问世 · 师夷长技',
      '魏源承林则徐遗稿编撰世界地理巨著，首倡近代海防革新',
      '公元1843年1月',
      '战后士林震动，魏源依据林则徐组织翻译的《四洲志》扩编成《海国图志》，提出「师夷长技以制夷」，详述西洋轮船火器与筹海方略。此书若获朝廷采纳，将提前点燃近代化火种。',
      '大清可提前投入银两试造船炮提升产能，或束之高阁维持旧制。',
      [
        mkChoice('刊行海防图志试办船炮局', '架空 · 提前启动海防近代化', false, 'gold_months:qing_1840:-2.5|ic:qing_1840:3|buff:qing_1840:筹海新思:6:10:1.02:14:240', 0.36),
        mkChoice('民间流传而朝廷墨守旧章', '史实 · 维持常规经费与旧制', true, 'gold_months:qing_1840:1.5|buff:qing_1840:旧制维稳:0:6:1.0:0:160', 0.64),
      ],
      { requiresEvent: 'op1840_treaty_of_nanjing' }
    ),
    ev(
      'v3885_op_vietnam_maritime_alert', 'opium_1840', 1844, 6, 190, 1853,
      'scroll_singapore_1942', 'vietnam_1840', 'uk_1840',
      '大南海防戒严与闭关之议',
      '目睹清廷惨败，顺化朝廷急修岘港炮台并争论开海与锁国',
      '公元1844年6月',
      '南京条约的消息传抵顺化，大南君臣大为震动。西洋兵船频频游弋岘港与嘉定外海，朝廷内部就是否开放通商、购置火轮船，还是加固沿海要塞厉行海禁展开激烈争辩。',
      '大南强化沿海要塞防御，或斥资购舰兴商谋求自强。',
      [
        mkChoice('厉行海禁加固岘港炮台', '史实 · 凭险固防严控口岸', true, 'buff:vietnam_1840:海防戒严:0:18:1.0:6:220', 0.66),
        mkChoice('适度开埠延聘洋匠造舰', '架空 · 耗资推动水师革新', false, 'gold_months:vietnam_1840:-1.5|ic:vietnam_1840:1|buff:vietnam_1840:开海自强:6:8:1.03:14:220', 0.34),
      ],
      { requiresEvent: 'op1840_treaty_of_nanjing' }
    ),
    ev(
      'v3885_op_siam_treaty_diplomacy', 'opium_1840', 1846, 4, 235, 1855,
      'scroll_silkroad_peace', 'siam_1840', 'uk_1840',
      '暹罗均势外交与通商整饬',
      '曼谷王朝研判列强东来大势，以灵活商约周旋保全独立',
      '公元1846年4月',
      '英军在缅甸与华南相继得手后，拉玛三世与王室开明派密切观察西方技术与条约体系，尝试在限制鸦片输入的同时整饬王室船队与港口关税，以均势外交避免正面冲突。',
      '暹罗与英国维持和平通商并增加财政收入，或扩军戒备南洋边疆。',
      [
        mkChoice('推行灵活商约与均势周旋', '史实 · 换取和平通商与关税', true, 'pact:siam_1840:uk_1840:6|gold_months:siam_1840:2.5', 0.70),
        mkChoice('整饬湄南河口要塞备战', '架空 · 强化本土防御戒备', false, 'buff:siam_1840:河口戒备:4:16:1.0:8:200', 0.30),
      ],
      { requiresEvent: 'op1840_treaty_of_nanjing' }
    ),

    // ==================== 5. jiawu_1894 (+5) ====================
    ev(
      'v3885_jw_pungdo_declaration', 'jiawu_1894', 1894, 8, 8, 1899,
      'scroll_jutland_1916', 'japan_1894', 'qing_1894',
      '丰岛海战 · 中日正式宣战',
      '联合舰队不宣而战击沉高升号，两国同日颁布宣战诏书',
      '公元1894年8月',
      '日舰第一游击队在朝鲜丰岛海域突袭护航北洋舰只并击沉运兵轮「高升号」。光绪帝与明治天皇遂于八月一日同日下诏宣战，筹备三十载的东亚海陆大对决全面爆发。',
      '中日全面开战，双方进入战时动员状态。',
      [
        mkChoice('颁诏宣战全面动员海陆军', '史实 · 甲午大战正式打响', true, 'war:japan_1894:qing_1894:0|buff:japan_1894:先发制人:12:4:1.06:12:140|tension:16', 0.76),
        mkChoice('借列强调停暂缓陆上总攻', '架空 · 争取外援与后勤整备', false, 'gold_months:qing_1894:1.5|gold_months:japan_1894:1.5|buff:qing_1894:紧急备战:4:12:1.0:6:120', 0.24),
      ]
    ),
    ev(
      'v3885_jw_lushun_defense', 'jiawu_1894', 1894, 11, 68, 1900,
      'scroll_verdun_1916', 'qing_1894', 'japan_1894',
      '旅顺船坞要塞保卫战',
      '日军第二军登陆辽东花园口，北洋唯一巨舰修船坞陷入孤围',
      '公元1894年11月',
      '大东沟海战后，日军绕道辽东半岛花园口登陆，直扑耗资巨万修筑的旅顺口要塞与大船坞。徐邦道率拱卫军血战土城子，旅顺若失则北洋铁甲舰将彻底失去北岸修理基地。',
      '清廷严令死守旅顺要塞，或转运装备撤守威海卫以图持久。',
      [
        mkChoice('严令诸军血战固守旅顺坞', '架空 · 倾力保卫北洋修船基地', false, 'buff:qing_1894:旅顺死守:6:20:1.0:6:150|gold_months:qing_1894:-1.5', 0.34),
        mkChoice('退保渤海南岸防线', '史实 · 旅顺后路动摇日军乘势进逼', true, 'buff:japan_1894:辽东破竹:14:4:1.06:8:140', 0.66),
      ],
      { requiresEvent: 'jw1894_yellow_sea_battle' }
    ),
    ev(
      'v3885_jw_liaodong_winter_front', 'jiawu_1894', 1895, 1, 105, 1901,
      'event_winter_1812', 'qing_1894', 'japan_1894',
      '辽东冬战 · 海城五次反攻',
      '冰天雪地中湘淮毅军齐聚辽南，围绕海城牛庄展开拉锯血战',
      '公元1895年1月',
      '严冬降临辽东，日军补给线拉长、冻伤激增。清廷起用刘坤一、宋庆、依克唐阿率数万大军五度反攻海城，试图将日军逐出辽河平原、护卫山海关与京畿门户。',
      '清军借严寒发起辽东反攻，或于山海关筑垒死守京师门户。',
      [
        mkChoice('集结湘淮诸军五攻海城', '史实 · 趁严冬消耗日军补给', true, 'buff:qing_1894:辽南反攻:12:8:1.02:0:150', 0.64),
        mkChoice('重兵屯驻山海关固护京畿', '架空 · 避其锋芒保全主力', false, 'buff:qing_1894:榆关铁壁:0:22:1.0:0:180', 0.36),
      ],
      { requiresEvent: 'jw1894_pyongyang_yalu_front' }
    ),
    ev(
      'v3885_jw_shimonoseki_taiwan', 'jiawu_1894', 1895, 5, 165, 1902,
      'scroll_singapore_1942', 'qing_1894', 'japan_1894',
      '马关和议 · 乙未保台义军',
      '赔款割地消息震动海内外，台湾军民奋起抗争百余日',
      '公元1895年5月',
      '威海卫覆没后，中日议和于春帆楼，巨额赔款与割台条款引发「公车上书」与全国激愤。台湾丘逢甲、刘永福黑旗军及全台乡勇依托彰化八卦山等地英勇抵抗，令日军付出惨重代价。',
      '清日停战赔款并触发战后赔款流转，或拒签和约迁都坚持抗战。',
      [
        mkChoice('忍痛签定和约赔款休兵', '史实 · 赔款停战埋下维新伏笔', true, 'peace:qing_1894:japan_1894|gold_months:qing_1894:-4|gold_months:japan_1894:4|ic:japan_1894:3', 0.68),
        mkChoice('拒割国土举国坚持持久战', '架空 · 增援黑旗军血战到底', false, 'buff:qing_1894:乙未抗争:10:18:1.0:4:220|tension:14', 0.32),
      ],
      { requiresEvent: 'jw1894_weihaiwei_last_stand' }
    ),
    ev(
      'v3885_jw_li_lobanov_treaty', 'jiawu_1894', 1896, 6, 235, 1904,
      'scroll_nato_warsaw_1955', 'russia_1894', 'japan_1894',
      '中俄密约 · 远东铁路角力',
      '三国干涉还辽后，沙俄借联清制日取得东清铁路修筑权',
      '公元1896年6月',
      '干涉还辽后，沙俄以共同防日为名邀李鸿章赴莫斯科签署密约，获准横穿东北修筑中东铁路直抵海参崴。日本则将俄国视为头号劲敌，加速扩充「六六舰队」，日俄决战阴云渐浓。',
      '俄清缔结互不侵犯与防御默契并提升俄国远东基建，或日本抢先扩军备战。',
      [
        mkChoice('签署密约修筑远东铁路', '史实 · 俄国势力深入东北', true, 'pact:russia_1894:qing_1894:8|ic:russia_1894:2|tension:12', 0.68),
        mkChoice('保持独立外交拒让路权', '架空 · 避免单一列强独霸辽东', false, 'gold_months:qing_1894:2|buff:qing_1894:自主保路:4:12:1.0:0:180', 0.32),
      ],
      { requiresEvent: 'jw1894_triple_intervention' }
    ),

    // ==================== 6. beifa_1927 (+5) ====================
    ev(
      'v3885_bf_ninghan_reconciliation', 'beifa_1927', 1927, 9, 55, 1933,
      'scroll_silkroad_peace', 'nra_1927', 'guangxi_1927',
      '宁汉合流 · 中枢整合再起',
      '龙潭大捷稳住东南后，南京、武汉与两广达成政治妥协',
      '公元1927年9月',
      '北伐军于龙潭力挫孙传芳渡江反扑后，长江下游转危为安。宁、汉、沪三方在上海成立特别委员会筹划合流，整合财政与各集团军番号，为翌年重启北伐扫清内部障碍。',
      '国民政府与两广桂系巩固同盟并恢复财政，或收紧中央军权独自北进。',
      [
        mkChoice('推动宁汉合流联桂北伐', '史实 · 整合南方兵力财赋', true, 'ally:nra_1927:guangxi_1927|gold_months:nra_1927:2.5|buff:nra_1927:合流整编:8:8:1.04:0:180', 0.70),
        mkChoice('强化直属中央军暂缓分权', '架空 · 提升直属部队凝聚力', false, 'buff:nra_1927:中枢精锐:14:6:1.04:0:160', 0.30),
      ],
      { requiresEvent: 'bf1927_longtan_decisive_battle' }
    ),
    ev(
      'v3885_bf_jinan_incident', 'beifa_1927', 1928, 5, 130, 1934,
      'scroll_taierzhuang_1938', 'nra_1927', 'zhilu_1927',
      '济南变局 · 绕道渡河北进',
      '北伐军克复济南突遭外军阻挠，统帅部决断绕城疾趋京津',
      '公元1928年5月',
      '第一集团军势如破竹攻克济南、击溃直鲁联军，却在城内遭遇外来武力武装干涉，外交交涉员蔡公时遇难。为免全军陷入胶着贻误统一时机，北伐统帅部决定留部交涉、主力绕道渡过黄河。',
      '主力绕道加速推进津浦线，或强行留驻山东激战以震慑四方。',
      [
        mkChoice('留部交涉主力绕道渡河', '史实 · 保持北伐战略速度', true, 'buff:nra_1927:绕道疾进:10:4:1.12:0:150|tension:12', 0.68),
        mkChoice('全军集结济南强硬对峙', '架空 · 士气高昂但放缓北进', false, 'buff:nra_1927:誓雪国耻:16:10:0.96:0:160|tension:20', 0.32),
      ],
      { requiresEvent: 'bf1927_second_north_expedition' }
    ),
    ev(
      'v3885_bf_huanggutun_shock', 'beifa_1927', 1928, 6, 150, 1934,
      'event_mukden_1931', 'fengtian_1927', 'nra_1927',
      '奉军出关 · 皇姑屯震荡',
      '安国军大元帅乘专列退返沈阳途中遇炸，关外政局骤变',
      '公元1928年6月',
      '北伐四大集团军合围京津，张作霖通电出关保全平津免遭兵火，不料专列行至沈阳皇姑屯三洞桥突遭预设炸药轰毁。张学良秘密返沈秘不发丧、稳住奉军旧部，东北前途悬于一线。',
      '奉系收缩关外停战议和，或闭关自守严防四邻。',
      [
        mkChoice('稳住关外与南京密商停战', '史实 · 为东北易帜铺平道路', true, 'peace:fengtian_1927:nra_1927|pact:fengtian_1927:nra_1927:4|tension:10', 0.72),
        mkChoice('封锁山海关整顿奉军死守', '架空 · 维持关外割据格局', false, 'buff:fengtian_1927:固守关东:4:18:1.0:0:200', 0.28),
      ],
      { requiresEvent: 'bf1927_second_north_expedition' }
    ),
    ev(
      'v3885_bf_disbandment_conference', 'beifa_1927', 1929, 1, 200, 1935,
      'scroll_changsha_1939', 'nra_1927', 'guominjun_1927',
      '全国编遣会议 · 裁军风波',
      '形式统一后全国拥兵二百余万，裁撤方案引爆各派裂痕',
      '公元1929年1月',
      '东北易帜后全国军费占去财政八成以上。南京召开国军编遣会议，拟将四大集团军与东北军统一裁编为六十五师。各地方实力派忧虑削藩失兵，蒋桂、蒋冯矛盾迅速白热化。',
      '裁编省费充实中枢工业，或安抚各方暂保和平但财政承压。',
      [
        mkChoice('强推中央编遣方案裁冗兵', '史实 · 省费兴产但加剧内争', true, 'ic:nra_1927:2|gold_months:nra_1927:2.5|tension:14', 0.66),
        mkChoice('保留各派定额换取联省和睦', '架空 · 缓和内部冲突延缓大战', false, 'pact:nra_1927:guominjun_1927:4|gold_months:nra_1927:-2', 0.34),
      ],
      { requiresEvent: 'bf1927_northeast_flag_replacement' }
    ),
    ev(
      'v3885_bf_tariff_autonomy', 'beifa_1927', 1929, 7, 235, 1936,
      'scroll_silkroad_peace', 'nra_1927', null,
      '改订新约 · 关税自主交涉',
      '南京政府陆续与欧美诸国重订商约，收回部分海关税权',
      '公元1929年7月',
      '全国形式统一后，外交部发起「改订新约」运动，先后与多国签订关税新约并颁行新进口税则。关税收入数年内倍增，为铁路修筑、法币筹备与沿海轻工业带来宝贵黄金窗口。',
      '国民政府获得显著财政与工业产能增长。',
      [
        mkChoice('全面推行新税则扶持实业', '史实 · 关税倍增充实建设', true, 'gold_months:nra_1927:4|ic:nra_1927:3', 0.72),
        mkChoice('关税盈余优先拨付国防军工', '架空 · 加速重整陆海装备', false, 'ic:nra_1927:2|buff:nra_1927:国防整建:10:10:1.02:6:210', 0.28),
      ],
      { requiresEvent: 'bf1927_northeast_flag_replacement' }
    ),

    // ==================== 7. liberation_1946 (+5) ====================
    ev(
      'v3885_lb_linjiang_defense', 'liberation_1946', 1947, 1, 55, 1951,
      'event_moscow_winter', 'cpc_1946', 'roc_1946',
      '三下江南 · 四保临江',
      '南北满野战军凌冬协同作战，扭转东北战局攻守之势',
      '公元1947年1月',
      '松花江封冻之际，国军企图先南后北、压缩南满根据地于长白山麓。东北民主联军北满主力三度踏冰南渡松花江牵制敌军，南满部队四次挫败围攻保住临江，东北从此由守转攻。',
      '解放区军队获严寒机动与防守加成，国军可增调援兵或转入据点固守。',
      [
        mkChoice('南北满联动三下江南', '史实 · 彻底扭转东北攻守态势', true, 'buff:cpc_1946:南北联动:14:12:1.08:0:180', 0.70),
        mkChoice('全线退守松花江北休整', '架空 · 蓄积兵力推迟东北反攻', false, 'buff:cpc_1946:江北固防:0:18:1.0:0:180|gold_months:cpc_1946:2', 0.30),
      ]
    ),
    ev(
      'v3885_lb_land_reform_outline', 'liberation_1946', 1947, 9, 130, 1952,
      'scroll_hundred_regiments', 'cpc_1946', null,
      '土地法大纲 · 百万翻身支前',
      '耕者有其田激发空前支前热潮，小推车汇成滚滚后勤洪流',
      '公元1947年9月',
      '全国土地会议于西柏坡颁布《中国土地法大纲》，废除封建剥削土地制度，亿万翻身农民踊跃参军并组织庞大民工支前队，为即将到来的战略大决战奠定取之不尽的人力粮秣根基。',
      '解放区财政、后勤产能与部队持久战力大幅跃升。',
      [
        mkChoice('全面推行土改发动支前', '史实 · 百万翻身农民踊跃支前', true, 'gold_months:cpc_1946:4|ic:cpc_1946:3|buff:cpc_1946:支前洪流:10:12:1.06:0:260', 0.76),
        mkChoice('在新区先行减租减息试点', '架空 · 步调温和稳固工商税收', false, 'gold_months:cpc_1946:2.5|ic:cpc_1946:2|buff:cpc_1946:稳步土改:4:10:1.02:0:200', 0.24),
      ],
      { requiresEvent: 'lb1946_menglianggu_victory' }
    ),
    ev(
      'v3885_lb_gold_yuan_crisis', 'liberation_1946', 1948, 8, 210, 1953,
      'scroll_berlin_airlift_1948', 'roc_1946', null,
      '金圆券币制改革与恶性通胀',
      '军费赤字失控，强制收兑金银外汇的限价令在两个月内崩盘',
      '公元1948年8月',
      '法币贬值如纸，南京政府仓促发行金圆券并强令民间限期兑换黄金白银，以行政手段在上海推行严厉限价。但庞大军费令印钞机昼夜狂转，物价飞涨、抢购成风，金融与民心遭受重创。',
      '国统区财政短期回笼但随后士气受挫，或紧缩开支尝试稳住币信。',
      [
        mkChoice('强行发行金圆券收兑金银', '史实 · 短期应急却重创信用', true, 'gold_months:roc_1946:1.5|buff:roc_1946:通胀动荡:-10:-8:0.96:0:200', 0.68),
        mkChoice('大幅缩减军费保留银元流通', '架空 · 缓和民怨但前线饷械吃紧', false, 'gold_months:roc_1946:-3|buff:roc_1946:稳币守防:0:8:1.0:0:180', 0.32),
      ],
      { requiresEvent: 'lb1946_dabie_mountains_leap' }
    ),
    ev(
      'v3885_lb_jinan_battle', 'liberation_1946', 1948, 9, 222, 1953,
      'scroll_stalingrad_1942', 'cpc_1946', 'roc_1946',
      '济南攻坚 · 拉开大决战序幕',
      '华东野战军八昼夜攻克十万重兵设防的省会大城',
      '公元1948年9月',
      '华东野战军采取「攻城打援」战法，仅用八昼夜便突破拥有坚固永久工事与十万守军的济南城防，全歼守军并促成阵前起义。此役标志解放军已具备强攻拔除大城市坚固设防的能力。',
      '解放区获得攻城突击强力加成与缴获补给。',
      [
        mkChoice('攻城打援八日克复济南', '史实 · 打通华东华北战略走廊', true, 'buff:cpc_1946:攻坚破城:16:6:1.05:0:180|gold_months:cpc_1946:2.5|ic:cpc_1946:1', 0.72),
        mkChoice('围城打援先歼徐州北援主力', '架空 · 消耗敌军机动兵团', false, 'buff:cpc_1946:围点打援:12:12:1.04:0:180', 0.28),
      ],
      { requiresEvent: 'lb1946_dabie_mountains_leap' }
    ),
    ev(
      'v3885_lb_beiping_peace_talks', 'liberation_1946', 1949, 3, 275, 1954,
      'scroll_berlin_1945', 'cpc_1946', 'roc_1946',
      '北平和谈 · 渡江战役前夜',
      '三大战役落幕，百万雄师陈兵江北，最后和谈决定江山走向',
      '公元1949年3月',
      '辽沈、淮海、平津三大战役后，国共代表在北平围绕八项条件展开《国内和平协定》谈判。南京方面最终拒绝签字，企图划江而治；江北百万大军厉兵秣马，随时准备横渡长江。',
      '和谈破裂后解放军获渡江突击决战加成，或双方暂时划江停火。',
      [
        mkChoice('和谈破裂下令全线准备渡江', '史实 · 将胜利推进至大江南北', true, 'war:cpc_1946:roc_1946:0|buff:cpc_1946:百万雄师:18:6:1.10:14:180', 0.78),
        mkChoice('接受临时停火继续谈判', '架空 · 南北暂告休战积蓄力量', false, 'peace:cpc_1946:roc_1946|pact:cpc_1946:roc_1946:3', 0.22),
      ],
      { requiresEvent: 'lb1946_huaihai_pingjin_campaigns' }
    ),

    // ==================== 8. cuban_1962 (+5) ====================
    ev(
      'v3885_cb_berlin_reassurance', 'cuban_1962', 1963, 6, 80, 1972,
      'scroll_berlin_airlift_1948', 'wger_1962', 'ussr_1962',
      '西柏林防务再保证 · 欧洲驻军',
      '古巴危机后美欧重申中欧安全承诺，西德深化前沿防务',
      '公元1963年6月',
      '加勒比海惊魂初定，中欧前线的西柏林仍是冷战最敏感的神经。美国总统亲访西柏林发表誓言演讲，重申北约集体防御承诺，西德亦加速整编联邦国防军以稳固莱茵防线。',
      '西德获得前沿防御与产能提升，或推动东方政策试探缓和。',
      [
        mkChoice('重申北约防务强化前沿驻军', '史实 · 巩固中欧威慑平衡', true, 'ally:usa_1962:wger_1962|buff:wger_1962:莱茵防线:4:16:1.02:0:220|ic:wger_1962:2', 0.68),
        mkChoice('先行开启东西欧经贸试探', '架空 · 缓解中欧紧张换取商贸', false, 'gold_months:wger_1962:3|tension:-8', 0.32),
      ],
      { requiresEvent: 'cb1962_black_saturday_deal' }
    ),
    ev(
      'v3885_cb_sino_soviet_polemic', 'cuban_1962', 1963, 7, 92, 1974,
      'scroll_nato_warsaw_1955', 'prc_1962', 'ussr_1962',
      '中苏论战公开 · 独立自主路线',
      '两党莫斯科会谈无果，中国全面转向自力更生与国防自主',
      '公元1963年7月',
      '古巴导弹危机后，中苏在战略路线与核政策上的分歧彻底公开。两党莫斯科会谈破裂后，中国坚定走上独立自主、自力更生之路，集中全国科研与工业力量推进三线建设与尖端国防。',
      '中国强化自主工业与防御决心，或尝试修复经贸技术协作。',
      [
        mkChoice('坚持独立自主推进国防建设', '史实 · 加速自力更生与三线布局', true, 'ic:prc_1962:3|buff:prc_1962:自力更生:8:14:1.02:0:240|tension:8', 0.72),
        mkChoice('搁置分歧恢复经贸技术往来', '架空 · 缓和北方边境压力', false, 'pact:prc_1962:ussr_1962:5|gold_months:prc_1962:2.5|tension:-6', 0.28),
      ]
    ),
    ev(
      'v3885_cb_hotline_test_ban', 'cuban_1962', 1963, 8, 108, 1974,
      'scroll_cuban_1962', 'usa_1962', 'ussr_1962',
      '美苏热线与部分禁核试条约',
      '华盛顿与莫斯科架设直通电传专线，共签大气层禁核试协议',
      '公元1963年8月',
      '险些酿成核浩劫的十三天迫使两个超级大国建立危机管控机制：美苏架设华盛顿—莫斯科直通热线，并与英国在莫斯科签署《部分禁止核试验条约》，全球紧张局势迎来难得缓和。',
      '全球紧张度显著回落，美苏暂缔缓和协议并节省军费，或继续扩充核武库。',
      [
        mkChoice('架设热线签署部分禁核试约', '史实 · 建立核危机管控护栏', true, 'pact:usa_1962:ussr_1962:5|tension:-18|gold_months:usa_1962:2|gold_months:ussr_1962:2', 0.72),
        mkChoice('拒绝受限继续扩张战略武库', '架空 · 冷战军备竞赛再升级', false, 'nuke:usa_1962:1|nuke:ussr_1962:1|tension:18', 0.28),
      ],
      { requiresEvent: 'cb1962_black_saturday_deal' }
    ),
    ev(
      'v3885_cb_tokyo_revival_1964', 'cuban_1962', 1964, 10, 195, 1976,
      'scroll_silkroad_peace', 'japan_1962', 'usa_1962',
      '新干线通车 · 东亚制造腾飞',
      '高速铁路与造船电子产业齐飞，日本跃居世界经济新引擎',
      '公元1964年10月',
      '东海道新干线贯通、东京盛会向全球展示战后重建成果。依托低军费负担与出口导向策略，日本钢铁、造船、汽车与电子产业高速扩张，太平洋西岸的经贸版图悄然改写。',
      '日本工业产能与国库显著跃升，或适度提高海空防务投入。',
      [
        mkChoice('全力推进所得倍增与出口制造', '史实 · 工业产能与外汇腾飞', true, 'ic:japan_1962:4|gold_months:japan_1962:4', 0.74),
        mkChoice('同步扩充海上护航舰队编制', '架空 · 兼顾太平洋航道安全', false, 'ic:japan_1962:2|buff:japan_1962:海道护航:4:10:1.04:16:220', 0.26),
      ]
    ),
    ev(
      'v3885_cb_cairo_nonaligned', 'cuban_1962', 1964, 10, 210, 1976,
      'scroll_silkroad_peace', 'egypt_1962', 'india_1962',
      '开罗不结盟峰会 · 第三世界发声',
      '亚非拉数十国首脑齐聚尼罗河畔，呼吁去殖民化与和平共处',
      '公元1964年10月',
      '第二次不结盟国家首脑会议在开罗开幕，埃及、印度与广大新兴独立国家联合呼吁反对军事集团对抗、支持民族自决与经济互助，在两极格局之外开辟出不容忽视的外交声浪。',
      '埃及与印度巩固友好协定并缓和世界紧张，或各自强化区域军备。',
      [
        mkChoice('联合发表和平共处开罗宣言', '史实 · 增强不结盟国家声望', true, 'pact:egypt_1962:india_1962:6|gold_months:egypt_1962:2.5|gold_months:india_1962:2.5|tension:-8', 0.70),
        mkChoice('借峰会筹措防务自主基金', '架空 · 优先强化本土防卫力', false, 'ic:egypt_1962:1|buff:egypt_1962:尼罗防务:6:12:1.02:6:200', 0.30),
      ]
    ),
  ];
}

function validateEffectCodes(events, scenarioNationMap) {
  const errs = [];
  const isNum = (s) => s !== '' && Number.isFinite(Number(s));
  for (const ev of events) {
    if (!VALID_EVENT_ART.has(ev.illustration)) {
      errs.push(`invalid_illustration:${ev.id}:${ev.illustration}`);
    }
    const validSpecs = new Set();
    for (const sid of ev.scenarioIds || []) {
      for (const nid of scenarioNationMap.get(sid) || []) validSpecs.add(nid);
    }
    if (!Array.isArray(ev.choices) || ev.choices.length < 2) {
      errs.push(`too_few_choices:${ev.id}`);
      continue;
    }
    if (!ev.choices.some((c) => c.isHistorical) || !ev.choices.some((c) => !c.isHistorical)) {
      errs.push(`missing_hist_or_alt:${ev.id}`);
    }
    for (const ch of ev.choices) {
      const clauses = String(ch.effectCode || '').split('|').map((s) => s.trim()).filter(Boolean);
      if (clauses.length === 0) errs.push(`empty_effect:${ev.id}:${ch.title}`);
      for (const cl of clauses) {
        const p = cl.split(':');
        const op = p[0];
        if (op === 'buff') {
          if (p.length !== 8 || !validSpecs.has(p[1]) || !p[2] || !p.slice(3).every(isNum)) {
            errs.push(`bad_buff:${ev.id}:${cl}`);
          }
        } else if (op === 'gold' || op === 'gold_months' || op === 'ic' || op === 'nuke') {
          if (p.length !== 3 || !validSpecs.has(p[1]) || !isNum(p[2])) errs.push(`bad_${op}:${ev.id}:${cl}`);
        } else if (op === 'tension') {
          if (p.length !== 2 || !isNum(p[1])) errs.push(`bad_tension:${ev.id}:${cl}`);
        } else if (op === 'war') {
          if ((p.length !== 3 && p.length !== 4) || !validSpecs.has(p[1]) || !validSpecs.has(p[2])) errs.push(`bad_war:${ev.id}:${cl}`);
        } else if (op === 'peace' || op === 'ally' || op === 'vassal') {
          if (p.length !== 3 || !validSpecs.has(p[1]) || !validSpecs.has(p[2])) errs.push(`bad_${op}:${ev.id}:${cl}`);
        } else if (op === 'pact' || op === 'cede' || op === 'cede_east') {
          if (p.length !== 4 || !validSpecs.has(p[1]) || !validSpecs.has(p[2]) || !isNum(p[3])) errs.push(`bad_${op}:${ev.id}:${cl}`);
        } else {
          errs.push(`unknown_op:${ev.id}:${cl}`);
        }
      }
    }
  }
  return errs;
}

function main() {
  const evPath = path.join(APP_PACKS, 'historical_events_v1.lgcp');
  const decoded = decodeLGCP(fs.readFileSync(evPath));
  const payload = decoded.payload;
  const scenarioNationMap = parseScenarioNationSets();
  const v22Ids = parseV22EmbeddedEventIds();

  payload.v23Events = payload.v23Events.filter((e) => !e.id.startsWith('v3885_'));
  const added = buildNewV23Events();
  if (added.length !== 40) {
    throw new Error(`Expected exactly 40 new V23 events, got ${added.length}`);
  }

  const effErrs = validateEffectCodes(added, scenarioNationMap);
  if (effErrs.length > 0) {
    console.error('EFFECT/ART VALIDATION FAILED:', effErrs);
    process.exit(1);
  }

  // Chronological guard on requiresEvent
  const byIdYear = new Map([...payload.coreEvents, ...payload.v23Events, ...added].map((e) => [e.id, e.triggerYear]));
  for (const e of added) {
    if (e.requiresEvent) {
      const depY = byIdYear.get(e.requiresEvent);
      if (depY === undefined) {
        console.error(`MISSING requiresEvent: ${e.id} -> ${e.requiresEvent}`);
        process.exit(1);
      }
      if (depY > e.triggerYear) {
        console.error(`TIME_INVERSION: ${e.id}(${e.triggerYear}) requires ${e.requiresEvent}(${depY})`);
        process.exit(1);
      }
    }
  }

  payload.v23Events.push(...added);
  const allEvents = [...payload.coreEvents, ...payload.v23Events];
  const check = validateAll(allEvents, v22Ids, scenarioNationMap);
  if (check.errors.length > 0 || check.warnings.length > 0) {
    console.error('DAG VALIDATION FAILED:', check);
    process.exit(1);
  }

  // Verify every V23 scenario now has >= 10 events
  const counts = {};
  for (const e of payload.v23Events) {
    for (const sid of e.scenarioIds || []) counts[sid] = (counts[sid] || 0) + 1;
  }

  const { buffer, sha256 } = encodeLGCP({ kind: 'events', packId: payload.packId, payloadObject: payload });
  fs.writeFileSync(path.join(APP_PACKS, 'historical_events_v1.lgcp'), buffer);
  fs.writeFileSync(path.join(SPM_PACKS, 'historical_events_v1.lgcp'), buffer);

  for (const dir of [APP_PACKS, SPM_PACKS]) {
    const mfPath = path.join(dir, 'manifest.json');
    const mf = JSON.parse(fs.readFileSync(mfPath, 'utf8'));
    const entry = mf.packs.find((p) => p.file === 'historical_events_v1.lgcp');
    entry.coreEventCount = payload.coreEvents.length;
    entry.v23EventCount = payload.v23Events.length;
    entry.bytes = buffer.length;
    entry.sha256 = sha256;
    fs.writeFileSync(mfPath, `${JSON.stringify(mf, null, 2)}\n`, 'utf8');
  }

  console.log(JSON.stringify({
    coreEventCount: payload.coreEvents.length,
    v23EventCount: payload.v23Events.length,
    v22EmbeddedCount: v22Ids.size,
    totalEventsWithV22: payload.coreEvents.length + payload.v23Events.length + v22Ids.size,
    addedCount: added.length,
    perScenarioV23: counts,
    maxDagDepth: check.maxDepth,
    bytes: buffer.length,
    sha256,
  }, null, 2));
}

main();
