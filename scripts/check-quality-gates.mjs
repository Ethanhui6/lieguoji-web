#!/usr/bin/env node
/**
 * 《列国纪》离线质量门禁脚本（v38.7.1）
 * 在无本机 Xcode / Swift 的环境与 GitHub Actions CI 中自动校验：
 * 1. 版本号一致性与严格十进制格式（project.yml / CHANGELOG.md / release_notes.json）
 * 2. 玩家可见文案零竞品/外部游戏名（自动豁免真实历史专词与旧存档内部键）
 * 3. 更新日志（>= 38.7.0）禁止技术黑话/内部标识符
 * 4. UI 规范静态检查（严禁 .font(.system；管控裸 Color.* 数量上限）
 * 5. project.yml 引用的 Resources 路径存在性
 * 6. LGCP v1 内容包字节长度、魔数与 SHA-256 完整性
 * 7. 全仓 .swift 字符串/注释感知括号平衡检查
 */

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { decodeLGCP } from '../asset-pipeline/content-pack-compiler.mjs';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const ROOT = path.resolve(__dirname, '..');

const args = new Set(process.argv.slice(2));
const rawColorArg = process.argv.find((a) => a.startsWith('--max-raw-colors='));
const MAX_RAW_COLORS = args.has('--strict-colors')
  ? 0
  : rawColorArg
    ? Number.parseInt(rawColorArg.split('=')[1], 10)
    : 0;
// v39.3.6 棘轮上限（只许降不许升：standaloneSysColors/overDetents/plainButtons 全部清零，inlineRgb 110→56）
const MAX_INLINE_RGB_COLORS = 56;
const MAX_STANDALONE_SYS_COLORS = 0;
const MAX_SMALL_INTERACTIVE_FRAMES = 240;
const MAX_OVER_DETENTS = 0;

const errors = [];
const warnings = [];
const stats = {
  swiftFiles: 0,
  stringLiterals: 0,
  rawColors: [],
  inlineRgbColors: [],
  standaloneSysColors: [],
  smallFrames: 0,
  smallInteractiveFrames: 0,
  overDetents: [],
  packsChecked: 0,
  releaseNotesCount: 0,
};

function fail(category, message) {
  errors.push(`[${category}] ${message}`);
}

function warn(category, message) {
  warnings.push(`[${category}] ${message}`);
}

function walkFiles(dir, ext, out = []) {
  if (!fs.existsSync(dir)) return out;
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (entry.name.startsWith('.') || entry.name === '.build' || entry.name === 'node_modules') continue;
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      walkFiles(full, ext, out);
    } else if (entry.name.endsWith(ext)) {
      out.push(full);
    }
  }
  return out;
}

function rel(fullPath) {
  return path.relative(ROOT, fullPath).replace(/\\/g, '/');
}

function parseSemver(ver) {
  const m = /^(\d+)\.(\d+)\.(\d+)$/.exec(ver.trim());
  if (!m) return null;
  return [Number(m[1]), Number(m[2]), Number(m[3])];
}

function compareSemver(a, b) {
  for (let i = 0; i < 3; i += 1) {
    if (a[i] !== b[i]) return a[i] - b[i];
  }
  return 0;
}

/**
 * 扫描 Swift 源码：提取字符串字面量并校验括号平衡（支持嵌套块注释、多行字面量、原始字符串与插值）。
 */
