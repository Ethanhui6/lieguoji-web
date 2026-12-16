// From repository root: node <this file> <destination-directory> [20k|60k|120k]
// The Tang rebellion uses local garrisons, not a redraw of the other seven states.
// See docs/HISTORY_TANG_642.md and the official Tang anchors in HistoricalScenarios.swift.
import fs from 'node:fs'
import path from 'node:path'
import assert from 'node:assert/strict'
import { pathToFileURL } from 'node:url'

const moduleAt = name => import(pathToFileURL(path.resolve('asset-pipeline', name)))
const { parseLGHS, encodeLGHS, parseLGAB, parseGrid20k, makeProjector, readSwiftScenarios } =
  await moduleAt('bake-expansion-gis.mjs')
const { decodeLGG2, encodeLGG2, ANCHOR_ROLE } = await moduleAt('gis-compiler.mjs')
const id = 'tang_755'
const spec = readSwiftScenarios().find(s => s.id === id)
assert.deepEqual(spec.nations.map(n => n.id), ['tang', 'tibet', 'uyghur', 'nanzhao', 'bohai', 'silla', 'abbasid', 'anlushan'])
const seats = spec.nations.map((n, nationIndex) => ({
  name: n.capName, lon: n.capLon, lat: n.capLat, nationIndex, role: ANCHOR_ROLE.capital,
}))
const hubs = spec.nations.flatMap((n, nationIndex) => n.anchors.map(({name, lon, lat}) =>
  ({name, lon, lat, nationIndex, role: ANCHOR_ROLE.hub})))
const guards = new Set(['洛阳', '太原', '平原', '睢阳', '灵武'])
const anchors = [...seats, ...hubs]

export function repairTang755(old, grid, map) {
  assert.equal(old.id, id)
  assert([7, 8].includes(old.nationCount))
  assert.equal(old.region, spec.region)
  assert.deepEqual([map.lonMin, map.lonMax, map.latMin, map.latMax, map.pad], [73, 146.5, 17.5, 54, 0.025])
  assert.equal(grid.n, map.heights.length)
  assert.equal(grid.n, old.ownerMask.length)
  assert.equal(grid.n, old.popDensity.length)
  const project = makeProjector(map, grid.width, grid.height)
  const pins = anchors.filter(p => p.role === ANCHOR_ROLE.capital || p.nationIndex === 7 || guards.has(p.name)).map(p => {
    const {x, y} = project(p.lon, p.lat)
    let cell = -1, best = Infinity
    for (let i = 0; i < grid.n; i++) {
      if (map.heights[i] < 20) continue
      const d = (grid.px[i] - x) ** 2 + (grid.py[i] - y) ** 2
      if (d < best) { best = d; cell = i }
    }
    assert(cell >= 0)
    return {name: p.name, index: p.nationIndex, cell}
  })
  const rebels = pins.filter(p => p.index === 7)
  assert.deepEqual(rebels.map(p => p.name), ['范阳', '柳城', '渔阳'])
  const protectedCells = new Set(pins.filter(p => p.index !== 7).map(p => p.cell))
  // One neighbour ring at 20k. Scale the radius by linear grid resolution at HD.
  // These are map markers around the garrisons, not a claimed exact frontier.
  const rings = Math.ceil(Math.sqrt(grid.n / 19928))
  const ownerMask = old.ownerMask.slice()
  const eligible = i => (old.ownerMask[i] === 0 || old.ownerMask[i] === 7)
    && map.heights[i] >= 20 && !protectedCells.has(i)
  let frontier = rebels.map(p => p.cell)
  assert(frontier.every(eligible), 'Refusing to overwrite another polity or off-map cell')
  const marked = new Set(frontier)
  for (let depth = 0; depth < rings; depth++) {
    const next = []
    for (const cell of frontier) {
      for (let j = grid.starts[cell]; j < grid.starts[cell + 1]; j++) {
        const i = grid.adj[j]
        if (eligible(i) && !marked.has(i)) { marked.add(i); next.push(i) }
      }
    }
    frontier = next
  }
  for (const i of marked) ownerMask[i] = 7
  for (const p of pins) assert.equal(ownerMask[p.cell], p.index, p.name)
  const counts = new Array(8).fill(0)
  for (let i = 0; i < grid.n; i++) {
    const c = ownerMask[i]
    assert.equal(c === -1, map.heights[i] < 20)
    if (grid.n === 19928) assert.equal(old.popDensity[i] === 0, c === -1)
    assert(c >= -2 && c < 8)
    if (c >= 0) counts[c]++
    if (c !== old.ownerMask[i]) assert(c === 7 && old.ownerMask[i] === 0)
  }
  assert(Math.min(...counts) >= 6)
  const mask = { ...old, nationCount: 8, ownerMask }
  return {mask, pins, counts, rings}
}

