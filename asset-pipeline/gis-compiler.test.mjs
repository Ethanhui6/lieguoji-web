import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {
  CANONICAL_STRAITS,
  ANCHOR_ROLE,
  rasterizePolygonsToGrid,
  encodeLGG2,
  decodeLGG2,
  compileGISPack,
} from './gis-compiler.mjs';
import { verifyFileMagic } from './pipeline.mjs';

test('rasterizePolygonsToGrid assigns owners, water cells, and population hubs deterministically', () => {
  const sites = [
    [116.4, 39.9], // 华北陆地（国家 0）
    [121.5, 31.2], // 江南陆地（国家 1）
    [120.0, 24.5], // 海峡海域（海平面以下，owner=-1）
    [121.0, 24.0], // 台湾岛陆地（国家 2）
  ];
  const heights = Uint8Array.from([60, 45, 10, 72]);
  const polygons = [
    { nationIndex: 0, priority: 1, ring: [[110, 35], [122, 35], [122, 43], [110, 43]] },
    { nationIndex: 1, priority: 2, ring: [[115, 28], [123, 28], [123, 34], [115, 34]] },
    { nationIndex: 2, priority: 3, ring: [[120.2, 22.0], [122.0, 22.0], [122.0, 25.5], [120.2, 25.5]] },
  ];
  const popHubs = [{ lon: 116.4, lat: 39.9, radiusDeg: 2.0, peak: 180 }];
  const r1 = rasterizePolygonsToGrid({ sites, heights, polygons, popHubs });
  const r2 = rasterizePolygonsToGrid({ sites, heights, polygons, popHubs });

  assert.deepEqual([...r1.ownerMask], [0, 1, -1, 2]);
  assert.deepEqual([...r1.ownerMask], [...r2.ownerMask]);
  assert.deepEqual([...r1.popDensity], [...r2.popDensity]);
  assert.equal(r1.popDensity[2], 0);
  assert.ok(r1.popDensity[0] > r1.popDensity[1]);
});

test('encodeLGG2 and decodeLGG2 round-trip basemaps, scenarios, anchors, and canonical straits', () => {
  const cellCount = 6;
  const spec = {
    cellCount,
    basemaps: [
      {
        name: 'china',
        lonMin: 73.0,
        lonMax: 136.0,
        latMin: 17.5,
        latMax: 54.0,
        pad: 0.025,
        heights: Uint8Array.from([12, 40, 88, 120, 15, 65]),
      },
    ],
    scenarios: [
      {
        id: 'china_1931',
        region: 'china',
        nationCount: 6,
        ownerMask: Int8Array.from([-1, 0, 1, 2, -1, 3]),
        popDensity: Uint8Array.from([0, 120, 210, 95, 0, 140]),
        anchors: [
          { name: '南京', nationIndex: 0, role: 'capital', lon: 118.78, lat: 32.04 },
          { name: '台北', nationIndex: 3, role: 'port', lon: 121.56, lat: 25.04 },
        ],
      },
    ],
    straits: [...CANONICAL_STRAITS],
  };

  const buf1 = encodeLGG2(spec);
  const buf2 = encodeLGG2(spec);
  assert.ok(buf1.equals(buf2), 'LGG2 binary encoding must be 100% deterministic');

  const dec = decodeLGG2(buf1);
  assert.equal(dec.version, 2);
  assert.equal(dec.cellCount, cellCount);
  assert.equal(dec.basemaps.length, 1);
  assert.equal(dec.basemaps[0].name, 'china');
  assert.deepEqual([...dec.basemaps[0].heights], [12, 40, 88, 120, 15, 65]);
  assert.equal(dec.scenarios.length, 1);
  assert.deepEqual([...dec.scenarios[0].ownerMask], [-1, 0, 1, 2, -1, 3]);
  assert.deepEqual([...dec.scenarios[0].popDensity], [0, 120, 210, 95, 0, 140]);
  assert.equal(dec.scenarios[0].anchors.length, 2);
  assert.equal(dec.scenarios[0].anchors[0].name, '南京');
  assert.equal(dec.scenarios[0].anchors[0].role, ANCHOR_ROLE.capital);
  assert.equal(dec.scenarios[0].anchors[1].role, ANCHOR_ROLE.port);
  assert.equal(dec.straits.length, CANONICAL_STRAITS.length);
  assert.equal(dec.straits[0].id, 'taiwan_strait');
  assert.equal(dec.straits[0].navalBlockadeSensitive, true);

  // 篡改单字节必须触发 SHA-256 校验失败
  const corrupted = Buffer.from(buf1);
  corrupted[30] ^= 0x01;
  assert.throws(() => decodeLGG2(corrupted), /LGG2_CHECKSUM_MISMATCH/);

  // 错误魔数必须拒绝
  const badMagic = Buffer.from(buf1);
  badMagic[0] = 0x58;
  assert.throws(() => decodeLGG2(badMagic), /LGG2_BAD_MAGIC/);

  // 截断缓冲必须拒绝
  assert.throws(() => decodeLGG2(buf1.subarray(0, 20)), /LGG2_TRUNCATED/);
});

test('compileGISPack writes valid .lgg2 + manifest and pipeline verifyFileMagic validates it', () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'lgj-lgg2-'));
  try {
    const inputPath = path.join(tmp, 'spec.json');
    const outBin = path.join(tmp, 'atlas_test.lgg2');
    const outManifest = path.join(tmp, 'atlas_test.manifest.json');
    fs.writeFileSync(inputPath, JSON.stringify({
      cellCount: 4,
      basemaps: [
        { name: 'china', lonMin: 73, lonMax: 136, latMin: 17.5, latMax: 54, heights: [50, 60, 10, 75] },
      ],
      sitesByRegion: {
        china: [[116.4, 39.9], [121.5, 31.2], [120.0, 24.5], [121.2, 24.2]],
      },
      scenarios: [
        {
          id: 'test_sc',
          region: 'china',
          nationCount: 2,
          polygons: [
            { nationIndex: 0, ring: [[110, 30], [123, 30], [123, 43], [110, 43]] },
            { nationIndex: 1, ring: [[120.2, 22], [122, 22], [122, 26], [120.2, 26]] },
          ],
          anchors: [{ name: '北平', nationIndex: 0, role: 'capital', lon: 116.4, lat: 39.9 }],
        },
      ],
    }));

    const manifest = compileGISPack({ inputPath, outBinPath: outBin, outManifestPath: outManifest });
    assert.equal(manifest.format, 'LGG2');
    assert.equal(manifest.cellCount, 4);
    assert.equal(manifest.straitCount, CANONICAL_STRAITS.length);
    assert.equal(verifyFileMagic(outBin).ok, true);

    const decoded = decodeLGG2(fs.readFileSync(outBin));
    assert.deepEqual([...decoded.scenarios[0].ownerMask], [0, 0, -1, 1]);

    const fakePath = path.join(tmp, 'fake.lgg2');
    fs.writeFileSync(fakePath, Buffer.from('NOPE_NOT_LGG2'));
    assert.equal(verifyFileMagic(fakePath).ok, false);
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});
