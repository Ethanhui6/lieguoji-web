import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { decodeLGCP, encodeLGCP } from './content-pack-compiler.mjs'
import { reviseBranches } from './history-branches-632.mjs'

const pack = decodeLGCP(readFileSync(new URL('../ios-native/Resources/ContentPacks/historical_events_v1.lgcp', import.meta.url)))
const raw = [...pack.payload.coreEvents, ...pack.payload.v23Events]
const all = structuredClone(raw)
reviseBranches(all)
const byId = new Map(all.map(e => [e.id, e]))
const get = id => {
  assert.ok(byId.has(id), id)
  return byId.get(id)
}

test('重复编译与内容包往返稳定，事件 ID、顺序、效果、平衡参数和同伴改动不变', () => {
  const second = structuredClone(all)
  reviseBranches(second)
  assert.equal(JSON.stringify(second), JSON.stringify(all))
  assert.equal(all.length, byId.size)
  const excluded = new Set(['china_1931', 'china_1937', 'liberation_1946', 'jiawu_1894', 'opium_1840',
    'cuban_1962', 'pacific_1941', 'ww2_asia_1941'])
  for (const [i, e] of all.entries()) {
    assert.equal(e.id, raw[i].id)
    const mechanics = ev => ev.choices.map(c => [c.effectCode, c.isHistorical, c.aiWeight])
    assert.deepEqual(mechanics(e), mechanics(raw[i]), e.id)
    if (e.scenarioIds.some(s => excluded.has(s))) assert.deepEqual(e, raw[i])
  }
  const n = pack.payload.coreEvents.length
  const payloadObject = { ...pack.payload, coreEvents: all.slice(0, n), v23Events: all.slice(n) }
  const { buffer, sha256 } = encodeLGCP({ kind: pack.kind, packId: pack.packId, payloadObject })
  const decoded = decodeLGCP(buffer)
  assert.equal(decoded.sha256, sha256)
  assert.deepEqual(decoded.payload, payloadObject)
})

test('拒绝赴朝时阻止三个直接后继，停战、经济建设和印度支那不绑定该分支', () => {
  for (const id of ['v39_kr_06_unsan_chongchon', 'v39_kr_07_chosin_reservoir', 'v39_kr_08_mig_alley_ussr']) {
    const e = get(id)
    assert.equal(e.requiresEvent, 'v39_kr_05_pva_cross_yalu')
    assert.equal(e.requiresHistoricalChoice, true)
    assert.deepEqual(e.requireAtWar, ['prc', 'usa_un'])
  }
  assert.doesNotMatch(get('v39_kr_08_mig_alley_ussr').choices[0].effectCode, /(?:^|\|)war:/)
  const plan = get('v39_kr_17_prc_first_five_year')
  assert.equal(plan.requiresEvent, undefined)
  assert.ok(!plan.requiresHistoricalChoice)
  assert.equal(plan.requireAtWar, undefined)
  assert.doesNotMatch(plan.body, /入朝|抗美援朝|全面铺开/)
  assert.match(plan.body, /1953年至1957年/)
  assert.equal(get('v39_kr_19_panmunjom_armistice').requiresEvent, undefined)
  assert.deepEqual(get('v39_kr_19_panmunjom_armistice').requireAtWar, ['dprk', 'rok'])
  assert.deepEqual(get('v39_kr_20_dien_bien_phu_1954').requireAtWar, ['vietminh_1950', 'french_ic_1950'])
})

test('区分拒绝出兵、作战方针变化及交战政权', () => {
  for (const [id, predecessor, a, b] of [
    ['v39_kr_03_pusan_perimeter', 'v39_kr_02_un_intervention_7thfleet', 'usa_un', 'dprk'],
    ['v39_ch_15_gaixia_ambush', 'v39_ch_14_honggou_treaty', 'han_liu', 'xichu'],
    ['v39_ty_07_breitenfeld', 'v39_ty_06_gustavus_lands', 'sweden', 'bavaria'],
    ['v39_ty_10_rocroi_conde', 'v39_ty_09_nordlingen_france', 'france', 'spain'],
    ['v39_ty_12_dutch_silver_fleet', 'v39_ty_02_dutch_truce_end', 'netherlands', 'spain'],
    ['v39_sy_10_portugal_pombal', 'v39_sy_08_bourbon_pact', 'spain_1756', 'britain'],
    ['v39_e44_05_cobra_falaise', 'v39_e44_01_dday_overlord', 'usa', 'germany']
  ]) {
    const e = get(id)
    assert.equal(e.requiresEvent, predecessor)
    assert.equal(e.requiresHistoricalChoice, true)
    assert.deepEqual(e.requireAtWar, [a, b])
    assert.ok(get(predecessor).choices.some(c => !c.isHistorical))
  }
  for (const [id, war] of [
    ['v39_kr_04_inchon_landing', ['usa_un', 'dprk']],
    ['v39_kr_10_third_offensive_seoul', ['prc', 'rok']],
    ['v39_kr_11_ridgway_magnetic_tactics', ['prc', 'usa_un']],
    ['v39_kr_18_jincheng_offensive', ['prc', 'rok']],
    ['v39_ym_09_dadu_fall', ['zhu_ming', 'yuan']],
    ['v39_ty_08_lutzen_battle', ['sweden', 'habsburg']]
  ]) {
    assert.ok(!get(id).requiresHistoricalChoice)
    assert.deepEqual(get(id).requireAtWar, war)
  }
})

test('拒签慕尼黑协定、柏林中立、拒绝东征各有对应前件，旧条件照常保留', () => {
  for (const [id, predecessor] of [
    ['bohemia_1939', 'munich_1938'], ['berlin_wall_fall_1989', 'berlin_wall_1961'],
    ['v3879_punic_pergamon_fleet_211', 'punic_macedon_pact_215bce'],
    ['v3879_crusade_cyprus_base_1191', 'v3879_crusade_richard_coronation_1189'],
    ['v3879_crusade_arsuf_battle_1191', 'crusade_siege_of_acre_1191'],
    ['v3879_fp1870_siege_of_paris', 'fp1870_battle_of_sedan']
  ]) {
    assert.equal(get(id).requiresEvent, predecessor)
    assert.equal(get(id).requiresHistoricalChoice, true)
  }
  assert.deepEqual(get('bohemia_1939').requireAtPeace, ['germany', 'czechoslovakia'])
  assert.equal(get('v3879_crusade_arsuf_battle_1191').triggerDay, 7)
  assert.deepEqual(get('v3879_crusade_cyprus_base_1191').requireAtWar, ['england_crusade', 'ayyubid'])
  assert.ok(!get('salt_detente_1972').requiresHistoricalChoice)
  assert.ok(get('salt_detente_1972').conditions.some(c => c.type === 'atPeace'))
})

test('随上游变化重新核实前件，不覆盖其他交战约束', () => {
  const bad = structuredClone(all)
  bad.find(e => e.id === 'v39_kr_08_mig_alley_ussr').requiresEvent = 'v39_kr_04_inchon_landing'
  assert.throws(() => reviseBranches(bad), /v39_kr_08_mig_alley_ussr/)
  const conflict = structuredClone(all)
  conflict.find(e => e.id === 'v39_ch_15_gaixia_ambush').requireAtWar = ['han_liu', 'yong_qin']
  assert.throws(() => reviseBranches(conflict), /垓下|v39_ch_15_gaixia_ambush/)
})
