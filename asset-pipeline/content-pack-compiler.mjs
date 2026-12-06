#!/usr/bin/env node
/**
 * 《列国纪》离线内容包编译器（LGCP v1，零外部依赖）
 * - 将硬编码在 Swift 源码中的庞大历史事件目录与历史人物名录无损提取并编译为紧凑、自带 FIPS 180-4 SHA-256 完整性摘要的 `.lgcp` 二进制包；
 * - 与纯 Swift `ContentPackRuntime` 逐字节互通，同时作为官方内容包与玩家自制 Mod 包的统一格式标准。
 *
 * LGCP v1 二进制布局（小端序）：
 * [0..3]    magic           = "LGCP"
 * [4..5]    version         = uint16 (1)
 * [6..7]    flags           = uint16 (bit0=0: UTF-8 JSON; bit0=1: LGLZ 压缩帧)
 * [8..11]   kindLen         = uint32
 * [12..15]  packIdLen       = uint32
 * [16..19]  payloadLen      = uint32
 * [20..23]  uncompressedLen = uint32
 * [...]     kindBytes (UTF-8)
 * [...]     packIdBytes (UTF-8)
 * [...]     payloadBytes
 * [end-32..end-1] sha256    = 32 字节 SHA-256（覆盖 [0 ..< end-32] 全部字节）
 */

import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const LGCP_MAGIC = Buffer.from('LGCP', 'ascii');
export const LGCP_VERSION = 1;

/**
 * 编码 LGCP v1 二进制内容包并附加尾部 32 字节 SHA-256 校验摘要。
 * @param {{ kind: string, packId: string, payloadObject: unknown, version?: number }} opts
 * @returns {{ buffer: Buffer, sha256: string, payloadBytes: number }}
 */
export function encodeLGCP({ kind, packId, payloadObject, version = LGCP_VERSION }) {
  if (!kind || typeof kind !== 'string') throw new Error('LGCP kind 不能为空');
  if (!packId || typeof packId !== 'string') throw new Error('LGCP packId 不能为空');
  const kindBuf = Buffer.from(kind, 'utf8');
  const idBuf = Buffer.from(packId, 'utf8');
  const payloadBuf = Buffer.from(JSON.stringify(payloadObject), 'utf8');

  const header = Buffer.alloc(24);
  LGCP_MAGIC.copy(header, 0);
  header.writeUInt16LE(version, 4);
  header.writeUInt16LE(0, 6); // flags = 0 (compact UTF-8 JSON)
  header.writeUInt32LE(kindBuf.length, 8);
  header.writeUInt32LE(idBuf.length, 12);
  header.writeUInt32LE(payloadBuf.length, 16);
  header.writeUInt32LE(payloadBuf.length, 20);

  const body = Buffer.concat([header, kindBuf, idBuf, payloadBuf]);
  const digest = crypto.createHash('sha256').update(body).digest();
  const full = Buffer.concat([body, digest]);
  return {
    buffer: full,
    sha256: digest.toString('hex'),
    payloadBytes: payloadBuf.length,
  };
}

/**
 * 解码并严格校对 LGCP v1 二进制内容包（魔数、版本、边界与 32 字节 SHA-256）。
 * @param {Buffer} buf
 */
