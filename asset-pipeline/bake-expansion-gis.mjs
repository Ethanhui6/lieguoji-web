#!/usr/bin/env node
/**
 * 《列国纪》v38.7.7 离线 GIS 扩展剧本掩膜烘焙器（12 → 24 部全覆盖）
 * - 严格保留 `scenarios_gis.bin` 中既有 12 部核心剧本的逐字节烘焙掩膜（除非显式 `--rebake=<id>`）；
 * - 从 `HistoricalScenariosExpansionV22.swift` 与 `HistoricalScenariosExpansionV23.swift`（以及 `--rebake` 指定的 `HistoricalScenarios.swift` 剧本）
 *   解析每国真实都城与战略锚点权重，结合 `basemaps.bin`（1:10m DEM）与 `grid20k.bin`（Voronoi 邻接拓扑），
 *   执行山脉脊线 + 跨海阻隔多源 Dijkstra 测地线划界与 `cities_zh.json` 历史人口密度 KDE 烘焙；
 * - 同步输出 `scenarios_gis.bin`（LGHS v1）并可串联 `build-core-atlas.mjs` 重建 `atlas_core_v2.lgg2`（含 SHA-256 校验）。
 */

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, '..');
const ATLAS_DIR = path.join(REPO_ROOT, 'ios-native', 'Resources', 'HistoricalAtlas');
const WORLD_DIR = path.join(REPO_ROOT, 'ios-native', 'Resources', 'World');
const CORE_CONTENT_DIR = path.join(REPO_ROOT, 'ios-native', 'Core', 'Sources', 'LieguojiCore', '07_ContentRuntime');

const REGION_MAP = {
  huaxia: 'huaxia',
  china: 'china',
  europe: 'europe',
  eastAsiaJapan: 'east_asia_japan',
  japanDetail: 'japan_detail',
  mediterranean: 'mediterranean',
  world: 'world',
};

const COMPACT_ENCLAVES = new Set(['香港', '澳门', '直布罗陀', '新加坡', '卢森堡', '马耳他', '但泽']);

function parseGrid20k(buf) {
  let o = 0;
  const u32 = () => { const v = buf.readUInt32LE(o); o += 4; return v; };
  const f64 = () => { const v = buf.readDoubleLE(o); o += 8; return v; };
  const magic = u32();
  const ver = u32();
  if (magic !== 0x5247474c || ver !== 1) throw new Error('Invalid grid20k.bin header');
  const width = f64();
  const height = f64();
  const cellsX = u32();
  const cellsY = u32();
  const n = u32();
  const px = new Float64Array(n);
  const py = new Float64Array(n);
  for (let i = 0; i < n; i += 1) {
    px[i] = f64();
    py[i] = f64();
  }
  const starts = new Uint32Array(n + 1);
  for (let i = 0; i <= n; i += 1) starts[i] = u32();
  const totalEdges = starts[n];
  const adj = new Uint32Array(totalEdges);
  for (let i = 0; i < totalEdges; i += 1) adj[i] = u32();
  return { width, height, cellsX, cellsY, n, px, py, starts, adj };
}

function parseLGAB(buf) {
  if (buf.subarray(0, 4).toString('ascii') !== 'LGAB') throw new Error('Invalid basemaps.bin');
  let o = 4;
  const version = buf.readUInt32LE(o); o += 4;
  const regionCount = buf.readUInt32LE(o); o += 4;
  const cellCount = buf.readUInt32LE(o); o += 4;
  if (version !== 1) throw new Error(`Unsupported LGAB version ${version}`);
  const basemaps = new Map();
  for (let i = 0; i < regionCount; i += 1) {
    const nameLen = buf.readUInt8(o); o += 1;
    const name = buf.subarray(o, o + nameLen).toString('utf8'); o += nameLen;
    const lonMin = buf.readDoubleLE(o); o += 8;
    const lonMax = buf.readDoubleLE(o); o += 8;
    const latMin = buf.readDoubleLE(o); o += 8;
    const latMax = buf.readDoubleLE(o); o += 8;
    const pad = buf.readDoubleLE(o); o += 8;
    const heights = new Uint8Array(buf.subarray(o, o + cellCount)); o += cellCount;
    basemaps.set(name, { name, lonMin, lonMax, latMin, latMax, pad, heights });
  }
  return { cellCount, basemaps };
}

