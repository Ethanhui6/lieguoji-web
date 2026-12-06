#!/usr/bin/env node
/**
 * 列国纪 v38.0.6 离线 GIS 真数据包生成器：
 * 读取 `ios-native/Resources/HistoricalAtlas/` 下现有的真实 1:10m 底图 (`basemaps.bin`)、
 * 史实剧本掩膜 (`scenarios_gis.bin`) 与 4,200 座真实中文城市志 (`cities_zh.json`)，
 * 离线烘焙带有战略锚点、18 大全球战略海峡通道与 SHA-256 尾部防篡改校验的 `atlas_core_v2.lgg2`！
 */

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { CANONICAL_STRAITS, ANCHOR_ROLE, encodeLGG2, decodeLGG2 } from './gis-compiler.mjs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, '..');
const atlasDir = path.join(repoRoot, 'ios-native', 'Resources', 'HistoricalAtlas');

function parseLGAB(buf) {
  if (buf.length < 16 || buf.subarray(0, 4).toString('ascii') !== 'LGAB') {
    throw new Error('Invalid LGAB basemaps.bin magic');
  }
  let o = 4;
  const version = buf.readUInt32LE(o); o += 4;
  const regionCount = buf.readUInt32LE(o); o += 4;
  const cellCount = buf.readUInt32LE(o); o += 4;
  if (version !== 1) throw new Error(`Unsupported LGAB version ${version}`);
  const basemaps = [];
  for (let i = 0; i < regionCount; i++) {
    const nameLen = buf.readUInt8(o); o += 1;
    const name = buf.subarray(o, o + nameLen).toString('utf8'); o += nameLen;
    const lonMin = buf.readDoubleLE(o); o += 8;
    const lonMax = buf.readDoubleLE(o); o += 8;
    const latMin = buf.readDoubleLE(o); o += 8;
    const latMax = buf.readDoubleLE(o); o += 8;
    const pad = buf.readDoubleLE(o); o += 8;
    const heights = new Uint8Array(buf.subarray(o, o + cellCount)); o += cellCount;
    basemaps.push({ name, lonMin, lonMax, latMin, latMax, pad, heights });
  }
  return { cellCount, basemaps };
}

function parseLGHS(buf) {
  if (buf.length < 16 || buf.subarray(0, 4).toString('ascii') !== 'LGHS') {
    throw new Error('Invalid LGHS scenarios_gis.bin magic');
  }
  let o = 4;
  const version = buf.readUInt32LE(o); o += 4;
  const count = buf.readUInt32LE(o); o += 4;
  const cellCount = buf.readUInt32LE(o); o += 4;
  if (version !== 1) throw new Error(`Unsupported LGHS version ${version}`);
  const scenarios = [];
  for (let i = 0; i < count; i++) {
    const idLen = buf.readUInt8(o); o += 1;
    const id = buf.subarray(o, o + idLen).toString('utf8'); o += idLen;
    const regLen = buf.readUInt8(o); o += 1;
    const region = buf.subarray(o, o + regLen).toString('utf8'); o += regLen;
    const nationCount = buf.readUInt16LE(o); o += 2;
    const ownerMask = new Int8Array(cellCount);
    for (let k = 0; k < cellCount; k++) ownerMask[k] = buf.readInt8(o + k);
    o += cellCount;
    const popDensity = new Uint8Array(buf.subarray(o, o + cellCount)); o += cellCount;
    scenarios.push({ id, region, nationCount, ownerMask, popDensity });
  }
  return { cellCount, scenarios };
}

function selectStrategicAnchors(scenarioId, regionMeta, cities) {
  if (!regionMeta || !Array.isArray(cities)) return [];
  const onlyJapan = regionMeta.name === 'japan_detail' || scenarioId === 'sengoku_1560';
  const onlyChinaCore = regionMeta.name === 'huaxia';
  const inBox = cities.filter(
    (c) =>
      c &&
      typeof c.n === 'string' &&
      c.n.length > 0 &&
      Number.isFinite(c.lon) &&
      Number.isFinite(c.lat) &&
      (!onlyJapan || String(c.iso || '').toUpperCase() === 'JP') &&
      (!onlyChinaCore || ['CN', 'TW', 'HK', 'MO'].includes(String(c.iso || '').toUpperCase())) &&
      c.lon >= regionMeta.lonMin &&
      c.lon <= regionMeta.lonMax &&
      c.lat >= regionMeta.latMin &&
      c.lat <= regionMeta.latMax
  );
  inBox.sort((a, b) => ((b.cap || 0) - (a.cap || 0)) || ((b.pop || 0) - (a.pop || 0)));
  const picked = [];
  const seenName = new Set();
  for (const c of inBox) {
    if (seenName.has(c.n)) continue;
    const tooClose = picked.some((p) => Math.hypot(p.lon - c.lon, p.lat - c.lat) < 1.2);
    if (tooClose) continue;
    seenName.add(c.n);
    picked.push({
      name: c.n,
      nationIndex: -1,
      role: c.cap ? ANCHOR_ROLE.capital : ANCHOR_ROLE.hub,
      lon: c.lon,
      lat: c.lat,
    });
    if (picked.length >= 24) break;
  }
  return picked;
}

const basemapRaw = fs.readFileSync(path.join(atlasDir, 'basemaps.bin'));
const scenarioRaw = fs.readFileSync(path.join(atlasDir, 'scenarios_gis.bin'));
const citiesRaw = JSON.parse(fs.readFileSync(path.join(atlasDir, 'cities_zh.json'), 'utf8'));

const { cellCount: bmCells, basemaps } = parseLGAB(basemapRaw);
const { cellCount: scCells, scenarios } = parseLGHS(scenarioRaw);
if (bmCells !== scCells) {
  throw new Error(`Cell count mismatch: basemaps=${bmCells} vs scenarios=${scCells}`);
}
const bmByName = new Map(basemaps.map((b) => [b.name, b]));
const enrichedScenarios = scenarios.map((sc) => ({
  ...sc,
  anchors: selectStrategicAnchors(sc.id, bmByName.get(sc.region), citiesRaw),
}));

const outBuf = encodeLGG2({
  cellCount: bmCells,
  basemaps,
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
      sha256: verified.sha256Hex,
    },
    null,
    2
  )
);