export function decodeLGCP(buf) {
  if (!Buffer.isBuffer(buf) || buf.length < 24 + 32) {
    throw new Error('LGCP 文件长度不足');
  }
  if (!buf.subarray(0, 4).equals(LGCP_MAGIC)) {
    throw new Error('LGCP 魔数不匹配');
  }
  const version = buf.readUInt16LE(4);
  if (version !== LGCP_VERSION) {
    throw new Error(`不支持的 LGCP 版本: ${version}`);
  }
  const flags = buf.readUInt16LE(6);
  const kindLen = buf.readUInt32LE(8);
  const idLen = buf.readUInt32LE(12);
  const payloadLen = buf.readUInt32LE(16);
  const uncompressedLen = buf.readUInt32LE(20);

  const expectedTotal = 24 + kindLen + idLen + payloadLen + 32;
  if (buf.length !== expectedTotal) {
    throw new Error(`LGCP 字节长度校验失败: actual=${buf.length}, expected=${expectedTotal}`);
  }

  const body = buf.subarray(0, buf.length - 32);
  const storedSha = buf.subarray(buf.length - 32);
  const actualSha = crypto.createHash('sha256').update(body).digest();
  if (!storedSha.equals(actualSha)) {
    throw new Error('LGCP SHA-256 完整性校验失败（文件已损坏或被篡改）');
  }

  let off = 24;
  const kind = buf.subarray(off, off + kindLen).toString('utf8');
  off += kindLen;
  const packId = buf.subarray(off, off + idLen).toString('utf8');
  off += idLen;
  const payloadRaw = buf.subarray(off, off + payloadLen);
  if ((flags & 1) !== 0) {
    throw new Error('Node 解码器当前仅解析未压缩 LGCP JSON 帧');
  }
  const payload = JSON.parse(payloadRaw.toString('utf8'));
  return {
    version,
    flags,
    kind,
    packId,
    uncompressedLen,
    sha256: actualSha.toString('hex'),
    payload,
  };
}

// ---------------------------------------------------------------------------
// 通用 Swift 静态构造词法与递归下降解析器（100% 无损提取 EventSpec 与 HistoricalRoster）
// ---------------------------------------------------------------------------

/**
 * 将 Swift 源码切分为精确词法单元（跳过注释与空白，完整解码双引号转义串）。
 * @param {string} src
 */
export function tokenizeSwift(src) {
  const tokens = [];
  let i = 0;
  const n = src.length;
  while (i < n) {
    const ch = src[i];
    if (ch === ' ' || ch === '\t' || ch === '\r' || ch === '\n') {
      i++;
      continue;
    }
    if (ch === '/' && src[i + 1] === '/') {
      i += 2;
      while (i < n && src[i] !== '\n') i++;
      continue;
    }
    if (ch === '/' && src[i + 1] === '*') {
      i += 2;
      while (i < n && !(src[i] === '*' && src[i + 1] === '/')) i++;
      i += 2;
      continue;
    }
    if (ch === '"') {
      i++;
      let s = '';
      while (i < n && src[i] !== '"') {
        if (src[i] === '\\') {
          i++;
          const esc = src[i++];
          if (esc === 'n') s += '\n';
          else if (esc === 'r') s += '\r';
          else if (esc === 't') s += '\t';
          else if (esc === '"') s += '"';
          else if (esc === '\\') s += '\\';
          else if (esc === 'u' && src[i] === '{') {
            i++;
            let hex = '';
            while (i < n && src[i] !== '}') hex += src[i++];
            i++;
            s += String.fromCodePoint(parseInt(hex, 16));
          } else {
            s += esc;
          }
        } else {
          s += src[i++];
        }
      }
      if (src[i] !== '"') throw new Error('未闭合的 Swift 字符串字面量');
      i++;
      tokens.push({ t: 'str', v: s });
      continue;
    }
    if ((ch === '-' && /[0-9]/.test(src[i + 1] ?? '')) || /[0-9]/.test(ch)) {
      let start = i;
      if (ch === '-') i++;
      while (i < n && /[0-9_.]/.test(src[i])) i++;
      const raw = src.slice(start, i).replace(/_/g, '');
      const num = Number(raw);
      if (!Number.isFinite(num)) throw new Error(`非法数字字面量: ${raw}`);
      tokens.push({ t: 'num', v: num });
      continue;
    }
    if (/[A-Za-z_]/.test(ch)) {
      let start = i;
      while (i < n && /[A-Za-z0-9_]/.test(src[i])) i++;
      tokens.push({ t: 'id', v: src.slice(start, i) });
      continue;
    }
    if ('()[]{},.:'.includes(ch)) {
      tokens.push({ t: 'p', v: ch });
      i++;
      continue;
    }
    // 其它运算符仅在静态数据外出现，作为单字符符号略过
    tokens.push({ t: 'op', v: ch });
    i++;
  }
  return tokens;
}

