#!/usr/bin/env node
/**
 * 列国纪 v38.0.6 离线 GIS 真数据包生成器：
 * 读取 `ios-native/Resources/HistoricalAtlas/` 下现有的真实 1:10m 底图 (`basemaps.bin`)、
 * 史实剧本掩膜 (`scenarios_gis.bin`) 与各年代剧本中的首都、战略城市，
 * 离线烘焙带有战略锚点、18 大全球战略海峡通道与 SHA-256 尾部防篡改校验的 `atlas_core_v2.lgg2`！
 */

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { CANONICAL_STRAITS, ANCHOR_ROLE, encodeLGG2, decodeLGG2 } from './gis-compiler.mjs';
import { parseLGAB, parseLGHS, readSwiftScenarios } from './bake-expansion-gis.mjs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, '..');
const atlasDir = path.join(repoRoot, 'ios-native', 'Resources', 'HistoricalAtlas');

const { cellCount, basemaps: regions } = parseLGAB(fs.readFileSync(path.join(atlasDir, 'basemaps.bin')));
const { cellCount: scCells, scenarios } = parseLGHS(fs.readFileSync(path.join(atlasDir, 'scenarios_gis.bin')));
const scripts = new Map(readSwiftScenarios().map(spec => [spec.id, spec]));
if (cellCount !== scCells) throw new Error(`Cell count mismatch: basemaps=${cellCount} vs scenarios=${scCells}`);
const enrichedScenarios = scenarios.map(scenario => {
  const spec = scripts.get(scenario.id), bounds = regions.get(scenario.region);
  if (!bounds || spec?.region !== scenario.region || spec.nations.length !== scenario.nationCount) {
    throw new Error(`Inconsistent scenario metadata: ${scenario.id}`);
  }
  const anchors = [];
  const names = new Set();
  function add(name, lon, lat, nationIndex, role) {
    if (!name || names.has(name) || !Number.isFinite(lon) || !Number.isFinite(lat)) return;
    if (lon < bounds.lonMin || lon > bounds.lonMax || lat < bounds.latMin || lat > bounds.latMax) return;
    names.add(name);
    anchors.push({ name, nationIndex, role, lon, lat });
  }
  spec.nations.forEach((nation, index) => add(nation.capName, nation.capLon, nation.capLat, index, ANCHOR_ROLE.capital));
  spec.nations.forEach((nation, index) => {
    for (const anchor of nation.anchors) add(anchor.name, anchor.lon, anchor.lat, index, ANCHOR_ROLE.hub);
  });
  return { ...scenario, anchors };
});

const outBuf = encodeLGG2({
  cellCount,
  basemaps: [...regions.values()],
  scenarios: enrichedScenarios,
  straits: [...CANONICAL_STRAITS],
});

// 写入前自校验
const verified = decodeLGG2(outBuf);
const outPath = path.join(atlasDir, 'atlas_core_v2.lgg2');
fs.writeFileSync(outPath, outBuf);
console.log(
  JSON.stringify(
    {
      output: path.relative(repoRoot, outPath),
      bytes: outBuf.length,
      cellCount: verified.cellCount,
      basemaps: verified.basemaps.map((b) => b.name),
      scenarios: verified.scenarios.map((s) => `${s.id}(anchors=${s.anchors.length})`),
      straits: verified.straits.length,
      sha256: verified.sha256,
    },
    null,
    2
  )
);