function scanSwiftFile(filePath) {
  const text = fs.readFileSync(filePath, 'utf8');
  const len = text.length;
  const literals = [];
  const stack = [];
  let line = 1;
  let i = 0;

  // 状态栈：'code' | { kind: 'str', hashes: number, multi: boolean, lit: { text: string, line: number } }
  const modeStack = [{ kind: 'code', parenDepth: 0 }];

  const pushBracket = (ch, ln) => {
    stack.push({ ch, line: ln });
  };
  const popBracket = (openCh, closeCh, ln) => {
    if (stack.length === 0) {
      fail('swift-balance', `${rel(filePath)}:${ln} 多余的闭合符 '${closeCh}'`);
      return;
    }
    const top = stack[stack.length - 1];
    if (top.ch !== openCh) {
      fail(
        'swift-balance',
        `${rel(filePath)}:${ln} 括号不匹配：遇到 '${closeCh}'，但最近未闭合的是第 ${top.line} 行的 '${top.ch}'`,
      );
      return;
    }
    stack.pop();
  };

  while (i < len) {
    const mode = modeStack[modeStack.length - 1];
    const ch = text[i];

    if (mode.kind === 'code') {
      if (ch === '\n') {
        line += 1;
        i += 1;
        continue;
      }
      // 行注释
      if (ch === '/' && text[i + 1] === '/') {
        i += 2;
        while (i < len && text[i] !== '\n') i += 1;
        continue;
      }
      // 嵌套块注释
      if (ch === '/' && text[i + 1] === '*') {
        let depth = 1;
        const startLine = line;
        i += 2;
        while (i < len && depth > 0) {
          if (text[i] === '\n') {
            line += 1;
            i += 1;
          } else if (text[i] === '/' && text[i + 1] === '*') {
            depth += 1;
            i += 2;
          } else if (text[i] === '*' && text[i + 1] === '/') {
            depth -= 1;
            i += 2;
          } else {
            i += 1;
          }
        }
        if (depth > 0) {
          fail('swift-balance', `${rel(filePath)}:${startLine} 块注释未闭合`);
        }
        continue;
      }
      // 原始字符串 #"..."# 或 #"""..."""#
      if (ch === '#') {
        let h = 0;
        while (text[i + h] === '#') h += 1;
        if (text[i + h] === '"') {
          const isMulti = text[i + h + 1] === '"' && text[i + h + 2] === '"';
          const startLine = line;
          i += h + (isMulti ? 3 : 1);
          modeStack.push({ kind: 'str', hashes: h, multi: isMulti, lit: { text: '', line: startLine } });
          continue;
        }
        i += 1;
        continue;
      }
      // 普通字符串或三引号多行字符串
      if (ch === '"') {
        const isMulti = text[i + 1] === '"' && text[i + 2] === '"';
        const startLine = line;
        i += isMulti ? 3 : 1;
        modeStack.push({ kind: 'str', hashes: 0, multi: isMulti, lit: { text: '', line: startLine } });
        continue;
      }
      // 括号
      if (ch === '(') {
        mode.parenDepth += 1;
        pushBracket('(', line);
      } else if (ch === ')') {
        if (modeStack.length > 1 && mode.parenDepth === 0) {
          // 结束字符串插值 \(...)
          modeStack.pop();
          i += 1;
          continue;
        }
        mode.parenDepth = Math.max(0, mode.parenDepth - 1);
        popBracket('(', ')', line);
      } else if (ch === '{' || ch === '[') {
        pushBracket(ch, line);
      } else if (ch === '}') {
        popBracket('{', '}', line);
      } else if (ch === ']') {
        popBracket('[', ']', line);
      }
      i += 1;
    } else {
      // 字符串内部
      if (ch === '\n') {
        mode.lit.text += '\n';
        line += 1;
        i += 1;
        continue;
      }
      // 转义或插值：需要匹配 mode.hashes 个 '#'
      if (ch === '\\') {
        let hashOk = true;
        for (let k = 1; k <= mode.hashes; k += 1) {
          if (text[i + k] !== '#') {
            hashOk = false;
            break;
          }
        }
        if (hashOk) {
          const next = text[i + 1 + mode.hashes];
          if (next === '(') {
            mode.lit.text += ' ';
            i += 2 + mode.hashes;
            modeStack.push({ kind: 'code', parenDepth: 0 });
            continue;
          }
          if (next !== undefined) {
            mode.lit.text += next === 'n' ? '\n' : next === 't' ? '\t' : next;
            if (next === '\n') line += 1;
            i += 2 + mode.hashes;
            continue;
          }
        }
      }
      // 结束引号
      if (ch === '"') {
        if (mode.multi) {
          if (text[i + 1] === '"' && text[i + 2] === '"') {
            let hashOk = true;
            for (let k = 0; k < mode.hashes; k += 1) {
              if (text[i + 3 + k] !== '#') {
                hashOk = false;
                break;
              }
            }
            if (hashOk) {
              literals.push(mode.lit);
              modeStack.pop();
              i += 3 + mode.hashes;
              continue;
            }
          }
        } else {
          let hashOk = true;
          for (let k = 0; k < mode.hashes; k += 1) {
            if (text[i + 1 + k] !== '#') {
              hashOk = false;
              break;
            }
          }
          if (hashOk) {
            literals.push(mode.lit);
            modeStack.pop();
            i += 1 + mode.hashes;
            continue;
          }
        }
      }
      mode.lit.text += ch;
      i += 1;
    }
  }

  if (modeStack.length !== 1) {
    fail('swift-balance', `${rel(filePath)} 字符串字面量或插值未闭合`);
  }
  if (stack.length > 0) {
    const unclosed = stack[stack.length - 1];
    fail('swift-balance', `${rel(filePath)}:${unclosed.line} 未闭合的 '${unclosed.ch}'（共 ${stack.length} 处）`);
  }
  return { text, literals };
}

