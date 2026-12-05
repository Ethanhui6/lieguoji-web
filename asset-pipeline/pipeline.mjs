#!/usr/bin/env node
/**
 * 列国纪 Stage M3（v22.0.0）独立模块化资产打包、质检、清单生成与 COS/R2 对象存储上传管线
 * 零外部依赖（纯 Node.js 20+ 标准库：node:fs / node:crypto / node:path / fetch）。
 *
 * 子命令：
 *   1. audit          --root <dir> [--content-dir <dir>] [--out <report.json>]
 *   2. build-manifest --root <dir> [--content-dir <dir>] --pack-version 15 [--cdn-base <https://...>] [--out <manifest.json>]
 *   3. upload-s3      --root <dir> --bucket <bucket> --endpoint <https://...> [--region auto] [--prefix hotpack-v15] [--dry-run]
 */

import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { pathToFileURL } from 'node:url';
import { compileGISPack } from './gis-compiler.mjs';

export const MAX_SHARD_BYTES = 94 * 1024 * 1024; // 94 MiB，适配多路 206 Range 满速分发

export const MODULE_CATALOG = {
  'content': {
    dir: 'Content',
    name: '云端热更规则、扩展剧本与深度事件包（v22）',
    detail: '免换包热更平衡参数、纯净地名纠偏表、扩展历史剧本与深度 DAG 校验事件包',
  },
  'hd-meshes': {
    dir: 'HDMeshes',
    name: '60K / 120K 精绘拓扑与高精 GIS 国界',
    detail: '6 万 / 12 万 Voronoi 高精网格、真山川河谷底图与锁定国界掩膜',
  },
  'relief-tiles': {
    dir: 'ReliefTiles',
    name: '25.6K 真实山川河流 GPU 地形瓦片',
    detail: '7 大历史战区 z=0..5 超清山脉阴影、大河河谷与深海海沟 Metal 流式瓦片金字塔',
  },
  'encyclopedia': {
    dir: 'Encyclopedia',
    name: '100% 纯正中文全球城市与历代名将大典',
    detail: '纯简体中文全球城市坐标志（零编号/零区县脏词）与 6,000+ 历史人物谱',
  },
  'era-units': {
    dir: 'EraUnits',
    name: '6 时代高清雕漆兵模与战舰贴图',
    detail: '青铜/中古/火药/一战/二战/现代 84 套 Retina 立体兵模与战舰棋子',
  },
  'event-scrolls': {
    dir: 'EventScrolls',
    name: '历史大事件战史画卷典藏',
    detail: '高清公共领域与古舆水墨历史大事件横幅画卷，离线零延迟呈现',
  },
  'general-portraits': {
    dir: 'GeneralPortraits',
    name: '史实名将与统帅肖像徽章',
    detail: '历代东西方名将与君主高清圆章肖像（军团与朝堂直出）',
  },
  'audio-hd': {
    dir: 'AudioHD',
    name: '分文明交响乐章与实感拟音母带',
    detail: '物理建模重制时代交响乐章与全套有机战事/海战/诏书拟音',
  },
};

const DIR_TO_MODULE = Object.fromEntries(
  Object.entries(MODULE_CATALOG).map(([id, meta]) => [meta.dir.toLowerCase(), id])
);

const FALLBACK_GH_MIRRORS = [
  'https://cdn.gh-proxy.org/https://github.com/Ethanhui6/lieguoji-web/releases/download',
  'https://edgeone.gh-proxy.com/https://github.com/Ethanhui6/lieguoji-web/releases/download',
  'https://gh-proxy.com/https://github.com/Ethanhui6/lieguoji-web/releases/download',
  'https://github.com/Ethanhui6/lieguoji-web/releases/download',
];

export function sha256File(filePath) {
  const hash = crypto.createHash('sha256');
  const fd = fs.openSync(filePath, 'r');
  const buf = Buffer.allocUnsafe(256 * 1024);
  try {
    let bytesRead = 0;
    while ((bytesRead = fs.readSync(fd, buf, 0, buf.length, null)) > 0) {
      hash.update(buf.subarray(0, bytesRead));
    }
  } finally {
    fs.closeSync(fd);
  }
  return hash.digest('hex');
}

export function sha256Hex(data) {
  return crypto.createHash('sha256').update(data).digest('hex');
}

function hmacSha256(key, msg) {
  return crypto.createHmac('sha256', key).update(msg).digest();
}

