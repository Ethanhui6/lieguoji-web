#!/usr/bin/env node
/**
 * 《列国纪》v39.0.4 全 25 部官方剧本史实编制（OOB）、名将提督与《全面抗战 1937》事件包编译器
 *
 * 1. 新增 `china_1937`（1937.7.7 全面抗战 · 卢沟桥事变）完整 19 势力真实名录（100+ 史实领袖/名将/提督/党派/世家/陆海军编制）；
 * 2. 全面补强 10 部核心优先剧本（china_1931 / ww2_europe_1939 / ww2_asia_1941 / liberation_1946 / ww1_1914 /
 *    jiawu_1894 / sanguo_208 / tang_755 / zhanguo_260bce / sengoku_1560）与其余 14 部全部官方剧本：
 *    - 全部 25 部剧本 100% 国家写入显式 `startingArmies` 与 `maxArmies`；
 *    - 释放 v39.0.3 真实海军强权加成（最高 1.35）与主力舰队编制，精准还原联合舰队、皇家海军、美国太平洋舰队、公海舰队、北洋水师与江东水师；
 *    - 为 12 部 V22/V23 扩展剧本大规模补齐 160+ 真实历史名将、名相、外交家与海军提督；
 * 3. 在 `historical_events_v1.lgcp` 中新增 10 条 `china_1937` 抗战全链事件（含上海/金山卫/青岛/厦门/广州/香港多路两栖登陆与统一战线），
 *    为 `china_1931` 新增开局抗战路线抉择并校准 `marco_polo_1937` / `songhu_1937` 统一战线联动与权重；
 * 4. 严格同步 App 与 SPM 双份 `.lgcp` 与 `manifest.json`（逐字节一致 + SHA-256 校验）。
 */

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { decodeLGCP, encodeLGCP } from './content-pack-compiler.mjs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, '..');
const APP_PACKS = path.join(REPO_ROOT, 'ios-native', 'Resources', 'ContentPacks');
const SPM_PACKS = path.join(REPO_ROOT, 'ios-native', 'Core', 'Sources', 'LieguojiCore', 'Resources', 'ContentPacks');

function p(name, surname, given, title, age, mil, adm, dip, cha, role = 'WarCommander', traits = ['BattleHardened'], relationNote = '', gender = 0) {
  return {
    name,
    surname,
    given,
    title,
    age,
    gender,
    military: mil,
    administrative: adm,
    diplomatic: dip,
    charisma: cha,
    traits,
    role,
    relationNote,
  };
}

function mkPower(opts) {
  return {
    industryIndex: opts.ind ?? 1.0,
    manpowerScale: opts.mp ?? 1.0,
    techMil: opts.tm ?? 4,
    techEco: opts.te ?? 4,
    techSta: opts.ts ?? 4,
    techNav: opts.tn ?? 3,
    fleetCount: opts.fc ?? 0,
    shipsPerFleet: opts.spf ?? 4,
    navalPowerBonus: opts.nb ?? 0.0,
    stateTraits: opts.traits ?? [],
    isLifetimeRuler: opts.life ?? false,
    termYears: opts.term ?? 8,
    startingNukes: opts.nukes ?? 0,
    nuclearProgress: opts.np ?? 0,
    startingReactors: opts.nr ?? 0,
    warSupport: opts.ws ?? 72,
    startingArmies: opts.sa ?? 3,
    maxArmies: opts.ma ?? Math.max((opts.sa ?? 3) + 2, Math.round((opts.sa ?? 3) * 1.85)),
  };
}

function addUniqueNotables(entry, extras) {
  if (!entry) return;
  if (!Array.isArray(entry.notables)) entry.notables = [];
  const seen = new Set(entry.notables.map((x) => x.name));
  if (entry.founder?.name) seen.add(entry.founder.name);
  for (const item of extras) {
    if (!seen.has(item.name)) {
      entry.notables.push(item);
      seen.add(item.name);
    }
  }
}

function patchPower(entry, patch) {
  if (!entry || !entry.power) return;
  Object.assign(entry.power, patch);
  if (entry.power.startingArmies != null && entry.power.maxArmies == null) {
    entry.power.maxArmies = Math.max(entry.power.startingArmies + 2, Math.round(entry.power.startingArmies * 1.85));
  }
}