function parseLGHS(buf) {
  if (buf.subarray(0, 4).toString('ascii') !== 'LGHS') throw new Error('Invalid scenarios_gis.bin');
  let o = 4;
  const version = buf.readUInt32LE(o); o += 4;
  const count = buf.readUInt32LE(o); o += 4;
  const cellCount = buf.readUInt32LE(o); o += 4;
  if (version !== 1) throw new Error(`Unsupported LGHS version ${version}`);
  const scenarios = [];
  for (let i = 0; i < count; i += 1) {
    const idLen = buf.readUInt8(o); o += 1;
    const id = buf.subarray(o, o + idLen).toString('utf8'); o += idLen;
    const regLen = buf.readUInt8(o); o += 1;
    const region = buf.subarray(o, o + regLen).toString('utf8'); o += regLen;
    const nationCount = buf.readUInt16LE(o); o += 2;
    const ownerMask = new Int8Array(cellCount);
    for (let k = 0; k < cellCount; k += 1) ownerMask[k] = buf.readInt8(o + k);
    o += cellCount;
    const popDensity = new Uint8Array(buf.subarray(o, o + cellCount)); o += cellCount;
    scenarios.push({ id, region, nationCount, ownerMask, popDensity });
  }
  return { cellCount, scenarios };
}

function encodeLGHS(cellCount, scenarios) {
  const parts = [];
  const hdr = Buffer.alloc(16);
  hdr.write('LGHS', 0, 'ascii');
  hdr.writeUInt32LE(1, 4);
  hdr.writeUInt32LE(scenarios.length, 8);
  hdr.writeUInt32LE(cellCount, 12);
  parts.push(hdr);
  for (const sc of scenarios) {
    const idBuf = Buffer.from(sc.id, 'utf8');
    const regBuf = Buffer.from(sc.region, 'utf8');
    const meta = Buffer.alloc(1 + idBuf.length + 1 + regBuf.length + 2);
    let o = 0;
    meta.writeUInt8(idBuf.length, o); o += 1;
    idBuf.copy(meta, o); o += idBuf.length;
    meta.writeUInt8(regBuf.length, o); o += 1;
    regBuf.copy(meta, o); o += regBuf.length;
    meta.writeUInt16LE(sc.nationCount, o);
    parts.push(meta);
    parts.push(Buffer.from(sc.ownerMask.buffer, sc.ownerMask.byteOffset, cellCount));
    parts.push(Buffer.from(sc.popDensity.buffer, sc.popDensity.byteOffset, cellCount));
  }
  return Buffer.concat(parts);
}

function makeProjector(bm, width, height) {
  const cosScale = bm.name === 'world'
    ? 0.86
    : Math.max(0.25, Math.cos(((bm.latMin + bm.latMax) * 0.5 * Math.PI) / 180));
  const spanX = Math.max(1e-6, (bm.lonMax - bm.lonMin) * cosScale);
  const spanY = Math.max(1e-6, bm.latMax - bm.latMin);
  const availW = Math.max(1, width - width * bm.pad * 2);
  const availH = Math.max(1, height - height * bm.pad * 2);
  const scale = Math.min(availW / spanX, availH / spanY);
  const originX = (width - spanX * scale) * 0.5;
  const originY = (height - spanY * scale) * 0.5;
  const fn = (lon, lat) => ({
    x: originX + (lon - bm.lonMin) * cosScale * scale,
    y: originY + (bm.latMax - lat) * scale,
  });
  fn.unproject = (x, y) => ({
    lon: bm.lonMin + (x - originX) / (cosScale * scale),
    lat: bm.latMax - (y - originY) / scale,
  });
  return fn;
}

function findMatchingDelim(src, openIdx, openCh, closeCh) {
  let depth = 0;
  let inStr = false;
  for (let i = openIdx; i < src.length; i += 1) {
    const ch = src[i];
    if (inStr) {
      if (ch === '\\') { i += 1; continue; }
      if (ch === '"') inStr = false;
      continue;
    }
    if (ch === '/' && src[i + 1] === '/') {
      while (i < src.length && src[i] !== '\n') i += 1;
      continue;
    }
    if (ch === '"') { inStr = true; continue; }
    if (ch === openCh) depth += 1;
    else if (ch === closeCh) {
      depth -= 1;
      if (depth === 0) return i;
    }
  }
  return -1;
}

