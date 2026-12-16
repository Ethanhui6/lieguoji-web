// Rebuild only the distributed roster and its two matching manifest entries.
// Run from any directory with node asset-pipeline/build-history-662.mjs.
import assert from 'node:assert/strict'
import fs from 'node:fs'
import { decodeLGCP, encodeLGCP } from './content-pack-compiler.mjs'
import { reviseRoster662 } from './history-roster-662.mjs'

const dirs = ['Resources/ContentPacks/', 'Core/Sources/LieguojiCore/Resources/ContentPacks/']
  .map(dir => new URL('../ios-native/' + dir, import.meta.url))
function readMirrors(file) {
  const [app, core] = dirs.map(dir => fs.readFileSync(new URL(file, dir)))
  assert.ok(app.equals(core), 'Mirror mismatch ' + file)
  return app
}

const manifest = JSON.parse(readMirrors('manifest.json'))
const entry = manifest.packs.find(p => p.kind === 'roster')
assert.equal(entry.file, 'historical_roster_v1.lgcp')
const before = readMirrors(entry.file)
const { kind, packId, sha256, payload } = decodeLGCP(before)
assert.equal(kind, entry.kind)
assert.equal(packId, entry.packId)
assert.equal(sha256, entry.sha256)
assert.equal(before.length, entry.bytes)
assert.equal(Object.keys(payload.scenarios).length, entry.scenarioCount)
assert.equal(Object.values(payload.scenarios).flat().length, entry.nationCount)

reviseRoster662(payload.scenarios)
const built = encodeLGCP({ kind, packId, payloadObject: payload })
reviseRoster662(payload.scenarios)
assert.ok(encodeLGCP({ kind, packId, payloadObject: payload }).buffer.equals(built.buffer), 'Unstable second pass')
assert.deepEqual(decodeLGCP(built.buffer).payload, payload)

const changed = !built.buffer.equals(before)
if (changed) {
  Object.assign(entry, { bytes: built.buffer.length, sha256: built.sha256 })
  const epoch = process.env.SOURCE_DATE_EPOCH
  manifest.generatedAt = (epoch ? new Date(Number(epoch) * 1000) : new Date()).toISOString()
  const json = JSON.stringify(manifest, null, 2) + '\n'
  for (const dir of dirs) {
    fs.writeFileSync(new URL(entry.file, dir), built.buffer)
    fs.writeFileSync(new URL('manifest.json', dir), json)
  }
}
console.log({ changed, bytes: built.buffer.length, sha256: built.sha256 })
