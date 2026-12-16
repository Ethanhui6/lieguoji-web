"""Exercise the production map callbacks with a controllable main queue."""
from pathlib import Path
import subprocess
import tempfile

source = (Path(__file__).resolve().parents[1] / 'Render/MapController.swift').read_text(encoding='utf8')


def between(first, after):
    start = source.index(first)
    return source[start:source.index(after, start)]


# Leave UI-only references out of this fixture. Keep the real request, owner
# registration, delivery, and cancellation logic and the actual callback closures.
code = """
import Foundation
enum ManualQueue {
    static var callbacks: [() -> Void] = []
    static func enqueue(_ run: @escaping () -> Void) { callbacks.append(run) }
    static func drain() {
        let batch = callbacks
        callbacks = []
        for run in batch { run() }
    }
}
final class MapController {
    var activeWorldID = UUID()
""" + between('    private weak var syncOwner:', '    func prepareForWorldSwitch') + """
    func switchWorld(_ id: UUID) {
        activeWorldID = id
""" + between('        scheduledSync = nil\n        onReleaseMap?()', '            onRevealClock = nil') + """
        }
    }
""" + between('    func isSyncOwner(', '    @Published var mode:').replace(
    'DispatchQueue.main.async', 'ManualQueue.enqueue') + """
}
let m = MapController()
let a = NSObject(), b = NSObject()
var ac = 0, bc = 0
m.registerSync(owner: a, worldID: m.activeWorldID) { ac += 1 }
for _ in 0..<60 {
    for _ in 0..<20 { m.scheduleSync() }
    precondition(ManualQueue.callbacks.count == 1)
    m.flushSync()
    ManualQueue.drain()
}
precondition(ac == 60)
for _ in 0..<120 { m.flushScheduledSync() }
precondition(ac == 60 && ManualQueue.callbacks.isEmpty)
m.scheduleSync()
m.flushScheduledSync()
m.scheduleSync()
ManualQueue.callbacks.removeFirst()()
precondition(ac == 61)
m.scheduleSync()
precondition(ManualQueue.callbacks.count == 1)
ManualQueue.drain()
precondition(ac == 62)
m.scheduleSync()
m.registerSync(owner: b, worldID: m.activeWorldID) { bc += 1 }
m.scheduleSync()
m.unregisterSync(owner: a)
ManualQueue.drain()
precondition(bc == 1 && ac == 62)
let oldID = m.activeWorldID
m.scheduleSync()
m.switchWorld(UUID())
m.unregisterSync(owner: b)
m.registerSync(owner: a, worldID: oldID) { fatalError("retired map") }
m.registerSync(owner: b, worldID: m.activeWorldID) { bc += 1 }
m.scheduleSync()
ManualQueue.drain()
precondition(bc == 2)
var depth = 0
m.registerSync(owner: b, worldID: m.activeWorldID) {
    precondition(depth == 0)
    depth += 1
    bc += 1
    if bc == 3 { m.flushSync(); m.scheduleSync() }
    depth -= 1
}
m.flushSync()
precondition(bc == 3 && ManualQueue.callbacks.count == 1)
ManualQueue.drain()
precondition(bc == 4 && ManualQueue.callbacks.isEmpty)
m.scheduleSync()
m.unregisterSync(owner: b)
ManualQueue.drain()
precondition(bc == 4)
print("PASS 60 immediate updates, 0 duplicates, replacement, world switch and reentrancy")
"""
render = Path(__file__).resolve().parents[1] / 'Render'
code += (render / 'TerritoryUpdates.swift').read_text(encoding='utf8')
code += (render / 'ArmyFrameGate.swift').read_text(encoding='utf8')
code += """
var updates = TerritoryUpdates()
var armies = ArmyFrameGate()
precondition(armies.update(revision: 1, covered: false, snap: false) == .display(snap: false))
for day in 2...121 {
    updates.append([(7, day), (3, day + 1), (7, day + 2)])
    precondition(armies.update(revision: day, covered: true, snap: false) == .deferred)
}
let latest = updates.take()
precondition(latest.count == 2 && updates.isEmpty)
precondition(latest[0] == (7, 123) && latest[1] == (3, 122))
precondition(armies.update(revision: 121, covered: false, snap: false) == .display(snap: true))
precondition(armies.update(revision: 121, covered: false, snap: false) == .unchanged)
updates.append([(3, 9)])
let next = updates.take()
precondition(next.count == 1 && next[0] == (3, 9))
print("PASS 120 idle panel callbacks skipped, 360 owner changes to 2, one latest army frame")
"""
with tempfile.TemporaryDirectory() as tmp:
    main = Path(tmp) / 'main.swift'
    main.write_text(code, encoding='utf8')
    exe = main.with_name('map-sync.exe')
    subprocess.run(['swiftc', '-swift-version', '5', main, '-o', exe], cwd=tmp, check=True)
    subprocess.run([exe], cwd=tmp, check=True)