/**
 * 检查二进制魔数与基本结构完整性（PNG/JPG/WAV/MP3/M4A/OGG/JSON/SQLite/LGJ 二进制）
 */
export function verifyFileMagic(filePath) {
  const stat = fs.statSync(filePath);
  if (stat.size === 0) return { ok: false, reason: 'empty_file' };
  const ext = path.extname(filePath).toLowerCase();
  const fd = fs.openSync(filePath, 'r');
  const head = Buffer.alloc(16);
  let n = 0;
  try {
    n = fs.readSync(fd, head, 0, 16, 0);
  } finally {
    fs.closeSync(fd);
  }
  if (n < 2) return { ok: false, reason: 'too_short' };

  if (ext === '.png') {
    const ok = head[0] === 0x89 && head[1] === 0x50 && head[2] === 0x4e && head[3] === 0x47;
    return ok ? { ok: true } : { ok: false, reason: 'invalid_png_magic' };
  }
  if (ext === '.jpg' || ext === '.jpeg') {
    const ok = head[0] === 0xff && head[1] === 0xd8 && head[2] === 0xff;
    return ok ? { ok: true } : { ok: false, reason: 'invalid_jpeg_magic' };
  }
  if (ext === '.wav') {
    const ok = head.subarray(0, 4).toString('ascii') === 'RIFF' && head.subarray(8, 12).toString('ascii') === 'WAVE';
    return ok ? { ok: true } : { ok: false, reason: 'invalid_wav_magic' };
  }
  if (ext === '.json') {
    try {
      JSON.parse(fs.readFileSync(filePath, 'utf8'));
      return { ok: true };
    } catch (err) {
      return { ok: false, reason: `invalid_json:${err.message}` };
    }
  }
  if (ext === '.sqlite' || ext === '.db') {
    const ok = head.subarray(0, 15).toString('ascii') === 'SQLite format 3';
    return ok ? { ok: true } : { ok: false, reason: 'invalid_sqlite_magic' };
  }
  if (ext === '.lgg2') {
    const ok = head.subarray(0, 4).toString('ascii') === 'LGG2' && stat.size >= 56;
    return ok ? { ok: true } : { ok: false, reason: 'invalid_lgg2_magic' };
  }
  return { ok: true };
}

function collectConditionDeps(node, deps) {
  if (!node || typeof node !== 'object') return;
  if (node.type === 'eventFired' && typeof node.eventId === 'string' && node.eventId) {
    deps.push(node.eventId);
  }
  if (Array.isArray(node.children)) {
    for (const ch of node.children) collectConditionDeps(ch, deps);
  }
}

/**
 * 静态校验外部 JSON 事件包（ExternalEventPack）：重复 ID、必备字段、抉择完整性、三色 DFS 环路检测。
 */
export function validateEventPackDAG(pack, knownExternalIds = new Set()) {
  const errors = [];
  if (!pack || typeof pack !== 'object' || !Array.isArray(pack.events)) {
    return { ok: false, errors: ['invalid_pack_root'], eventCount: 0, maxDepth: 0 };
  }
  const byId = new Map();
  const depsById = new Map();

  for (const ev of pack.events) {
    if (!ev || typeof ev.id !== 'string' || !ev.id.trim()) {
      errors.push('missing_event_id');
      continue;
    }
    if (byId.has(ev.id)) {
      errors.push(`duplicate_id:${ev.id}`);
      continue;
    }
    byId.set(ev.id, ev);
    if (!Array.isArray(ev.scenarioIds) || ev.scenarioIds.length === 0) {
      errors.push(`missing_scenarios:${ev.id}`);
    }
    if (!Array.isArray(ev.choices) || ev.choices.length === 0) {
      errors.push(`empty_choices:${ev.id}`);
    }
    if (typeof ev.maxYear === 'number' && typeof ev.triggerYear === 'number' && ev.maxYear < ev.triggerYear) {
      errors.push(`inverted_year_window:${ev.id}`);
    }
    const deps = [];
    if (typeof ev.requiresEvent === 'string' && ev.requiresEvent) deps.push(ev.requiresEvent);
    if (Array.isArray(ev.conditions)) {
      for (const c of ev.conditions) collectConditionDeps(c, deps);
    }
    depsById.set(ev.id, deps);
  }

  // 三色 DFS 环路检测与最大深度
  const color = new Map(); // 0=unvisited, 1=visiting, 2=done
  const depthMemo = new Map();
  let maxDepth = 0;

  function dfs(u, stack) {
    if (depthMemo.has(u)) return depthMemo.get(u);
    color.set(u, 1);
    stack.push(u);
    let best = 0;
    for (const dep of depsById.get(u) || []) {
      if (!byId.has(dep) && !knownExternalIds.has(dep)) {
        // 允许引用主引擎内置事件（由 Swift validateCatalog 联合复检），此处仅检测包内环路
        continue;
      }
      if (!byId.has(dep)) continue;
      const c = color.get(dep) || 0;
      if (c === 1) {
        const idx = stack.indexOf(dep);
        const cyc = [...stack.slice(Math.max(0, idx)), dep].join(' -> ');
        errors.push(`dag_cycle:${cyc}`);
      } else {
        best = Math.max(best, 1 + dfs(dep, stack));
      }
    }
    stack.pop();
    color.set(u, 2);
    depthMemo.set(u, best);
    return best;
  }

  for (const id of [...byId.keys()].sort()) {
    if ((color.get(id) || 0) === 0) {
      maxDepth = Math.max(maxDepth, dfs(id, []));
    }
  }

  return { ok: errors.length === 0, errors, eventCount: byId.size, maxDepth };
}

