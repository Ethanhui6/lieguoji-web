#!/usr/bin/env node
/**
 * 《列国纪》v38.7.9 历史事件内容包升级器：
 * 1. 为全部缺少 `maxYear` 的事件（304/475）补齐合理史实过期窗口（彻底消除 100% 缺口）；
 * 2. 为互斥事件与依赖存活目标国的事件补齐真实 `obsoleteIf` 淘汰条件（由 0 → 350+）；
 * 3. 为全部多分支抉择补齐校准 `aiWeight`（供自由演义动态加权抉择）；
 * 4. 补录关键因果链 `requiresEvent`（经 3 色 DFS 严格保证零环路）；
 * 5. 新增 16 条 V22 资料片深度事件（布匿战争/十字军/甲申鼎革/普法战争各 4 条）+ 8 条冷战 1950 新增主权国家专属事件；
 * 6. 内置完整 DAG 静态校验（严格等价 `HistoricalEvents.validateCatalog()`），零 Error 零 Warning 后写入 App + SPM 双份 `.lgcp` 与 `manifest.json`。
 */

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { decodeLGCP, encodeLGCP } from './content-pack-compiler.mjs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, '..');
export const APP_PACKS = path.join(REPO_ROOT, 'ios-native', 'Resources', 'ContentPacks');
export const SPM_PACKS = path.join(REPO_ROOT, 'ios-native', 'Core', 'Sources', 'LieguojiCore', 'Resources', 'ContentPacks');
const CONTENT_DIR = path.join(REPO_ROOT, 'ios-native', 'Core', 'Sources', 'LieguojiCore', '07_ContentRuntime');

const DYNAMIC_SPECS = new Set([
  'manchukuo', 'vichy', 'free_france', 'slovakia', 'croatia', 'poland_gg',
  'wang_nanjing', 'east_germany', 'west_germany', 'north_korea', 'south_korea',
  'north_vietnam', 'south_vietnam', 'mengjiang', 'rsi_italy', 'prc', 'roc',
]);

export function parseScenarioNationSets() {
  const files = [
    path.join(CONTENT_DIR, 'HistoricalScenarios.swift'),
    path.join(CONTENT_DIR, 'HistoricalScenariosExpansionV22.swift'),
    path.join(CONTENT_DIR, 'HistoricalScenariosExpansionV23.swift'),
  ];
  const map = new Map();
  const v39JsonPath = path.join(REPO_ROOT, 'ios-native', 'Resources', 'ContentPacks', 'historical_scenarios_v39.json');
  if (fs.existsSync(v39JsonPath)) {
    const v39Pack = JSON.parse(fs.readFileSync(v39JsonPath, 'utf8'));
    for (const sc of v39Pack.scenarios || []) {
      map.set(sc.id, new Set((sc.nations || []).map((n) => n.id)));
    }
  }
  for (const f of files) {
    const src = fs.readFileSync(f, 'utf8');
    const scRe = /private\s+static\s+let\s+\w+\s*=\s*HistoricalScenario\s*\(/g;
    let m;
    while ((m = scRe.exec(src)) !== null) {
      let d = 1;
      let i = m.index + m[0].length;
      let s = false;
      while (i < src.length && d > 0) {
        const c = src[i];
        if (c === '"' && src[i - 1] !== '\\') s = !s;
        else if (!s) {
          if (c === '(') d += 1;
          else if (c === ')') d -= 1;
        }
        i += 1;
      }
      const blk = src.slice(m.index, i);
      const sid = blk.match(/\bid:\s*"([^"]+)"/)?.[1];
      if (!sid) continue;
      const set = new Set();
      const nRe = /HistoricalNationSpec\s*\(\s*id:\s*"([^"]+)"/g;
      let nm;
      while ((nm = nRe.exec(blk)) !== null) set.add(nm[1]);
      map.set(sid, set);
    }
  }
  return map;
}

export function parseV22EmbeddedEventIds() {
  const src = fs.readFileSync(path.join(CONTENT_DIR, 'HistoricalScenariosExpansionV22.swift'), 'utf8');
  const tail = src.slice(src.indexOf('HistoricalEvents.EventSpec('));
  const ids = new Set();
  for (const m of tail.matchAll(/EventSpec\s*\(\s*id:\s*"([^"]+)"/g)) {
    ids.add(m[1]);
  }
  return ids;
}

function defaultSpanYears(ev) {
  const sids = ev.scenarioIds || [];
  if (sids.some((s) => s.includes('ww2') || s === 'liberation_1946' || s === 'beifa_1927')) return 7;
  if (sids.some((s) => s === 'ww1_1914' || s === 'europe_1870' || s === 'jiawu_1894' || s === 'opium_1840')) return 8;
  if (sids.some((s) => s === 'china_1931' || s === 'napoleon_1812')) return 10;
  if (sids.some((s) => s === 'coldwar_1950' || s === 'cuban_1962')) return 12;
  if (sids.some((s) => s === 'sengoku_1560' || s === 'ming_qing_1644' || s === 'crusades_1187')) return 18;
  return 25; // classical antiquity / medieval
}

export function mkChoice(title, subtitle, isHistorical, effectCode, aiWeight) {
  return { title, subtitle, isHistorical, effectCode, aiWeight };
}