// MARK: - 1. 全新旗舰剧本 `china_1937`（19 势力全实景名录）
function buildChina1937Roster() {
  return [
    {
      nationIndex: 0, // roc
      founder: p('蒋中正', '蒋', '中正', '军事委员会委员长', 49, 82, 80, 85, 84, 'Ruler', ['Stubborn', 'IronFist', 'Diplomatic'], '全民族抗战最高统帅'),
      successors: [p('林森', '林', '森', '国民政府主席', 69, 48, 82, 86, 86, 'Successor', ['Patient', 'Just'], '国民政府名义元首')],
      notables: [
        p('何应钦', '何', '应钦', '军政部长·参谋总长', 47, 82, 84, 78, 76, 'Chancellor', ['Administrator', 'Veteran'], '中央军政枢纽'),
        p('陈诚', '陈', '诚', '第十五集团军总司令', 39, 86, 82, 76, 80, 'WarCommander', ['BattleHardened', 'Brave'], '淞沪武汉主力名将'),
        p('薛岳', '薛', '岳', '第十九集团军总司令', 40, 93, 76, 72, 86, 'WarCommander', ['Tactician', 'BattleHardened', 'Brave'], '天炉战法长沙战神'),
        p('宋哲元', '宋', '哲元', '第二十九军军长', 51, 84, 74, 72, 82, 'WarCommander', ['Brave', 'Stubborn'], '卢沟桥守军主将'),
        p('张自忠', '张', '自忠', '第五十九军军长', 45, 92, 74, 72, 92, 'WarCommander', ['Brave', 'Beloved', 'BattleHardened'], '临沂枣宜忠烈名将'),
        p('卫立煌', '卫', '立煌', '第十四集团军总司令', 40, 89, 78, 76, 82, 'WarCommander', ['Tactician', 'Veteran'], '忻口会战与远征军名将'),
        p('顾祝同', '顾', '祝同', '第三战区副司令长官', 44, 80, 80, 76, 76, 'WarCommander', ['Patient', 'Veteran'], '淞沪江南战区重臣'),
        p('张治中', '张', '治中', '京沪警备司令长官', 46, 84, 80, 86, 82, 'Diplomat', ['Diplomatic', 'Brave'], '八一三淞沪主攻司令'),
        p('孙立人', '孙', '立人', '税警总团第四团团长', 36, 91, 78, 80, 86, 'WarCommander', ['Tactician', 'Genius'], '现代化练兵名将'),
        p('杜聿明', '杜', '聿明', '装甲兵团团长', 33, 88, 76, 72, 80, 'WarCommander', ['Tactician', 'BattleHardened'], '机械化第五军名将'),
        p('胡宗南', '胡', '宗南', '第一军军长', 41, 80, 74, 70, 78, 'WarCommander', ['Stubborn', 'IronFist'], '中央军嫡系大将'),
        p('宋子文', '宋', '子文', '全国经济委员会常委', 42, 46, 88, 90, 82, 'Treasurer', ['Financier', 'Diplomatic'], '战时财政与外援统筹'),
        p('陈绍宽', '陈', '绍宽', '海军部部长·海军一级上将', 48, 80, 80, 78, 80, 'Admiral', ['ShipMaster', 'Brave'], '江阴海战誓死护江'),
        p('高志航', '高', '志航', '空军第四大队大队长', 30, 90, 66, 68, 88, 'WarCommander', ['Brave', 'Tactician'], '八一四笕桥空战英雄'),
      ],
      families: [
        { surname: '蒋', label: '黄埔中央系', influence: 90, relationToRuler: 92, isRuling: true },
        { surname: '宋', label: '江浙财团', influence: 78, relationToRuler: 84, isRuling: false },
        { surname: '陈', label: '土木系与党务派', influence: 74, relationToRuler: 80, isRuling: false },
      ],
      parties: [{ name: '中国国民党', seats: 84 }, { name: '救国会与民盟前身', seats: 16 }],
      power: mkPower({ ind: 1.95, mp: 3.1, tm: 4, te: 3, ts: 4, tn: 2, fc: 1, spf: 4, nb: -0.25, traits: ['Populous', 'Resilient'], life: false, term: 8, ws: 86, sa: 13, ma: 26 }),
      familyRelations: [],
      fixedEraName: '民国',
    },
    {
      nationIndex: 1, // cpc
      founder: p('毛泽东', '毛', '泽东', '中央军委主席', 43, 96, 92, 88, 96, 'Ruler', ['Genius', 'Strategist', 'Visionary', 'Beloved'], '《论持久战》提出者'),
      successors: [p('周恩来', '周', '恩来', '中央军委副主席', 39, 86, 95, 98, 95, 'Successor', ['Diplomatic', 'Administrator', 'Beloved'], '统战与政务奇才')],
      notables: [
        p('朱德', '朱', '德', '第八路军总指挥', 50, 94, 84, 82, 94, 'WarCommander', ['NaturalLeader', 'BattleHardened', 'Beloved'], '八路军总司令'),
        p('彭德怀', '彭', '德怀', '第八路军副总指挥', 38, 95, 78, 70, 88, 'WarCommander', ['Brave', 'Tactician', 'IronFist'], '百团大战前敌总指挥'),
        p('林彪', '林', '彪', '第一一五师师长', 29, 96, 72, 64, 80, 'WarCommander', ['Genius', 'Tactician', 'Strategist'], '平型关大捷主将'),
        p('刘伯承', '刘', '伯承', '第一二九师师长', 44, 95, 80, 74, 86, 'WarCommander', ['Genius', 'Strategist', 'Tactician'], '太行敌后机动名将'),
        p('贺龙', '贺', '龙', '第一二〇师师长', 41, 90, 76, 78, 90, 'WarCommander', ['Brave', 'Charismatic', 'BattleHardened'], '晋西北抗日主力'),
        p('徐向前', '徐', '向前', '第一二九师副师长', 35, 92, 74, 70, 82, 'WarCommander', ['Tactician', 'BattleHardened'], '响堂铺与神头岭名将'),
        p('聂荣臻', '聂', '荣臻', '第一一五师副师长', 37, 88, 88, 80, 86, 'Chancellor', ['Administrator', 'Strategist'], '晋察冀根据地缔造者'),
        p('叶挺', '叶', '挺', '新四军军长', 40, 91, 76, 76, 88, 'WarCommander', ['Brave', 'BattleHardened'], '江南铁军主帅'),
        p('粟裕', '粟', '裕', '新四军先遣支队副司令', 29, 96, 74, 68, 82, 'WarCommander', ['Genius', 'Tactician'], '华东机动战奇才'),
        p('周恩来', '周', '恩来', '中央军委副主席', 39, 86, 95, 98, 95, 'Diplomat', ['Diplomatic', 'Administrator'], '国共合作核心代表'),
      ],
      families: [{ surname: '延安', label: '抗日军政核心', influence: 92, relationToRuler: 96, isRuling: true }],
      parties: [{ name: '中国共产党', seats: 100 }],
      power: mkPower({ ind: 0.95, mp: 1.85, tm: 4, te: 3, ts: 5, tn: 1, fc: 0, spf: 0, nb: 0, traits: ['FieldCombatElite', 'Resilient'], life: true, term: 30, ws: 94, sa: 6, ma: 18 }),
      familyRelations: [],
    },
    {
      nationIndex: 2, // japan
      founder: p('裕仁', '', '裕仁', '天皇', 36, 76, 80, 72, 84, 'Ruler', ['Stubborn', 'Patient', 'NaturalLeader'], '昭和天皇'),
      successors: [p('明仁', '', '明仁', '皇太子', 4, 58, 80, 86, 84, 'Successor', ['Patient'], '皇太子')],
      notables: [
        p('近卫文麿', '近卫', '文麿', '内阁总理大臣', 45, 58, 80, 78, 80, 'Chancellor', ['Diplomatic', 'Ambitious'], '内阁首相'),
        p('寺内寿一', '寺内', '寿一', '华北方面军司令官', 57, 84, 78, 68, 76, 'WarCommander', ['IronFist', 'Hawkish'], '华北侵华主力司令'),
        p('松井石根', '松井', '石根', '上海派遣军司令官', 58, 82, 72, 66, 72, 'WarCommander', ['Hawkish', 'Stubborn'], '华东登陆主将'),
        p('板垣征四郎', '板垣', '征四郎', '第五师团长', 52, 86, 76, 66, 78, 'WarCommander', ['Hawkish', 'BattleHardened'], '精锐钢军师团长'),
        p('冈村宁次', '冈村', '宁次', '第二师团长', 53, 88, 82, 68, 76, 'WarCommander', ['Strategist', 'IronFist'], '侵华老牌参谋将领'),
        p('山下奉文', '山下', '奉文', '华北混成旅团长', 51, 91, 78, 66, 80, 'WarCommander', ['Tactician', 'BattleHardened'], '机动突击名将'),
        p('畑俊六', '畑', '俊六', '陆军大将', 57, 85, 80, 70, 76, 'WarCommander', ['Veteran', 'Patient'], '中支那派遣军后任司令'),
        p('山本五十六', '山本', '五十六', '海军次官·海军中将', 53, 94, 86, 78, 90, 'Admiral', ['Genius', 'ShipMaster', 'Strategist'], '帝国海军航空改革核心'),
        p('米内光政', '米内', '光政', '海军大臣·海军大将', 57, 86, 86, 80, 84, 'Admiral', ['ShipMaster', 'Administrator'], '帝国海军最高行政长官'),
        p('长谷川清', '长谷川', '清', '第三舰队司令长官', 54, 88, 78, 72, 80, 'Admiral', ['ShipMaster', 'Tactician'], '淞沪与长江口封锁登陆主将'),
        p('古贺峰一', '古贺', '峰一', '海军军令部次长', 52, 86, 82, 74, 78, 'Admiral', ['ShipMaster', 'Veteran'], '联合舰队战略谋士'),
        p('南云忠一', '南云', '忠一', '海军水雷战队司令', 50, 84, 74, 68, 78, 'Admiral', ['ShipMaster', 'Brave'], '机动舰队先锋提督'),
        p('丰田副武', '丰田', '副武', '第四舰队司令长官', 52, 85, 78, 70, 76, 'Admiral', ['ShipMaster', 'Hawkish'], '青岛与华北海岸封锁主将'),
      ],
      families: [
        { surname: '', label: '日本皇室', influence: 94, relationToRuler: 90, isRuling: true },
        { surname: '山本', label: '帝国海军省', influence: 86, relationToRuler: 80, isRuling: false },
        { surname: '寺内', label: '陆军统制派', influence: 88, relationToRuler: 72, isRuling: false },
      ],
      parties: [{ name: '军部统制派', seats: 55 }, { name: '立宪民政党', seats: 25 }, { name: '立宪政友会', seats: 20 }],
      power: mkPower({ ind: 3.9, mp: 1.65, tm: 6, te: 6, ts: 5, tn: 6, fc: 6, spf: 16, nb: 1.35, traits: ['FieldCombatElite', 'WellTrained', 'Conqueror'], life: true, term: 40, ws: 90, sa: 13, ma: 24 }),
      familyRelations: [{ surnameA: '寺内', surnameB: '山本', relation: -36 }],
      fixedEraName: '昭和',
    },
    {
      nationIndex: 3, // manchukuo
      founder: p('爱新觉罗·溥仪', '爱新觉罗', '溥仪', '傀儡皇帝', 31, 42, 50, 52, 54, 'Ruler', ['Stubborn'], '伪满洲国名义皇帝'),
      successors: [p('爱新觉罗·溥杰', '爱新觉罗', '溥杰', '皇弟', 30, 52, 58, 56, 58, 'Successor', ['Patient'], '储位人选')],
      notables: [
        p('张景惠', '张', '景惠', '国务总理大臣', 66, 52, 64, 60, 54, 'Chancellor', ['Patient'], '伪满国务总理'),
        p('于芷山', '于', '芷山', '治安部大臣', 58, 66, 60, 54, 58, 'WarCommander', ['Veteran'], '伪满军政官员'),
        p('吉兴', '吉', '兴', '第二军管区司令', 58, 64, 58, 52, 56, 'WarCommander', ['Veteran'], '伪满守备将领'),
      ],
      families: [{ surname: '爱新觉罗', label: '长春伪廷', influence: 62, relationToRuler: 80, isRuling: true }],
      parties: [{ name: '满洲国协和会', seats: 100 }],
      power: mkPower({ ind: 1.15, mp: 0.72, tm: 4, te: 4, ts: 3, tn: 2, fc: 0, spf: 0, nb: -0.2, traits: [], life: true, term: 30, ws: 46, sa: 4, ma: 8 }),
      familyRelations: [],
    },
    {
      nationIndex: 4, // mengjiang
      founder: p('德穆楚克栋鲁普', '博尔济吉特', '德王', '蒙疆联委会主席', 35, 58, 62, 66, 64, 'Ruler', ['Ambitious', 'Diplomatic'], '察北傀儡政权首脑'),
      successors: [p('李守信', '李', '守信', '蒙古军总司令', 45, 68, 56, 54, 60, 'Successor', ['Veteran'], '蒙疆伪军司令')],
      notables: [p('李守信', '李', '守信', '蒙古军总司令', 45, 68, 56, 54, 60, 'WarCommander', ['Veteran'], '察北骑兵部队')],
      families: [{ surname: '博尔济吉特', label: '锡盟王公', influence: 70, relationToRuler: 82, isRuling: true }],
      parties: [{ name: '蒙疆联委会', seats: 100 }],
      power: mkPower({ ind: 0.5, mp: 0.42, tm: 3, te: 3, ts: 3, tn: 1, fc: 0, spf: 0, nb: 0, life: false, term: 10, ws: 48, sa: 2, ma: 5 }),
      familyRelations: [],
    },
    {
      nationIndex: 5, // shanxi
      founder: p('阎锡山', '阎', '锡山', '第二战区司令长官', 53, 80, 86, 84, 78, 'Ruler', ['Financier', 'Administrator', 'Patient'], '太原兵工与晋绥主帅'),
      successors: [p('傅作义', '傅', '作义', '第七集团军总司令', 42, 91, 82, 78, 86, 'Successor', ['Tactician', 'BattleHardened', 'Brave'], '百灵庙与太原守城名将')],
      notables: [
        p('傅作义', '傅', '作义', '第三十五军军长', 42, 91, 82, 78, 86, 'WarCommander', ['Tactician', 'BattleHardened', 'Brave'], '抗日名将'),
        p('杨爱源', '杨', '爱源', '第六集团军总司令', 50, 78, 76, 74, 76, 'WarCommander', ['Veteran', 'Patient'], '晋绥老将'),
        p('王靖国', '王', '靖国', '第十九军军长', 44, 78, 72, 68, 74, 'WarCommander', ['Stubborn', 'Veteran'], '晋绥主力师长'),
        p('郝梦龄', '郝', '梦龄', '第九军军长', 39, 88, 72, 70, 86, 'WarCommander', ['Brave', 'BattleHardened'], '忻口殉国首任军长'),
      ],
      families: [{ surname: '阎', label: '晋绥集团', influence: 88, relationToRuler: 90, isRuling: true }],
      parties: [{ name: '牺盟会与晋绥系', seats: 100 }],
      power: mkPower({ ind: 1.05, mp: 0.92, tm: 4, te: 4, ts: 4, tn: 1, fc: 0, spf: 0, nb: 0, life: false, term: 12, ws: 84, sa: 4, ma: 9 }),
      familyRelations: [],
    },
    {
      nationIndex: 6, // shandong
      founder: p('韩复榘', '韩', '复榘', '山东省主席·第三集团军总司令', 47, 68, 72, 66, 68, 'Ruler', ['Stubborn', 'Veteran'], '主政山东'),
      successors: [p('孙桐萱', '孙', '桐萱', '第十二军军长', 42, 78, 72, 70, 76, 'Successor', ['Brave', 'Veteran'], '鲁军抗日主将')],
      notables: [
        p('孙桐萱', '孙', '桐萱', '第十二军军长', 42, 78, 72, 70, 76, 'WarCommander', ['Brave', 'Veteran'], '第三集团军副司令'),
        p('沈鸿烈', '沈', '鸿烈', '青岛市市长·海军中将', 54, 78, 82, 76, 78, 'Admiral', ['ShipMaster', 'Administrator'], '东北海军与青岛守备'),
        p('于学忠', '于', '学忠', '第五十一军军长', 46, 84, 76, 74, 80, 'WarCommander', ['BattleHardened', 'Brave'], '淮河与山东敌后主力'),
      ],
      families: [{ surname: '韩', label: '鲁省军政系', influence: 80, relationToRuler: 80, isRuling: true }],
      parties: [{ name: '鲁省政委会', seats: 100 }],
      power: mkPower({ ind: 0.9, mp: 0.88, tm: 3, te: 3, ts: 3, tn: 2, fc: 1, spf: 3, nb: -0.3, life: false, term: 8, ws: 72, sa: 3, ma: 7 }),
      familyRelations: [],
    },
    {
      nationIndex: 7, // guangxi
      founder: p('李宗仁', '李', '宗仁', '第五战区司令长官', 45, 92, 84, 84, 90, 'Ruler', ['Tactician', 'BattleHardened', 'NaturalLeader'], '台儿庄大捷总指挥'),
      successors: [p('白崇禧', '白', '崇禧', '副参谋总长·小诸葛', 44, 95, 86, 84, 88, 'Successor', ['Genius', 'Strategist', 'Tactician'], '抗战战略奇才')],
      notables: [
        p('白崇禧', '白', '崇禧', '副参谋总长', 44, 95, 86, 84, 88, 'Chancellor', ['Genius', 'Strategist', 'Tactician'], '小诸葛'),
        p('廖磊', '廖', '磊', '第二十一集团军总司令', 47, 86, 76, 72, 82, 'WarCommander', ['Brave', 'BattleHardened'], '桂军出师淞沪名将'),
        p('李品仙', '李', '品仙', '第十一集团军总司令', 47, 82, 76, 72, 78, 'WarCommander', ['Veteran', 'BattleHardened'], '桂军老将'),
        p('夏威', '夏', '威', '第四十八军军长', 44, 83, 74, 72, 78, 'WarCommander', ['Brave', 'Veteran'], '桂系核心宿将'),
      ],
      families: [{ surname: '李', label: '新桂系集团', influence: 90, relationToRuler: 94, isRuling: true }],
      parties: [{ name: '新桂系国民党', seats: 100 }],
      power: mkPower({ ind: 0.92, mp: 0.95, tm: 4, te: 3, ts: 4, tn: 1, fc: 0, spf: 0, nb: 0, traits: ['FieldCombatElite'], life: false, term: 10, ws: 90, sa: 4, ma: 9 }),
      familyRelations: [],
    },
    {
      nationIndex: 8, // sichuan
      founder: p('刘湘', '刘', '湘', '第七战区司令长官', 47, 84, 80, 78, 86, 'Ruler', ['BattleHardened', 'Brave', 'Veteran'], '誓言“敌军一日不退出国境，川军一日誓不还乡”'),
      successors: [p('邓锡侯', '邓', '锡侯', '第二十二集团军总司令', 48, 82, 78, 76, 80, 'Successor', ['Veteran', 'Brave'], '川军出川抗日主帅')],
      notables: [
        p('王铭章', '王', '铭章', '第一二二师师长', 44, 90, 72, 70, 92, 'WarCommander', ['Brave', 'Beloved', 'BattleHardened'], '滕县血战殉国名将'),
        p('邓锡侯', '邓', '锡侯', '第二十二集团军总司令', 48, 82, 78, 76, 80, 'WarCommander', ['Veteran', 'Brave'], '川军宿将'),
        p('孙震', '孙', '震', '第四十一军军长', 45, 84, 74, 72, 80, 'WarCommander', ['Brave', 'Stubborn'], '津浦北段苦战名将'),
        p('杨森', '杨', '森', '第二十军军长', 53, 82, 76, 74, 80, 'WarCommander', ['Brave', 'Veteran'], '淞沪大场血战将领'),
        p('唐式遵', '唐', '式遵', '第二十三集团军总司令', 53, 78, 74, 70, 74, 'WarCommander', ['Veteran'], '川军皖南主将'),
      ],
      families: [{ surname: '刘', label: '川康军事集团', influence: 86, relationToRuler: 88, isRuling: true }],
      parties: [{ name: '川康政委会', seats: 100 }],
      power: mkPower({ ind: 1.0, mp: 1.35, tm: 3, te: 3, ts: 3, tn: 1, fc: 0, spf: 0, nb: 0, traits: ['Populous'], life: false, term: 10, ws: 88, sa: 5, ma: 11 }),
      familyRelations: [],
    },
    {
      nationIndex: 9, // yunnan
      founder: p('龙云', '龙', '云', '云南省主席', 52, 83, 82, 80, 84, 'Ruler', ['BattleHardened', 'Veteran', 'Stubborn'], '云南王·倾力修筑滇缅公路'),
      successors: [p('卢汉', '卢', '汉', '第六十军军长', 42, 88, 78, 76, 84, 'Successor', ['Brave', 'BattleHardened'], '台儿庄禹王山血战名将')],
      notables: [
        p('卢汉', '卢', '汉', '第六十军军长', 42, 88, 78, 76, 84, 'WarCommander', ['Brave', 'BattleHardened'], '滇军精锐主帅'),
        p('孙渡', '孙', '渡', '第五十八军军长', 39, 84, 74, 72, 78, 'WarCommander', ['BattleHardened', 'Brave'], '长沙会战滇军名将'),
        p('安恩溥', '安', '恩溥', '第一八二师师长', 42, 82, 72, 70, 78, 'WarCommander', ['Brave'], '滇军悍将'),
      ],
      families: [{ surname: '龙', label: '滇系军政', influence: 88, relationToRuler: 92, isRuling: true }],
      parties: [{ name: '云南省政委会', seats: 100 }],
      power: mkPower({ ind: 0.72, mp: 0.78, tm: 3, te: 3, ts: 3, tn: 1, fc: 0, spf: 0, nb: 0, life: false, term: 10, ws: 84, sa: 3, ma: 7 }),
      familyRelations: [],
    },
    {
      nationIndex: 10, // ma_clique
      founder: p('马步芳', '马', '步芳', '青海省主席', 34, 82, 74, 72, 76, 'Ruler', ['BattleHardened', 'IronFist'], '青马主力'),
      successors: [p('马鸿逵', '马', '鸿逵', '宁夏省主席', 45, 78, 76, 72, 74, 'Successor', ['Stubborn', 'Veteran'], '宁马首脑')],
      notables: [
        p('马鸿逵', '马', '鸿逵', '第十七集团军总司令', 45, 78, 76, 72, 74, 'WarCommander', ['Stubborn', 'Veteran'], '宁夏绥西守军'),
        p('马鸿宾', '马', '鸿宾', '第八十一军军长', 53, 82, 78, 76, 80, 'WarCommander', ['Brave', 'Just'], '绥西抗日名将'),
        p('马彪', '马', '彪', '暂编骑兵第一师师长', 52, 85, 68, 66, 82, 'WarCommander', ['Brave', 'BattleHardened'], '淮阳抗日骑兵猛将'),
      ],
      families: [{ surname: '马', label: '西北诸马', influence: 88, relationToRuler: 86, isRuling: true }],
      parties: [{ name: '西北防务公署', seats: 100 }],
      power: mkPower({ ind: 0.62, mp: 0.72, tm: 3, te: 3, ts: 3, tn: 1, fc: 0, spf: 0, nb: 0, life: false, term: 12, ws: 78, sa: 3, ma: 7 }),
      familyRelations: [],
    },
    {
      nationIndex: 11, // xinjiang
      founder: p('盛世才', '盛', '世才', '新疆边防督办', 42, 76, 78, 76, 72, 'Ruler', ['Administrator', 'Stubborn'], '执掌新疆交通线'),
      successors: [p('盛世骥', '盛', '世骥', '机械化旅旅长', 34, 68, 66, 64, 66, 'Successor', ['Veteran'], '边防军官')],
      notables: [p('张培元', '张', '培元', '伊犁屯垦使', 43, 72, 68, 66, 70, 'WarCommander', ['Veteran'], '北疆驻军')],
      families: [{ surname: '盛', label: '迪化督办公署', influence: 82, relationToRuler: 86, isRuling: true }],
      parties: [{ name: '反帝联合会', seats: 100 }],
      power: mkPower({ ind: 0.55, mp: 0.48, tm: 3, te: 3, ts: 3, tn: 1, fc: 0, spf: 0, nb: 0, life: false, term: 12, ws: 60, sa: 2, ma: 5 }),
      familyRelations: [],
    },
    {
      nationIndex: 12, // tibet
      founder: p('热振呼图克图', '热振', '图旦绛白', '西藏摄政', 25, 60, 76, 76, 82, 'Ruler', ['Patient', 'Just'], '拉萨摄政'),
      successors: [p('达札·阿旺松绕', '达札', '阿旺松绕', '经师', 63, 56, 74, 72, 76, 'Successor', ['Patient'], '后任摄政')],
      notables: [p('朗顿·贡嘎旺秋', '朗顿', '贡嘎旺秋', '司伦', 30, 54, 76, 74, 74, 'Chancellor', ['Administrator'], '噶厦重臣')],
      families: [{ surname: '热振', label: '噶厦僧俗集团', influence: 84, relationToRuler: 88, isRuling: true }],
      parties: [{ name: '噶厦政府', seats: 100 }],
      power: mkPower({ ind: 0.35, mp: 0.38, tm: 2, te: 2, ts: 3, tn: 1, fc: 0, spf: 0, nb: 0, life: true, term: 20, ws: 45, sa: 2, ma: 4 }),
      familyRelations: [],
    },
    {
      nationIndex: 13, // uk_hk
      founder: p('郝德杰', '郝德杰', '安德鲁', '香港总督', 52, 68, 82, 80, 76, 'Ruler', ['Financier', 'Administrator'], '远东自由港总督'),
      successors: [p('罗富国', '罗富国', '杰弗里', '候任港督', 56, 66, 82, 80, 76, 'Successor', ['Administrator'], '港督继任')],
      notables: [
        p('查尔斯·利特尔', '利特尔', '查尔斯', '英国中国舰队司令', 55, 86, 78, 76, 80, 'Admiral', ['ShipMaster', 'Veteran'], '驻港远东海军'),
        p('莫德庇', '莫德庇', '克里斯托弗', '驻港英军司令', 46, 78, 74, 72, 76, 'WarCommander', ['Brave', 'Veteran'], '香港守备部队'),
      ],
      families: [{ surname: '香港', label: '远东港府', influence: 80, relationToRuler: 86, isRuling: true }],
      parties: [{ name: '港督行政局', seats: 100 }],
      power: mkPower({ ind: 0.85, mp: 0.35, tm: 5, te: 5, ts: 5, tn: 6, fc: 2, spf: 6, nb: 0.75, life: false, term: 6, ws: 60, sa: 1, ma: 3 }),
      familyRelations: [],
    },
    {
      nationIndex: 14, // portugal_macau
      founder: p('巴波沙', '巴波沙', '阿图尔', '澳门总督', 56, 58, 74, 78, 70, 'Ruler', ['Patient', 'Diplomatic'], '维持中立商埠'),
      successors: [p('戴思乐', '戴思乐', '加布里埃尔', '候任澳督', 50, 56, 74, 76, 70, 'Successor', ['Diplomatic'], '澳督继任')],
      notables: [p('佩雷拉', '佩雷拉', '若昂', '澳门守备指挥官', 42, 62, 68, 70, 66, 'WarCommander', ['Patient'], '守备队')],
      families: [{ surname: '澳门', label: '澳葡总督府', influence: 76, relationToRuler: 84, isRuling: true }],
      parties: [{ name: '澳葡政务会', seats: 100 }],
      power: mkPower({ ind: 0.35, mp: 0.22, tm: 3, te: 4, ts: 4, tn: 3, fc: 0, spf: 0, nb: 0, life: false, term: 6, ws: 35, sa: 1, ma: 2 }),
      familyRelations: [],
    },
    {
      nationIndex: 15, // uk_india
      founder: p('林利思戈勋爵', '霍普', '维克多', '印度总督', 49, 78, 84, 82, 78, 'Ruler', ['Administrator', 'Financier'], '英属印缅总督'),
      successors: [p('韦维尔', '韦维尔', '阿奇博尔德', '中东与印度司令', 54, 86, 80, 78, 82, 'Successor', ['Strategist', 'Veteran'], '后任印度总督')],
      notables: [
        p('罗伯特·卡塞尔斯', '卡塞尔斯', '罗伯特', '驻印英军总司令', 60, 82, 78, 74, 78, 'WarCommander', ['Veteran', 'Administrator'], '英印陆军主将'),
        p('威廉·斯利姆', '斯利姆', '威廉', '陆军中校·后第十四军司令', 45, 92, 82, 76, 88, 'WarCommander', ['Tactician', 'BattleHardened'], '缅印战区名将'),
        p('詹姆斯·萨默维尔', '萨默维尔', '詹姆斯', '东方舰队海军上将', 54, 88, 78, 74, 82, 'Admiral', ['ShipMaster', 'BattleHardened'], '印度洋制海主将'),
      ],
      families: [{ surname: '印缅', label: '英印总督府', influence: 84, relationToRuler: 86, isRuling: true }],
      parties: [{ name: '英印总督议会', seats: 60 }, { name: '国大党', seats: 40 }],
      power: mkPower({ ind: 1.85, mp: 2.1, tm: 5, te: 5, ts: 4, tn: 5, fc: 3, spf: 8, nb: 0.85, life: false, term: 6, ws: 58, sa: 6, ma: 14 }),
      familyRelations: [],
    },
    {
      nationIndex: 16, // indochina
      founder: p('儒勒·布雷维耶', '布雷维耶', '儒勒', '法属印支总督', 57, 66, 76, 74, 70, 'Ruler', ['Administrator', 'Patient'], '河内总督府'),
      successors: [p('乔治·卡特鲁', '卡特鲁', '乔治', '陆军上将', 60, 76, 76, 74, 74, 'Successor', ['Veteran'], '后任印支总督')],
      notables: [
        p('让·德古', '德古', '让', '远东海军舰队司令', 53, 76, 74, 72, 72, 'Admiral', ['ShipMaster'], '西贡与海防舰队'),
        p('莫里斯·马丁', '马丁', '莫里斯', '印支驻军司令', 54, 74, 72, 70, 72, 'WarCommander', ['Veteran'], '东京驻防军'),
      ],
      families: [{ surname: '印支', label: '法属总督府', influence: 78, relationToRuler: 84, isRuling: true }],
      parties: [{ name: '法属殖民委员会', seats: 100 }],
      power: mkPower({ ind: 0.9, mp: 0.85, tm: 4, te: 4, ts: 4, tn: 4, fc: 1, spf: 5, nb: 0.25, life: false, term: 6, ws: 50, sa: 3, ma: 7 }),
      familyRelations: [],
    },
    {
      nationIndex: 17, // ussr_fe
      founder: p('约瑟夫·斯大林', '朱加什维利', '约瑟夫', '最高领袖', 58, 90, 88, 82, 86, 'Ruler', ['IronFist', 'BattleHardened', 'Strategist'], '苏联最高统帅'),
      successors: [p('维亚切斯拉夫·莫洛托夫', '莫洛托夫', '维亚切斯拉夫', '人民委员会主席', 47, 68, 86, 86, 74, 'Successor', ['Diplomatic', 'Administrator'], '政府首脑')],
      notables: [
        p('瓦西里·布柳赫尔', '布柳赫尔', '瓦西里', '远东特别红旗军司令·元帅', 47, 90, 80, 76, 86, 'WarCommander', ['BattleHardened', 'Tactician'], '远东方面军主帅'),
        p('格奥尔基·朱可夫', '朱可夫', '格奥尔基', '骑兵军长', 40, 96, 82, 72, 88, 'WarCommander', ['Genius', 'BattleHardened', 'IronFist'], '诺门罕与卫国战争战神'),
        p('尼古拉·库兹涅佐夫', '库兹涅佐夫', '尼古拉', '太平洋舰队司令', 33, 88, 82, 76, 82, 'Admiral', ['ShipMaster', 'Strategist'], '海参崴太平洋舰队'),
      ],
      families: [{ surname: '克里姆林', label: '联共中央', influence: 95, relationToRuler: 95, isRuling: true }],
      parties: [{ name: '苏联共产党', seats: 100 }],
      power: mkPower({ ind: 3.1, mp: 2.2, tm: 6, te: 5, ts: 5, tn: 4, fc: 3, spf: 8, nb: 0.45, life: true, term: 30, ws: 76, sa: 9, ma: 20 }),
      familyRelations: [],
    },
    {
      nationIndex: 18, // mongolia
      founder: p('霍尔洛·乔巴山', '霍尔洛', '乔巴山', '大元帅', 42, 78, 78, 76, 78, 'Ruler', ['IronFist', 'Veteran'], '外蒙古统帅'),
      successors: [p('尤睦佳·泽登巴尔', '尤睦佳', '泽登巴尔', '人民革命党总书记', 21, 64, 78, 78, 74, 'Successor', ['Administrator'], '继任领袖')],
      notables: [p('格列格道尔吉·德米德', '德米德', '格列格道尔吉', '元帅·军政部长', 37, 80, 74, 72, 76, 'WarCommander', ['BattleHardened'], '蒙军骑兵主帅')],
      families: [{ surname: '乔巴山', label: '蒙古人民革命党', influence: 84, relationToRuler: 90, isRuling: true }],
      parties: [{ name: '蒙古人民革命党', seats: 100 }],
      power: mkPower({ ind: 0.45, mp: 0.42, tm: 3, te: 3, ts: 3, tn: 1, fc: 0, spf: 0, nb: 0, life: true, term: 25, ws: 68, sa: 2, ma: 5 }),
      familyRelations: [],
    },
  ];
}

