import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { decodeLGCP } from './content-pack-compiler.mjs'
import { reviseWeiHan } from './history-wei-han-652.mjs'

const read = name => decodeLGCP(readFileSync(new URL('../ios-native/Resources/ContentPacks/historical_'+name+'_v1.lgcp',import.meta.url))).payload
const {scenarios} = read('roster'), {coreEvents,v23Events} = read('events')
const events = [...coreEvents,...v23Events]
const byId = new Map(events.map(e=>[e.id,e]))
function chain(...ids) {
  for (let i=1;i<ids.length;i++) {
    const e=byId.get(ids[i]), prev=byId.get(ids[i-1])
    assert.equal(e.requiresEvent,prev.id)
    assert.equal(e.requiresHistoricalChoice,true)
    assert.ok(e.triggerYear*12+e.triggerMonth > prev.triggerYear*12+prev.triggerMonth)
    assert.equal(e.choices.filter(c=>c.isHistorical).length,1)
  }
}
test('长平换将、断粮、驻邺、窃符、楚援各自决定，召还后才有五国合纵',()=>{
  chain('changping_260bce','changping_starve_260bce','handan_rescue_257bce','xinlingjun_qiefu_257bce','handan_siege_relief_257bce')
  chain('xinlingjun_qiefu_257bce','v39_zg_xunling_coalition','five_states_hezhong_247bce','hezhong_hanguguan_247bce')
  const code=byId.get('five_states_hezhong_247bce').choices[0].effectCode
  assert.equal(code.split('|').length,5)
  assert.doesNotMatch(code,/ally:|:qin:1/)
  const wei=scenarios.zhanguo_260bce[4]
  assert.equal(wei.founder.ageEvidence,'unknown')
  assert.deepEqual(wei.successors.map(p=>p.earliestYear),[-243,-228])
})
test('马邑尚未用卫青，通使不等于出兵，西域不设单一王族',()=>{
  chain('v652_hw_mayi','hw133_wei_qing_henan','hw133_huo_qubing_hexi','hw133_zhang_qian_silkroad')
  const han=scenarios.hanwu_133bce
  assert.equal(han[0].notables[0].name,'韩安国')
  for(const [name,year] of [['卫青',-129],['张骞',-126],['杨仆',-112],['路博德',-112]]) {
    assert.equal(han[0].notables.find(p=>p.name===name)?.earliestYear,year)
  }
  assert.equal(han[7].founder.ageEvidence,'collective')
  assert.doesNotMatch(JSON.stringify(han[7].families),/安归/)
  assert.doesNotMatch(byId.get('hw133_zhang_qian_silkroad').choices[0].effectCode,/ally|war:|vassal/)
  assert.equal(byId.get('v3885_hw_wiman_joseon').requiresEvent,undefined)
})
test('发布用包复算一致，旧编号不重复',()=>{
  const clone=structuredClone({scenarios,events})
  assert.deepEqual(reviseWeiHan(clone.scenarios,clone.events),[])
  assert.deepEqual(clone,{scenarios,events})
  assert.equal(byId.size,events.length)
})
