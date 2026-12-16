import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {decodeLGCP} from './content-pack-compiler.mjs'
import {reviseCabinets} from './history-cabinets-652.mjs'

const read = f=>readFileSync(new URL('../ios-native/Resources/ContentPacks/'+f,import.meta.url))
const pack = JSON.parse(read('historical_scenarios_v39.json'))
const unpack = kind=>decodeLGCP(read('historical_'+kind+'_v1.lgcp')).payload
const {scenarios:rows}=unpack('roster'), {coreEvents,v23Events}=unpack('events')
const events=[...coreEvents,...v23Events]
const extra=['jw650_pyongyang_1894','jw650_shimonoseki_talks','jw650_petition_1895','jw650_wuxu_coup']
const published=JSON.stringify([rows,events,pack])
// 从尚未合入或已合入的包出发都要验证一次缺失事件补建，再验证实际合并顺序的第二次执行。
const prior=events.filter(e=>!extra.includes(e.id)), ids=prior.map(e=>e.id)
const other=JSON.stringify(prior.filter(e=>!e.scenarioIds.includes('jiawu_1894')))
const added=reviseCabinets(rows,prior,pack)
const merged=JSON.stringify([rows,events,pack])
const all=[...prior,...added]
const byId=new Map(all.map(e=>[e.id,e]))
const day=id=>{
  const e=byId.get(id)
  return e.triggerYear*10000+e.triggerMonth*100+e.triggerDay
}
const premiers=row=>row.notables.filter(p=>p.role==='Chancellor').map(p=>p.name)
const find=(row,name)=>row.notables.find(p=>p.name===name)