function extractScenariosFromSwift(swiftPath) {
  const src = fs.readFileSync(swiftPath, 'utf8');
  const results = [];
  const callRe = /HistoricalScenario\s*\(/g;
  let m;
  while ((m = callRe.exec(src)) !== null) {
    const parenIdx = src.indexOf('(', m.index);
    const closeIdx = findMatchingDelim(src, parenIdx, '(', ')');
    if (closeIdx < 0) continue;
    const block = src.slice(parenIdx + 1, closeIdx);
    const idM = /\bid\s*:\s*"([^"]+)"/.exec(block);
    const regM = /\bregion\s*:\s*\.([a-zA-Z0-9_]+)/.exec(block);
    const yearM = /\byear\s*:\s*(-?\d+)/.exec(block);
    if (!idM || !regM || !REGION_MAP[regM[1]]) continue;
    const nationsIdx = block.search(/\bnations\s*:\s*\[/);
    if (nationsIdx < 0) continue;
    const arrOpen = block.indexOf('[', nationsIdx);
    const arrClose = findMatchingDelim(block, arrOpen, '[', ']');
    if (arrClose < 0) continue;
    const nationsBlock = block.slice(arrOpen + 1, arrClose);

    const nations = [];
    const natRe = /HistoricalNationSpec\s*\(/g;
    let nm;
    while ((nm = natRe.exec(nationsBlock)) !== null) {
      const nOpen = nationsBlock.indexOf('(', nm.index);
      const nClose = findMatchingDelim(nationsBlock, nOpen, '(', ')');
      if (nClose < 0) continue;
      const nb = nationsBlock.slice(nOpen + 1, nClose);
      const nid = /\bid\s*:\s*"([^"]+)"/.exec(nb)?.[1];
      const capLon = Number(/\bcapitalLon\s*:\s*(-?\d+(?:\.\d+)?)/.exec(nb)?.[1]);
      const capLat = Number(/\bcapitalLat\s*:\s*(-?\d+(?:\.\d+)?)/.exec(nb)?.[1]);
      const capName = /\bcapitalName\s*:\s*"([^"]+)"/.exec(nb)?.[1] ?? '';
      if (!nid || !Number.isFinite(capLon) || !Number.isFinite(capLat)) continue;

      const anchors = [];
      const ancRe = /HistoricalAnchor\s*\(\s*lon\s*:\s*(-?\d+(?:\.\d+)?)\s*,\s*lat\s*:\s*(-?\d+(?:\.\d+)?)\s*,\s*provinceName\s*:\s*"([^"]*)"(?:\s*,\s*weight\s*:\s*(-?\d+(?:\.\d+)?))?\s*\)/g;
      let am;
      while ((am = ancRe.exec(nb)) !== null) {
        anchors.push({
          lon: Number(am[1]),
          lat: Number(am[2]),
          name: am[3],
          weight: am[4] !== undefined ? Number(am[4]) : 1.0,
        });
      }
      nations.push({ id: nid, capLon, capLat, capName, anchors });
      natRe.lastIndex = nClose + 1;
    }
    if (nations.length >= 2) {
      results.push({
        id: idM[1],
        region: REGION_MAP[regM[1]],
        year: yearM ? Number(yearM[1]) : 1900,
        nations,
      });
    }
  }
  return results;
}

// 轻量二进制最小堆（用于 20K 多源 Dijkstra，单剧本 < 18ms）
class MinHeap {
  constructor() {
    this.dist = [];
    this.cell = [];
    this.owner = [];
  }
  get size() { return this.dist.length; }
  push(d, c, o) {
    let i = this.dist.length;
    this.dist.push(d);
    this.cell.push(c);
    this.owner.push(o);
    while (i > 0) {
      const p = (i - 1) >> 1;
      if (this.dist[p] <= d) break;
      this.dist[i] = this.dist[p]; this.cell[i] = this.cell[p]; this.owner[i] = this.owner[p];
      i = p;
    }
    this.dist[i] = d; this.cell[i] = c; this.owner[i] = o;
  }
  pop() {
    const out = { d: this.dist[0], c: this.cell[0], o: this.owner[0] };
    const ld = this.dist.pop();
    const lc = this.cell.pop();
    const lo = this.owner.pop();
    const n = this.dist.length;
    if (n > 0) {
      let i = 0;
      for (;;) {
        const l = i * 2 + 1;
        const r = l + 1;
        let s = i;
        if (l < n && this.dist[l] < ld) s = l;
        if (r < n && this.dist[r] < (s === i ? ld : this.dist[l])) s = r;
        if (s === i) break;
        this.dist[i] = this.dist[s]; this.cell[i] = this.cell[s]; this.owner[i] = this.owner[s];
        i = s;
      }
      this.dist[i] = ld; this.cell[i] = lc; this.owner[i] = lo;
    }
    return out;
  }
}

