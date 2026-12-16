import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { decodeLGCP, encodeLGCP } from './content-pack-compiler.mjs'
import { additionalChinaEvents, reviseTheaters } from './history-theaters-632.mjs'

const pack = decodeLGCP(readFileSync(new URL('../ios-native/Resources/ContentPacks/historical_events_v1.lgcp', import.meta.url)))
const raw = [...pack.payload.coreEvents, ...pack.payload.v23Events]
const all = structuredClone(raw)
reviseTheaters(all, 629)
all.push(...additionalChinaEvents(all))
const byId = new Map(all.map(event => [event.id, event]))
const eventsFor = scenario => all.filter(event => event.scenarioIds.includes(scenario))
const get = id => {
  assert.ok(byId.has(id), id)
  return byId.get(id)
}
const date = id => {
  const { triggerYear, triggerMonth, triggerDay } = get(id)
  return [triggerYear, triggerMonth, triggerDay ?? null]
}

test('按构建号增量更新，保留 ID、顺序、其他剧本和内容包校验', () => {
  const staged = structuredClone(raw)
  // The distributed copy may already include all changes.
  const oldOda = staged.find(e => e.id === 'honnoji_1582')
  const oldChina = staged.find(e => e.id === 'v3904_c37_pingxingguan')
  oldOda.triggerYear = 1574
  oldChina.triggerMonth = 12
  const unchanged = structuredClone(staged)
  reviseTheaters(staged, 625)
  assert.deepEqual(staged, unchanged)
  reviseTheaters(staged, 626)
  assert.equal(oldOda.triggerYear, 1582)
  assert.equal(oldChina.triggerMonth, 12)
  assert.deepEqual(staged.filter(e => !e.scenarioIds.includes('sengoku_1560')),
    unchanged.filter(e => !e.scenarioIds.includes('sengoku_1560')))
  reviseTheaters(staged, 629)
  assert.equal(oldChina.triggerMonth, 9)
  assert.deepEqual(staged.map(e => e.id), raw.map(e => e.id))
  staged.push(...additionalChinaEvents(staged))
  assert.deepEqual(staged, all)
  assert.deepEqual(additionalChinaEvents(staged), [])
  assert.equal(byId.size, all.length)
  const first = JSON.stringify(staged)
  reviseTheaters(staged, 632)
  assert.equal(JSON.stringify(staged), first)
  const n = pack.payload.coreEvents.length
  const payloadObject = { ...pack.payload, coreEvents: staged.slice(0, n), v23Events: staged.slice(n) }
  const { buffer, sha256 } = encodeLGCP({ kind: pack.kind, packId: pack.packId, payloadObject })
  const roundTrip = decodeLGCP(buffer)
  assert.equal(roundTrip.sha256, sha256)
  assert.deepEqual(roundTrip.payload, payloadObject)
})

test('日本三十三条采用旧历，三处同役奖励拆为准备和交战', () => {
  const jp = eventsFor('sengoku_1560')
  assert.equal(jp.length, 33)
  assert.equal(jp.filter(e => !e.id.startsWith('v650_jp_')).length, 30)
  assert.deepEqual(date('v650_jp_eiroku'), [1565,5,19])
  assert.deepEqual(date('v650_jp_yoshihide'), [1568,2,null])
  assert.deepEqual(date('v650_jp_hojo'), [1580,8,null])
  assert.equal(get('v650_jp_yoshihide').requiresEvent, 'v650_jp_eiroku')
  assert.equal(get('v650_jp_yoshihide').requiresHistoricalChoice, true)
  assert.equal(new Set(jp.map(e => e.title)).size, jp.length)
  for (const e of jp) {
    assert.match(e.dateLabel, /旧历/)
    assert.ok(e.dateLabel.includes(String(e.triggerYear)))
    assert.equal(e.maxYear, e.triggerYear)
    assert.equal(e.choices.filter(c => c.isHistorical).length, 1)
    assert.ok(e.choices.every(c => c.title && c.effectCode && c.subtitle))
    if (e.targetSpecId == null) assert.deepEqual(e.obsoleteIf, [], e.id)
  }
  for (const [id, expected] of [
    ['okehazama_1560', [1560, 5, 19]], ['mino_conquest_1567', [1567, 8, null]],
    ['anegawa_1570', [1570, 6, 28]], ['mikata_ga_hara_1572', [1572, 12, 22]],
    ['nagashino_1575', [1575, 5, 21]], ['mori_kizugawaguchi_1576', [1576, 7, null]],
    ['tedorigawa_uesugi_1577', [1577, 9, null]], ['kizugawaguchi_ironclad_1578', [1578, 11, 6]],
    ['honnoji_1582', [1582, 6, 2]], ['chugoku_ogaeshi_yamazaki_1582', [1582, 6, 13]],
    ['date_one_eyed_dragon_1570', [1584, 10, null]], ['sekigahara_1600', [1600, 9, 15]]
  ]) assert.deepEqual(date(id), expected, id)
  for (const [title, before] of [['姊川合战', '金崎撤退'], ['第二次木津川口海战', '堺港检阅大船'], ['耳川合战', '日向高城之围']]) {
    const matches = jp.filter(e => e.title === title)
    assert.equal(matches.length, 1)
    const event = matches[0]
    const setup = get(event.requiresEvent)
    assert.equal(setup.title, before)
    assert.equal(event.requiresHistoricalChoice, true)
    assert.ok(event.conditions.some(c => c.type === 'atWar'))
    assert.match(setup.choices[0].effectCode, /gold_months:[a-z_]+:-/)
    assert.doesNotMatch(setup.choices[0].effectCode, /buff:|morale:/)
  }
  assert.ok(get('gifu_tenka_fubu_1567').conditions.some(c => c.type === 'controlsCity' && c.specId === 'oda'))
  assert.match(get('kawanakajima_1561').body, /传说/)
  assert.doesNotMatch(JSON.stringify(jp), /三段击|三段射|仙台商港/)
})

