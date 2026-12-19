import {existsSync,readFileSync} from 'node:fs';
import {resolve,join} from 'node:path';
import {fileURLToPath} from 'node:url';

export const requiredShots = [
  '01-title','01a-header-320','01a-header-360','01a-header-390','01a-header-430',
  '01b-settings','01b-vellum','01b-atlas','01c-new-world','01d-archive','01e-scale','01f-last',
  '02-loading-chrome',
  '02-founding','02a-sea','02b-rise','02c-ink','02d-states','02e-borders',
  '03-world','03a-landscape-base','03b-colors-dense','03c-season-winter','04-war-0','04-war-1','04-war-2','04c-capital-spotlight','04d-map-unrolled','04e-quick-wheel','07-views',
  '10-nations','11-nation','11e-nation-military','11f-nation-diplomacy','12-military','14-diplomacy','15-chronicle',
  '16-statistics','17-edicts','18-menu','18b-war-rules','19-province',
  '20a-ridge-far','20b-ridge-mid','20c-ridge-near','20d-shore','20d-shore-political','20e-city',
  '21a-battle','21b-roster','30-landscape','31-landscape-nation',
  '41e-herald-house','41f-herald-marriage','01g-worlds','01g-region','01g-palace','01g-download',
  '55a-capital-gates','55b-capital-south','55b-capital-west','55b-capital-north',
  '55b-capital-east','55b-capital-day','55c-capital-night',
  '56a-atlas-japan','56b-atlas-europe','56c-atlas-world',
];