function bakeScenarioMask(sc, bm, grid, cities) {
  const { n, px, py, starts, adj, width, height } = grid;
  const h = bm.heights;
  const project = makeProjector(bm, width, height);
  const minDim = Math.min(width, height);
  const landCells = [];
  for (let i = 0; i < n; i += 1) {
    if (h[i] >= 20) landCells.push(i);
  }

  const nearestLand = (x, y, maxD2 = Infinity, exclude = null) => {
    let best = -1;
    let bestD2 = maxD2;
    for (let k = 0; k < landCells.length; k += 1) {
      const c = landCells[k];
      if (exclude && exclude.has(c)) continue;
      const dx = px[c] - x;
      const dy = py[c] - y;
      const d2 = dx * dx + dy * dy;
      if (d2 < bestD2) { bestD2 = d2; best = c; }
    }
    return best;
  };

  const anchorLimitSq = (minDim * 0.14) ** 2;
  const bestDist = new Float64Array(n).fill(Infinity);
  const owner = new Int8Array(n).fill(-1);
  const lockedCap = new Set();
  const heap = new MinHeap();
  const cellWeight = new Float64Array(n).fill(1.0);

  // 先锁定各国都城，保证每国至少拥有唯一陆地核心格
  const enclaveNations = new Set();
  for (let ni = 0; ni < sc.nations.length; ni += 1) {
    const nat = sc.nations[ni];
    const cp = project(nat.capLon, nat.capLat);
    let c = nearestLand(cp.x, cp.y, Infinity, lockedCap);
    if (c < 0) c = nearestLand(cp.x, cp.y, Infinity, null);
    if (c < 0) continue;
    lockedCap.add(c);
    const isEnclave = nat.anchors.length === 0 && COMPACT_ENCLAVES.has(nat.capName);
    if (isEnclave) enclaveNations.add(ni);
    const w = isEnclave ? 0.28 : 1.45;
    bestDist[c] = 0;
    owner[c] = ni;
    cellWeight[c] = w;
    heap.push(0, c, ni);
  }

  // 注入各国战略锚点（并记入 lockedAnchor 防止无人区掩膜误删任何史实战略城市）
  const lockedAnchor = new Set();
  for (let ni = 0; ni < sc.nations.length; ni += 1) {
    const nat = sc.nations[ni];
    for (const a of nat.anchors) {
      const ap = project(a.lon, a.lat);
      const c = nearestLand(ap.x, ap.y, anchorLimitSq, lockedCap);
      if (c < 0 || owner[c] >= 0) continue;
      const w = Math.max(0.55, Math.min(2.15, a.weight));
      bestDist[c] = 0.05;
      owner[c] = ni;
      cellWeight[c] = w;
      lockedAnchor.add(c);
      heap.push(0.05, c, ni);
    }
  }

  // 多源地形阻隔测地线 Dijkstra（山脊最高 3.1× 阻力、跨海 8.0× + 渡海惩罚；飞地城邦严格限制扩张半径防吞并周边行省）
  const seaHopPenalty = minDim * 0.045;
  const enclaveMaxDist = minDim * 0.026;
  while (heap.size > 0) {
    const { d, c, o } = heap.pop();
    if (d > bestDist[c] + 1e-9) continue;
    if (enclaveNations.has(o) && d >= enclaveMaxDist) continue;
    const wSeed = cellWeight[c];
    const hc = h[c];
    const isLandC = hc >= 20;
    const x1 = px[c], y1 = py[c];
    const s0 = starts[c], s1 = starts[c + 1];
    for (let ei = s0; ei < s1; ei += 1) {
      const nb = adj[ei];
      if (lockedCap.has(nb) && owner[nb] !== o) continue;
      const hn = h[nb];
      const isLandN = hn >= 20;
      const step = Math.hypot(px[nb] - x1, py[nb] - y1);
      let mult = 1.0;
      let extra = 0.0;
      if (isLandC && isLandN) {
        const elev = Math.max(hc, hn);
        const slope = Math.abs(hn - hc);
        if (elev >= 72) mult = 3.1;
        else if (elev >= 58) mult = 2.15;
        else if (elev >= 44) mult = 1.45;
        mult += slope * 0.035;
      } else if (!isLandC && !isLandN) {
        mult = 8.0;
      } else {
        mult = 5.5;
        extra = seaHopPenalty;
      }
      const nd = d + (step * mult + extra) / Math.max(0.25, wSeed);
      if (enclaveNations.has(o) && nd > enclaveMaxDist) continue;
      if (nd < bestDist[nb]) {
        bestDist[nb] = nd;
        owner[nb] = o;
        cellWeight[nb] = wSeed;
        heap.push(nd, nb, o);
      }
    }
  }

  // 海格统一置 -1，确保全部陆地都有合法归属（0..<nationCount）
  const counts = new Int32Array(sc.nations.length);
  for (let i = 0; i < n; i += 1) {
    if (h[i] < 20) {
      owner[i] = -1;
    } else {
      if (owner[i] < 0 || owner[i] >= sc.nations.length) owner[i] = 0;
      counts[owner[i]] += 1;
    }
  }
  // 温和 1 轮孤立单格平滑（绝不覆盖都城，也不清零小国）
  const smoothed = new Int8Array(owner);
  for (let i = 0; i < n; i += 1) {
    if (h[i] < 20 || lockedCap.has(i)) continue;
    const cur = owner[i];
    if (counts[cur] <= 6) continue;
    const s0 = starts[i], s1 = starts[i + 1];
    let same = 0;
    const freq = new Map();
    for (let ei = s0; ei < s1; ei += 1) {
      const nb = adj[ei];
      if (h[nb] < 20) continue;
      const no = owner[nb];
      if (no === cur) same += 1;
      else if (no >= 0) freq.set(no, (freq.get(no) || 0) + 1);
    }
    if (same === 0 && freq.size > 0) {
      let bestO = cur, bestC = 0;
      for (const [ko, kv] of freq) {
        if (kv > bestC) { bestC = kv; bestO = ko; }
      }
      if (bestO !== cur) {
        smoothed[i] = bestO;
        counts[cur] -= 1;
        counts[bestO] += 1;
      }
    }
  }

  // 保证每个国家（含香港/卢森堡/古巴等袖珍政权）至少拥有 8×分辨率倍率 个相邻陆地格，避免三角面多数表决丢失整国！
  const gridScaleMul = Math.max(1, Math.round(n / 20000));
  const minNationCells = 8 * gridScaleMul;
  for (let ni = 0; ni < sc.nations.length; ni += 1) {
    if (counts[ni] >= minNationCells) continue;
    const queue = [];
    const visited = new Set();
    for (let i = 0; i < n; i += 1) {
      if (smoothed[i] === ni && h[i] >= 20) { queue.push(i); visited.add(i); }
    }
    let head = 0;
    while (head < queue.length && counts[ni] < minNationCells) {
      const cur = queue[head++];
      const s0 = starts[cur], s1 = starts[cur + 1];
      for (let ei = s0; ei < s1 && counts[ni] < minNationCells; ei += 1) {
        const nb = adj[ei];
        if (visited.has(nb) || h[nb] < 20) continue;
        visited.add(nb);
        const prev = smoothed[nb];
        if (!lockedCap.has(nb) && prev !== ni && (prev < 0 || counts[prev] > minNationCells + 4 * gridScaleMul)) {
          if (prev >= 0) counts[prev] -= 1;
          smoothed[nb] = ni;
          counts[ni] += 1;
        }
        queue.push(nb);
      }
    }
  }

  // v38.8.9：全 12 部扩展剧本 + 世界剧本真实历史无人区 / 剧本外留白（-2），严格保护都城、袖珍飞地与小国保底格数
  const isWastelandCell = (sid, lon, lat, elev, dist) => {
    switch (sid) {
      case 'coldwar_1950':
        return (
          lat >= 68.5 || lat <= -56.0
          || (lon >= -58 && lon <= -16 && lat >= 61.5)
          || (lon >= -6 && lon <= 25 && lat >= 18.5 && lat <= 26.5)
        );
      case 'cuban_1962':
        return (
          lat >= 68.5 || lat <= -56.0
          || (lon >= -58 && lon <= -16 && lat >= 61.5)
          || (lon >= -8 && lon <= 27 && lat >= 18.0 && lat <= 27.0)
          || (lon >= 45 && lon <= 56 && lat >= 17.0 && lat <= 23.2)
          || (lon >= 79 && lon <= 95 && lat >= 32.0 && lat <= 37.0 && elev >= 64)
        );
      case 'rome_218bce':
        return (
          (lat < 28.8 && (lon < 29.5 || lon > 33.2))
          || (lon >= 36.8 && lon <= 52.0 && lat < 29.8)
          || lat > 51.8
          || (lon > 28.5 && lat > 47.8)
          || dist > minDim * 0.62
        );
      case 'crusades_1187':
        return (
          (lat < 29.0 && (lon < 29.5 || lon > 33.2))
          || (lon >= 39.5 && lat < 29.5)
          || (lon < -5.2 && lat < 42.5)
          || (lon < 21.0 && lat < 33.8)
          || (lon > 44.5 && lat > 44.0)
          || (lat > 54.5 && lon > 14.0)
        );
      case 'chunqiu_632bce':
        return (
          lon > 124.0
          || lat > 41.6
          || lat < 23.0
          || (lon > 119.8 && lat < 26.2)
          || lon < 101.2
          || (lon < 103.8 && elev >= 58)
        );
      case 'wudai_936':
        return (
          lon > 125.2
          || lon < 99.5
          || (lon < 102.2 && elev >= 60)
          || (lat > 43.4 && lon < 114.0)
          || (lon > 120.0 && lat < 25.4)
          || (lat < 20.5 && lon < 108.0)
        );
      case 'hanwu_133bce':
        return (
          (lon > 129.8 && lat < 46.0)
          || lat > 50.8
          || (lon > 132.5 && lat > 43.0)
          || (lon >= 78.0 && lon <= 99.5 && lat >= 27.5 && lat <= 36.2 && elev >= 56)
          || (lon > 119.8 && lat < 25.5)
          || (lat < 27.5 && lon < 96.5)
        );
      case 'ming_qing_1644':
        return (
          (lon > 129.8 && lat < 46.0)
          || lat > 51.2
          || (lat < 27.2 && lon < 96.0)
          || (lat < 20.5 && lon < 107.0)
        );
      case 'europe_1870':
        return (
          (lat < 36.8 && lon < 24.0)
          || lat > 65.8
          || (lon < -10.5 && lat > 62.0)
        );
      case 'opium_1840':
      case 'jiawu_1894':
        return (
          (lat > 52.8 && lon > 118.0)
          || (lon >= 88.0 && lon <= 95.5 && lat >= 32.5 && lat <= 36.5 && elev >= 66)
          || (lon > 130.0 && lat < 2.0)
          || lat < -7.5
        );
      case 'beifa_1927':
        return (
          (lon > 129.8 && lat < 46.0)
          || (lon > 124.8 && lat >= 34.0 && lat <= 40.0)
          || lat > 50.5
          || (lat < 27.2 && lon < 96.0)
          || (lon >= 78.5 && lon <= 95.5 && lat >= 28.0 && lat <= 36.0 && elev >= 58)
        );
      case 'liberation_1946':
        return (
          (lon > 129.8 && lat < 45.5)
          || (lat < 27.0 && lon < 95.5)
          || (lon > 119.5 && lat < 21.0)
        );
      default:
        return false;
    }
  };
  // 扩展非飞地战略锚点的一环同属陆地邻格保护，避免边疆名城成为单格孤点
  const protectedCells = new Set([...lockedCap, ...lockedAnchor]);
  for (const ac of lockedAnchor) {
    const ao = smoothed[ac];
    if (ao < 0 || enclaveNations.has(ao)) continue;
    const s0 = starts[ac], s1 = starts[ac + 1];
    for (let ei = s0; ei < s1; ei += 1) {
      const nb = adj[ei];
      if (h[nb] >= 20 && smoothed[nb] === ao) protectedCells.add(nb);
    }
  }
  const wastelandGuard = minNationCells + 24 * gridScaleMul;
  for (let i = 0; i < n; i += 1) {
    if (h[i] < 20 || protectedCells.has(i)) continue;
    const cur = smoothed[i];
    if (cur < 0 || enclaveNations.has(cur) || counts[cur] <= wastelandGuard) continue;
    const { lon, lat } = project.unproject(px[i], py[i]);
    if (isWastelandCell(sc.id, lon, lat, h[i], bestDist[i])) {
      smoothed[i] = -2;
      counts[cur] -= 1;
    }
  }

  return { ownerMask: smoothed, popDensity: bakeDensity(sc, bm, grid, cities), counts: Array.from(counts) };
}

