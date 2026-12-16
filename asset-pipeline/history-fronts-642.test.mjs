import {test} from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {decodeLGCP, encodeLGCP} from './content-pack-compiler.mjs'
import {reviseFronts} from './history-fronts-642.mjs'

const read = name => readFileSync(new URL('../ios-native/Resources/ContentPacks/' + name, import.meta.url))
const original = decodeLGCP(read('historical_events_v1.lgcp'))
const scenarios = JSON.parse(read('historical_scenarios_v39.json'))
const contents = structuredClone(original.payload)
const all = [...contents.coreEvents, ...contents.v23Events]
const newMove = 'v642_c37_chongqing_1937'
const reorg = 'china_red_army_reorganization_1937'
const prior = all.filter(e => e.id !== newMove)
const outside = events => events.filter(e => !e.scenarioIds.some(id => id === 'china_1931' || id === 'china_1937'))
const beyond = structuredClone(outside(all))
const additions = reviseFronts(all, scenarios)
all.push(...additions)
contents.v23Events.push(...additions)
const byId = new Map(all.map(e => [e.id, e]))
const get = id => {
  assert.ok(byId.has(id), id)
  return byId.get(id)
}
const after = (id, parent) => {
  const e = get(id)
  assert.equal(e.requiresEvent, parent, id)
  assert.equal(e.requiresHistoricalChoice, true, id)
  for (const sc of e.scenarioIds) assert.ok(get(parent).scenarioIds.includes(sc), id)
}
const date = id => {
  const e = get(id)
  return [e.triggerYear, e.triggerMonth, e.triggerDay]
}
const war = (id, opponent) => assert.ok(get(id).conditions.some(c =>
  c.type === 'atWar' && c.specId === 'japan' && c.otherSpecId === opponent), id)

test('已分发与待补事件表均能重复更新，只有 1937 开局新增一项，其他战区不变', () => {
  const reread = structuredClone(prior)
  const added = reviseFronts(reread, scenarios)
  assert.deepEqual(added, [get(newMove)])
  assert.deepEqual(outside(all), beyond)
  assert.equal(byId.size, all.length)
  const first = JSON.stringify(contents)
  assert.deepEqual(reviseFronts(all, scenarios), [])
  assert.equal(JSON.stringify(contents), first)
  const {buffer, sha256} = encodeLGCP({kind:original.kind, packId:original.packId, payloadObject:contents})
  const roundTrip = decodeLGCP(buffer)
  assert.equal(roundTrip.sha256, sha256)
  assert.deepEqual(roundTrip.payload, contents)
})

test('1931 拒签后没有强制停战，七月未提前征召八路军，八月改编才锁定对日战事', () => {
  for (const id of ['tanggu_truce_1933', 'v181_tanggu_truce_1933']) {
    assert.deepEqual(date(id), [1933, 5, 31])
    assert.match(get(id).choices[0].effectCode, /peace:roc:japan/)
    assert.doesNotMatch(get(id).choices[1].effectCode, /peace:|cede:|ally:/)
  }
  const [warChoice, local] = get('marco_polo_1937').choices
  assert.match(warChoice.effectCode, /war:japan:roc:0\|lock_war:japan:roc:1945/)
  assert.match(warChoice.effectCode, /united_front:uf_china_1931:本局抗日协作:roc:japan:roc,cpc:coordinate$/)
  assert.doesNotMatch(warChoice.effectCode, /peace:|ally:|war:japan:cpc:|deploy_army:cpc:/)
  assert.doesNotMatch(local.effectCode, /ally:|war:|peace:|cede:/)
  assert.deepEqual(date(reorg), [1937, 8, 25])
  assert.match(get(reorg).choices[0].effectCode, /war:japan:cpc:0\|lock_war:japan:cpc:1945/)
  assert.doesNotMatch(get(reorg).choices[1].effectCode, /war:|deploy_army:/)
  for (const id of ['hundred_regiments_1940', 'v181_hundred_regiments_1940', 'v3904_c37_hundred_regiments']) {
    after(id, reorg)
    assert.deepEqual(date(id), [1940, 8, 20])
    war(id, 'cpc')
    assert.ok(get(id).conditions[1].children.some(c => c.keywords.includes('大同')))
  }
  after('jinchaji_guerrilla_1938', reorg)
  war('jinchaji_guerrilla_1938', 'cpc')
})