test('改写前事后，不自动沿用史实结果', () => {
  for (const [id, parent] of [
    ['kiyosu_alliance_1562', 'okehazama_1560'],
    ['chugoku_ogaeshi_yamazaki_1582', 'honnoji_1582'],
    ['shizugatake_1583', 'chugoku_ogaeshi_yamazaki_1582'],
    ['v39_sgk_date_surikami', 'date_one_eyed_dragon_1570'],
    ['v39_c37_sihang_warehouse', 'v3904_c37_songhu'],
    ['jw1894_triple_intervention', 'v3885_jw_shimonoseki_taiwan'],
    ['v39_lb_gold_yuan_collapse_1948', 'v3885_lb_gold_yuan_crisis'],
    ['lb1946_yangtze_crossing_1949', 'v3885_lb_beiping_peace_talks']
  ]) {
    assert.equal(get(id).requiresEvent, parent)
    assert.equal(get(id).requiresHistoricalChoice, true)
    assert.ok(get(parent).choices.some(c => !c.isHistorical))
  }
})

test('西安、七七、八月改编、九月合作分开处理，保留开局军通和停战锁', () => {
  const aug = get('china_red_army_reorganization_1937')
  const sep = get('china_cooperation_declaration_1937')
  assert.deepEqual(date(aug.id), [1937, 8, 25])
  assert.deepEqual(date(sep.id), [1937, 9, 22])
  const previous = all.filter(e => e.id !== aug.id && e.id !== sep.id)
  assert.deepEqual(additionalChinaEvents(previous), [aug, sep])
  assert.deepEqual(additionalChinaEvents([...previous, aug]), [sep])
  assert.deepEqual(additionalChinaEvents([...previous, sep]), [aug])
  assert.doesNotMatch(get('xian_incident_1936').choices[0].effectCode, /spirit_united_front|ally:|united_front:/)
  const july = ['marco_polo_1937', 'v3904_c37_lugouqiao']
  for (const id of july) {
    const event = get(id)
    assert.deepEqual(date(id), [1937, 7, 7])
    assert.doesNotMatch(JSON.stringify(event), /正式结成|第八路军|红军改编出师|庐山抗战宣言|spirit_united_front/)
    const orders = event.choices[0].effectCode.split('|')
    assert.ok(orders.includes('lock_war:japan:roc:1945'))
    if (id === july[0]) {
      if (orders.includes('united_front:uf_china_1931:本局抗日协作:roc:japan:roc,cpc:coordinate')) {
        assert.ok(orders.includes('war:japan:roc:0'))
        assert.ok(!orders.some(x => /^(war|lock_war):japan:cpc:/.test(x)))
        assert.ok(!orders.some(x => /^(ally|peace):roc:cpc$/.test(x)))
      } else {
        assert.ok(orders.includes('lock_war:japan:cpc:1945'))
      }
    }
  }
  assert.match(get(july[0]).choices[0].effectCode, /united_front:uf_china_1931:本局抗日协作:/)
  for (const c of get(july[1]).choices) assert.doesNotMatch(c.effectCode, /united_front:/)
  for (const event of [aug, sep]) {
    assert.deepEqual(event.scenarioIds, ['china_1931', 'china_1937'])
    assert.ok(event.conditions.some(c => c.type === 'atPeace' && c.specId === 'roc' && c.otherSpecId === 'cpc'))
    assert.deepEqual(event.conditions.filter(c => c.type === 'atWar' && c.specId === 'japan').map(c => c.otherSpecId), event === aug ? ['roc'] : ['roc','cpc'])
    for (const c of event.choices) assert.doesNotMatch(c.effectCode, /united_front:|deploy_army:/)
  }
  assert.deepEqual(aug.conditions.find(c => c.type === 'anyOf').children.map(c => c.eventId), july)
  assert.doesNotMatch(get(july[1]).choices[0].effectCode, /lock_war:japan:cpc:/)
  assert.match(aug.choices[0].effectCode, /war:japan:cpc:0\|lock_war:japan:cpc:1945/)
  assert.doesNotMatch(aug.choices[1].effectCode, /war:japan:cpc/)
  assert.match(aug.choices[0].effectCode, /mobilize_front:cpc:/)
  assert.equal(sep.requiresEvent, aug.id)
  assert.equal(sep.requiresHistoricalChoice, true)
  assert.match(sep.choices[0].effectCode, /spirit:roc:spirit_united_front_1937:0/)
  assert.doesNotMatch(sep.choices[1].effectCode, /spirit_united_front/)
})

