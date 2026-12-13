import {Buffer} from 'node:buffer';
import test from 'node:test';
import assert from 'node:assert/strict';
import {sampleSheet,validateSheets,validateHubContent} from './check-native-appearance.mjs';

const black={light:0.019,redMinusBlue:3.7,greenMinusRed:-0.4};
const warm={light:0.94,redMinusBlue:6.8,greenMinusRed:-2.8};
const jade={light:0.95,redMinusBlue:-3.4,greenMinusRed:4.7};
test('appearance gate accepts independent light and dark sheets',()=>{
  assert.doesNotThrow(()=>validateSheets(black,warm,jade));
});
test('appearance gate catches the build 352 dark sheet under a light title',()=>{
  assert.throws(()=>validateSheets(black,{...black,light:0.0189},jade),/白纸金线/);
});
test('two identical light palettes and swapped appearances are not sufficient',()=>{
  assert.throws(()=>validateSheets(black,warm,warm),/主色/);
  assert.throws(()=>validateSheets(black,jade,warm),/主色/);
  assert.throws(()=>validateSheets(warm,warm,jade),/烟墨金/);
  assert.throws(()=>validateSheets(black,warm,black),/青碧舆图/);
  assert.throws(()=>sampleSheet(Buffer.alloc(30)),/PNG/);
});

test('a tab title or one changing pixel cannot stand in for opening downloads',()=>{
  const a=Array(3000).fill(24), b=a.slice();
  assert.throws(()=>validateHubContent(a,b),/内容重复/);
  b[18]=192;
  assert.throws(()=>validateHubContent(a,b),/内容重复/);
  b.fill(192,60,150);
  assert.doesNotThrow(()=>validateHubContent(a,b));
  assert.throws(()=>validateHubContent(a,[]),/无法比较/);
});
