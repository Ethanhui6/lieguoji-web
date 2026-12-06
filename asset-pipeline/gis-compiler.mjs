#!/usr/bin/env node
/**
 * 列国纪 Stage D1（v38.0.0）离线 GIS 多分辨率矢量→网格与海峡通道编译器（LGG2 二进制格式）
 * 零外部依赖（纯 Node.js 20+ 标准库：node:fs / node:path / node:crypto / node:url）。
 *
 * 将地理底图高程、真实历史国界多边形（或逐格掩膜）、人口密度、战略锚点与真实狭海峡通道
 * 离线烘焙为带尾部 SHA-256 完整性校验的确定性小端二进制 `LGG2` 资源包（与 Swift `GISPackLoader` 逐字节对齐）。
 */

import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { pathToFileURL } from 'node:url';

export const LGG2_MAGIC = Buffer.from('LGG2', 'ascii');
export const LGG2_VERSION = 2;
export const LGG2_MAX_CELLS = 250_000;
export const LGG2_MAX_BASEMAPS = 64;
export const LGG2_MAX_SCENARIOS = 256;
export const LGG2_MAX_STRAITS = 256;

export const ANCHOR_ROLE = Object.freeze({
  capital: 0,
  hub: 1,
  port: 2,
  chokepoint: 3,
});

export const STRAIT_FLAGS = Object.freeze({
  navalBlockadeSensitive: 1 << 0,
  narrowBridgeable: 1 << 1,
});

/**
 * 18 大全球真实世界战略狭海峡与运河通道（供海陆投送、海峡过境税与战区海军 AI 精准识别咽喉与封锁要点）。
 */
export const CANONICAL_STRAITS = Object.freeze([
  { id: 'taiwan_strait', region: 'china', name: '台湾海峡', lonA: 119.30, latA: 25.40, lonB: 120.55, latB: 24.20, maxWidthKm: 180, navalBlockadeSensitive: true, narrowBridgeable: true },
  { id: 'taiwan_strait_ea', region: 'east_asia_japan', name: '台湾海峡', lonA: 119.30, latA: 25.40, lonB: 120.55, latB: 24.20, maxWidthKm: 180, navalBlockadeSensitive: true, narrowBridgeable: true },
  { id: 'qiongzhou_strait', region: 'china', name: '琼州海峡', lonA: 110.18, latA: 20.25, lonB: 110.22, latB: 20.02, maxWidthKm: 30, navalBlockadeSensitive: true, narrowBridgeable: true },
  { id: 'tsushima_strait', region: 'east_asia_japan', name: '对马海峡', lonA: 129.05, latA: 35.10, lonB: 130.35, latB: 33.62, maxWidthKm: 195, navalBlockadeSensitive: true, narrowBridgeable: true },
  { id: 'tsugaru_strait', region: 'japan_detail', name: '津轻海峡', lonA: 140.75, latA: 41.22, lonB: 140.72, latB: 41.78, maxWidthKm: 25, navalBlockadeSensitive: true, narrowBridgeable: true },
  { id: 'kanmon_strait', region: 'japan_detail', name: '关门海峡', lonA: 130.94, latA: 33.96, lonB: 130.96, latB: 33.94, maxWidthKm: 4, navalBlockadeSensitive: false, narrowBridgeable: true },
  { id: 'english_channel', region: 'europe', name: '英吉利海峡', lonA: 1.85, latA: 50.95, lonB: 1.32, latB: 51.13, maxWidthKm: 34, navalBlockadeSensitive: true, narrowBridgeable: true },
  { id: 'messina_strait', region: 'mediterranean', name: '墨西拿海峡', lonA: 15.65, latA: 38.22, lonB: 15.56, latB: 38.20, maxWidthKm: 6, navalBlockadeSensitive: true, narrowBridgeable: true },
  { id: 'gibraltar_strait', region: 'mediterranean', name: '直布罗陀海峡', lonA: -5.36, latA: 36.13, lonB: -5.32, latB: 35.89, maxWidthKm: 15, navalBlockadeSensitive: true, narrowBridgeable: true },
  { id: 'bosporus_strait', region: 'mediterranean', name: '博斯普鲁斯海峡', lonA: 28.99, latA: 41.03, lonB: 29.05, latB: 41.02, maxWidthKm: 3, navalBlockadeSensitive: true, narrowBridgeable: true },
  { id: 'malacca_strait', region: 'world', name: '马六甲海峡', lonA: 102.25, latA: 2.19, lonB: 101.44, latB: 1.50, maxWidthKm: 65, navalBlockadeSensitive: true, narrowBridgeable: true },
  { id: 'dardanelles_strait', region: 'mediterranean', name: '达达尼尔海峡', lonA: 26.40, latA: 40.15, lonB: 26.44, latB: 40.12, maxWidthKm: 5, navalBlockadeSensitive: true, narrowBridgeable: true },
  { id: 'danish_straits', region: 'europe', name: '丹麦海峡', lonA: 12.60, latA: 55.68, lonB: 12.95, latB: 55.60, maxWidthKm: 18, navalBlockadeSensitive: true, narrowBridgeable: true },
  { id: 'bohai_strait', region: 'china', name: '渤海海峡', lonA: 120.75, latA: 37.82, lonB: 121.15, latB: 38.75, maxWidthKm: 105, navalBlockadeSensitive: true, narrowBridgeable: false },
  { id: 'hormuz_strait', region: 'world', name: '霍尔木兹海峡', lonA: 56.25, latA: 26.95, lonB: 56.35, latB: 26.25, maxWidthKm: 54, navalBlockadeSensitive: true, narrowBridgeable: false },
  { id: 'bab_el_mandeb', region: 'world', name: '曼德海峡', lonA: 43.45, latA: 12.68, lonB: 43.25, latB: 12.48, maxWidthKm: 29, navalBlockadeSensitive: true, narrowBridgeable: false },
  { id: 'suez_canal', region: 'mediterranean', name: '苏伊士运河', lonA: 32.31, latA: 31.26, lonB: 32.55, latB: 29.96, maxWidthKm: 2, navalBlockadeSensitive: true, narrowBridgeable: true },
  { id: 'panama_canal', region: 'world', name: '巴拿马运河', lonA: -79.92, latA: 9.35, lonB: -79.55, latB: 8.95, maxWidthKm: 2, navalBlockadeSensitive: true, narrowBridgeable: true },
  { id: 'sunda_strait', region: 'east_asia_japan', name: '巽他海峡', lonA: 105.85, latA: -6.02, lonB: 105.62, latB: -5.88, maxWidthKm: 28, navalBlockadeSensitive: true, narrowBridgeable: true },
]);

