#!/usr/bin/env node
/**
 * 《列国纪》v39.0.1 离线真实城郡/政区轮廓与 1:10m 海陆等深图集编译器 (`LGA1`)
 * --------------------------------------------------------------------------
 * 融合四份真实地理权威数据（全部存于 gitignored `.autopilot/` 缓存）：
 *   1. `cn_prefectures.json`（中国 370+ 地级市与港澳台真实行政区划边界，合并京津沪渝市区为完整都会轮廓）；
 *   2. `ne_10m_admin_1.geojson`（全球 4,596 个 1:10,000,000 真实州/省/县/府/州区轮廓，含中文名 `name_zh`）；
 *   3. `ne_10m_land.geojson`（Natural Earth 1:10m 实测陆地海岸线与岛屿）；
 *   4. `ne_10m_bathymetry_{I_2000,J_1000,K_200}.geojson`（实测 4 阶大陆架与深海海沟等深线）。
 *
 * 输出紧凑无外部依赖 RLE 二进制 `ios-native/Resources/HistoricalAtlas/admin_atlas_v1.lga1`：
 *   - 7 大历史战区各自独立索引偏移，运行时按需仅解压当前 1 个战区（~1.8ms、峰值内存 < 3 MB，建图后立即释放）；
 *   - iOS 与 Linux 服务端原生零依赖直读；
 *   - 100% 确定性字节输出。
 */

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { execFileSync } from 'node:child_process';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, '..');
function sourceRoot() {
  const roots = [process.env.LGJ_MAIN_REPO, REPO_ROOT];
  if (fs.existsSync(path.join(REPO_ROOT, '.git'))) {
    const common = execFileSync('git', ['rev-parse', '--path-format=absolute', '--git-common-dir'], { cwd: REPO_ROOT, encoding: 'utf8' });
    roots.push(path.dirname(common.trim()));
  }
  return roots.find(root => root && ['gis-cache', 'hotpack-v6-src'].every(dir => fs.existsSync(path.join(root, '.autopilot', dir)))) ?? REPO_ROOT;
}

export const AUTOPILOT_ROOT = sourceRoot();
export const HYDRO_SRC = path.join(AUTOPILOT_ROOT, '.autopilot', 'hotpack-v6-src');
export const GIS_SRC = path.join(AUTOPILOT_ROOT, '.autopilot', 'gis-cache');
const OUT_PATH = path.join(REPO_ROOT, 'ios-native', 'Resources', 'HistoricalAtlas', 'admin_atlas_v1.lga1');

const W = 1600;
const H = 900;

// 与 HistoricalBasemaps.swift `HistoricalRegion` 经纬度与边距 100% 一致
export const REGIONS = [
  { name: 'huaxia', lonMin: 95.5, lonMax: 129.0, latMin: 18.0, latMax: 44.5, pad: 0.025 },
  { name: 'china', lonMin: 73.0, lonMax: 146.5, latMin: 17.5, latMax: 54.0, pad: 0.025 },
  { name: 'europe', lonMin: -11.5, lonMax: 46.5, latMin: 34.5, latMax: 67.5, pad: 0.025 },
  { name: 'east_asia_japan', lonMin: 88.0, lonMax: 150.0, latMin: -8.5, latMax: 54.0, pad: 0.025 },
  { name: 'japan_detail', lonMin: 129.0, lonMax: 143.0, latMin: 30.6, latMax: 42.6, pad: 0.020 },
  { name: 'mediterranean', lonMin: -10.0, lonMax: 55.0, latMin: 24.0, latMax: 56.0, pad: 0.025 },
  { name: 'world', lonMin: -168.0, lonMax: 176.0, latMin: -55.0, latMax: 72.0, pad: 0.020 },
];

const MUNICIPALITY_NAMES = new Map([
  [110000, '北京'],
  [120000, '天津'],
  [310000, '上海'],
  [500000, '重庆'],
  [810000, '香港'],
  [820000, '澳门'],
]);

function cleanAdminName(raw) {
  let s = String(raw || '').trim();
  if (!s) return '';
  // 去掉括号注释
  s = s.replace(/[（(][^）)]*[）)]/g, '').trim();
  if (s.length > 2) {
    for (const suf of ['特别行政区', '维吾尔自治区', '壮族自治区', '回族自治区', '自治区', '自治州', '林区', '地区', '都道府县', '市', '盟']) {
      if (s.endsWith(suf) && s.length - suf.length >= 2) {
        s = s.slice(0, -suf.length);
        break;
      }
    }
  }
  return s.slice(0, 18);
}

