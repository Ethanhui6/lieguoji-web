#!/usr/bin/env node
/**
 * 《列国纪》v39.1.2 13 部旗舰史诗剧本 + 204 国真实编制 + 1,300+ 史实人物编译器
 * 1. 全量严格校验政体/文化/宗教/禁用词/底图经纬度边界/开局外交引用；
 * 2. 生成 `ios-native/Core/Sources/LieguojiCore/07_ContentRuntime/HistoricalScenariosExpansionV39.swift`（含 13 部剧本与 13 篇卷首简报）；
 * 3. 合并写入双份逐字节一致的 `historical_roster_v1.lgcp`（25 → 38 部，333 → 537 国）与 `manifest.json`（SHA-256 校验）。
 */

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { decodeLGCP, encodeLGCP } from './content-pack-compiler.mjs';
import { SCENARIOS_PART_1 } from './data-v3912-scenarios-part1.mjs';
import { SCENARIOS_PART_2 } from './data-v3912-scenarios-part2.mjs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, '..');
const CORE_CONTENT_DIR = path.join(REPO_ROOT, 'ios-native', 'Core', 'Sources', 'LieguojiCore', '07_ContentRuntime');
const APP_PACKS = path.join(REPO_ROOT, 'ios-native', 'Resources', 'ContentPacks');
const SPM_PACKS = path.join(REPO_ROOT, 'ios-native', 'Core', 'Sources', 'LieguojiCore', 'Resources', 'ContentPacks');

const VALID_POLITIES = new Set(['Kingdom', 'Empire', 'Federation', 'Republic', 'Tribal', 'Theocracy']);
const VALID_CULTURES = new Set([
  'chinese', 'japanese', 'english', 'arab', 'roman', 'french', 'german', 'greek', 'persian', 'slavic',
  'norse', 'indian', 'korean', 'mongol', 'turkic', 'egyptian', 'spanish', 'italian', 'vietnamese',
  'tibetan', 'hungarian', 'polish', 'portuguese', 'dutch', 'aztec', 'inca',
]);
const VALID_RELIGIONS = new Set([
  'none', 'confucian', 'quanzhen', 'zhengyi', 'chan', 'pureLand', 'tiantai', 'tantric',
  'whiteLotus', 'manichean', 'nestorian', 'chineseFolk', 'daoism', 'buddhism', 'shinto',
  'islam', 'catholic', 'orthodox', 'protestant', 'judaism', 'hinduism', 'zoroastrian',
  'grecoRoman', 'norse', 'tengri', 'kemetic', 'aztecFaith', 'incaFaith', 'sunni', 'shia', 'indigenous',
]);
const FORBIDDEN_SUBSTRINGS = ['关东军', '舰队', '边防军', '苏联远东', '黑衣大食西域', '西欧北约', '东欧华约', '巴西与拉美', '川军与西南'];
const REGION_BOUNDS = {
  china: { lonMin: 73, lonMax: 146.5, latMin: 17.5, latMax: 54 },
  huaxia: { lonMin: 95.5, lonMax: 129, latMin: 18, latMax: 44.5 },
  europe: { lonMin: -11.5, lonMax: 46.5, latMin: 34.5, latMax: 67.5 },
  eastAsiaJapan: { lonMin: 88, lonMax: 150, latMin: -8.5, latMax: 54 },
  japanDetail: { lonMin: 129, lonMax: 143, latMin: 30.6, latMax: 42.6 },
  mediterranean: { lonMin: -10, lonMax: 55, latMin: 24, latMax: 56 },
  world: { lonMin: -168, lonMax: 176, latMin: -55, latMax: 72 },
};

const ALL_NEW = [...SCENARIOS_PART_1, ...SCENARIOS_PART_2];

