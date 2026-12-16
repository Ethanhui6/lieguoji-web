import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { parseLGHS, parseLGAB, parseGrid20k, readSwiftScenarios } from './bake-expansion-gis.mjs'
import { decodeLGG2 } from './gis-compiler.mjs'
import { decodeLGCP } from './content-pack-compiler.mjs'

const read = file => readFileSync(new URL('../ios-native/Resources/' + file, import.meta.url))

// A live map can fall back to procedural placement when the stored count
// differs. Check both distributable files without entering that fallback.
test('every official scenario has a loadable 20K map in both atlas formats', () => {
  const specs = readSwiftScenarios()
  const { n } = parseGrid20k(read('World/grid20k.bin'))
  const land = parseLGAB(read('HistoricalAtlas/basemaps.bin'))
  const maps = parseLGHS(read('HistoricalAtlas/scenarios_gis.bin'))
  const atlas = decodeLGG2(read('HistoricalAtlas/atlas_core_v2.lgg2'))
  const { scenarios } = decodeLGCP(read('ContentPacks/historical_roster_v1.lgcp')).payload
  for (const pack of [land, maps, atlas]) assert.equal(pack.cellCount, n)
  const ids = specs.map(s => s.id).sort()
  assert.equal(new Set(ids).size, ids.length)
  assert.deepEqual(Object.keys(scenarios).sort(), ids)
  for (const pack of [maps, atlas]) assert.deepEqual(pack.scenarios.map(s => s.id).sort(), ids)
  for (const spec of specs) {
    const {id,region} = spec
    const count = spec.nations.length
    const heights = land.basemaps.get(region)?.heights
    assert.equal(heights?.length, n, id + ' terrain')
    const base = maps.scenarios.find(v=>v.id===id)
    const mirror = atlas.scenarios.find(v=>v.id===id)
    assert.equal(scenarios[id].length, count, id + ' roster')
    for (const record of [base,mirror]) {
      assert.equal(record.region, region, id + ' region')
      assert.equal(record.nationCount, count, id + ' nations')
      assert.equal(record.ownerMask.length, n, id + ' owners')
      assert.equal(record.popDensity.length, n, id + ' population')
    }
    for (const key of ['ownerMask','popDensity']) {
      assert.ok(Buffer.from(base[key]).equals(Buffer.from(mirror[key])), id + ' mismatched ' + key)
    }
    const seen = new Set()
    for (let i=0; i<n; i++) {
      const owner = base.ownerMask[i], sea = heights[i]<20
      if (owner < -2 || owner >= count || (owner===-1)!==sea || (base.popDensity[i]===0)!==sea) {
        assert.fail(id + ' cell ' + i + ' owner ' + owner + ' conflicts with terrain or population')
      }
      if (owner>=0) seen.add(owner)
    }
    assert.equal(seen.size, count, id + ' represented factions')
  }
})

test('Tang garrisons and capitals are present in the shipped 20K files', async () => {
  const {buildTang755} = await import('./bake-tang-755.mjs')
  const source = read('HistoricalAtlas/scenarios_gis.bin')
  const atlas = read('HistoricalAtlas/atlas_core_v2.lgg2')
  const grid = parseGrid20k(read('World/grid20k.bin'))
  const {region} = readSwiftScenarios().find(s => s.id === 'tang_755')
  const map = parseLGAB(read('HistoricalAtlas/basemaps.bin')).basemaps.get(region)
  const {gis, core} = buildTang755(source,atlas,grid,map)
  assert.ok(gis.equals(source), 'Tang garrison cells missing from LGHS')
  assert.ok(core.equals(atlas), 'Tang anchor or control data missing from LGG2')
})