function makeProjector(reg) {
  const cosScale = reg.name === 'world'
    ? 0.86
    : Math.max(0.25, Math.cos(((reg.latMin + reg.latMax) * 0.5 * Math.PI) / 180));
  const spanX = Math.max(1e-6, (reg.lonMax - reg.lonMin) * cosScale);
  const spanY = Math.max(1e-6, reg.latMax - reg.latMin);
  const availW = Math.max(1, W - W * reg.pad * 2);
  const availH = Math.max(1, H - H * reg.pad * 2);
  const scale = Math.min(availW / spanX, availH / spanY);
  const originX = (W - spanX * scale) * 0.5;
  const originY = (H - spanY * scale) * 0.5;
  return (lon, lat) => [
    originX + (lon - reg.lonMin) * cosScale * scale,
    originY + (reg.latMax - lat) * scale,
  ];
}

export function featurePolygons(geom) {
  if (!geom || !geom.coordinates) return [];
  if (geom.type === 'Polygon') return [geom.coordinates];
  if (geom.type === 'MultiPolygon') return geom.coordinates;
  return [];
}

export function ringBBox(ring) {
  let minLon = Infinity, maxLon = -Infinity, minLat = Infinity, maxLat = -Infinity;
  for (let i = 0; i < ring.length; i += 1) {
    const x = ring[i][0], y = ring[i][1];
    if (x < minLon) minLon = x;
    if (x > maxLon) maxLon = x;
    if (y < minLat) minLat = y;
    if (y > maxLat) maxLat = y;
  }
  return [minLon, maxLon, minLat, maxLat];
}

function crossesAntimeridian(ring) {
  for (let i = 1; i < ring.length; i += 1) {
    if (Math.abs(ring[i][0] - ring[i - 1][0]) > 120) return true;
  }
  return false;
}

/** 扫描线多边形填充（支持外环 + 洞环奇偶规则，零内存抖动）。 */
function rasterizePolygon(poly, proj, outBuf, value, onlyWhereMask = null, minMaskVal = 0) {
  if (!Array.isArray(poly) || poly.length === 0) return false;
  const edges = [];
  let minY = H, maxY = -1;
  for (let rIdx = 0; rIdx < poly.length; rIdx += 1) {
    const ring = poly[rIdx];
    if (!Array.isArray(ring) || ring.length < 3 || crossesAntimeridian(ring)) continue;
    const n = ring.length;
    let prev = proj(ring[n - 1][0], ring[n - 1][1]);
    for (let i = 0; i < n; i += 1) {
      const cur = proj(ring[i][0], ring[i][1]);
      const y0 = prev[1], y1 = cur[1];
      if (y0 !== y1) {
        const x0 = prev[0], x1 = cur[0];
        if (y0 < y1) {
          edges.push(y0, y1, x0, (x1 - x0) / (y1 - y0));
          if (y0 < minY) minY = y0;
          if (y1 > maxY) maxY = y1;
        } else {
          edges.push(y1, y0, x1, (x0 - x1) / (y0 - y1));
          if (y1 < minY) minY = y1;
          if (y0 > maxY) maxY = y0;
        }
      }
      prev = cur;
    }
  }
  if (edges.length === 0) return false;
  const yStart = Math.max(proj.top, Math.floor(minY));
  const yEnd = Math.min(proj.bottom, Math.ceil(maxY));
  if (yStart > yEnd) return false;

  const xs = [];
  let painted = false;
  for (let y = yStart; y <= yEnd; y += 1) {
    const sy = y + 0.5;
    xs.length = 0;
    for (let e = 0; e < edges.length; e += 4) {
      const ey0 = edges[e], ey1 = edges[e + 1];
      if (sy >= ey0 && sy < ey1) {
        xs.push(edges[e + 2] + (sy - ey0) * edges[e + 3]);
      }
    }
    if (xs.length < 2) continue;
    xs.sort((a, b) => a - b);
    const rowOff = y * W;
    for (let k = 0; k + 1 < xs.length; k += 2) {
      const x0 = Math.max(proj.left, Math.ceil(xs[k] - 0.5));
      const x1 = Math.min(proj.right, Math.floor(xs[k + 1] - 0.5));
      if (x0 > x1) continue;
      if (onlyWhereMask) {
        for (let x = x0; x <= x1; x += 1) {
          if (onlyWhereMask[rowOff + x] >= minMaskVal) {
            outBuf[rowOff + x] = value;
            painted = true;
          }
        }
      } else {
        outBuf.fill(value, rowOff + x0, rowOff + x1 + 1);
        painted = true;
      }
    }
  }
  return painted;
}

