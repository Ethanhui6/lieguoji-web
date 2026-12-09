#!/usr/bin/env node
/**
 * 《列国纪》v39.1.3 Wave 7 全库历史事件大扩容编译器：
 * - 汇总 Part 1 (140) + Part 2A (60) + Part 2B (60) + Part 2C (56) = +316 条多分支因果链历史事件；
 * - 总事件库由 574 条（454 core + 96 v23 + 24 v22）跃升至 890 条（454 core + 412 v23 + 24 v22，+55.1%）；
 * - 覆盖全部 38 部官方剧本（13 部全新剧本每部 20 条，14 部经典剧本各追加 4 条深度事件）；
 * - 严格复用 build-events-v3879.mjs（3色 DFS DAG 校验、零 Error 零 Warning）+ 52 键 EventArt 白名单 + 全字段 effectCode 校验；
 * - 幂等替换 `v39_` 前缀事件后，原子镜像写入 App + SPM 双份 `historical_events_v1.lgcp` 与 `manifest.json`（同毫秒时间戳字节一致）。
 */

import fs from 'node:fs';
import path from 'node:path';
import { decodeLGCP, encodeLGCP } from './content-pack-compiler.mjs';
import {
  APP_PACKS,
  SPM_PACKS,
  parseScenarioNationSets,
  parseV22EmbeddedEventIds,
  validateAll,
} from './build-events-v3879.mjs';
import { EVENTS_PART_1 } from './data-v3913-events-part1.mjs';
import { EVENTS_PART_2A } from './data-v3913-events-part2a.mjs';
import { EVENTS_PART_2B } from './data-v3913-events-part2b.mjs';
import { EVENTS_PART_2C } from './data-v3913-events-part2c.mjs';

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

  if (scenarioNationMap.size !== 38) {
    throw new Error(`Expected 38 scenarios in Swift sources, got ${scenarioNationMap.size}`);
  }

  // Idempotent strip of prior v39_* entries
  payload.v23Events = payload.v23Events.filter((e) => !e.id.startsWith('v39_'));

  const added = [...EVENTS_PART_1, ...EVENTS_PART_2A, ...EVENTS_PART_2B, ...EVENTS_PART_2C];
  console.log(`Parts: P1=${EVENTS_PART_1.length}, P2A=${EVENTS_PART_2A.length}, P2B=${EVENTS_PART_2B.length}, P2C=${EVENTS_PART_2C.length}, totalAdded=${added.length}`);
  if (added.length !== 316) {
    throw new Error(`Expected exactly 316 new v39 events, got ${added.length}`);
  }

  const effErrs = validateEffectCodes(added, scenarioNationMap);
  if (effErrs.length > 0) {
    console.error('EFFECT/ART VALIDATION FAILED:', effErrs.slice(0, 30));
    process.exit(1);
  }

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
    console.error('DAG VALIDATION FAILED:', {
      errorCount: check.errors.length,
      warningCount: check.warnings.length,
      errors: check.errors.slice(0, 25),
      warnings: check.warnings.slice(0, 25),
    });
    process.exit(1);
  }

  // Verify every single one of the 13 new scenarios has exactly 20 events
  const perScenario = new Map();
  for (const e of allEvents) {
    for (const sid of e.scenarioIds || []) {
      perScenario.set(sid, (perScenario.get(sid) || 0) + 1);
    }
  }
  const new13 = [
    'chu_han_206bce', 'sui_tang_618', 'mongol_1234', 'yuan_ming_1360',
    'thirty_years_1618', 'seven_years_1756', 'victorian_1836', 'warlords_1920',
    'barbarossa_1941', 'pacific_1941', 'europe_1944', 'korean_1950', 'modern_2025',
  ];
  for (const sid of new13) {
    if (perScenario.get(sid) !== 20) {
      throw new Error(`New scenario ${sid} expected 20 events, got ${perScenario.get(sid) || 0}`);
    }
  }

  const { buffer, sha256 } = encodeLGCP({ kind: 'events', packId: payload.packId, payloadObject: payload });
  fs.writeFileSync(path.join(APP_PACKS, 'historical_events_v1.lgcp'), buffer);
  fs.writeFileSync(path.join(SPM_PACKS, 'historical_events_v1.lgcp'), buffer);

  const generatedAt = new Date().toISOString();
  for (const dir of [APP_PACKS, SPM_PACKS]) {
    const mfPath = path.join(dir, 'manifest.json');
    const mf = JSON.parse(fs.readFileSync(mfPath, 'utf8'));
    const entry = mf.packs.find((p) => p.file === 'historical_events_v1.lgcp');
    entry.coreEventCount = payload.coreEvents.length;
    entry.v23EventCount = payload.v23Events.length;
    entry.bytes = buffer.length;
    entry.sha256 = sha256;
    mf.generatedAt = generatedAt;
    fs.writeFileSync(mfPath, JSON.stringify(mf, null, 2) + '\n');
  }

  const totalWithV22 = payload.coreEvents.length + payload.v23Events.length + v22Ids.size;
  console.log(`SUCCESS: core=${payload.coreEvents.length}, v23=${payload.v23Events.length}, v22=${v22Ids.size}, TOTAL=${totalWithV22} (+${((totalWithV22 - 574) / 574 * 100).toFixed(1)}%)`);
  console.log(`LGCP bytes=${buffer.length}, sha256=${sha256}, errors=0, warnings=0`);
}

main();
