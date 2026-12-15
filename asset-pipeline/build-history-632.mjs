// Apply reviewed patches in order to the distributed official data. Re-running is idempotent.
import fs from 'node:fs'
import path from 'node:path'
import {fileURLToPath} from 'node:url'
import {decodeLGCP,encodeLGCP} from './content-pack-compiler.mjs'
import {reviseRoster} from './history-roster-632.mjs'

const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../ios-native')
const dirs=['Resources/ContentPacks','Core/Sources/LieguojiCore/Resources/ContentPacks'].map(d=>path.join(root,d))
const read=name=>fs.readFileSync(path.join(dirs[0],name))
const build=Number(process.argv[2] || 632)
if (!Number.isInteger(build) || build<623 || build>632) throw new Error('Expected a build from 623 to 632')
const manifest=JSON.parse(read('manifest.json'))
const pack=JSON.parse(read('historical_scenarios_v39.json'))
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
  reviseRoster(roster.scenarios,pack,build)
  if (build>=624) (await import('./history-calendar-632.mjs')).reviseDates(all)
  if (build>=625) (await import('./history-diplomacy-632.mjs')).reviseDiplomacy(all,pack)
  if (build>=626) (await import('./history-theaters-632.mjs')).reviseTheaters(all,build)
  if (build>=628) {
    (await import('./history-crisis-632.mjs')).reviseCrisis(events.v23Events)
    all.splice(0,all.length,...events.coreEvents,...events.v23Events)
  }
  if (build>=629) {
    const added=(await import('./history-theaters-632.mjs')).additionalChinaEvents(all)
    events.v23Events.push(...added)
    all.push(...added)
  }
  if (build>=631) (await import('./history-branches-632.mjs')).reviseBranches(all)
  if (build>=632) (await import('./history-coalitions-632.mjs')).reviseCoalitions(all,pack)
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
if(changes.size){
  manifest.generatedAt=new Date().toISOString()
  changes.set('manifest.json',JSON.stringify(manifest,null,2)+'\n')
  for(const dir of dirs) for(const [name,bytes] of changes) fs.writeFileSync(path.join(dir,name),bytes)
}
console.log({build,events:all.length,nations:Object.values(roster.scenarios).flat().length,changed:[...changes.keys()]})
