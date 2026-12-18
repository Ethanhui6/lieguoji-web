// Run from the repository root with node ios-native/Tests/SoundEffectQueueProbe.mjs <scratch-folder>.
// Extract the two shipping playSfx entry points. Both run against the same portable WAV reader.
// This measures caller blocking and request lifetime, not AVFoundation or iPhone frame time.
import assert from 'node:assert/strict'
import { readFileSync, mkdirSync, writeFileSync } from 'node:fs'
import { execFileSync } from 'node:child_process'
import path from 'node:path'
const [folder, baseline = '5037d011'] = process.argv.slice(2)
assert(folder && /^[0-9a-f]{7,40}$/.test(baseline), 'Supply an output directory and optional pre-change commit.')
const dir = path.resolve(folder)
mkdirSync(dir, {recursive:true})
const source = 'ios-native/App/Feel.swift'
const read = file => readFileSync(file, 'utf8').replaceAll('\r', '')
function playMethod(code) {
    const start = code.indexOf('    func playSfx(')
    const end = code.indexOf('    func tap()', start)
    assert(start >= 0 && end > start, 'Review current SFX method boundaries')
    return code.slice(start, end)
}
const oldPlay = playMethod(execFileSync('git',['show', baseline + ':' + source],{encoding:'utf8'}).replaceAll('\r',''))
const newPlay = playMethod(read(source))
assert(oldPlay.includes('ensureSfxEngine()') && oldPlay.includes('loadSfxBuffer(sound)'))
assert(newPlay.includes('effects.play(') && !/AVAudio|fileExists|resourceURL|\.sync\s*\{/.test(newPlay))
const view = read('ios-native/App/GameView.swift')
assert.equal(view.split('defer { GameFeel.shared.scrollOpen() }').length - 1,2)
assert.equal(view.split('GiltTransitions.pageSlide(backward: backward, reduceMotion: reduceMotion)').length - 1,2)
assert(view.includes('reduceMotion ? .opacity : .move(edge: .trailing)'))
// Reduced motion uses the short fade in place of the panel's slide.
assert(view.includes('.animation(reduceMotion ? GiltMotion.fade : Motion.panel, value: sideKey != nil)'))
const compiled = read('ios-native/Tests/SoundEffectQueueProbe.swift')
    .replace('// LEGACY_ENTRY', oldPlay)
    .replace('// CURRENT_ENTRY', newPlay)
writeFileSync(path.join(dir,'Probe.swift'),compiled)
writeFileSync(path.join(dir,'SoundEffectQueue.swift'),read('ios-native/App/SoundEffectQueue.swift'))
const exe = process.platform === 'win32' ? 'SoundProbe.exe' : 'SoundProbe'
execFileSync('swiftc',['-swift-version','6','-strict-concurrency=complete','-warnings-as-errors','-O','-parse-as-library',
    'SoundEffectQueue.swift','Probe.swift','-o',exe],{cwd:dir,stdio:'inherit'})
console.log('baseline=' + baseline + '  simulated audio output + packaged WAV data')
execFileSync(path.join(dir,exe),[path.resolve('ios-native/Resources/Audio')],{cwd:dir,stdio:'inherit'})