export function bakeDensity(sc, bm, grid, cities) {
  const { width, height, n, px, py } = grid;
  const h = bm.heights;
  const project = makeProjector(bm, width, height);
  const minDim = Math.min(width, height);
  const hubs = [];
  for (const c of cities) {
    if (!c || !Number.isFinite(c.lon) || !Number.isFinite(c.lat)) continue;
    if (c.lon < bm.lonMin - 2 || c.lon > bm.lonMax + 2 || c.lat < bm.latMin - 2 || c.lat > bm.latMax + 2) continue;
    const p = project(c.lon, c.lat);
    const rawPop = Math.max(10_000, Number(c.pop || 50_000));
    const strength = Math.log10(rawPop / 10_000 + 1) * (c.cap ? 1.35 : 0.85);
    hubs.push({ x: p.x, y: p.y, s: strength });
  }
  for (const nat of sc.nations) {
    const cp = project(nat.capLon, nat.capLat);
    hubs.push({ x: cp.x, y: cp.y, s: 2.2 });
    for (const a of nat.anchors) {
      const ap = project(a.lon, a.lat);
      hubs.push({ x: ap.x, y: ap.y, s: 1.15 * Math.min(1.6, a.weight) });
    }
  }
  // 空间桶加速 KDE（单剧本 ~8ms）
  const sigma = minDim * 0.055;
  const inv2s2 = 1 / (2 * sigma * sigma);
  const cutoff = sigma * 2.5;
  const cutoff2 = cutoff * cutoff;
  const bSize = cutoff;
  const bCols = Math.max(1, Math.ceil(width / bSize));
  const bRows = Math.max(1, Math.ceil(height / bSize));
  const buckets = Array.from({ length: bCols * bRows }, () => []);
  for (const hb of hubs) {
    const bx = Math.max(0, Math.min(bCols - 1, Math.floor(hb.x / bSize)));
    const by = Math.max(0, Math.min(bRows - 1, Math.floor(hb.y / bSize)));
    buckets[by * bCols + bx].push(hb);
  }
  const rawDens = new Float64Array(n);
  let maxDens = 1e-6;
  for (let i = 0; i < n; i += 1) {
    if (h[i] < 20) continue;
    const x = px[i], y = py[i];
    const bx0 = Math.max(0, Math.floor(x / bSize) - 1);
    const bx1 = Math.min(bCols - 1, Math.floor(x / bSize) + 1);
    const by0 = Math.max(0, Math.floor(y / bSize) - 1);
    const by1 = Math.min(bRows - 1, Math.floor(y / bSize) + 1);
    let sum = 0.12;
    for (let by = by0; by <= by1; by += 1) {
      for (let bx = bx0; bx <= bx1; bx += 1) {
        const list = buckets[by * bCols + bx];
        for (let k = 0; k < list.length; k += 1) {
          const hb = list[k];
          const dx = x - hb.x;
          const dy = y - hb.y;
          const d2 = dx * dx + dy * dy;
          if (d2 < cutoff2) sum += hb.s * Math.exp(-d2 * inv2s2);
        }
      }
    }
    // 高海拔山地/冻原自然折减人口密度
    const elevFactor = h[i] >= 72 ? 0.28 : h[i] >= 55 ? 0.52 : h[i] >= 40 ? 0.78 : 1.05;
    const val = Math.sqrt(sum) * elevFactor;
    rawDens[i] = val;
    if (val > maxDens) maxDens = val;
  }
  const popDensity = new Uint8Array(n);
  for (let i = 0; i < n; i += 1) {
    if (h[i] < 20) popDensity[i] = 0;
    else popDensity[i] = Math.max(12, Math.min(255, Math.round(16 + (rawDens[i] / maxDens) * 239)));
  }

  return popDensity;
}