/**
 * 射线法判定经纬度点是否在闭合多边形内（含包围盒快速剪枝）。
 */
export function pointInPolygon(lon, lat, ring) {
  if (!Array.isArray(ring) || ring.length < 3) return false;
  let inside = false;
  for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    const xi = ring[i][0];
    const yi = ring[i][1];
    const xj = ring[j][0];
    const yj = ring[j][1];
    if ((yi > lat) !== (yj > lat)) {
      const xIntersect = ((xj - xi) * (lat - yi)) / (yj - yi) + xi;
      if (lon < xIntersect) inside = !inside;
    }
  }
  return inside;
}

/**
 * 确定性离线多边形栅格化：把真实经纬度多边形数组与人口密度锚点烘焙到目标网格（20K / 60K / 120K）。
 * @param {{
 *   sites: Array<[number, number]>, // 每格经纬度 [lon, lat]
 *   heights: Uint8Array | number[], // 海陆高程（<= seaLevel 视作海域，owner = -1）
 *   seaLevel?: number,
 *   polygons: Array<{ nationIndex: number, ring: Array<[number, number]>, priority?: number }>,
 *   popHubs?: Array<{ lon: number, lat: number, radiusDeg: number, peak: number }>,
 *   defaultOwner?: number,
 *   basePop?: number,
 * }} spec
 */