class SwiftParser {
  constructor(tokens, pos = 0) {
    this.tokens = tokens;
    this.pos = pos;
  }
  peek(offset = 0) {
    return this.tokens[this.pos + offset];
  }
  next() {
    return this.tokens[this.pos++];
  }
  expectP(v) {
    const tok = this.next();
    if (!tok || tok.t !== 'p' || tok.v !== v) {
      throw new Error(`语法不匹配: 期望 '${v}', 实际 ${JSON.stringify(tok)} @${this.pos}`);
    }
  }
  parseValue() {
    const tok = this.peek();
    if (!tok) throw new Error('意外到达文件末尾');
    if (tok.t === 'str') {
      this.next();
      return tok.v;
    }
    if (tok.t === 'num') {
      this.next();
      return tok.v;
    }
    if (tok.t === 'id') {
      if (tok.v === 'true') { this.next(); return true; }
      if (tok.v === 'false') { this.next(); return false; }
      if (tok.v === 'nil') { this.next(); return null; }
      // 可能是命名构造如 Choice(...), HistoricalEvents.Choice(...), EventSpec(...), p(...), f(...), pt(...), pw(...), fr(...), n(...)
      let name = this.next().v;
      while (this.peek()?.t === 'p' && this.peek().v === '.' && this.peek(1)?.t === 'id') {
        this.next();
        name += '.' + this.next().v;
      }
      if (this.peek()?.t === 'p' && this.peek().v === '(') {
        const args = this.parseArgList();
        return { __call: name, args };
      }
      return { __ident: name };
    }
    if (tok.t === 'p' && tok.v === '.') {
      this.next();
      const member = this.next();
      if (!member || member.t !== 'id') throw new Error(`期望枚举成员名 @${this.pos}`);
      if (this.peek()?.t === 'p' && this.peek().v === '(') {
        const args = this.parseArgList();
        return { __enum: member.v, args };
      }
      return { __enum: member.v, args: [] };
    }
    if (tok.t === 'p' && tok.v === '[') {
      this.next();
      const arr = [];
      while (this.peek() && !(this.peek().t === 'p' && this.peek().v === ']')) {
        arr.push(this.parseValue());
        if (this.peek()?.t === 'p' && this.peek().v === ',') this.next();
      }
      this.expectP(']');
      return arr;
    }
    if (tok.t === 'p' && tok.v === '(') {
      // 元组如 ("germany", "france")
      this.next();
      const tup = [];
      while (this.peek() && !(this.peek().t === 'p' && this.peek().v === ')')) {
        tup.push(this.parseValue());
        if (this.peek()?.t === 'p' && this.peek().v === ',') this.next();
      }
      this.expectP(')');
      return { __tuple: tup };
    }
    throw new Error(`无法解析值词元: ${JSON.stringify(tok)} @${this.pos}`);
  }
  parseArgList() {
    this.expectP('(');
    const args = [];
    while (this.peek() && !(this.peek().t === 'p' && this.peek().v === ')')) {
      let label = null;
      if (this.peek()?.t === 'id' && this.peek(1)?.t === 'p' && this.peek(1).v === ':') {
        label = this.next().v;
        this.next(); // ':'
      }
      const value = this.parseValue();
      args.push({ label, value });
      if (this.peek()?.t === 'p' && this.peek().v === ',') this.next();
    }
    this.expectP(')');
    return args;
  }
}

function argsToMap(args) {
  const named = {};
  const positional = [];
  for (const a of args) {
    if (a.label) named[a.label] = a.value;
    else positional.push(a.value);
  }
  return { named, positional };
}

