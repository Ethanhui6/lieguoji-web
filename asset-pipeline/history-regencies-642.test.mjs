import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {decodeLGCP} from './content-pack-compiler.mjs'
import {reviseRegencies} from './history-regencies-642.mjs'

const raw = readFileSync(new URL('../ios-native/Resources/ContentPacks/historical_roster_v1.lgcp', import.meta.url))
const original = decodeLGCP(raw).payload.scenarios
function load() {
  const roster = structuredClone(original)
  reviseRegencies(roster, {scenarios: []})
  return roster.napoleon_1812
}

test('1812 preserves other scenarios and national power settings and is stable on a second pass', () => {
  const roster = structuredClone(original)
  const entries = roster.napoleon_1812
  reviseRegencies(roster)
  const once = JSON.stringify(roster)
  reviseRegencies(roster)
  assert.equal(JSON.stringify(roster), once)
  for (const [id, before] of Object.entries(original)) {
    if (id !== 'napoleon_1812') assert.deepEqual(roster[id], before)
  }
  for (const n of entries) {
    assert.deepEqual(n.power, original.napoleon_1812.find(o => o.nationIndex === n.nationIndex).power)
  }
})

test('1812 links acting heirs before accession and does not turn a prime minister into a sovereign', () => {
  const rows = load()
  for (const [i, monarch, age, regent, regentAge, name] of [
    [2, '乔治三世', 74, '乔治', 49, '乔治四世'],
    [6, '玛丽亚一世', 77, '若昂', 45, '若昂六世'],
    [8, '卡尔十三世', 63, '卡尔·约翰', 49, '卡尔十四世·贝尔纳多特'],
  ]) {
    const row = rows.find(r => r.nationIndex === i)
    assert.equal(row.founder.name, monarch)
    assert.equal(row.founder.age, age)
    assert.equal(row.families.find(f => f.isRuling).surname, row.founder.surname)
    assert.deepEqual(row.notables.filter(n => n.role === 'Regent').map(n => n.name), [regent])
    assert.equal(row.successors[0].name, regent)
    assert.equal(row.successors[0].age, regentAge)
    assert.equal(row.successors[0].accessionName, name)
    assert.ok(!row.notables.some(n => n.name === name))
  }
  const britain = rows.find(n => n.nationIndex === 2)
  assert.equal(britain.notables.find(n => n.role === 'Chancellor').name, '罗伯特·詹金逊')
  assert.deepEqual(britain.notables.filter(n => n.role === 'Admiral').map(n => n.name), ['爱德华·佩柳'])
  assert.equal(britain.notables.find(n => n.name === '阿瑟·韦尔斯利').title, '威灵顿伯爵')
  assert.equal(britain.successors.find(n => n.name === '维多利亚').birthYear, 1819)
  assert.equal(rows.find(n => n.nationIndex === 8).successors[0].relationNote, '养子')
})


test('June 24 ages and birth gates apply to all nine individual rulers and all successor entries', () => {
  const rows = load().sort((a, b) => a.nationIndex - b.nationIndex)
  assert.deepEqual(rows.map(n => n.founder.birthYear), [1769, 1777, 1738, 1768, 1770, undefined, 1734, 1785, 1748, 1768])
  assert.deepEqual(rows.filter(n => n.nationIndex !== 5).map(n => n.founder.age), [42, 34, 74, 44, 41, 77, 26, 63, 44])
  const heirs = rows.flatMap(n => n.successors)
  assert.ok(heirs.every(p => p.birthYear && p.birthMonth && p.birthDay))
  assert.deepEqual(heirs.filter(p => p.birthYear > 1812).map(p => p.name), [
    '亚历山大二世', '维多利亚', '弗朗茨·约瑟夫一世', '伊莎贝拉二世', '阿卜杜勒-迈吉德一世',
  ])
  assert.deepEqual(rows[5].successors.map(p => p.earliestYear), [1814, 1833])
  assert.equal(rows[0].successors[0].age, 1)
  assert.equal(rows[0].successors[0].accessionName, '拿破仑二世')
  assert.equal(rows[0].successors[1].name, '约瑟夫·波拿巴')
  assert.equal(rows[2].notables.find(n => n.role === 'Diplomat').name, '罗伯特·斯图尔特')
})
