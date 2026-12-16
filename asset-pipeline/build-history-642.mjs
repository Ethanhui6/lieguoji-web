// Apply reviewed patches in order to the distributed official data. Re-running is idempotent.
import fs from 'node:fs'
import path from 'node:path'
import {fileURLToPath} from 'node:url'
import {decodeLGCP,encodeLGCP} from './content-pack-compiler.mjs'
import {reviseRegencies} from './history-regencies-642.mjs'

const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../ios-native')
const dirs=['Resources/ContentPacks','Core/Sources/LieguojiCore/Resources/ContentPacks'].map(d=>path.join(root,d))
const read=name=>fs.readFileSync(path.join(dirs[0],name))
const build=Number(process.argv[2] || 642)
if (!Number.isInteger(build) || build<634 || build>642) throw new Error('Expected a build from 634 to 642')
const manifest=JSON.parse(read('manifest.json'))
const pack=JSON.parse(read('historical_scenarios_v39.json'))
if(!read('historical_scenarios_v39.json').equals(fs.readFileSync(path.join(dirs[1],'historical_scenarios_v39.json')))) throw new Error('Scenario mirrors differ')
const changes=new Map()
const data={}
for(const p of manifest.packs) {
  const raw=read(p.file)
  if(!raw.equals(fs.readFileSync(path.join(dirs[1],p.file)))) throw new Error('Content mirrors differ: '+p.file)
  const decoded=decodeLGCP(raw)
  if(decoded.sha256!==p.sha256 || raw.length!==p.bytes) throw new Error('Unexpected package: '+p.file)
  data[p.kind]=decoded.payload
}
const {roster,events}=data
const all=[...events.coreEvents,...events.v23Events]
const original=JSON.stringify({pack,roster,events})
async function revise() {
  reviseRegencies(roster.scenarios,pack)
  if (build>=636) {
    const added=(await import('./history-fronts-642.mjs')).reviseFronts(all,pack)
    events.v23Events.push(...added)
    all.push(...added)
  }
  if (build>=637) {
    const added=(await import('./history-tang-642.mjs')).reviseTang(roster.scenarios,all,pack)
    events.v23Events.push(...added)
    all.push(...added)
  }
  if (build>=638) {
    const added=(await import('./history-alliances-642.mjs')).reviseAlliances(all,pack)
    events.v23Events.push(...added)
    all.push(...added)
  }
  if (build>=640) {
    const added=(await import('./history-dates-642.mjs')).reviseDates(roster.scenarios,all,pack)
    events.v23Events.push(...added)
    all.push(...added)
  }
  if (build>=641) (await import('./history-capitals-642.mjs')).reviseCapitals(pack)
  if (build>=642) (await import('./history-boundaries-642.mjs')).reviseBoundaries(pack)
}
await revise()
const after=JSON.stringify({pack,roster,events})
await revise()
if (after!==JSON.stringify({pack,roster,events})) throw new Error('Second pass changed official data')
if (new Set(all.map(x=>x.id)).size!==all.length) throw new Error('Duplicate event ID')
const before=JSON.parse(original)
if (JSON.stringify(pack)!==JSON.stringify(before.pack)) changes.set('historical_scenarios_v39.json',JSON.stringify(pack)+'\n')
for(const p of manifest.packs){
  const payloadObject=data[p.kind]
  if(!payloadObject || JSON.stringify(payloadObject)===JSON.stringify(before[p.kind])) continue
  const {buffer,sha256}=encodeLGCP({kind:p.kind,packId:p.packId,payloadObject})
  changes.set(p.file,buffer)
  Object.assign(p,{sha256,bytes:buffer.length})
  if(p.kind==='events') Object.assign(p,{coreEventCount:events.coreEvents.length,v23EventCount:events.v23Events.length})
}
const rosterIndex=manifest.packs.find(p=>p.kind==='roster')
const beforeIndex=JSON.stringify(rosterIndex)
Object.assign(rosterIndex,{scenarioCount:Object.keys(roster.scenarios).length,nationCount:Object.values(roster.scenarios).flat().length})
if(changes.size || beforeIndex!==JSON.stringify(rosterIndex)){
  manifest.generatedAt=new Date().toISOString()
  changes.set('manifest.json',JSON.stringify(manifest,null,2)+'\n')
  for(const dir of dirs) for(const [name,bytes] of changes) fs.writeFileSync(path.join(dir,name),bytes)
}
console.log({build,events:all.length,nations:Object.values(roster.scenarios).flat().length,changed:[...changes.keys()]})
