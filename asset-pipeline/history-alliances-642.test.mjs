import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {decodeLGCP} from './content-pack-compiler.mjs'
import {reviseAlliances} from './history-alliances-642.mjs'

const read = file => readFileSync(new URL('../ios-native/Resources/ContentPacks/' + file, import.meta.url))
const {coreEvents, v23Events} = decodeLGCP(read('historical_events_v1.lgcp')).payload
const original = [...coreEvents, ...v23Events]
const scenes = JSON.parse(read('historical_scenarios_v39.json'))
const addedIDs = new Set([
  'v642_ch_qi_campaign', 'v642_ch_luoyang', 'v642_np_orebro_1812', 'v642_np_madrid_1812',
  'v642_np_kalisz_1813', 'v642_np_sweden_treaty_1813', 'v642_np_holstein_1813',
])
function load() {
  const all = structuredClone(original.filter(e => !addedIDs.has(e.id)))
  const pack = structuredClone(scenes)
  const added = reviseAlliances(all, pack)
  assert.deepEqual(new Set(added.map(e => e.id)), addedIDs)
  all.push(...added)
  const map = new Map(all.map(e => [e.id, e]))
  return {all, pack, event: id => map.get(id)}
}

test('638 adds seven distinct episodes, preserves unrelated data and is idempotent', () => {
  const {all, pack} = load()
  const before = JSON.stringify([all, pack])
  assert.deepEqual(reviseAlliances(all, pack), [])
  assert.equal(JSON.stringify([all, pack]), before)
  assert.equal(all.length, new Set(all.map(z => z.id)).size)
  const outside = e => !e.scenarioIds.some(id => ['napoleon_1812', 'chu_han_206bce'].includes(id))
  assert.deepEqual(all.filter(outside), original.filter(outside))
  const others = p => p.scenarios.filter(s => s.id !== 'chu_han_206bce')
  assert.deepEqual(others(pack), others(scenes))
})

test('Chu–Han appointments, regional splits and mourning are distinct from entering a war', () => {
  const {event, pack} = load()
  const chu = pack.scenarios.find(s => s.id === 'chu_han_206bce')
  assert.deepEqual([chu.openingWars, chu.openingVassals, chu.openingAlliances], [[], [], []])
  for (const id of ['v39_ch_01_dengtan', 'v39_ch_03_tianrong_qi', 'v39_ch_04_yidi_assassination']) {
    assert.ok(event(id).choices.every(c => !c.effectCode.includes('war:')))
  }
  const march = event('v39_ch_02_chencang')
  assert.equal(march.targetSpecId, 'yong_qin')
  assert.equal(march.requireAtWar, undefined)
  assert.match(march.choices[0].effectCode, /^war:han_liu:yong_qin:0\|vassal:han_liu:sai_qin\|vassal:han_liu:di_qin/)
  const bu = event('v39_ch_10_suihe_yingbu'), rui = event('v39_ch_17_hengshan_wurui')
  assert.equal(bu.requiresEvent, 'v39_ch_05_pengcheng')
  assert.equal(bu.requiresHistoricalChoice, true)
  assert.ok(bu.conditions.some(c => c.type === 'atWar' && c.specId === 'han_liu' && c.otherSpecId === 'xichu'))
  assert.equal(rui.requiresEvent, 'v39_ch_18_han_empire_founding')
  assert.equal(rui.triggerYear, -202)
  assert.ok(rui.choices.every(c => !c.effectCode.includes('war:')))
})

test('all dated diplomatic and campaign follow-ups respect chronology and prior decisions', () => {
  const {event, all} = load()
  for (const [previous, id] of [
    ['salamanca_1812', 'v642_np_madrid_1812'],
    ['v39_np_tauroggen_prussia', 'v642_np_kalisz_1813'],
    ['v642_np_kalisz_1813', 'prussia_liberation_1813'],
    ['v642_np_sweden_treaty_1813', 'sweden_coalition_1813'],
    ['sweden_coalition_1813', 'v642_np_holstein_1813'],
    ['v642_np_holstein_1813', 'treaty_of_kiel_1814'],
    ['armistice_plaswitz_1813', 'austria_coalition_1813'],
    ['austria_coalition_1813', 'leipzig_nations_1813'],
    ['leipzig_nations_1813', 'v39_np_leipzig_nations'],
    ['vitoria_spain_1813', 'v39_np_peninsula_vitoria'],
    ['berezina_crossing_1812', 'v39_np_berezina_crossing'],
  ]) {
    const date = z => z.triggerYear * 10000 + z.triggerMonth * 100 + (z.triggerDay ?? 1)
    assert.equal(event(id).requiresEvent, previous)
    assert.equal(event(id).requiresHistoricalChoice, true)
    assert.ok(date(event(previous)) < date(event(id)), id)
  }
  assert.ok(!JSON.stringify(event('salamanca_1812')).includes('马德里'))
  assert.equal(event('v642_np_madrid_1812').triggerDay, 12)
  assert.equal(event('v39_np_tauroggen_prussia').triggerYear, 1812)
  assert.ok(!event('v39_np_tauroggen_prussia').choices[0].effectCode.includes('ally:'))
  assert.ok(!event('v642_np_kalisz_1813').choices[0].effectCode.includes('war:'))
  assert.ok(!event('treaty_of_kiel_1814').choices[0].effectCode.includes('cede:'))
  for (const z of all.filter(e => e.scenarioIds.includes('napoleon_1812'))) {
    for (const c of z.choices) assert.doesNotMatch(c.effectCode, /(?:^|\|)war:[^|]+:1(?:$|\|)/, z.id)
  }
})