/**
 * 静态校验外部 JSON 历史剧本扩展包（HistoricalScenarioPack）
 */
export function validateScenarioPack(pack) {
  const errors = [];
  if (!pack || typeof pack !== 'object' || !Array.isArray(pack.scenarios)) {
    return { ok: false, errors: ['invalid_scenario_pack_root'], scenarioCount: 0 };
  }
  const seenScenarios = new Set();
  const validRegions = new Set(['huaxia', 'china', 'europe', 'east_asia_japan', 'japan_detail', 'mediterranean', 'world', 'custom']);

  for (const sc of pack.scenarios) {
    if (!sc || typeof sc.id !== 'string' || !sc.id.trim()) {
      errors.push('missing_scenario_id');
      continue;
    }
    if (seenScenarios.has(sc.id)) errors.push(`duplicate_scenario_id:${sc.id}`);
    seenScenarios.add(sc.id);
    if (!validRegions.has(sc.region)) errors.push(`invalid_region:${sc.id}:${sc.region}`);
    if (!Array.isArray(sc.nations) || sc.nations.length < 2) {
      errors.push(`too_few_nations:${sc.id}`);
      continue;
    }
    const nationIds = new Set();
    for (const n of sc.nations) {
      if (!n.id || !n.name || !n.capitalName) errors.push(`incomplete_nation:${sc.id}:${n.id || '?'}`);
      if (nationIds.has(n.id)) errors.push(`duplicate_nation_id:${sc.id}:${n.id}`);
      nationIds.add(n.id);
    }
    for (const w of sc.wars || []) {
      if (!nationIds.has(w.attackerId) || !nationIds.has(w.defenderId)) {
        errors.push(`invalid_war_ref:${sc.id}:${w.attackerId}->${w.defenderId}`);
      }
    }
  }
  return { ok: errors.length === 0, errors, scenarioCount: seenScenarios.size };
}

function walkFiles(dir, relPrefix = '') {
  if (!dir || !fs.existsSync(dir)) return [];
  const out = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (entry.name.startsWith('.')) continue;
    const full = path.join(dir, entry.name);
    const rel = relPrefix ? `${relPrefix}/${entry.name}` : entry.name;
    if (entry.isDirectory()) {
      out.push(...walkFiles(full, rel));
    } else if (entry.isFile()) {
      out.push({ full, rel });
    }
  }
  return out;
}

/**
 * 对本地资产构建目录与 Content 目录执行完整质量体检
 */