// MARK: - 2. 12 部扩展剧本名将/提督补全（jiawu_1894 / liberation_1946 等 160+ 真实人物）
const EXTRA_NOTABLES = {
  jiawu_1894: {
    0: [
      p('李鸿章', '李', '鸿章', '直隶总督·北洋大臣', 71, 76, 86, 86, 80, 'Chancellor', ['Diplomatic', 'Administrator'], '北洋近代化主导者'),
      p('丁汝昌', '丁', '汝昌', '北洋水师提督', 58, 82, 76, 72, 86, 'Admiral', ['ShipMaster', 'Brave'], '黄海威海殉国提督'),
      p('邓世昌', '邓', '世昌', '致远舰管带·副将', 45, 90, 70, 68, 94, 'Admiral', ['ShipMaster', 'Brave', 'Beloved'], '黄海撞沉吉野忠烈名将'),
      p('林泰曾', '林', '泰曾', '镇远舰管带·左翼总兵', 43, 82, 72, 70, 78, 'Admiral', ['ShipMaster', 'Veteran'], '镇远铁甲舰舰长'),
      p('刘步蟾', '刘', '步蟾', '定远舰管带·右翼总兵', 42, 84, 74, 72, 82, 'Admiral', ['ShipMaster', 'Brave'], '定远旗舰舰长'),
      p('左宝贵', '左', '宝贵', '高州镇总兵', 57, 86, 72, 68, 88, 'WarCommander', ['Brave', 'Beloved'], '平壤殉国名将'),
      p('聂士成', '聂', '士成', '太原镇总兵', 58, 88, 76, 70, 84, 'WarCommander', ['BattleHardened', 'Tactician'], '摩天岭大捷名将'),
      p('宋庆', '宋', '庆', '四川提督·毅军统领', 74, 80, 72, 68, 82, 'WarCommander', ['Veteran', 'Stubborn'], '辽东抗日老将'),
    ],
    1: [
      p('伊藤博文', '伊藤', '博文', '内阁总理大臣', 52, 70, 94, 92, 88, 'Chancellor', ['Administrator', 'Diplomatic', 'Reformer'], '明治维新元老首相'),
      p('伊东祐亨', '伊东', '祐亨', '联合舰队司令长官', 51, 92, 82, 76, 86, 'Admiral', ['ShipMaster', 'Tactician', 'Strategist'], '黄海海战日军主帅'),
      p('东乡平八郎', '东乡', '平八郎', '浪速舰舰长', 46, 94, 80, 74, 88, 'Admiral', ['ShipMaster', 'Genius'], '日本近代海军军神'),
      p('坪井航三', '坪井', '航三', '第一游击队司令官', 51, 90, 74, 68, 82, 'Admiral', ['ShipMaster', 'Brave'], '吉野高速巡洋舰队'),
      p('山县有朋', '山县', '有朋', '第一军司令官', 56, 88, 86, 74, 82, 'WarCommander', ['Strategist', 'IronFist'], '日本陆军之父'),
      p('大山岩', '大山', '岩', '第二军司令官', 51, 90, 82, 76, 84, 'WarCommander', ['Tactician', 'BattleHardened'], '辽东半岛登陆主帅'),
      p('野津道贯', '野津', '道贯', '第五师团长', 52, 86, 74, 68, 80, 'WarCommander', ['Brave', 'BattleHardened'], '平壤主攻将领'),
      p('乃木希典', '乃木', '希典', '第一旅团长', 44, 80, 72, 66, 80, 'WarCommander', ['Stubborn', 'Brave'], '旅顺攻城旅团长'),
    ],
    2: [
      p('兴宣大院君', '李', '昰应', '大院君', 73, 66, 78, 74, 78, 'Chancellor', ['Stubborn', 'IronFist'], '朝鲜老牌政治家'),
      p('金弘集', '金', '弘集', '领议政', 52, 52, 78, 76, 72, 'Diplomat', ['Reformer', 'Diplomatic'], '甲午更张首相'),
    ],
    3: [
      p('谢尔盖·维特', '维特', '谢尔盖', '财政大臣', 45, 58, 92, 86, 80, 'Treasurer', ['Financier', 'Administrator'], '西伯利亚铁路推手'),
      p('斯捷潘·马卡罗夫', '马卡罗夫', '斯捷潘', '海军中将', 45, 91, 82, 74, 86, 'Admiral', ['ShipMaster', 'Genius'], '沙俄远东海军名将'),
    ],
    4: [
      p('埃德蒙·弗里曼特尔', '弗里曼特尔', '埃德蒙', '英国中国舰队司令', 58, 86, 78, 76, 80, 'Admiral', ['ShipMaster', 'Veteran'], '皇家海军远东舰队'),
      p('罗斯伯里伯爵', '普里姆罗斯', '阿奇博尔德', '英国首相', 47, 56, 82, 86, 80, 'Chancellor', ['Diplomatic'], '大英内阁首相'),
    ],
  },
  liberation_1946: {
    0: [
      p('周恩来', '周', '恩来', '中共中央副主席', 48, 88, 96, 98, 96, 'Chancellor', ['Diplomatic', 'Administrator', 'Beloved'], '统筹全国政务外交'),
      p('朱德', '朱', '德', '人民解放军总司令', 59, 94, 84, 84, 95, 'WarCommander', ['NaturalLeader', 'Beloved', 'Veteran'], '三军总司令'),
      p('彭德怀', '彭', '德怀', '西北野战军司令员', 47, 96, 80, 72, 90, 'WarCommander', ['Brave', 'Tactician', 'IronFist'], '转战陕北横刀立马'),
      p('林彪', '林', '彪', '东北民主联军总司令', 38, 98, 76, 66, 84, 'WarCommander', ['Genius', 'Strategist', 'Tactician'], '辽沈平津总指挥'),
      p('刘伯承', '刘', '伯承', '晋冀鲁豫野战军司令员', 53, 96, 82, 74, 88, 'WarCommander', ['Genius', 'Strategist', 'Tactician'], '千里跃进大别山'),
      p('粟裕', '粟', '裕', '华东野战军副司令员', 38, 98, 78, 70, 86, 'WarCommander', ['Genius', 'Tactician', 'BattleHardened'], '苏中七战七捷与淮海战神'),
      p('陈毅', '陈', '毅', '华东野战军司令员', 44, 89, 86, 88, 92, 'Diplomat', ['Charismatic', 'NaturalLeader'], '华东统帅'),
      p('徐向前', '徐', '向前', '晋冀鲁豫军区副司令员', 44, 94, 78, 72, 84, 'WarCommander', ['Tactician', 'BattleHardened'], '临汾晋中太原战役主将'),
      p('聂荣臻', '聂', '荣臻', '华北军区司令员', 46, 88, 88, 80, 86, 'WarCommander', ['Administrator', 'Strategist'], '华北军政主帅'),
      p('罗荣桓', '罗', '荣桓', '东北民主联军政委', 43, 86, 92, 84, 90, 'Chancellor', ['Administrator', 'Just'], '东北政工核心'),
      p('肖劲光', '肖', '劲光', '东北民主联军副总司令', 43, 86, 82, 76, 82, 'Admiral', ['ShipMaster', 'Strategist'], '新中国首任海军司令'),
    ],
    1: [
      p('陈诚', '陈', '诚', '参谋总长', 48, 82, 82, 76, 78, 'Chancellor', ['Administrator', 'Stubborn'], '国军军政核心'),
      p('白崇禧', '白', '崇禧', '国防部长', 53, 94, 84, 82, 86, 'WarCommander', ['Genius', 'Strategist', 'Tactician'], '小诸葛'),
      p('杜聿明', '杜', '聿明', '东北保安司令长官', 41, 88, 76, 72, 80, 'WarCommander', ['Tactician', 'BattleHardened'], '国军机械化名将'),
      p('傅作义', '傅', '作义', '第十二战区司令长官', 51, 90, 82, 80, 86, 'WarCommander', ['Tactician', 'Veteran'], '华北主力统帅'),
      p('胡宗南', '胡', '宗南', '第一战区司令长官', 50, 76, 74, 68, 74, 'WarCommander', ['Stubborn', 'IronFist'], '西北国军主将'),
      p('孙立人', '孙', '立人', '新一军军长', 45, 92, 78, 80, 86, 'WarCommander', ['Tactician', 'BattleHardened'], '五大主力新一军名将'),
      p('张灵甫', '张', '灵甫', '整编第七十四师师长', 42, 86, 68, 64, 82, 'WarCommander', ['Brave', 'Hawkish'], '王牌整编七十四师'),
      p('卫立煌', '卫', '立煌', '陆军副总司令', 49, 86, 78, 74, 80, 'WarCommander', ['Veteran', 'Tactician'], '国军宿将'),
      p('桂永清', '桂', '永清', '海军代总司令', 46, 74, 74, 72, 72, 'Admiral', ['ShipMaster'], '国民政府海军舰队'),
    ],
    3: [
      p('罗季翁·马利诺夫斯基', '马利诺夫斯基', '罗季翁', '外贝加尔-阿穆尔军区司令', 47, 92, 82, 76, 84, 'WarCommander', ['Strategist', 'BattleHardened'], '苏联元帅'),
      p('伊万·尤马舍夫', '尤马舍夫', '伊万', '太平洋舰队司令', 50, 86, 78, 74, 80, 'Admiral', ['ShipMaster'], '苏联海军上将'),
    ],
  },
  opium_1840: {
    0: [
      p('林则徐', '林', '则徐', '两广总督·钦差大臣', 54, 84, 94, 88, 94, 'Chancellor', ['Just', 'Visionary', 'Reformer', 'Beloved'], '虎门销烟开眼看世界'),
      p('关天培', '关', '天培', '广东水师提督', 59, 88, 74, 68, 92, 'Admiral', ['ShipMaster', 'Brave', 'Beloved'], '虎门炮台殉国提督'),
      p('陈化成', '陈', '化成', '江南提督', 64, 88, 74, 68, 92, 'Admiral', ['ShipMaster', 'Brave'], '吴淞口殉国老将'),
      p('葛云飞', '葛', '云飞', '定海镇总兵', 51, 86, 72, 68, 88, 'WarCommander', ['Brave', 'Veteran'], '血战定海三总兵之首'),
      p('邓廷桢', '邓', '廷桢', '闽浙总督', 64, 78, 86, 80, 82, 'Chancellor', ['Administrator', 'Just'], '厦门守御禁烟名臣'),
      p('琦善', '博尔济吉特', '琦善', '直隶总督', 50, 56, 74, 76, 66, 'Diplomat', ['Diplomatic', 'Patient'], '满洲大学士'),
    ],
    1: [
      p('巴麦尊勋爵', '坦普尔', '亨利', '外交大臣', 55, 72, 86, 92, 84, 'Diplomat', ['Diplomatic', 'Hawkish', 'Ambitious'], '炮舰外交推手'),
      p('查理·义律', '义律', '查理', '驻华商务监督·海军上校', 38, 78, 76, 80, 74, 'Admiral', ['ShipMaster', 'Diplomatic'], '英国全权代表'),
      p('伯麦', '伯麦', '詹姆斯', '东方舰队司令·海军少将', 53, 86, 78, 72, 78, 'Admiral', ['ShipMaster', 'BattleHardened'], '蒸汽铁甲复仇神号舰队'),
      p('郭富', '郭富', '休', '远征军陆军司令·中将', 60, 88, 78, 70, 82, 'WarCommander', ['BattleHardened', 'Veteran'], '侵华英军陆军主将'),
      p('璞鼎查', '璞鼎查', '亨利', '全权公使', 50, 74, 82, 84, 76, 'Chancellor', ['IronFist', 'Diplomatic'], '后任首任香港总督'),
    ],
    2: [p('水野忠邦', '水野', '忠邦', '老中首座', 46, 64, 82, 74, 72, 'Chancellor', ['Reformer', 'Administrator'], '天保改革主导者')],
    4: [p('米哈伊尔·拉扎列夫', '拉扎列夫', '米哈伊尔', '黑海舰队司令', 51, 88, 80, 74, 82, 'Admiral', ['ShipMaster'], '沙俄海军名将')],
  },
  beifa_1927: {
    0: [
      p('叶挺', '叶', '挺', '第四军独立团团长', 30, 92, 76, 76, 90, 'WarCommander', ['Brave', 'BattleHardened'], '汀泗桥贺胜桥铁军先锋'),
      p('何应钦', '何', '应钦', '东路军总指挥', 37, 84, 82, 78, 78, 'WarCommander', ['Administrator', 'Veteran'], '北伐东路主帅'),
      p('张发奎', '张', '发奎', '第四军军长', 30, 89, 76, 74, 86, 'WarCommander', ['Brave', 'Tactician'], '铁军军长'),
      p('唐生智', '唐', '生智', '第八军军长', 37, 84, 76, 76, 80, 'WarCommander', ['Ambitious', 'BattleHardened'], '湘军北伐主力'),
      p('白崇禧', '白', '崇禧', '东路军前敌总指挥', 34, 94, 84, 82, 86, 'WarCommander', ['Genius', 'Strategist'], '小诸葛'),
      p('周恩来', '周', '恩来', '黄埔政治部主任', 29, 84, 94, 96, 94, 'Diplomat', ['Diplomatic', 'Charismatic'], '上海工人武装起义领导人'),
    ],
    1: [
      p('张学良', '张', '学良', '第三方面军团长', 26, 78, 76, 80, 86, 'WarCommander', ['Charismatic', 'Brave'], '少帅'),
      p('杨宇霆', '杨', '宇霆', '安国军总参议', 41, 80, 88, 82, 76, 'Chancellor', ['Administrator', 'Strategist'], '奉系小诸葛'),
      p('郭松龄', '郭', '松龄', '精锐练兵宿将', 43, 86, 78, 70, 82, 'WarCommander', ['Tactician'], '奉系军事骨干'),
      p('沈鸿烈', '沈', '鸿烈', '东北海军总司令', 44, 80, 80, 74, 78, 'Admiral', ['ShipMaster'], '渤海巡洋舰队'),
    ],
    2: [p('褚玉璞', '褚', '玉璞', '直隶督办', 40, 72, 62, 60, 68, 'WarCommander', ['Hawkish'], '直鲁联军副帅')],
    3: [p('傅作义', '傅', '作义', '第四师师长', 31, 88, 80, 76, 84, 'WarCommander', ['Tactician', 'Brave'], '涿州守城扬名天下')],
    4: [p('吉鸿昌', '吉', '鸿昌', '第十九师师长', 31, 88, 74, 72, 88, 'WarCommander', ['Brave', 'Beloved'], '西北军猛将'), p('宋哲元', '宋', '哲元', '第四方面军总指挥', 41, 84, 74, 72, 80, 'WarCommander', ['Brave', 'Veteran'], '西北军大将')],
    5: [p('黄绍竑', '黄', '绍竑', '广西省主席', 31, 82, 86, 82, 80, 'Chancellor', ['Administrator', 'Diplomatic'], '新桂系三巨头')],
  },
  rome_218bce: {
    0: [
      p('大西庇阿', '科尔内利乌斯', '西庇阿', '非洲征服者', 18, 97, 84, 86, 94, 'WarCommander', ['Genius', 'Tactician', 'Charismatic'], '扎马战役终结汉尼拔'),
      p('费边·马克西穆斯', '费边', '昆图斯', '独裁官·拖延者', 57, 88, 88, 84, 82, 'Chancellor', ['Patient', 'Strategist'], '费边持久消耗战术'),
      p('马塞卢斯', '克劳狄乌斯', '马塞卢斯', '罗马之剑', 50, 90, 76, 72, 86, 'WarCommander', ['Brave', 'BattleHardened'], '叙拉古攻城主帅'),
      p('盖乌斯·莱利乌斯', '莱利乌斯', '盖乌斯', '罗马舰队司令', 22, 85, 76, 78, 80, 'Admiral', ['ShipMaster', 'Tactician'], '西地中海制海名将'),
    ],
    1: [
      p('哈斯德鲁巴·巴卡', '巴卡', '哈斯德鲁巴', '伊比利亚总督', 27, 89, 82, 78, 84, 'WarCommander', ['Tactician', 'BattleHardened'], '汉尼拔胞弟'),
      p('马戈·巴卡', '巴卡', '马戈', '骑兵与伏击主将', 25, 86, 74, 72, 82, 'WarCommander', ['Brave', 'Tactician'], '特雷比亚伏击名将'),
      p('马哈尔巴尔', '马哈尔巴尔', '马哈尔巴尔', '努米底亚骑兵司令', 32, 91, 68, 66, 84, 'WarCommander', ['Brave', 'BattleHardened'], '坎尼会战骑兵之翼'),
      p('波米尔卡尔', '波米尔卡尔', '波米尔卡尔', '迦太基海军提督', 38, 80, 74, 72, 76, 'Admiral', ['ShipMaster'], '地中海补给舰队'),
    ],
    2: [p('阿拉图斯', '阿拉图斯', '阿拉图斯', '亚该亚同盟领袖', 53, 76, 84, 88, 82, 'Diplomat', ['Diplomatic', 'Strategist'], '希腊城邦谋士')],
    3: [p('阿凯奥斯', '阿凯奥斯', '阿凯奥斯', '小亚细亚统帅', 36, 84, 78, 76, 80, 'WarCommander', ['BattleHardened'], '塞琉古名将')],
    4: [p('索西比乌斯', '索西比乌斯', '索西比乌斯', '宰相', 55, 62, 82, 84, 70, 'Chancellor', ['Administrator', 'Diplomatic'], '拉菲亚整军宰相')],
  },
  crusades_1187: {
    0: [
      p('阿迪勒一世', '阿尤布', '阿迪勒', '埃及副王', 42, 84, 88, 90, 84, 'Diplomat', ['Diplomatic', 'Administrator'], '萨拉丁胞弟与谈判大师'),
      p('塔基丁·奥马尔', '阿尤布', '塔基丁', '哈马埃米尔', 45, 88, 76, 72, 82, 'WarCommander', ['Brave', 'BattleHardened'], '哈丁之战右翼猛将'),
      p('格克布里', '格克布里', '穆扎法尔', '阿尔比拉埃米尔', 33, 90, 78, 74, 84, 'WarCommander', ['Tactician', 'Brave'], '哈丁左翼名将'),
      p('胡萨姆丁·卢卢', '卢卢', '胡萨姆丁', '埃及舰队提督', 40, 86, 74, 70, 80, 'Admiral', ['ShipMaster', 'Brave'], '红海与东地中海提督'),
    ],
    1: [
      p('伊贝林的巴里安', '伊贝林', '巴里安', '耶路撒冷守城统帅', 44, 88, 84, 88, 92, 'WarCommander', ['Just', 'Brave', 'Diplomatic', 'Beloved'], '圣城保卫战骑士楷模'),
      p('的黎波里的雷蒙三世', '图卢兹', '雷蒙', '的黎波里伯爵', 47, 84, 80, 82, 80, 'Chancellor', ['Patient', 'Strategist'], '王国宿将'),
      p('蒙费拉托的康拉德', '蒙费拉托', '康拉德', '泰尔守将', 42, 88, 82, 82, 84, 'WarCommander', ['Tactician', 'Brave'], '力保泰尔港口不失'),
    ],
    4: [p('亨利六世', '霍亨斯陶芬', '亨利', '罗马人之王', 22, 80, 82, 80, 80, 'Chancellor', ['Ambitious', 'IronFist'], '神圣罗马皇储')],
    6: [p('狮心王理查', '金雀花', '理查', '阿基坦公爵·王储', 29, 96, 74, 78, 94, 'WarCommander', ['Brave', 'Tactician', 'BattleHardened', 'Charismatic'], '第三次十字军统帅')],
    7: [p('恩里科·丹多洛', '丹多洛', '恩里科', '威尼斯海军外交家', 80, 86, 92, 92, 88, 'Admiral', ['ShipMaster', 'Strategist', 'Financier'], '威尼斯百战提督')],
  },
  ming_qing_1644: {
    0: [
      p('多铎', '爱新觉罗', '多铎', '豫亲王·定国大将军', 30, 95, 74, 68, 86, 'WarCommander', ['Brave', 'Tactician', 'BattleHardened'], '清初第一战将'),
      p('豪格', '爱新觉罗', '豪格', '肃亲王', 35, 88, 76, 70, 82, 'WarCommander', ['Brave', 'Veteran'], '正蓝旗主帅'),
      p('阿济格', '爱新觉罗', '阿济格', '英亲王·靖远大将军', 39, 89, 70, 66, 80, 'WarCommander', ['Hawkish', 'BattleHardened'], '追击大顺军主力'),
      p('吴三桂', '吴', '三桂', '平西王', 32, 90, 80, 76, 82, 'WarCommander', ['BattleHardened', 'Ambitious'], '关宁铁骑统帅'),
      p('范文程', '范', '文程', '内秘书院大学士', 47, 68, 94, 90, 84, 'Chancellor', ['Administrator', 'Strategist'], '大清开国首席谋臣'),
      p('洪承畴', '洪', '承畴', '招抚江南经略', 51, 82, 90, 86, 80, 'Diplomat', ['Administrator', 'Diplomatic'], '经略东南重臣'),
    ],
    1: [
      p('李过', '李', '过', '毫侯·大顺名将', 38, 86, 76, 72, 84, 'WarCommander', ['BattleHardened', 'Brave'], '联明抗清忠诚营主帅'),
      p('刘宗敏', '刘', '宗敏', '权将军', 37, 88, 54, 48, 76, 'WarCommander', ['Brave', 'IronFist'], '大顺第一猛将'),
      p('高一功', '高', '一功', '临朐侯', 36, 84, 76, 74, 82, 'WarCommander', ['Veteran', 'Brave'], '大顺后劲名将'),
      p('牛金星', '牛', '金星', '天佑殿大学士', 50, 48, 72, 70, 64, 'Chancellor', ['Administrator'], '大顺丞相'),
    ],
    2: [
      p('史可法', '史', '可法', '兵部尚书·督师江北', 43, 82, 88, 84, 94, 'Chancellor', ['Just', 'Brave', 'Beloved'], '扬州殉国民族忠魂'),
      p('黄得功', '黄', '得功', '靖南伯', 50, 89, 68, 66, 84, 'WarCommander', ['Brave', 'BattleHardened'], '江北四镇忠勇第一'),
      p('左良玉', '左', '良玉', '宁南侯', 45, 82, 66, 68, 78, 'WarCommander', ['Ambitious', 'Veteran'], '武昌重兵将领'),
      p('张煌言', '张', '煌言', '浙东义师统帅', 24, 86, 84, 82, 92, 'WarCommander', ['Brave', 'Patient'], '东南抗清名臣'),
    ],
    3: [
      p('李定国', '李', '定国', '安西将军·后晋王', 23, 96, 84, 82, 94, 'WarCommander', ['Genius', 'Tactician', 'Brave', 'Beloved'], '两蹶名王天下震动'),
      p('孙可望', '孙', '可望', '平东将军', 30, 82, 78, 74, 74, 'Chancellor', ['Ambitious', 'Administrator'], '大西军长子'),
    ],
    4: [
      p('郑成功', '郑', '成功', '延平郡王·国姓爷', 20, 95, 86, 84, 96, 'Admiral', ['Genius', 'ShipMaster', 'Brave', 'Beloved'], '收复台湾海上战神'),
      p('施琅', '施', '琅', '水师左先锋', 23, 91, 78, 74, 80, 'Admiral', ['ShipMaster', 'Tactician'], '闽台海战宿将'),
    ],
  },
  europe_1870: {
    0: [
      p('奥托·冯·俾斯麦', '俾斯麦', '奥托', '北德意志联邦首相', 55, 76, 96, 98, 92, 'Chancellor', ['Genius', 'Diplomatic', 'IronFist', 'Strategist'], '铁血宰相'),
      p('赫尔穆特·冯·毛奇', '毛奇', '赫尔穆特', '总参谋长·元帅', 69, 97, 88, 78, 86, 'WarCommander', ['Genius', 'Strategist', 'Tactician'], '分进合击色当战神'),
      p('阿尔布雷希特·冯·罗恩', '罗恩', '阿尔布雷希特', '战争部长', 67, 86, 92, 76, 80, 'Treasurer', ['Administrator', 'Reformer'], '普鲁士军改三杰'),
      p('腓特烈·卡尔亲王', '霍亨索伦', '腓特烈·卡尔', '第二军团司令', 42, 89, 78, 74, 82, 'WarCommander', ['BattleHardened', 'Brave'], '梅斯围城主将'),
    ],
    2: [
      p('帕特里斯·德·麦克马洪', '麦克马洪', '帕特里斯', '法国元帅', 62, 82, 76, 74, 82, 'WarCommander', ['Brave', 'Veteran'], '沙隆军团司令'),
      p('弗朗索瓦·巴赞', '巴赞', '弗朗索瓦', '莱茵军团司令·元帅', 59, 76, 72, 68, 72, 'WarCommander', ['Stubborn', 'Veteran'], '梅斯防线主将'),
      p('莱昂·甘必大', '甘必大', '莱昂', '国防政府内政部长', 32, 74, 84, 86, 90, 'Chancellor', ['Charismatic', 'Brave'], '法兰西共和领袖'),
      p('布埃-维奥梅兹', '布埃-维奥梅兹', '路易', '波罗的海舰队提督', 62, 82, 76, 72, 78, 'Admiral', ['ShipMaster'], '法国铁甲舰队'),
    ],
    3: [
      p('威廉·格拉德斯通', '格拉德斯通', '威廉', '英国首相', 60, 56, 92, 90, 88, 'Chancellor', ['Financier', 'Reformer', 'Diplomatic'], '维多利亚盛世首相'),
      p('亨利·凯佩尔', '凯佩尔', '亨利', '海军元帅', 61, 88, 80, 76, 84, 'Admiral', ['ShipMaster', 'Veteran'], '皇家海军主将'),
    ],
    6: [p('朱塞佩·加里波第', '加里波第', '朱塞佩', '红衫军统帅', 63, 91, 74, 78, 96, 'WarCommander', ['Brave', 'Charismatic', 'Beloved'], '意大利统一三杰')],
  },
  chunqiu_632bce: {
    0: [
      p('先轸', '先', '轸', '中军元帅', 38, 95, 80, 76, 88, 'WarCommander', ['Genius', 'Tactician', 'Brave'], '城濮之战与崤之战名帅'),
      p('狐偃', '狐', '偃', '上军佐·舅犯', 55, 84, 90, 92, 86, 'Chancellor', ['Strategist', 'Diplomatic'], '晋文公首席谋主'),
      p('赵衰', '赵', '衰', '卿大夫·原大夫', 54, 78, 92, 90, 86, 'Diplomat', ['Administrator', 'Just'], '赵氏先祖贤臣'),
      p('郤縠', '郤', '縠', '元老统帅', 58, 86, 84, 80, 84, 'WarCommander', ['Veteran', 'Just'], '说礼乐而敦诗书'),
    ],
    1: [
      p('成得臣', '成', '得臣', '令尹·子玉', 45, 88, 76, 68, 82, 'WarCommander', ['Brave', 'Hawkish', 'Stubborn'], '城濮楚军主帅'),
      p('斗勃', '斗', '勃', '右司马·子上', 42, 84, 78, 74, 80, 'WarCommander', ['BattleHardened'], '楚军名将'),
      p('斗克', '斗', '克', '楚大夫', 40, 80, 74, 72, 76, 'WarCommander', ['Brave'], '申息宿将'),
    ],
    2: [p('国归父', '国', '归父', '齐国上卿', 46, 82, 82, 80, 80, 'Chancellor', ['Administrator', 'Diplomatic'], '助晋城濮之战')],
    3: [
      p('百里奚', '百里', '奚', '秦国上大夫', 68, 68, 94, 92, 90, 'Chancellor', ['Administrator', 'Visionary', 'Just'], '五羖大夫'),
      p('蹇叔', '蹇', '叔', '秦国右庶长', 70, 76, 90, 88, 86, 'Diplomat', ['Patient', 'Strategist'], '秦穆公贤相'),
      p('孟明视', '百里', '视', '秦军主帅', 34, 86, 76, 74, 82, 'WarCommander', ['Brave', 'Stubborn'], '焚舟济河雪耻名将'),
    ],
    8: [p('寿梦先臣', '姬', '仲', '吴国舟师大夫', 44, 80, 76, 74, 78, 'Admiral', ['ShipMaster'], '江东舟师')],
    9: [p('大夫种先贤', '姒', '越', '越国水军大夫', 42, 80, 78, 76, 78, 'Admiral', ['ShipMaster'], '浙东水师')],
  },
  hanwu_133bce: {
    0: [
      p('卫青', '卫', '青', '大将军·长平侯', 28, 97, 84, 82, 94, 'WarCommander', ['Genius', 'Strategist', 'BattleHardened', 'Beloved'], '七战七捷收复河套'),
      p('霍去病', '霍', '去病', '骠骑将军·冠军侯', 18, 99, 72, 70, 95, 'WarCommander', ['Genius', 'Tactician', 'Brave'], '封狼居胥千古第一奇将'),
      p('李广', '李', '广', '右北平太守·飞将军', 46, 92, 68, 66, 92, 'WarCommander', ['Brave', 'BattleHardened', 'Beloved'], '龙城飞将'),
      p('张骞', '张', '骞', '博望侯·使西域', 31, 74, 86, 98, 92, 'Diplomat', ['Visionary', 'Diplomatic', 'Brave'], '凿空西域丝绸之路'),
      p('桑弘羊', '桑', '弘羊', '大农丞', 20, 48, 96, 86, 80, 'Treasurer', ['Financier', 'Administrator', 'Reformer'], '盐铁官营筹饷奇才'),
      p('韩安国', '韩', '安国', '护军将军·御史大夫', 46, 80, 84, 86, 82, 'Chancellor', ['Patient', 'Diplomatic'], '马邑之谋主将'),
      p('杨仆', '杨', '仆', '楼船将军', 36, 86, 76, 70, 80, 'Admiral', ['ShipMaster', 'Brave'], '平定南越东越水师主帅'),
    ],
    1: [
      p('伊稚斜', '挛鞮', '伊稚斜', '左谷蠡王', 34, 89, 78, 74, 84, 'WarCommander', ['Brave', 'Ambitious', 'BattleHardened'], '后任匈奴单于'),
      p('浑邪王', '挛鞮', '浑邪', '河西浑邪王', 36, 82, 76, 78, 78, 'WarCommander', ['Veteran'], '河西走廊牧部主'),
      p('赵信', '赵', '信', '自次王·相国', 40, 84, 76, 74, 74, 'Chancellor', ['Strategist'], '献计漠北诱汉'),
    ],
    2: [p('吕嘉', '吕', '嘉', '南越丞相', 60, 76, 82, 78, 82, 'Chancellor', ['Stubborn', 'Veteran'], '三朝元老')],
  },
  wudai_936: {
    0: [
      p('桑维翰', '桑', '维翰', '枢密使·宰相', 38, 56, 88, 88, 76, 'Chancellor', ['Diplomatic', 'Administrator'], '后晋谋臣'),
      p('刘知远', '刘', '知远', '河东节度使', 41, 88, 82, 76, 84, 'WarCommander', ['Patient', 'BattleHardened'], '后汉高祖'),
      p('郭威', '郭', '威', '侍卫亲军将领', 32, 92, 90, 84, 90, 'WarCommander', ['Strategist', 'Reformer', 'Just'], '后周太祖'),
      p('柴荣', '柴', '荣', '郭威养子·青年将才', 16, 95, 94, 88, 94, 'WarCommander', ['Genius', 'Visionary', 'Brave'], '五代第一明君周世宗'),
    ],
    1: [
      p('耶律屋质', '耶律', '屋质', '大辽北院大王', 22, 88, 90, 86, 88, 'Chancellor', ['Strategist', 'Just'], '辽初第一贤臣'),
      p('耶律休哥先辈·赵延寿', '赵', '延寿', '枢密使·燕王', 36, 82, 78, 78, 76, 'WarCommander', ['Veteran', 'Ambitious'], '燕云汉军主帅'),
    ],
    2: [
      p('徐知诰', '李', '昪', '齐王·南唐烈祖', 48, 80, 92, 88, 88, 'Chancellor', ['Administrator', 'Patient', 'Beloved'], '保境安民'),
      p('林仁肇', '林', '仁肇', '江淮水陆悍将', 28, 88, 72, 68, 84, 'Admiral', ['ShipMaster', 'Brave'], '江南水军名将'),
    ],
    4: [p('水丘昭券', '水丘', '昭券', '吴越内都监使', 36, 78, 84, 80, 82, 'Admiral', ['ShipMaster', 'Just'], '钱塘海防名臣')],
  },
  cuban_1962: {
    0: [
      p('罗伯特·麦克纳马拉', '麦克纳马拉', '罗伯特', '国防部长', 46, 82, 92, 84, 80, 'Chancellor', ['Administrator', 'Strategist'], '危机执委会核心'),
      p('迪安·腊斯克', '腊斯克', '迪安', '国务卿', 53, 56, 84, 90, 80, 'Diplomat', ['Diplomatic', 'Patient'], '外交谈判主帅'),
      p('柯蒂斯·勒梅', '勒梅', '柯蒂斯', '空军参谋长', 55, 88, 78, 56, 78, 'WarCommander', ['Hawkish', 'IronFist'], '战略空军司令'),
      p('乔治·安德森', '安德森', '乔治', '海军作战部长', 55, 88, 82, 76, 82, 'Admiral', ['ShipMaster', 'Tactician'], '海上隔离封锁古巴'),
    ],
    1: [
      p('罗季翁·马利诺夫斯基', '马利诺夫斯基', '罗季翁', '国防部长·元帅', 63, 92, 84, 78, 84, 'WarCommander', ['BattleHardened', 'Strategist'], '苏联国防部长'),
      p('安德烈·葛罗米柯', '葛罗米柯', '安德烈', '外交部长', 53, 52, 86, 94, 78, 'Diplomat', ['Diplomatic', 'Stubborn'], '苏联外长'),
      p('谢尔盖·戈尔什科夫', '戈尔什科夫', '谢尔盖', '海军总司令', 52, 92, 86, 78, 86, 'Admiral', ['ShipMaster', 'Visionary'], '红海军远洋之父'),
    ],
    2: [
      p('周恩来', '周', '恩来', '国务院总理', 64, 88, 97, 99, 96, 'Chancellor', ['Diplomatic', 'Administrator', 'Beloved'], '共和国总理'),
      p('刘伯承', '刘', '伯承', '军委战略研究组长·元帅', 69, 96, 84, 76, 88, 'WarCommander', ['Genius', 'Strategist'], '开国元帅'),
      p('陈毅', '陈', '毅', '外交部长·元帅', 61, 88, 86, 90, 92, 'Diplomat', ['Charismatic', 'Diplomatic'], '共和国外长'),
      p('肖劲光', '肖', '劲光', '海军司令员·大将', 59, 88, 84, 78, 84, 'Admiral', ['ShipMaster', 'Strategist'], '人民海军奠基人'),
    ],
    3: [
      p('劳尔·卡斯特罗', '卡斯特罗', '劳尔', '武装力量部长', 31, 84, 84, 80, 82, 'WarCommander', ['Administrator', 'Patient'], '古巴防务核心'),
      p('切·格瓦拉', '格瓦拉', '埃内斯托', '工业部长', 34, 86, 74, 78, 94, 'WarCommander', ['Brave', 'Charismatic', 'Visionary'], '拉美游击战象征'),
    ],
    4: [p('蒙巴顿勋爵', '蒙巴顿', '路易', '国防参谋长·海军元帅', 62, 88, 84, 86, 88, 'Admiral', ['ShipMaster', 'Diplomatic'], '皇家海军元帅')],
    5: [p('乔治·蓬皮杜', '蓬皮杜', '乔治', '法国总理', 51, 56, 88, 88, 84, 'Chancellor', ['Financier', 'Administrator'], '法兰西第五共和国总理')],
  },
};

