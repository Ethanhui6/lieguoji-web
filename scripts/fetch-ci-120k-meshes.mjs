#!/usr/bin/env node
/**
 * CI 120K 史诗网格安全拉取与 SHA-256 校验脚本（Wave 1 / v38.9.4）：
 * - 仅从 `server-deploy/platform/hotpack-v7-manifest.json` 解析官方 GitHub Release 直连 URL；
 * - 显式拒绝第三方代理域名（如 gh-proxy）与裸 HTTP IP；
 * - 校验字节长度与 SHA-256，支持 3 次指数退避重试，任何缺失或校验不通过均 fail-closed（非零退出）。
 */

import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const ROOT = path.resolve(__dirname, '..');

const REQUIRED_MESH_PATHS = [
  'HDMeshes/120k/doc120k.bin',
  'HDMeshes/120k/edges120k.bin',
  'HDMeshes/120k/grid120k.bin',
  'HDMeshes/120k/world120k.bin',
];

const OPTIONAL_ATLAS_PATHS = [
  'HDMeshes/basemaps_120k.bin',
  'HDMeshes/scenarios_gis_120k.bin',
];

const ALLOWED_URL_PREFIX = 'https://github.com/Ethanhui6/lieguoji-web/releases/download/';

function parseArgs(argv) {
  let outDir = path.join(ROOT, '.ci-cache/hotpack-120k');
  let manifestPath = path.join(ROOT, 'server-deploy/platform/hotpack-v7-manifest.json');
  let meshOnly = false;
  let maxRetries = 3;
  for (let i = 2; i < argv.length; i += 1) {
    const a = argv[i];
    if (a === '--out' && argv[i + 1]) {
      outDir = path.resolve(argv[i + 1]);
      i += 1;
    } else if (a === '--manifest' && argv[i + 1]) {
      manifestPath = path.resolve(argv[i + 1]);
      i += 1;
    } else if (a === '--mesh-only') {
      meshOnly = true;
    } else if (a === '--retries' && argv[i + 1]) {
      maxRetries = Math.max(1, Math.min(6, Number.parseInt(argv[i + 1], 10) || 3));
      i += 1;
    }
  }
  return { outDir, manifestPath, meshOnly, maxRetries };
}

function selectOfficialReleaseUrl(entry) {
  const candidates = Array.isArray(entry.cdnUrls) ? entry.cdnUrls : [];
  for (const url of candidates) {
    if (typeof url !== 'string') continue;
    if (!url.startsWith(ALLOWED_URL_PREFIX)) continue;
    if (url.includes('gh-proxy')) continue;
    return url;
  }
  return null;
}

async function hashAndSize(filePath) {
  const stat = await fs.promises.stat(filePath);
  const hash = crypto.createHash('sha256');
  await new Promise((resolve, reject) => {
    const rs = fs.createReadStream(filePath);
    rs.on('data', (chunk) => hash.update(chunk));
    rs.on('error', reject);
    rs.on('end', resolve);
  });
  return { size: stat.size, sha256: hash.digest('hex') };
}

async function isValidLocalFile(filePath, expectedSize, expectedSha256) {
  try {
    const actual = await hashAndSize(filePath);
    return actual.size === expectedSize && actual.sha256.toLowerCase() === expectedSha256.toLowerCase();
  } catch {
    return false;
  }
}

async function sleep(ms) {
  await new Promise((resolve) => setTimeout(resolve, ms));
}

