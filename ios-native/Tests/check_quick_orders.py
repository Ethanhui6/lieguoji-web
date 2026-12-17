#!/usr/bin/env python3
"""Compile actual Swift wheel geometry, gesture and command guards without UIKit.

The minimal state fixture supplies fields consumed by QuickRoster. This verifies
selection and command binding, not SwiftUI layout, hit testing or presentation.
"""
from pathlib import Path
import subprocess
import tempfile
import os
import sys

sys.dont_write_bytecode = True
from check_map_render import symbol


def production_source():
    app = Path(__file__).resolve().parents[1] / "App"
    wheel = (app / 'RadialActionWheel.swift').read_text(encoding='utf8')
    sheet = (app / 'QuickSheet.swift').read_text(encoding='utf8')
    return '\n'.join([
        'import Foundation',
        symbol(wheel, 'enum WheelCommand:'),
        symbol((app.parent / 'Render' / 'QuickWheelReach.swift').read_text(encoding='utf8'), 'public enum QuickWheelReach'),
        symbol((app / 'ObservableStores.swift').read_text(encoding='utf8'), 'final class TheaterBookmarkStore'),
        symbol(wheel, 'struct QuickWheelFrame {'),
        symbol(wheel, 'enum WheelSelection {'),
        symbol(wheel, 'struct WheelPress {'),
        symbol(sheet, 'struct QuickTarget:'),
        symbol(sheet, 'struct QuickRoster {'),
    ])


