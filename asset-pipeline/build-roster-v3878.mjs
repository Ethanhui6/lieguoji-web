#!/usr/bin/env node
/**
 * 《列国纪》v38.7.8 历史人物与国力名录升级脚本（12 → 24 部全覆盖 + 冷战 1950 扩展至 28 国）
 * - 同步修正 12 部核心剧本已勘误的开局君主/领袖名录（保持既有单测索引与断言 100% 兼容）；
 * - 为 `coldwar_1950` 追加索引 12..27 共 16 个 1950 年主要主权国家真实领袖、内阁/将领、党派、家族与国力编制（零额外核弹）；
 * - 为全部 12 部 V22/V23 扩展剧本补齐离线 `HistoricalNationRoster`（含代表性史实名将、谋臣、海军上将、党派与精准时代科技/编制）；
 * - 输出逐字节一致的 App 与 SPM 双份 `historical_roster_v1.lgcp` 并同步更新双份 `manifest.json`。
 */

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { decodeLGCP, encodeLGCP } from './content-pack-compiler.mjs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, '..');
const APP_PACKS = path.join(REPO_ROOT, 'ios-native', 'Resources', 'ContentPacks');
const SPM_PACKS = path.join(REPO_ROOT, 'ios-native', 'Core', 'Sources', 'LieguojiCore', 'Resources', 'ContentPacks');
const CONTENT_DIR = path.join(REPO_ROOT, 'ios-native', 'Core', 'Sources', 'LieguojiCore', '07_ContentRuntime');