// 竞品/外部游戏名禁词规则（不含真实历史专词，如 维多利亚女王 / 钢铁条约 / 十字军东征）
const FORBIDDEN_PATTERNS = [
  { label: '历史时代2/3', regex: /历史时代\s*[23]/g },
  { label: '文明时代', regex: /文明时代/g },
  { label: '架空世界模拟器', regex: /架空(?:世界|地图)模拟器/g },
  { label: '钢铁雄心', regex: /钢铁雄心/g },
  { label: '欧陆风云', regex: /欧陆风云/g },
  { label: '十字军之王', regex: /十字军之王/g },
  { label: '维多利亚2/3', regex: /维多利亚\s*[23]/g },
  { label: 'AoH2/3', regex: /\bAoH[23]\b/gi },
  { label: 'HoI3/4', regex: /\bHoI[34]\b/gi },
  { label: 'EU3/4/5', regex: /\bEU[345]\b/gi },
  { label: 'CK2/3', regex: /\bCK[23]\b/gi },
  { label: 'Vic2/3', regex: /\bVic[23]\b/gi },
  { label: 'FMS', regex: /\bFMS\b/g },
  { label: 'Fantasy Map Simulator', regex: /Fantasy\s*Map\s*Simulator/gi },
  { label: 'Age of History', regex: /Age\s+of\s+History/gi },
  { label: 'Hearts of Iron', regex: /Hearts\s+of\s+Iron/gi },
  { label: 'Europa Universalis', regex: /Europa\s+Universalis/gi },
  { label: 'Crusader Kings', regex: /Crusader\s+Kings/gi },
];

// 旧存档/命令协议内部兼容键（仅整串完全相等时豁免，绝不出现在玩家可见长文案中）
const ALLOWED_EXACT_INTERNAL_KEYS = new Set([
  'hoi4',
  'fms',
  'eu4',
  'vic3',
  'ck3',
  'aoh3',
  'fms-',
  'FMS_BIOMES',
]);