test('650 保留旧存档事件键、其他剧本和二次执行的字节顺序',()=>{
  assert.deepEqual(added.map(e=>e.id),extra)
  assert.deepEqual(prior.map(e=>e.id),ids)
  assert.equal(JSON.stringify(prior.filter(e=>!e.scenarioIds.includes('jiawu_1894'))),other)
  assert.equal(byId.size,all.length)
  const once=JSON.stringify([rows,all,pack])
  assert.deepEqual(reviseCabinets(rows,all,pack),[])
  assert.equal(JSON.stringify([rows,all,pack]),once)
  for(const e of all.filter(e=>e.scenarioIds.includes('jiawu_1894'))) {
    assert.equal(e.choices.filter(c=>c.isHistorical).length,1)
    if(e.requiresEvent) {
      const parent=byId.get(e.requiresEvent)
      assert(parent.triggerYear*12+parent.triggerMonth <= e.triggerYear*12+e.triggerMonth)
    }
  }
})
test('装载正式内容包后全体既有事件与名册保持幂等',()=>{
  assert.equal(merged===published,true,'正式包需包含名册修订与旧事件修订')
  const before=JSON.stringify([rows,events,pack])
  assert.deepEqual(reviseCabinets(rows,events,pack),[])
  assert.equal(JSON.stringify([rows,events,pack])===before,true,'正式包不可在第二次执行时被改写')
})
test('三个法国开局均有具名总理，议员、战时总理不顶替总统',()=>{
  const fr=rows.ww1_1914[4], early=rows.ww2_eve_1936[3], late=rows.ww2_europe_1939[3]
  assert.deepEqual(premiers(fr),['勒内·维维亚尼'])
  assert.equal(find(fr,'乔治·克列孟梭').title,'瓦尔省参议员')
  assert.deepEqual(fr.successors.map(p=>[p.name,p.earliestYear]),[['保罗·德沙内尔',1920],['亚历山大·米勒兰',1920]])
  assert.deepEqual(premiers(early),['皮埃尔·赖伐尔'])
  assert.deepEqual(premiers(late),['爱德华·达拉第'])
  for(const name of ['阿尔贝·萨罗','莱昂·布鲁姆']) assert(find(early,name))
  for(const row of [early,late]) assert.equal(row.founder.name,'阿尔贝·勒布伦')
})
test('波兰两期开局总统、内阁与军方分开，流亡政府总理不冒充继任总统',()=>{
  for(const [scene,pm,age] of [['ww2_eve_1936','马里安·曾德拉姆-科希恰乌科夫斯基',68],
                               ['ww2_europe_1939','费利齐安·斯瓦沃伊-斯克瓦德科夫斯基',71]]) {
    const row=rows[scene][4]
    assert.equal(row.founder.name,'伊格纳齐·莫希齐茨基')
    assert.equal(row.founder.age,age)
    assert.deepEqual(premiers(row),[pm])
    const general=find(row,'爱德华·希米格维')
    assert.equal(general.role,'WarCommander')
    assert.equal(general.title.includes('元帅'),scene==='ww2_europe_1939')
    assert.equal(find(row,'瓦迪斯瓦夫·西科尔斯基').earliestYear,1939)
    assert.deepEqual(row.successors.map(p=>[p.name,p.earliestYear]),[['瓦迪斯瓦夫·拉奇凯维奇',1939]])
    assert.equal(new Set(row.notables.map(p=>p.name)).size,row.notables.length)
  }
})
test('若槻主持内阁，本庄指挥关东军，甲午的两国使节各在本国',()=>{
  const jp=rows.china_1931[3], [qing,japan]=rows.jiawu_1894
  assert.deepEqual(premiers(jp),['若槻礼次郎'])
  assert.equal(find(jp,'本庄繁').role,'WarCommander')
  assert.deepEqual(premiers(qing),['李鸿章'])
  assert.deepEqual(premiers(japan),['伊藤博文'])
  assert.equal(find(qing,'李经方').role,'Diplomat')
  assert.equal(find(japan,'陆奥宗光').title,'外务大臣')
  assert.doesNotMatch(find(japan,'山县有朋').title,/第一军/)
  assert.doesNotMatch(find(japan,'大山岩').title,/第二军/)
})
test('平壤、黄海、鸭绿江、旅顺分开，开议不抢先停战或吞并',()=>{
  const operations=['jw650_pyongyang_1894','jw1894_yellow_sea_battle','jw1894_pyongyang_yalu_front','v3885_jw_lushun_defense']
  assert.deepEqual(operations.map(day),[18940915,18940917,18941024,18941121])
  for (const id of operations) assert(byId.get(id).conditions.some(c=>c.type==='atWar'))
  const talks=byId.get(extra[1]), signature=byId.get('v3885_jw_shimonoseki_taiwan')
  assert.equal(day(talks.id),18950320)
  assert.equal(day(signature.id),18950417)
  assert.equal(talks.requiresEvent,signature.requiresEvent)
  assert(!extra.includes(signature.requiresEvent))
  for(const c of talks.choices) assert.doesNotMatch(c.effectCode,/peace:|annex:|cede:/)
  assert.match(signature.choices.find(c=>c.isHistorical).effectCode,/peace:qing_1894:japan_1894/)
  assert.equal(day('v3885_jw_li_lobanov_treaty'),18960603)
  assert.equal(byId.get('v3885_jw_li_lobanov_treaty').targetSpecId,'qing_1894')
})
test('拒签不得沿用战后请愿，暂缓新政不自动政变，内政不再要求日本存续',()=>{
  const petition=byId.get(extra[2]), edict=byId.get('jw1894_wuxu_modernization'), coup=byId.get(extra[3])
  assert.deepEqual([petition,edict,coup].map(e=>day(e.id)),[18950502,18980611,18980921])
  assert.equal(petition.requiresEvent,'v3885_jw_shimonoseki_taiwan')
  assert.equal(petition.requiresHistoricalChoice,true)
  assert(petition.conditions.some(c=>c.type==='atPeace'))
  assert.equal(coup.requiresEvent,edict.id)
  assert.equal(coup.requiresHistoricalChoice,true)
  for (const e of [edict,coup]) {
    assert.equal(e.targetSpecId,null)
    assert.doesNotMatch(JSON.stringify(e),/japan_1894|russia_1894/)
  }
})