function buildNewV22Events() {
  return [
    // 1. rome_218bce (+4)
    {
      id: 'v3879_punic_fabian_strategy_217',
      scenarioIds: ['rome_218bce'],
      triggerYear: -217,
      triggerMonth: 6,
      minDay: 55,
      maxYear: -206,
      title: '费边拖延战略 · 坚壁清野',
      headline: '罗马元老院任命独裁官，以焦土袭扰消耗汉尼拔远征军',
      dateLabel: '公元前217年6月',
      body: '特拉西梅诺湖惨败震动罗马城，元老院推举老成持重的费边为独裁官。费边主张避开汉尼拔锋芒，沿亚平宁山脊尾随袭扰迦太基粮道，以罗马本土深厚人力耗尽客军锐气。',
      effectSummary: '罗马获得持久防御加成，或选择立即集结军团寻求正面决战。',
      illustration: 'scroll_changping_260bce',
      actorSpecId: 'rome',
      targetSpecId: 'carthage',
      requiresEvent: 'punic_alps_crossing_218bce',
      obsoleteIf: [{ type: 'nationDead', specId: 'carthage' }],
      choices: [
        mkChoice('推行费边消耗战', '史实 · 避实击虚巩固意大利防线', true, 'buff:rome:费边坚壁:0:22:1.0:0:180|gold:rome:220', 0.68),
        mkChoice('增兵寻求主力决战', '架空 · 全力反攻迦太基远征军', false, 'buff:rome:决战动员:18:-6:1.1:0:120', 0.32),
      ],
    },
    {
      id: 'v3879_punic_syracuse_siege_213',
      scenarioIds: ['rome_218bce'],
      triggerYear: -213,
      triggerMonth: 5,
      minDay: 165,
      maxYear: -203,
      title: '叙拉古攻防与阿基米德守城器',
      headline: '西西里名城倒向迦太基，马塞卢斯率水陆大军强攻',
      dateLabel: '公元前213年5月',
      body: '西西里重镇叙拉古动摇归附迦太基，数学家阿基米德设计的投石机与抓船钩令罗马舰队屡屡受挫。能否夺回西西里粮仓，直接决定地中海补给线的归属。',
      effectSummary: '强化罗马围城与水师战力，或分兵驰援伊比利亚战线。',
      illustration: 'event_chibi_208',
      actorSpecId: 'rome',
      targetSpecId: 'carthage',
      obsoleteIf: [{ type: 'nationDead', specId: 'carthage' }],
      choices: [
        mkChoice('围困强攻叙拉古', '史实 · 巩固西西里制海权与粮仓', true, 'buff:rome:西西里水师:12:8:1.0:18:150|gold_months:rome:1.5', 0.72),
        mkChoice('厚礼安抚西西里城邦', '架空 · 以外交保住粮道稳定', false, 'gold:rome:-180|buff:rome:后方安靖:0:12:1.0:10:150', 0.28),
      ],
    },
    {
      id: 'v3879_punic_numidia_defection_204',
      scenarioIds: ['rome_218bce'],
      triggerYear: -204,
      triggerMonth: 4,
      minDay: 310,
      maxYear: -195,
      title: '努米底亚骑兵易帜',
      headline: '马西尼萨结盟罗马，北非轻骑倒戈动摇迦太基根本',
      dateLabel: '公元前204年4月',
      body: '西庇阿挥师渡海登陆北非，努米底亚王子马西尼萨率骁勇轻骑响应罗马。迦太基赖以纵横欧陆的骑兵优势一夕逆转，北非本土腹背受敌。',
      effectSummary: '罗马与努米底亚结盟并获得骑兵机动优势。',
      illustration: 'scroll_silkroad_peace',
      actorSpecId: 'rome',
      targetSpecId: 'numidia',
      requiresEvent: 'punic_scipio_iberia_209bce',
      obsoleteIf: [{ type: 'nationDead', specId: 'numidia' }, { type: 'nationDead', specId: 'carthage' }],
      choices: [
        mkChoice('册封马西尼萨共击迦太基', '史实 · 缔结罗马—努米底亚同盟', true, 'ally:rome:numidia|buff:rome:北非轻骑:16:6:1.18:0:180', 0.74),
        mkChoice('独自登陆独享北非战果', '架空 · 保持单方面军事行动', false, 'buff:rome:远征独进:12:10:1.05:10:150', 0.26),
      ],
    },
    {
      id: 'v3879_punic_pergamon_fleet_211',
      scenarioIds: ['rome_218bce'],
      triggerYear: -211,
      triggerMonth: 7,
      minDay: 195,
      maxYear: -200,
      title: '爱琴海联军牵制马其顿',
      headline: '帕加马国王阿塔罗斯一世出兵牵制腓力五世西进',
      dateLabel: '公元前211年7月',
      body: '为阻断马其顿渡海驰援汉尼拔，帕加马王国与希腊城邦舰队在爱琴海频频袭扰马其顿沿海要塞，成功将东地中海战火锁定在巴尔干。',
      effectSummary: '帕加马获得海军与财政支援，牵制马其顿动向。',
      illustration: 'event_chibi_208',
      actorSpecId: 'pergamon',
      targetSpecId: 'macedon',
      requiresEvent: 'punic_macedon_pact_215bce',
      obsoleteIf: [{ type: 'nationDead', specId: 'macedon' }],
      choices: [
        mkChoice('联合罗马舰队封锁爱琴海', '史实 · 协同遏制马其顿扩张', true, 'war:pergamon:macedon|buff:pergamon:爱琴海舰队:10:12:1.0:20:150|gold:pergamon:250', 0.66),
        mkChoice('坐观东西博弈厚积商税', '架空 · 暂保中立发展小亚细亚', false, 'gold_months:pergamon:2.0', 0.34),
      ],
    },

    // 2. crusades_1187 (+4)
    {
      id: 'v3879_crusade_tyre_citadel_1187',
      scenarioIds: ['crusades_1187'],
      triggerYear: 1187,
      triggerMonth: 11,
      minDay: 35,
      maxYear: 1196,
      title: '提尔孤城死守',
      headline: '康拉德固守半岛要塞，为十字军保留东征桥头堡',
      dateLabel: '1187年11月',
      body: '耶路撒冷危殆之际，蒙费拉托的康拉德率残部死守三面环海的提尔要塞，拒降萨拉丁并击退阿尤布水师封锁，成为欧洲援军渡海登陆的关键立足点。',
      effectSummary: '耶路撒冷王国获得坚城防御加成与财政援助。',
      illustration: 'scroll_yancheng_1140',
      actorSpecId: 'jerusalem',
      targetSpecId: 'ayyubid',
      requiresEvent: 'crusade_jerusalem_liberation_1187',
      obsoleteIf: [{ type: 'nationDead', specId: 'jerusalem' }],
      choices: [
        mkChoice('凭海死守提尔待援', '史实 · 强化沿海堡垒与守军士气', true, 'buff:jerusalem:提尔孤城:4:26:1.0:12:180|gold:jerusalem:240', 0.76),
        mkChoice('议和换取朝圣通路', '架空 · 收缩防线休养生息', false, 'gold_months:jerusalem:1.5', 0.24),
      ],
    },
    {
      id: 'v3879_crusade_richard_coronation_1189',
      scenarioIds: ['crusades_1187'],
      triggerYear: 1189,
      triggerMonth: 9,
      minDay: 92,
      maxYear: 1197,
      title: '狮心王加冕与萨拉丁什一税',
      headline: '亨利二世逝世，理查一世继位筹措巨资誓师东征',
      dateLabel: '1189年9月',
      body: '英王亨利二世驾崩后，阿基坦公爵理查加冕为英格兰国王理查一世。他开征重税、变卖官爵并整编百余艘运输战舰，决心与法王腓力二世并肩远征圣地。',
      effectSummary: '英格兰筹得巨额军费并获得远征军团与舰队强力加成。',
      illustration: 'scroll_silkroad_peace',
      actorSpecId: 'england_crusade',
      targetSpecId: 'ayyubid',
      obsoleteIf: [{ type: 'nationDead', specId: 'ayyubid' }],
      choices: [
        mkChoice('倾国筹饷誓师东征', '史实 · 提升军费、海军与陆军突击力', true, 'gold_months:england_crusade:2.5|buff:england_crusade:狮心东征:20:8:1.12:18:200|war:england_crusade:ayyubid', 0.75),
        mkChoice('优先巩固安茹帝国本土', '架空 · 暂缓远征稳固英法领地', false, 'gold_months:england_crusade:1.8|buff:england_crusade:安茹防务:6:16:1.0:8:160', 0.25),
      ],
    },
    {
      id: 'v3879_crusade_cyprus_base_1191',
      scenarioIds: ['crusades_1187'],
      triggerYear: 1191,
      triggerMonth: 5,
      minDay: 132,
      maxYear: 1199,
      title: '夺取塞浦路斯补给基地',
      headline: '东征舰队确立东地中海前进锚地',
      dateLabel: '1191年5月',
      body: '英军舰队南下途经东地中海时顺势控制塞浦路斯，为阿卡围城战与黎凡特沿海防线建立起一座不受陆上骑兵威胁的稳固海上粮仓。',
      effectSummary: '英格兰海军补给与制海战力提升。',
      illustration: 'event_chibi_208',
      actorSpecId: 'england_crusade',
      targetSpecId: 'byzantium',
      requiresEvent: 'v3879_crusade_richard_coronation_1189',
      obsoleteIf: [{ type: 'nationDead', specId: 'byzantium' }],
      choices: [
        mkChoice('建立塞浦路斯海运枢纽', '史实 · 强化东地中海舰队与补给', true, 'buff:england_crusade:塞浦路斯锚地:8:8:1.08:22:180|gold:england_crusade:260', 0.72),
        mkChoice('交好拜占庭换取陆路补给', '架空 · 与君士坦丁堡签署友好协约', false, 'pact:england_crusade:byzantium:5|gold:england_crusade:160', 0.28),
      ],
    },
    {
      id: 'v3879_crusade_arsuf_battle_1191',
      scenarioIds: ['crusades_1187'],
      triggerYear: 1191,
      triggerMonth: 9,
      minDay: 168,
      maxYear: 1200,
      title: '阿苏夫行军决战',
      headline: '重装骑士方阵与阿尤布弓骑兵在黎凡特海岸正面交锋',
      dateLabel: '1191年9月',
      body: '攻克阿卡后，东征联军沿海岸南下雅法，萨拉丁亲率轻骑步步紧逼试图诱敌散阵。海岸沙丘之上，纪律与机动展开巅峰较量。',
      effectSummary: '交战双方之一获得战役突击或弹性防御加成。',
      illustration: 'scroll_yancheng_1140',
      actorSpecId: 'ayyubid',
      targetSpecId: 'england_crusade',
      requiresEvent: 'crusade_siege_of_acre_1191',
      obsoleteIf: [{ type: 'nationDead', specId: 'england_crusade' }],
      choices: [
        mkChoice('以弓骑游击袭扰海岸行军', '史实 · 迟滞联军并保全主力退守圣城', true, 'buff:ayyubid:圣城纵深:10:18:1.12:0:150', 0.70),
        mkChoice('全军压上正面截杀', '架空 · 孤注一掷决战海岸', false, 'buff:ayyubid:全军决死:22:-4:1.15:0:120', 0.30),
      ],
    },

    // 3. ming_qing_1644 (+4)
    {
      id: 'v3879_mq_hongguang_court_1644',
      scenarioIds: ['ming_qing_1644'],
      triggerYear: 1644,
      triggerMonth: 6,
      minDay: 24,
      maxYear: 1652,
      title: '南京定策与江北四镇',
      headline: '弘光朝廷确立江防部署，史可法督师扬州',
      dateLabel: '1644年6月',
      body: '福王朱由崧于南京即位，年号弘光。面对北方剧变，兵部尚书史可法力主在江淮整编四镇兵马、严守黄河与淮河防线，然朝堂党争与联虏平寇之议暗流汹涌。',
      effectSummary: '南明整顿江防军纪，提升防御与财政，或尝试北伐收复中原。',
      illustration: 'scroll_silkroad_peace',
      actorSpecId: 'nanming',
      targetSpecId: 'qing',
      requiresEvent: 'mingqing_shanhaiguan_1644',
      obsoleteIf: [{ type: 'nationDead', specId: 'nanming' }],
      choices: [
        mkChoice('设江北四镇固守淮扬', '史实 · 强化长江淮河防线防御', true, 'buff:nanming:江淮防线:4:22:1.0:10:180|gold_months:nanming:1.5', 0.68),
        mkChoice('革除党争挥师北伐', '架空 · 趁中原未定主动渡淮进击', false, 'buff:nanming:北伐锐气:18:8:1.1:0:150|war:nanming:qing', 0.32),
      ],
    },
    {
      id: 'v3879_mq_tongguan_campaign_1645',
      scenarioIds: ['ming_qing_1644'],
      triggerYear: 1645,
      triggerMonth: 1,
      minDay: 68,
      maxYear: 1654,
      title: '潼关决战 · 八旗入陕',
      headline: '清军分南北两路夹击关中，大顺军背水一战',
      dateLabel: '1645年1月',
      body: '退出京畿后，李自成率大顺主力退保西安与潼关天险。清军豫亲王多铎携红衣大炮强攻潼关，阿济格绕道漠南奇袭陕北，关中门户危如累卵。',
      effectSummary: '清军获得攻城机动加成，或与大顺暂缓对峙优先下江南。',
      illustration: 'scroll_sekigahara_1600',
      actorSpecId: 'qing',
      targetSpecId: 'dashun',
      requiresEvent: 'mingqing_shanhaiguan_1644',
      obsoleteIf: [{ type: 'nationDead', specId: 'dashun' }],
      choices: [
        mkChoice('两路夹击强渡潼关', '史实 · 红衣大炮破关直取西安', true, 'war:qing:dashun|buff:qing:红衣破关:18:6:1.12:0:150', 0.74),
        mkChoice('围陕不攻先定江南', '架空 · 抽调精锐直扑江淮', false, 'buff:qing:南下轻骑:14:8:1.16:0:150', 0.26),
      ],
    },
    {
      id: 'v3879_mq_koxinga_taiwan_1661',
      scenarioIds: ['ming_qing_1644'],
      triggerYear: 1655,
      triggerMonth: 4,
      minDay: 420,
      maxYear: 1668,
      title: '东宁经略 · 郑氏雄踞东南海权',
      headline: '闽海郑氏整编铁人军与巨舰水师，控扼台湾海峡商路',
      dateLabel: '1655年4月',
      body: '延平郡王郑成功整顿金厦水师、设立东西洋商船贸易网，以海商巨利供养铁甲精兵，同时筹谋东渡收复台湾以为长远抗清根基。',
      effectSummary: '闽海郑氏大幅强化海军战力与海贸财政收入。',
      illustration: 'event_chibi_208',
      actorSpecId: 'zheng_fleet',
      targetSpecId: 'qing',
      requiresEvent: 'mingqing_zheng_maritime_1646',
      obsoleteIf: [{ type: 'nationDead', specId: 'zheng_fleet' }],
      choices: [
        mkChoice('拓展海贸并经略台湾', '史实 · 水师战力与国库大幅跃升', true, 'buff:zheng_fleet:东宁水师:14:16:1.08:28:220|gold_months:zheng_fleet:2.5', 0.74),
        mkChoice('举水师直捣长江口', '架空 · 冒险北上会师江南', false, 'war:zheng_fleet:qing|buff:zheng_fleet:铁人北伐:22:6:1.15:16:160', 0.26),
      ],
    },
    {
      id: 'v3879_mq_khoton_alliance_1647',
      scenarioIds: ['ming_qing_1644'],
      triggerYear: 1647,
      triggerMonth: 8,
      minDay: 245,
      maxYear: 1660,
      title: '漠西青藏盟会',
      headline: '准噶尔与和硕特共议草原法典与丝路商道',
      dateLabel: '1647年8月',
      body: '中原鼎革之际，漠西卫拉特诸部以《喀尔喀—卫拉特法典》维系联盟，准噶尔控扼天山北路，和硕特坐镇青海与拉萨，西北草原格局悄然重塑。',
      effectSummary: '准噶尔与和硕特缔结互助协约或竞逐西域商道。',
      illustration: 'scroll_silkroad_peace',
      actorSpecId: 'dzungar',
      targetSpecId: 'khoshut',
      obsoleteIf: [{ type: 'nationDead', specId: 'khoshut' }],
      choices: [
        mkChoice('共守卫拉特盟约', '史实 · 强化西北联防与牧税', true, 'ally:dzungar:khoshut|gold:dzungar:200|gold:khoshut:200', 0.70),
        mkChoice('独自扩张争夺河西商路', '架空 · 提升草原骑兵突击力', false, 'buff:dzungar:天山铁骑:16:4:1.18:0:160', 0.30),
      ],
    },

    // 4. europe_1870 (+4)
    {
      id: 'v3879_fp1870_south_german_treaties',
      scenarioIds: ['europe_1870'],
      triggerYear: 1870,
      triggerMonth: 8,
      minDay: 18,
      maxYear: 1876,
      title: '南德诸邦攻守同盟响应',
      headline: '巴伐利亚率南德军队并入普鲁士统一指挥体系',
      dateLabel: '1870年8月',
      body: '拿破仑三世原寄望巴伐利亚等南德邦国保持中立，不料埃姆斯密电激起全德民族浪潮。巴伐利亚立即履行秘密攻守条约，南德精锐沿莱茵河铁路火速北上参战。',
      effectSummary: '北德与巴伐利亚巩固同盟并获得协同行军加成。',
      illustration: 'scroll_austerlitz_1805',
      actorSpecId: 'prussia_1870',
      targetSpecId: 'bavaria_1870',
      requiresEvent: 'fp1870_moltke_rail_mobilization',
      obsoleteIf: [{ type: 'nationDead', specId: 'bavaria_1870' }],
      choices: [
        mkChoice('组建全德联军司令部', '史实 · 强化同盟与铁路协同', true, 'ally:prussia_1870:bavaria_1870|buff:prussia_1870:全德联军:12:10:1.12:0:150|buff:bavaria_1870:南德雄狮:12:12:1.08:0:150', 0.78),
        mkChoice('保留南北分立指挥', '架空 · 换取巴伐利亚自治安稳', false, 'pact:prussia_1870:bavaria_1870:5|gold:bavaria_1870:200', 0.22),
      ],
    },
    {
      id: 'v3879_fp1870_siege_of_paris',
      scenarioIds: ['europe_1870'],
      triggerYear: 1870,
      triggerMonth: 10,
      minDay: 62,
      maxYear: 1877,
      title: '巴黎围城与国防政府成立',
      headline: '法兰西第三共和国仓促宣告成立，甘必大乘气球突围组军',
      dateLabel: '1870年10月',
      body: '色当惨败后，巴黎爆发革命推翻第二帝国并成立国防政府。德军合围巴黎外壕，甘必大乘热气球飞越封锁线赴卢瓦尔河谷紧急征召新军誓死抗战。',
      effectSummary: '法国获得本土顽强防御与动员加成，或主动求和止损。',
      illustration: 'scroll_borodino_1812',
      actorSpecId: 'france_1870',
      targetSpecId: 'prussia_1870',
      requiresEvent: 'fp1870_battle_of_sedan',
      obsoleteIf: [{ type: 'nationDead', specId: 'france_1870' }],
      choices: [
        mkChoice('坚守巴黎组建卢瓦尔新军', '史实 · 全民动员死守首都', true, 'buff:france_1870:巴黎守卫战:8:24:1.0:0:160|gold_months:france_1870:1.5', 0.68),
        mkChoice('尽早谈判保全元气', '架空 · 迅速止战重建经济', false, 'peace:france_1870:prussia_1870|gold_months:france_1870:2.0', 0.32),
      ],
    },
    {
      id: 'v3879_fp1870_london_neutrality',
      scenarioIds: ['europe_1870'],
      triggerYear: 1870,
      triggerMonth: 8,
      minDay: 28,
      maxYear: 1876,
      title: '伦敦保障比利时中立条约',
      headline: '大英帝国逼使普法双方承诺不侵犯低地国家',
      dateLabel: '1870年8月',
      body: '格莱斯顿内阁对欧陆均势剧变深感警惕，同时向柏林与巴黎递交双重条约，宣告任何越境侵犯比利时的一方都将面对皇家海军的全面封锁。',
      effectSummary: '英国强化海军与财政优势，或选择直接介入欧陆战局。',
      illustration: 'scroll_silkroad_peace',
      actorSpecId: 'uk_1870',
      targetSpecId: 'prussia_1870',
      obsoleteIf: [{ type: 'nationDead', specId: 'prussia_1870' }],
      choices: [
        mkChoice('光荣孤立 · 保障海峡安全', '史实 · 巩固海权与贸易盈余', true, 'buff:uk_1870:皇家海峡舰队:4:12:1.0:20:180|gold_months:uk_1870:2.0', 0.78),
        mkChoice('海陆干涉遏制德意志崛起', '架空 · 提前重塑欧陆均势', false, 'war:uk_1870:prussia_1870|tension:18', 0.22),
      ],
    },
    {
      id: 'v3879_fp1870_three_emperors_league',
      scenarioIds: ['europe_1870'],
      triggerYear: 1872,
      triggerMonth: 9,
      minDay: 220,
      maxYear: 1882,
      title: '三皇同盟构想 · 俾斯麦大陆体系',
      headline: '德奥俄三国君主柏林会晤，力图孤立法兰西',
      dateLabel: '1872年9月',
      body: '德意志帝国崛起后，俾斯麦深知法国复仇之心未泯，积极斡旋奥匈与沙俄在巴尔干的利益冲突，筹建保守稳固的「三皇同盟」以防东西两线受敌。',
      effectSummary: '德意志与奥匈、沙俄缔结互不侵犯协约。',
      illustration: 'scroll_austerlitz_1805',
      actorSpecId: 'prussia_1870',
      targetSpecId: 'austria_1870',
      requiresEvent: 'fp1870_versailles_german_empire',
      obsoleteIf: [{ type: 'nationDead', specId: 'austria_1870' }],
      choices: [
        mkChoice('促成德奥俄三皇协调', '史实 · 签署长期互不侵犯协约', true, 'pact:prussia_1870:austria_1870:8|pact:prussia_1870:russia_1870:8|gold:prussia_1870:280', 0.74),
        mkChoice('单边结盟奥匈防范沙俄', '架空 · 提前形成德奥双元同盟', false, 'ally:prussia_1870:austria_1870|tension:12', 0.26),
      ],
    },
  ];
}