export function buildTang755(input, atlas, grid, map) {
  const original = parseLGHS(input)
  assert.equal(original.cellCount, grid.n)
  const old = original.scenarios.find(s => s.id === id)
  const {mask, pins, counts, rings} = repairTang755(old, grid, map)
  const replace = (scenarios, item) => scenarios.map(s => s.id === id ? item : s)
  const gis = encodeLGHS(grid.n, replace(original.scenarios, mask))
  const changed = mask.ownerMask.filter((c, i) => c !== old.ownerMask[i]).length
  const stats = {cells: grid.n, rings, changed, counts, pins,
    absent: mask.ownerMask.filter(c => c === -2).length,
    existingDensityErrors: mask.popDensity.filter((v, i) => (v === 0) !== (map.heights[i] < 20)).length}
  assert.deepEqual(parseLGHS(gis).scenarios, replace(original.scenarios, mask))
  if (!atlas) return {gis, stats}
  assert.equal(grid.n, 19928)
  const originalCore = decodeLGG2(atlas)
  // Follow build-core-atlas.mjs for Tang only. Preserve the other 37 anchor tables.
  const seen = new Set()
  const filtered = anchors.filter(a => {
    if (!a.name || seen.has(a.name) || !Number.isFinite(a.lon) || !Number.isFinite(a.lat)
      || a.lon < map.lonMin || a.lon > map.lonMax || a.lat < map.latMin || a.lat > map.latMax) return false
    seen.add(a.name)
    return true
  })
  const core = encodeLGG2({...originalCore, scenarios: replace(originalCore.scenarios, {...mask, anchors: filtered})})
  const verified = decodeLGG2(core)
  assert.deepEqual(verified.scenarios.filter(s => s.id !== id), originalCore.scenarios.filter(s => s.id !== id))
  assert.deepEqual(verified.scenarios.find(s => s.id === id), {...mask, anchors: filtered})
  return {gis, core, stats}
}

if (process.argv[1] && pathToFileURL(path.resolve(process.argv[1])).href === import.meta.url) {
  const output = process.argv[2]
  const tier = process.argv[3] ?? '20k'
  assert(output && ['20k', '60k', '120k'].includes(tier), 'Expected destination directory and optional tier')
  const base = tier === '20k'
  const dir = base ? 'ios-native/Resources/HistoricalAtlas' : '.autopilot/hotpack-v7-build/HDMeshes'
  const suffix = base ? '' : '_' + tier
  const filename = 'scenarios_gis' + suffix + '.bin'
  const read = name => fs.readFileSync(path.join(dir, name))
  const start = performance.now()
  const grid = parseGrid20k(read(base ? '../World/grid20k.bin' : tier + '/grid' + tier + '.bin'))
  const map = parseLGAB(read('basemaps' + suffix + '.bin')).basemaps.get(spec.region)
  const name = 'atlas_core_v2.lgg2'
  const result = buildTang755(read(filename), base ? read(name) : null, grid, map)
  const again = buildTang755(result.gis, result.core, grid, map)
  assert(result.gis.equals(again.gis) && (!base || result.core.equals(again.core)))
  assert.equal(again.stats.changed, 0)
  fs.mkdirSync(output,{recursive:true})
  fs.writeFileSync(path.join(output, filename), result.gis)
  if (base) fs.writeFileSync(path.join(output, name), result.core)
  console.log(JSON.stringify({...result.stats, idempotent: true, ms: Math.round(performance.now() - start)}, null, 2))
}
