import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'
import { decodeLGCP, encodeLGCP } from './content-pack-compiler.mjs'
import { reviseRoster662 } from './history-roster-662.mjs'

const read = (name, core = false) => readFileSync(new URL(
  '../ios-native/' + (core ? 'Core/Sources/LieguojiCore/' : '') + 'Resources/ContentPacks/' + name, import.meta.url))
const path = 'historical_roster_v1.lgcp'
const raw = read(path)
const { kind, packId, payload, sha256 } = decodeLGCP(raw)
const at = (scenarios, index) => scenarios.cuban_1962.find(row => row.nationIndex === index)

test('662 distributed roster and manifests agree and rerunning changes no bytes', () => {
  for (const name of [path, 'manifest.json', 'historical_events_v1.lgcp']) {
    assert.ok(read(name).equals(read(name, true)), name)
  }
  const entry = JSON.parse(read('manifest.json')).packs.find(p => p.kind === 'roster')
  assert.deepEqual([entry.file, entry.bytes, entry.packId, entry.sha256], [path, raw.length, packId, sha256])
  const copy = structuredClone(payload)
  reviseRoster662(copy.scenarios)
  assert.ok(encodeLGCP({ kind, packId, payloadObject: copy }).buffer.equals(raw))
})

test('662 migration is confined to two named 1962 nations even with reordered rows', () => {
  const scenarios = structuredClone(payload.scenarios)
  scenarios.cuban_1962.reverse()
  const expected = structuredClone(scenarios)
  for (const index of [7, 11]) {
    const row = at(scenarios, index)
    row.notables = []
    row.successors = []
    for (const key of ['birthYear', 'birthMonth', 'birthDay', 'ageEvidence']) delete row.founder[key]
    Object.assign(row.founder, { age: 44, relationNote: '' })
  }
  reviseRoster662(scenarios)
  reviseRoster662(scenarios)
  assert.deepEqual(scenarios, expected)
  at(scenarios, 7).notables[0].role = 'Governor'
  assert.throws(() => reviseRoster662(scenarios), /Unexpected existing people/)
  at(scenarios, 11).founder.name = '错位'
  assert.throws(() => reviseRoster662(scenarios), /Unexpected founder/)
})

test('Polish first secretary, cabinet and successor remain separate from the Turkish prime minister and cabinet', () => {
  const pl = at(payload.scenarios, 7), tr = at(payload.scenarios, 11)
  const signature = p => [p.name, p.title, p.role, p.age, p.birthYear, p.birthMonth, p.birthDay]
  assert.deepEqual([pl.founder, ...pl.notables, ...pl.successors].map(signature), [
    ['瓦迪斯瓦夫·哥穆尔卡', '第一书记', 'Ruler', 57, 1905, 2, 6],
    ['约瑟夫·西伦凯维兹', '部长会议主席', 'Chancellor', 51, 1911, 4, 23],
    ['亚当·拉帕茨基', '外交部长', 'Diplomat', 52, 1909, 12, 24],
    ['爱德华·盖莱克', '第一书记', 'Successor', 49, 1913, 1, 6],
  ])
  assert.deepEqual([tr.founder, ...tr.notables, ...tr.successors].map(signature), [
    ['伊斯梅特·伊纳尼', '总理', 'Ruler', 78, 1884, 9, 24],
    ['费里特·梅伦', '财政部长', 'Treasurer', 56, 1906, undefined, undefined],
    ['费里敦·杰马尔·埃尔金', '外交部长', 'Diplomat', 63, 1899, undefined, undefined],
    ['苏阿特·海里·于尔居普吕', '总理', 'Successor', 59, 1903, undefined, undefined],
  ])
  for (const [row, year, month, day, last] of [[pl, 1970, 12, 20, 2001], [tr, 1965, 2, 20, 1981]]) {
    const { earliestYear, earliestMonth, earliestDay, deathYear } = row.successors[0]
    assert.deepEqual([earliestYear, earliestMonth, earliestDay, deathYear], [year, month, day, last])
    for (const p of [row.founder, ...row.notables, ...row.successors]) {
      assert.equal(p.name, p.given + '·' + p.surname)
      assert.equal(p.ageEvidence, p.birthDay ? 'recorded' : 'year')
      assert.equal(p.role === 'Successor', p.earliestYear > 1962)
    }
  }
})
