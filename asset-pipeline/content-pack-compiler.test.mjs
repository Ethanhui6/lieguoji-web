import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { encodeLGCP, decodeLGCP, extractEventsFromSwiftSource } from './content-pack-compiler.mjs';

const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

test('encodeLGCP and decodeLGCP round-trip with SHA-256 integrity and tamper rejection', () => {
  const payload = {
    packVersion: 1,
    packId: 'test_mod_v1',
    events: [{ id: 'ev_1', title: '测试事件', triggerYear: 1936 }],
  };
  const { buffer, sha256 } = encodeLGCP({ kind: 'events', packId: 'test_mod_v1', payloadObject: payload });
  assert.equal(buffer.subarray(0, 4).toString('ascii'), 'LGCP');
  assert.equal(sha256.length, 64);

  const decoded = decodeLGCP(buffer);
  assert.equal(decoded.kind, 'events');
  assert.equal(decoded.packId, 'test_mod_v1');
  assert.equal(decoded.sha256, sha256);
  assert.deepEqual(decoded.payload, payload);

  // Flip 1 bit inside payload and confirm SHA-256 strictly rejects tampered pack
  const tampered = Buffer.from(buffer);
  tampered[35] ^= 0x01;
  assert.throws(() => decodeLGCP(tampered), /SHA-256/);
});

test('bundled official historical_events_v1.lgcp and historical_roster_v1.lgcp decode cleanly and match manifest', () => {
  const packsDir = path.join(REPO_ROOT, 'ios-native', 'Resources', 'ContentPacks');
  const spmPacksDir = path.join(REPO_ROOT, 'ios-native', 'Core', 'Sources', 'LieguojiCore', 'Resources', 'ContentPacks');
  const manifest = JSON.parse(fs.readFileSync(path.join(packsDir, 'manifest.json'), 'utf8'));
  assert.equal(manifest.format, 'LGCP');
  assert.equal(manifest.packs.length, 2);
  assert.deepEqual(manifest.packs.map(p => p.kind).sort(), ['events', 'roster']);

  for (const entry of manifest.packs) {
    const appBuf = fs.readFileSync(path.join(packsDir, entry.file));
    const spmBuf = fs.readFileSync(path.join(spmPacksDir, entry.file));
    assert.ok(appBuf.equals(spmBuf), `SPM 与 App 包内 ${entry.file} 必须逐字节一致`);
    assert.equal(appBuf.length, entry.bytes);
    const decoded = decodeLGCP(appBuf);
    assert.equal(decoded.sha256, entry.sha256);
    assert.equal(decoded.kind, entry.kind);
    if (entry.kind === 'events') {
      const { coreEvents, v23Events } = decoded.payload;
      assert.equal(coreEvents.length, entry.coreEventCount);
      assert.equal(v23Events.length, entry.v23EventCount);
      assert.equal(coreEvents.length, 454);
      assert.equal(v23Events.length, 454);
      const allIds = [...coreEvents, ...v23Events].map(e => e.id);
      assert.equal(new Set(allIds).size, allIds.length, '核心与扩展事件不应重号');
      const expandedIds = new Set(v23Events.map(e => e.id));
      for (const id of [
        'jw650_pyongyang_1894', 'jw650_shimonoseki_talks', 'jw650_petition_1895', 'jw650_wuxu_coup',
        'v650_jp_eiroku', 'v650_jp_yoshihide', 'v650_jp_hojo',
      ]) assert.ok(expandedIds.has(id), `扩展包缺少事件 ${id}`);
    } else if (entry.kind === 'roster') {
      assert.equal(Object.keys(decoded.payload.scenarios).length, entry.scenarioCount);
      assert.equal(Object.values(decoded.payload.scenarios).flat().length, entry.nationCount);
      assert.equal(Object.keys(decoded.payload.scenarios).length, 38);
      assert.equal(decoded.payload.scenarios.china_1937.length, 19);
      assert.equal(decoded.payload.scenarios.ww2_eve_1936.length, 28);
      assert.equal(decoded.payload.scenarios.sengoku_1560.length, 24);
      assert.equal(decoded.payload.scenarios.coldwar_1950.length, 28);
      assert.equal(decoded.payload.scenarios.rome_218bce.length, 10);
      assert.equal(decoded.payload.scenarios.cuban_1962.length, 14);
    }
  }
});

test('extractEventsFromSwiftSource parses nested EventCondition AST losslessly', () => {
  const sample = `
    EventSpec(
      id: "sample_ev",
      scenarioIds: ["ww2_europe_1939"],
      triggerYear: 1940, triggerMonth: 5, minDay: 20,
      title: "测试战役", headline: "副标题", dateLabel: "1940年5月",
      body: "正文", effectSummary: "效果", illustration: "diplomacy",
      actorSpecId: "germany", targetSpecId: "france",
      choices: [
        Choice(title: "出击", subtitle: "史实", isHistorical: true, effectCode: "war:germany:france")
      ],
      requireAtWar: ("germany", "france"),
      conditions: [.allOf([.atWar("germany", "france"), .occupiedRatio(attackerSpec: "germany", victimSpec: "france", minRatio: 0.25)])],
      maxYear: 1944,
      allowDeadTarget: true
    )
  `;
  const [ev] = extractEventsFromSwiftSource(sample);
  assert.equal(ev.id, 'sample_ev');
  assert.deepEqual(ev.requireAtWar, ['germany', 'france']);
  assert.equal(ev.conditions[0].type, 'allOf');
  assert.equal(ev.conditions[0].children[1].minRatio, 0.25);
  assert.equal(ev.allowDeadTarget, true);
});