/** A screenshot job must finish its actual in-app tour; a title shot after a timeout is not a pass. */
export function checkNativeTour(directory) {
  const status = JSON.parse(readFileSync(join(directory,'tour-status.json'),'utf8'));
  if(status.finished !== true) throw Error('原生试玩巡览未到达 done；可能在创建世界、推演或面板中卡住。');
  // 原生建世界：CI 世界须由 Swift 建成（不退回网页引擎，v38.9.4 起不再运行 WKWebView 对照）。
  const visual = JSON.parse(readFileSync(join(directory,'visual-review.json'),'utf8'));
  const cams = visual.cameras ?? [];
  const levels = ['20a-ridge-far','20b-ridge-mid','20c-ridge-near'].map(name => cams.find(x => x.name === name));
  if(visual.version !== 1 || !visual.seed || !(visual.cells > 0) || !Number.isInteger(visual.day) ||
     visual.day !== visual.endDay || !levels.every(x => x && Number.isFinite(x.scale) && x.scale > 0) ||
     !(levels[0].scale < levels[1].scale && levels[1].scale < levels[2].scale)) {
    throw Error('地图巡览缺少同日有效世界或三档不同缩放。');
  }
  for (const step of ['palace','download']) {
    if(existsSync(join(directory,'01g-'+step+'-failed.png'))) throw Error('行宫巡览未确认目标页面或未收到截图回执。');
  }
  // An optional camera that timed out can otherwise leave the NEXT panel
  // under a valid image filename. Do not award that frame to a city.
  const seenScenes = [];
  for (const name of ['52a-shanghai','52b-hong-kong','52c-summit','52d-army','52e-fleet','53-scenario-918-nation']) {
    const path = join(directory,name+'.png');
    if(!existsSync(path)) continue;
    const bytes = readFileSync(path);
    const same = seenScenes.find(other => bytes.equals(other.bytes));
    if(same) throw Error('九一八巡览错帧，截图完全相同 '+same.name+' / '+name);
    seenScenes.push({name,bytes});
  }
  const atlases = requiredShots.filter(name => name.startsWith('56'));
  const atlasFrames = [];
  for(const name of atlases) {
    const file = join(directory,name+'.png');
    if(!existsSync(file)) throw Error('缺少历史地图详览截图 ' + name);
    const bytes = readFileSync(file);
    if(atlasFrames.some(other => bytes.equals(other))) throw Error('历史地图详览截图重复 ' + name);
    atlasFrames.push(bytes);
  }
  const shots = [...requiredShots];
  if(![visual.fronts,visual.activeArmies,visual.fleets].every(n => Number.isInteger(n) && n >= 0)
    || typeof visual.hasLocalRecord !== 'boolean') throw Error('巡览缺少真实部队或战报状态。');
  if(visual.activeArmies > 0) {
    if(!Number.isInteger(visual.ordersRead) || visual.ordersRead < 0 || visual.ordersRead > 6) {
      throw Error('军团调度记录未展开、读取失败或超出六道上限。');
    }
    shots.push('13-army','13c-army-orders');
  }
  if(visual.fleets > 0) shots.push('13b-fleet');
  if(visual.hasLocalRecord) shots.push('21c-record');
  if(visual.fronts > 0) {
    for(const side of ['left','right']) {
      const rows=visual[side];
      if(!Array.isArray(rows) || rows.some(x => !Number.isInteger(x) || x < 0) ||
         rows.reduce((a,b) => a+b,0) !== visual[side+'Total']) throw Error('对阵摘要与在场名单不一致。');
    }
    const state = visual.left.length && visual.right.length ? 'both' : 'partial';
    if(visual.battleState !== state) throw Error('对阵到场状态与名单不一致。');
    if(state === 'partial') console.warn('当前一侧未到场，截图仅覆盖单侧战况。');
  } else {
    if(visual.battleState !== 'empty' || ['left','right','leftTotal','rightTotal'].some(k => k in visual)) {
      throw Error('空战况混入旧阵容或状态缺失。');
    }
    console.warn('本局无对阵，21a 和 21b 只覆盖空态。');
  }
  const founding = JSON.parse(readFileSync(join(directory,'founding-time.json'),'utf8'));
  if(!founding.swift || founding.swift.error || !(founding.swift.seconds > 0) || founding.web) throw Error('新世界没有由 Swift 建成：' + JSON.stringify(founding));
  // v38.9.4：校验加载页右上角「返回标题」安全区与 44×44pt 触控热区几何探针。
  let chrome;
  try {
    chrome = JSON.parse(readFileSync(join(directory,'loading-chrome.json'),'utf8'));
  } catch { throw Error('加载顶栏安全区探针 loading-chrome.json 缺失或无法读取。'); }
  if (chrome.version !== 1 || chrome.passed !== true
    || !Number.isFinite(chrome.buttonMinY) || !Number.isFinite(chrome.safeAreaTop)
    || !(chrome.buttonMinY >= chrome.safeAreaTop + 4)
    || !Number.isFinite(chrome.hitWidth) || !Number.isFinite(chrome.hitHeight)
    || !(chrome.hitWidth >= 44) || !(chrome.hitHeight >= 44)
    || typeof chrome.deviceName !== 'string' || chrome.deviceName.length === 0) {
    throw Error(`加载页右上角返回按钮安全区/热区回归失败：${JSON.stringify(chrome)}`);
  }
  const warRules = JSON.parse(readFileSync(join(directory,'war-rule-settings.json'),'utf8'));
  if(warRules.newWorld !== 175 || warRules.live !== 125 || warRules.restored !== 100) {
    throw Error('战争规则回归失败：新世界默认、局内修改或恢复常态未写入推演。');
  }
  const ownership = JSON.parse(readFileSync(join(directory,'advance-ownership.json'),'utf8'));
  if(ownership.version !== 2 || ownership.passed !== true || ownership.manualDrain !== true || ownership.controls < 20 || ownership.samples < 1
    || ownership.backwards !== 0 || !(ownership.endDay > ownership.startDay) || ownership.endDay !== ownership.authoritativeDay) {
    throw Error('暂停恢复回归失败：时间回退、单步尾批次丢失、推演未前进或暂停后的显示与引擎不一致。');
  }
  const profile = JSON.parse(readFileSync(join(directory,'panel-profile.json'),'utf8'));
  const metricsOK = m => m && [m.samples,m.averageMs,m.p95Ms,m.p99Ms,m.maxMs,m.hitches].every(n => Number.isFinite(n) && n >= 0)
    && m.samples > 0 && m.p95Ms <= m.p99Ms && m.p99Ms <= m.maxMs && m.hitches <= m.samples;
  if (profile.version === 2 && (!/^[a-f0-9]{64}$/.test(profile.contentSHA256) || !Array.isArray(profile.panels)
      || (profile.armies > 0 && !profile.panels.some(row => row.scene === 'army'))
      || profile.panels.some(row => !metricsOK(row) || !['open','close','perCycle'].every(phase =>
        Array.isArray(row[phase]) && row[phase].length === 3 && row[phase].every(metricsOK))
        || row.perCycle.some((cycle,i) => cycle.samples !== row.open[i].samples + row.close[i].samples)
        || row.perCycle.reduce((n,cycle) => n + cycle.samples,0) !== row.samples))) {
    throw Error('面板性能记录缺少内容摘要、首开或关闭采样，或分位数有误。');
  }
  if(![1,2].includes(profile.version) || profile.frozen !== true || profile.day < 0 || profile.day !== profile.endDay
    || !/^[a-f0-9]{64}$/.test(profile.worldSHA256) || !Array.isArray(profile.panels)
    || !['nation','province','ranking'].every(scene => profile.panels.some(row => row.scene === scene))
    || profile.panels.some(row => !(row.samples > 0) || row.cycles !== 3
      || !['averageMs','p95Ms','maxMs','hitches'].every(key => Number.isFinite(row[key]) && row[key] >= 0))) {
    throw Error('面板性能记录无效：世界未保持冻结、场景不完整或没有有效采样。');
  }
  if (profile.extendedPanelChecks === true) {
    const after = profile.afterPlay;
    if (!after || after.phase !== 'afterPlay' || !after.frozen || !Number.isInteger(after.day)
        || after.day !== after.endDay || after.day < profile.day || !/^[a-f0-9]{64}$/.test(after.contentSHA256)) {
      throw Error('长局复测没有保持在同一存档和日期。');
    }
    for (const stage of [profile, after]) {
      for (const scene of ['menu','editor','nation','nations','military']) {
        const row = stage.panels?.find(entry => entry.scene === scene);
        if (!row || !metricsOK(row) || row.dataFreshnessOK !== true || row.cycles !== 3
            || row.firstInteractiveMs?.length !== 3 || !row.firstInteractiveMs.every(ms => Number.isFinite(ms) && ms >= 0)) {
          throw Error('面板复测缺少有效回调或读到了旧数据 ' + scene);
        }
      }
    }
  }
  const colors = JSON.parse(readFileSync(join(directory,'color-contrast.json'),'utf8'));
  if(colors.version !== 1 || colors.passed !== true || !(colors.states >= 2) || !(colors.leastDifference >= 15)) {
    throw Error('国色区分回归失败：相邻国家最小色差 ΔE ' + Number(colors.leastDifference).toFixed(1) + '（' + colors.closestPair + '），低于 15。');
  }
  const placement = JSON.parse(readFileSync(join(directory,'name-placement.json'),'utf8'));
  if(placement.version !== 1 || placement.passed !== true || !(placement.total >= 2)
    || !(placement.insideRatio >= 0.85) || !(placement.maxAngleDeg <= 15.5)) {
    throw Error(`国名排版回归失败：境内命中 ${(Number(placement.insideRatio) * 100).toFixed(1)}%（${placement.inside}/${placement.total}），最大倾角 ${Number(placement.maxAngleDeg).toFixed(1)}°。`);
  }
  const unrolled = JSON.parse(readFileSync(join(directory,'map-unrolled.json'),'utf8'));
  if(unrolled.version !== 1 || unrolled.passed !== true || !(unrolled.fit > 0) || !(unrolled.scale <= unrolled.fit * 1.02)) {
    throw Error('地图展开回归失败：镜头缩放 ' + unrolled.scale + ' 没有退到整图可见的 ' + unrolled.fit + '。');
  }
  const names = JSON.parse(readFileSync(join(directory,'name-stability.json'),'utf8'));
  if(names.version !== 1 || names.passed !== true || !(names.frames >= 300) || !(names.names >= 1) || !(names.blinks <= 4)) {
    throw Error(`国名稳定回归失败：镜头静止推演 ${names.frames} 帧里国名闪烁 ${names.blinks} 次（易主 ${names.provincesChanged} 州，新建 ${names.created}，移位 ${names.moved}）。`);
  }
  let wash;
  try {
    wash = JSON.parse(readFileSync(join(directory,'wash-demo.json'),'utf8'));
  } catch { throw Error('战争晕染巡览缺失或无法读取。'); }
  const measured = wash.after, peace = measured?.ceasefire;
  if (wash.version !== 3 || !(measured?.encodeMs?.samples > 0)) throw Error('战争晕染巡览没有实际 Metal 绘制帧。');
  if (peace?.passed !== true || !(peace.before > peace.during && peace.during > 0 && peace.after === 0)) {
    throw Error('停战退墨回归失败，未采到连续退场的墨量。');
  }
  const gap = measured.callbackGapMs || {}, stress = measured.stress || {}, stressGap = stress.callbackGapMs || {};
  console.log(`战争晕染：${measured.encodeMs.samples} 帧，回调 P95 ${Number(gap.p95).toFixed(1)} ms，`
    + `压力 ${stress.provinces} 州 P95 ${Number(stressGap.p95).toFixed(1)} ms，退墨 ${peace.before.toFixed(2)} → ${peace.during.toFixed(2)} → ${peace.after}。`);
  for(const name of shots) {
    let bytes;
    try { bytes = readFileSync(join(directory,`${name}.png`)); }
    catch { throw Error(`原生试玩缺少必需截图：${name}`); }
    if(bytes.length < 33 || bytes.subarray(0,8).toString('hex') !== '89504e470d0a1a0a'
      || bytes.subarray(12,16).toString('ascii') !== 'IHDR' || bytes.readUInt32BE(16) === 0 || bytes.readUInt32BE(20) === 0) {
      throw Error(`原生试玩截图损坏：${name}`);
    }
  }
  return shots.length;
}

if(process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try { console.log(`原生试玩巡览完成，${checkNativeTour(process.argv[2])} 个必需画面已核对。`); }
  catch(error) { console.error(error.message); process.exitCode = 1; }
}