function person(name, surname, given, title, age, mil, adm, dip, cha, role = 'Ruler', traits = [], relationNote = '', gender = 0) {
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

function splitName(full, culture) {
  if (!full) return ['', ''];
  if (full.includes('·')) {
    const parts = full.split('·').filter(Boolean);
    if (culture === 'chinese' || culture === 'mongol' || culture === 'tibetan') {
      return [parts[0], parts.slice(1).join('·')];
    }
    return [parts[parts.length - 1], parts.slice(0, -1).join('·')];
  }
  const cjk = ['chinese', 'japanese', 'korean', 'vietnamese'];
  if (cjk.includes(culture)) {
    const doubleSurnames = ['爱新觉罗', '长宗我部', '宇喜多', '司马', '诸葛', '欧阳', '上官', '夏侯', '公孙', '完颜', '耶律', '慕容', '宇文', '独孤', '拓跋', '长尾', '上杉', '织田', '武田', '北条', '毛利', '三好', '岛津', '德川', '丰臣', '今川', '松平', '伊达', '最上', '南部', '佐竹', '北畠', '尼子', '浅井', '朝仓', '六角', '斋藤', '大友', '足利'];
    for (const ds of doubleSurnames) {
      if (full.startsWith(ds) && full.length > ds.length) {
        return [ds, full.slice(ds.length)];
      }
    }
    if (full.length >= 2) return [full.slice(0, 1), full.slice(1)];
  }
  return [full.slice(0, Math.min(2, full.length)), full];
}

function parseExpansionScenarios(swiftPath) {
  const src = fs.readFileSync(swiftPath, 'utf8');
  const results = [];
  const scRe = /private\s+static\s+let\s+\w+\s*=\s*HistoricalScenario\s*\(/g;
  let m;
  while ((m = scRe.exec(src)) !== null) {
    let depth = 1;
    let i = m.index + m[0].length;
    let inStr = false;
    while (i < src.length && depth > 0) {
      const ch = src[i];
      if (ch === '"' && src[i - 1] !== '\\') inStr = !inStr;
      else if (!inStr) {
        if (ch === '(') depth += 1;
        else if (ch === ')') depth -= 1;
      }
      i += 1;
    }
    const block = src.slice(m.index, i);
    const id = block.match(/\bid:\s*"([^"]+)"/)?.[1];
    const year = Number(block.match(/\byear:\s*(-?\d+)/)?.[1] ?? 0);
    const eraOverride = block.match(/\beraOverride:\s*"([^"]+)"/)?.[1] ?? 'medieval';
    if (!id) continue;

    const nations = [];
    const nRe = /HistoricalNationSpec\s*\(/g;
    let nm;
    while ((nm = nRe.exec(block)) !== null) {
      let nd = 1;
      let j = nm.index + nm[0].length;
      let ns = false;
      while (j < block.length && nd > 0) {
        const c = block[j];
        if (c === '"' && block[j - 1] !== '\\') ns = !ns;
        else if (!ns) {
          if (c === '(') nd += 1;
          else if (c === ')') nd -= 1;
        }
        j += 1;
      }
      const nb = block.slice(nm.index, j);
      const getStr = (k) => nb.match(new RegExp(`\\b${k}:\\s*"([^"]*)"`))?.[1] ?? '';
      const getInt = (k, def = 72) => Number(nb.match(new RegExp(`\\b${k}:\\s*(-?\\d+)`))?.[1] ?? def);
      nations.push({
        id: getStr('id'),
        name: getStr('name'),
        culture: getStr('culture'),
        polity: getStr('polity'),
        style: getStr('style'),
        rulerName: getStr('rulerName'),
        rulerTitle: getStr('rulerTitle'),
        headOfGovernment: getStr('headOfGovernment'),
        headOfGovernmentTitle: getStr('headOfGovernmentTitle'),
        mil: getInt('rulerMilitary', 74),
        adm: getInt('rulerAdmin', 74),
        dip: getInt('rulerDiplo', 74),
        cha: getInt('rulerCharisma', 74),
        anchorCount: (nb.match(/HistoricalAnchor\s*\(/g) ?? []).length,
      });
    }
    results.push({ id, year, eraOverride, nations });
  }
  return results;
}

const ERA_BASE_TECH = {
  antiquity: [1, 1, 1, 1],
  medieval: [2, 2, 2, 2],
  gunpowder: [3, 3, 3, 3],
  ww1: [4, 4, 4, 4],
  ww2: [5, 5, 5, 5],
  modern: [6, 6, 6, 6],
};

// 精选扩展剧本关键强国真实名将、谋臣、提督、国力与海军配置
const CURATED_EXPANSION = {
  'rome_218bce:rome': {
    age: 42,
    power: { industryIndex: 1.85, manpowerScale: 1.45, fleetCount: 3, shipsPerFleet: 6, navalPowerBonus: 0.22, startingArmies: 9, maxArmies: 18, warSupport: 78, isLifetimeRuler: false, termYears: 2, stateTraits: ['WellTrained', 'FieldCombatElite'] },
    notables: [
      person('费边·马克西姆斯', '费边', '马克西姆斯', '独裁官', 62, 88, 86, 84, 84, 'WarCommander', ['Patient', 'Strategist'], '拖延战名将'),
      person('大西庇阿', '西庇阿', '普布利乌斯', '执政官·统帅', 18, 97, 86, 88, 95, 'WarCommander', ['Genius', 'Tactician'], '扎马之战常胜帅'),
      person('马塞卢斯', '马塞卢斯', '马尔库斯', '罗马之剑', 50, 89, 76, 74, 84, 'WarCommander', ['Brave', 'BattleHardened'], '五任执政官'),
    ],
    parties: [{ name: '元老院贵族派', seats: 62 }, { name: '平民议会派', seats: 38 }],
  },
  'rome_218bce:carthage': {
    age: 29,
    power: { industryIndex: 1.75, manpowerScale: 1.25, fleetCount: 3, shipsPerFleet: 6, navalPowerBonus: 0.24, startingArmies: 8, maxArmies: 16, warSupport: 74, isLifetimeRuler: false, termYears: 4, stateTraits: ['NavalTradition'] },
    notables: [
      person('哈斯德鲁巴·巴卡', '巴卡', '哈斯德鲁巴', '伊比利亚统帅', 27, 87, 78, 76, 82, 'WarCommander', ['Brave', 'Strategist'], '汉尼拔之弟'),
      person('马戈·巴卡', '巴卡', '马戈', '骑兵名将', 25, 85, 72, 74, 80, 'WarCommander', ['CavalryTradition'], '巴卡家族幼弟'),
      person('汉诺', '汉诺', '大汉诺', '百人议会领袖', 58, 66, 84, 80, 74, 'Treasurer', ['Financier'], '元老院和平派'),
    ],
    parties: [{ name: '巴卡主战派', seats: 56 }, { name: '商贾元老派', seats: 44 }],
  },
  'rome_218bce:seleucid': {
    age: 24,
    power: { industryIndex: 1.65, manpowerScale: 1.4, fleetCount: 2, shipsPerFleet: 4, startingArmies: 7, maxArmies: 15, warSupport: 64, stateTraits: ['CavalryTradition'] },
    notables: [
      person('宙克西斯', '宙克西斯', '宙克西斯', '小亚细亚总督', 44, 82, 82, 80, 78, 'Chancellor', ['Administrator'], '安条克三世重臣'),
    ],
  },
  'rome_218bce:ptolemy': {
    age: 26,
    power: { industryIndex: 1.55, manpowerScale: 1.25, fleetCount: 2, shipsPerFleet: 5, navalPowerBonus: 0.16, startingArmies: 6, maxArmies: 13, warSupport: 56 },
    notables: [
      person('索西比乌斯', '索西比乌斯', '索西比乌斯', '宰相', 52, 64, 82, 84, 72, 'Chancellor', ['Diplomatic'], '亚历山大宫廷重臣'),
    ],
  },
  'crusades_1187:ayyubid': {
    age: 50,
    power: { industryIndex: 1.9, manpowerScale: 1.5, fleetCount: 2, shipsPerFleet: 5, startingArmies: 9, maxArmies: 18, warSupport: 82, stateTraits: ['CavalryTradition', 'FieldCombatElite'] },
    notables: [
      person('阿迪勒一世', '阿迪勒', '赛义夫丁', '埃及副王', 42, 84, 88, 92, 84, 'Chancellor', ['MasterDiplomat'], '萨拉丁之弟'),
      person('塔基·丁', '阿尤布', '奥马尔', '骑兵统帅', 48, 86, 74, 72, 80, 'WarCommander', ['Brave'], '赫丁之战右翼主将'),
    ],
  },
  'crusades_1187:england_crusade': {
    age: 54,
    power: { industryIndex: 1.55, manpowerScale: 1.15, fleetCount: 3, shipsPerFleet: 5, navalPowerBonus: 0.18, startingArmies: 6, maxArmies: 13, warSupport: 68 },
    successors: [person('理查一世', '金雀花', '理查', '王储·狮心王', 30, 96, 70, 76, 94, 'Successor', ['Brave', 'Tactician'], '1189年即位')],
    notables: [
      person('威廉·马歇尔', '马歇尔', '威廉', '王国元帅', 41, 90, 84, 86, 90, 'WarCommander', ['Just', 'Veteran'], '英格兰第一骑士'),
    ],
  },
  'crusades_1187:hre': {
    age: 65,
    power: { industryIndex: 1.95, manpowerScale: 1.45, fleetCount: 1, shipsPerFleet: 4, startingArmies: 8, maxArmies: 17, warSupport: 72 },
    successors: [person('亨利六世', '霍亨斯陶芬', '亨利', '罗马人之王', 22, 82, 84, 82, 80, 'Successor', ['Ambitious'], '巴巴罗萨长子')],
  },
  'crusades_1187:venice': {
    age: 68,
    power: { industryIndex: 1.65, manpowerScale: 0.8, fleetCount: 3, shipsPerFleet: 6, navalPowerBonus: 0.30, startingArmies: 4, maxArmies: 9, warSupport: 60 },
    successors: [person('恩里科·丹多洛', '丹多洛', '恩里科', '元老·后任总督', 80, 82, 92, 94, 86, 'Successor', ['MasterDiplomat'], '1192年当选总督')],
  },
  'ming_qing_1644:qing': {
    age: 32,
    fixedEraName: '顺治',
    power: { industryIndex: 1.55, manpowerScale: 1.35, fleetCount: 1, shipsPerFleet: 4, startingArmies: 10, maxArmies: 20, warSupport: 88, stateTraits: ['CavalryTradition', 'WellTrained', 'FieldCombatElite'] },
    successors: [person('爱新觉罗·福临', '爱新觉罗', '福临', '顺治皇帝', 6, 72, 80, 78, 82, 'Successor', ['Scholar'], '清世祖')],
    notables: [
      person('爱新觉罗·多铎', '爱新觉罗', '多铎', '豫亲王', 30, 93, 72, 70, 86, 'WarCommander', ['Brave', 'Conqueror'], '八旗悍将'),
      person('吴三桂', '吴', '三桂', '平西王', 32, 88, 76, 74, 78, 'WarCommander', ['BattleHardened'], '关宁铁骑统帅'),
      person('范文程', '范', '文程', '内秘书院大学士', 47, 68, 92, 90, 82, 'Chancellor', ['Administrator'], '清初谋主'),
    ],
  },
  'ming_qing_1644:dashun': {
    age: 38,
    fixedEraName: '永昌',
    power: { industryIndex: 1.35, manpowerScale: 1.55, startingArmies: 9, maxArmies: 18, warSupport: 80 },
    notables: [
      person('刘宗敏', '刘', '宗敏', '权将军', 37, 88, 52, 48, 76, 'WarCommander', ['Brave', 'Hawkish'], '大顺第一猛将'),
      person('李岩', '李', '岩', '制将军', 38, 78, 86, 84, 86, 'Chancellor', ['Scholar', 'Just'], '均田免粮谋士'),
    ],
  },
  'ming_qing_1644:nanming': {
    age: 37,
    fixedEraName: '弘光',
    power: { industryIndex: 1.85, manpowerScale: 1.65, fleetCount: 2, shipsPerFleet: 5, startingArmies: 8, maxArmies: 17, warSupport: 64 },
    notables: [
      person('史可法', '史', '可法', '兵部尚书·督师', 43, 84, 88, 84, 94, 'WarCommander', ['Just', 'Beloved'], '督师扬州'),
      person('李定国', '李', '定国', '晋王名将', 23, 94, 80, 78, 90, 'WarCommander', ['Strategist', 'Brave'], '两蹶名王'),
      person('马士英', '马', '士英', '内阁首辅', 53, 62, 74, 72, 60, 'Chancellor', ['Stubborn'], '弘光朝首辅'),
    ],
  },
  'ming_qing_1644:zheng_fleet': {
    age: 40,
    power: { industryIndex: 1.35, manpowerScale: 0.9, fleetCount: 4, shipsPerFleet: 7, navalPowerBonus: 0.35, startingArmies: 5, maxArmies: 11, warSupport: 72, stateTraits: ['NavalTradition'] },
    successors: [person('郑成功', '郑', '成功', '延平郡王·国姓爷', 20, 95, 86, 84, 96, 'Successor', ['NavalMastery', 'Brave'], '收复台湾名将')],
    notables: [person('施琅', '施', '琅', '水师副将', 23, 88, 76, 74, 76, 'Admiral', ['NavalMastery'], '东南水师宿将')],
  },
  'europe_1870:prussia_1870': {
    age: 73,
    power: { industryIndex: 3.1, manpowerScale: 1.65, techMil: 5, techEco: 5, techSta: 5, techNav: 3, fleetCount: 2, shipsPerFleet: 5, startingArmies: 14, maxArmies: 26, warSupport: 86, stateTraits: ['WellTrained', 'FieldCombatElite'] },
    notables: [
      person('奥托·冯·俾斯麦', '俾斯麦', '奥托', '联邦宰相', 55, 82, 95, 98, 90, 'Chancellor', ['MasterDiplomat', 'IronFist'], '铁血宰相'),
      person('赫尔穆特·冯·毛奇', '毛奇', '赫尔穆特', '总参谋长·元帅', 69, 98, 90, 82, 86, 'WarCommander', ['Genius', 'Strategist'], '普军总参谋长'),
      person('阿尔布雷希特·冯·罗恩', '罗恩', '阿尔布雷希特', '陆军大臣', 67, 86, 92, 78, 80, 'Treasurer', ['Administrator', 'Reformer'], '兵制改革家'),
    ],
  },
  'europe_1870:france_1870': {
    age: 62,
    power: { industryIndex: 2.75, manpowerScale: 1.5, techMil: 4, techEco: 4, techSta: 4, techNav: 4, fleetCount: 4, shipsPerFleet: 7, navalPowerBonus: 0.25, startingArmies: 11, maxArmies: 22, warSupport: 74 },
    notables: [
      person('帕特里斯·德·麦克马洪', '麦克马洪', '帕特里斯', '帝国元帅', 62, 80, 74, 72, 82, 'WarCommander', ['Brave', 'Veteran'], '色当战线统帅'),
      person('莱昂·甘必大', '甘必大', '莱昂', '国防部长', 32, 76, 84, 86, 90, 'Chancellor', ['Charismatic'], '国防政府领袖'),
    ],
  },
  'chunqiu_632bce:jin_632': {
    age: 65,
    power: { industryIndex: 1.55, manpowerScale: 1.35, startingArmies: 8, maxArmies: 15, warSupport: 78, stateTraits: ['WellTrained'] },
    notables: [
      person('先轸', '先', '轸', '中军元帅', 44, 95, 80, 76, 86, 'WarCommander', ['Genius', 'Tactician'], '城濮之战主帅'),
      person('狐偃', '狐', '偃', '上军佐·谋主', 58, 80, 90, 92, 86, 'Chancellor', ['MasterDiplomat'], '晋文公舅氏'),
      person('赵衰', '赵', '衰', '卿大夫', 54, 76, 92, 88, 86, 'Treasurer', ['Administrator'], '晋国贤卿'),
    ],
  },
  'chunqiu_632bce:chu_632': {
    age: 56,
    power: { industryIndex: 1.6, manpowerScale: 1.5, startingArmies: 8, maxArmies: 16, warSupport: 76 },
    notables: [
      person('成得臣', '成', '得臣', '令尹·子玉', 48, 88, 76, 68, 82, 'WarCommander', ['Brave', 'Hawkish'], '楚国令尹'),
    ],
  },
  'chunqiu_632bce:qin_632': {
    age: 50,
    power: { industryIndex: 1.35, manpowerScale: 1.25, startingArmies: 6, maxArmies: 13, warSupport: 72 },
    notables: [
      person('百里奚', '百里', '奚', '上大夫', 72, 70, 94, 92, 88, 'Chancellor', ['Scholar', 'Administrator'], '五羖大夫'),
      person('孟明视', '百里', '视', '秦军主帅', 36, 84, 76, 72, 82, 'WarCommander', ['Brave', 'Patient'], '崤之战后雪耻'),
    ],
  },
  'hanwu_133bce:han_133': {
    age: 23,
    fixedEraName: '元光',
    power: { industryIndex: 2.35, manpowerScale: 1.85, fleetCount: 2, shipsPerFleet: 4, startingArmies: 12, maxArmies: 24, warSupport: 80, stateTraits: ['WellTrained', 'FieldCombatElite'] },
    notables: [
      person('卫青', '卫', '青', '大司马大将军', 28, 97, 84, 82, 92, 'WarCommander', ['Genius', 'Strategist'], '七出匈奴未尝败'),
      person('霍去病', '霍', '去病', '骠骑将军', 18, 99, 72, 70, 94, 'WarCommander', ['CavalryTradition', 'Conqueror'], '封狼居胥'),
      person('张骞', '张', '骞', '博望侯', 31, 74, 84, 98, 90, 'Diplomat', ['MasterDiplomat', 'Visionary'], '凿空西域'),
      person('桑弘羊', '桑', '弘羊', '大司农', 20, 62, 96, 80, 76, 'Treasurer', ['Financier'], '盐铁官营'),
    ],
  },
  'hanwu_133bce:xiongnu_133': {
    age: 48,
    power: { industryIndex: 1.2, manpowerScale: 1.35, startingArmies: 9, maxArmies: 18, warSupport: 84, stateTraits: ['CavalryTradition'] },
    notables: [
      person('伊稚斜', '挛鞮', '伊稚斜', '左谷蠡王', 34, 88, 72, 70, 82, 'WarCommander', ['Brave', 'Hawkish'], '后继任单于'),
    ],
  },
  'wudai_936:liao_936': {
    age: 34,
    power: { industryIndex: 1.55, manpowerScale: 1.35, startingArmies: 8, maxArmies: 16, warSupport: 82, stateTraits: ['CavalryTradition'] },
    notables: [
      person('耶律屋质', '耶律', '屋质', '于越', 21, 86, 86, 88, 86, 'Chancellor', ['Strategist'], '契丹名臣'),
      person('赵延寿', '赵', '延寿', '幽州节度使', 36, 82, 78, 76, 76, 'WarCommander', ['Ambitious'], '汉军统帅'),
    ],
  },
  'wudai_936:southern_tang_936': {
    age: 36,
    power: { industryIndex: 1.75, manpowerScale: 1.3, fleetCount: 2, shipsPerFleet: 5, startingArmies: 6, maxArmies: 13, warSupport: 58 },
    successors: [person('李昪', '李', '昪', '齐王·南唐烈祖', 48, 78, 92, 88, 88, 'Successor', ['Administrator', 'Reformer'], '原名徐知诰，937年建南唐')],
    notables: [person('宋齐丘', '宋', '齐丘', '谋主·宰相', 49, 66, 88, 88, 76, 'Chancellor', ['Scholar'], '江淮重臣')],
  },
  'opium_1840:qing_1840': {
    age: 58,
    fixedEraName: '道光',
    power: { industryIndex: 1.9, manpowerScale: 2.1, techMil: 2, techEco: 3, techSta: 3, techNav: 2, fleetCount: 2, shipsPerFleet: 5, startingArmies: 10, maxArmies: 22, warSupport: 60 },
    notables: [
      person('林则徐', '林', '则徐', '钦差大臣·两广总督', 55, 82, 92, 86, 94, 'Chancellor', ['Just', 'Visionary'], '虎门销烟'),
      person('关天培', '关', '天培', '广东水师提督', 59, 86, 76, 72, 90, 'Admiral', ['Brave', 'NavalMastery'], '血战虎门'),
      person('魏源', '魏', '源', '海国图志作者', 46, 68, 88, 86, 84, 'Diplomat', ['Scholar', 'Visionary'], '师夷长技'),
    ],
  },
  'opium_1840:uk_1840': {
    age: 21,
    power: { industryIndex: 3.6, manpowerScale: 1.3, techMil: 5, techEco: 5, techSta: 5, techNav: 5, fleetCount: 4, shipsPerFleet: 8, navalPowerBonus: 0.42, startingArmies: 6, maxArmies: 14, warSupport: 68, stateTraits: ['NavalTradition', 'WellTrained'] },
    notables: [
      person('查理·义律', '义律', '查理', '驻华商务监督', 39, 74, 78, 80, 72, 'Diplomat', ['Diplomatic'], '远东全权代表'),
      person('巴麦尊勋爵', '坦普尔', '亨利', '外交大臣', 56, 76, 88, 92, 84, 'Chancellor', ['Hawkish'], '强硬派外相'),
    ],
  },
  'jiawu_1894:qing_1894': {
    age: 23,
    fixedEraName: '光绪',
    power: { industryIndex: 1.95, manpowerScale: 1.9, techMil: 3, techEco: 3, techSta: 3, techNav: 4, fleetCount: 3, shipsPerFleet: 8, navalPowerBonus: 0.14, startingArmies: 10, maxArmies: 20, warSupport: 66 },
    notables: [
      person('李鸿章', '李', '鸿章', '直隶总督·北洋大臣', 71, 78, 86, 88, 80, 'Chancellor', ['MasterDiplomat', 'Administrator'], '北洋洋务领袖'),
      person('丁汝昌', '丁', '汝昌', '北洋水师提督', 58, 82, 76, 74, 86, 'Admiral', ['Brave'], '北洋水师统帅'),
      person('邓世昌', '邓', '世昌', '致远舰管带', 45, 90, 78, 74, 94, 'Admiral', ['Brave', 'NavalMastery'], '黄海殉国名将'),
      person('聂士成', '聂', '士成', '提督', 58, 86, 74, 70, 84, 'WarCommander', ['BattleHardened'], '摩天岭守将'),
    ],
  },
  'jiawu_1894:japan_1894': {
    age: 42,
    fixedEraName: '明治',
    power: { industryIndex: 2.35, manpowerScale: 1.25, techMil: 5, techEco: 4, techSta: 5, techNav: 5, fleetCount: 4, shipsPerFleet: 8, navalPowerBonus: 0.28, startingArmies: 10, maxArmies: 20, warSupport: 86, stateTraits: ['NavalTradition', 'WellTrained'] },
    notables: [
      person('伊藤博文', '伊藤', '博文', '内阁总理大臣', 53, 74, 92, 92, 86, 'Chancellor', ['Reformer', 'MasterDiplomat'], '明治元勋'),
      person('伊东祐亨', '伊东', '祐亨', '联合舰队司令长官', 51, 88, 80, 76, 84, 'Admiral', ['NavalMastery'], '黄海海战主帅'),
      person('东乡平八郎', '东乡', '平八郎', '浪速舰舰长', 46, 94, 80, 76, 88, 'Admiral', ['NavalMastery', 'Tactician'], '联合舰队悍将'),
      person('山县有朋', '山县', '有朋', '第一军司令官', 56, 88, 84, 74, 80, 'WarCommander', ['IronFist'], '陆军元老'),
    ],
  },
  'beifa_1927:nra_1927': {
    age: 40,
    power: { industryIndex: 1.9, manpowerScale: 1.65, fleetCount: 1, shipsPerFleet: 4, startingArmies: 11, maxArmies: 22, warSupport: 82 },
    notables: [
      person('叶挺', '叶', '挺', '铁军师长', 31, 92, 76, 74, 90, 'WarCommander', ['Brave', 'Tactician'], '独立团北伐先锋'),
      person('何应钦', '何', '应钦', '东路军总指挥', 37, 82, 84, 80, 78, 'WarCommander', ['Administrator'], '黄埔总教官'),
      person('白崇禧', '白', '崇禧', '东路军前敌总指挥', 34, 91, 82, 80, 84, 'WarCommander', ['Strategist'], '小诸葛'),
    ],
  },
  'beifa_1927:fengtian_1927': {
    age: 52,
    power: { industryIndex: 1.75, manpowerScale: 1.4, fleetCount: 1, shipsPerFleet: 4, startingArmies: 9, maxArmies: 18, warSupport: 70 },
    successors: [person('张学良', '张', '学良', '少帅·军团长', 26, 78, 76, 80, 86, 'Successor', ['Charismatic'], '张作霖长子')],
    notables: [person('杨宇霆', '杨', '宇霆', '安国军总参议', 42, 82, 86, 80, 76, 'Chancellor', ['Administrator'], '奉系智囊')],
  },
  'liberation_1946:cpc_1946': {
    age: 53,
    power: { industryIndex: 1.45, manpowerScale: 1.85, techMil: 5, techEco: 4, techSta: 6, techNav: 2, startingArmies: 12, maxArmies: 26, warSupport: 92, stateTraits: ['FieldCombatElite', 'WellTrained'] },
    notables: [
      person('朱德', '朱', '德', '人民解放军总司令', 60, 95, 86, 84, 96, 'WarCommander', ['Beloved', 'Veteran'], '总司令'),
      person('周恩来', '周', '恩来', '中共中央副主席', 48, 86, 98, 99, 98, 'Chancellor', ['MasterDiplomat', 'Administrator'], '军委副主席'),
      person('彭德怀', '彭', '德怀', '西北野战军司令员', 48, 96, 80, 74, 90, 'WarCommander', ['Brave', 'BattleHardened'], '转战陕北'),
      person('林彪', '林', '彪', '东北民主联军总司令', 39, 97, 78, 72, 84, 'WarCommander', ['Genius', 'Strategist'], '辽沈平津主帅'),
      person('粟裕', '粟', '裕', '华东野战军副司令员', 39, 97, 80, 74, 88, 'WarCommander', ['Genius', 'Tactician'], '苏中淮海名将'),
      person('刘伯承', '刘', '伯承', '晋冀鲁豫野战军司令员', 54, 96, 84, 78, 90, 'WarCommander', ['Strategist', 'Scholar'], '跃进大别山'),
    ],
    parties: [{ name: '中国共产党', seats: 100 }],
  },
  'liberation_1946:roc_1946': {
    age: 59,
    power: { industryIndex: 2.35, manpowerScale: 1.9, techMil: 5, techEco: 5, techSta: 4, techNav: 4, fleetCount: 2, shipsPerFleet: 5, startingArmies: 14, maxArmies: 26, warSupport: 58 },
    notables: [
      person('白崇禧', '白', '崇禧', '国防部长', 53, 88, 82, 80, 82, 'WarCommander', ['Strategist'], '桂系核心'),
      person('杜聿明', '杜', '聿明', '东北保安司令长官', 42, 82, 74, 72, 78, 'WarCommander', ['BattleHardened'], '国军悍将'),
      person('孙立人', '孙', '立人', '新一军军长', 46, 88, 78, 80, 86, 'WarCommander', ['Tactician'], '远征军名将'),
    ],
    parties: [{ name: '中国国民党', seats: 82 }, { name: '民主同盟与无党派', seats: 18 }],
  },
  'cuban_1962:usa_1962': {
    age: 45,
    power: { industryIndex: 5.2, manpowerScale: 2.2, techMil: 7, techEco: 7, techSta: 7, techNav: 7, fleetCount: 6, shipsPerFleet: 12, navalPowerBonus: 0.50, startingArmies: 15, maxArmies: 32, startingNukes: 8, nuclearProgress: 80, startingReactors: 4, warSupport: 80, isLifetimeRuler: false, termYears: 4, stateTraits: ['NavalTradition', 'WellTrained'] },
    notables: [
      person('罗伯特·麦克纳马拉', '麦克纳马拉', '罗伯特', '国防部长', 46, 84, 94, 84, 80, 'Chancellor', ['Administrator'], '五角大楼掌门'),
      person('迪安·腊斯克', '腊斯克', '迪安', '国务卿', 53, 72, 86, 92, 80, 'Diplomat', ['Diplomatic'], '十三日谈判核心'),
      person('马克斯韦尔·泰勒', '泰勒', '马克斯韦尔', '参联会主席', 61, 88, 82, 78, 82, 'WarCommander', ['Strategist'], '陆军上将'),
    ],
    parties: [{ name: '民主党', seats: 58 }, { name: '共和党', seats: 42 }],
  },
  'cuban_1962:ussr_1962': {
    age: 68,
    power: { industryIndex: 4.5, manpowerScale: 2.5, techMil: 7, techEco: 6, techSta: 7, techNav: 6, fleetCount: 5, shipsPerFleet: 10, navalPowerBonus: 0.32, startingArmies: 16, maxArmies: 34, startingNukes: 6, nuclearProgress: 70, startingReactors: 3, warSupport: 78, stateTraits: ['FieldCombatElite'] },
    notables: [
      person('罗季翁·马利诺夫斯基', '马利诺夫斯基', '罗季翁', '国防部长·元帅', 64, 92, 84, 76, 84, 'WarCommander', ['Veteran'], '苏联元帅'),
      person('安德烈·葛罗米柯', '葛罗米柯', '安德烈', '外交部长', 53, 68, 88, 94, 78, 'Diplomat', ['MasterDiplomat'], '冷战铁面外长'),
      person('谢尔盖·戈尔什科夫', '戈尔什科夫', '谢尔盖', '海军总司令', 52, 88, 86, 78, 82, 'Admiral', ['NavalMastery'], '红海军之父'),
    ],
    parties: [{ name: '苏联共产党', seats: 100 }],
  },
  'cuban_1962:prc_1962': {
    age: 69,
    power: { industryIndex: 2.6, manpowerScale: 3.4, techMil: 6, techEco: 5, techSta: 6, techNav: 4, fleetCount: 2, shipsPerFleet: 6, startingArmies: 14, maxArmies: 32, startingNukes: 0, nuclearProgress: 65, startingReactors: 1, warSupport: 84, stateTraits: ['FieldCombatElite'] },
    notables: [
      person('周恩来', '周', '恩来', '国务院总理', 64, 86, 98, 99, 98, 'Chancellor', ['MasterDiplomat', 'Administrator'], '共和国总理'),
      person('陈毅', '陈', '毅', '外交部长·元帅', 61, 88, 84, 92, 92, 'Diplomat', ['Charismatic'], '开国元帅'),
      person('钱学森', '钱', '学森', '国防科研泰斗', 51, 78, 96, 80, 90, 'Treasurer', ['Genius', 'Scholar'], '两弹一星功勋'),
    ],
    parties: [{ name: '中国共产党', seats: 100 }],
  },
  'cuban_1962:uk_1962': {
    age: 68,
    power: { industryIndex: 3.1, manpowerScale: 1.2, techMil: 6, techEco: 6, techSta: 6, techNav: 6, fleetCount: 4, shipsPerFleet: 8, navalPowerBonus: 0.34, startingArmies: 7, maxArmies: 15, startingNukes: 2, nuclearProgress: 50, startingReactors: 2, warSupport: 64, isLifetimeRuler: false, termYears: 5 },
    parties: [{ name: '保守党', seats: 56 }, { name: '工党', seats: 44 }],
  },
  'cuban_1962:france_1962': {
    age: 72,
    power: { industryIndex: 2.9, manpowerScale: 1.25, techMil: 6, techEco: 6, techSta: 6, techNav: 6, fleetCount: 3, shipsPerFleet: 7, navalPowerBonus: 0.24, startingArmies: 8, maxArmies: 16, startingNukes: 1, nuclearProgress: 45, startingReactors: 1, warSupport: 68, isLifetimeRuler: false, termYears: 7 },
    parties: [{ name: '戴高乐派联盟', seats: 54 }, { name: '社会党与共和派', seats: 46 }],
  },
  'cuban_1962:cuba_1962': {
    age: 36,
    power: { industryIndex: 1.1, manpowerScale: 0.9, techMil: 6, techEco: 5, techSta: 5, techNav: 3, startingArmies: 5, maxArmies: 10, warSupport: 88 },
    notables: [
      person('劳尔·卡斯特罗', '卡斯特罗', '劳尔', '革命武装力量部长', 31, 84, 82, 78, 82, 'WarCommander', ['Veteran'], '菲德尔之弟'),
      person('切·格瓦拉', '格瓦拉', '埃内斯托', '工业部长', 34, 84, 74, 80, 92, 'Treasurer', ['Charismatic', 'Brave'], '古巴革命领袖'),
    ],
  },
};

function defaultParties(polity, style) {
  if (style === 'communist' || style === 'socialist') return [{ name: '执政党中央', seats: 100 }];
  if (polity === 'Republic' || polity === 'Federation') return [{ name: '执政联盟', seats: 56 }, { name: '在野党团', seats: 44 }];
  if (style === 'constitutional') return [{ name: '王室保守派', seats: 52 }, { name: '立宪改革派', seats: 48 }];
  return [{ name: '宗室勋贵', seats: 58 }, { name: '文官清流', seats: 42 }];
}

function buildExpansionNationRoster(scenario, n, idx) {
  const key = `${scenario.id}:${n.id}`;
  const cur = CURATED_EXPANSION[key] ?? {};
  const [surname, given] = splitName(n.rulerName, n.culture);
  const [tMil, tEco, tSta, tNav] = ERA_BASE_TECH[scenario.eraOverride] ?? [2, 2, 2, 2];
  const isRepublic = n.polity === 'Republic' || n.polity === 'Federation';
  const sizeBoost = Math.min(1.6, 0.8 + n.anchorCount * 0.14);
  const baseArmies = Math.max(2, Math.min(10, Math.round(2.5 + n.anchorCount * 0.75)));
  const power = {
    industryIndex: Number((0.95 * sizeBoost * (1 + (n.adm - 70) / 140)).toFixed(2)),
    manpowerScale: Number((0.92 * sizeBoost).toFixed(2)),
    techMil: tMil,
    techEco: tEco,
    techSta: tSta,
    techNav: tNav,
    fleetCount: n.anchorCount >= 3 ? 1 : 0,
    shipsPerFleet: 4,
    navalPowerBonus: 0.0,
    stateTraits: [],
    isLifetimeRuler: !(isRepublic && (scenario.eraOverride === 'modern' || scenario.eraOverride === 'ww2' || scenario.eraOverride === 'ww1')),
    termYears: 4,
    startingNukes: 0,
    nuclearProgress: 0.0,
    startingReactors: 0,
    warSupport: Math.max(48, Math.min(82, Math.round(54 + (n.mil - 70) * 0.6))),
    startingArmies: baseArmies,
    maxArmies: Math.max(baseArmies + 3, baseArmies * 2),
    ...(cur.power ?? {}),
  };

  const notables = cur.notables ? [...cur.notables] : [];
  if (n.headOfGovernment && !notables.some((p) => p.name === n.headOfGovernment) && !(cur.successors ?? []).some((p) => p.name === n.headOfGovernment)) {
    const [hs, hg] = splitName(n.headOfGovernment, n.culture);
    notables.unshift(person(n.headOfGovernment, hs, hg, n.headOfGovernmentTitle || '政府首脑', 46, Math.min(95, n.mil + 2), Math.min(96, n.adm + 6), Math.min(96, n.dip + 6), Math.min(94, n.cha + 4), 'Chancellor', ['Administrator'], '实权首脑'));
  }

  const rulingLabel = surname ? `${surname}氏` : `${n.name}执政团`;
  const families = [
    { surname: surname || n.id.slice(0, 2), label: rulingLabel, influence: 62, relationToRuler: 82, isRuling: true },
  ];
  const seenSurnames = new Set([families[0].surname]);
  for (const nb of notables) {
    if (nb.surname && !seenSurnames.has(nb.surname) && families.length < 3) {
      seenSurnames.add(nb.surname);
      families.push({ surname: nb.surname, label: `${nb.surname}氏门阀`, influence: 36, relationToRuler: 58, isRuling: false });
    }
  }

  const entry = {
    nationIndex: idx,
    founder: person(n.rulerName, surname, given, n.rulerTitle || '领袖', cur.age ?? 44, n.mil, n.adm, n.dip, n.cha, 'Ruler', [], ''),
    successors: cur.successors ?? [],
    notables,
    families,
    parties: cur.parties ?? defaultParties(n.polity, n.style),
    power,
    familyRelations: [],
  };
  if (cur.fixedEraName) entry.fixedEraName = cur.fixedEraName;
  return entry;
}

// 冷战 1950 新增 16 国真实名录（索引 12..27，全部 0 核弹 0 反应堆，满足 V7OverhaulTests 契约）
function coldwar1950ExtraRosters() {
  const mkPower = (ind, mp, mil, eco, sta, nav, flt, shp, sa, ma, ws, life = false, term = 4, bonus = 0) => ({
    industryIndex: ind, manpowerScale: mp,
    techMil: mil, techEco: eco, techSta: sta, techNav: nav,
    fleetCount: flt, shipsPerFleet: shp, navalPowerBonus: bonus,
    stateTraits: [], isLifetimeRuler: life, termYears: term,
    startingNukes: 0, nuclearProgress: 0, startingReactors: 0,
    warSupport: ws, startingArmies: sa, maxArmies: ma,
  });
  return [
    {
      nationIndex: 12,
      founder: person('路易·圣洛朗', '圣洛朗', '路易', '加拿大总理', 68, 72, 86, 88, 80, 'Ruler', ['Diplomatic', 'Financier']),
      successors: [person('莱斯特·皮尔逊', '皮尔逊', '莱斯特', '外交部长', 53, 70, 84, 94, 84, 'Successor', ['MasterDiplomat'])],
      notables: [person('查尔斯·福克斯', '福克斯', '查尔斯', '总参谋长', 47, 82, 80, 76, 78, 'WarCommander', ['Veteran'])],
      families: [{ surname: '圣洛朗', label: '自由党执政派', influence: 58, relationToRuler: 80, isRuling: true }],
      parties: [{ name: '加拿大自由党', seats: 64 }, { name: '进步保守党', seats: 36 }],
      power: mkPower(2.4, 1.0, 6, 6, 6, 6, 2, 6, 5, 11, 62, false, 5, 0.14),
      familyRelations: [],
    },
    {
      nationIndex: 13,
      founder: person('米格尔·阿莱曼', '阿莱曼', '米格尔', '墨西哥总统', 49, 68, 82, 80, 78, 'Ruler', ['Reformer', 'Financier']),
      successors: [person('阿道夫·鲁伊斯·科尔蒂内斯', '科尔蒂内斯', '阿道夫', '内政部长', 60, 66, 82, 78, 76, 'Successor', ['Administrator'])],
      notables: [],
      families: [{ surname: '阿莱曼', label: '革命制度党派', influence: 62, relationToRuler: 78, isRuling: true }],
      parties: [{ name: '革命制度党', seats: 84 }, { name: '国家行动党', seats: 16 }],
      power: mkPower(1.45, 1.25, 5, 5, 5, 4, 1, 4, 4, 9, 54, false, 6),
      familyRelations: [],
    },
    {
      nationIndex: 14,
      founder: person('阿尔契德·加斯贝利', '加斯贝利', '阿尔契德', '意大利总理', 69, 68, 86, 88, 80, 'Ruler', ['Diplomatic', 'Reformer']),
      successors: [person('路易吉·艾瑙迪', '艾瑙迪', '路易吉', '共和国总统', 76, 64, 88, 84, 80, 'Successor', ['Financier'])],
      notables: [person('埃菲西奥·马拉斯', '马拉斯', '埃菲西奥', '国防总参谋长', 61, 80, 78, 76, 76, 'WarCommander', ['Veteran'])],
      families: [{ surname: '加斯贝利', label: '天民党联盟', influence: 56, relationToRuler: 78, isRuling: true }],
      parties: [{ name: '天主教民主党', seats: 54 }, { name: '意大利共产党与社会党', seats: 46 }],
      power: mkPower(2.2, 1.3, 6, 6, 6, 5, 2, 6, 6, 13, 56, false, 5, 0.12),
      familyRelations: [],
    },
    {
      nationIndex: 15,
      founder: person('弗朗西斯科·佛朗哥', '佛朗哥', '弗朗西斯科', '西班牙考迪罗', 57, 78, 76, 76, 72, 'Ruler', ['IronFist', 'Patient']),
      successors: [person('路易斯·卡雷罗·布兰科', '布兰科', '路易斯', '海军上将·副首相', 46, 76, 80, 74, 70, 'Successor', ['Administrator'])],
      notables: [person('阿古斯丁·穆尼奥斯·格兰德斯', '格兰德斯', '阿古斯丁', '陆军部长', 54, 84, 74, 72, 78, 'WarCommander', ['BattleHardened'])],
      families: [{ surname: '佛朗哥', label: '国民运动派', influence: 70, relationToRuler: 86, isRuling: true }],
      parties: [{ name: '长枪党国民运动', seats: 100 }],
      power: mkPower(1.55, 1.15, 5, 5, 5, 5, 2, 5, 5, 11, 62, true, 10),
      familyRelations: [],
    },
    {
      nationIndex: 16,
      founder: person('杰拉勒·拜亚尔', '拜亚尔', '杰拉勒', '土耳其总统', 67, 76, 82, 84, 78, 'Ruler', ['Administrator', 'Diplomatic']),
      successors: [person('阿德南·曼德列斯', '曼德列斯', '阿德南', '土耳其总理', 51, 70, 82, 84, 82, 'Successor', ['Reformer'])],
      notables: [person('努里·亚穆特', '亚穆特', '努里', '总参谋长', 60, 82, 78, 74, 78, 'WarCommander', ['Veteran'])],
      families: [{ surname: '拜亚尔', label: '民主党阵营', influence: 58, relationToRuler: 80, isRuling: true }],
      parties: [{ name: '民主党', seats: 62 }, { name: '共和人民党', seats: 38 }],
      power: mkPower(1.5, 1.25, 5, 5, 5, 5, 2, 4, 6, 13, 68, false, 4),
      familyRelations: [],
    },
    {
      nationIndex: 17,
      founder: person('法鲁克一世', '阿里', '法鲁克', '埃及国王', 30, 62, 64, 72, 68, 'Ruler', ['Stubborn']),
      successors: [person('加麦尔·阿卜杜勒·纳赛尔', '纳赛尔', '加麦尔', '自由军官领袖', 32, 82, 84, 88, 92, 'Successor', ['Charismatic'])],
      notables: [person('穆罕默德·纳吉布', '纳吉布', '穆罕默德', '陆军少将', 49, 78, 76, 80, 84, 'WarCommander', ['Veteran'])],
      families: [{ surname: '阿里', label: '穆罕默德·阿里王室', influence: 60, relationToRuler: 80, isRuling: true }],
      parties: [{ name: '华夫脱党', seats: 64 }, { name: '自由宪政派', seats: 36 }],
      power: mkPower(1.3, 1.35, 5, 4, 5, 4, 1, 4, 5, 11, 64, true, 10),
      familyRelations: [],
    },
    {
      nationIndex: 18,
      founder: person('穆罕默德-礼萨·巴列维', '巴列维', '穆罕默德-礼萨', '伊朗沙阿', 30, 74, 78, 82, 76, 'Ruler', ['Reformer', 'Ambitious']),
      successors: [],
      notables: [person('穆罕默德·摩萨台', '摩萨台', '穆罕默德', '民族阵线领袖', 68, 66, 82, 86, 88, 'Chancellor', ['Charismatic'])],
      families: [{ surname: '巴列维', label: '巴列维王朝', influence: 66, relationToRuler: 84, isRuling: true }],
      parties: [{ name: '王室保守派', seats: 54 }, { name: '伊朗民族阵线', seats: 46 }],
      power: mkPower(1.45, 1.2, 5, 5, 5, 4, 1, 4, 5, 11, 60, true, 10),
      familyRelations: [],
    },
    {
      nationIndex: 19,
      founder: person('伊本·沙特', '沙特', '阿卜杜勒-阿齐兹', '沙特阿拉伯国王', 75, 82, 80, 84, 86, 'Ruler', ['Unifier', 'Financier']),
      successors: [person('沙特·本·阿卜杜勒-阿齐兹', '沙特', '沙特', '王储', 48, 72, 74, 78, 76, 'Successor', ['Patient'])],
      notables: [person('费萨尔亲王', '沙特', '费萨尔', '外交大臣', 44, 78, 88, 90, 84, 'Diplomat', ['Reformer'])],
      families: [{ surname: '沙特', label: '沙特王室', influence: 82, relationToRuler: 90, isRuling: true }],
      parties: [{ name: '沙特王室理事会', seats: 100 }],
      power: mkPower(1.5, 0.9, 5, 6, 5, 4, 1, 3, 4, 9, 58, true, 10),
      familyRelations: [],
    },
    {
      nationIndex: 20,
      founder: person('利亚格特·阿里·汗', '汗', '利亚格特·阿里', '巴基斯坦总理', 54, 72, 80, 82, 80, 'Ruler', ['Administrator', 'Diplomatic']),
      successors: [person('阿尤布·汗', '汗', '阿尤布', '陆军副总司令', 43, 82, 78, 76, 78, 'Successor', ['IronFist'])],
      notables: [],
      families: [{ surname: '汗', label: '穆斯林联盟派', influence: 60, relationToRuler: 78, isRuling: true }],
      parties: [{ name: '穆斯林联盟', seats: 78 }, { name: '人民联盟', seats: 22 }],
      power: mkPower(1.35, 1.7, 5, 4, 5, 4, 1, 4, 6, 13, 68, false, 5),
      familyRelations: [],
    },
    {
      nationIndex: 21,
      founder: person('苏加诺', '苏加诺', '苏加诺', '印尼总统', 49, 74, 76, 86, 92, 'Ruler', ['Charismatic', 'Visionary']),
      successors: [person('穆罕默德·哈达', '哈达', '穆罕默德', '副总统', 47, 68, 86, 84, 82, 'Successor', ['Administrator'])],
      notables: [person('阿卜杜勒·纳苏蒂安', '纳苏蒂安', '阿卜杜勒', '陆军参谋长', 31, 84, 78, 74, 80, 'WarCommander', ['Strategist'])],
      families: [{ surname: '苏加诺', label: '国民党阵营', influence: 62, relationToRuler: 82, isRuling: true }],
      parties: [{ name: '印度尼西亚国民党', seats: 54 }, { name: '马斯友美党', seats: 46 }],
      power: mkPower(1.3, 1.75, 5, 4, 5, 4, 2, 4, 5, 12, 66, false, 5),
      familyRelations: [],
    },
    {
      nationIndex: 22,
      founder: person('金日成', '金', '日成', '朝鲜内阁首相', 38, 82, 76, 76, 82, 'Ruler', ['IronFist', 'Hawkish']),
      successors: [],
      notables: [person('崔庸健', '崔', '庸健', '民族保卫相', 50, 82, 76, 72, 78, 'WarCommander', ['Veteran'])],
      families: [{ surname: '金', label: '劳动党中央', influence: 78, relationToRuler: 90, isRuling: true }],
      parties: [{ name: '朝鲜劳动党', seats: 100 }],
      power: mkPower(1.15, 0.95, 6, 5, 5, 4, 1, 3, 5, 10, 86, true, 10),
      familyRelations: [],
    },
    {
      nationIndex: 23,
      founder: person('李承晚', '李', '承晚', '韩国总统', 75, 68, 72, 80, 76, 'Ruler', ['Stubborn', 'Diplomatic']),
      successors: [],
      notables: [person('白善烨', '白', '善烨', '第一师团长', 29, 82, 74, 74, 78, 'WarCommander', ['BattleHardened'])],
      families: [{ surname: '李', label: '自由党派', influence: 64, relationToRuler: 80, isRuling: true }],
      parties: [{ name: '大韩国民党', seats: 56 }, { name: '民主国民党', seats: 44 }],
      power: mkPower(1.05, 1.05, 5, 5, 5, 4, 1, 3, 4, 9, 76, false, 4),
      familyRelations: [],
    },
    {
      nationIndex: 24,
      founder: person('胡志明', '胡', '志明', '越南国家主席', 60, 86, 84, 88, 92, 'Ruler', ['Charismatic', 'Strategist']),
      successors: [person('范文同', '范', '文同', '副总理', 44, 74, 84, 86, 82, 'Successor', ['Diplomatic'])],
      notables: [person('武元甲', '武', '元甲', '人民军总司令', 38, 92, 80, 76, 88, 'WarCommander', ['Tactician', 'BattleHardened'])],
      families: [{ surname: '胡', label: '越盟核心', influence: 72, relationToRuler: 88, isRuling: true }],
      parties: [{ name: '越南劳动党', seats: 100 }],
      power: mkPower(1.1, 1.35, 5, 4, 6, 3, 1, 3, 6, 12, 88, true, 10),
      familyRelations: [],
    },
    {
      nationIndex: 25,
      founder: person('胡安·庇隆', '庇隆', '胡安', '阿根廷总统', 54, 76, 78, 78, 88, 'Ruler', ['Charismatic', 'Reformer']),
      successors: [],
      notables: [person('伊娃·庇隆', '庇隆', '伊娃', '第一夫人·社会领袖', 31, 60, 80, 86, 94, 'Diplomat', ['Beloved'], '', 1)],
      families: [{ surname: '庇隆', label: '正义党阵营', influence: 68, relationToRuler: 86, isRuling: true }],
      parties: [{ name: '庇隆正义党', seats: 68 }, { name: '激进公民联盟', seats: 32 }],
      power: mkPower(1.75, 1.15, 5, 6, 5, 5, 2, 5, 5, 11, 60, false, 6),
      familyRelations: [],
    },
    {
      nationIndex: 26,
      founder: person('丹尼尔·马兰', '马兰', '丹尼尔', '南非总理', 76, 72, 76, 66, 70, 'Ruler', ['Stubborn', 'Administrator']),
      successors: [],
      notables: [person('克里斯托费尔·杜·托伊特', '托伊特', '克里斯托费尔', '国防军总参谋长', 49, 78, 76, 70, 74, 'WarCommander', ['Veteran'])],
      families: [{ surname: '马兰', label: '国民党执政派', influence: 60, relationToRuler: 78, isRuling: true }],
      parties: [{ name: '国民党', seats: 54 }, { name: '联合党', seats: 46 }],
      power: mkPower(1.65, 1.0, 6, 6, 5, 5, 1, 4, 4, 9, 58, false, 5),
      familyRelations: [],
    },
    {
      nationIndex: 27,
      founder: person('威廉·皮克', '皮克', '威廉', '东德总统', 74, 72, 78, 72, 72, 'Ruler', ['Administrator', 'Patient']),
      successors: [person('瓦尔特·乌布利希', '乌布利希', '瓦尔特', '统一社会党总书记', 57, 74, 82, 72, 70, 'Successor', ['IronFist'])],
      notables: [person('奥托·格罗提渥', '格罗提渥', '奥托', '东德总理', 56, 70, 82, 76, 76, 'Chancellor', ['Administrator'])],
      families: [{ surname: '皮克', label: '统一社会党派', influence: 72, relationToRuler: 86, isRuling: true }],
      parties: [{ name: '德国统一社会党', seats: 100 }],
      power: mkPower(1.9, 0.95, 6, 6, 6, 4, 1, 3, 5, 11, 68, false, 4),
      familyRelations: [],
    },
  ];
}

function main() {
  const rosterPath = path.join(APP_PACKS, 'historical_roster_v1.lgcp');
  const decoded = decodeLGCP(fs.readFileSync(rosterPath));
  const payload = decoded.payload;
  const sc = payload.scenarios;

  // 1. 同步修正 12 部核心剧本勘误后的开局君主/领袖名录（保留全部单测索引与关键人物）
  const setFounder = (sid, idx, patch) => {
    const entry = sc[sid]?.find((x) => x.nationIndex === idx);
    if (!entry) throw new Error(`Missing roster entry ${sid}[${idx}]`);
    Object.assign(entry.founder, patch);
  };

  setFounder('zhanguo_260bce', 6, { name: '燕武成王', surname: '姬', given: '武成', title: '燕王' });
  setFounder('zhanguo_260bce', 7, { name: '匈奴诸部单于', surname: '挛鞮', given: '单于', title: '单于' });
  setFounder('sengoku_1560', 3, { name: '长尾景虎', surname: '长尾', given: '景虎', title: '越后守·越后之龙' });
  setFounder('napoleon_1812', 5, { name: '加的斯摄政团', surname: '莫斯奎拉', given: '华金', title: '最高摄政委员会' });
  setFounder('china_1931', 7, { name: '马鸿宾', surname: '马', given: '鸿宾', title: '甘肃省代主席' });
  setFounder('china_1931', 10, { name: '曾格勒廷·吉格吉德扎布', surname: '曾格勒廷', given: '吉格吉德扎布', title: '蒙古总理' });
  setFounder('china_1931', 13, { name: '威林登勋爵', surname: '弗里曼-托马斯', given: '威林登', title: '印度总督' });
  setFounder('ww2_eve_1936', 2, { name: '乔治五世', surname: '温莎', given: '乔治', title: '大英帝国国王', age: 70 });
  setFounder('ww2_eve_1936', 7, { name: '佩尔·埃温德·斯温胡武德', surname: '斯温胡武德', given: '佩尔·埃温德', title: '芬兰总统', age: 74 });
  setFounder('ww2_eve_1936', 18, { name: '阿尔贝特·迈耶', surname: '迈耶', given: '阿尔贝特', title: '瑞士联邦主席', age: 65 });
  setFounder('ww2_europe_1939', 7, { name: '屈厄斯蒂·卡利奥', surname: '卡利奥', given: '屈厄斯蒂', title: '芬兰总统', age: 66 });
  setFounder('ww2_asia_1941', 0, { name: '林森', surname: '林', given: '森', title: '国民政府主席', age: 73 });
  const roc41 = sc.ww2_asia_1941.find((x) => x.nationIndex === 0);
  if (roc41 && !roc41.notables.some((p) => p.name === '蒋中正')) {
    roc41.notables.unshift(person('蒋中正', '蒋', '中正', '军事委员会委员长', 54, 80, 78, 84, 82, 'WarCommander', ['BattleHardened', 'IronFist'], '战时最高统帅'));
  }
  setFounder('ww2_asia_1941', 5, { name: '罗伯特·布鲁克-波帕姆', surname: '布鲁克-波帕姆', given: '罗伯特', title: '远东总司令·空军上将', age: 63 });
  setFounder('coldwar_1950', 10, { name: '尤里科·加斯帕尔·杜特拉', surname: '杜特拉', given: '尤里科·加斯帕尔', title: '巴西总统', age: 67 });

  // 2. 冷战 1950 扩展 12..27（保留 0..11 原序）
  sc.coldwar_1950 = [
    ...sc.coldwar_1950.filter((x) => x.nationIndex < 12),
    ...coldwar1950ExtraRosters(),
  ];

  // 3. 补齐全部 12 部 V22/V23 扩展剧本真实名录
  const v22 = parseExpansionScenarios(path.join(CONTENT_DIR, 'HistoricalScenariosExpansionV22.swift'));
  const v23 = parseExpansionScenarios(path.join(CONTENT_DIR, 'HistoricalScenariosExpansionV23.swift'));
  const allExp = [...v22, ...v23];
  if (allExp.length !== 12) throw new Error(`Expected 12 expansion scenarios, got ${allExp.length}`);
  for (const exp of allExp) {
    sc[exp.id] = exp.nations.map((n, idx) => buildExpansionNationRoster(exp, n, idx));
  }

  const scenarioCount = Object.keys(sc).length;
  const nationCount = Object.values(sc).reduce((sum, arr) => sum + arr.length, 0);
  const { buffer, sha256 } = encodeLGCP({ kind: 'roster', packId: payload.packId, payloadObject: payload });

  fs.writeFileSync(path.join(APP_PACKS, 'historical_roster_v1.lgcp'), buffer);
  fs.writeFileSync(path.join(SPM_PACKS, 'historical_roster_v1.lgcp'), buffer);

  for (const dir of [APP_PACKS, SPM_PACKS]) {
    const mfPath = path.join(dir, 'manifest.json');
    const mf = JSON.parse(fs.readFileSync(mfPath, 'utf8'));
    const entry = mf.packs.find((p) => p.file === 'historical_roster_v1.lgcp');
    if (!entry) throw new Error(`Missing roster manifest entry in ${mfPath}`);
    entry.scenarioCount = scenarioCount;
    entry.nationCount = nationCount;
    entry.bytes = buffer.length;
    entry.sha256 = sha256;
    fs.writeFileSync(mfPath, `${JSON.stringify(mf, null, 2)}\n`, 'utf8');
  }

  console.log(JSON.stringify({
    scenarioCount,
    nationCount,
    coldwar1950Nations: sc.coldwar_1950.length,
    expansionSummary: allExp.map((e) => `${e.id}:${e.nations.length}`),
    bytes: buffer.length,
    sha256,
  }, null, 2));
}

main();