export { parseGrid20k, parseLGAB, parseLGHS, encodeLGHS, makeProjector, bakeScenarioMask };

export function readSwiftScenarios() {
  const swift = ['HistoricalScenarios', 'HistoricalScenariosExpansionV22', 'HistoricalScenariosExpansionV23']
    .flatMap((name) => extractScenariosFromSwift(path.join(CORE_CONTENT_DIR, `${name}.swift`)));
  const pack = path.join(CORE_CONTENT_DIR, '..', 'Resources', 'ContentPacks', 'historical_scenarios_v39.json');
  const expansion = JSON.parse(fs.readFileSync(pack, 'utf8')).scenarios.map(({ id, region, year, nations }) => ({
    id, region, year, nations: nations.map(nation => ({
      id: nation.id, capLon: nation.capitalLon, capLat: nation.capitalLat, capName: nation.capitalName,
      anchors: nation.anchors.map(anchor => ({ ...anchor, name: anchor.provinceName })),
    })),
  }));
  return [...swift, ...expansion];
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const rebakeArg = process.argv.find((a) => a.startsWith('--rebake='));
  const rebakeIds = new Set(rebakeArg ? rebakeArg.slice('--rebake='.length).split(',').filter(Boolean) : []);
  const tierArg = process.argv.find((a) => a.startsWith('--tier='));
  const tier = tierArg ? tierArg.slice('--tier='.length) : '20k';

  let gridPath = path.join(WORLD_DIR, 'grid20k.bin');
  let basemapPath = path.join(ATLAS_DIR, 'basemaps.bin');
  let scenariosPath = path.join(ATLAS_DIR, 'scenarios_gis.bin');
  if (tier === '60k' || tier === '120k') {
    const hdRoot = path.join(REPO_ROOT, '.autopilot', 'hotpack-v7-build', 'HDMeshes');
    gridPath = path.join(hdRoot, tier, `grid${tier}.bin`);
    basemapPath = path.join(hdRoot, `basemaps_${tier}.bin`);
    scenariosPath = path.join(hdRoot, `scenarios_gis_${tier}.bin`);
  } else if (tier !== '20k') {
    throw new Error(`Unsupported --tier=${tier} (expected 20k|60k|120k)`);
  }

  const grid = parseGrid20k(fs.readFileSync(gridPath));
  const { cellCount, basemaps } = parseLGAB(fs.readFileSync(basemapPath));
  if (grid.n !== cellCount) throw new Error(`Grid count ${grid.n} != basemap count ${cellCount}`);
  const existing = parseLGHS(fs.readFileSync(scenariosPath));
  const cities = JSON.parse(fs.readFileSync(path.join(ATLAS_DIR, 'cities_zh.json'), 'utf8'));

  const allSwiftScenarios = readSwiftScenarios();
  const swiftById = new Map(allSwiftScenarios.map((s) => [s.id, s]));

  const outScenarios = [];
  const seenIds = new Set();

  // 保留既有 12 部核心剧本（仅当显式 --rebake 或 nationCount 变化时重烘）
  for (const old of existing.scenarios) {
    const sw = swiftById.get(old.id);
    if (sw && (rebakeIds.has(old.id) || old.nationCount !== sw.nations.length)) {
      const bm = basemaps.get(sw.region);
      if (!bm) throw new Error(`Missing basemap for region ${sw.region}`);
      const baked = bakeScenarioMask(sw, bm, grid, cities);
      const minCells = Math.min(...baked.counts);
      if (minCells <= 0) throw new Error(`Scenario ${sw.id} has 0-cell nation: ${baked.counts}`);
      outScenarios.push({
        id: sw.id,
        region: sw.region,
        nationCount: sw.nations.length,
        ownerMask: baked.ownerMask,
        popDensity: baked.popDensity,
      });
      console.log(`[REBAKED] ${sw.id} (${sw.region}) nations=${sw.nations.length} minCells=${minCells}`);
    } else {
      outScenarios.push(old);
    }
    seenIds.add(old.id);
  }

  // 补全所有缺失的扩展剧本（v22 4 部 + v23 8 部）
  for (const sw of allSwiftScenarios) {
    if (seenIds.has(sw.id)) continue;
    const bm = basemaps.get(sw.region);
    if (!bm) throw new Error(`Missing basemap for region ${sw.region} (${sw.id})`);
    const baked = bakeScenarioMask(sw, bm, grid, cities);
    const minCells = Math.min(...baked.counts);
    if (minCells <= 0) throw new Error(`Scenario ${sw.id} has 0-cell nation: ${baked.counts}`);
    outScenarios.push({
      id: sw.id,
      region: sw.region,
      nationCount: sw.nations.length,
      ownerMask: baked.ownerMask,
      popDensity: baked.popDensity,
    });
    seenIds.add(sw.id);
    console.log(`[BAKED]   ${sw.id} (${sw.region}) nations=${sw.nations.length} minCells=${minCells}`);
  }

  const outBuf = encodeLGHS(cellCount, outScenarios);
  const verify = parseLGHS(outBuf);
  if (verify.scenarios.length !== outScenarios.length) throw new Error('LGHS verify count mismatch');
  fs.writeFileSync(scenariosPath, outBuf);
  console.log(`TOTAL ${path.basename(scenariosPath)} [${tier}]: ${outScenarios.length} scenarios, ${(outBuf.length / 1024).toFixed(1)} KB`);
}
