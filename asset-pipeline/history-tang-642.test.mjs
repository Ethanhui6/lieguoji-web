import {test} from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {decodeLGCP} from './content-pack-compiler.mjs'
import {reviseTang} from './history-tang-642.mjs'

function official(kind) {
  const file = new URL('../ios-native/Resources/ContentPacks/historical_' + kind + '_v1.lgcp', import.meta.url)
  return decodeLGCP(readFileSync(file)).payload
}
test('范阳接在原七方之后，重建三次交接不会重复事件或改动别局', () => {
  const {scenarios} = official('roster')
  const {coreEvents, v23Events} = official('events')
  const before = [...coreEvents, ...v23Events]
  const kept = structuredClone(before.filter(e => !e.id.startsWith('tang637_')))
  const roster = structuredClone(scenarios)
  roster.tang_755.pop()
  const added = reviseTang(roster, kept)
  assert.equal(added.length, 3)
  assert.deepEqual(roster, scenarios)
  const all = kept.concat(added)
  assert.deepEqual(reviseTang(roster, all), [])
  const keyed = list => Object.fromEntries(list.map(e => [e.id,e]))
  assert.deepEqual(keyed(all), keyed(before))
  const tang = all.filter(e => e.scenarioIds.includes('tang_755'))
  assert.equal(tang.length,30)
  assert.equal(tang.filter(e=>e.dateLabel.includes('局势推演')).length,6)
})
