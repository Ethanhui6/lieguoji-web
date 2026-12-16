import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {test} from 'node:test'
import {decodeLGCP} from './content-pack-compiler.mjs'
import {reviseDates} from './history-dates-642.mjs'

const file=name=>readFileSync(new URL('../ios-native/Resources/ContentPacks/'+name,import.meta.url))
const {scenarios:roster}=decodeLGCP(file('historical_roster_v1.lgcp')).payload
const {coreEvents,v23Events}=decodeLGCP(file('historical_events_v1.lgcp')).payload
const pack=JSON.parse(file('historical_scenarios_v39.json'))
const events=[...coreEvents,...v23Events]
const get=id=>events.find(e=>e.id===id)

test('日期修订可重复生成，只新增四个独立阶段',()=>{
  const copy=structuredClone({roster,events,pack})
  const prior=copy.events.filter(e=>!e.id.startsWith('v642_vc_'))
  const added=reviseDates(copy.roster,prior,copy.pack)
  assert.equal(added.length,4)
  const joined=[...prior,...added]
  assert.deepEqual(reviseDates(copy.roster,joined,copy.pack),[])
  const keyed=rows=>Object.fromEntries(rows.map(e=>[e.id,e]))
  assert.deepEqual(keyed(joined),keyed(events))
  assert.deepEqual(copy.roster,roster)
  assert.deepEqual(copy.pack,pack)
})
test('禁烟、来航、铁路立法与随后战争、和亲、通车是三组分开的决定',()=>{
  for (const [first,next,year,month,day] of [
    ['v39_vc_03_humen_opium','v642_vc_pearl_estuary',1840,6,undefined],
    ['v39_vc_08_black_ships_japan','v642_vc_kanagawa',1854,3,31],
    ['v39_vc_10_us_railroad_boom','v642_vc_promontory',1869,5,10],
  ]) {
    assert.equal(get(next).requiresEvent,first)
    assert.ok(get(next).requiresHistoricalChoice)
    assert.deepEqual([get(next).triggerYear,get(next).triggerMonth,get(next).triggerDay],[year,month,day])
    assert.ok(get(first).triggerYear<year)
  }
  assert.ok(get('v39_vc_03_humen_opium').choices.every(row=>!row.effectCode.includes('war:')))
  assert.deepEqual(get('v642_vc_pearl_estuary').requireAtPeace,['britain','qing'])
  assert.deepEqual(get('yalta_conference_1945').conditions.filter(c=>c.type==='atWar').map(c=>c.specId),['uk','ussr'])
  assert.ok(!get('yalta_conference_1945').choices[0].effectCode.includes('usa'))
  assert.ok(get('v39_e44_14_yalta_conference').conditions.some(c=>c.type==='atWar' && c.specId==='usa'))
  assert.equal(get('v39_vc_13_qing_self_strengthening').triggerDay,20)
  assert.ok(get('v642_vc_alexander').choices.some(c=>c.isHistorical===false))
  assert.equal(get('v39_vc_14_russia_serf_emancipation').triggerDay,3)
  assert.equal(get('v39_vc_14_russia_serf_emancipation').requiresEvent,'v642_vc_alexander')
})
test('1836 年七国继承次序、加尔各答及后期官员入场',()=>{
  const rows=roster.victorian_1836
  for (const [i,first] of [[0,'维多利亚'],[2,'亚历山大'],[3,'弗朗茨·约瑟夫'],[4,'腓特烈·威廉王储'],[8,'德川家庆'],[10,'佩德罗五世'],[19,'卡拉克·辛格']]) {
    assert.equal(rows[i].successors[0].name,first)
  }
  assert.equal(rows[0].successors[0].gender,1)
  assert.equal(rows[10].successors[0].birthYear,1837)
  assert.equal(rows[6].notables.find(n=>n.name==='左宗棠').earliestYear,1852)
  const a=pack.scenarios.find(s=>s.id==='victorian_1836').nations[0].anchors.find(a=>a.provinceName==='加尔各答')
  assert.deepEqual([a.lon,a.lat],[88.36,22.57])
})
