import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {decodeLGCP} from './content-pack-compiler.mjs'
import {reviseRoster652} from './history-roster-652.mjs'

const raw = readFileSync(new URL('../ios-native/Resources/ContentPacks/historical_roster_v1.lgcp', import.meta.url))
const original = decodeLGCP(raw).payload.scenarios
const keys = ['jin', 'chu', 'qi', 'qin', 'song', 'zheng', 'lu', 'yan', 'wu', 'yue']
const id = 'chunqiu_632bce'
function fresh() {
  const roster = structuredClone(original)
  reviseRoster652(roster)
  return roster[id].sort((a, b) => a.nationIndex - b.nationIndex)
}

test('Chengpu roster applies by nation index, keeps unrelated content and is repeatable', () => {
  const roster = structuredClone(original)
  roster[id].reverse()
  const pack = {scenarios: [{id, nations: keys.map(k => ({id: k + '_632'})).reverse()}]}
  reviseRoster652(roster, pack)
  const once = JSON.stringify([roster, pack])
  reviseRoster652(roster, pack)
  assert.equal(JSON.stringify([roster, pack]), once)
  for (const k of Object.keys(original)) {
    if (k !== id) assert.deepEqual(roster[k], original[k])
  }
  for (const row of roster[id]) {
    const previous = original[id].find(x => x.nationIndex === row.nationIndex)
    for (const key of ['power', 'parties', 'families', 'familyRelations']) assert.deepEqual(row[key], previous[key])
    const scenario = pack.scenarios[0].nations.find(n => n.id === keys[row.nationIndex] + '_632')
    assert.equal(scenario.rulerName, row.founder.name)
    assert.equal(scenario.rulerTitle, row.founder.title)
  }
  roster[id][0].founder.name = '错位君主'
  assert.throws(() => reviseRoster652(roster), /founder/)
})

test('Only the seven attested personal names are used for the ten opening rulers', () => {
  const rows = fresh()
  assert.deepEqual(rows.map(n => n.founder.name),
    ['姬重耳', '熊恽', '姜潘', '嬴任好', '子王臣', '姬捷', '姬申', '燕襄公', '吴君（名待考）', '越君（名待考）'])
  assert.deepEqual(rows.slice(7).map(n => n.notables.length), [0, 0, 0])
  assert.deepEqual(rows.slice(8).map(n => n.successors.length), [0, 0])
  const all = rows.flatMap(n => [n.founder, ...n.notables, ...n.successors])
  assert.equal(new Set(all.map(p => p.name)).size, all.length)
  for (const p of all) {
    assert.equal(p.birthYear, undefined, p.name)
    assert.equal(p.ageEvidence, 'unknown', p.name)
    assert.ok(Number.isInteger(p.age) && p.age > 0, p.name)
    if (p.deathYear != null) assert.ok(p.earliestYear <= p.deathYear, p.name)
  }
})

test('Opening has the six Jin commanders, Chu wings and the actual Qi, Qin and Song delegates', () => {
  const [jin, chu, qi, qin, song, zheng, lu] = fresh()
  const opening = row => row.notables.filter(p => !p.earliestYear || p.earliestYear <= -632).map(p => p.name)
  assert.deepEqual(opening(jin), ['先轸', '郤溱', '狐毛', '狐偃', '栾枝', '胥臣', '荀林父', '赵衰'])
  assert.deepEqual(opening(chu), ['成得臣', '斗宜申', '斗勃'])
  assert.deepEqual(opening(qi), ['国归父', '崔夭'])
  assert.deepEqual(opening(qin), ['小子憖', '百里奚', '蹇叔'])
  assert.equal(qin.notables[0].surname, '嬴')
  assert.deepEqual(opening(song), ['公孙固', '门尹般'])
  assert.equal(song.notables[1].surname, '')
  assert.deepEqual(opening(zheng), ['叔詹', '子人九'])
  assert.deepEqual(opening(lu), ['臧文仲', '公子遂'])
})

test('Subsequent generations cannot arrive before their dated windows', () => {
  const rows = fresh()
  const byYear = rows.flatMap(n => n.notables.filter(p => p.earliestYear != null))
  assert.equal(byYear.length, 16)
  for (const [year, names] of [
    [-630, ['烛之武', '佚之狐']], [-628, ['孟明视', '西乞术', '白乙丙']], [-627, ['弦高']],
    [-625, ['由余']], [-621, ['赵盾']], [-611, ['华元']], [-597, ['先縠', '栾书', '潘尪']],
    [-580, ['子重']], [-579, ['士燮', '公子罢', '许偃']],
  ]) assert.deepEqual(byYear.filter(p => p.earliestYear === year).map(p => p.name).sort(), names.sort())
  assert.deepEqual(rows.map(n => n.successors.length), [5, 3, 3, 1, 3, 3, 1, 1, 0, 0])
  for (const row of rows) {
    let last = -632
    for (const p of row.successors) {
      assert.ok(p.earliestYear >= last && p.earliestYear > -632, p.name)
      assert.notEqual(p.title, p.accessionTitle)
      last = p.earliestYear
    }
  }
  assert.deepEqual(rows[1].successors.map(p => [p.name, p.earliestYear, p.accessionTitle]),
    [['熊商臣', -626, '楚穆王'], ['熊侣', -613, '楚庄王'], ['熊审', -591, '楚共王']])
})