// MARK: - 3. 核心优先剧本真实海陆编制（OOB）与释放后的真实海军强权加成
const POWER_PATCHES = {
  china_1931: {
    0: { startingArmies: 11, maxArmies: 24, fleetCount: 1, shipsPerFleet: 4, navalPowerBonus: -0.22 }, // roc
    1: { startingArmies: 6, maxArmies: 12, fleetCount: 1, shipsPerFleet: 4, navalPowerBonus: -0.15 },  // northeast
    2: { startingArmies: 4, maxArmies: 14, fleetCount: 0, shipsPerFleet: 0, navalPowerBonus: 0 },      // cpc
    3: { startingArmies: 11, maxArmies: 22, fleetCount: 6, shipsPerFleet: 15, navalPowerBonus: 1.30 }, // japan IJN
    4: { startingArmies: 4, maxArmies: 8 },  // shanxi
    5: { startingArmies: 4, maxArmies: 9 },  // guangxi
    6: { startingArmies: 4, maxArmies: 9 },  // sichuan
    7: { startingArmies: 3, maxArmies: 6 },  // ma_clique
    8: { startingArmies: 2, maxArmies: 5 },  // xinjiang
    9: { startingArmies: 8, maxArmies: 18, fleetCount: 3, shipsPerFleet: 8, navalPowerBonus: 0.40 },   // ussr_fe
    10: { startingArmies: 2, maxArmies: 5 }, // mongolia
    11: { startingArmies: 2, maxArmies: 4 }, // tibet
    12: { startingArmies: 3, maxArmies: 7 }, // yunnan
    13: { startingArmies: 5, maxArmies: 12, fleetCount: 3, shipsPerFleet: 8, navalPowerBonus: 0.85 },  // uk_india
    14: { startingArmies: 3, maxArmies: 6, fleetCount: 1, shipsPerFleet: 5, navalPowerBonus: 0.25 },   // indochina
  },
  ww2_asia_1941: {
    0: { startingArmies: 12, maxArmies: 26, fleetCount: 1, shipsPerFleet: 3, navalPowerBonus: -0.30 }, // roc
    1: { startingArmies: 7, maxArmies: 18 },                                                           // cpc
    2: { startingArmies: 14, maxArmies: 28, fleetCount: 8, shipsPerFleet: 16, navalPowerBonus: 1.35 }, // japan IJN
    3: { startingArmies: 4, maxArmies: 8 },                                                            // manchukuo
    4: { startingArmies: 9, maxArmies: 20, fleetCount: 3, shipsPerFleet: 8, navalPowerBonus: 0.42 },   // ussr
    5: { startingArmies: 6, maxArmies: 14, fleetCount: 4, shipsPerFleet: 10, navalPowerBonus: 0.90 },  // uk far east
    12: { startingArmies: 10, maxArmies: 26, fleetCount: 8, shipsPerFleet: 16, navalPowerBonus: 1.38 },// usa pacific
  },
  ww2_europe_1939: {
    0: { startingArmies: 16, maxArmies: 30, fleetCount: 4, shipsPerFleet: 10, navalPowerBonus: 0.65 }, // germany
    1: { startingArmies: 16, maxArmies: 30, fleetCount: 4, shipsPerFleet: 9, navalPowerBonus: 0.40 },  // ussr
    2: { startingArmies: 8, maxArmies: 18, fleetCount: 8, shipsPerFleet: 16, navalPowerBonus: 1.35 },  // uk Royal Navy
    3: { startingArmies: 12, maxArmies: 22, fleetCount: 5, shipsPerFleet: 11, navalPowerBonus: 0.72 }, // france
    4: { startingArmies: 8, maxArmies: 14, fleetCount: 1, shipsPerFleet: 4, navalPowerBonus: 0.05 },   // poland
    5: { startingArmies: 8, maxArmies: 16, fleetCount: 5, shipsPerFleet: 11, navalPowerBonus: 0.68 },  // italy Regia Marina
  },
  ww2_eve_1936: {
    0: { startingArmies: 12, maxArmies: 28, fleetCount: 3, shipsPerFleet: 9, navalPowerBonus: 0.55 },  // germany
    1: { startingArmies: 14, maxArmies: 28, fleetCount: 4, shipsPerFleet: 8, navalPowerBonus: 0.35 },  // ussr
    2: { startingArmies: 7, maxArmies: 18, fleetCount: 8, shipsPerFleet: 15, navalPowerBonus: 1.30 },  // uk
    3: { startingArmies: 11, maxArmies: 22, fleetCount: 5, shipsPerFleet: 10, navalPowerBonus: 0.68 }, // france
    5: { startingArmies: 7, maxArmies: 15, fleetCount: 4, shipsPerFleet: 10, navalPowerBonus: 0.62 },  // italy
  },
  ww1_1914: {
    0: { startingArmies: 15, maxArmies: 28, fleetCount: 6, shipsPerFleet: 14, navalPowerBonus: 1.05 }, // germany High Seas Fleet
    1: { startingArmies: 10, maxArmies: 20, fleetCount: 3, shipsPerFleet: 8, navalPowerBonus: 0.35 },  // austria
    2: { startingArmies: 7, maxArmies: 14, fleetCount: 2, shipsPerFleet: 6, navalPowerBonus: 0.15 },   // ottoman
    3: { startingArmies: 7, maxArmies: 18, fleetCount: 8, shipsPerFleet: 16, navalPowerBonus: 1.38 },  // uk Grand Fleet
    4: { startingArmies: 12, maxArmies: 24, fleetCount: 4, shipsPerFleet: 10, navalPowerBonus: 0.65 }, // france
    5: { startingArmies: 15, maxArmies: 28, fleetCount: 4, shipsPerFleet: 8, navalPowerBonus: 0.30 },  // russia
    6: { startingArmies: 7, maxArmies: 14, fleetCount: 3, shipsPerFleet: 9, navalPowerBonus: 0.48 },   // italy
  },
  jiawu_1894: {
    0: { startingArmies: 8, maxArmies: 18, fleetCount: 3, shipsPerFleet: 9, navalPowerBonus: 0.42 },   // qing 北洋水师
    1: { startingArmies: 9, maxArmies: 18, fleetCount: 5, shipsPerFleet: 12, navalPowerBonus: 0.98 },  // japan 联合舰队
    2: { startingArmies: 3, maxArmies: 6, fleetCount: 1, shipsPerFleet: 3, navalPowerBonus: -0.25 },   // joseon
    3: { startingArmies: 7, maxArmies: 15, fleetCount: 3, shipsPerFleet: 8, navalPowerBonus: 0.48 },   // russia
    4: { startingArmies: 5, maxArmies: 12, fleetCount: 4, shipsPerFleet: 12, navalPowerBonus: 1.15 },  // uk
  },
  opium_1840: {
    0: { startingArmies: 10, maxArmies: 20, fleetCount: 2, shipsPerFleet: 6, navalPowerBonus: -0.32 }, // qing 水师
    1: { startingArmies: 6, maxArmies: 14, fleetCount: 5, shipsPerFleet: 14, navalPowerBonus: 1.28 },  // uk 皇家海军东方舰队
  },
  liberation_1946: {
    0: { startingArmies: 11, maxArmies: 26, fleetCount: 0, shipsPerFleet: 0, navalPowerBonus: 0 },     // cpc
    1: { startingArmies: 14, maxArmies: 24, fleetCount: 3, shipsPerFleet: 7, navalPowerBonus: 0.45 },  // roc
  },
  napoleon_1812: {
    0: { startingArmies: 14, maxArmies: 26, fleetCount: 4, shipsPerFleet: 9, navalPowerBonus: 0.40 },  // france
    1: { startingArmies: 13, maxArmies: 25, fleetCount: 3, shipsPerFleet: 8, navalPowerBonus: 0.32 },  // russia
    2: { startingArmies: 6, maxArmies: 14, fleetCount: 7, shipsPerFleet: 14, navalPowerBonus: 1.32 },  // uk Royal Navy
  },
  sanguo_208: {
    0: { startingArmies: 12, maxArmies: 22, fleetCount: 2, shipsPerFleet: 6, navalPowerBonus: 0.10 },  // caowei
    1: { startingArmies: 7, maxArmies: 14, fleetCount: 4, shipsPerFleet: 10, navalPowerBonus: 0.78 },  // sunwu 江东水师
    2: { startingArmies: 5, maxArmies: 12, fleetCount: 1, shipsPerFleet: 5, navalPowerBonus: 0.28 },   // liubei
  },
  tang_755: {
    0: { startingArmies: 12, maxArmies: 24, fleetCount: 3, shipsPerFleet: 7, navalPowerBonus: 0.35 },  // tang
    1: { startingArmies: 7, maxArmies: 14 },                                                           // tibet
    2: { startingArmies: 6, maxArmies: 12 },                                                           // uyghur
    6: { startingArmies: 8, maxArmies: 16, fleetCount: 3, shipsPerFleet: 8, navalPowerBonus: 0.45 },   // abbasid
  },
  song_jin_1142: {
    0: { startingArmies: 10, maxArmies: 20, fleetCount: 2, shipsPerFleet: 5, navalPowerBonus: 0.12 },  // jin
    1: { startingArmies: 10, maxArmies: 20, fleetCount: 4, shipsPerFleet: 10, navalPowerBonus: 0.72 }, // song 南宋海船车船水师
  },
  zhanguo_260bce: {
    0: { startingArmies: 10, maxArmies: 20 }, // qin
    1: { startingArmies: 8, maxArmies: 16 },  // zhao
    2: { startingArmies: 6, maxArmies: 12, fleetCount: 2, shipsPerFleet: 6, navalPowerBonus: 0.30 },   // qi
    3: { startingArmies: 8, maxArmies: 16, fleetCount: 2, shipsPerFleet: 6, navalPowerBonus: 0.32 },   // chu
    4: { startingArmies: 5, maxArmies: 10 },  // wei
    5: { startingArmies: 4, maxArmies: 8 },   // han
    6: { startingArmies: 5, maxArmies: 10 },  // yan
  },
  ming_qing_1644: {
    0: { startingArmies: 10, maxArmies: 20, fleetCount: 2, shipsPerFleet: 6, navalPowerBonus: 0.25 },
    1: { startingArmies: 9, maxArmies: 18 },
    2: { startingArmies: 7, maxArmies: 15, fleetCount: 2, shipsPerFleet: 6, navalPowerBonus: 0.35 },
    4: { startingArmies: 4, maxArmies: 10, fleetCount: 4, shipsPerFleet: 11, navalPowerBonus: 0.88 }, // 郑氏海商舰队
  },
  rome_218bce: {
    0: { startingArmies: 9, maxArmies: 18, fleetCount: 4, shipsPerFleet: 9, navalPowerBonus: 0.62 },
    1: { startingArmies: 8, maxArmies: 16, fleetCount: 4, shipsPerFleet: 10, navalPowerBonus: 0.68 },
  },
  crusades_1187: {
    0: { startingArmies: 9, maxArmies: 18, fleetCount: 3, shipsPerFleet: 7, navalPowerBonus: 0.42 },
    7: { startingArmies: 4, maxArmies: 9, fleetCount: 4, shipsPerFleet: 10, navalPowerBonus: 0.82 }, // 威尼斯
  },
  europe_1870: {
    0: { startingArmies: 12, maxArmies: 24, fleetCount: 2, shipsPerFleet: 6, navalPowerBonus: 0.30 },
    2: { startingArmies: 11, maxArmies: 22, fleetCount: 5, shipsPerFleet: 10, navalPowerBonus: 0.72 },
    3: { startingArmies: 7, maxArmies: 16, fleetCount: 7, shipsPerFleet: 14, navalPowerBonus: 1.25 }, // 皇家海军
  },
  coldwar_1950: {
    0: { fleetCount: 9, shipsPerFleet: 16, navalPowerBonus: 1.38 },
    1: { fleetCount: 5, shipsPerFleet: 11, navalPowerBonus: 0.65 },
  },
  cuban_1962: {
    0: { startingArmies: 14, maxArmies: 28, fleetCount: 9, shipsPerFleet: 16, navalPowerBonus: 1.40 },
    1: { startingArmies: 15, maxArmies: 28, fleetCount: 6, shipsPerFleet: 12, navalPowerBonus: 0.85 },
    2: { startingArmies: 13, maxArmies: 26, fleetCount: 3, shipsPerFleet: 7, navalPowerBonus: 0.25 },
    4: { startingArmies: 7, maxArmies: 15, fleetCount: 5, shipsPerFleet: 12, navalPowerBonus: 0.95 },
  },
  chunqiu_632bce: {
    8: { fleetCount: 2, shipsPerFleet: 6, navalPowerBonus: 0.35 },
    9: { fleetCount: 2, shipsPerFleet: 6, navalPowerBonus: 0.35 },
  },
  hanwu_133bce: {
    0: { startingArmies: 12, maxArmies: 24, fleetCount: 3, shipsPerFleet: 7, navalPowerBonus: 0.42 },
    2: { fleetCount: 2, shipsPerFleet: 6, navalPowerBonus: 0.32 },
  },
  wudai_936: {
    2: { fleetCount: 3, shipsPerFleet: 8, navalPowerBonus: 0.48 },
    4: { fleetCount: 3, shipsPerFleet: 8, navalPowerBonus: 0.52 },
  },
  beifa_1927: {
    0: { startingArmies: 9, maxArmies: 20, fleetCount: 2, shipsPerFleet: 5, navalPowerBonus: 0.22 },
    1: { startingArmies: 9, maxArmies: 18, fleetCount: 2, shipsPerFleet: 6, navalPowerBonus: 0.28 },
  },
};