// 更新日志（>= 38.7.0）禁止的内部技术黑话
const JARGON_PATTERNS = [
  { label: '反引号代码标识', regex: /`[^`]+`/g },
  { label: '源码扩展名', regex: /\.(?:swift|metal|mjs|json|lgcp|bin)\b/gi },
  {
    label: '内部工程术语',
    regex: /\b(?:SwiftUI|UIKit|Voronoi|Dijkstra|WorldSoA|MainActor|UserDefaults|Base64|SHA-256|xcodebuild|XcodeGen|LGCP|LGS[12]|LGC[45]|TCP MUX|LGB3|SnapshotVault|Stage [A-Z]\d|M\d-\d\d)\b/g,
  },
];

function checkForbiddenText(location, str, { allowInternalKey = false } = {}) {
  const trimmed = str.trim();
  if (!trimmed) return;
  if (allowInternalKey && ALLOWED_EXACT_INTERNAL_KEYS.has(trimmed)) return;
  // 豁免 URL 路径或协议头
  if (/^https?:\/\//i.test(trimmed)) return;
  // 豁免独立 MapChart 内部格式标识（如纯 ASCII key）
  if (allowInternalKey && /^[a-z0-9_.:/-]+$/.test(trimmed) && !/[A-Z]/.test(trimmed) && trimmed.includes('hoi4')) {
    return;
  }
  for (const rule of FORBIDDEN_PATTERNS) {
    rule.regex.lastIndex = 0;
    const m = rule.regex.exec(str);
    if (m) {
      const preview = trimmed.length > 72 ? `${trimmed.slice(0, 72)}…` : trimmed;
      fail('forbidden-name', `${location} 命中禁词「${rule.label}」(${m[0]}): "${preview}"`);
    }
  }
}

function checkJargonText(location, str) {
  for (const rule of JARGON_PATTERNS) {
    rule.regex.lastIndex = 0;
    const m = rule.regex.exec(str);
    if (m) {
      fail('release-jargon', `${location} 含内部技术词「${rule.label}」(${m[0]})`);
    }
  }
}

// 1. 版本号与更新日志一致性校验
function checkVersionsAndReleaseNotes() {
  const ymlPath = path.join(ROOT, 'ios-native/project.yml');
  const yml = fs.readFileSync(ymlPath, 'utf8');
  const verMatch = /MARKETING_VERSION:\s*"([^"]+)"/.exec(yml);
  const bldMatch = /CURRENT_PROJECT_VERSION:\s*"([^"]+)"/.exec(yml);
  if (!verMatch || !bldMatch) {
    fail('version', 'ios-native/project.yml 缺少 MARKETING_VERSION 或 CURRENT_PROJECT_VERSION');
    return;
  }
  const version = verMatch[1];
  const build = bldMatch[1];
  if (!parseSemver(version)) {
    fail('version', `MARKETING_VERSION "${version}" 不是合法 X.Y.Z 十进制版本号`);
  }
  if (!/^\d+$/.test(build)) {
    fail('version', `CURRENT_PROJECT_VERSION "${build}" 不是正整数`);
  }

  // 检查 project.yml 引用的 Resources 路径存在
  for (const m of yml.matchAll(/^\s*-\s*path:\s*(Resources\/[^\s#]+)/gm)) {
    const resPath = path.join(ROOT, 'ios-native', m[1]);
    if (!fs.existsSync(resPath)) {
      fail('resources', `ios-native/project.yml 引用的资源路径不存在: ${m[1]}`);
    }
  }

  // CHANGELOG.md 顶部标题校验（ios-native-unsigned.yml 依赖 `## {version}`）
  const changelogPath = path.join(ROOT, 'CHANGELOG.md');
  const changelog = fs.readFileSync(changelogPath, 'utf8');
  const sections = changelog.split(/(?=^## )/m).filter((s) => s.startsWith('## '));
  if (sections.length === 0) {
    fail('version', 'CHANGELOG.md 缺少 ## 版本标题');
  } else {
    const topLine = sections[0].split(/\r?\n/, 1)[0];
    if (!topLine.startsWith(`## ${version}`)) {
      fail('version', `CHANGELOG.md 顶部标题 "${topLine}" 与 project.yml 版本 ${version} 不一致`);
    }
    if (!topLine.includes(`build ${build}`)) {
      fail('version', `CHANGELOG.md 顶部标题 "${topLine}" 未标注 build ${build}`);
    }
    // 校验 >= 38.7.0 段落禁词与技术黑话
    const threshold = [38, 7, 0];
    for (const sec of sections) {
      const hm = /^## (\d+\.\d+\.\d+)/.exec(sec);
      if (!hm) continue;
      const sv = parseSemver(hm[1]);
      if (sv && compareSemver(sv, threshold) >= 0) {
        checkForbiddenText(`CHANGELOG.md (v${hm[1]})`, sec);
        checkJargonText(`CHANGELOG.md (v${hm[1]})`, sec);
      }
    }
  }

  // release_notes.json 校验
  const rnPath = path.join(ROOT, 'ios-native/Resources/Catalog/release_notes.json');
  if (!fs.existsSync(rnPath)) {
    fail('release-notes', '缺少 ios-native/Resources/Catalog/release_notes.json');
    return;
  }
  let entries;
  try {
    entries = JSON.parse(fs.readFileSync(rnPath, 'utf8'));
  } catch (err) {
    fail('release-notes', `release_notes.json JSON 解析失败: ${err.message}`);
    return;
  }
  if (!Array.isArray(entries) || entries.length === 0) {
    fail('release-notes', 'release_notes.json 必须是非空数组');
    return;
  }
  stats.releaseNotesCount = entries.length;
  if (entries[0]?.version !== version) {
    fail('version', `release_notes.json 首条版本 "${entries[0]?.version}" 与 project.yml 版本 ${version} 不一致`);
  }
  const seenVersions = new Set();
  const threshold = [38, 7, 0];
  for (let idx = 0; idx < entries.length; idx += 1) {
    const e = entries[idx];
    if (!e || typeof e.version !== 'string' || !e.version.trim()) {
      fail('release-notes', `release_notes.json[${idx}] 缺少合法 version 字段`);
      continue;
    }
    if (!Array.isArray(e.lines) || e.lines.length === 0 || e.lines.some((l) => typeof l !== 'string')) {
      fail('release-notes', `release_notes.json[${idx}] (v${e.version}) lines 必须是非空字符串数组`);
      continue;
    }
    if (seenVersions.has(e.version)) {
      warn('release-notes', `release_notes.json 存在重复版本号 v${e.version}`);
    }
    seenVersions.add(e.version);
    const sv = parseSemver(e.version);
    for (let li = 0; li < e.lines.length; li += 1) {
      const lineText = e.lines[li];
      checkForbiddenText(`release_notes.json v${e.version}[${li}]`, lineText);
      if (sv && compareSemver(sv, threshold) >= 0) {
        checkJargonText(`release_notes.json v${e.version}[${li}]`, lineText);
      }
    }
  }

  // 校验云端发版服务 server.py 与镜像 release_notes.json 同步，防止更新弹窗显示陈年旧版
  const srvPath = path.join(ROOT, 'server-deploy/platform/server.py');
  if (fs.existsSync(srvPath)) {
    const srvText = fs.readFileSync(srvPath, 'utf8');
    const srvVer = /DEFAULT_LATEST_VERSION\s*=\s*"([^"]+)"/.exec(srvText)?.[1];
    const srvBld = /DEFAULT_LATEST_BUILD\s*=\s*(\d+)/.exec(srvText)?.[1];
    if (srvVer && srvVer !== version) {
      fail('version', `server-deploy/platform/server.py DEFAULT_LATEST_VERSION (${srvVer}) 与 project.yml (${version}) 不一致`);
    }
    if (srvBld && srvBld !== build) {
      fail('version', `server-deploy/platform/server.py DEFAULT_LATEST_BUILD (${srvBld}) 与 project.yml (${build}) 不一致`);
    }
  }
  const srvRnPath = path.join(ROOT, 'server-deploy/platform/release_notes.json');
  if (fs.existsSync(srvRnPath) && !fs.readFileSync(rnPath).equals(fs.readFileSync(srvRnPath))) {
    fail('release-notes', 'server-deploy/platform/release_notes.json 与 ios-native/Resources/Catalog/release_notes.json 不一致，请同步');
  }
}

