// Read-only. node asset-pipeline/audit-history-coverage-652.mjs [--json]
import fs from 'node:fs'
import assert from 'node:assert/strict'
import {decodeLGCP} from './content-pack-compiler.mjs'

const read = p=>fs.readFileSync(new URL('../ios-native/'+p,import.meta.url))
const swift = f=>read('Core/Sources/LieguojiCore/07_ContentRuntime/'+f+'.swift').toString()
function asset(file) {
  const a=read('Resources/ContentPacks/'+file)
  assert.ok(a.equals(read('Core/Sources/LieguojiCore/Resources/ContentPacks/'+file)), 'Mirror mismatch '+file)
  return a
}
const manifest=JSON.parse(asset('manifest.json'))
const unpack=kind=>{
  const spec=manifest.packs.find(p=>p.kind===kind), data=asset(spec.file)
  const decoded=decodeLGCP(data)
  assert.equal(decoded.sha256,spec.sha256)
  assert.equal(data.length,spec.bytes)
  return decoded.payload
}
const roster=unpack('roster').scenarios, {coreEvents,v23Events}=unpack('events')
const declarations=JSON.parse(asset('historical_scenarios_v39.json')).scenarios
const field=(block,k)=>new RegExp('\\b'+k+':\\s*"([^"]*)"').exec(block)?.[1]
const num=(block,k)=>Number(new RegExp('\\b'+k+':\\s*(-?\\d+)').exec(block)?.[1])||0
const quoted=s=>Array.from(s.matchAll(/"([^"]+)"/g),m=>m[1])
const v22=swift('HistoricalScenariosExpansionV22')
const scenarios=new Map(declarations.map(s=>[s.id,s]))
for (const src of [swift('HistoricalScenarios'),v22,swift('HistoricalScenariosExpansionV23')]) {
  for(const block of src.split(/static let \w+\s*=\s*HistoricalScenario\(/).slice(1)) {
    const id=field(block,'id')
    const nations=block.split(/HistoricalNationSpec\(\s*(?=id:)/).slice(1)
      .map(t=>({id:field(t,'id'),name:field(t,'name'),rulerName:field(t,'rulerName')}))
    assert(!scenarios.has(id))
    scenarios.set(id,{id,nations,title:field(block,'title'),year:num(block,'year'),
      startMonth:num(block,'startMonth'),startDay:num(block,'startDay')})
  }
}
assert.deepEqual([...scenarios.keys()].sort(),Object.keys(roster).sort())
const program=v22.split('public static let expansionScenarioEvents:')[1].split('public static var allExpansionScenarioEvents')[0]
  .split('HistoricalEvents.EventSpec(').slice(1).map(s=>({
    id:field(s,'id'),scenarioIds:quoted(s.match(/scenarioIds:\s*\[([^\]]+)\]/)[1]),actorSpecId:field(s,'actorSpecId'),
    targetSpecId:field(s,'targetSpecId'),illustration:field(s,'illustration'),title:field(s,'title'),headline:field(s,'headline'),body:field(s,'body'),
    triggerYear:num(s,'triggerYear'),triggerMonth:num(s,'triggerMonth'),triggerDay:num(s,'triggerDay'),program:true
  }))
assert.equal(program.length,24,'Recheck expansionScenarioEvents parser')
const builtin=[...coreEvents,...program,...v23Events], byId=new Map()
for (const e of builtin) if(!byId.has(e.id)) byId.set(e.id,e)
const catalog=[...byId.values()]
const roles=swift('HistoricalParticipants').split('static func reason')[0]
// Count keys containing named Role requirements, including named groups such as "mission".
// Extra per-event Swift branches are intentionally not inferred from prose or names.
const castKeys=new Set(Array.from(roles.matchAll(/^\s*"([^"]+)":\s*(?:\[|mission\b)/gm),m=>m[1]))
const japan=swift('HistoricalSengoku650')
const seats=new Set(Array.from(japan.matchAll(/^\s*"([^"]+)":\s*\("/gm),m=>m[1]))
// Wudai enforces a dedicated cast rather than HistoricalParticipants.roles.
const wudai=swift('HistoricalWudai')
const wdAliases=new Map(Array.from(wudai.matchAll(/(\w+)\s*=\s*"([^"]+)"/g),m=>[m[1],m[2]]))
const wd=new Set(['founding','jing','shi','han','zhou','restore','war','gaoping'].map(k=>wdAliases.get(k)))
for(const key of ['v3885_wd_yanyun_aftermath','wd936_southern_tang_expansion','wd643_chu_951',
  'v3885_wd_chairong_reforms','wd936_huainan_campaign','v3885_wd_later_shu_culture']) {
  assert(wudai.includes('"'+key+'"'))
  wd.add(key)
}
const checked=new Set([...castKeys,...seats,...wd])
for(const id of checked) assert(byId.has(id),'Unknown cast key '+id)
const art=swift('HistoricalIllustration')
const guard=new Map()
for (const m of art.matchAll(/case\s+((?:"[^"]+"\s*,?\s*)+):\s*scenes\s*=\s*\[([^\]]+)\]/g)) {
  for(const key of quoted(m[1])) guard.set(key,quoted(m[2]))
}
const allArt=new Set(quoted(art).filter(k=>/^(scroll_|event_)/.test(k)))
assert.equal(guard.size+2,allArt.size,'Recheck illustrationFits switch')
function artPolicy(e) {
  if(e.illustration==='scroll_sekigahara_1600')return e.id==='sekigahara_1600'&&e.triggerYear===1600
  if(e.illustration==='scroll_silkroad_peace')return e.triggerYear<1500&&/丝路|商路|西域/.test(e.title)
  const scenes=guard.get(e.illustration)
  return scenes?e.scenarioIds.some(s=>scenes.includes(s)):null
}
const problems=[],gap=[],named=[]
const dateKey=(y,m,d)=>y*10000+m*100+(d||1)
const count=(a,f)=>a.reduce((n,x)=>n+Number(f(x)),0)
const peopleRows=[],detail=[]
for (const id of Object.keys(roster)) {
  const s=scenarios.get(id), e=catalog.filter(e=>e.scenarioIds.includes(id)), rows=roster[id]
  assert.equal(rows.length,s.nations.length,id)
  const ids=new Set(s.nations.map(n=>n.id))
  const local=[]
  for (const r of rows) {
    const n=s.nations[r.nationIndex], names=[...r.notables,...r.successors,r.founder]
    assert(n?.id&&r.founder.name,'Bad roster '+id)
    const a=count(e,x=>x.actorSpecId===n.id), t=count(e,x=>x.targetSpecId===n.id)
    const nk=new Set(names.map(p=>p.name))
    const h={scene:id,index:r.nationIndex,nation:n.id,name:n.name,founder:r.founder.name,source:n.rulerName,
      distinct:nk.size,notables:r.notables.length,heirs:r.successors.length,actor:a,target:t,
      unyear:count(names,p=>!p.birthYear),nodate:count(r.successors,p=>!p.earliestYear),
      queue:r.successors.map(p=>p.name+(p.earliestYear?'('+p.earliestYear+')':''))}
    if(n.rulerName!==r.founder.name)problems.push({scene:id,nation:n.id,head:n.rulerName,roster:r.founder.name})
    local.push(h)
    peopleRows.push(h)
  }
  for(const x of e) {
    const missing=[x.actorSpecId,x.targetSpecId].filter(k=>k&&!ids.has(k))
    if(missing.length)gap.push({scene:id,event:x.id,missing})
    if(!checked.has(x.id)) {
      const text=[x.title,x.headline,x.body].join(' ')
      const matches=[...new Set(rows.flatMap(r=>[r.founder,...r.notables,...r.successors])
        .map(p=>p.name).filter(k=>k.length>=2&&text.includes(k)))]
      if(matches.length)named.push({scene:id,event:x.id,matches})
    }
  }
  const start=dateKey(s.year,s.startMonth,s.startDay)
  const old=e.filter(x=>dateKey(x.triggerYear,x.triggerMonth,x.triggerDay)<start &&
    (x.triggerYear!==s.year||x.triggerMonth!==s.startMonth||x.triggerDay))
  detail.push({id,n:local.length,persons:count(local,h=>h.distinct),min0:count(local,h=>!h.notables),
    heir0:count(local,h=>!h.heirs),nodate:count(local,h=>h.nodate),unyear:count(local,h=>h.unyear),actor0:count(local,h=>!h.actor),empty:count(local,h=>!h.actor&&!h.target),
    packet:count(e,x=>!x.program),swift:count(e,x=>!!x.program),rules:count(e,x=>checked.has(x.id)),
    named:count(named,x=>x.scene===id),days:count(e,x=>!!x.triggerDay),before:old.length,
    rejected:count(e,x=>artPolicy(x)===false),unknown:count(e,x=>artPolicy(x)===null),old:old.map(x=>x.id)})
}
const stats={scenes:detail.length,manifest:manifest.packs.filter(x=>['roster','events'].includes(x.kind)).map(x=>[x.kind,x.sha256]),notableRows:count(peopleRows,x=>x.notables),heirRows:count(peopleRows,x=>x.heirs),nations:peopleRows.length,core:coreEvents.length,v23:v23Events.length,
  program:program.length,unique:catalog.length,duplicate:builtin.length-catalog.length,
  cast:castKeys.size,seat:seats.size,wudai:wd.size,union:checked.size,artRules:allArt.size,
  unknownArt:[...new Set(catalog.filter(e=>artPolicy(e)===null).map(e=>e.illustration))],
  rejectedArt:count(catalog,e=>artPolicy(e)===false),noTarget:count(catalog,e=>!e.targetSpecId),
  noActor:count(catalog,e=>!e.actorSpecId),distinctDays:count(catalog,e=>!!e.triggerDay)}
const cols=Object.keys(detail[0]).slice(1,-1)
const totals=Object.fromEntries(cols.map(k=>[k,count(detail,h=>h[k])]))
if(process.argv.includes('--json')) {
  console.log(JSON.stringify({stats,totals,detail,peopleRows,problems,gap,named},null,2))
} else {
  console.log(JSON.stringify({stats,totals,problems,gap}))
  console.log('| scene | '+cols.join(' | ')+' |')
  for(const row of detail)console.log('| '+[row.id,...cols.map(k=>row[k])].join(' | ')+' |')
}
