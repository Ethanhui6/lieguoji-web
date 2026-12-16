// Emit the actual coordinator branches for a CPU-only scheduling comparison.
// Pass a scratch directory. The probe supplies display, controller and Metal notification sinks.
import { execFileSync } from 'node:child_process';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const [out, base = '68b2e620'] = process.argv.slice(2);
if (!out || !/^[a-f0-9]{7,40}$/.test(base)) throw new Error('Supply a scratch directory and optional hexadecimal baseline commit');
const view = 'ios-native/Render/MapView.swift';
const old = execFileSync('git', ['show', base + ':' + view], { encoding: 'utf8' }).replaceAll('\r', '');
const now = readFileSync(view, 'utf8').replaceAll('\r', '');
function body(source, start, end) {
    const first = source.indexOf('        private func ' + start);
    const last = source.indexOf(end, first);
    if (first < 0 || last < 0) throw new Error('Review the scheduling probe boundary at ' + start);
    return source.slice(first, last).replaceAll('private func ', 'func ');
}
const stepEnd = '        // MARK: SwiftUI → map';
const driftEnd = '\n    }\n}';
const code = [
    readFileSync('ios-native/Render/SpringCameraKinematics.swift', 'utf8'),
    readFileSync('ios-native/Render/MapGestureMotion.swift', 'utf8').replace('import LieguojiCore', ''),
    'import Foundation\nextension FrameFixture {',
    body(now, 'stopMotion(', '        private func wakeForGesture(').split('\n')[0],
    body(old, 'step(', stepEnd).replace('func step(', 'func oldStep('),
    body(old, 'driftStep(', driftEnd).replace('func driftStep(', 'func oldDriftStep('),
    body(now, 'stopFrameLink(', '        private func startLink('),
    body(now, 'contentDemand(', stepEnd),
    body(now, 'driftTarget(', driftEnd),
    '}'
].join('\n');
mkdirSync(out, { recursive: true });
writeFileSync(join(out, 'MapFrameDemandBranches.swift'), code);