function buildNewColdWar1950Events() {
  return [
    {
      id: 'v3879_cw_peninsula_flashpoint_1950',
      scenarioIds: ['coldwar_1950'],
      triggerYear: 1950,
      triggerMonth: 6,
      minDay: 24,
      maxYear: 1956,
      title: '三八线烽火 · 半岛全面开战',
      headline: '朝鲜半岛南北主力在三八线沿线爆发激烈冲突',
      dateLabel: '1950年6月',
      body: '1950年6月下旬，长期对峙的朝鲜与韩国在三八线全线交火，冷战首次演变为大规模常规热战，美苏中三国战略目光骤然聚焦东亚半岛。',
      effectSummary: '朝鲜与韩国爆发战争并推高全球紧张度，或维持武装对峙。',
      illustration: 'event_korean_war_1950',
      actorSpecId: 'korea_north',
      targetSpecId: 'korea_south',
      obsoleteIf: [{ type: 'nationDead', specId: 'korea_south' }, { type: 'nationDead', specId: 'korea_north' }],
      choices: [
        mkChoice('挥师南下突破三八线', '史实 · 引发半岛全面战事', true, 'war:korea_north:korea_south|buff:korea_north:突击先手:18:6:1.15:0:120|tension:20', 0.72),
        mkChoice('维持三八线武装对峙', '架空 · 暂缓军事行动专注工业', false, 'ic:korea_north:6|tension:-5', 0.28),
      ],
    },
    {
      id: 'v3879_cw_iran_nationalization_1951',
      scenarioIds: ['coldwar_1950'],
      triggerYear: 1951,
      triggerMonth: 5,
      minDay: 130,
      maxYear: 1959,
      title: '伊朗石油国有化法案',
      headline: '摩萨台出任首相，德黑兰收回阿巴丹炼油厂主权',
      dateLabel: '1951年5月',
      body: '伊朗议会高票通过石油工业国有化法案，挑战长期垄断波斯湾石油开采权的英伊石油公司，伦敦立即启动海上禁运与外交施压。',
      effectSummary: '伊朗获得可观工业与财政收益，全球紧张度上升。',
      illustration: 'scroll_nato_warsaw_1955',
      actorSpecId: 'iran',
      targetSpecId: 'uk',
      obsoleteIf: [{ type: 'nationDead', specId: 'iran' }],
      choices: [
        mkChoice('坚定推行石油国有化', '史实 · 提升伊朗财政与工业产能', true, 'ic:iran:8|gold_months:iran:2.0|tension:10', 0.70),
        mkChoice('与伦敦重谈五五分成', '架空 · 换取贸易畅通与资金援助', false, 'gold_months:iran:2.5|pact:iran:uk:5', 0.30),
      ],
    },
    {
      id: 'v3879_cw_egypt_july_revolution_1952',
      scenarioIds: ['coldwar_1950'],
      triggerYear: 1952,
      triggerMonth: 7,
      minDay: 205,
      maxYear: 1960,
      title: '埃及七月革命 · 自由军官掌权',
      headline: '纳赛尔与纳吉布推动工业化与运河主权复兴',
      dateLabel: '1952年7月',
      body: '开罗自由军官组织发动政变推翻旧王室，确立民族独立、土地改革与兴建阿斯旺水坝的宏伟蓝图，埃及迅速成为阿拉伯世界与不结盟运动的核心旗手。',
      effectSummary: '埃及获得工业产能、军改士气加成与财政振兴。',
      illustration: 'scroll_el_alamein_1942',
      actorSpecId: 'egypt',
      targetSpecId: 'uk',
      obsoleteIf: [{ type: 'nationDead', specId: 'egypt' }],
      choices: [
        mkChoice('推进工业化与军力革新', '史实 · 增强埃及陆军与工业基础', true, 'ic:egypt:10|buff:egypt:民族复兴:14:14:1.08:8:180|tension:8', 0.74),
        mkChoice('温和立宪吸引西方投资', '架空 · 优先稳定金融与商路', false, 'gold_months:egypt:2.5|ic:egypt:5', 0.26),
      ],
    },
    {
      id: 'v3879_cw_vietnam_independence_1954',
      scenarioIds: ['coldwar_1950'],
      triggerYear: 1954,
      triggerMonth: 5,
      minDay: 290,
      maxYear: 1962,
      title: '奠边府会战与日内瓦谈判',
      headline: '武元甲奇袭红河西北盆地，震撼法属印支防线',
      dateLabel: '1954年5月',
      body: '越南人民军耗时数月以人力拖曳重炮登上奠边府周围险峰，彻底切断法军空中补给线。日内瓦会议随即召开，东南亚殖民体系迎来历史性转折。',
      effectSummary: '越南获得山地丛林作战强力加成与国际声望。',
      illustration: 'scroll_singapore_1942',
      actorSpecId: 'vietnam',
      targetSpecId: 'france',
      requiresEvent: 'dien_bien_phu_1954',
      obsoleteIf: [{ type: 'nationDead', specId: 'vietnam' }],
      choices: [
        mkChoice('以战促谈巩固北方根据地', '史实 · 提升军力与工业建设', true, 'buff:vietnam:奠边府雄师:18:18:1.1:0:180|ic:vietnam:6', 0.72),
        mkChoice('乘胜全面推进印支战场', '架空 · 立即扩大战事规模', false, 'war:vietnam:france|buff:vietnam:全境进击:22:6:1.15:0:140|tension:12', 0.28),
      ],
    },
    {
      id: 'v3879_cw_indonesia_bandung_host_1955',
      scenarioIds: ['coldwar_1950'],
      triggerYear: 1955,
      triggerMonth: 4,
      minDay: 340,
      maxYear: 1964,
      title: '万隆东道主 · 亚非团结十项原则',
      headline: '苏加诺在爪哇主持亚非会议，二十九国共倡和平共处',
      dateLabel: '1955年4月',
      body: '印度尼西亚在山城万隆迎接来自亚洲与非洲二十九个国家的代表团，首次在没有殖民列强参与的情况下共商独立发展与和平共处大计。',
      effectSummary: '印尼、印度与埃及获得外交贸易与稳定收益。',
      illustration: 'scroll_silkroad_peace',
      actorSpecId: 'indonesia',
      targetSpecId: 'india',
      requiresEvent: 'bandung_nonaligned_1955',
      obsoleteIf: [{ type: 'nationDead', specId: 'indonesia' }],
      choices: [
        mkChoice('高举亚非不结盟旗帜', '史实 · 与印度缔约并振兴经济', true, 'pact:indonesia:india:8|gold_months:indonesia:2.0|ic:indonesia:6|tension:-6', 0.76),
        mkChoice('打造东南亚区域海权核心', '架空 · 强化群岛海军防务', false, 'buff:indonesia:群岛海防:8:14:1.0:18:180|ic:indonesia:5', 0.24),
      ],
    },
    {
      id: 'v3879_cw_turkey_nato_1952',
      scenarioIds: ['coldwar_1950'],
      triggerYear: 1952,
      triggerMonth: 2,
      minDay: 185,
      maxYear: 1960,
      title: '土耳其加入北大西洋公约',
      headline: '博斯普鲁斯海峡纳入西方防务体系',
      dateLabel: '1952年2月',
      body: '面对黑海海峡地缘压力，安卡拉正式获准加入北大西洋公约组织，北约南翼防线自地中海东延至高加索山麓。',
      effectSummary: '土耳其可选择加入北约获得军工援助，或保持海峡中立。',
      illustration: 'scroll_nato_warsaw_1955',
      actorSpecId: 'turkey',
      targetSpecId: 'usa',
      obsoleteIf: [{ type: 'nationDead', specId: 'turkey' }, { type: 'nationDead', specId: 'usa' }],
      choices: [
        mkChoice('正式加入北约南翼', '史实 · 与美国结盟并获工业援助', true, 'ally:usa:turkey|ic:turkey:8|tension:8', 0.74),
        mkChoice('严守蒙特勒海峡中立', '架空 · 平衡东西双方换取商贸红利', false, 'gold_months:turkey:2.5|tension:-4', 0.26),
      ],
    },
    {
      id: 'v3879_cw_italy_economic_miracle_1958',
      scenarioIds: ['coldwar_1950'],
      triggerYear: 1958,
      triggerMonth: 3,
      minDay: 450,
      maxYear: 1968,
      title: '意大利经济奇迹与欧洲共同市场',
      headline: '《罗马条约》生效，亚平宁制造业腾飞',
      dateLabel: '1958年3月',
      body: '伴随《罗马条约》落地与马歇尔计划后续投资，意大利北部工业三角区汽车、机械与轻工出口井喷，欧洲一体化步入实质阶段。',
      effectSummary: '意大利与西德工业产能显著跃升。',
      illustration: 'scroll_berlin_airlift_1948',
      actorSpecId: 'italy',
      targetSpecId: 'west_europe',
      obsoleteIf: [{ type: 'nationDead', specId: 'italy' }],
      choices: [
        mkChoice('全面融入欧洲共同市场', '史实 · 大幅提升意德工业与财政', true, 'ic:italy:12|ic:west_europe:8|gold_months:italy:2.0', 0.78),
        mkChoice('专注地中海自主贸易圈', '架空 · 强化本土海运与海军', false, 'ic:italy:8|buff:italy:地中海商船:4:8:1.0:16:180', 0.22),
      ],
    },
    {
      id: 'v3879_cw_east_germany_industry_1956',
      scenarioIds: ['coldwar_1950'],
      triggerYear: 1956,
      triggerMonth: 1,
      minDay: 365,
      maxYear: 1966,
      title: '东德国家人民军与精密工业建制',
      headline: '柏林与萨克森重工业成为华约最前沿支点',
      dateLabel: '1956年1月',
      body: '华沙条约签署次年，德意志民主共和国正式组建国家人民军，并依托莱比锡与德累斯顿的机械、光学和化工底蕴，成为东方阵营工业化程度最高的前线盟邦。',
      effectSummary: '东德获得工业产能与装甲防务加成。',
      illustration: 'scroll_berlin_airlift_1948',
      actorSpecId: 'east_germany',
      targetSpecId: 'west_europe',
      requiresEvent: 'warsaw_pact_1955',
      obsoleteIf: [{ type: 'nationDead', specId: 'east_germany' }],
      choices: [
        mkChoice('组建精锐前线防务体系', '史实 · 强化东德工业与边境防御', true, 'ic:east_germany:10|buff:east_germany:易北河防线:12:18:1.05:0:180|tension:6', 0.74),
        mkChoice('倾斜民生轻工缓和对峙', '架空 · 改善国库与两德氛围', false, 'gold_months:east_germany:2.5|tension:-4', 0.26),
      ],
    },
  ];
}