// MARK: - 4. 《全面抗战 1937》史实事件链 + `china_1931` 开局路线抉择
function buildChina1937Events() {
  return [
    {
      id: 'v3904_c37_lugouqiao',
      scenarioIds: ['china_1937'],
      triggerYear: 1937,
      triggerMonth: 7,
      minDay: 1,
      title: '卢沟桥事变 · 全民族抗战总动员',
      headline: '“地无分南北，年无分老幼，无论何人皆有守土抗战之责！”',
      dateLabel: '1937 年 7 月 7 日',
      body: '日军华北驻屯军炮击宛平城与卢沟桥，第二十九军奋起还击。南京、延安与晋绥、山东、新桂、川康、云南、西北马氏摒弃前嫌，正式结成抗日民族统一战线，各方援军共赴国难！',
      effectSummary: '巩固【抗日民族统一战线】并锁战；全线停息内战、共享军通海港，各省地方军将持续派遣远征援军驰援正面战场（收复失地自动归还法理原主）。',
      illustration: 'event_marco_polo_1937',
      actorSpecId: 'roc',
      targetSpecId: 'japan',
      choices: [
        {
          title: '地无分南北 · 全面抗战到底（史实）',
          subtitle: '激活全民族抗日统一战线，各省援军共赴前线',
          isHistorical: true,
          effectCode: 'united_front:uf_china_1937:抗日民族统一战线:roc:japan:roc,cpc,shanxi,shandong,guangxi,sichuan,yunnan,ma_clique|lock_war:japan:roc:1945|lock_war:japan:cpc:1945|buff:roc:庐山抗战宣言:12:20:1.06:0:220|buff:cpc:红军改编出师:18:24:1.12:0:220|tension:25',
          aiWeight: 0.96,
        },
        {
          title: '固守江淮 · 重点设防（架空）',
          subtitle: '先保长江防线与大后方工业，强化防御韧性',
          isHistorical: false,
          effectCode: 'united_front:uf_china_1937:抗日民族统一战线:roc:japan:roc,cpc,shanxi,shandong,guangxi,sichuan,yunnan,ma_clique|fortify:roc:6|buff:roc:江淮纵深固守:6:28:0.98:0:240|tension:15',
          aiWeight: 0.04,
        },
      ],
      maxYear: 1939,
    },
    {
      id: 'v3904_c37_songhu',
      scenarioIds: ['china_1937'],
      triggerYear: 1937,
      triggerMonth: 8,
      minDay: 32,
      title: '八·一三淞沪会战 · 日军跨海强攻上海',
      headline: '帝国海军第三舰队炮轰吴淞口，上海派遣军抢滩登陆！',
      dateLabel: '1937 年 8 月 13 日',
      body: '战火由华北骤燃至长江口。日本海军第三舰队封锁并炮击吴淞、虹口，掩护上海派遣军多路跨海登陆；中国军队调集德械主力与川桂滇湘各部血战闸北、宝山与罗店！',
      effectSummary: '日军强化第三舰队并对上海发起两栖登陆突击；国军获得淞沪血肉长城防御加成与增援。',
      illustration: 'scroll_songhu_1937',
      actorSpecId: 'japan',
      targetSpecId: 'roc',
      choices: [
        {
          title: '海陆并进 · 强登上海（史实）',
          subtitle: '第三舰队岸轰掩护，上海派遣军跨海突袭淞沪',
          isHistorical: true,
          effectCode: 'naval_stage:japan:上海:14:帝国海军第三舰队|amphibious_assault:japan:roc:上海:28000:Infantry:日军上海派遣军|deploy_army:roc:上海/南京:24000:Infantry:第九集团军援沪主力|buff:roc:血肉长城:10:26:1.02:0:180',
          aiWeight: 0.95,
        },
        {
          title: '仅以舰队封锁长江口（架空）',
          subtitle: '节省陆军兵力专注华北决战',
          isHistorical: false,
          effectCode: 'naval_stage:japan:上海:12:帝国海军第三舰队|buff:japan:华北重点突破:16:6:1.08:0:160',
          aiWeight: 0.05,
        },
      ],
      maxYear: 1940,
    },
    {
      id: 'v3904_c37_pingxingguan',
      scenarioIds: ['china_1937'],
      triggerYear: 1937,
      triggerMonth: 9,
      minDay: 68,
      title: '平型关大捷 · 忻口晋北会战',
      headline: '八路军第一一五师伏击板垣师团，打破日军不可战胜神话！',
      dateLabel: '1937 年 9 月 25 日',
      body: '八路军东渡黄河驰援晋绥，在平型关乔沟设伏痛击日军第五师团辎重与先头部队，随即与晋绥军、中央军卫立煌部并肩坚守忻口、太原一线。',
      effectSummary: '陕甘宁边区与晋绥军获得伏击与山地防御加成，增编太行敌后纵队。',
      illustration: 'scroll_hundred_regiments',
      actorSpecId: 'cpc',
      targetSpecId: 'japan',
      choices: [
        {
          title: '设伏乔沟 · 协防晋北（史实）',
          subtitle: '八路军主力进驻太行与晋北，与晋绥协同抗敌',
          isHistorical: true,
          effectCode: 'deploy_army:cpc:太原/大同/延安:18000:Infantry:八路军第一二九师|buff:cpc:平型关大捷:24:24:1.15:0:180|buff:shanxi:忻口血战:14:24:1.04:0:160',
          aiWeight: 0.96,
        },
        {
          title: '分兵敌后 · 广建根据地',
          subtitle: '优先扩大晋察冀与陕甘宁后方实力',
          isHistorical: false,
          effectCode: 'buff:cpc:敌后游击网络:16:30:1.18:0:220|manpower:cpc:10',
          aiWeight: 0.04,
        },
      ],
      maxYear: 1940,
    },
    {
      id: 'v3904_c37_jinshanwei',
      scenarioIds: ['china_1937'],
      triggerYear: 1937,
      triggerMonth: 11,
      minDay: 118,
      title: '杭州湾金山卫登陆 · 华东侧翼钳击',
      headline: '日军第十军借第四舰队掩护于杭州湾两栖登陆！',
      dateLabel: '1937 年 11 月 5 日',
      body: '淞沪战线胶着三月后，日军动用第四舰队掩护第十军奇袭杭州湾北岸金山卫，企图包抄上海与南京侧背；中国启动沿海工厂与高校西迁重庆的壮举。',
      effectSummary: '日军于杭州湾发起两栖登陆；国军获大后方迁厂补强。',
      illustration: 'scroll_songhu_1937',
      actorSpecId: 'japan',
      targetSpecId: 'roc',
      choices: [
        {
          title: '奇袭杭州湾 · 钳击京沪（史实）',
          subtitle: '第四舰队护航第十军登陆杭州湾侧翼',
          isHistorical: true,
          effectCode: 'naval_stage:japan:杭州:12:帝国海军第四舰队|amphibious_assault:japan:roc:杭州:24000:Infantry:日军第十军登陆兵团|ic:roc:10',
          aiWeight: 0.92,
        },
        {
          title: '正面强推太湖线',
          subtitle: '集中兵力正面压迫南京',
          isHistorical: false,
          effectCode: 'buff:japan:沪宁强攻:14:4:1.08:0:140',
          aiWeight: 0.08,
        },
      ],
      maxYear: 1941,
    },
    {
      id: 'v3904_c37_qingdao_xiamen',
      scenarioIds: ['china_1937'],
      triggerYear: 1938,
      triggerMonth: 1,
      minDay: 185,
      title: '青岛与厦门两栖登陆 · 东南海疆封锁',
      headline: '日本海军陆战队分袭青岛、厦门，全面封锁中国海岸！',
      dateLabel: '1938 年 1 月',
      body: '挟绝对制海权之利，日本海军第四舰队与第五舰队先后扑向青岛、烟台与厦门、福州等重要商港，企图切断中国全部海上外援通道。',
      effectSummary: '日军向青岛与厦门发动双路两栖突袭并加强封港；山东与福建守军紧急动员。',
      illustration: 'event_marco_polo_1937',
      actorSpecId: 'japan',
      targetSpecId: 'shandong',
      choices: [
        {
          title: '南北分袭青岛与厦门（史实）',
          subtitle: '全面夺占中国沿海要港切断海贸补给',
          isHistorical: true,
          effectCode: 'naval_stage:japan:青岛:12:帝国海军第四舰队|amphibious_assault:japan:shandong:青岛:20000:Infantry:日军青岛登陆支队|amphibious_assault:japan:roc:厦门:16000:Infantry:海军特别陆战队',
          aiWeight: 0.94,
        },
        {
          title: '专攻青岛保障胶济线',
          subtitle: '集中兵力打通山东半岛',
          isHistorical: false,
          effectCode: 'amphibious_assault:japan:shandong:青岛:24000:Infantry:日军胶东兵团',
          aiWeight: 0.06,
        },
      ],
      maxYear: 1942,
    },
    {
      id: 'v3904_c37_taierzhuang',
      scenarioIds: ['china_1937'],
      triggerYear: 1938,
      triggerMonth: 4,
      minDay: 268,
      title: '台儿庄大捷 · 运河古镇重创日军',
      headline: '李宗仁指挥桂川西北中央诸军协力围歼矶谷、板垣两部！',
      dateLabel: '1938 年 4 月 7 日',
      body: '滕县川军王铭章师血战殉国争取宝贵战机，第五战区李宗仁、孙连仲、张自忠、汤恩伯各部在台儿庄与日军展开惨烈巷战，歼敌万余，震动中外！',
      effectSummary: '国民政府、新桂系与川康军士气大振并获得徐州会战强力加成。',
      illustration: 'scroll_taierzhuang_1938',
      actorSpecId: 'guangxi',
      targetSpecId: 'japan',
      choices: [
        {
          title: '各部协同 · 决战台儿庄（史实）',
          subtitle: '正面战场抗战首次重大胜利',
          isHistorical: true,
          effectCode: 'buff:roc:台儿庄大捷:20:22:1.10:0:180|buff:guangxi:第五战区奇功:24:22:1.12:0:180|buff:sichuan:死守滕县壮歌:18:24:1.08:0:180',
          aiWeight: 0.96,
        },
        {
          title: '诱敌深入 · 保存主力',
          subtitle: '有序转进大别山与武汉外围',
          isHistorical: false,
          effectCode: 'fortify:roc:4|morale:roc:12|morale:guangxi:12',
          aiWeight: 0.04,
        },
      ],
      maxYear: 1942,
    },
    {
      id: 'v3904_c37_guangzhou_landing',
      scenarioIds: ['china_1937'],
      triggerYear: 1938,
      triggerMonth: 10,
      minDay: 455,
      title: '大亚湾登陆 · 广州与武汉双线大会战',
      headline: '日军第二十一军自大亚湾强行登岸直扑广州，武汉保卫战同步进入白热化！',
      dateLabel: '1938 年 10 月 12 日',
      body: '为截断粤汉铁路这一中国最后主要海港补给动脉，日本华南特遣舰队护送第二十一军于大亚湾登陆猛攻广州；与此同时长江两岸百万大军展开武汉会战，抗战步入战略相持！',
      effectSummary: '日军对广州发起大规模两栖登陆；国军获武汉与华南持久战动员。',
      illustration: 'scroll_songhu_1937',
      actorSpecId: 'japan',
      targetSpecId: 'roc',
      choices: [
        {
          title: '海陆奇袭大亚湾与广州（史实）',
          subtitle: '切断华南港口外援线，迫使中国转入内陆',
          isHistorical: true,
          effectCode: 'naval_stage:japan:广州:14:帝国海军第五舰队|amphibious_assault:japan:roc:广州:28000:Infantry:日军第二十一军|buff:roc:战略相持韧性:12:24:1.02:0:220',
          aiWeight: 0.95,
        },
        {
          title: '全力合围武汉',
          subtitle: '暂缓华南登陆，集中兵力进攻华中',
          isHistorical: false,
          effectCode: 'buff:japan:武汉总攻:18:6:1.08:0:160',
          aiWeight: 0.05,
        },
      ],
      maxYear: 1943,
    },
    {
      id: 'v3904_c37_changsha',
      scenarioIds: ['china_1937'],
      triggerYear: 1939,
      triggerMonth: 9,
      minDay: 800,
      title: '长沙会战 · 薛岳「天炉战法」',
      headline: '第九战区诱敌深入、伏击侧翼，三挫日军长沙攻势！',
      dateLabel: '1939 年 9 月',
      body: '日军第十一军多次大举南犯湘北，薛岳依托湘赣山地与水网地形布设「天炉战法」，破路坚壁、节节迟滞、四面合围，成功屏护大西南门户。',
      effectSummary: '国民政府获强力本土防御加成与第九战区增援。',
      illustration: 'scroll_changsha_1939',
      actorSpecId: 'roc',
      targetSpecId: 'japan',
      choices: [
        {
          title: '布设天炉 · 决胜湘北（史实）',
          subtitle: '大幅提升防御与反击战力',
          isHistorical: true,
          effectCode: 'buff:roc:长沙天炉战法:22:30:1.08:0:240|deploy_army:roc:长沙/衡阳:20000:Infantry:第九战区反击兵团',
          aiWeight: 0.95,
        },
        {
          title: '主动北出反攻武汉',
          subtitle: '以攻代守牵制日军',
          isHistorical: false,
          effectCode: 'buff:roc:湘鄂反攻锐师:28:12:1.14:0:180',
          aiWeight: 0.05,
        },
      ],
      maxYear: 1944,
    },
    {
      id: 'v3904_c37_hundred_regiments',
      scenarioIds: ['china_1937'],
      triggerYear: 1940,
      triggerMonth: 8,
      minDay: 1130,
      title: '百团大战 · 华北交通总破袭',
      headline: '八路军百余团全线出击正太、同蒲、平汉铁路！',
      dateLabel: '1940 年 8 月 20 日',
      body: '彭德怀指挥华北八路军 105 个团发起大规模交通破袭与拔点战役，沉重打击日军“囚笼政策”，鼓舞全国军民抗战信心。',
      effectSummary: '陕甘宁边区获大幅进攻机动加成并增编华北纵队。',
      illustration: 'scroll_hundred_regiments',
      actorSpecId: 'cpc',
      targetSpecId: 'japan',
      choices: [
        {
          title: '全线破袭 · 粉碎囚笼（史实）',
          subtitle: '重创日军华北交通补给线',
          isHistorical: true,
          effectCode: 'buff:cpc:百团大战:28:22:1.20:0:240|deploy_army:cpc:太原/延安/石家庄:22000:Infantry:晋察冀破袭纵队',
          aiWeight: 0.94,
        },
        {
          title: '隐蔽精干 · 积蓄反攻力量',
          subtitle: '稳固根据地经济与兵源',
          isHistorical: false,
          effectCode: 'manpower:cpc:16|ic:cpc:12|buff:cpc:敌后休整:12:28:1.10:0:240',
          aiWeight: 0.06,
        },
      ],
      maxYear: 1945,
    },
    {
      id: 'v3904_c37_hongkong_1941',
      scenarioIds: ['china_1937'],
      triggerYear: 1941,
      triggerMonth: 12,
      minDay: 1615,
      title: '太平洋风云 · 香港攻略与滇缅远征',
      headline: '日军渡海猛攻英属香港，中国远征军与英印联手保卫滇缅线！',
      dateLabel: '1941 年 12 月 8 日',
      body: '太平洋战争爆发，日军随即向英属香港发起海陆进攻并威胁缅甸；中国与盟国正式并肩作战，组建中国远征军入缅协同作战。',
      effectSummary: '日本对英属香港宣战并跨海强攻；英属印缅向中国提供军援并协同对日作战。',
      illustration: 'scroll_singapore_1942',
      actorSpecId: 'japan',
      targetSpecId: 'uk_hk',
      choices: [
        {
          title: '攻略香港 · 南进太平洋（史实）',
          subtitle: '全面打响东亚与东南亚海陆联合作战',
          isHistorical: true,
          effectCode: 'war:japan:uk_hk:1|war:japan:uk_india:1|amphibious_assault:japan:uk_hk:香港:18000:Infantry:日军第三十八师团|deploy_army:roc:昆明/重庆:22000:Infantry:中国远征军主力|ally:roc:uk_india',
          aiWeight: 0.92,
        },
        {
          title: '避免与英国开战（架空）',
          subtitle: '专注中国大陆战事',
          isHistorical: false,
          effectCode: 'buff:japan:大陆决战:14:12:1.05:0:180',
          aiWeight: 0.08,
        },
      ],
      maxYear: 1946,
    },
  ];
}

