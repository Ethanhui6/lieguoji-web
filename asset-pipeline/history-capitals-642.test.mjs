import {test} from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {reviseCapitals} from './history-capitals-642.mjs'

const pack = JSON.parse(readFileSync(new URL('../ios-native/Resources/ContentPacks/historical_scenarios_v39.json', import.meta.url)))
const seat = p => p.scenarios.find(s => s.id === 'victorian_1836').nations.find(n => n.id === 'sweden_1836')

test('1836 只更新瑞典都城到旧城王宫坐标，保留其他国家、锚点和地图说明', () => {
  const before = structuredClone(pack)
  Object.assign(seat(before), {capitalLon: 18.07, capitalLat: 59.33})
  const expected = structuredClone(before)
  Object.assign(seat(expected), {capitalLon: 18.07186, capitalLat: 59.32666})
  reviseCapitals(before)
  assert.deepEqual(before, expected)
  reviseCapitals(before)
  assert.deepEqual(before, expected)
})

test('新资料已改过的都城不得被旧表静默覆盖', () => {
  const altered = structuredClone(pack)
  seat(altered).capitalLat = 59.2
  assert.throws(() => reviseCapitals(altered), /原坐标已改变/)
  assert.equal(seat(altered).capitalLat, 59.2)
})
