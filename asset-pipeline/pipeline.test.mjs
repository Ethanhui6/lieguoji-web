import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {
  auditDirectory,
  buildManifest,
  signAwsV4,
  uploadS3Compatible,
  validateEventPackDAG,
  validateScenarioPack,
} from './pipeline.mjs';

test('validateEventPackDAG accepts valid multi-step DAG and rejects cycles', () => {
  const valid = {
    packVersion: 1,
    packId: 'test_ok',
    events: [
      {
        id: 'ev_step_1',
        scenarioIds: ['china_1931'],
        triggerYear: 1932,
        triggerMonth: 1,
        choices: [{ title: 'A', isHistorical: true, effectCode: 'ack' }],
      },
      {
        id: 'ev_step_2',
        scenarioIds: ['china_1931'],
        triggerYear: 1933,
        triggerMonth: 1,
        requiresEvent: 'ev_step_1',
        choices: [{ title: 'B', isHistorical: true, effectCode: 'ack' }],
      },
    ],
  };
  const rOk = validateEventPackDAG(valid);
  assert.equal(rOk.ok, true);
  assert.equal(rOk.eventCount, 2);
  assert.equal(rOk.maxDepth, 1);

  const cyclic = {
    packVersion: 1,
    packId: 'test_cyc',
    events: [
      { id: 'c1', scenarioIds: ['china_1931'], requiresEvent: 'c2', choices: [{ title: 'x' }] },
      { id: 'c2', scenarioIds: ['china_1931'], requiresEvent: 'c1', choices: [{ title: 'y' }] },
    ],
  };
  const rBad = validateEventPackDAG(cyclic);
  assert.equal(rBad.ok, false);
  assert.ok(rBad.errors.some((e) => e.startsWith('dag_cycle:')));
});

test('validateScenarioPack checks nation uniqueness and war references', () => {
  const good = {
    packVersion: 1,
    scenarios: [
      {
        id: 'test_sc',
        region: 'mediterranean',
        nations: [
          { id: 'rome', name: '罗马共和国', capitalName: '罗马' },
          { id: 'carthage', name: '迦太基', capitalName: '迦太基' },
        ],
        wars: [{ attackerId: 'carthage', defenderId: 'rome', casusBelli: '布匿战争' }],
      },
    ],
  };
  assert.equal(validateScenarioPack(good).ok, true);

  const bad = {
    packVersion: 1,
    scenarios: [
      {
        id: 'bad_sc',
        region: 'mars',
        nations: [{ id: 'a', name: '甲', capitalName: '京' }],
      },
    ],
  };
  assert.equal(validateScenarioPack(bad).ok, false);
});

test('auditDirectory + buildManifest + uploadS3Compatible dry-run prioritize COS/R2 CDN', async () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'lgj-asset-pipe-'));
  try {
    const root = path.join(tmp, 'root');
    const content = path.join(tmp, 'content');
    fs.mkdirSync(path.join(root, 'EraUnits'), { recursive: true });
    fs.mkdirSync(content, { recursive: true });
    // minimal valid PNG header
    fs.writeFileSync(path.join(root, 'EraUnits', 'unit_test.png'), Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 0]));
    fs.writeFileSync(path.join(content, 'hot-rules.json'), JSON.stringify({ version: 38 }));

    const audit = auditDirectory({ rootDir: root, contentDir: content });
    assert.equal(audit.ok, true);
    assert.equal(audit.totalFiles, 2);

    const manifest = buildManifest({
      rootDir: root,
      contentDir: content,
      packVersion: 15,
      cdnBase: 'https://assets.lieguoji.example/hotpack-v15',
    });
    assert.equal(manifest.packVersion, 15);
    assert.equal(manifest.files.length, 2);
    assert.ok(manifest.files[0].cdnUrls[0].startsWith('https://assets.lieguoji.example/hotpack-v15/'));

    const headers = signAwsV4({
      method: 'PUT',
      url: 'https://cos.ap-guangzhou.myqcloud.com/lieguoji-assets/hotpack-v15/Content/hot-rules.json',
      region: 'ap-guangzhou',
      accessKeyId: 'AKIDTEST123456',
      secretAccessKey: 'SECRETTEST123456',
      payloadHash: 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      nowDate: new Date('2026-12-04T00:00:00.000Z'),
    });
    assert.ok(headers.Authorization.startsWith('AWS4-HMAC-SHA256 Credential=AKIDTEST123456/20261204/ap-guangzhou/s3/aws4_request'));

    const sync = await uploadS3Compatible({
      rootDir: root,
      contentDir: content,
      bucket: 'lieguoji-assets',
      endpoint: 'https://cos.ap-guangzhou.myqcloud.com',
      region: 'ap-guangzhou',
      prefix: 'hotpack-v15',
      dryRun: true,
    });
    assert.equal(sync.ok, true);
    assert.equal(sync.totalFiles, 2);
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});