function escSwift(str) {
  return String(str ?? '')
    .replace(/\\/g, '\\\\')
    .replace(/"/g, '\\"')
    .replace(/\n/g, '\\n');
}

function validateAll(scenarios) {
  const seenSc = new Set();
  for (const sc of scenarios) {
    if (seenSc.has(sc.id)) throw new Error(`Duplicate scenario id: ${sc.id}`);
    seenSc.add(sc.id);
    const bounds = REGION_BOUNDS[sc.region];
    if (!bounds) throw new Error(`Unknown region ${sc.region} in ${sc.id}`);
    const nidSet = new Set();
    for (const n of sc.nations) {
      if (nidSet.has(n.id)) throw new Error(`Duplicate nation id ${n.id} in ${sc.id}`);
      nidSet.add(n.id);
      if (!VALID_POLITIES.has(n.polity)) throw new Error(`Invalid polity ${n.polity} in ${sc.id}/${n.id}`);
      if (!VALID_CULTURES.has(n.culture)) throw new Error(`Invalid culture ${n.culture} in ${sc.id}/${n.id}`);
      if (!VALID_RELIGIONS.has(n.religion)) throw new Error(`Invalid religion ${n.religion} in ${sc.id}/${n.id}`);
      for (const bad of FORBIDDEN_SUBSTRINGS) {
        if (n.name.includes(bad)) throw new Error(`Forbidden substring "${bad}" in ${sc.id}/${n.name}`);
      }
      const checkPt = (lon, lat, label) => {
        if (lon < bounds.lonMin || lon > bounds.lonMax || lat < bounds.latMin || lat > bounds.latMax) {
          throw new Error(`Out-of-bounds point (${lon}, ${lat}) for ${sc.id}/${n.id}/${label} in ${sc.region}`);
        }
      };
      checkPt(n.capLon, n.capLat, n.capName);
      for (const a of n.anchors || []) checkPt(a[0], a[1], a[2]);
    }
    for (const w of sc.openingWars || []) {
      if (!nidSet.has(w.attackerId) || !nidSet.has(w.defenderId)) {
        throw new Error(`Invalid openingWar in ${sc.id}: ${w.attackerId} -> ${w.defenderId}`);
      }
    }
    for (const al of sc.openingAlliances || []) {
      for (const m of al.memberIds) {
        if (!nidSet.has(m)) throw new Error(`Invalid alliance member ${m} in ${sc.id}`);
      }
    }
    for (const v of sc.openingVassals || []) {
      if (!nidSet.has(v.overlordId) || !nidSet.has(v.vassalId)) {
        throw new Error(`Invalid vassal in ${sc.id}: ${v.overlordId} -> ${v.vassalId}`);
      }
    }
    if (!sc.briefing || !sc.briefing.recommended?.length) throw new Error(`Missing briefing in ${sc.id}`);
    for (const rec of sc.briefing.recommended) {
      if (!nidSet.has(rec.id)) throw new Error(`Invalid recommended faction ${rec.id} in ${sc.id}`);
    }
  }
}

function generateSwiftSource(scenarios) {
  const lines = [];
  lines.push('import Foundation');
  lines.push('');
  lines.push('/// v39.1.2 旗舰大资料片（25 → 38 部官方历史剧本，+13 部史诗剧本、+204 国真实地理轮廓与全史实将相名录）');
  lines.push('/// 由 `asset-pipeline/build-v3912-expansion.mjs` 校验并确定性生成，保留既有 12 部核心剧本与 13 部 v22/v23 剧本 100% 不变。');
  lines.push('extension HistoricalScenarios {');
  lines.push('');
  lines.push('    public static let expansionScenariosV39: [HistoricalScenario] = [');
  for (const sc of scenarios) {
    lines.push(`        sc_${sc.id},`);
  }
  lines.push('    ]');
  lines.push('');
  lines.push('    public static let expansionBriefingsV39: [ScenarioBriefing] = [');
  for (const sc of scenarios) {
    const b = sc.briefing;
    lines.push('        ScenarioBriefing(');
    lines.push(`            scenarioId: "${escSwift(sc.id)}",`);
    lines.push(`            preface: "${escSwift(b.preface)}",`);
    lines.push(`            keyFocus: "${escSwift(b.keyFocus)}",`);
    lines.push(`            difficultyStars: ${b.difficultyStars},`);
    lines.push('            recommended: [');
    for (const r of b.recommended) {
      lines.push(`                RecommendedFaction(id: "${escSwift(r.id)}", name: "${escSwift(r.name)}", tag: "${escSwift(r.tag)}", difficulty: ${r.difficulty}, tip: "${escSwift(r.tip)}"),`);
    }
    lines.push('            ]');
    lines.push('        ),');
  }
  lines.push('    ]');
  lines.push('');

  for (const sc of scenarios) {
    lines.push(`    private static let sc_${sc.id} = HistoricalScenario(`);
    lines.push(`        id: "${escSwift(sc.id)}",`);
    lines.push(`        title: "${escSwift(sc.title)}",`);
    lines.push(`        subtitle: "${escSwift(sc.subtitle)}",`);
    lines.push(`        region: .${sc.region},`);
    lines.push(`        year: ${sc.year},`);
    lines.push(`        startMonth: ${sc.startMonth},`);
    lines.push(`        startDay: ${sc.startDay},`);
    lines.push(`        eraName: "${escSwift(sc.eraName)}",`);
    lines.push(`        description: "${escSwift(sc.description)}",`);
    lines.push('        author: "列国纪官方",');
    lines.push('        isOfficial: true,');
    lines.push(`        provinceCount: ${sc.provinceCount},`);
    lines.push('        nations: [');
    for (const n of sc.nations) {
      lines.push('            HistoricalNationSpec(');
      lines.push(`                id: "${escSwift(n.id)}", name: "${escSwift(n.name)}", shortName: "${escSwift(n.shortName)}", color: "${escSwift(n.color)}",`);
      lines.push(`                culture: "${escSwift(n.culture)}", religion: "${escSwift(n.religion)}", polity: "${escSwift(n.polity)}", style: "${escSwift(n.style)}",`);
      lines.push(`                capitalLon: ${n.capLon}, capitalLat: ${n.capLat}, capitalName: "${escSwift(n.capName)}",`);
      if (n.anchors && n.anchors.length) {
        lines.push('                anchors: [');
        for (const a of n.anchors) {
          lines.push(`                    HistoricalAnchor(lon: ${a[0]}, lat: ${a[1]}, provinceName: "${escSwift(a[2])}", weight: ${a[3]}),`);
        }
        lines.push('                ],');
      } else {
        lines.push('                anchors: [],');
      }
      const ru = n.ruler;
      const traitsStr = (ru.traits || []).map((t) => `"${escSwift(t)}"`).join(', ');
      lines.push(`                rulerName: "${escSwift(ru.name)}", rulerTitle: "${escSwift(ru.title)}",`);
      lines.push(`                rulerMilitary: ${ru.military}, rulerAdmin: ${ru.administrative}, rulerDiplo: ${ru.diplomatic}, rulerCharisma: ${ru.charisma},`);
      lines.push(`                rulerTraits: [${traitsStr}]`);
      lines.push('            ),');
    }
    lines.push('        ],');
    if (sc.openingWars?.length) {
      lines.push('        openingWars: [');
      for (const w of sc.openingWars) {
        lines.push(`            HistoricalWarSpec(attackerId: "${escSwift(w.attackerId)}", defenderId: "${escSwift(w.defenderId)}", casusBelli: "${escSwift(w.casusBelli)}"),`);
      }
      lines.push('        ],');
    } else {
      lines.push('        openingWars: [],');
    }
    if (sc.openingAlliances?.length) {
      lines.push('        openingAlliances: [');
      for (const al of sc.openingAlliances) {
        const ms = al.memberIds.map((m) => `"${escSwift(m)}"`).join(', ');
        lines.push(`            HistoricalAllianceSpec(name: "${escSwift(al.name)}", memberIds: [${ms}]),`);
      }
      lines.push('        ],');
    } else {
      lines.push('        openingAlliances: [],');
    }
    if (sc.openingVassals?.length) {
      lines.push('        openingVassals: [');
      for (const v of sc.openingVassals) {
        lines.push(`            HistoricalVassalSpec(overlordId: "${escSwift(v.overlordId)}", vassalId: "${escSwift(v.vassalId)}", tributeRate: ${v.tributeRate ?? 0.15}),`);
      }
      lines.push('        ],');
    }
    const tagsStr = (sc.tags || []).map((t) => `"${escSwift(t)}"`).join(', ');
    lines.push(`        tags: [${tagsStr}],`);
    lines.push(`        eraOverride: "${escSwift(sc.eraOverride)}"`);
    lines.push('    )');
    lines.push('');
  }
  lines.push('}');
  lines.push('');
  return lines.join('\n');
}

function buildRosterEntries(sc) {
  return sc.nations.map((n, idx) => {
    const pw = n.power || {};
    const sa = pw.sa ?? 4;
    const ma = pw.ma ?? Math.max(sa + 2, Math.round(sa * 1.9));
    return {
      nationIndex: idx,
      founder: n.ruler,
      successors: n.successors || [],
      notables: n.notables || [],
      families: [
        { surname: n.ruler.surname || n.shortName, label: `${n.shortName}执政核心`, influence: 86, relationToRuler: 90, isRuling: true },
      ],
      parties: [
        { name: `${n.name}执政派`, seats: 72 },
        { name: `${n.name}改革派`, seats: 28 },
      ],
      power: {
        industryIndex: pw.ind ?? 1.0,
        manpowerScale: pw.mp ?? 1.0,
        techMil: pw.tm ?? 4,
        techEco: pw.te ?? 4,
        techSta: pw.ts ?? 4,
        techNav: pw.tn ?? 2,
        fleetCount: pw.fc ?? 0,
        shipsPerFleet: pw.spf ?? 4,
        navalPowerBonus: pw.nb ?? 0.0,
        stateTraits: pw.traits ?? [],
        isLifetimeRuler: pw.life ?? false,
        termYears: pw.life ? 30 : 8,
        startingNukes: pw.nukes ?? 0,
        nuclearProgress: pw.np ?? 0,
        startingReactors: pw.nr ?? 0,
        warSupport: pw.ws ?? 76,
        startingArmies: sa,
        maxArmies: ma,
      },
      familyRelations: [],
    };
  });
}

function writeBothPacksAndManifest(fileName, kind, packId, payloadObject, extraStats) {
  const { buffer, sha256 } = encodeLGCP({ kind, packId, payloadObject });
  fs.writeFileSync(path.join(APP_PACKS, fileName), buffer);
  fs.writeFileSync(path.join(SPM_PACKS, fileName), buffer);

  const ts = new Date().toISOString();
  for (const dir of [APP_PACKS, SPM_PACKS]) {
    const mp = path.join(dir, 'manifest.json');
    const manifest = JSON.parse(fs.readFileSync(mp, 'utf8'));
    const entry = manifest.packs.find((x) => x.file === fileName);
    if (!entry) throw new Error(`Missing manifest entry for ${fileName}`);
    entry.sha256 = sha256;
    entry.bytes = buffer.length;
    Object.assign(entry, extraStats);
    manifest.generatedAt = ts;
    fs.writeFileSync(mp, `${JSON.stringify(manifest, null, 2)}\n`);
  }
  return { sha256, bytes: buffer.length };
}

function main() {
  validateAll(ALL_NEW);
  const swiftSrc = generateSwiftSource(ALL_NEW);
  const swiftOut = path.join(CORE_CONTENT_DIR, 'HistoricalScenariosExpansionV39.swift');
  fs.writeFileSync(swiftOut, swiftSrc, 'utf8');

  const rosterDec = decodeLGCP(fs.readFileSync(path.join(APP_PACKS, 'historical_roster_v1.lgcp')));
  const rp = rosterDec.payload;
  const scMap = rp.scenarios;

  let addedNations = 0;
  let addedPeople = 0;
  for (const sc of ALL_NEW) {
    const entries = buildRosterEntries(sc);
    scMap[sc.id] = entries;
    addedNations += entries.length;
    for (const e of entries) {
      addedPeople += 1 + (e.successors?.length || 0) + (e.notables?.length || 0);
    }
  }

  const scenarioCount = Object.keys(scMap).length;
  const nationCount = Object.values(scMap).reduce((s, a) => s + a.length, 0);
  const info = writeBothPacksAndManifest('historical_roster_v1.lgcp', 'roster', rp.packId, rp, {
    scenarioCount,
    nationCount,
  });

  // 逐字节一致性验证
  for (const f of ['historical_roster_v1.lgcp', 'manifest.json']) {
    const a = fs.readFileSync(path.join(APP_PACKS, f));
    const b = fs.readFileSync(path.join(SPM_PACKS, f));
    if (!a.equals(b)) throw new Error(`App/SPM mismatch on ${f}`);
  }

  console.log(JSON.stringify({
    swiftFile: path.relative(REPO_ROOT, swiftOut),
    swiftLines: swiftSrc.split('\n').length,
    newScenarios: ALL_NEW.length,
    totalScenarios: scenarioCount,
    addedNations,
    totalNations: nationCount,
    addedPeople,
    ...info,
  }, null, 2));
}

main();