export function rasterizePolygonsToGrid(spec) {
  const {
    sites,
    heights,
    seaLevel = 20,
    polygons = [],
    popHubs = [],
    defaultOwner = -1,
    basePop = 28,
  } = spec;
  if (!Array.isArray(sites) || sites.length === 0) {
    throw new Error('rasterizePolygonsToGrid: sites must be a non-empty array');
  }
  if (!heights || heights.length !== sites.length) {
    throw new Error('rasterizePolygonsToGrid: heights length must match sites length');
  }

  const orderedPolys = polygons
    .map((p, idx) => {
      let minLon = Infinity;
      let maxLon = -Infinity;
      let minLat = Infinity;
      let maxLat = -Infinity;
      for (const pt of p.ring || []) {
        if (pt[0] < minLon) minLon = pt[0];
        if (pt[0] > maxLon) maxLon = pt[0];
        if (pt[1] < minLat) minLat = pt[1];
        if (pt[1] > maxLat) maxLat = pt[1];
      }
      return {
        nationIndex: p.nationIndex | 0,
        priority: Number.isFinite(p.priority) ? p.priority : idx,
        ring: p.ring || [],
        minLon,
        maxLon,
        minLat,
        maxLat,
      };
    })
    .sort((a, b) => a.priority - b.priority);

  const n = sites.length;
  const ownerMask = new Int8Array(n);
  const popDensity = new Uint8Array(n);

  for (let i = 0; i < n; i++) {
    if (heights[i] <= seaLevel) {
      ownerMask[i] = -1;
      popDensity[i] = 0;
      continue;
    }
    const lon = sites[i][0];
    const lat = sites[i][1];
    let owner = defaultOwner;
    for (let k = orderedPolys.length - 1; k >= 0; k--) {
      const poly = orderedPolys[k];
      if (lon < poly.minLon || lon > poly.maxLon || lat < poly.minLat || lat > poly.maxLat) continue;
      if (pointInPolygon(lon, lat, poly.ring)) {
        owner = poly.nationIndex;
        break;
      }
    }
    ownerMask[i] = Math.max(-128, Math.min(127, owner));

    let pop = basePop;
    for (const hub of popHubs) {
      const r = Math.max(0.05, hub.radiusDeg || 1.0);
      const dx = lon - hub.lon;
      const dy = lat - hub.lat;
      const d2 = dx * dx + dy * dy;
      const r2 = r * r;
      if (d2 < r2 * 4) {
        pop += (hub.peak || 120) * Math.exp(-d2 / (2 * r2));
      }
    }
    popDensity[i] = Math.max(1, Math.min(255, Math.round(pop)));
  }

  return { ownerMask, popDensity };
}

function encodeUTF8Short(str, label) {
  const buf = Buffer.from(String(str ?? ''), 'utf8');
  if (buf.length > 255) {
    throw new Error(`LGG2 field "${label}" exceeds 255 UTF-8 bytes (${buf.length})`);
  }
  return buf;
}

/**
 * 将底图、剧本掩膜、战略锚点与海峡通道打包为带 SHA-256 尾校验的确定性小端 LGG2 二进制 Buffer。
 */