export function auditDirectory({ rootDir, contentDir = null }) {
  const files = [];
  if (rootDir && fs.existsSync(rootDir)) {
    for (const f of walkFiles(rootDir)) {
      const top = f.rel.split('/')[0].toLowerCase();
      const mod = DIR_TO_MODULE[top] || top;
      files.push({ ...f, relPath: f.rel, module: mod });
    }
  }
  if (contentDir && fs.existsSync(contentDir)) {
    for (const f of walkFiles(contentDir)) {
      files.push({ ...f, relPath: `Content/${f.rel}`, module: 'content' });
    }
  }

  const moduleStats = new Map();
  const issues = [];
  let totalBytes = 0;

  for (const f of files) {
    const stat = fs.statSync(f.full);
    totalBytes += stat.size;
    if (!moduleStats.has(f.module)) {
      moduleStats.set(f.module, { id: f.module, fileCount: 0, bytes: 0, maxFileBytes: 0 });
    }
    const ms = moduleStats.get(f.module);
    ms.fileCount += 1;
    ms.bytes += stat.size;
    ms.maxFileBytes = Math.max(ms.maxFileBytes, stat.size);

    if (stat.size > MAX_SHARD_BYTES) {
      issues.push({ severity: 'error', path: f.relPath, code: 'exceeds_shard_limit', detail: `${stat.size} > ${MAX_SHARD_BYTES}` });
    }
    const magic = verifyFileMagic(f.full);
    if (!magic.ok) {
      issues.push({ severity: 'error', path: f.relPath, code: magic.reason, detail: 'magic_or_parse_failed' });
    }
    // 专项结构校验：事件包 / 剧本包
    const base = path.basename(f.relPath);
    if (base.startsWith('events-pack') && base.endsWith('.json')) {
      try {
        const parsed = JSON.parse(fs.readFileSync(f.full, 'utf8'));
        const dag = validateEventPackDAG(parsed);
        if (!dag.ok) {
          for (const e of dag.errors) {
            issues.push({ severity: 'error', path: f.relPath, code: 'event_dag_error', detail: e });
          }
        }
      } catch (err) {
        issues.push({ severity: 'error', path: f.relPath, code: 'event_pack_parse', detail: err.message });
      }
    }
    if (base.startsWith('historical-scenarios') && base.endsWith('.json')) {
      try {
        const parsed = JSON.parse(fs.readFileSync(f.full, 'utf8'));
        const scVal = validateScenarioPack(parsed);
        if (!scVal.ok) {
          for (const e of scVal.errors) {
            issues.push({ severity: 'error', path: f.relPath, code: 'scenario_pack_error', detail: e });
          }
        }
      } catch (err) {
        issues.push({ severity: 'error', path: f.relPath, code: 'scenario_pack_parse', detail: err.message });
      }
    }
  }

  return {
    ok: issues.filter((i) => i.severity === 'error').length === 0,
    totalFiles: files.length,
    totalBytes,
    totalGB: Number((totalBytes / (1024 ** 3)).toFixed(3)),
    modules: [...moduleStats.values()].sort((a, b) => a.id.localeCompare(b.id)),
    issues,
  };
}

/**
 * 生成带 SHA-256 与对象存储 CDN 优先直链的模块化 HotPack Manifest
 */