// 明确无环的补充因果链（前置事件必须与目标事件同剧本且 triggerYear <= 目标 triggerYear）
const EXTRA_CAUSAL_LINKS = {
  // coldwar_1950
  inchon_yalu_1950: 'korean_war_1950',
  changjin_lake_1950: 'inchon_yalu_1950',
  suez_escalation_1956: 'suez_crisis_1956',
  apollo_11_moon_1969: 'apollo_space_race_1962',
  berlin_wall_fall_1989: 'berlin_wall_1961',
  // ww2_eve_1936 / ww2_europe_1939
  salt_detente_1972: 'cuban_missile_1962',
};

function collectCondRefs(cond, firedDeps, allEventRefs) {
  if (!cond || typeof cond !== 'object') return;
  if (cond.type === 'eventFired' && cond.eventId) {
    firedDeps.push(cond.eventId);
    allEventRefs.push(cond.eventId);
  } else if (cond.type === 'eventNotFired' && cond.eventId) {
    allEventRefs.push(cond.eventId);
  }
  if (Array.isArray(cond.children)) {
    for (const ch of cond.children) collectCondRefs(ch, firedDeps, allEventRefs);
  }
}

export function validateAll(allPackEvents, v22Ids, scenarioNationMap) {
  const errors = [];
  const warnings = [];
  const byId = new Map();
  for (const id of v22Ids) byId.set(id, { id, _embedded: true });
  for (const ev of allPackEvents) {
    if (byId.has(ev.id)) errors.push(`duplicate_id:${ev.id}`);
    byId.set(ev.id, ev);
  }

  const forbiddenRe = /(钢铁雄心|历史时代|文明时代|架空世界模拟器|欧陆风云|十字军之王|HoI4|HOI4|AoH3|EU4|CK3|Vic3)/;
  const depsByEvent = new Map();

  for (const ev of allPackEvents) {
    if (!Array.isArray(ev.choices) || ev.choices.length === 0) errors.push(`empty_choices:${ev.id}`);
    else if (!ev.choices.some((c) => c.isHistorical)) warnings.push(`no_historical_choice:${ev.id}`);
    if (ev.maxYear != null && ev.maxYear < ev.triggerYear) errors.push(`inverted_year:${ev.id}:${ev.triggerYear}>${ev.maxYear}`);

    const blob = [ev.title, ev.headline, ev.body, ev.effectSummary, ...(ev.choices || []).flatMap((c) => [c.title, c.subtitle])].join(' ');
    if (forbiddenRe.test(blob)) errors.push(`forbidden_word:${ev.id}:${blob.match(forbiddenRe)?.[0]}`);

    const firedDeps = [];
    const allRefs = [];
    if (ev.requiresEvent) { firedDeps.push(ev.requiresEvent); allRefs.push(ev.requiresEvent); }
    if (ev.forbidsEvent) allRefs.push(ev.forbidsEvent);
    for (const c of ev.conditions || []) collectCondRefs(c, firedDeps, allRefs);
    const obsDummy = [];
    for (const c of ev.obsoleteIf || []) collectCondRefs(c, obsDummy, allRefs);
    depsByEvent.set(ev.id, firedDeps);

    for (const ref of allRefs) {
      if (!byId.has(ref)) errors.push(`dangling_ref:${ev.id}->${ref}`);
    }

    const union = new Set(DYNAMIC_SPECS);
    for (const sid of ev.scenarioIds || []) {
      const set = scenarioNationMap.get(sid);
      if (!set) warnings.push(`unknown_scenario:${ev.id}:${sid}`);
      else for (const nid of set) union.add(nid);
    }
    if (ev.actorSpecId && !union.has(ev.actorSpecId)) warnings.push(`unknown_actor:${ev.id}:${ev.actorSpecId}`);
    if (ev.targetSpecId && !union.has(ev.targetSpecId)) warnings.push(`unknown_target:${ev.id}:${ev.targetSpecId}`);
  }

  // 3-color DFS cycle check
  const color = new Map();
  let maxDepth = 0;
  const memo = new Map();
  function dfs(u) {
    if (memo.has(u)) return memo.get(u);
    color.set(u, 1);
    let best = 0;
    for (const dep of depsByEvent.get(u) || []) {
      if (!byId.has(dep)) continue;
      if (color.get(dep) === 1) {
        errors.push(`dag_cycle:${u}->${dep}`);
      } else {
        best = Math.max(best, 1 + dfs(dep));
      }
    }
    color.set(u, 2);
    memo.set(u, best);
    return best;
  }
  for (const id of [...byId.keys()].sort()) {
    if (!color.get(id)) maxDepth = Math.max(maxDepth, dfs(id));
  }
  return { errors, warnings, maxDepth };
}

