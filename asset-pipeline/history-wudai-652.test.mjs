import test from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import {decodeLGCP} from './content-pack-compiler.mjs'
import {reviseWudai} from './history-wudai-652.mjs'

const read = file => fs.readFileSync(new URL('../ios-native/Resources/ContentPacks/' + file, import.meta.url))
const original = decodeLGCP(read('historical_roster_v1.lgcp')).payload.scenarios
const catalog = decodeLGCP(read('historical_events_v1.lgcp')).payload.v23Events
const wudai = e => e.scenarioIds.includes('wudai_936')
const newIds = ['wd643_chu_951','wd643_li_jing_943','wd643_liu_zhiyuan_947','wd643_shi_chonggui_942','wd643_wu_restore_939']

test('Wudai migration inserts exactly five IDs once without changing another scene', () => {
  const roster = structuredClone(original)
  const events = structuredClone(catalog.filter(e => !newIds.includes(e.id)))
  const pack = JSON.parse(read('historical_scenarios_v39.json'))
  const added = reviseWudai(roster,events,pack)
  assert.deepEqual(added.map(e=>e.id).sort(),newIds)
  events.push(...added)
  const saved = JSON.stringify({roster,events,pack})
  assert.deepEqual(reviseWudai(roster,events,pack),[])
  assert.equal(JSON.stringify({roster,events,pack}),saved)
  assert.deepEqual(events.filter(e=>!wudai(e)),catalog.filter(e=>!wudai(e)))
  for (const id of Object.keys(original)) if (id!=='wudai_936') assert.deepEqual(roster[id],original[id])
  assert.deepEqual(roster.wudai_936,original.wudai_936)
  assert.deepEqual(events.filter(wudai).sort((a,b)=>a.id.localeCompare(b.id)),catalog.filter(wudai).sort((a,b)=>a.id.localeCompare(b.id)))
})

test('Wudai official roster separates known years from inferred ages and delays later officials', () => {
  const rows = original.wudai_936
  assert.deepEqual(rows.map(r=>r.founder.name),['石敬瑭','耶律德光','杨溥','孟昶','钱元瓘','马希范','刘龑','王昶','高从诲','李彝殷'])
  assert.deepEqual(rows.map(r=>r.founder.ageEvidence),['year','year','estimated','estimated','estimated','estimated','estimated','unknown','estimated','unknown'])
  assert.deepEqual(rows[0].successors.map(p=>[p.name,p.birthYear,p.earliestYear]),[
    ['石重贵',914,942],['刘知远',895,947],['刘承祐',931,948],['郭威',904,951],['柴荣',921,954]
  ])
  assert.deepEqual(rows[2].successors.map(p=>p.name),['徐知诰','李璟'])
  assert.equal(rows[2].notables.find(p=>p.name==='徐知诰').age,rows[2].successors[0].age)
  assert.equal(rows[9].families.find(f=>f.isRuling).surname,'李')
  for (const row of rows) for(const p of [row.founder,...row.successors,...row.notables]) {
    assert.equal(p.surname+p.given,p.name)
    assert.ok(['unknown','year','estimated'].includes(p.ageEvidence))
    if(p.ageEvidence==='year') assert.equal(p.age,936-p.birthYear)
    else assert.equal(p.birthYear,undefined)
  }
  const deferred=rows.flatMap(r=>r.notables).filter(p=>p.earliestYear).map(p=>[p.name,p.earliestYear])
  assert.deepEqual(deferred,[['郭威',937],['柴荣',947],['耶律屋质',939],['赵延寿',937],['林仁肇',956],['水丘昭券',946]])
})

test('Wu and Jin lines stay independent and distinguish two southern disputes', () => {
  const list = catalog.filter(wudai)
  assert.equal(list.length,15)
  const byId = new Map(list.map(e=>[e.id,e]))
  for(const e of list) {
    assert.equal(e.triggerDay,undefined)
    assert.equal(e.maxYear,e.triggerYear)
    assert.deepEqual(e.choices.map(c=>c.isHistorical),[true,false])
    if(e.requiresEvent) {
      assert.ok(byId.get(e.requiresEvent)?.triggerYear<e.triggerYear)
      assert.equal(e.requiresHistoricalChoice,true)
    }
  }
  assert.equal(byId.get('v3885_wd_nantang_founding').targetSpecId,undefined)
  assert.equal(byId.get('wd936_zhongyuan_revival').targetSpecId,undefined)
  assert.equal(byId.get('wd936_zhongyuan_revival').requiresEvent,'v3885_wd_guowei_later_zhou')
  assert.equal(byId.get('v3885_wd_guowei_later_zhou').requiresEvent,'wd643_liu_zhiyuan_947')
  assert.deepEqual(byId.get('wd643_liu_zhiyuan_947').requireAtWar,['later_jin_936','liao_936'])
  for (const [id,year,enemy] of [['wd936_southern_tang_expansion',945,'min_936'],['wd643_chu_951',951,'chu_936']]) {
    const e=byId.get(id)
    assert.deepEqual([e.triggerYear,e.targetSpecId,e.requiresEvent],[year,enemy,'wd643_li_jing_943'])
    assert.equal(e.choices[0].effectCode,'war:southern_tang_936:'+enemy)
    assert.doesNotMatch(e.choices[1].effectCode,/war:/)
  }
})
