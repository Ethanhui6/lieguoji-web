import {test} from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {decodeLGCP, encodeLGCP} from './content-pack-compiler.mjs'
import {reviseChengpu} from './history-chengpu-652.mjs'

const directory = new URL('../ios-native/Resources/ContentPacks/', import.meta.url)
const src = decodeLGCP(readFileSync(new URL('historical_events_v1.lgcp', directory)))
const pack = JSON.parse(readFileSync(new URL('historical_scenarios_v39.json', directory)))
const payload = structuredClone(src.payload)
const old = e => !e.id.startsWith('v652_cq_')
const spring = e => e.scenarioIds.includes('chunqiu_632bce')
const others = rows => rows.filter(e => !spring(e))
payload.v23Events = payload.v23Events.filter(old)
const all = [...payload.coreEvents, ...payload.v23Events]
const original = all.filter(spring).map(e => e.id)
const rest = structuredClone(others(all))
const additions = reviseChengpu(all, pack)
all.push(...additions)
payload.v23Events.push(...additions)
const get = id => {
  const item = all.find(e => e.id === id)
  assert.ok(item, id)
  return item
}
const rescue = 'cq632_retreat_three_she', battle = 'v652_cq_chengpu', relief = 'v652_cq_song_relief'
const meeting = 'cq632_jiantu_alliance', siege = 'v652_cq_xinzheng', envoy = 'v3885_cq_zhuzhiwu_zheng'
const expedition = 'v652_cq_qin_expedition', xiao = 'cq632_qin_xiao_ambush'
const bi = 'v3885_cq_battle_of_bi'
const declarations = (id, index=0) => get(id).choices[index].effectCode.split('|').filter(code => code.startsWith('war:'))
const pairs = id => get(id).conditions.filter(c => c.type === 'atWar').map(c => [c.specId, c.otherSpecId].join('/')).sort()
const dates = id => [get(id).triggerYear, get(id).triggerMonth]

test('preserves the ten save IDs, leaves other scenes untouched and compiles identically twice', () => {
  assert.equal(original.length, 10)
  assert.equal(additions.length, 7)
  assert.equal(new Set(all.filter(spring).map(e => e.id)).size, 17)
  for (const id of original) assert.ok(spring(get(id)))
  assert.deepEqual(others(all), rest)
  const encode = () => encodeLGCP({kind:src.kind, packId:src.packId, payloadObject:payload}).buffer
  const first = encode()
  assert.deepEqual(reviseChengpu(all, pack), [])
  assert.deepEqual(encode(), first)
  const round = decodeLGCP(first).payload
  assert.deepEqual([...round.coreEvents, ...round.v23Events].filter(spring), all.filter(spring))
})

test('a predecessor has to be accepted, and a missed event cannot reappear decades later', () => {
  const chains = [[rescue, battle, relief, meeting, siege, envoy, expedition, xiao],
                  ['v652_cq_chu_zheng', 'v652_cq_zheng_peace', bi],
                  ['v652_cq_song_broker', 'v3885_cq_song_mibing_conference']]
  for (const chain of chains) for (let i=1; i<chain.length; ++i) {
    assert.equal(get(chain[i]).requiresEvent, chain[i-1])
    assert.equal(get(chain[i]).requiresHistoricalChoice, true)
  }
  for (const e of all.filter(spring)) {
    assert.equal(e.maxYear, e.triggerYear)
    assert.equal(e.triggerDay, undefined)
    assert.equal(e.choices.length, 2)
    assert.deepEqual(e.choices.map(c => c.isHistorical), [true, false])
    assert.ok(!e.choices.some(c => /ally:|annex:|cede:|war:\w+:\w+:1/.test(c.effectCode)))
    assert.ok(!/赤壁|官渡|长平|岳飞|干将莫邪|一鸣惊人/.test(e.title + e.body))
  }
})

test('the Song siege, relief, Qin expedition and later wars have distinct participants', () => {
  assert.deepEqual(pairs(rescue), ['chu_632/song_632'])
  assert.deepEqual(declarations(rescue), ['war:jin_632:chu_632:0'])
  assert.deepEqual(declarations(rescue, 1), [])
  assert.deepEqual(declarations(battle), ['war:qi_632:chu_632:0','war:qin_632:chu_632:0'])
  assert.deepEqual(pairs(relief), ['jin_632/chu_632','qi_632/chu_632','qin_632/chu_632','song_632/chu_632'])
  assert.deepEqual(declarations(siege), ['war:jin_632:zheng_632:0','war:qin_632:zheng_632:0'])
  assert.deepEqual(pairs(envoy), ['jin_632/zheng_632','qin_632/zheng_632'])
  assert.deepEqual(declarations(expedition), [])
  assert.deepEqual(declarations(xiao), ['war:jin_632:qin_632:0'])
  assert.deepEqual(declarations(bi), ['war:jin_632:chu_632:0'])
  assert.deepEqual(declarations('cq632_wu_yue_rivalry', 1), [])
})

test('uses the attested seasons and months, without inventing a Gregorian day', () => {
  assert.deepEqual(dates(meeting), [-632,5])
  assert.deepEqual(dates(envoy), [-630,9])
  assert.deepEqual(dates('v3885_cq_qingyuan_five_armies'), [-629,7])
  assert.deepEqual(dates(xiao), [-627,4])
  assert.deepEqual(dates('cq632_chu_zhuang_reforms'), [-611,8])
  assert.deepEqual(dates(bi), [-597,6])
  assert.deepEqual(dates('v3885_cq_song_mibing_conference'), [-579,5])
  assert.deepEqual(dates('cq632_wu_yue_rivalry'), [-496,5])
})