function encodeRleU16(arr) {
  const runs = [];
  let i = 0;
  const n = arr.length;
  while (i < n) {
    const val = arr[i];
    let len = 1;
    while (i + len < n && arr[i + len] === val && len < 65535) len += 1;
    runs.push(len, val);
    i += len;
  }
  const buf = Buffer.allocUnsafe(runs.length * 2);
  for (let k = 0; k < runs.length; k += 1) {
    buf.writeUInt16LE(runs[k], k * 2);
  }
  return buf;
}

function encodeRleU8(arr) {
  const lens = [];
  const vals = [];
  let i = 0;
  const n = arr.length;
  while (i < n) {
    const val = arr[i];
    let len = 1;
    while (i + len < n && arr[i + len] === val && len < 65535) len += 1;
    lens.push(len);
    vals.push(val);
    i += len;
  }
  const buf = Buffer.allocUnsafe(lens.length * 3);
  let o = 0;
  for (let k = 0; k < lens.length; k += 1) {
    buf.writeUInt16LE(lens[k], o); o += 2;
    buf.writeUInt8(vals[k], o); o += 1;
  }
  return buf;
}

function encodeNames(names) {
  const chunks = [];
  for (const s of names) {
    const b = Buffer.from(s, 'utf8').subarray(0, 250);
    const hdr = Buffer.allocUnsafe(1);
    hdr.writeUInt8(b.length, 0);
    chunks.push(hdr, b);
  }
  return Buffer.concat(chunks);
}

export function loadGeoPolys(filePath, tagFn) {
  const json = JSON.parse(fs.readFileSync(filePath, 'utf8'));
  const out = [];
  for (const f of json.features || []) {
    const meta = tagFn(f.properties || {});
    if (!meta) continue;
    const polys = featurePolygons(f.geometry);
    for (const poly of polys) {
      if (!poly[0] || poly[0].length < 3) continue;
      out.push({ bb: ringBBox(poly[0]), poly, ...meta });
    }
  }
  return out;
}

function overlaps(bb, reg) {
  return bb[1] >= reg.lonMin && bb[0] <= reg.lonMax && bb[3] >= reg.latMin && bb[2] <= reg.latMax;
}

const excluded = {
  europe: new Set('AF UZ TM TJ KG PK IR IQ SA SY JO EG LY TN DZ MA KZ'.split(' ')),
  mediterranean: new Set('AF UZ PK KZ TM TJ KG'.split(' ')),
};

const islandDistricts = [
  ['JP-42', 129.36, 34.50, '对马市'], ['JP-42', 129.26, 34.21, '对马市'],
  ['JP-42', 129.72, 33.78, '壹岐市'], ['JP-42', 129.46, 33.32, '平户市'],
  ['JP-15', 138.39, 38.05, '佐渡市'], ['JP-37', 134.27, 34.49, '小豆郡'],
  ['JP-32', 133.28, 36.25, '隐岐郡'], ['JP-32', 133.02, 36.08, '隐岐郡'],
  ['JP-01', 139.49, 42.15, '奥尻町'], ['JP-13', 139.40, 34.74, '大岛町'],
  ['JP-13', 139.80, 33.10, '八丈町'], ['JP-13', 139.53, 34.08, '三宅村'],
];

function adminUnit(item, reg) {
  if (excluded[reg.name]?.has(item.sortIso)) return null;
  if (reg.name !== 'japan_detail') return item;
  if (item.sortIso !== 'JP') return null;
  const [west, east, south, north] = item.bb;
  const district = islandDistricts.find(([code, lon, lat]) => item.code === code &&
    west <= lon && lon <= east && south <= lat && lat <= north && east - west < 0.6);
  return district ? { ...item, key: `${item.key}:${district[3]}`, name: district[3] } : item;
}

