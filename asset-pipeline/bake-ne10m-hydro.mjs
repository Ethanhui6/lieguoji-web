#!/usr/bin/env node
/**
 * 《列国纪》v38.8.8 Natural Earth 1:10,000,000 超高精度离线水系与湖泊编译器 (`LGH1`)
 * ---------------------------------------------------------------------------------
 * 直接从 `.autopilot/hotpack-v6-src/` 读取：
 *   - `ne_10m_rivers_lake_centerlines.geojson`（1,455 条全球真实大江大河与支流，256,386 实测经纬度点）
 *   - `ne_10m_lakes.geojson`（1,355 个真实湖泊卫星岸线多边形）
 * 按 scalerank 自适应 Douglas-Peucker 精简（主干流 ~1.3km 精度），量化为 Int16 (deg * 150.0 ≈ 0.0067° ≈ 740m)
 * 紧凑无损二进制文件 `ios-native/Resources/HistoricalAtlas/ne10m_hydro.bin`（零外部解压依赖，iOS + Linux 毫秒瞬载）。
 */

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, '..');
const SRC_DIR = path.join(REPO_ROOT, '.autopilot', 'hotpack-v6-src');
const OUT_PATH = path.join(REPO_ROOT, 'ios-native', 'Resources', 'HistoricalAtlas', 'ne10m_hydro.bin');
const QUANT = 150.0; // -180..+180 -> -27000..+27000 (safe inside Int16 -32768..+32767)

function qDeg(v) {
  const n = Math.round(v * QUANT);
  return Math.max(-32767, Math.min(32767, n));
}

function dpSimplify(pts, eps) {
  if (pts.length <= 2) return pts;
  const keep = new Uint8Array(pts.length);
  keep[0] = 1;
  keep[pts.length - 1] = 1;
  const stack = [[0, pts.length - 1]];
  const eps2 = eps * eps;
  while (stack.length > 0) {
    const [lo, hi] = stack.pop();
    if (hi - lo <= 1) continue;
    const ax = pts[lo][0], ay = pts[lo][1];
    const bx = pts[hi][0], by = pts[hi][1];
    const dx = bx - ax, dy = by - ay;
    const l2 = dx * dx + dy * dy;
    let maxD2 = -1;
    let best = -1;
    for (let i = lo + 1; i < hi; i++) {
      const px = pts[i][0], py = pts[i][1];
      let t = l2 > 1e-12 ? ((px - ax) * dx + (py - ay) * dy) / l2 : 0;
      if (t < 0) t = 0;
      else if (t > 1) t = 1;
      const ex = px - (ax + dx * t);
      const ey = py - (ay + dy * t);
      const d2 = ex * ex + ey * ey;
      if (d2 > maxD2) {
        maxD2 = d2;
        best = i;
      }
    }
    if (maxD2 > eps2 && best > lo && best < hi) {
      keep[best] = 1;
      stack.push([lo, best], [best, hi]);
    }
  }
  const out = [];
  for (let i = 0; i < pts.length; i++) {
    if (keep[i]) out.push(pts[i]);
  }
  return out;
}

function dedupQuant(pts, closed = false) {
  const out = [];
  for (const p of pts) {
    if (!Array.isArray(p) || p.length < 2 || !Number.isFinite(p[0]) || !Number.isFinite(p[1])) continue;
    const qlon = qDeg(p[0]);
    const qlat = qDeg(p[1]);
    if (out.length > 0 && out[out.length - 1][0] === qlon && out[out.length - 1][1] === qlat) continue;
    out.push([qlon, qlat]);
  }
  if (closed && out.length > 1 && out[0][0] === out[out.length - 1][0] && out[0][1] === out[out.length - 1][1]) {
    out.pop();
  }
  return out;
}

function signedArea(ring) {
  let a = 0;
  for (let i = 0; i < ring.length; i++) {
    const p = ring[i];
    const q = ring[(i + 1) % ring.length];
    a += p[0] * q[1] - q[0] * p[1];
  }
  return a * 0.5;
}