function convertConditionNode(ast) {
  if (!ast || typeof ast !== 'object' || !ast.__enum) {
    throw new Error(`非法 EventCondition AST: ${JSON.stringify(ast)}`);
  }
  const t = ast.__enum;
  const { named, positional } = argsToMap(ast.args);
  switch (t) {
    case 'controlsCity':
      return {
        type: 'controlsCity',
        specId: named.specId ?? positional[0],
        keywords: named.keywords ?? positional[1],
        minMatches: named.minMatches ?? positional[2] ?? 1,
      };
    case 'occupiedRatio':
      return {
        type: 'occupiedRatio',
        specId: named.attackerSpec ?? positional[0],
        otherSpecId: named.victimSpec ?? positional[1],
        minRatio: named.minRatio ?? positional[2],
      };
    case 'armyNearCity':
      return {
        type: 'armyNearCity',
        specId: named.specId ?? positional[0],
        keywords: named.keywords ?? positional[1],
        maxHops: named.maxHops ?? positional[2] ?? 2,
      };
    case 'provinceCountAtLeast':
      return {
        type: 'provinceCountAtLeast',
        specId: named.specId ?? positional[0],
        count: named.minCount ?? positional[1],
      };
    case 'provinceCountAtMost':
      return {
        type: 'provinceCountAtMost',
        specId: named.specId ?? positional[0],
        count: named.maxCount ?? positional[1],
      };
    case 'atWar':
      return { type: 'atWar', specId: positional[0], otherSpecId: positional[1] };
    case 'atPeace':
      return { type: 'atPeace', specId: positional[0], otherSpecId: positional[1] };
    case 'eventFired':
      return { type: 'eventFired', eventId: positional[0] };
    case 'eventNotFired':
      return { type: 'eventNotFired', eventId: positional[0] };
    case 'nationAlive':
      return { type: 'nationAlive', specId: positional[0] };
    case 'nationDead':
      return { type: 'nationDead', specId: positional[0] };
    case 'minWarExhaustion':
      return {
        type: 'minWarExhaustion',
        specId: named.specId ?? positional[0],
        threshold: named.threshold ?? positional[1],
      };
    case 'seasonMonths':
      return { type: 'seasonMonths', months: positional[0] };
    case 'anyOf':
      return { type: 'anyOf', children: (positional[0] ?? []).map(convertConditionNode) };
    case 'allOf':
      return { type: 'allOf', children: (positional[0] ?? []).map(convertConditionNode) };
    default:
      throw new Error(`未知 EventCondition 分支: .${t}`);
  }
}

function convertChoice(ast) {
  if (!ast || typeof ast !== 'object' || !ast.__call || !ast.__call.endsWith('Choice')) {
    throw new Error(`非法 Choice AST: ${JSON.stringify(ast)}`);
  }
  const { named } = argsToMap(ast.args);
  return {
    title: named.title,
    subtitle: named.subtitle,
    isHistorical: Boolean(named.isHistorical),
    effectCode: named.effectCode,
  };
}

/**
 * 从单个 `HistoricalEventsCatalog*.swift` 文件中提取全部 `EventSpec(...)` 构造并转为 `ExternalEventRule` JSON 对象数组。
 * @param {string} src
 */
export function extractEventsFromSwiftSource(src) {
  const tokens = tokenizeSwift(src);
  const events = [];
  for (let i = 0; i < tokens.length; i++) {
    const tok = tokens[i];
    if (tok.t === 'id' && tok.v === 'EventSpec' && tokens[i + 1]?.t === 'p' && tokens[i + 1].v === '(') {
      // 跳过 enrichSituationEvents 内部的变量重构调用 `return EventSpec(id: ev.id, ...)`
      const nextNamedVal = tokens[i + 4];
      if (nextNamedVal && nextNamedVal.t === 'id' && nextNamedVal.v === 'ev') {
        continue;
      }
      const parser = new SwiftParser(tokens, i + 1);
      const args = parser.parseArgList();
      const { named } = argsToMap(args);
      if (typeof named.id !== 'string') {
        throw new Error(`EventSpec 缺少字符串 id @token ${i}`);
      }
      const ev = {
        id: named.id,
        scenarioIds: named.scenarioIds,
        triggerYear: named.triggerYear,
        triggerMonth: named.triggerMonth,
        minDay: named.minDay,
        title: named.title,
        headline: named.headline,
        dateLabel: named.dateLabel,
        body: named.body,
        effectSummary: named.effectSummary,
        illustration: named.illustration,
        actorSpecId: named.actorSpecId,
        targetSpecId: named.targetSpecId ?? null,
        choices: (named.choices ?? []).map(convertChoice),
      };
      if (named.requiresEvent != null) ev.requiresEvent = named.requiresEvent;
      if (named.forbidsEvent != null) ev.forbidsEvent = named.forbidsEvent;
      if (named.requireAtWar != null) ev.requireAtWar = named.requireAtWar.__tuple;
      if (named.requireAtPeace != null) ev.requireAtPeace = named.requireAtPeace.__tuple;
      if (named.minPowerRatio != null) ev.minPowerRatio = named.minPowerRatio;
      if (named.maxTargetControlRatio != null) ev.maxTargetControlRatio = named.maxTargetControlRatio;
      if (Array.isArray(named.conditions) && named.conditions.length > 0) {
        ev.conditions = named.conditions.map(convertConditionNode);
      }
      if (Array.isArray(named.obsoleteIf) && named.obsoleteIf.length > 0) {
        ev.obsoleteIf = named.obsoleteIf.map(convertConditionNode);
      }
      if (named.maxYear != null) ev.maxYear = named.maxYear;
      if (named.allowDeadTarget === true) ev.allowDeadTarget = true;
      events.push(ev);
      i = parser.pos - 1;
    }
  }
  return events;
}