export function encodeLGG2(pack) {
  const cellCount = pack.cellCount >>> 0;
  if (cellCount === 0 || cellCount > LGG2_MAX_CELLS) {
    throw new Error(`LGG2 invalid cellCount: ${pack.cellCount}`);
  }
  const basemaps = Array.isArray(pack.basemaps) ? pack.basemaps : [];
  const scenarios = Array.isArray(pack.scenarios) ? pack.scenarios : [];
  const straits = Array.isArray(pack.straits) ? pack.straits : [];
  if (basemaps.length > LGG2_MAX_BASEMAPS) throw new Error('LGG2 too many basemaps');
  if (scenarios.length > LGG2_MAX_SCENARIOS) throw new Error('LGG2 too many scenarios');
  if (straits.length > LGG2_MAX_STRAITS) throw new Error('LGG2 too many straits');

  const chunks = [];
  const header = Buffer.alloc(24);
  LGG2_MAGIC.copy(header, 0);
  header.writeUInt32LE(LGG2_VERSION, 4);
  header.writeUInt32LE(cellCount, 8);
  header.writeUInt32LE(basemaps.length, 12);
  header.writeUInt32LE(scenarios.length, 16);
  header.writeUInt32LE(straits.length, 20);
  chunks.push(header);

  // Section 1: Basemaps
  for (const bm of basemaps) {
    const nameBuf = encodeUTF8Short(bm.name, 'basemap.name');
    if (!bm.heights || bm.heights.length !== cellCount) {
      throw new Error(`LGG2 basemap "${bm.name}" heights length mismatch (${bm.heights?.length} != ${cellCount})`);
    }
    const meta = Buffer.alloc(1 + nameBuf.length + 40);
    meta.writeUInt8(nameBuf.length, 0);
    nameBuf.copy(meta, 1);
    let o = 1 + nameBuf.length;
    meta.writeDoubleLE(Number(bm.lonMin), o); o += 8;
    meta.writeDoubleLE(Number(bm.lonMax), o); o += 8;
    meta.writeDoubleLE(Number(bm.latMin), o); o += 8;
    meta.writeDoubleLE(Number(bm.latMax), o); o += 8;
    meta.writeDoubleLE(Number(bm.pad ?? 0.025), o);
    chunks.push(meta);
    chunks.push(Buffer.from(bm.heights));
  }

  // Section 2: Scenarios
  for (const sc of scenarios) {
    const idBuf = encodeUTF8Short(sc.id, 'scenario.id');
    const regBuf = encodeUTF8Short(sc.region, 'scenario.region');
    if (!sc.ownerMask || sc.ownerMask.length !== cellCount) {
      throw new Error(`LGG2 scenario "${sc.id}" ownerMask length mismatch`);
    }
    if (!sc.popDensity || sc.popDensity.length !== cellCount) {
      throw new Error(`LGG2 scenario "${sc.id}" popDensity length mismatch`);
    }
    const anchors = Array.isArray(sc.anchors) ? sc.anchors : [];
    const scHead = Buffer.alloc(1 + idBuf.length + 1 + regBuf.length + 4);
    let o = 0;
    scHead.writeUInt8(idBuf.length, o); o += 1;
    idBuf.copy(scHead, o); o += idBuf.length;
    scHead.writeUInt8(regBuf.length, o); o += 1;
    regBuf.copy(scHead, o); o += regBuf.length;
    scHead.writeUInt16LE(Number(sc.nationCount) >>> 0, o); o += 2;
    scHead.writeUInt16LE(anchors.length >>> 0, o);
    chunks.push(scHead);

    const ownerBuf = Buffer.allocUnsafe(cellCount);
    for (let i = 0; i < cellCount; i++) {
      ownerBuf[i] = (sc.ownerMask[i] | 0) & 0xff;
    }
    chunks.push(ownerBuf);
    chunks.push(Buffer.from(sc.popDensity));

    for (const a of anchors) {
      const aName = encodeUTF8Short(a.name, 'anchor.name');
      const aBuf = Buffer.alloc(1 + aName.length + 2 + 1 + 16);
      let ao = 0;
      aBuf.writeUInt8(aName.length, ao); ao += 1;
      aName.copy(aBuf, ao); ao += aName.length;
      aBuf.writeInt16LE(a.nationIndex ?? -1, ao); ao += 2;
      const roleVal = typeof a.role === 'string' ? (ANCHOR_ROLE[a.role] ?? 1) : (Number(a.role) & 0xff);
      aBuf.writeUInt8(roleVal, ao); ao += 1;
      aBuf.writeDoubleLE(Number(a.lon), ao); ao += 8;
      aBuf.writeDoubleLE(Number(a.lat), ao);
      chunks.push(aBuf);
    }
  }

  // Section 3: Strait Corridors
  for (const st of straits) {
    const idBuf = encodeUTF8Short(st.id, 'strait.id');
    const regBuf = encodeUTF8Short(st.region, 'strait.region');
    const nameBuf = encodeUTF8Short(st.name, 'strait.name');
    const sBuf = Buffer.alloc(1 + idBuf.length + 1 + regBuf.length + 1 + nameBuf.length + 32 + 4 + 1);
    let o = 0;
    sBuf.writeUInt8(idBuf.length, o); o += 1;
    idBuf.copy(sBuf, o); o += idBuf.length;
    sBuf.writeUInt8(regBuf.length, o); o += 1;
    regBuf.copy(sBuf, o); o += regBuf.length;
    sBuf.writeUInt8(nameBuf.length, o); o += 1;
    nameBuf.copy(sBuf, o); o += nameBuf.length;
    sBuf.writeDoubleLE(Number(st.lonA), o); o += 8;
    sBuf.writeDoubleLE(Number(st.latA), o); o += 8;
    sBuf.writeDoubleLE(Number(st.lonB), o); o += 8;
    sBuf.writeDoubleLE(Number(st.latB), o); o += 8;
    sBuf.writeFloatLE(Number(st.maxWidthKm), o); o += 4;
    let flags = 0;
    if (st.navalBlockadeSensitive) flags |= STRAIT_FLAGS.navalBlockadeSensitive;
    if (st.narrowBridgeable) flags |= STRAIT_FLAGS.narrowBridgeable;
    sBuf.writeUInt8(flags, o);
    chunks.push(sBuf);
  }

  const payload = Buffer.concat(chunks);
  const digest = crypto.createHash('sha256').update(payload).digest();
  return Buffer.concat([payload, digest]);
}

/**
 * 解析并校验 LGG2 二进制缓冲（魔数、版本、尾部 32B SHA-256、精确边界与尾部零冗余）。
 */