function bboxOf(qpts) {
  let minLon = 32767, maxLon = -32767, minLat = 32767, maxLat = -32767;
  for (const [x, y] of qpts) {
    if (x < minLon) minLon = x;
    if (x > maxLon) maxLon = x;
    if (y < minLat) minLat = y;
    if (y > maxLat) maxLat = y;
  }
  return [minLon, maxLon, minLat, maxLat];
}

function main() {
  const rvFile = path.join(SRC_DIR, 'ne_10m_rivers_lake_centerlines.geojson');
  const lkFile = path.join(SRC_DIR, 'ne_10m_lakes.geojson');
  if (!fs.existsSync(rvFile) || !fs.existsSync(lkFile)) {
    throw new Error(`Missing Natural Earth 1:10m GeoJSON files in ${SRC_DIR}`);
  }

  const rvJson = JSON.parse(fs.readFileSync(rvFile, 'utf8'));
  const rivers = [];
  let totalRiverPts = 0;

  for (const f of rvJson.features || []) {
    const props = f.properties || {};
    const fcla = String(props.featurecla || '');
    // 跳过 Lake Centerline，防止湖面被直线蓝条从中劈开
    if (fcla.toLowerCase().includes('lake centerline')) continue;
    const sr = Math.max(0, Math.min(10, Math.round(Number(props.scalerank ?? 8))));
    const isIntermittent = fcla.toLowerCase().includes('intermittent') ? 1 : 0;
    const isDelta = String(props.name || '').toLowerCase().includes('delta') ? 2 : 0;
    const flags = isIntermittent | isDelta;
    // v39.0.1 高精度 1:10m 水系精简：主干流 ~650m、一级支流 ~1.1km，保留真实河曲与湖岸细节
    const eps = sr <= 3 ? 0.006 : (sr <= 6 ? 0.010 : 0.016);
    const geom = f.geometry;
    const lines = geom?.type === 'LineString'
      ? [geom.coordinates]
      : (geom?.type === 'MultiLineString' ? geom.coordinates : []);

    for (const rawLine of lines) {
      if (!Array.isArray(rawLine) || rawLine.length < 2) continue;
      // 跳过跨越国际日期变更线的折线异常跳变段，分段输出
      let seg = [rawLine[0]];
      const subLines = [];
      for (let i = 1; i < rawLine.length; i++) {
        if (Math.abs(rawLine[i][0] - rawLine[i - 1][0]) > 25.0) {
          if (seg.length >= 2) subLines.push(seg);
          seg = [rawLine[i]];
        } else {
          seg.push(rawLine[i]);
        }
      }
      if (seg.length >= 2) subLines.push(seg);

      for (const sl of subLines) {
        const simp = dpSimplify(sl, eps);
        const qpts = dedupQuant(simp, false);
        if (qpts.length < 2 || qpts.length > 65000) continue;
        // 丢弃极短噪音线 (< 0.08°)
        const bb = bboxOf(qpts);
        const spanDeg = Math.hypot((bb[1] - bb[0]) / QUANT, (bb[3] - bb[2]) / QUANT);
        if (spanDeg < 0.08 && sr > 5) continue;
        rivers.push({ sr, flags, bb, qpts });
        totalRiverPts += qpts.length;
      }
    }
  }

  const lkJson = JSON.parse(fs.readFileSync(lkFile, 'utf8'));
  const lakes = [];
  let totalLakePts = 0;

  for (const f of lkJson.features || []) {
    const props = f.properties || {};
    const fcla = String(props.featurecla || '').toLowerCase();
    // 跳过极地冰架/干涸盐滩，保留真实湖泊与水库
    if (fcla.includes('playa') || fcla.includes('alkaline')) continue;
    const sr = Math.max(0, Math.min(9, Math.round(Number(props.scalerank ?? 8))));
    const eps = sr <= 2 ? 0.006 : (sr <= 5 ? 0.010 : 0.015);
    const flags = fcla.includes('reservoir') ? 1 : 0;
    const geom = f.geometry;
    const rings = geom?.type === 'Polygon'
      ? [geom.coordinates[0]]
      : (geom?.type === 'MultiPolygon' ? geom.coordinates.map((p) => p[0]) : []);

    for (const rawRing of rings) {
      if (!Array.isArray(rawRing) || rawRing.length < 4) continue;
      // 跳过跨日界线多边形
      let crosses = false;
      for (let i = 1; i < rawRing.length; i++) {
        if (Math.abs(rawRing[i][0] - rawRing[i - 1][0]) > 30.0) { crosses = true; break; }
      }
      if (crosses) continue;
      const simp = dpSimplify(rawRing, eps);
      const qpts = dedupQuant(simp, true);
      if (qpts.length < 3 || qpts.length > 4096) continue;
      const area = signedArea(qpts);
      const absAreaDeg2 = Math.abs(area) / (QUANT * QUANT);
      // v39.0.1 保留 down to 0.0028 deg² (~28 km²) 的中型真实湖泊（覆盖洱海/滇池/巢湖/洪泽湖/琵琶湖/日内瓦湖/科莫湖等），拒绝漏湖与简化成圆
      if (absAreaDeg2 < 0.0028) continue;
      if (absAreaDeg2 > 22.0) continue; // Caspian Sea (~37 deg²) already sculpted in DEM ocean cells
      // 统一 CCW 绕序便于耳切三角化
      if (area < 0) qpts.reverse();
      const bb = bboxOf(qpts);
      lakes.push({ sr, flags, bb, qpts });
      totalLakePts += qpts.length;
    }
  }

  // 按 scalerank 升序 + minLon 稳定排序，确保 100% 确定性字节输出
  rivers.sort((a, b) => (a.sr - b.sr) || (a.bb[0] - b.bb[0]) || (a.bb[2] - b.bb[2]) || (a.qpts.length - b.qpts.length));
  lakes.sort((a, b) => (a.sr - b.sr) || (a.bb[0] - b.bb[0]) || (a.bb[2] - b.bb[2]) || (a.qpts.length - b.qpts.length));

  // 计算总字节大小
  let totalBytes = 16;
  for (const r of rivers) totalBytes += 12 + r.qpts.length * 4;
  for (const l of lakes) totalBytes += 12 + l.qpts.length * 4;

  const out = Buffer.allocUnsafe(totalBytes);
  let o = 0;
  out.write('LGH1', o, 'ascii'); o += 4;
  out.writeUInt32LE(1, o); o += 4;
  out.writeUInt32LE(rivers.length, o); o += 4;
  out.writeUInt32LE(lakes.length, o); o += 4;

  for (const r of rivers) {
    out.writeUInt8(r.sr, o); o += 1;
    out.writeUInt8(r.flags, o); o += 1;
    out.writeUInt16LE(r.qpts.length, o); o += 2;
    out.writeInt16LE(r.bb[0], o); o += 2;
    out.writeInt16LE(r.bb[1], o); o += 2;
    out.writeInt16LE(r.bb[2], o); o += 2;
    out.writeInt16LE(r.bb[3], o); o += 2;
    for (const [qx, qy] of r.qpts) {
      out.writeInt16LE(qx, o); o += 2;
      out.writeInt16LE(qy, o); o += 2;
    }
  }

  for (const l of lakes) {
    out.writeUInt8(l.sr, o); o += 1;
    out.writeUInt8(l.flags, o); o += 1;
    out.writeUInt16LE(l.qpts.length, o); o += 2;
    out.writeInt16LE(l.bb[0], o); o += 2;
    out.writeInt16LE(l.bb[1], o); o += 2;
    out.writeInt16LE(l.bb[2], o); o += 2;
    out.writeInt16LE(l.bb[3], o); o += 2;
    for (const [qx, qy] of l.qpts) {
      out.writeInt16LE(qx, o); o += 2;
      out.writeInt16LE(qy, o); o += 2;
    }
  }

  if (o !== totalBytes) throw new Error(`Byte count mismatch: ${o} != ${totalBytes}`);
  fs.writeFileSync(OUT_PATH, out);
  console.log(JSON.stringify({
    outPath: path.relative(REPO_ROOT, OUT_PATH),
    rivers: rivers.length,
    riverPoints: totalRiverPts,
    lakes: lakes.length,
    lakePoints: totalLakePts,
    bytes: out.length,
    kb: Number((out.length / 1024).toFixed(1)),
  }, null, 2));
}

main();
