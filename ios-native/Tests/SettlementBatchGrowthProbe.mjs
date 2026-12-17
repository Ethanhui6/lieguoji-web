// Produce a CPU-only fixture from the live renderer. Run from the repository root.
// The baseline defaults to the last renderer before the 644 change.
import { readFileSync, mkdirSync, writeFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { join } from 'node:path';

const [dest, revision = 'a17bf938'] = process.argv.slice(2);
if (!dest) throw new Error('Pass a scratch directory for the generated Swift fixture.');
if (!/^[0-9a-f]{7,40}$/.test(revision)) throw new Error('Pass a hexadecimal baseline commit.');
const root = 'ios-native/Render/';
const read = name => readFileSync(root + name + '.swift', 'utf8').replaceAll('\r', '');
function slice(source, from, to) {
    const a = source.indexOf(from);
    const b = source.indexOf(to, a);
    if (a < 0 || b < a) throw new Error('Update fixture boundaries for ' + from);
    return source.slice(a, b);
}
const renderer = read('MapRenderer+Settlements');
const baseline = execFileSync('git', ['show', revision + ':' + root + 'MapRenderer+Settlements.swift'], { encoding: 'utf8' }).replaceAll('\r', '');
const fixture = [
    'import Foundation\nimport LieguojiCore\n',
    read('SettlementBatchPolicy'),
    slice(read('SettlementArt'), 'enum SettlementArt', '    static func mesh(') + '}\n',
    slice(read('SettlementArchitecture'), 'enum SettlementArchitecture', '    /// Shared by all four sides') + '}\n',
    slice(read('CulturalTowns'), 'enum SettlementPrecinct', '    /// Select whole triangles') + '}\n',
    'final class BatchFixture {\n    enum PalaceAssets {',
    slice(renderer, '        static let firstLane', '        private let device: MTLDevice'),
    '    }',
    slice(read('MapRenderer'), '    var settlementBatches =', '    var marchSites:'),
    '    var settlementLayout: SettlementLayout?\n    var openingStyles = [Int]()\n    var architecture = SettlementArchitecture.Index()\n    var architectureEra = ""\n    var activeEra = ""\n    var visibleRoutes: SettlementRoutes?\n    var rebuilds = 0\n    var refreshes = 0',
    slice(renderer, '    private func queueBuilding(', '    func updatePrecinctPins('),
    '    func baseline(_ items: [SettlementLayout.Instance], gates: Bool) {',
    slice(baseline, '        if placedCities != items', '        encodeCityBatches(').replace('prepareCityBatches(items)', 'oldBatches(items)'),
    '    }',
    slice(baseline, '    private func prepareCityBatches(', '    private func encodeCityBatches(')
        .replace('func prepareCityBatches(', 'func oldBatches(').replace('placedCities = items', 'rebuilds += 1\n        placedCities = items'),
    slice(renderer, '    private func updateCityBatches(', '    private func encodeCityBatches(')
        .replace('private func updateCityBatches(', 'func updateCityBatches(')
        .replace('                placedCities = items', '                refreshes += 1\n                placedCities = items')
        .replace('{\n        placedCities = items', '{\n        rebuilds += 1\n        placedCities = items'),
    '}'
].join('\n');
mkdirSync(dest, { recursive: true });
writeFileSync(join(dest, 'BatchFixture.swift'), fixture);