test('两个开局各自经过淞沪、杭州湾和迁渝，旧别名互斥，不提前发工业也不强行吞并重庆', () => {
  const first = 'nanjing_chongqing_relocation_1937'
  const old = 'v181_nanjing_chongqing_1937'
  for (const [start, shanghai, bay, moves] of [
    ['marco_polo_1937', 'songhu_1937', 'chongqing_factory_move_1937', [first, old]],
    ['v3904_c37_lugouqiao', 'v3904_c37_songhu', 'v3904_c37_jinshanwei', [newMove]]
  ]) {
    after(shanghai, start)
    after(bay, shanghai)
    assert.deepEqual(date(shanghai), [1937, 8, 13])
    assert.deepEqual(date(bay), [1937, 11, 5])
    for (const id of [shanghai, bay]) {
      war(id, 'roc')
      assert.ok(get(id).conditions.some(c => c.type === 'controlsCity' && c.specId === 'roc' && c.keywords.includes('上海')))
      for (const c of get(id).choices) assert.doesNotMatch(c.effectCode, /(^|\|)(ic|war|peace|ally):/)
      assert.match(get(id).choices[0].effectCode, /amphibious_assault:japan:roc:/)
    }
    for (const id of moves) {
      after(id, shanghai)
      war(id, 'roc')
      assert.deepEqual(date(id), [1937, 11, 20])
      const e = get(id)
      const [home, guest] = e.conditions[2].children
      assert.deepEqual(home.keywords, ['重庆'])
      assert.equal(home.specId, 'roc')
      assert.equal(guest.type, 'allOf')
      assert.deepEqual(guest.children[0].keywords, ['重庆'])
      assert.equal(guest.children[0].specId, 'sichuan')
      assert.deepEqual(guest.children[1], {type:'atPeace', specId:'roc', otherSpecId:'sichuan'})
      assert.equal(e.choices[0].effectCode, 'spirit:roc:spirit_chongqing_war_capital:0|gold_months:roc:-2|ic:roc:12')
      assert.doesNotMatch(e.choices[1].effectCode, /ic:|spirit:/)
    }
  }
  assert.equal(get(first).forbidsEvent, old)
  assert.equal(get(old).forbidsEvent, first)
  assert.deepEqual(get(first).choices, get(old).choices)
  assert.deepEqual(get(newMove).scenarioIds, ['china_1937'])
  assert.equal(get(newMove).forbidsEvent, undefined)
  assert.deepEqual(get(newMove).obsoleteIf, [{type:'nationDead', specId:'japan'}])
})

test('徐州、武汉与湘西均可由两局到达，战况不能被月份代替', () => {
  const shared = ['nanjing_defense_1937', 'xuzhou_yellow_river_1938', 'v181_wuhan_stalemate_1938',
    'zaoyi_zhang_zizhong_1940', 'xuefeng_1945']
  for (const id of shared) {
    const e = get(id)
    assert.deepEqual(e.scenarioIds, ['china_1931', 'china_1937'])
    const last = Date.UTC(e.triggerYear, e.triggerMonth, 0)
    assert.ok(e.minDay <= (last - Date.UTC(1937, 6, 7)) / 86400000 + 1)
    war(id, 'roc')
    assert.match(JSON.stringify(e.conditions), /armyNearCity|controlsCity/)
  }
  assert.deepEqual(date('xuzhou_yellow_river_1938'), [1938, 5, 19])
  assert.deepEqual(date('v181_wuhan_stalemate_1938'), [1938, 10, 25])
  assert.deepEqual(date('v39_c37_kunlun_pass_1939'), [1939, 12, 18])
  assert.deepEqual(date('zaoyi_zhang_zizhong_1940'), [1940, 5, 16])
  assert.deepEqual(get('v181_wuhan_stalemate_1938').conditions[1],
    {type:'controlsCity', specId:'japan', keywords:['武汉','汉口','武昌'], minMatches:1})
  assert.doesNotMatch(JSON.stringify(get('v3904_c37_guangzhou_landing')), /战略相持/)
  assert.doesNotMatch(JSON.stringify(get('zaoyi_zhang_zizhong_1940').choices), /石牌|殉国|spawn_army/)
})
