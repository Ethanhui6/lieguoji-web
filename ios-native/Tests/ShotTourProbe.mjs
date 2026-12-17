// node --test ios-native/Tests/ShotTourProbe.mjs
// node ios-native/Tests/ShotTourProbe.mjs --audit <unpacked simulator screenshots>
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { test } from 'node:test';

const modern = ['rifleman', 'armored_car', 'tank', 'battleship', 'steam_transport', 'harbor_pier', 'industrial_station'];
const tang = ['foot', 'heavy_cavalry', 'horse_archer', 'west_foot', 'islamic_foot', 'samurai', 'archer', 'war_elephant',
  'halberdier', 'musketeer', 'field_cannon', 'steppe_indian_foot', 'junk_warship', 'galleon', 'merchant_ship',
  'tank', 'battleship', 'wharf', 'harbor_pier', 'islamic_bazaar', 'classical_forum', 'east_asian_kura'];
const names = [...modern.map(n => '52f-' + n), ...tang.map(n => '55l-' + n),
  '55k-wenzhou', '55k-huzhou', '52a-shanghai', '52b-hong-kong', '52b-nanjing', '52c-summit', '52d-army', '52e-fleet'];
const required = ['03-world', '50-scenario-918', '54-scenario-ww2', '56a-atlas-japan', '56b-atlas-europe', '56c-atlas-world'];

function checkTarget(name, row, hasPNG) {
  assert.ok(row && row.status && !['not-reached', 'waiting-for-frame', 'awaiting-host'].includes(row.status),
    name + ' missing outcome');
  assert.equal(row.stage, name.startsWith('55') ? -1 : 1, name + ' wrong scenario');
  assert.equal(row.status === 'acknowledged', hasPNG, name + ' marker/PNG mismatch');
  if (!hasPNG) return;
  assert.ok(row.attempts >= 1 && row.attempts <= 3 && row.candidates >= row.attempts, name + ' invalid attempt count');
  assert.ok(row.camera?.length === 4 && row.point?.length === 2 && [...row.camera, ...row.point].every(Number.isFinite));
  const [x, y, scale, pitch] = row.camera;
  assert.ok(Math.abs(scale - 34) < 0.25 && pitch > 0.02 && Math.hypot(x - row.point[0], y - row.point[1]) < 0.65,
    name + ' camera missed target');
}

function audit(dir) {
  const read = name => JSON.parse(readFileSync(join(dir, name + '.json'), 'utf8'));
  const report = read('visual-review').closeups;
  const fingerprints = new Map();
  const found = new Set();
  const worlds = new Map();
  for (const name of [...required, ...names]) {
    const file = join(dir, name + '.png');
    const present = existsSync(file);
    if (report && names.includes(name)) {
      const item = report.targets[name];
      checkTarget(name, item, present);
      assert.ok(item.world && (!worlds.has(item.stage) || worlds.get(item.stage) === item.world),
        name + ' mixed worlds within one stage');
      worlds.set(item.stage, item.world);
    }
    if (!present) continue;
    const png = readFileSync(file);
    assert.ok(png.length > 32 && png.subarray(0, 8).toString('hex') === '89504e470d0a1a0a', name + ' invalid PNG');
    const hash = createHash('sha256').update(png).digest('hex');
    assert.ok(!fingerprints.has(hash), name + ' duplicates ' + fingerprints.get(hash));
    fingerprints.set(hash, name);
    found.add(name);
  }
  const count = prefix => [...found].filter(name => name.startsWith(prefix)).length;
  console.log('52f', count('52f-') + '/7', '55l', count('55l-') + '/22',
    '56', count('56') + '/3', 'finished', read('tour-status').finished,
    'end', report?.reason ?? 'legacy-no-outcomes', report?.lastAcknowledged ?? '');
  for (const name of names.filter(n => !found.has(n))) console.log(name, report?.targets[name]?.status ?? 'unknown');
  assert.ok(report, 'Legacy evidence has no per-target receipts. Missing files cannot be diagnosed from PNGs alone.');
  assert.equal(read('tour-status').finished, true);
  assert.equal(report.stage, 2);
  assert.equal(report.reason, 'completed');
  assert.notEqual(worlds.get(-1), worlds.get(1), 'same world for Tang and 1931');
  assert.ok(['54-scenario-ww2', '54a-modern-harbour'].includes(report.lastAcknowledged));
  assert.deepEqual(required.filter(name => !found.has(name)), []);
}

