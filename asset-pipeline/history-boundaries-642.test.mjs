import {test} from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {reviseBoundaries} from './history-boundaries-642.mjs'

const read = file => JSON.parse(readFileSync(new URL('../ios-native/Resources/'+file,import.meta.url)))
const pack = read('ContentPacks/historical_scenarios_v39.json')
test('1944 游击据点与 2025 朝鲜半岛只修订对应剧本，各有一份有效资料',()=>{
  const original=structuredClone(pack)
  const eu=original.scenarios.find(s=>s.id==='europe_1944')
  const modern=original.scenarios.find(s=>s.id==='modern_2025')
  const seoul=modern.nations.find(n=>n.id==='south_korea')
  const base=eu.nations.find(n=>n.id==='yugoslav_part')
  const occupation=eu.nations.find(n=>n.id==='germany')
  assert.equal(base.capitalName,'维斯岛据点')
  assert.ok(!seoul.anchors.some(a=>a.provinceName==='半岛北疆'))
  assert.ok(['萨拉热窝','贝尔格莱德','波德戈里察'].every(city=>occupation.anchors.filter(a=>a.provinceName===city).length===1))
  base.capitalName='波斯尼亚据点'
  base.anchors.push({lon:20.45,lat:44.79})
  seoul.anchors.push({provinceName:'半岛北疆',lon:125.75,lat:39.02})
  reviseBoundaries(original)
  reviseBoundaries(original)
  assert.deepEqual(original,pack)
})
test('历史补充图层年份、区域与剧本对应',()=>{
  for(const [file,id,year] of [['1914_additions','ww1_1914',1914],['2010_dprk','modern_2025',2010]]){
    const layer=read('HistoricalAtlas/History/'+file+'.json')
    assert.equal(layer.scenario,id)
    assert.equal(layer.year,year)
    assert.ok(layer.polygons.length>0)
    assert.equal(layer.region,id==='ww1_1914'?'europe':'world')
  }
})