export function decodeLGG2(buf) {
  if (!Buffer.isBuffer(buf) || buf.length < 24 + 32) {
    throw new Error('LGG2_TRUNCATED');
  }
  if (!buf.subarray(0, 4).equals(LGG2_MAGIC)) {
    throw new Error('LGG2_BAD_MAGIC');
  }
  const payload = buf.subarray(0, buf.length - 32);
  const expectedDigest = buf.subarray(buf.length - 32);
  const actualDigest = crypto.createHash('sha256').update(payload).digest();
  if (!expectedDigest.equals(actualDigest)) {
    throw new Error('LGG2_CHECKSUM_MISMATCH');
  }

  let o = 4;
  const need = (n) => {
    if (o + n > payload.length) throw new Error('LGG2_TRUNCATED');
  };
  const version = payload.readUInt32LE(o); o += 4;
  if (version !== LGG2_VERSION) throw new Error(`LGG2_UNSUPPORTED_VERSION:${version}`);
  const cellCount = payload.readUInt32LE(o); o += 4;
  const basemapCount = payload.readUInt32LE(o); o += 4;
  const scenarioCount = payload.readUInt32LE(o); o += 4;
  const straitCount = payload.readUInt32LE(o); o += 4;
  if (cellCount === 0 || cellCount > LGG2_MAX_CELLS || basemapCount > LGG2_MAX_BASEMAPS || scenarioCount > LGG2_MAX_SCENARIOS || straitCount > LGG2_MAX_STRAITS) {
    throw new Error('LGG2_INVALID_HEADER');
  }

  const readShortStr = () => {
    need(1);
    const len = payload.readUInt8(o); o += 1;
    need(len);
    const s = payload.subarray(o, o + len).toString('utf8');
    o += len;
    return s;
  };

  const basemaps = [];
  for (let i = 0; i < basemapCount; i++) {
    const name = readShortStr();
    need(40 + cellCount);
    const lonMin = payload.readDoubleLE(o); o += 8;
    const lonMax = payload.readDoubleLE(o); o += 8;
    const latMin = payload.readDoubleLE(o); o += 8;
    const latMax = payload.readDoubleLE(o); o += 8;
    const pad = payload.readDoubleLE(o); o += 8;
    const heights = new Uint8Array(payload.subarray(o, o + cellCount));
    o += cellCount;
    basemaps.push({ name, lonMin, lonMax, latMin, latMax, pad, heights });
  }

  const scenarios = [];
  for (let i = 0; i < scenarioCount; i++) {
    const id = readShortStr();
    const region = readShortStr();
    need(4 + cellCount * 2);
    const nationCount = payload.readUInt16LE(o); o += 2;
    const anchorCount = payload.readUInt16LE(o); o += 2;
    const ownerMask = new Int8Array(cellCount);
    for (let c = 0; c < cellCount; c++) {
      const b = payload[o + c];
      ownerMask[c] = b > 127 ? b - 256 : b;
    }
    o += cellCount;
    const popDensity = new Uint8Array(payload.subarray(o, o + cellCount));
    o += cellCount;
    const anchors = [];
    for (let a = 0; a < anchorCount; a++) {
      const name = readShortStr();
      need(19);
      const nationIndex = payload.readInt16LE(o); o += 2;
      const role = payload.readUInt8(o); o += 1;
      const lon = payload.readDoubleLE(o); o += 8;
      const lat = payload.readDoubleLE(o); o += 8;
      anchors.push({ name, nationIndex, role, lon, lat });
    }
    scenarios.push({ id, region, nationCount, ownerMask, popDensity, anchors });
  }

  const straits = [];
  for (let i = 0; i < straitCount; i++) {
    const id = readShortStr();
    const region = readShortStr();
    const name = readShortStr();
    need(37);
    const lonA = payload.readDoubleLE(o); o += 8;
    const latA = payload.readDoubleLE(o); o += 8;
    const lonB = payload.readDoubleLE(o); o += 8;
    const latB = payload.readDoubleLE(o); o += 8;
    const maxWidthKm = payload.readFloatLE(o); o += 4;
    const flags = payload.readUInt8(o); o += 1;
    straits.push({
      id,
      region,
      name,
      lonA,
      latA,
      lonB,
      latB,
      maxWidthKm,
      navalBlockadeSensitive: (flags & STRAIT_FLAGS.navalBlockadeSensitive) !== 0,
      narrowBridgeable: (flags & STRAIT_FLAGS.narrowBridgeable) !== 0,
    });
  }

  if (o !== payload.length) {
    throw new Error(`LGG2_TRAILING_BYTES:${payload.length - o}`);
  }

  return {
    version,
    cellCount,
    basemaps,
    scenarios,
    straits,
    sha256: actualDigest.toString('hex'),
  };
}