CHECKS = r'''
struct GameState {
    struct Army {
        var id: String
        var nation: Int
        var troops = 1
        var status = "idle"
        var province = 1
    }
    struct Nation { var alive = true }
    var nations: [Nation] = [.init(), .init(), .init(alive: false)]
    var armies: [Army]
}

func testGeometry() {
    let screens = [(320, 568, 21, 0, 0, 0), (360, 780, 47, 34, 0, 0),
                   (390, 844, 47, 34, 0, 0), (430, 932, 59, 34, 0, 0),
                   (568, 320, 0, 0, 0, 0), (844, 390, 0, 21, 47, 47),
                   (768, 1024, 24, 20, 0, 0), (1366, 768, 0, 0, 0, 0),
                   (812, 375, 0, 21, 44, 0), (812, 375, 0, 21, 0, 44)]
    for (w, h, top, bottom, left, right) in screens {
        for dx in [1, w/2, w-1] {
            for dy in [1, h/2, h-1] {
                let anchor = CGPoint(x: dx, y: dy)
                let f = QuickWheelFrame(anchor: anchor, size: CGSize(width: w, height: h),
                                        top: CGFloat(top), bottom: CGFloat(bottom),
                                        leading: CGFloat(left), trailing: CGFloat(right))
                let wheel = CGRect(x: f.center.x-121, y:f.center.y-121, width:242, height:242)
                let bounds = CGRect(x:left, y:top, width:w-left-right, height:h-top-bottom)
                precondition(bounds.contains(wheel))
                precondition(f.captionWidth > 0)
                let card = CGRect(x:f.caption.x - f.captionWidth/2, y:f.caption.y-24,
                                  width:f.captionWidth, height:48)
                precondition(bounds.contains(card) && !wheel.intersects(card))
                // A corner hold can start inside a displaced sector. Drifting
                // within UIKit's 20 pt slop must still leave the menu pinned.
                var tremor = WheelPress()
                tremor.update(point: CGPoint(x: anchor.x + 16, y: anchor.y + 12),
                              anchor: anchor, wheelCenter: f.center, count: 6)
                precondition(tremor.end(cancelled: false) == .pinForTap)
                for favorite in 0..<6 {
                    let order = QuickWheelReach.indices(count: 6, anchor: anchor, center: f.center, favorite: favorite)
                    precondition(order.sorted() == Array(0..<6))
                    let slot = order.firstIndex(of: favorite)!
                    let a = Double(slot) * .pi / 3
                    let button = CGPoint(x: f.center.x + sin(a) * 79, y: f.center.y - cos(a) * 79)
                    var reach = WheelPress()
                    reach.update(point: button, anchor: anchor, wheelCenter: f.center, count: 6)
                    precondition(reach.end(cancelled: false) == .execute(slot))
                }
                for i in 0..<6 {
                    let a = Double(i) * .pi / 3
                    let p = CGPoint(x: anchor.x + sin(a)*58, y: anchor.y - cos(a)*58)
                    var press = WheelPress()
                    press.update(point: p, origin: anchor, count: 6)
                    precondition(press.end(cancelled: false) == .execute(i))
                    precondition(!press.tap() && press.end(cancelled: false) == .ignore)
                    var back = WheelPress()
                    back.update(point: p, origin: anchor, count: 6)
                    back.update(point: anchor, origin: anchor, count: 6)
                    precondition(back.end(cancelled: false) == .cancel && !back.tap())
                    let end = CGPoint(x: f.center.x + sin(a)*80, y: f.center.y - cos(a)*80)
                    if hypot(end.x - anchor.x, end.y - anchor.y) >= 24 {
                        var edge = WheelPress()
                        edge.update(point: end, anchor: anchor, wheelCenter: f.center, count: 6)
                        precondition(edge.activeIndex == i)
                        var returnToOrigin = edge
                        returnToOrigin.update(point: anchor, anchor: anchor, wheelCenter: f.center, count: 6)
                        precondition(returnToOrigin.end(cancelled: false) == .cancel)
                        var returnToCenter = edge
                        returnToCenter.update(point: f.center, anchor: anchor, wheelCenter: f.center, count: 6)
                        precondition(returnToCenter.end(cancelled: false) == .cancel)
                        precondition(edge.end(cancelled: false) == .execute(i))
                    }
                }
            }
        }
    }
    var pin = WheelPress()
    precondition(!pin.tap())  // A second finger cannot issue an order mid-drag.
    precondition(pin.end(cancelled: false) == .pinForTap)
    precondition(pin.end(cancelled: false) == .ignore && pin.tap() && !pin.tap())
    var interrupted = WheelPress()
    interrupted.update(point: CGPoint(x:64,y:0), origin: .zero, count: 6)
    precondition(interrupted.end(cancelled: true) == .cancel && !interrupted.tap())
    for point in [CGPoint(x: 140, y: 0), CGPoint(x: Double.nan, y: 0), CGPoint(x: 0, y: Double.infinity)] {
        var escaped = WheelPress()
        escaped.update(point: CGPoint(x: 0, y: -80), origin: .zero, count: 6)
        escaped.update(point: point, origin: .zero, count: 6)
        precondition(escaped.end(cancelled: false) == .cancel && !escaped.tap())
    }
    precondition(WheelSelection.index(point: CGPoint(x:Double.nan,y:1), origin:.zero, count:6, previous:nil) == nil)
    print("PASS 10 safe-area layouts, 90 anchors, 540 directions, release/cancel/pin/repeat and 48 pt caption envelope")
}

func testOrders() {
    let occupied = WheelCommand.choices(owner: 0), vacant = WheelCommand.choices(owner: -1)
    precondition(occupied == [.rally,.muster,.province,.more,.nation,.defend])
    precondition(vacant == [.focus,.mark,.province,.more,.nations,.overview])
    let coastal = WheelCommand.choices(owner: 0, canDeploy: false, hasForces: false)
    precondition(coastal == [.focus,.mark,.province,.more,.nation,.overview])
    let water = WheelCommand.surroundings(ground: false, water: true, group: false, port: true)
    precondition(water == [.focus,.mark,.port,.navy,.editor,.overview])
    let landStack = WheelCommand.surroundings(ground: true, water: false, group: true, port: false)
    precondition(landStack == [.units,.mark,.province,.more,.military,.focus])
    let berth = WheelCommand.surroundings(ground: true, water: true, group: true, port: true)
    precondition(berth == [.units,.mark,.province,.more,.navy,.focus])
    for travel in ["moving", "blocked", "arrived", "halted", ""] {
        for crew in [0, 100] { for decision in ["manual", "busy"] { for port in [true, false] {
            let menu = WheelCommand.fleetChoices(watched: false, crew: crew, decision: decision,
                                                 travel: travel, hasPort: port)
            let available = crew > 0 && decision != "busy"
            precondition(menu.contains(.sail) == (available && port))
            precondition(menu.contains(.anchor) == (available && (travel == "moving" || travel == "blocked")))
        }}}
    }
    let flags = [false, true]
    for group in flags { for sea in flags { for port in flags { for ground in flags {
        let menu = WheelCommand.surroundings(ground: ground, water: sea, group: group, port: port)
        precondition(menu.count == 6 && Set(menu).count == 6)
        precondition(menu.contains(.units) == group)
        precondition(menu.contains(.port) == (port && !ground))
        precondition(menu.contains(.province) == ground && menu.contains(.more) == ground)
        precondition(!menu.contains(.rally) && !menu.contains(.muster))
    }}}}
    for fleet in flags { for watched in flags { for move in flags { for halt in flags {
        for retreat in flags { for ground in flags {
            let menu = WheelCommand.unit(fleet: fleet, watched: watched, move: move, halt: halt,
                                         retreat: retreat, ground: ground)
            precondition(menu.count == 6 && Set(menu).count == 6)
            precondition(menu.contains(fleet ? .fleet : .army))
            precondition(menu.contains(.watch) == !watched && menu.contains(.unwatch) == watched)
            precondition(menu.contains(fleet ? .anchor : .halt) == halt)
            precondition(menu.contains(fleet ? .sail : .march) == move)
            precondition(menu.contains(.retreat) == (!fleet && retreat))
        }}
    }}}}
    precondition(occupied.filter(\.requiresConfirmation).isEmpty)
    precondition(vacant.filter(\.requiresConfirmation).isEmpty)
    // Verify clamped screen-edge tracking matches visual wheel center 1:1.
    let edgeAnchor = CGPoint(x: 18, y: 300)
    let edgeCenter = CGPoint(x: 124, y: 300)
    precondition(WheelSelection.index(point: CGPoint(x: 24, y: 300), anchor: edgeAnchor, wheelCenter: edgeCenter, count: 6, previous: nil, hasLeftOrigin: false) == nil)
    precondition(WheelSelection.index(point: CGPoint(x: 124, y: 220), anchor: edgeAnchor, wheelCenter: edgeCenter, count: 6, previous: nil, hasLeftOrigin: true) == 0)
    precondition(WheelSelection.index(point: CGPoint(x: 124, y: 300), anchor: edgeAnchor, wheelCenter: edgeCenter, count: 6, previous: 0, hasLeftOrigin: true) == nil)
    let session = UUID(), start = SIMD2<Double>(43.625, 12.75)
    let target = QuickTarget(worldID:session, epoch:18, province:1, owner:0, world:start)
    precondition(target.matches(session:session, generation:18, owners:[-1,0]))
    precondition(!target.matches(session:UUID(), generation:18, owners:[-1,0]))
    precondition(!target.matches(session:session, generation:19, owners:[-1,0]))
    precondition(!target.matches(session:session, generation:18, owners:[-1,1]))
    precondition(!target.matches(session:session, generation:18, owners:[]))
    precondition(target.world == start)
    var state = GameState(armies:[.init(id:"f1",nation:0),.init(id:"foe",nation:1),.init(id:"f2",nation:0),
                                  .init(id:"",nation:0),.init(id:"none",nation:0,troops:0),
                                  .init(id:"dead",nation:0,status:"destroyed")])
    precondition(QuickRoster(state,owner:-1) == nil && QuickRoster(state,owner:2) == nil)
    precondition(QuickRoster.localForces(state, in:1) == nil)
    var local = state
    local.armies[3].province = 2
    let stationed = QuickRoster.localForces(local, in:1)!
    precondition(stationed == ["f1":0,"f2":0,"foe":1])
    local.armies.swapAt(0,1)
    precondition(QuickRoster.localForces(local, in:1) == stationed)
    local.armies[0].nation = 0
    precondition(QuickRoster.localForces(local, in:1) != stationed)
    local.armies[0].nation = 1
    local.armies.append(.init(id:"arrival", nation:0))
    precondition(QuickRoster.localForces(local, in:1) != stationed)
    local.armies[local.armies.count-1].province = 3
    precondition(QuickRoster.localForces(local, in:1) == stationed)
    let orders = QuickRoster(state,owner:0)!
    precondition(orders.resolve(state) == [0,2] && orders.ids == ["f1","f2"])
    state.armies.swapAt(1,2)
    precondition(orders.resolve(state) == [0,1])
    state.armies[2].id = "f1"
    precondition(orders.resolve(state) == nil && QuickRoster(state,owner:0) == nil)
    state.armies[2] = .init(id:"f1",nation:0,troops:0)
    precondition(orders.resolve(state) == nil && QuickRoster(state,owner:0) == nil)
    state.armies[2] = .init(id:"foe",nation:1)
    state.armies[1].id = "f1"
    precondition(orders.resolve(state) == nil && QuickRoster(state,owner:0) == nil)
    state.armies[1].id = "new"
    precondition(orders.resolve(state) == nil)
    state.armies[1].id = "f2"
    state.armies[1].nation = 1
    precondition(orders.resolve(state) == nil)
    state.armies[1].nation = 0
    state.armies.append(.init(id:"extra",nation:0))
    precondition(orders.resolve(state) == nil)
    print("PASS 64 unit and 16 terrain/stack combinations, occupied/vacant/coastal choices, immutable origin, world/owner invalidation, roster changes and local ownership")
}
testGeometry()
testOrders()
let store = TheaterBookmarkStore()
for i in 0...4 { store.save(slot: i, label: "海岸", x: 14, y: 22, scale: 0.81) }
precondition(store.slots.count == 4 && store.slots[0]?.scale == 0.81)
store.clear(slot: 1)
store.save(slot: 1, label: "", x: .nan, y: 2, scale: 1)
precondition(store.slots[1] == nil)
store.resetAll()
precondition(store.slots.isEmpty)
print("PASS 540 preferred action releases and four world-local bookmarks")
'''


def main():
    with tempfile.TemporaryDirectory() as name:
        tmp = Path(name)
        source = tmp / "main.swift"
        source.write_text(production_source() + CHECKS, encoding="utf8")
        out = tmp / ("probe.exe" if os.name == "nt" else "probe")
        subprocess.run(["swiftc", "-swift-version", "5", source.name, "-o", out.name], cwd=tmp, check=True)
        subprocess.run([out], check=True)


if __name__ == "__main__":
    main()