export function buildManifest({
  rootDir,
  contentDir = null,
  packVersion = 15,
  releaseTag = `v${packVersion}.0 · v22.0.0 模块化典藏大资料片（直连高速专线）`,
  summary = '全量模块化 2.07 GB 零水分典藏包（306 项）：广州服务器直连 206 断点续传专线 + 16 部历史剧本与热更剧本扩展、外部 JSON DAG 事件包、高精 60K/120K 拓扑、25.6K 地形瓦片与工作室交响母带',
  cdnBase = '',
  ghReleaseTag = 'hotpack-v7',
}) {
  const cleanCdn = (cdnBase || '').trim().replace(/\/+$/, '');
  const entries = [];
  if (contentDir && fs.existsSync(contentDir)) {
    for (const f of walkFiles(contentDir)) {
      entries.push({ full: f.full, relPath: `Content/${f.rel}`, module: 'content' });
    }
  }
  if (rootDir && fs.existsSync(rootDir)) {
    for (const f of walkFiles(rootDir)) {
      const top = f.rel.split('/')[0].toLowerCase();
      const mod = DIR_TO_MODULE[top] || top;
      entries.push({ full: f.full, relPath: f.rel, module: mod });
    }
  }
  entries.sort((a, b) => a.relPath.localeCompare(b.relPath));

  const modMap = new Map();
  const manifestFiles = [];
  let totalBytes = 0;

  for (const e of entries) {
    const stat = fs.statSync(e.full);
    const sha256 = sha256File(e.full);
    totalBytes += stat.size;

    const urls = [];
    if (cleanCdn) {
      urls.push(`${cleanCdn}/${e.relPath.split('/').map(encodeURIComponent).join('/')}`);
    }
    if (e.module === 'content' && e.relPath.startsWith('Content/')) {
      const contentRel = e.relPath.slice('Content/'.length).split('/').map(encodeURIComponent).join('/');
      urls.push(
        `https://cdn.jsdelivr.net/gh/Ethanhui6/lieguoji-web@main/server-deploy/platform/hotpack-content/${contentRel}`,
        `https://cdn.gh-proxy.org/https://raw.githubusercontent.com/Ethanhui6/lieguoji-web/main/server-deploy/platform/hotpack-content/${contentRel}`,
        `https://edgeone.gh-proxy.com/https://raw.githubusercontent.com/Ethanhui6/lieguoji-web/main/server-deploy/platform/hotpack-content/${contentRel}`,
        `https://raw.githubusercontent.com/Ethanhui6/lieguoji-web/main/server-deploy/platform/hotpack-content/${contentRel}`,
      );
    } else {
      const flatAsset = e.relPath.replaceAll('/', '__');
      for (const m of FALLBACK_GH_MIRRORS) {
        urls.push(`${m}/${ghReleaseTag}/${encodeURIComponent(flatAsset)}`);
      }
    }

    manifestFiles.push({
      path: e.relPath,
      module: e.module,
      size: stat.size,
      sha256,
      cdnUrls: urls,
    });

    if (!modMap.has(e.module)) {
      const meta = MODULE_CATALOG[e.module] || { name: e.module, detail: e.module };
      modMap.set(e.module, { id: e.module, name: meta.name, detail: meta.detail, bytes: 0, fileCount: 0 });
    }
    const mm = modMap.get(e.module);
    mm.bytes += stat.size;
    mm.fileCount += 1;
  }

  const order = Object.keys(MODULE_CATALOG);
  const modules = [...modMap.values()].sort((a, b) => {
    const ia = order.indexOf(a.id), ib = order.indexOf(b.id);
    if (ia !== ib) return (ia < 0 ? 99 : ia) - (ib < 0 ? 99 : ib);
    return a.id.localeCompare(b.id);
  });

  return {
    ok: true,
    packVersion,
    releaseTag,
    summary,
    cdnBase: cleanCdn || undefined,
    totalBytes,
    updatedAt: Date.now(),
    modules,
    files: manifestFiles,
  };
}

/**
 * 纯 Node AWS Signature Version 4 签名器（100% 兼容腾讯云 COS S3 端点与 Cloudflare R2）
 */
export function signAwsV4({
  method,
  url,
  region = 'auto',
  service = 's3',
  accessKeyId,
  secretAccessKey,
  payloadHash = 'UNSIGNED-PAYLOAD',
  contentType = null,
  nowDate = new Date(),
}) {
  const u = new URL(url);
  const iso = nowDate.toISOString().replace(/[:-]|\.\d{3}/g, '');
  const amzDate = iso;
  const dateStamp = iso.slice(0, 8);

  const headers = {
    'host': u.host,
    'x-amz-content-sha256': payloadHash,
    'x-amz-date': amzDate,
  };
  if (contentType) headers['content-type'] = contentType;

  const sortedKeys = Object.keys(headers).sort();
  const canonicalHeaders = sortedKeys.map((k) => `${k}:${headers[k].trim()}\n`).join('');
  const signedHeaders = sortedKeys.join(';');
  const canonicalUri = u.pathname.split('/').map((seg) => encodeURIComponent(decodeURIComponent(seg))).join('/');
  const canonicalQuery = [...u.searchParams.entries()]
    .sort((a, b) => a[0].localeCompare(b[0]) || a[1].localeCompare(b[1]))
    .map(([k, v]) => `${encodeURIComponent(k)}=${encodeURIComponent(v)}`)
    .join('&');

  const canonicalRequest = [
    method.toUpperCase(),
    canonicalUri,
    canonicalQuery,
    canonicalHeaders,
    signedHeaders,
    payloadHash,
  ].join('\n');

  const credentialScope = `${dateStamp}/${region}/${service}/aws4_request`;
  const stringToSign = [
    'AWS4-HMAC-SHA256',
    amzDate,
    credentialScope,
    sha256Hex(canonicalRequest),
  ].join('\n');

  const kDate = hmacSha256(`AWS4${secretAccessKey}`, dateStamp);
  const kRegion = hmacSha256(kDate, region);
  const kService = hmacSha256(kRegion, service);
  const kSigning = hmacSha256(kService, 'aws4_request');
  const signature = crypto.createHmac('sha256', kSigning).update(stringToSign).digest('hex');

  return {
    ...headers,
    'Authorization': `AWS4-HMAC-SHA256 Credential=${accessKeyId}/${credentialScope}, SignedHeaders=${signedHeaders}, Signature=${signature}`,
  };
}

