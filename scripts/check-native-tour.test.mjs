import {test} from 'node:test';
import assert from 'node:assert/strict';
import {Buffer} from 'node:buffer';
import {crc32} from 'node:zlib';
import {mkdtempSync,writeFileSync,readFileSync,rmdirSync,unlinkSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {checkNativeTour,requiredShots} from './check-native-tour.mjs';

const unitShots = ['13-army','13b-fleet','13c-army-orders','21c-record'];
function fixture(t) {
  const directory = mkdtempSync(join(tmpdir(),'lieguoji-tour-'));
  t.after(() => {
    for(const name of ['tour-status.json','visual-review.json','founding-time.json','loading-chrome.json','advance-ownership.json','panel-profile.json','name-stability.json','name-placement.json','color-contrast.json','map-unrolled.json','wash-demo.json','war-rule-settings.json',...[...requiredShots,...unitShots].map(name => `${name}.png`)]) {
      try { unlinkSync(join(directory,name)); } catch(error) { if(error.code !== 'ENOENT') throw error; }
    }
    rmdirSync(directory);
  });
  // A real tiny PNG; the checker only checks the header, not the visual content.
  const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jVf8AAAAASUVORK5CYII=','base64');
  for(const name of [...requiredShots,...unitShots]) {
    let sample = png;
    if(name.startsWith('56')) {
      // The shared 1×1 test fixture needs distinct, valid PNG byte sequences.
      const tag = Buffer.from('tEXtTitle\0'+name);
      const chunk = Buffer.alloc(8+tag.length);
      chunk.writeUInt32BE(tag.length-4,0);
      tag.copy(chunk,4);
      chunk.writeUInt32BE(crc32(tag),4+tag.length);
      sample = Buffer.concat([png.subarray(0,-12),chunk,png.subarray(-12)]);
    }
    writeFileSync(join(directory,name+'.png'),sample);
  }
  writeFileSync(join(directory,'tour-status.json'),JSON.stringify({finished:true}));
  writeFileSync(join(directory,'visual-review.json'),JSON.stringify({version:1,seed:'20261101',cells:19928,day:24,endDay:24,
    cameras:[{name:'20a-ridge-far',scale:1.6},{name:'20b-ridge-mid',scale:4.8},{name:'20c-ridge-near',scale:13}],
    activeArmies:8,fleets:2,hasLocalRecord:true,ordersRead:6,battleState:'both',fronts:1,left:[3000,994,1500,1900],right:[1196,2200,2200,3084],leftTotal:7394,rightTotal:8680}));
  writeFileSync(join(directory,'founding-time.json'),JSON.stringify({swift:{seconds:2.1,cityCount:140,error:null}}));
  writeFileSync(join(directory,'loading-chrome.json'),JSON.stringify({version:1,passed:true,buttonMinY:67,safeAreaTop:59,hitWidth:88,hitHeight:44,deviceName:'iPhone 16 Pro'}));
  writeFileSync(join(directory,'war-rule-settings.json'),JSON.stringify({newWorld:175,live:125,restored:100}));
  writeFileSync(join(directory,'advance-ownership.json'),JSON.stringify({version:2,passed:true,manualDrain:true,controls:40,samples:12,startDay:0,endDay:10,authoritativeDay:10,backwards:0}));
  writeFileSync(join(directory,'panel-profile.json'),JSON.stringify({version:1,frozen:true,day:10,endDay:10,worldSHA256:'a'.repeat(64),
    panels:['nation','province','ranking'].map(scene => ({scene,cycles:3,samples:100,averageMs:20,p95Ms:40,maxMs:60,hitches:2}))}));
  writeFileSync(join(directory,'name-stability.json'),JSON.stringify({version:1,passed:true,frames:2000,names:12,blinks:0,provincesChanged:9,created:1,moved:3,fadedIn:1}));
  writeFileSync(join(directory,'name-placement.json'),JSON.stringify({version:1,passed:true,total:12,inside:12,insideRatio:1.0,horizontalCount:11,maxAngleDeg:8.5}));
  writeFileSync(join(directory,'color-contrast.json'),JSON.stringify({version:1,passed:true,states:12,leastDifference:27.4,closestPair:'#fec2cb #8d9d50',borderPairs:18,borderLeastDifference:29.1,borderClosestPair:'#e87a8a #4ca8de'}));
  writeFileSync(join(directory,'map-unrolled.json'),JSON.stringify({version:1,passed:true,scale:0.2437,fit:0.2437}));
  writeFileSync(join(directory,'wash-demo.json'),JSON.stringify({version:3,after:{
    encodeMs:{samples:600},callbackGapMs:{p95:16.7},stress:{provinces:48,callbackGapMs:{p95:20}},
    ceasefire:{passed:true,before:1,during:0.62,after:0}
  }}));
  return directory;
}

test('a completed tour with every required screen passes (without web-generate)',t => {
  assert.equal(checkNativeTour(fixture(t)),requiredShots.length+unitShots.length);
});
test('each regional atlas must have its own screenshot',t => {
  const d=fixture(t);
  const europe=join(d,'56b-atlas-europe.png');
  unlinkSync(europe);
  assert.throws(() => checkNativeTour(d), /缺少历史地图详览截图 56b-atlas-europe/);
  writeFileSync(europe,readFileSync(join(d,'56a-atlas-japan.png')));
  assert.throws(() => checkNativeTour(d), /历史地图详览截图重复/);
});
test('a late Hong Kong shot cannot be the following nation panel',t => {
  const d=fixture(t), city=join(d,'52b-hong-kong.png'), panel=join(d,'53-scenario-918-nation.png');
  const data=readFileSync(join(d,'01-title.png'));
  try {
    writeFileSync(city,data);
    writeFileSync(panel,data);
    assert.throws(()=>checkNativeTour(d),/52b-hong-kong.*53-scenario-918-nation/);
    writeFileSync(panel,Buffer.concat([data,Buffer.from('other')]));
    assert.doesNotThrow(()=>checkNativeTour(d));
  } finally {
    unlinkSync(city);
    unlinkSync(panel);
  }
});
test('history, ship and battle captures are required when present in the world',t => {
  const d=fixture(t), review=join(d,'visual-review.json');
  for(const name of unitShots) {
    const path=join(d,name+'.png'), bytes=readFileSync(path);
    unlinkSync(path);
    assert.throws(()=>checkNativeTour(d),new RegExp(name));
    writeFileSync(path,bytes);
  }
  const sample=JSON.parse(readFileSync(review,'utf8'));
  for(const ordersRead of [-1,7,null]) {
    writeFileSync(review,JSON.stringify({...sample,ordersRead}));
    assert.throws(()=>checkNativeTour(d),/军团调度/);
  }
  sample.fronts=0;
  sample.battleState='empty';
  writeFileSync(review,JSON.stringify(sample));
  assert.throws(()=>checkNativeTour(d),/空战况/);
  for(const k of ['left','right','leftTotal','rightTotal']) delete sample[k];
  for(const name of unitShots) unlinkSync(join(d,name+'.png'));
  writeFileSync(review,JSON.stringify({...sample,activeArmies:0,fleets:0,hasLocalRecord:false}));
  assert.equal(checkNativeTour(d),requiredShots.length);
});
test('a timeout fails even when screenshots exist',t => {
  const d = fixture(t);
  writeFileSync(join(d,'tour-status.json'),JSON.stringify({finished:false}));
  assert.throws(() => checkNativeTour(d),/未到达 done/);
});
test('a missing mounted quick wheel fails even after done', t => {
  const d = fixture(t); unlinkSync(join(d,'04e-quick-wheel.png'));
  assert.throws(() => checkNativeTour(d),/04e-quick-wheel/);
});
test('a missing military screen fails even after done',t => {
  const d = fixture(t); unlinkSync(join(d,'12-military.png'));
  assert.throws(() => checkNativeTour(d),/12-military/);
});
test('a corrupt image fails instead of counting its filename',t => {
  const d = fixture(t); writeFileSync(join(d,'03-world.png'),'not a screenshot');
  assert.throws(() => checkNativeTour(d),/截图损坏/);
});
test('a finished tour still fails when pause leaves the display behind the engine',t => {
  const d = fixture(t);
  writeFileSync(join(d,'advance-ownership.json'),JSON.stringify({version:2,passed:true,manualDrain:true,controls:40,samples:12,startDay:0,endDay:10,authoritativeDay:11,backwards:0}));
  assert.throws(() => checkNativeTour(d),/显示与引擎不一致/);
});
test('a finished tour fails when a stale reply moved the clock back',t => {
  const d = fixture(t);
  writeFileSync(join(d,'advance-ownership.json'),JSON.stringify({version:2,passed:true,manualDrain:true,controls:40,samples:12,startDay:0,endDay:10,authoritativeDay:10,backwards:1}));
  assert.throws(() => checkNativeTour(d),/时间回退/);
});
test('a cancelled play must leave the queued single step able to finish',t => {
  const d = fixture(t);
  writeFileSync(join(d,'advance-ownership.json'),JSON.stringify({version:2,passed:true,manualDrain:false,controls:40,samples:12,startDay:0,endDay:10,authoritativeDay:10,backwards:0}));
  assert.throws(() => checkNativeTour(d),/单步尾批次丢失/);
});
test('a panel profile fails when the world changed during measurement',t => {
  const d = fixture(t);
  writeFileSync(join(d,'panel-profile.json'),JSON.stringify({version:1,frozen:false,day:10,endDay:11}));
  assert.throws(() => checkNativeTour(d),/世界未保持冻结/);
});
test('a frozen profile without samples fails',t => {
  const d = fixture(t);
  writeFileSync(join(d,'panel-profile.json'),JSON.stringify({version:1,frozen:true,day:10,endDay:10,worldSHA256:'a'.repeat(64),panels:[]}));
  assert.throws(() => checkNativeTour(d),/没有有效采样/);
});
test('state names that blink while the borders change fail the tour',t => {
  const d = fixture(t);
  writeFileSync(join(d,'name-stability.json'),JSON.stringify({version:1,passed:false,frames:2000,names:12,blinks:96,provincesChanged:9,created:108,moved:0,fadedIn:96}));
  assert.throws(() => checkNativeTour(d),/国名闪烁 96 次/);
});
test('neighbouring states in near-identical colours fail the tour',t => {
  const d = fixture(t);
  writeFileSync(join(d,'color-contrast.json'),JSON.stringify({version:1,passed:false,states:12,leastDifference:10.3,closestPair:'#80b1d3 #a4c5ed'}));
  assert.throws(() => checkNativeTour(d),/最小色差 ΔE 10.3/);
});
test('a map that cannot be zoomed out to show all of itself fails the tour',t => {
  const d = fixture(t);
  writeFileSync(join(d,'map-unrolled.json'),JSON.stringify({version:1,passed:false,scale:0.94,fit:0.2437}));
  assert.throws(() => checkNativeTour(d),/地图展开回归失败/);
});
test('a completed tour with no Metal frames fails',t => {
  const d = fixture(t);
  writeFileSync(join(d,'wash-demo.json'),JSON.stringify({version:3,after:{encodeMs:{samples:0}}}));
  assert.throws(() => checkNativeTour(d),/没有实际 Metal 绘制帧/);
});
test('a hard ink cut at ceasefire fails even if frames were drawn',t => {
  const d = fixture(t);
  writeFileSync(join(d,'wash-demo.json'),JSON.stringify({version:3,after:{
    encodeMs:{samples:200},ceasefire:{passed:true,before:1,during:0,after:0}
  }}));
  assert.throws(() => checkNativeTour(d),/停战退墨回归失败/);
});
test('a world built by the web engine fallback fails',t => {
  const d = fixture(t);
  writeFileSync(join(d,'founding-time.json'),JSON.stringify({swift:{seconds:0,cityCount:null,error:'失败'},web:{seconds:40,cityCount:null,error:null}}));
  assert.throws(() => checkNativeTour(d),/没有由 Swift 建成/);
});
test('misplaced or overly tilted state names fail the tour',t => {
  const d = fixture(t);
  writeFileSync(join(d,'name-placement.json'),JSON.stringify({version:1,passed:false,total:12,inside:8,insideRatio:0.66,horizontalCount:5,maxAngleDeg:28.0}));
  assert.throws(() => checkNativeTour(d),/国名排版回归失败/);
});
test('missing loading-chrome telemetry fails the tour',t => {
  const d = fixture(t); unlinkSync(join(d,'loading-chrome.json'));
  assert.throws(() => checkNativeTour(d),/loading-chrome\.json/);
});
test('loading return button intruding into top safe area fails the tour',t => {
  const d = fixture(t);
  writeFileSync(join(d,'loading-chrome.json'),JSON.stringify({version:1,passed:false,buttonMinY:12,safeAreaTop:59,hitWidth:88,hitHeight:44,deviceName:'iPhone 16 Pro'}));
  assert.throws(() => checkNativeTour(d),/安全区/);
});
test('loading return button below 44pt hit height fails the tour',t => {
  const d = fixture(t);
  writeFileSync(join(d,'loading-chrome.json'),JSON.stringify({version:1,passed:true,buttonMinY:70,safeAreaTop:59,hitWidth:80,hitHeight:34,deviceName:'iPhone 16 Pro'}));
  assert.throws(() => checkNativeTour(d),/安全区|热区/);
});

test('v2 measures open and close separately and requires the army panel when populated', t => {
  const d=fixture(t);
  const sample=samples=>({samples,averageMs:12,p95Ms:18,p99Ms:28,maxMs:32,hitches:0});
  const panel=scene=>({scene,cycles:3,...sample(36),open:[8,8,8].map(sample),close:[4,4,4].map(sample),perCycle:[12,12,12].map(sample)});
  const report={version:2,frozen:true,day:10,endDay:10,worldSHA256:'b'.repeat(64),contentSHA256:'c'.repeat(64),
    armies:4,panels:['nation','province','ranking'].map(panel)};
  const check=()=>{writeFileSync(join(d,'panel-profile.json'),JSON.stringify(report));return checkNativeTour(d);};
  assert.throws(check,/面板性能/);
  report.panels.push(panel('army'));
  assert.equal(check(),requiredShots.length+unitShots.length);
  report.panels[0].open[0].p99Ms=45;
  assert.throws(check,/面板性能/);
  report.panels[0].open[0]=sample(9);
  assert.throws(check,/面板性能/);
});

test('the atlas tour rejects a repeated scale or changed battle total',t => {
  const d=fixture(t), path=join(d,'visual-review.json');
  const sample=JSON.parse(readFileSync(path,'utf8'));
  sample.leftTotal++;
  writeFileSync(path,JSON.stringify(sample));
  assert.throws(()=>checkNativeTour(d),/对阵摘要/);
  sample.leftTotal--;
  sample.cameras[2].scale=sample.cameras[1].scale;
  writeFileSync(path,JSON.stringify(sample));
  assert.throws(()=>checkNativeTour(d),/三档不同缩放/);
});

test('hub rejects a lost acknowledgement even if both target screenshots exist',t=>{
  const dir=fixture(t);
  for(const stage of ['palace','download']){
    const f=join(dir,'01g-'+stage+'-failed.png');
    writeFileSync(f,'rejected');
    try { assert.throws(()=>checkNativeTour(dir),/截图回执/); }
    finally { unlinkSync(f); }
  }
});

test('extended panel tour checks menu and editor after play without mixing saves or stale callbacks', t => {
  const d=fixture(t);
  const report=JSON.parse(readFileSync(join(d,'panel-profile.json'),'utf8'));
  const row=scene=>({scene,cycles:3,samples:24,averageMs:12,p95Ms:16,p99Ms:20,maxMs:24,hitches:0,
    dataFreshnessOK:true,firstInteractiveMs:[110,20,18]});
  report.panels=['nation','nations','military','province','ranking','menu','editor'].map(row);
  report.extendedPanelChecks=true;
  report.afterPlay={phase:'afterPlay',day:20,endDay:20,frozen:true,contentSHA256:'b'.repeat(64),
    panels:['menu','editor','nation','nations','military'].map(row)};
  const run=()=>{writeFileSync(join(d,'panel-profile.json'),JSON.stringify(report));return checkNativeTour(d);};
  assert.equal(run(),requiredShots.length+unitShots.length);
  const after=report.afterPlay;
  after.frozen=false;
  assert.throws(run,/长局复测/);
  after.frozen=true;
  after.panels[1].dataFreshnessOK=false;
  assert.throws(run,/editor/);
  after.panels[1].dataFreshnessOK=true;
  after.panels[0].firstInteractiveMs[0]=-1;
  assert.throws(run,/menu/);
});