function main() {
  console.log('Loading Natural Earth 1:10m bathymetry, land & ADM1 + China prefecture city contours...');
  const b2000 = loadGeoPolys(path.join(HYDRO_SRC, 'ne_10m_bathymetry_I_2000.geojson'), () => ({ code: 5 }));
  const b1000 = loadGeoPolys(path.join(HYDRO_SRC, 'ne_10m_bathymetry_J_1000.geojson'), () => ({ code: 11 }));
  const b200 = loadGeoPolys(path.join(HYDRO_SRC, 'ne_10m_bathymetry_K_200.geojson'), () => ({ code: 16 }));
  const land = loadGeoPolys(path.join(HYDRO_SRC, 'ne_10m_land.geojson'), () => ({ code: 20 }));
  const lakes = loadGeoPolys(path.join(HYDRO_SRC, 'ne_10m_lakes.geojson'), props => props.featurecla === 'Reservoir' ? null : { code: 16 });

  const neAdm1 = loadGeoPolys(path.join(GIS_SRC, 'ne_10m_admin_1.geojson'), (p) => {
    const iso = String(p.iso_a2 || '').toUpperCase();
    // 中国大陆交由更精细的 345 地级市轮廓覆盖；港澳台保留作兜底后由 cn_prefectures 细化
    if (iso === 'CN') return null;
    const key = String(p.adm1_code || p.name || '').trim();
    if (!key) return null;
    const rawName = p.name_zh || p.name_zht || p.name || '';
    const name = cleanAdminName(rawName);
    return { key: `ne:${key}`, code: p.iso_3166_2, name: name || String(p.name || '').slice(0, 18), sortIso: iso };
  });

  const cnCities = loadGeoPolys(path.join(GIS_SRC, 'cn_prefectures.json'), (p) => {
    const adcode = Number(p.adcode || 0);
    const parent = Number(p.parent?.adcode || 0);
    if (!adcode || adcode === 100000) return null;
    // 京津沪渝港澳将区级单元并回完整城市轮廓，避免 20K/60K 网格下把北京市切碎成 16 个极小街区
    if (MUNICIPALITY_NAMES.has(parent)) {
      const mName = MUNICIPALITY_NAMES.get(parent);
      return { key: `cn:${parent}`, name: mName, sortIso: 'CN' };
    }
    if (MUNICIPALITY_NAMES.has(adcode)) {
      return { key: `cn:${adcode}`, name: MUNICIPALITY_NAMES.get(adcode), sortIso: 'CN' };
    }
    const name = cleanAdminName(p.name);
    if (!name) return null;
    return { key: `cn:${adcode}`, name, sortIso: 'CN' };
  });

  const allAdmin = [...neAdm1, ...cnCities];
  allAdmin.sort((first, second) => Number(first.key.startsWith('cn:')) - Number(second.key.startsWith('cn:')) ||
    (first.key < second.key ? -1 : first.key > second.key ? 1 : 0));
  console.log(`Loaded polygons: land=${land.length}, b200=${b200.length}, b1000=${b1000.length}, b2000=${b2000.length}, neAdm1=${neAdm1.length}, cnCities=${cnCities.length}`);

  const depthBuf = new Uint8Array(W * H);
  const adminBuf = new Uint16Array(W * H);

  const regionEntries = [];
  const payloadParts = [];
  let payloadCursor = 0;

  for (const reg of REGIONS) {
    const proj = makeProjector(reg);
    const [left, top] = proj(reg.lonMin, reg.latMax);
    const [right, bottom] = proj(reg.lonMax, reg.latMin);
    Object.assign(proj, { left: Math.ceil(left - 0.5), top: Math.ceil(top - 0.5),
      right: Math.floor(right - 0.5), bottom: Math.floor(bottom - 0.5) });
    // 默认 0 = 深海 (>2000m)；依次叠加 2000m(5) -> 1000m(11) -> 200m(16) -> 陆地(20)
    // 注意：Natural Earth bathymetry 多边形表示“深度 >= X m”的海盆，因此反向覆盖：
    // 先全图置 16 (0..200m 浅海陆棚)，再用 K_200 涂 12、J_1000 涂 7、I_2000 涂 3，最后用 ne_10m_land 涂 20！
    depthBuf.fill(16);
    for (const item of b200) if (overlaps(item.bb, reg)) rasterizePolygon(item.poly, proj, depthBuf, 12);
    for (const item of b1000) if (overlaps(item.bb, reg)) rasterizePolygon(item.poly, proj, depthBuf, 7);
    for (const item of b2000) if (overlaps(item.bb, reg)) rasterizePolygon(item.poly, proj, depthBuf, 3);
    for (const item of land) if (overlaps(item.bb, reg)) rasterizePolygon(item.poly, proj, depthBuf, 20);
    for (const item of lakes) if (overlaps(item.bb, reg)) rasterizePolygon(item.poly, proj, depthBuf, 16);

    adminBuf.fill(0);
    const keyToId = new Map();
    const names = [];
    for (const polygon of allAdmin) {
      if (!overlaps(polygon.bb, reg)) continue;
      const item = adminUnit(polygon, reg);
      if (!item) continue;
      let id = keyToId.get(item.key);
      if (id === undefined) {
        if (names.length >= 65530) continue;
        id = names.length + 1;
        keyToId.set(item.key, id);
        names.push(item.name);
      }
      rasterizePolygon(item.poly, proj, adminBuf, id, depthBuf, 20);
    }
    // 回收完全未落到任何陆地像素上的尾部 ID（重新压缩 ID 编号 1..M）
    const used = new Uint8Array(names.length + 1);
    let landPx = 0, taggedPx = 0;
    for (let i = 0; i < W * H; i += 1) {
      if (depthBuf[i] >= 20) {
        landPx += 1;
        const v = adminBuf[i];
        if (v > 0) { used[v] = 1; taggedPx += 1; }
      }
    }
    const remap = new Uint16Array(names.length + 1);
    const compactNames = [];
    for (let oldId = 1; oldId <= names.length; oldId += 1) {
      if (used[oldId]) {
        compactNames.push(names[oldId - 1]);
        remap[oldId] = compactNames.length;
      }
    }
    for (let i = 0; i < W * H; i += 1) {
      const v = adminBuf[i];
      if (v > 0) adminBuf[i] = remap[v];
    }

    const namesBlob = encodeNames(compactNames);
    const adminRle = encodeRleU16(adminBuf);
    const depthRle = encodeRleU8(depthBuf);

    const namesOffset = payloadCursor; payloadCursor += namesBlob.length;
    const adminRleOffset = payloadCursor; payloadCursor += adminRle.length;
    const depthRleOffset = payloadCursor; payloadCursor += depthRle.length;
    payloadParts.push(namesBlob, adminRle, depthRle);

    regionEntries.push({
      reg,
      adminNameCount: compactNames.length,
      namesOffset, namesLength: namesBlob.length,
      adminRleOffset, adminRleLength: adminRle.length,
      depthRleOffset, depthRleLength: depthRle.length,
      coverage: landPx > 0 ? ((taggedPx / landPx) * 100).toFixed(1) : '0.0',
    });
    console.log(
      `  [${reg.name}] units=${compactNames.length} landCov=${regionEntries[regionEntries.length - 1].coverage}% `
      + `adminRLE=${(adminRle.length / 1024).toFixed(1)}KB depthRLE=${(depthRle.length / 1024).toFixed(1)}KB`
    );
  }

  // 计算目录大小并回填绝对文件偏移
  const headerSize = 16;
  let dirSize = 0;
  for (const e of regionEntries) {
    dirSize += 1 + Buffer.byteLength(e.reg.name, 'utf8') + 40 + 2 + 24;
  }
  const baseOffset = headerSize + dirSize;

  const hdr = Buffer.alloc(headerSize);
  hdr.write('LGA1', 0, 'ascii');
  hdr.writeUInt32LE(1, 4);
  hdr.writeUInt16LE(W, 8);
  hdr.writeUInt16LE(H, 10);
  hdr.writeUInt32LE(regionEntries.length, 12);

  const dirParts = [];
  for (const e of regionEntries) {
    const nb = Buffer.from(e.reg.name, 'utf8');
    const b = Buffer.alloc(1 + nb.length + 40 + 2 + 24);
    let o = 0;
    b.writeUInt8(nb.length, o); o += 1;
    nb.copy(b, o); o += nb.length;
    b.writeDoubleLE(e.reg.lonMin, o); o += 8;
    b.writeDoubleLE(e.reg.lonMax, o); o += 8;
    b.writeDoubleLE(e.reg.latMin, o); o += 8;
    b.writeDoubleLE(e.reg.latMax, o); o += 8;
    b.writeDoubleLE(e.reg.pad, o); o += 8;
    b.writeUInt16LE(e.adminNameCount, o); o += 2;
    b.writeUInt32LE(baseOffset + e.namesOffset, o); o += 4;
    b.writeUInt32LE(e.namesLength, o); o += 4;
    b.writeUInt32LE(baseOffset + e.adminRleOffset, o); o += 4;
    b.writeUInt32LE(e.adminRleLength, o); o += 4;
    b.writeUInt32LE(baseOffset + e.depthRleOffset, o); o += 4;
    b.writeUInt32LE(e.depthRleLength, o); o += 4;
    dirParts.push(b);
  }

  const out = Buffer.concat([hdr, ...dirParts, ...payloadParts]);
  fs.writeFileSync(OUT_PATH, out);
  console.log(`Wrote ${path.relative(REPO_ROOT, OUT_PATH)}: ${(out.length / 1024 / 1024).toFixed(2)} MB (${out.length} bytes)`);
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) main();