test('平型关与忻口在两部剧本各结算一次，必须检查交战与地域', () => {
  for (const sc of ['china_1931', 'china_1937']) {
    const entries = eventsFor(sc)
    const one = name => {
      const found = entries.filter(e => e.title.includes(name))
      assert.equal(found.length, 1)
      return found[0]
    }
    const pxg = one('平型关')
    const xk = one('忻口')
    assert.deepEqual(date(pxg.id), [1937, 9, 25])
    assert.deepEqual(date(xk.id), [1937, 10, 13])
    assert.match(pxg.body, /第一一五师/)
    assert.doesNotMatch(JSON.stringify(pxg), /第一二九师|忻口血战/)
    assert.equal(pxg.requiresEvent, 'china_red_army_reorganization_1937')
    assert.equal(pxg.requiresHistoricalChoice, true)
    assert.ok(get(pxg.requiresEvent).scenarioIds.includes(sc))
    const [belligerents, area] = pxg.conditions
    assert.equal(belligerents.type, 'anyOf')
    assert.deepEqual(belligerents.children.map(c => [c.type, c.specId, c.otherSpecId]),
      [['atWar', 'japan', 'roc'], ['atWar', 'japan', 'cpc']])
    assert.deepEqual(area.children.map(c => c.type), ['controlsCity', 'armyNearCity'])
    assert.ok(area.children.every(c => c.specId === 'japan'))
    assert.equal(xk.actorSpecId, 'shanxi')
    assert.ok(xk.conditions.some(c => c.type === 'controlsCity' && c.specId === 'shanxi'))
  }
})

test('1931 旧事件对保留双向互斥，任一旧档记录都阻止另一次结算', () => {
  const pairs = eventsFor('china_1931').filter(e => e.forbidsEvent && e.title === get(e.forbidsEvent).title)
  assert.equal(pairs.length, 14)
  for (const event of pairs) {
    const other = get(event.forbidsEvent)
    assert.equal(other.forbidsEvent, event.id)
    assert.ok(other.obsoleteIf.some(c => c.type === 'eventFired' && c.eventId === event.id))
    assert.deepEqual(date(event.id), date(other.id))
    assert.deepEqual(event.choices.map(c => c.effectCode), other.choices.map(c => c.effectCode))
  }
})

test('近代时间线区分日期、议和与后续影响', () => {
  for (const [id, d] of [
    ['op1840_humen_defense', [1841, 2, 26]], ['v3885_op_sanyuanli_militia', [1841, 5, null]],
    ['v3885_jw_shimonoseki_taiwan', [1895, 4, 17]], ['jw1894_triple_intervention', [1895, 4, 23]],
    ['mukden_1931', [1931, 9, 18]], ['manchukuo_1932', [1932, 3, 1]],
    ['chahar_anti_japan_1933', [1933, 7, 12]], ['he_umezu_north_china_1935', [1935, 12, 9]],
    ['suiyuan_1936', [1936, 11, 24]], ['nanjing_chongqing_relocation_1937', [1937, 11, 20]],
    ['burma_road_1941', [1938, 12, null]], ['hundred_regiments_1940', [1940, 8, 20]],
    ['v39_lb_dabie_mountains_1947', [1947, 6, 30]], ['lb1946_dabie_mountains_leap', [1947, 8, null]],
    ['v39_lb_land_reform_1947', [1947, 9, 13]], ['v3885_lb_land_reform_outline', [1947, 10, 10]],
    ['v3885_lb_gold_yuan_crisis', [1948, 8, 19]], ['v39_lb_gold_yuan_collapse_1948', [1948, 11, null]]
  ]) assert.deepEqual(date(id), d, id)
  assert.doesNotMatch(get('v3904_c37_qingdao_xiamen').choices[0].effectCode, /厦门/)
  assert.doesNotMatch(get('v3904_c37_hongkong_1941').choices[0].effectCode, /远征军/)
  assert.doesNotMatch(get('chongqing_factory_move_1937').choices[0].effectCode, /ic:sichuan/)
  assert.match(get('tanggu_truce_1933').choices[0].effectCode, /peace:roc:japan/)
  assert.doesNotMatch(get('v181_tanggu_truce_1933').choices[0].effectCode, /cede/)
})
