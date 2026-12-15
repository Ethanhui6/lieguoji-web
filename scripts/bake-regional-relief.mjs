// Run with Node.js. The optional directory holds previously fetched DAP2 files.
// Store one byte per sample, south to north. Coastline polygons decide land vs water.
import assert from 'node:assert/strict';
import { Buffer } from 'node:buffer';
import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { join } from 'node:path';

const layers = [
  ['global', -180, 180, -90, 90, 12, 'e2690de87938dfd530d141598b48eaab445d4e2180f698a53e45f5e3c30ddd59'],
  ['eur', -26, 155, -13, 73, 6, 'b10598103939f94127beaa01073b1b9c5c0a3173f14dda0ce7896ec8ea0191c3'],
  ['jp', 128, 147, 29, 47, 2, 'b9d7b8d322dc3cbceff0c061e5c398581565c81c1c3d7772b842182d95a7e05f'],
];
for (const [key, west, east, south, north, step, sha] of layers) {
  const query = 'altitude[' + (south + 90) * 60 + ':' + step + ':' + (north + 90) * 60 +
    '][' + (west + 180) * 60 + ':' + step + ':' + (east + 180) * 60 + ']';
  const url = 'https://coastwatch.pfeg.noaa.gov/erddap/griddap/etopo180.dods?' + encodeURIComponent(query);
  const raw = process.argv[2] ? readFileSync(join(process.argv[2], key + '-etopo.dods'))
    : execFileSync(process.platform === 'win32' ? 'curl.exe' : 'curl',
      ['--compressed', '--max-time', '100', '--retry', '2', '-fsSL', url], { maxBuffer: 8_000_000 });
  assert.equal(createHash('sha256').update(raw).digest('hex'), sha, url);
  const body = raw.subarray(raw.indexOf('Data:\n') + 6);
  const cols = 1 + (east - west) * 60 / step, rows = 1 + (north - south) * 60 / step;
  assert.equal(body.readUInt32BE(0), rows * cols);
  assert.equal(body.readUInt32BE(4), rows * cols);
  const relief = Buffer.alloc(rows * cols);
  for (let i = 0; i < relief.length; i++) {
    const z = body.readInt32BE(8 + i * 4);
    assert.ok(z >= -12000 && z < 9200);
    relief[i] = z < 0 ? Math.max(0, Math.round(19 - Math.sqrt(-z / 18)))
      : Math.min(95, Math.round(22 + Math.min(10, z / 40) + Math.max(0, z - 400) / 65));
  }
  writeFileSync(new URL('../ios-native/Resources/HistoricalAtlas/Coasts/' + key + '.dem', import.meta.url), relief);
  console.log(key, cols, rows, createHash('sha256').update(relief).digest('hex'));
}