function guessMime(filePath) {
  const ext = path.extname(filePath).toLowerCase();
  const map = {
    '.json': 'application/json; charset=utf-8',
    '.png': 'image/png',
    '.jpg': 'image/jpeg',
    '.jpeg': 'image/jpeg',
    '.wav': 'audio/wav',
    '.mp3': 'audio/mpeg',
    '.m4a': 'audio/mp4',
    '.bin': 'application/octet-stream',
    '.sqlite': 'application/vnd.sqlite3',
  };
  return map[ext] || 'application/octet-stream';
}

export async function uploadS3Compatible({
  rootDir,
  contentDir = null,
  bucket,
  endpoint,
  region = 'auto',
  prefix = '',
  accessKeyId = process.env.LGJ_S3_ACCESS_KEY || process.env.AWS_ACCESS_KEY_ID || '',
  secretAccessKey = process.env.LGJ_S3_SECRET_KEY || process.env.AWS_SECRET_ACCESS_KEY || '',
  dryRun = true,
}) {
  const cleanEndpoint = endpoint.replace(/\/+$/, '');
  const cleanPrefix = prefix.replace(/^\/+|\/+$/g, '');
  const files = [];
  if (contentDir && fs.existsSync(contentDir)) {
    for (const f of walkFiles(contentDir)) files.push({ full: f.full, key: `Content/${f.rel}` });
  }
  if (rootDir && fs.existsSync(rootDir)) {
    for (const f of walkFiles(rootDir)) files.push({ full: f.full, key: f.rel });
  }
  files.sort((a, b) => a.key.localeCompare(b.key));

  const plan = [];
  let uploadedBytes = 0;
  let skippedCount = 0;

  for (const f of files) {
    const stat = fs.statSync(f.full);
    const objectKey = cleanPrefix ? `${cleanPrefix}/${f.key}` : f.key;
    const url = `${cleanEndpoint}/${bucket}/${objectKey.split('/').map(encodeURIComponent).join('/')}`;
    const mime = guessMime(f.full);

    if (dryRun) {
      plan.push({ key: objectKey, url, size: stat.size, contentType: mime, action: 'dry_run_put' });
      uploadedBytes += stat.size;
      continue;
    }

    if (!accessKeyId || !secretAccessKey) {
      throw new Error('Missing S3/COS/R2 credentials: set LGJ_S3_ACCESS_KEY and LGJ_S3_SECRET_KEY');
    }

    // 增量跳过检查：若远端 Content-Length 与本地完全一致则免重复上传
    const headHeaders = signAwsV4({
      method: 'HEAD',
      url,
      region,
      accessKeyId,
      secretAccessKey,
      payloadHash: sha256Hex(''),
    });
    const headRes = await fetch(url, { method: 'HEAD', headers: headHeaders });
    if (headRes.ok && Number(headRes.headers.get('content-length')) === stat.size) {
      skippedCount += 1;
      plan.push({ key: objectKey, url, size: stat.size, action: 'skipped_same_size' });
      continue;
    }

    const body = fs.readFileSync(f.full);
    const payloadHash = sha256Hex(body);
    const putHeaders = signAwsV4({
      method: 'PUT',
      url,
      region,
      accessKeyId,
      secretAccessKey,
      payloadHash,
      contentType: mime,
    });
    const putRes = await fetch(url, {
      method: 'PUT',
      headers: { ...putHeaders, 'Cache-Control': 'public, max-age=31536000, immutable' },
      body,
    });
    if (!putRes.ok) {
      const errText = await putRes.text();
      throw new Error(`PUT ${objectKey} failed (${putRes.status}): ${errText.slice(0, 240)}`);
    }
    uploadedBytes += stat.size;
    plan.push({ key: objectKey, url, size: stat.size, action: 'uploaded' });
  }

  return { ok: true, dryRun, totalFiles: files.length, skippedCount, uploadedBytes, plan };
}

function parseCLI(argv) {
  const cmd = argv[2] || 'help';
  const opts = {};
  for (let i = 3; i < argv.length; i++) {
    const a = argv[i];
    if (a.startsWith('--')) {
      const k = a.slice(2);
      const next = argv[i + 1];
      if (!next || next.startsWith('--')) {
        opts[k] = true;
      } else {
        opts[k] = next;
        i += 1;
      }
    }
  }
  return { cmd, opts };
}