// ---------------------------------------------------------------------------
// HistoricalRoster.swift 100% 无损提取器（含 ww2Eve1936 衍生覆写逻辑）
// ---------------------------------------------------------------------------

function evalPersonCall(ast) {
  if (!ast || ast.__call !== 'p') throw new Error(`期望 p(...) 构造: ${JSON.stringify(ast)}`);
  const { named, positional } = argsToMap(ast.args);
  return {
    name: positional[0],
    surname: positional[1],
    given: positional[2],
    title: positional[3],
    age: positional[4],
    gender: named.gender ?? 0,
    military: positional[5],
    administrative: positional[6],
    diplomatic: positional[7],
    charisma: positional[8],
    traits: positional[9],
    role: positional[10],
    relationNote: positional[11],
  };
}

function evalFamilyCall(ast) {
  if (!ast || ast.__call !== 'f') throw new Error(`期望 f(...) 构造: ${JSON.stringify(ast)}`);
  const { named, positional } = argsToMap(ast.args);
  return {
    surname: positional[0],
    label: positional[1],
    influence: positional[2],
    relationToRuler: positional[3] ?? 50,
    isRuling: Boolean(named.ruling ?? false),
  };
}

function evalPartyCall(ast) {
  if (!ast || ast.__call !== 'pt') throw new Error(`期望 pt(...) 构造: ${JSON.stringify(ast)}`);
  const { positional } = argsToMap(ast.args);
  return { name: positional[0], seats: positional[1] };
}

function evalFamilyRelCall(ast) {
  if (!ast || ast.__call !== 'fr') throw new Error(`期望 fr(...) 构造: ${JSON.stringify(ast)}`);
  const { positional } = argsToMap(ast.args);
  return { surnameA: positional[0], surnameB: positional[1], relation: positional[2] };
}

function evalPowerCall(ast) {
  if (!ast || ast.__call !== 'pw') throw new Error(`期望 pw(...) 构造: ${JSON.stringify(ast)}`);
  const { named } = argsToMap(ast.args);
  const out = {
    industryIndex: named.ind,
    manpowerScale: named.mp,
    techMil: named.mil,
    techEco: named.eco,
    techSta: named.sta,
    techNav: named.nav,
    fleetCount: named.fleets ?? 0,
    shipsPerFleet: named.ships ?? 4,
    navalPowerBonus: named.navBonus ?? 0.0,
    stateTraits: named.traits ?? [],
    isLifetimeRuler: named.lifetime ?? true,
    termYears: named.term ?? 4,
    startingNukes: named.nukes ?? 0,
    nuclearProgress: named.nucProg ?? 0.0,
    startingReactors: named.reactors ?? 0,
    warSupport: named.warSupport ?? 58.0,
  };
  if (named.startArmies != null) out.startingArmies = named.startArmies;
  if (named.maxArmies != null) out.maxArmies = named.maxArmies;
  return out;
}

function evalNationRosterCall(ast) {
  if (!ast || ast.__call !== 'n') throw new Error(`期望 n(...) 构造: ${JSON.stringify(ast)}`);
  const { named, positional } = argsToMap(ast.args);
  const out = {
    nationIndex: positional[0],
    founder: evalPersonCall(named.founder),
    successors: (named.successors ?? []).map(evalPersonCall),
    notables: (named.notables ?? []).map(evalPersonCall),
    families: (named.families ?? []).map(evalFamilyCall),
    parties: (named.parties ?? []).map(evalPartyCall),
    power: evalPowerCall(named.power),
    familyRelations: (named.familyRelations ?? []).map(evalFamilyRelCall),
  };
  if (named.fixedEraName != null) out.fixedEraName = named.fixedEraName;
  return out;
}

