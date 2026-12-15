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
                }
            }
        }
    }
    var pin = WheelPress()
    precondition(pin.end(cancelled: false) == .pinForTap)
    precondition(pin.end(cancelled: false) == .ignore && pin.tap() && !pin.tap())
    var interrupted = WheelPress()
    interrupted.update(point: CGPoint(x:64,y:0), origin: .zero, count: 6)
    precondition(interrupted.end(cancelled: true) == .cancel && !interrupted.tap())
    precondition(WheelSelection.index(point: CGPoint(x:Double.nan,y:1), origin:.zero, count:6, previous:nil) == nil)
    print("PASS 10 safe-area layouts, 90 anchors, 540 directions, release/cancel/pin/repeat and 48 pt caption envelope")
}

func testOrders() {
    let occupied = WheelCommand.choices(owner: 0), vacant = WheelCommand.choices(owner: -1)
    precondition(occupied == [.rally,.muster,.province,.more,.nation,.defend])
    precondition(vacant == [.found,.rebel,.province,.more,.fort,.focus])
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
    print("PASS 2 x 6 choices, 6 mutating confirmations, immutable origin, world/owner invalidation, roster reorder, stale IDs, arrivals and local ownership")
}
testGeometry()
testOrders()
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