async function downloadVerified(url, dstPath, expectedSize, expectedSha256, maxRetries) {
  await fs.promises.mkdir(path.dirname(dstPath), { recursive: true });
  const tmpPath = `${dstPath}.tmp.${process.pid}`;
  let lastError = null;
  for (let attempt = 1; attempt <= maxRetries; attempt += 1) {
    try {
      await fs.promises.rm(tmpPath, { force: true });
      const headers = { 'User-Agent': 'lieguoji-ci-mesh-fetcher/1.0' };
      const token = process.env.GITHUB_TOKEN || process.env.GH_TOKEN;
      if (token) headers.Authorization = `Bearer ${token}`;
      const res = await fetch(url, { headers, redirect: 'follow' });
      if (!res.ok || !res.body) {
        throw new Error(`HTTP ${res.status} ${res.statusText}`);
      }
      const ws = fs.createWriteStream(tmpPath);
      await pipeline(Readable.fromWeb(res.body), ws);
      const actual = await hashAndSize(tmpPath);
      if (actual.size !== expectedSize) {
        throw new Error(`size mismatch: actual=${actual.size}, expected=${expectedSize}`);
      }
      if (actual.sha256.toLowerCase() !== expectedSha256.toLowerCase()) {
        throw new Error(`sha256 mismatch: actual=${actual.sha256}, expected=${expectedSha256}`);
      }
      await fs.promises.rename(tmpPath, dstPath);
      return;
    } catch (err) {
      lastError = err;
      await fs.promises.rm(tmpPath, { force: true });
      if (attempt < maxRetries) {
        const delayMs = 1000 * (2 ** (attempt - 1));
        console.warn(`[fetch-120k] attempt ${attempt}/${maxRetries} failed for ${path.basename(dstPath)}: ${err.message}; retry in ${delayMs}ms`);
        await sleep(delayMs);
      }
    }
  }
  throw new Error(`failed to fetch ${url} after ${maxRetries} attempts: ${lastError?.message ?? 'unknown'}`);
}

async function main() {
  const { outDir, manifestPath, meshOnly, maxRetries } = parseArgs(process.argv);
  if (!fs.existsSync(manifestPath)) {
    throw new Error(`missing manifest: ${manifestPath}`);
  }
  const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));
  const filesByPath = new Map();
  for (const f of manifest.files ?? []) {
    if (f && typeof f.path === 'string') filesByPath.set(f.path, f);
  }

  const wanted = meshOnly ? REQUIRED_MESH_PATHS : [...REQUIRED_MESH_PATHS, ...OPTIONAL_ATLAS_PATHS];
  let downloaded = 0;
  let cached = 0;
  let totalBytes = 0;

  for (const relPath of wanted) {
    const entry = filesByPath.get(relPath);
    if (!entry) {
      throw new Error(`manifest missing required 120k asset: ${relPath}`);
    }
    const expectedSize = Number(entry.size);
    const expectedSha = String(entry.sha256 ?? '');
    if (!Number.isFinite(expectedSize) || expectedSize <= 0 || !/^[a-f0-9]{64}$/i.test(expectedSha)) {
      throw new Error(`invalid manifest metadata for ${relPath}`);
    }
    const url = selectOfficialReleaseUrl(entry);
    if (!url) {
      throw new Error(`no direct official GitHub Release URL for ${relPath}`);
    }
    const dstPath = path.join(outDir, relPath);
    if (await isValidLocalFile(dstPath, expectedSize, expectedSha)) {
      cached += 1;
      totalBytes += expectedSize;
      console.log(`[fetch-120k] CACHE HIT ${relPath} (${expectedSize} bytes, sha256=${expectedSha.slice(0, 12)}…)`);
      continue;
    }
    console.log(`[fetch-120k] DOWNLOAD ${relPath} <- ${url}`);
    await downloadVerified(url, dstPath, expectedSize, expectedSha, maxRetries);
    downloaded += 1;
    totalBytes += expectedSize;
    console.log(`[fetch-120k] VERIFIED ${relPath} (${expectedSize} bytes, sha256=${expectedSha.slice(0, 12)}…)`);
  }

  console.log(`[fetch-120k] READY out=${outDir} files=${wanted.length} downloaded=${downloaded} cached=${cached} totalMB=${(totalBytes / (1024 * 1024)).toFixed(1)}`);
}

main().catch((err) => {
  console.error(`[fetch-120k] ERROR: ${err.message}`);
  process.exit(1);
});