function swiftRoundToNearestOrAway(x) {
  return x >= 0 ? Math.floor(x + 0.5) : -Math.floor(-x + 0.5);
}

/**
 * 从 `HistoricalRoster.swift` 提取全部 12 部官方历史剧本名录（完全等价，包括 `ww2_eve_1936` 28 国衍生覆写）。
 * @param {string} src
 */
export function extractRostersFromSwiftSource(src) {
  const propToScenario = [
    ['zhanguo260bce', 'zhanguo_260bce'],
    ['sanguo208', 'sanguo_208'],
    ['tang755', 'tang_755'],
    ['songJin1142', 'song_jin_1142'],
    ['sengoku1560', 'sengoku_1560'],
    ['napoleon1812', 'napoleon_1812'],
    ['ww1_1914', 'ww1_1914'],
    ['china1931', 'china_1931'],
    ['ww2Eve1936', 'ww2_eve_1936'],
    ['ww2Europe1939', 'ww2_europe_1939'],
    ['ww2Asia1941', 'ww2_asia_1941'],
    ['coldwar1950', 'coldwar_1950'],
  ];

  // 按 `private static let <propName>: [HistoricalNationRoster]` 切片各剧本区段
  const sections = [];
  for (const [prop, scId] of propToScenario) {
    const marker = `private static let ${prop}: [HistoricalNationRoster]`;
    const idx = src.indexOf(marker);
    if (idx < 0) throw new Error(`在 HistoricalRoster.swift 中未找到 ${marker}`);
    sections.push({ prop, scId, idx });
  }
  sections.sort((a, b) => a.idx - b.idx);

  const rawSlices = {};
  for (let s = 0; s < sections.length; s++) {
    const start = sections[s].idx;
    const end = s + 1 < sections.length ? sections[s + 1].idx : src.length;
    rawSlices[sections[s].prop] = src.slice(start, end);
  }

  function extractNationListFromSlice(sliceText) {
    const tokens = tokenizeSwift(sliceText);
    const out = [];
    for (let i = 0; i < tokens.length; i++) {
      const tok = tokens[i];
      if (tok.t === 'id' && tok.v === 'n' && tokens[i + 1]?.t === 'p' && tokens[i + 1].v === '(' && tokens[i + 2]?.t === 'num') {
        const parser = new SwiftParser(tokens, i);
        const call = parser.parseValue();
        out.push(evalNationRosterCall(call));
        i = parser.pos - 1;
      }
    }
    return out;
  }

  const rosters = {};
  for (const [prop, scId] of propToScenario) {
    if (prop === 'ww2Eve1936') continue;
    rosters[scId] = extractNationListFromSlice(rawSlices[prop]);
  }

  // 精确重构 ww2_eve_1936（复用 ww2_europe_1939 基座 + 1936 真实领袖/党派/奥地利23/捷克斯洛伐克24覆写）
  const base1939 = rosters.ww2_europe_1939;
  const slice1936 = rawSlices.ww2Eve1936;
  const tokens1936 = tokenizeSwift(slice1936);

  // 从 ww2Eve1936 代码段提取 2/3/6/15/23/24 的精确字面量，杜绝手抄漂移
  function extractLiteralAfter(anchor, kind) {
    const pos = slice1936.indexOf(anchor);
    if (pos < 0) throw new Error(`ww2Eve1936 未找到锚点: ${anchor}`);
    const sub = slice1936.slice(pos + anchor.length);
    const tks = tokenizeSwift(sub);
    const p = new SwiftParser(tks, 0);
    const val = p.parseValue();
    if (kind === 'person') return evalPersonCall(val);
    if (kind === 'persons') return val.map(evalPersonCall);
    if (kind === 'families') return val.map(evalFamilyCall);
    if (kind === 'parties') return val.map(evalPartyCall);
    if (kind === 'rels') return val.map(evalFamilyRelCall);
    if (kind === 'nation') return evalNationRosterCall(val);
    throw new Error(`未知提取类型: ${kind}`);
  }

  const list1936 = base1939.map((item) => {
    const copy = structuredClone(item);
    if (item.nationIndex >= 24) copy.nationIndex = item.nationIndex + 1;
    if (copy.power.startingArmies != null) {
      copy.power.startingArmies = Math.max(1, swiftRoundToNearestOrAway(copy.power.startingArmies * 0.74));
    }
    return copy;
  });

  const findByIdx = (id) => list1936.find((x) => x.nationIndex === id);
  const ger = findByIdx(0);
  if (ger) { ger.power.startingArmies = 15; ger.power.maxArmies = 34; }
  const ussr = findByIdx(1);
  if (ussr) { ussr.power.startingArmies = 15; ussr.power.maxArmies = 36; }
  const uk = findByIdx(2);
  if (uk) {
    uk.notables = extractLiteralAfter('list[idx].notables = ', 'persons');
  }
  const fra = findByIdx(3);
  if (fra) {
    const fraStart = slice1936.indexOf('$0.nationIndex == 3');
    const fraSub = slice1936.slice(fraStart);
    const pFounder = fraSub.indexOf('list[idx].founder = ');
    const pParties = fraSub.indexOf('list[idx].parties = ');
    fra.founder = evalPersonCall(new SwiftParser(tokenizeSwift(fraSub.slice(pFounder + 'list[idx].founder = '.length)), 0).parseValue());
    fra.parties = new SwiftParser(tokenizeSwift(fraSub.slice(pParties + 'list[idx].parties = '.length)), 0).parseValue().map(evalPartyCall);
    fra.power.startingArmies = 10;
  }
  const esp = findByIdx(6);
  if (esp) {
    const espStart = slice1936.indexOf('$0.nationIndex == 6');
    const espSub = slice1936.slice(espStart);
    const pull = (anchor, kind) => {
      const p0 = espSub.indexOf(anchor);
      if (p0 < 0) throw new Error(`ww2Eve1936 西班牙锚点缺失: ${anchor}`);
      const tks = tokenizeSwift(espSub.slice(p0 + anchor.length));
      const val = new SwiftParser(tks, 0).parseValue();
      if (kind === 'person') return evalPersonCall(val);
      if (kind === 'persons') return val.map(evalPersonCall);
      if (kind === 'families') return val.map(evalFamilyCall);
      if (kind === 'parties') return val.map(evalPartyCall);
      if (kind === 'rels') return val.map(evalFamilyRelCall);
      throw new Error(kind);
    };
    esp.founder = pull('list[idx].founder = ', 'person');
    esp.successors = pull('list[idx].successors = ', 'persons');
    esp.notables = pull('list[idx].notables = ', 'persons');
    esp.families = pull('list[idx].families = ', 'families');
    esp.parties = pull('list[idx].parties = ', 'parties');
    esp.familyRelations = pull('list[idx].familyRelations = ', 'rels');
  }
  const tur = findByIdx(15);
  if (tur) {
    const turStart = slice1936.indexOf('$0.nationIndex == 15');
    const turSub = slice1936.slice(turStart);
    const p0 = turSub.indexOf('list[idx].founder = ');
    tur.founder = evalPersonCall(new SwiftParser(tokenizeSwift(turSub.slice(p0 + 'list[idx].founder = '.length)), 0).parseValue());
  }
  // 替换 23 奥地利、插入 24 捷克斯洛伐克
  const without23 = list1936.filter((x) => x.nationIndex !== 23);
  const appended1936 = [];
  for (let i = 0; i < tokens1936.length; i++) {
    if (tokens1936[i].t === 'id' && tokens1936[i].v === 'n' && tokens1936[i + 1]?.t === 'p' && tokens1936[i + 1].v === '(' && tokens1936[i + 2]?.t === 'num') {
      const parser = new SwiftParser(tokens1936, i);
      appended1936.push(evalNationRosterCall(parser.parseValue()));
      i = parser.pos - 1;
    }
  }
  for (const extra of appended1936) without23.push(extra);
  without23.sort((a, b) => a.nationIndex - b.nationIndex);
  rosters.ww2_eve_1936 = without23;

  return rosters;
}