if (process.argv[2] === '--audit') {
  audit(process.argv[3]);
} else {
  test('political map source years match the terrain compiler, including shared reference maps', () => {
    const compiler = readFileSync(new URL('../../scripts/bake-real-world-gis-v4212.mjs', import.meta.url), 'utf8');
    const view = readFileSync(new URL('../App/HistoricalWorkshopViews.swift', import.meta.url), 'utf8');
    const epochs = compiler.split('const epochs = {')[1].split('};')[0];
    const expected = new Map([...epochs.matchAll(/(\w+):\s*(\d{4})/g)].map(([, sc, year]) => [sc, year]));
    const actual = new Map();
    const source = readFileSync(new URL('../Core/Sources/LieguojiCore/02_GeographyGIS/HistoricalBoundarySources.swift', import.meta.url), 'utf8');
    assert.match(view, /HistoricalBoundarySources\.note\(for: scenario\)/);
    for (const [, id, year] of source.matchAll(/case \("(\w+)", \d+\):\s*return "[^"\n]*?政区参考 (\d{4}) 年/g)) {
      actual.set(id, year);
    }
    assert.equal(expected.size, 9);
    assert.deepEqual(actual, expected);
    assert.match(source, /"ww1_1914", 1914\):\s*return "[^"]*留白不代表中立/);
    assert.match(source, /"europe_1944", 1944\):\s*return "[^"]*维斯岛/);
    assert.match(source, /"modern_2025", 2025\):\s*return "[^"]*朝鲜未参演/);
  });
  test('the two scenario lists resolve to the original 7 and 22 asset names', () => {
    const script = readFileSync(new URL('../App/ShotTour.swift', import.meta.url), 'utf8');
    const assets = readFileSync(new URL('../Render/StudyGeometry.swift', import.meta.url), 'utf8');
    const ids = new Map([...assets.matchAll(/case \.(\w+): return "(\w+)"/g)].map(([, k, v]) => [k, v]));
    for (const [key, expected] of [['studies1931', modern], ['tangStudies', tang]]) {
      const list = script.split('let ' + key + ': [StudyKind] = [')[1].split(']')[0];
      assert.deepEqual([...list.matchAll(/\.(\w+)/g)].map(([, kind]) => ids.get(kind)), expected);
    }
    assert.ok(script.indexOf('await captureRegionalAtlases()') < script.indexOf('await model.generate(options)'));
    for (const name of required) assert.ok(script.includes('"' + name + '"'), name);
  });
  test('missing models and late or incorrect frames cannot count as screenshots', () => {
    const name = '52f-tank';
    const item = { stage: 1, status: 'acknowledged', candidates: 3, attempts: 2, point: [12, 20], camera: [12.1, 20, 34, 0.66] };
    checkTarget(name, item, true);
    checkTarget(name, { stage: 1, status: 'no-matching-unit' }, false);
    assert.throws(() => checkTarget(name, item, false), /mismatch/);
    assert.throws(() => checkTarget(name, { ...item, status: 'not-submitted' }, true), /mismatch/);
    assert.throws(() => checkTarget(name, { ...item, stage: -1 }, true), /scenario/);
    assert.throws(() => checkTarget(name, { ...item, camera: [12, 21, 34, 0.66] }, true), /camera/);
    assert.throws(() => checkTarget(name, { ...item, status: 'not-reached' }, false), /missing/);
  });
  test('43.5.3 visual layering receipts, three-frame audit, and release-note parity stay intact', () => {
    const policy = readFileSync(new URL('../Render/CombatLayerPolicy.swift', import.meta.url), 'utf8');
    const tour = readFileSync(new URL('../App/ShotTour.swift', import.meta.url), 'utf8');
    assert.match(policy, /harbourCornerProtectionRadius:\s*Float\s*=\s*1\.85/);
    assert.match(policy, /enum LayerZ/);
    assert.match(policy, /func airFlakLiftPx/);
    assert.match(tour, /report\["layerAudit"\]/);
    assert.match(tour, /"threeFrames"/);
    assert.match(tour, /"troopHit"/);
    assert.match(tour, /harbourShorelineReceipt/);
    const appNotes = readFileSync(new URL('../Resources/Catalog/release_notes.json', import.meta.url), 'utf8');
    const srvNotes = readFileSync(new URL('../../server-deploy/platform/release_notes.json', import.meta.url), 'utf8');
    assert.equal(appNotes, srvNotes, 'app and server release_notes.json must match');
    const parsed = JSON.parse(appNotes);
    const forbidden = /\b(CALayer|MTLBuffer|SIMD[234]|struct |func |swiftc|precondition)\b/;
    for (const item of parsed.slice(0, 10)) {
      assert.ok(item.version && item.build && Array.isArray(item.lines) && item.lines.length > 0, 'valid release note item');
      for (const text of item.lines) {
        assert.ok(typeof text === 'string' && text.length > 0 && !forbidden.test(text), 'release note must stay player-friendly: ' + text);
      }
    }
  });
}