function buildChina1931OpeningChoice() {
  return {
    id: 'v3904_c31_resistance_path',
    scenarioIds: ['china_1931'],
    triggerYear: 1931,
    triggerMonth: 10,
    minDay: 22,
    title: '国难抉择 · 抗战方略定策',
    headline: '白山黑水告急！全国抗日救亡浪潮席卷南北',
    dateLabel: '1931 年 10 月',
    body: '柳条湖炮声响起后，东北告急电报雪片般飞抵南京。摆在全民族面前有两条道路：依史实渐进周旋、待西安事变与七七事变后再举国决战；或当下立刻停止内战、提前六年结成全民族抗日统一战线驰援关外！',
    effectSummary: '可选「史实渐进（九一八 → 一·二八 → 西安 → 七七）」或「提前全民族抗战（立即结成抗日统一战线，各省出兵共御日寇）」。',
    illustration: 'event_mukden_1931',
    actorSpecId: 'roc',
    targetSpecId: 'japan',
    choices: [
      {
        title: '史实渐进 · 蓄力待发（史实）',
        subtitle: '按真实历史进程演进，经一·二八、长城、西安事变步入全面抗战',
        isHistorical: true,
        effectCode: 'ic:roc:6|buff:roc:整军备战:6:12:1.02:0:180',
        aiWeight: 0.65,
      },
      {
        title: '立即停战 · 提前全民族抗战（架空）',
        subtitle: '当下结成【抗日民族统一战线】，诸省出兵驰援东北与华北！',
        isHistorical: false,
        effectCode: 'remove_spirit:northeast:spirit_non_resistance_1931|remove_spirit:roc:spirit_warlord_fragmentation_1931|united_front:uf_china_1931:抗日民族统一战线:roc:japan:roc,northeast,cpc,shanxi,guangxi,sichuan,yunnan,ma_clique|lock_war:japan:roc:1945|naval_stage:japan:上海:12:帝国海军第三舰队|buff:roc:提前全面抗战:12:18:1.06:0:220|tension:28',
        aiWeight: 0.35,
      },
    ],
    maxYear: 1933,
  };
}