// ---------------------------------------------------------------------------
// CLI：从当前仓库源码一键编译官方 `.lgcp` 内容包并写入双资源目录
// ---------------------------------------------------------------------------

export function compileOfficialContentPacks(repoRoot) {
  const coreContentDir = path.join(repoRoot, 'ios-native', 'Core', 'Sources', 'LieguojiCore', '07_ContentRuntime');
  const outDirs = [
    path.join(repoRoot, 'ios-native', 'Core', 'Sources', 'LieguojiCore', 'Resources', 'ContentPacks'),
    path.join(repoRoot, 'ios-native', 'Resources', 'ContentPacks'),
  ];
  for (const d of outDirs) fs.mkdirSync(d, { recursive: true });

  // 1. 编译历史事件包（核心 + V171 + V175 + V176 + V181 + V23 全部 6 个目录文件）
  const coreEventFiles = [
    'HistoricalEventsCatalog.swift',
    'HistoricalEventsCatalogV171.swift',
    'HistoricalEventsCatalogV175.swift',
    'HistoricalEventsCatalogV176.swift',
    'HistoricalEventsCatalogV181.swift',
  ];
  const coreEvents = [];
  for (const fname of coreEventFiles) {
    const raw = fs.readFileSync(path.join(coreContentDir, fname), 'utf8');
    const extracted = extractEventsFromSwiftSource(raw);
    coreEvents.push(...extracted);
  }
  const v23Raw = fs.readFileSync(path.join(coreContentDir, 'HistoricalEventsCatalogV23.swift'), 'utf8');
  const v23Events = extractEventsFromSwiftSource(v23Raw);

  const eventsPack = encodeLGCP({
    kind: 'events',
    packId: 'official_events_v1',
    payloadObject: {
      packVersion: 1,
      packId: 'official_events_v1',
      coreEvents,
      v23Events,
    },
  });

  // 2. 编译历史人物与国力名录包（12 部官方剧本完整名录）
  const rosterRaw = fs.readFileSync(path.join(coreContentDir, 'HistoricalRoster.swift'), 'utf8');
  const scenariosRosters = extractRostersFromSwiftSource(rosterRaw);
  const rosterPack = encodeLGCP({
    kind: 'roster',
    packId: 'official_roster_v1',
    payloadObject: {
      packVersion: 1,
      packId: 'official_roster_v1',
      scenarios: scenariosRosters,
    },
  });

  // 自检往返解码
  const chkEv = decodeLGCP(eventsPack.buffer);
  const chkRs = decodeLGCP(rosterPack.buffer);
  if (chkEv.payload.coreEvents.length !== coreEvents.length || chkEv.payload.v23Events.length !== v23Events.length) {
    throw new Error('事件包往返解码校验数量不一致');
  }
  if (Object.keys(chkRs.payload.scenarios).length !== 12) {
    throw new Error(`名录包剧本数量异常: ${Object.keys(chkRs.payload.scenarios).length}`);
  }

  const manifest = {
    format: 'LGCP',
    version: LGCP_VERSION,
    packs: [
      {
        file: 'historical_events_v1.lgcp',
        kind: 'events',
        packId: 'official_events_v1',
        coreEventCount: coreEvents.length,
        v23EventCount: v23Events.length,
        bytes: eventsPack.buffer.length,
        sha256: eventsPack.sha256,
      },
      {
        file: 'historical_roster_v1.lgcp',
        kind: 'roster',
        packId: 'official_roster_v1',
        scenarioCount: Object.keys(scenariosRosters).length,
        nationCount: Object.values(scenariosRosters).reduce((a, b) => a + b.length, 0),
        bytes: rosterPack.buffer.length,
        sha256: rosterPack.sha256,
      },
    ],
  };

  for (const d of outDirs) {
    fs.writeFileSync(path.join(d, 'historical_events_v1.lgcp'), eventsPack.buffer);
    fs.writeFileSync(path.join(d, 'historical_roster_v1.lgcp'), rosterPack.buffer);
    fs.writeFileSync(path.join(d, 'manifest.json'), JSON.stringify(manifest, null, 2) + '\n', 'utf8');
  }

  return manifest;
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
  const manifest = compileOfficialContentPacks(repoRoot);
  console.log(JSON.stringify(manifest, null, 2));
}