// 2. Swift 源码扫描（括号平衡 + 禁词 + UI 规范）
function checkSwiftSources() {
  const dirs = [
    path.join(ROOT, 'ios-native/App'),
    path.join(ROOT, 'ios-native/Render'),
    path.join(ROOT, 'ios-native/Core/Sources'),
  ];
  const files = dirs.flatMap((d) => walkFiles(d, '.swift'));
  stats.swiftFiles = files.length;

  const rawColorRe = /\bColor\.(black|white|gray|orange|red|blue|green|yellow|purple|pink)\b/g;
  const inlineRgbRe = /\bColor\s*\(\s*(?:red:|hue:|white:)|\bUIColor\s*\(\s*(?:red:|hue:|white:)/g;
  const sysColorRe = /(?:fill|foregroundStyle|foregroundColor|tint|stroke|color|background)\s*\([^)]*\.(black|white|gray|orange|red|blue|green|yellow|purple|pink)\b|:\s*\.(black|white|gray|orange|red|blue|green|yellow|purple|pink)\b/g;
  const smallFrameRe = /\.frame\([^)]*(?:width|height)\s*:\s*([1-3]?\d(?:\.\d+)?)\b/g;
  const detentFractionRe = /\.fraction\(\s*(0\.\d+|1(?:\.0+)?)\s*\)/g;

  for (const f of files) {
    const rp = rel(f);
    const { text, literals } = scanSwiftFile(f);
    stats.stringLiterals += literals.length;

    const isApp = rp.startsWith('ios-native/App/');
    const isThemeFile = rp === 'ios-native/App/AppTheme.swift' || rp === 'ios-native/App/GiltTokens.swift';
    const isBenchOrServer = rp.includes('/LieguojiBench/') || rp.includes('/LieguojiServer/');

    if (!isBenchOrServer) {
      for (const lit of literals) {
        checkForbiddenText(`${rp}:${lit.line}`, lit.text, { allowInternalKey: true });
      }
    }

    if (isApp) {
      // v38.9.4 硬门禁：禁止对 LaunchOverlayHost / LaunchingBackdropView 外层施加 .ignoresSafeArea() 吃掉顶部安全区
      if (rp === 'ios-native/App/LieguojiApp.swift') {
        if (/(?:LaunchOverlayHost|LaunchingBackdropView)\s*\([^)]*\)\s*(?:\.[a-zA-Z0-9_]+\([^)]*\)\s*)*\.ignoresSafeArea\s*\(/m.test(text)) {
          fail('ui-safe-area', `${rp}: 严禁在 LaunchOverlayHost / LaunchingBackdropView 外层调用 .ignoresSafeArea()，否则顶部返回按钮会压入灵动岛/刘海`);
        }
      }
      // v38.9.5 硬门禁：防止旧版无画幅头部的 china / east_asia_japan LGTR v1 错位瓦片重新挂载产生底图重影
      if (rp === 'ios-native/App/HotPackManager.swift') {
        if (!text.includes('excludedV1Regions') || !text.includes('"china"') || !text.includes('"east_asia_japan"')) {
          fail('map-relief-guard', `${rp}: 必须保留 excludedV1Regions 拦截 china / east_asia_japan 旧版 LGTR v1 错位瓦片`);
        }
      }
      // v44.2.6 永久门禁：悬浮镜头栏包含无限宽 Divider2() 时外层必须显式锁宽，防放大夜景页横拉爆屏
      if (rp === 'ios-native/App/MapLensTools.swift') {
        if (text.includes('Divider2(') && !/\.frame\s*\(\s*width\s*:/.test(text)) {
          fail('ui-overlay-width', `${rp}: 包含 Divider2() 的悬浮胶囊必须显式 .frame(width:) 约束宽度，否则放大城镇切换夜景时会被撑成全屏宽`);
        }
      }
      const lines = text.split(/\r?\n/);
      for (let li = 0; li < lines.length; li += 1) {
        const raw = lines[li];
        const codePart = raw.replace(/\/\/.*$/, '');
        if (codePart.includes('.font(.system')) {
          fail('ui-font', `${rp}:${li + 1} 严禁使用 .font(.system(...))，请改用 Theme.* 正楷 Token`);
        }
        if (codePart.includes('.buttonStyle(.plain)')) {
          fail('ui-button-motion', `${rp}:${li + 1} 严禁使用无弹簧触觉的 .buttonStyle(.plain)，请改用 .giltStandard / .giltPrimary / .giltRow / .giltSubtle`);
        }
        // v44.2.6 永久门禁：严禁 .presentationDragIndicator(.visible)（避免与 SheetHeader 撞出双重拖条和裸白灰弹窗）
        if (/\.presentationDragIndicator\s*\(\s*\.visible\s*\)/.test(codePart)) {
          fail('ui-sheet-indicator', `${rp}:${li + 1} 严禁使用 .presentationDragIndicator(.visible)，请统一配合 MemorialPaper() + .presentationDragIndicator(.hidden)`);
        }
        // v44.3.0 永久门禁：全站严禁原生系统灰色 ProgressView，统一改用 InkDotMatrixLoader / InkBusy / BrassPlaybackLine
        if (/\bProgressView\s*\(/.test(codePart)) {
          fail('ui-system-progress', `${rp}:${li + 1} 严禁使用原生系统 ProgressView，请改用 InkDotMatrixLoader / InkBusy / BrassPlaybackLine`);
        }
        // v42.0.5 永久门禁：游戏内严禁任何 iOS 系统级弹窗/菜单（统一使用 PaperDialogs 游戏原生典籍浮窗）
        if (/(?:\.alert\(|\.confirmationDialog\(|\.contextMenu\b|\bUIAlertController\b|\bMenu\s*[{(])/.test(codePart)) {
          fail('ui-system-dialog', `${rp}:${li + 1} 严禁使用 iOS 系统弹窗或系统 Menu，请改用 PaperDialogs (.gameDialog / .gameChoiceDialog / .gameInputDialog / GameMenuButton)`);
        }
        rawColorRe.lastIndex = 0;
        let cm;
        while ((cm = rawColorRe.exec(codePart)) !== null) {
          stats.rawColors.push(`${rp}:${li + 1} (${cm[0]})`);
        }
        if (!isThemeFile) {
          inlineRgbRe.lastIndex = 0;
          while (inlineRgbRe.exec(codePart) !== null) {
            stats.inlineRgbColors.push(`${rp}:${li + 1}`);
          }
          sysColorRe.lastIndex = 0;
          while (sysColorRe.exec(codePart) !== null) {
            stats.standaloneSysColors.push(`${rp}:${li + 1}`);
          }
        }
        detentFractionRe.lastIndex = 0;
        let dm;
        while ((dm = detentFractionRe.exec(codePart)) !== null) {
          if (Number.parseFloat(dm[1]) > 0.89) {
            stats.overDetents.push(`${rp}:${li + 1} (${dm[1]})`);
          }
        }
        smallFrameRe.lastIndex = 0;
        let sm;
        while ((sm = smallFrameRe.exec(codePart)) !== null) {
          stats.smallFrames += 1;
          const val = Number.parseFloat(sm[1]);
          if (val >= 16 && val < 44) {
            stats.smallInteractiveFrames += 1;
          }
        }
      }
    }
  }

  if (stats.rawColors.length > MAX_RAW_COLORS) {
    fail(
      'ui-color',
      `ios-native/App 裸 Color.* 数量 ${stats.rawColors.length} 超出上限 ${MAX_RAW_COLORS}: ${stats.rawColors.join(', ')}`,
    );
  }
  if (stats.inlineRgbColors.length > MAX_INLINE_RGB_COLORS) {
    fail(
      'ui-color-rgb',
      `ios-native/App 内联 Color(red:)/UIColor(red:) 数量 ${stats.inlineRgbColors.length} 超出棘轮上限 ${MAX_INLINE_RGB_COLORS}（请使用 Theme.* 色板）`,
    );
  }
  if (stats.standaloneSysColors.length > MAX_STANDALONE_SYS_COLORS) {
    fail(
      'ui-color-sys',
      `ios-native/App 独立系统色（.gray/.red 等）数量 ${stats.standaloneSysColors.length} 超出棘轮上限 ${MAX_STANDALONE_SYS_COLORS}`,
    );
  }
  if (stats.smallInteractiveFrames > MAX_SMALL_INTERACTIVE_FRAMES) {
    fail(
      'ui-touch',
      `ios-native/App 16–43pt 偏小 frame 数量 ${stats.smallInteractiveFrames} 超出棘轮上限 ${MAX_SMALL_INTERACTIVE_FRAMES}（交互控件热区须 ≥44×44pt）`,
    );
  }
  if (stats.overDetents.length > MAX_OVER_DETENTS) {
    fail(
      'ui-detent',
      `ios-native/App 超高弹窗 detent (>0.89) 数量 ${stats.overDetents.length} 超出棘轮上限 ${MAX_OVER_DETENTS}: ${stats.overDetents.join(', ')}`,
    );
  }
}

// 3. LGCP 内容包完整性 + 玩家可见事件文案禁词校验
function checkContentPacks() {
  const dir = path.join(ROOT, 'ios-native/Resources/ContentPacks');
  const manifestPath = path.join(dir, 'manifest.json');
  if (!fs.existsSync(manifestPath)) {
    fail('lgcp', '缺少 ios-native/Resources/ContentPacks/manifest.json');
    return;
  }
  const spmManifestPath = path.join(ROOT, 'ios-native/Core/Sources/LieguojiCore/Resources/ContentPacks/manifest.json');
  if (!fs.existsSync(spmManifestPath)) {
    fail('lgcp', '缺少 SPM 镜像 ios-native/Core/Sources/LieguojiCore/Resources/ContentPacks/manifest.json');
  } else if (!fs.readFileSync(manifestPath).equals(fs.readFileSync(spmManifestPath))) {
    fail('lgcp', 'App 与 SPM 的 ContentPacks/manifest.json 字节不一致，请同步内容包');
  }
  const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));
  if (manifest.format !== 'LGCP' || manifest.version !== 1 || !Array.isArray(manifest.packs)) {
    fail('lgcp', 'manifest.json 格式或版本号异常');
    return;
  }
  for (const entry of manifest.packs) {
    const packPath = path.join(dir, entry.file);
    if (!fs.existsSync(packPath)) {
      fail('lgcp', `内容包不存在: ${entry.file}`);
      continue;
    }
    const buf = fs.readFileSync(packPath);
    if (typeof entry.bytes === 'number' && buf.length !== entry.bytes) {
      fail('lgcp', `${entry.file} 字节数不匹配: actual=${buf.length}, manifest=${entry.bytes}`);
      continue;
    }
    let decoded;
    try {
      decoded = decodeLGCP(buf);
    } catch (err) {
      fail('lgcp', `${entry.file} 解码/校验失败: ${err.message}`);
      continue;
    }
    const storedSha = buf.subarray(buf.length - 32).toString('hex');
    if (entry.sha256 && storedSha !== entry.sha256) {
      fail('lgcp', `${entry.file} SHA-256 与 manifest.json 不一致`);
    }
    if (decoded.kind !== entry.kind) {
      fail('lgcp', `${entry.file} kind 不匹配: actual=${decoded.kind}, manifest=${entry.kind}`);
    }
    if (decoded.kind === 'events') {
      const core = decoded.payload?.coreEvents ?? [];
      const v23 = decoded.payload?.v23Events ?? [];
      if (typeof entry.coreEventCount === 'number' && core.length !== entry.coreEventCount) {
        fail('lgcp', `${entry.file} coreEventCount 不匹配: actual=${core.length}, manifest=${entry.coreEventCount}`);
      }
      if (typeof entry.v23EventCount === 'number' && v23.length !== entry.v23EventCount) {
        fail('lgcp', `${entry.file} v23EventCount 不匹配: actual=${v23.length}, manifest=${entry.v23EventCount}`);
      }
      const eventArtDir = path.join(ROOT, 'ios-native/Resources/EventArt');
      for (const ev of [...core, ...v23]) {
        const eid = ev.id ?? 'unknown';
        if (typeof ev.illustration === 'string' && ev.illustration.length > 0) {
          const artPath = path.join(eventArtDir, `${ev.illustration}.jpg`);
          if (!fs.existsSync(artPath)) {
            fail('event-art', `${entry.file}:${eid} 引用了未打包的事件配图: EventArt/${ev.illustration}.jpg`);
          }
        }
        if (typeof ev.title === 'string') checkForbiddenText(`${entry.file}:${eid}.title`, ev.title);
        if (typeof ev.description === 'string') checkForbiddenText(`${entry.file}:${eid}.description`, ev.description);
        if (typeof ev.summary === 'string') checkForbiddenText(`${entry.file}:${eid}.summary`, ev.summary);
        for (const ch of ev.choices ?? []) {
          if (typeof ch.title === 'string') checkForbiddenText(`${entry.file}:${eid}.choice`, ch.title);
          if (typeof ch.subtitle === 'string') checkForbiddenText(`${entry.file}:${eid}.choice`, ch.subtitle);
        }
      }
    } else if (decoded.kind === 'roster') {
      const scenarios = decoded.payload?.scenarios;
      const count = Array.isArray(scenarios)
        ? scenarios.length
        : scenarios && typeof scenarios === 'object'
          ? Object.keys(scenarios).length
          : 0;
      if (typeof entry.scenarioCount === 'number' && count !== entry.scenarioCount) {
        fail('lgcp', `${entry.file} scenarioCount 不匹配: actual=${count}, manifest=${entry.scenarioCount}`);
      }
      if (typeof entry.nationCount === 'number' && scenarios && typeof scenarios === 'object' && !Array.isArray(scenarios)) {
        const totalNations = Object.values(scenarios).reduce(
          (sum, sc) => sum + (sc && typeof sc === 'object' ? Object.keys(sc).length : 0),
          0,
        );
        if (totalNations !== entry.nationCount) {
          fail('lgcp', `${entry.file} nationCount 不匹配: actual=${totalNations}, manifest=${entry.nationCount}`);
        }
      }
    }
    stats.packsChecked += 1;
  }
}

checkVersionsAndReleaseNotes();
checkSwiftSources();
checkContentPacks();

console.log(
  `[quality-gates] swift=${stats.swiftFiles} literals=${stats.stringLiterals} notes=${stats.releaseNotesCount} packs=${stats.packsChecked} rawColors=${stats.rawColors.length}/${MAX_RAW_COLORS} inlineRgb=${stats.inlineRgbColors.length}/${MAX_INLINE_RGB_COLORS} sysColors=${stats.standaloneSysColors.length}/${MAX_STANDALONE_SYS_COLORS} smallInteract=${stats.smallInteractiveFrames}/${MAX_SMALL_INTERACTIVE_FRAMES} overDetents=${stats.overDetents.length}/${MAX_OVER_DETENTS}`,
);
if (warnings.length > 0) {
  console.warn(`WARNINGS (${warnings.length}):`);
  for (const w of warnings) console.warn(`  - ${w}`);
}
if (errors.length > 0) {
  console.error(`FAILED (${errors.length}):`);
  for (const e of errors) console.error(`  - ${e}`);
  process.exit(1);
}
console.log('[quality-gates] ALL CHECKS PASSED');