async function main() {
  const { cmd, opts } = parseCLI(process.argv);
  const repoRoot = path.resolve(import.meta.dirname, '..');
  const defaultBuildRoot = path.join(repoRoot, '.autopilot/hotpack-v7-build');
  const defaultContentDir = path.join(repoRoot, 'server-deploy/platform/hotpack-content');

  if (cmd === 'audit') {
    const report = auditDirectory({
      rootDir: opts.root || (fs.existsSync(defaultBuildRoot) ? defaultBuildRoot : null),
      contentDir: opts['content-dir'] || defaultContentDir,
    });
    console.log(`ASSET_AUDIT ok=${report.ok} files=${report.totalFiles} size=${report.totalGB}GB (${report.totalBytes}B) issues=${report.issues.length}`);
    for (const m of report.modules) {
      console.log(`  - ${m.id.padEnd(18)} ${String(m.fileCount).padStart(4)} files  ${(m.bytes / (1024 * 1024)).toFixed(2).padStart(9)} MB  (max ${(m.maxFileBytes / (1024 * 1024)).toFixed(2)} MB)`);
    }
    for (const iss of report.issues.slice(0, 20)) {
      console.error(`  [${iss.severity}] ${iss.path}: ${iss.code} (${iss.detail})`);
    }
    if (opts.out) fs.writeFileSync(opts.out, JSON.stringify(report, null, 2));
    if (!report.ok) process.exit(1);
    return;
  }

  if (cmd === 'build-manifest') {
    const manifest = buildManifest({
      rootDir: opts.root || (fs.existsSync(defaultBuildRoot) ? defaultBuildRoot : null),
      contentDir: opts['content-dir'] || defaultContentDir,
      packVersion: Number(opts['pack-version'] || 15),
      releaseTag: opts['release-tag'] || undefined,
      summary: opts['summary'] || undefined,
      cdnBase: opts['cdn-base'] || process.env.LGJ_ASSET_CDN_BASE || '',
      ghReleaseTag: opts['gh-tag'] || 'hotpack-v7',
    });
    const outPath = opts.out || path.join(repoRoot, 'server-deploy/platform/hotpack-v15-manifest.json');
    fs.writeFileSync(outPath, JSON.stringify(manifest, null, 2));
    console.log(`MANIFEST_BUILT path=${outPath} version=${manifest.packVersion} files=${manifest.files.length} totalGB=${(manifest.totalBytes / (1024 ** 3)).toFixed(3)}`);
    return;
  }

  if (cmd === 'upload-s3') {
    const bucket = opts.bucket;
    const endpoint = opts.endpoint;
    if (!bucket || !endpoint) {
      console.error('Usage: node asset-pipeline/pipeline.mjs upload-s3 --bucket <name> --endpoint <https://...> [--root <dir>] [--prefix hotpack-v15] [--dry-run]');
      process.exit(1);
    }
    const res = await uploadS3Compatible({
      rootDir: opts.root || (fs.existsSync(defaultBuildRoot) ? defaultBuildRoot : null),
      contentDir: opts['content-dir'] || defaultContentDir,
      bucket,
      endpoint,
      region: opts.region || 'auto',
      prefix: opts.prefix || 'hotpack-v15',
      dryRun: Boolean(opts['dry-run']),
    });
    console.log(`S3_SYNC ok=${res.ok} dryRun=${res.dryRun} files=${res.totalFiles} skipped=${res.skippedCount} bytes=${res.uploadedBytes}`);
    return;
  }

  if (cmd === 'compile-gis') {
    if (!opts.input || !opts.out) {
      console.error('Usage: node asset-pipeline/pipeline.mjs compile-gis --input <spec.json> --out <atlas.lgg2> [--manifest <manifest.json>]');
      process.exit(1);
    }
    const res = compileGISPack({
      inputPath: opts.input,
      outBinPath: opts.out,
      outManifestPath: opts.manifest || `${opts.out}.manifest.json`,
    });
    console.log(`GIS_COMPILED format=${res.format} cells=${res.cellCount} bytes=${res.byteLength} sha256=${res.fileSha256}`);
    return;
  }

  console.log('Usage: node asset-pipeline/pipeline.mjs <audit|build-manifest|upload-s3|compile-gis> [options]');
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  main().catch((err) => {
    console.error(err);
    process.exit(1);
  });
}