/**
 * 端到端离线编译命令：从 JSON 源规范编译 `.lgg2` 二进制包与确定性 SHA-256 清单文件。
 */
export function compileGISPack({ inputPath, outBinPath, outManifestPath, includeCanonicalStraits = true }) {
  const raw = JSON.parse(fs.readFileSync(inputPath, 'utf8'));
  const cellCount = Number(raw.cellCount);
  const basemaps = (raw.basemaps || []).map((bm) => ({
    name: bm.name,
    lonMin: bm.lonMin,
    lonMax: bm.lonMax,
    latMin: bm.latMin,
    latMax: bm.latMax,
    pad: bm.pad ?? 0.025,
    heights: Uint8Array.from(bm.heights),
  }));
  const basemapByName = new Map(basemaps.map((b) => [b.name, b]));

  const scenarios = (raw.scenarios || []).map((sc) => {
    let ownerMask;
    let popDensity;
    if (Array.isArray(sc.ownerMask) && Array.isArray(sc.popDensity)) {
      ownerMask = Int8Array.from(sc.ownerMask);
      popDensity = Uint8Array.from(sc.popDensity);
    } else if (Array.isArray(sc.polygons) && Array.isArray(raw.sitesByRegion?.[sc.region])) {
      const bm = basemapByName.get(sc.region);
      if (!bm) throw new Error(`Missing basemap "${sc.region}" for polygon rasterization of "${sc.id}"`);
      const res = rasterizePolygonsToGrid({
        sites: raw.sitesByRegion[sc.region],
        heights: bm.heights,
        seaLevel: sc.seaLevel ?? 20,
        polygons: sc.polygons,
        popHubs: sc.popHubs || [],
        defaultOwner: sc.defaultOwner ?? -1,
        basePop: sc.basePop ?? 28,
      });
      ownerMask = res.ownerMask;
      popDensity = res.popDensity;
    } else {
      throw new Error(`Scenario "${sc.id}" must provide either ownerMask+popDensity or polygons+sitesByRegion`);
    }
    return {
      id: sc.id,
      region: sc.region,
      nationCount: sc.nationCount,
      ownerMask,
      popDensity,
      anchors: sc.anchors || [],
    };
  });

  const straits = Array.isArray(raw.straits)
    ? raw.straits
    : (includeCanonicalStraits ? [...CANONICAL_STRAITS] : []);

  const bin = encodeLGG2({ cellCount, basemaps, scenarios, straits });
  fs.mkdirSync(path.dirname(outBinPath), { recursive: true });
  fs.writeFileSync(outBinPath, bin);

  const fileSha256 = crypto.createHash('sha256').update(bin).digest('hex');
  const payloadSha256 = bin.subarray(bin.length - 32).toString('hex');
  const manifest = {
    format: 'LGG2',
    version: LGG2_VERSION,
    cellCount,
    fileName: path.basename(outBinPath),
    byteLength: bin.length,
    fileSha256,
    payloadSha256,
    basemaps: basemaps.map((b) => b.name),
    scenarios: scenarios.map((s) => ({ id: s.id, region: s.region, nationCount: s.nationCount, anchorCount: s.anchors.length })),
    straitCount: straits.length,
  };
  if (outManifestPath) {
    fs.mkdirSync(path.dirname(outManifestPath), { recursive: true });
    fs.writeFileSync(outManifestPath, JSON.stringify(manifest, null, 2));
  }
  return manifest;
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  const args = process.argv.slice(2);
  const opts = {};
  for (let i = 0; i < args.length; i++) {
    if (args[i].startsWith('--') && args[i + 1]) {
      opts[args[i].slice(2)] = args[i + 1];
      i += 1;
    }
  }
  if (!opts.input || !opts.out) {
    console.error('Usage: node asset-pipeline/gis-compiler.mjs --input <spec.json> --out <atlas.lgg2> [--manifest <manifest.json>]');
    process.exit(1);
  }
  const res = compileGISPack({
    inputPath: opts.input,
    outBinPath: opts.out,
    outManifestPath: opts.manifest || `${opts.out}.manifest.json`,
  });
  console.log(`GIS_COMPILED format=${res.format} cells=${res.cellCount} bytes=${res.byteLength} sha256=${res.fileSha256}`);
}