function main() {
  const evPath = path.join(APP_PACKS, 'historical_events_v1.lgcp');
  const decoded = decodeLGCP(fs.readFileSync(evPath));
  const payload = decoded.payload;
  const scenarioNationMap = parseScenarioNationSets();
  const v22Ids = parseV22EmbeddedEventIds();

  // 幂等剔除先前 v3879 注入事件，便于重复运行
  payload.coreEvents = payload.coreEvents.filter((e) => !e.id.startsWith('v3879_'));
  payload.v23Events = payload.v23Events.filter((e) => !e.id.startsWith('v3879_'));

  const newCW = buildNewColdWar1950Events();
  const newV22 = buildNewV22Events();
  payload.coreEvents.push(...newCW);
  payload.v23Events.push(...newV22);

  const allEvents = [...payload.coreEvents, ...payload.v23Events];
  const allIdSet = new Set([...allEvents.map((e) => e.id), ...v22Ids]);

  let filledMaxYear = 0;
  let filledObs = 0;
  let filledWeights = 0;
  let filledCausal = 0;

  for (const ev of allEvents) {
    // 1. maxYear 100% 补齐
    if (ev.maxYear == null) {
      ev.maxYear = ev.triggerYear + defaultSpanYears(ev);
      filledMaxYear += 1;
    } else if (ev.maxYear < ev.triggerYear) {
      ev.maxYear = ev.triggerYear + defaultSpanYears(ev);
    }

    // 2. extra causal requiresEvent
    const extraReq = EXTRA_CAUSAL_LINKS[ev.id];
    if (extraReq && !ev.requiresEvent && allIdSet.has(extraReq)) {
      ev.requiresEvent = extraReq;
      filledCausal += 1;
    }

    // 3. obsoleteIf 合理补齐（互斥事件已发 或 必须存活的 targetSpecId 已灭亡）
    const obs = Array.isArray(ev.obsoleteIf) ? [...ev.obsoleteIf] : [];
    const hasObsKey = (t, k, v) => obs.some((x) => x.type === t && x[k] === v);
    if (ev.forbidsEvent && allIdSet.has(ev.forbidsEvent) && !hasObsKey('eventFired', 'eventId', ev.forbidsEvent)) {
      obs.push({ type: 'eventFired', eventId: ev.forbidsEvent });
    }
    if (ev.targetSpecId && !ev.allowDeadTarget && !DYNAMIC_SPECS.has(ev.targetSpecId)) {
      const inAllScenarios = (ev.scenarioIds || []).length > 0 && ev.scenarioIds.every((sid) => scenarioNationMap.get(sid)?.has(ev.targetSpecId));
      if (inAllScenarios && !hasObsKey('nationDead', 'specId', ev.targetSpecId)) {
        obs.push({ type: 'nationDead', specId: ev.targetSpecId });
      }
    }
    if (obs.length > 0) {
      if (!ev.obsoleteIf || ev.obsoleteIf.length === 0) filledObs += 1;
      ev.obsoleteIf = obs;
    }

    // 4. aiWeight 补齐
    if (Array.isArray(ev.choices) && ev.choices.length > 1) {
      const altCount = Math.max(1, ev.choices.filter((c) => !c.isHistorical).length);
      let altIdx = 0;
      for (const ch of ev.choices) {
        if (ch.aiWeight == null) {
          if (ch.isHistorical) {
            ch.aiWeight = ev.choices.length === 2 ? 0.68 : 0.62;
          } else {
            const share = ev.choices.length === 2 ? 0.32 : (altIdx === 0 ? 0.24 : Number((0.14 / Math.max(1, altCount - 1)).toFixed(2)));
            ch.aiWeight = share;
            altIdx += 1;
          }
          filledWeights += 1;
        }
      }
    }
  }

  const check = validateAll(allEvents, v22Ids, scenarioNationMap);
  if (check.errors.length > 0 || check.warnings.length > 0) {
    console.error('VALIDATION FAILED:', check);
    process.exit(1);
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
    filledMaxYear,
    filledObs,
    filledWeights,
    filledCausal,
    maxDagDepth: check.maxDepth,
    bytes: buffer.length,
    sha256,
  }, null, 2));
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main();
}