function writeBothPacksAndManifest(fileName, kind, packId, payloadObject, manifestExtra) {
  const { buffer, sha256 } = encodeLGCP({ kind, packId, payloadObject });
  fs.writeFileSync(path.join(APP_PACKS, fileName), buffer);
  fs.writeFileSync(path.join(SPM_PACKS, fileName), buffer);
  for (const dir of [APP_PACKS, SPM_PACKS]) {
    const mfPath = path.join(dir, 'manifest.json');
    const mf = JSON.parse(fs.readFileSync(mfPath, 'utf8'));
    const entry = mf.packs.find((x) => x.file === fileName);
    if (!entry) throw new Error(`Missing manifest entry ${fileName} in ${mfPath}`);
    Object.assign(entry, manifestExtra, { bytes: buffer.length, sha256 });
    delete entry.eventCount;
    delete entry.coreCount;
    fs.writeFileSync(mfPath, `${JSON.stringify(mf, null, 2)}\n`, 'utf8');
  }
  return { bytes: buffer.length, sha256 };
}

function main() {
  // === Part A: historical_roster_v1.lgcp ===
  const rosterDec = decodeLGCP(fs.readFileSync(path.join(APP_PACKS, 'historical_roster_v1.lgcp')));
  const rp = rosterDec.payload;
  const sc = rp.scenarios;

  // 1. 写入全新 china_1937（19 国完整真实名录）
  sc.china_1937 = buildChina1937Roster();

  // 2. 为 12 部扩展剧本补齐 160+ 真实历史名将、名相、外交家与海军提督
  let addedPeople = 0;
  for (const [sid, byIdx] of Object.entries(EXTRA_NOTABLES)) {
    const arr = sc[sid];
    if (!arr) continue;
    for (const [idxStr, list] of Object.entries(byIdx)) {
      const entry = arr.find((x) => x.nationIndex === Number(idxStr));
      if (!entry) continue;
      const before = entry.notables?.length || 0;
      addUniqueNotables(entry, list);
      addedPeople += (entry.notables?.length || 0) - before;
    }
  }

  // 3. 写入核心与海洋强权真实 OOB 与海军战力加成
  for (const [sid, byIdx] of Object.entries(POWER_PATCHES)) {
    const arr = sc[sid];
    if (!arr) continue;
    for (const [idxStr, patch] of Object.entries(byIdx)) {
      const entry = arr.find((x) => x.nationIndex === Number(idxStr));
      if (entry) patchPower(entry, patch);
    }
  }

  // 4. 兜底确保全部 25 部剧本 100% 国家均有显式 startingArmies 与 maxArmies
  let backfilledArmies = 0;
  for (const arr of Object.values(sc)) {
    for (const entry of arr) {
      const pw = entry.power;
      if (!pw) continue;
      if (pw.startingArmies == null) {
        const raw = Math.round(0.9 + (pw.industryIndex ?? 1) * 2.0 + (pw.manpowerScale ?? 1) * 1.4 + (pw.techMil ?? 3) * 0.35);
        pw.startingArmies = (pw.industryIndex < 0.85 && pw.manpowerScale < 0.65)
          ? Math.max(1, Math.min(2, raw))
          : Math.max(2, Math.min(14, raw));
        backfilledArmies += 1;
      }
      if (pw.maxArmies == null) {
        pw.maxArmies = Math.max(pw.startingArmies + 2, Math.min(30, Math.round(pw.startingArmies * 1.85)));
      }
    }
  }

  const scenarioCount = Object.keys(sc).length;
  const nationCount = Object.values(sc).reduce((s, a) => s + a.length, 0);
  const rosterInfo = writeBothPacksAndManifest('historical_roster_v1.lgcp', 'roster', rp.packId, rp, {
    scenarioCount,
    nationCount,
  });

  // === Part B: historical_events_v1.lgcp ===
  const evDec = decodeLGCP(fs.readFileSync(path.join(APP_PACKS, 'historical_events_v1.lgcp')));
  const ep = evDec.payload;
  const core = Array.isArray(ep.coreEvents) ? ep.coreEvents : [];

  // 去重追加 china_1937 事件链与 china_1931 开局抗战路线抉择
  const newEvents = [buildChina1931OpeningChoice(), ...buildChina1937Events()];
  const newIds = new Set(newEvents.map((x) => x.id));
  const filteredCore = core.filter((x) => !newIds.has(x.id));

  // 优化 china_1931 关键事件链（消除 1850 天卡死 + 接入 united_front + 提高史实抗战权重）
  for (const ev of filteredCore) {
    if (ev.id === 'marco_polo_1937') {
      ev.minDay = 520;
      if (ev.choices?.[0]) {
        if (!ev.choices[0].effectCode.includes('united_front:')) {
          ev.choices[0].effectCode += '|united_front:uf_china_1931:抗日民族统一战线:roc:japan:roc,cpc,shanxi,guangxi,sichuan,yunnan,ma_clique';
        }
        ev.choices[0].aiWeight = 0.96;
      }
      if (ev.choices?.[1]) ev.choices[1].aiWeight = 0.04;
    } else if (ev.id === 'songhu_1937') {
      ev.minDay = 550;
      if (ev.choices?.[0]) ev.choices[0].aiWeight = 0.95;
    } else if (ev.id === 'suiyuan_1936') {
      ev.minDay = 400;
    } else if (ev.id === 'chongqing_factory_move_1937') {
      ev.minDay = 620;
    }
  }

  ep.coreEvents = [...filteredCore, ...newEvents];
  const eventCount = ep.coreEvents.length + (ep.v23Events?.length || 0);
  const eventsInfo = writeBothPacksAndManifest('historical_events_v1.lgcp', 'events', ep.packId, ep, {
    coreEventCount: ep.coreEvents.length,
    v23EventCount: ep.v23Events?.length || 0,
  });

  // 验证双份逐字节一致
  for (const f of ['historical_roster_v1.lgcp', 'historical_events_v1.lgcp', 'manifest.json']) {
    const a = fs.readFileSync(path.join(APP_PACKS, f));
    const b = fs.readFileSync(path.join(SPM_PACKS, f));
    if (!a.equals(b)) throw new Error(`App/SPM mismatch on ${f}`);
  }

  console.log(JSON.stringify({
    roster: { scenarioCount, nationCount, addedPeople, backfilledArmies, ...rosterInfo },
    events: { eventCount, addedEvents: newEvents.length, ...eventsInfo },
    china1937People: sc.china_1937.reduce((s, x) => s + 1 + (x.notables?.length || 0) + (x.successors?.length || 0), 0),
  }, null, 2));
}

main();
