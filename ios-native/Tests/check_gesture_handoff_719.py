"""Replay pointer transitions and the production camera curves without a UIKit event loop."""
from pathlib import Path
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from check_map_render import symbol

base = Path(__file__).resolve().parents[1]
render = base / "Render"
motion = (render / "MapGestureMotion.swift").read_text(encoding="utf-8-sig").replace("import LieguojiCore", "")
view = (render / "MapView.swift").read_text(encoding="utf-8-sig")
renderer = (render / "MapRenderer.swift").read_text(encoding="utf-8-sig")
probe = symbol(renderer, "struct ScrollMountLayout {") + r"""
import Foundation
let chart = (width:1600.0, height:900.0)
let viewport = (width:390.0, height:844.0)
let bounds = MapCamera.scaleBounds(map:chart, viewport:viewport)
let camera = MapCamera(centerX:800, centerY:450, scale:13)
    .oriented(heading:0.45, pitch:MapCamera.tabletopPitch(at:13))
let stale = CGPoint(x:-1800,y:500)
func x(_ x: Double) -> CGPoint { CGPoint(x:x,y:0) }

struct Touch {
    var input = GestureHandoff()
    var motion = MapPanMotion()
    mutating func pan(_ value: Double, _ time: Double, _ count: Int = 1, begin: Bool = false) -> CGPoint {
        input.pan(x(value), touches:count, began:begin, at:time, motion:&motion)
    }
    mutating func resume(_ value: Double = 400) {
        input.beginPinch()
        input.resumePan(x(value), at:10, motion:&motion)
    }
    mutating func release(_ time: Double, _ raw: CGPoint = stale, heading: Double = 0,
                          reduced: Bool = false, tabletop: Bool = true) -> GestureHandoff.Release {
        input.finish(nativeVelocity:raw, at:time, heading:heading, tabletop:tabletop, reduceMotion:reduced)
    }
}

var direct = Touch()
precondition(direct.pan(6,1,begin:true) == x(6))
precondition(direct.pan(22,1.02) == x(16))
precondition(direct.pan(27,1.03,0) == x(5))
precondition(direct.release(1.03,x(600)) == .glide(x(600)))
precondition(direct.pan(4,2,begin:true) == x(4))
precondition(direct.pan(-2,2.03) == x(-6))
precondition(direct.release(2.03,x(600)) == .settle)
precondition(direct.pan(10,3,begin:true) == x(10))
precondition(direct.release(3.02,x(220)) == .settle)
precondition(direct.pan(7,4,begin:true) == x(7))
precondition(direct.release(4.01,x(2000)) == .settle)
precondition(direct.pan(12,5,begin:true) == x(12))
guard case .glide(let correction) = direct.release(5.01,x(2000)) else { fatalError("short correction") }
precondition(abs(correction.x - 288) < 1e-6)
var switched = Touch()
precondition(switched.pan(15,4,begin:true) == x(15))
precondition(switched.pan(-380,4.02,2) == .zero)
precondition(switched.pan(-373,4.03,2) == x(7))
precondition(switched.pan(865,4.04,1) == .zero)
precondition(switched.pan(869,4.05) == x(4))
precondition(switched.release(4.06) == .settle)

var short = Touch()
short.resume()
precondition(short.pan(402,10.01) == x(2))
precondition(short.pan(402,10.02,0) == .zero)
precondition(short.release(10.02) == .settle)
short.resume()
_ = short.pan(410,10.02)
_ = short.pan(422,10.04)
precondition(short.release(10.15) == .settle)
short.resume()
_ = short.pan(410,10.02)
_ = short.pan(422,10.04)
_ = short.pan(414,10.06)
precondition(short.release(10.06) == .settle)
short.resume()
_ = short.pan(410,10.02)
_ = short.pan(422,10.04)
_ = short.pan(414,10.06)
_ = short.pan(406,10.08)
guard case .glide(let reverse) = short.release(10.08,x(1500)) else { fatalError("lost intentional reversal") }
precondition(abs(reverse.x + 384) < 1e-6 && reverse.y == 0)
short.resume()
_ = short.pan(415,10.02)
_ = short.pan(432,10.04)
short.input.cancel()
precondition(short.release(10.05) == .settle)
short.resume()
_ = short.pan(415,10.02)
_ = short.pan(432,10.04)
precondition(short.release(10.05,reduced:true) == .settle)
short.resume()
precondition(short.pan(.nan,10.02) == .zero && short.pan(720,10.04) == .zero)
precondition(short.release(10.04) == .settle)

func slide(_ hz: Int) -> MapCamera {
    var t = Touch()
    t.resume()
    var current = camera
    for i in 1...(hz / 10) {
        let time = Double(i) / Double(hz)
        let delta = t.pan(400 + time * 360,10 + time)
        current = current.panned(dx:Double(delta.x),dy:Double(delta.y))
    }
    let p = current.toScreen(x:camera.centerX,y:camera.centerY,viewport:viewport)
    precondition(abs(p.x - viewport.width/2 - 36) < 1e-7 && abs(p.y - viewport.height/2) < 1e-7)
    guard case .glide(let v) = t.release(10.105) else { fatalError("lost deliberate swipe") }
    precondition(abs(v.x - 360) < 1e-6 && v.y == 0)
    t.motion.release(v, at:10.105, allowAfter:0)
    var steps = 0
    while t.motion.isMoving {
        steps += 1
        precondition(steps < 100)
        current = t.motion.advance(current, at:10.105 + Double(steps)/Double(hz),
                                   map:chart, viewport:viewport, margin:12)!
    }
    return current
}
let reference = slide(60)
for hz in [30,60,120] {
    let landing = slide(hz)
    precondition(abs(landing.centerX - reference.centerX) < 1e-7 &&
                 abs(landing.centerY - reference.centerY) < 1e-7)
}

for sign in [-1.0,1.0] {
    var turn = Touch()
    precondition(turn.input.turn(0.055 * sign,began:true) == nil)
    let angle = turn.input.turn(0.08 * sign,began:false)!
    precondition(abs(angle - 0.025 * sign) < 1e-10)
    precondition(turn.input.turn(-0.002 * sign,began:false) == -0.002 * sign)
    guard case .north(let duration) = turn.release(4,.zero,heading:angle) else { fatalError("missing alignment") }
    precondition(duration >= 0.16 && duration <= 0.22)
    let start = camera.oriented(heading:angle,pitch:camera.pitch)
    let end = start.oriented(heading:0,pitch:start.pitch)
    let animation = MapCameraFlight(from:start,to:end,start:0,duration:duration,zoomAnchor:nil,
                                    tabletop:true,viewport:viewport,bounds:bounds)
    var previous = abs(angle)
    for i in 0...60 {
        let pose = animation.sample(Double(i)/60,viewport:viewport,bounds:bounds)
        precondition(abs(pose.heading) <= previous + 1e-10 && pose.heading * sign >= -1e-10)
        precondition(pose.centerX == camera.centerX && pose.centerY == camera.centerY &&
                     abs(pose.scale - camera.scale) < 1e-10 && abs(pose.pitch - camera.pitch) < 1e-10)
        previous = abs(pose.heading)
    }
    precondition(previous == 0)
    _ = turn.input.turn(sign * 0.3,began:true)
    precondition(turn.release(5,heading:sign * 0.2) == .settle)
    _ = turn.input.turn(sign * 0.08,began:true)
    precondition(turn.release(5,heading:angle,reduced:true) == .settle)
    _ = turn.input.turn(sign * 0.08,began:true)
    turn.input.cancel()
    precondition(turn.release(5,heading:angle) == .settle)
    _ = turn.input.turn(sign * 0.08,began:true)
    precondition(turn.release(5,heading:angle,tabletop:false) == .settle)
    _ = turn.input.turn(sign * 0.08,began:true)
    turn.resume()
    _ = turn.pan(410,10.02)
    _ = turn.pan(420,10.04)
    guard case .glide = turn.release(10.04,heading:angle) else { fatalError("alignment stole a pan") }
}
print("PASS touch-count changes, first delta, reverse, cancellation, 30/60/120 Hz release, north alignment and reduced motion")
"""

# Exercise the actual recognizer callbacks, including delayed frame consumption.
# Editor brush/box selection and the draw link itself are outside this probe.
pan_start = view.index("@objc private func handlePan(")
callbacks = (
    symbol(view, "private func pageMargin(")
    + next(line for line in view.splitlines(keepends=True) if "private var scrollEdgeMargin:" in line)
    + view[view.index("private func beginCameraGesture()"):pan_start]
    + "func handlePan(_ g: UIPanGestureRecognizer) { guard let mtk else { return }\n"
    + view[view.index("guard !pinching else { return }", pan_start):view.index("@objc private func handleDoubleTap(")]
).replace("@objc private func ", "func ").replace("private func ", "func ")
probe += r"""
enum UIAccessibility { static var isReduceMotionEnabled = false }
var now = 10.0
func CACurrentMediaTime() -> Double { now }
struct UIView {}
class Recognizer {
    enum State { case began, changed, ended, cancelled, failed }
    var state: State = .began, numberOfTouches = 2
    var point = CGPoint(x:195,y:422)
    func location(in view: UIView) -> CGPoint { point }
}
final class UIPanGestureRecognizer: Recognizer {
    var cumulative = CGPoint.zero, speed = CGPoint.zero
    func translation(in view: UIView) -> CGPoint { cumulative }
    func velocity(in view: UIView) -> CGPoint { speed }
}
final class UIRotationGestureRecognizer: Recognizer { var rotation = 0.0 }
final class UIPinchGestureRecognizer: Recognizer { var scale = 1.0 }
final class Controller {
    var isInteracting = false, interactive = true
    var display = (scrollMount: Bool?.none, darkEdges: true)
    var onMapBrowsing: ((Bool) -> Void)?
}
struct Selection { func selectionChanged() {} }
final class Coordinator {
    enum Pace { case full }
    let controller = Controller(), selection = Selection()
    let mapSize = chart
    let map = (width: Float(chart.width), height: Float(chart.height))
    var mtk: UIView? = UIView(), mapPan: UIPanGestureRecognizer?
    var panMotion = MapPanMotion(), gestureHandoff = GestureHandoff()
    var panning = false, pinching = false, rotating = false, pressing = false, pendingPurePan = false
    var usesTabletop = true, specialDragMode = false, canPresent = true, pinchTouches = 2
    var fingerDragging: Bool { panning || pinching || rotating }
    var isFlinging: Bool { panMotion.isMoving }
    var camera = MapCamera(centerX:800,centerY:450,scale:13).oriented(heading:0,pitch:MapCamera.tabletopPitch(at:13))
    var pendingCamera: MapCamera?, animation: MapCameraFlight?, link: Int?
    var gestureCamera: MapCamera { pendingCamera ?? camera }
    var lastPinch = CGPoint.zero, landings = 0, reads = 0
    func stopMotion() { panMotion.stop(); animation = nil }
    func settleLabels(cameraOverride: MapCamera?) {
        if let cameraOverride { camera = cameraOverride }
        landings += 1
        controller.isInteracting = false
    }
    func set(_ input: MapCamera, fastPan: Bool) { camera = input }
    func interruptGestureTiming() {}
    func sampleGesture() {}
    func commitGestureSample() { reads += 1 }
    func startLink() { link = 1 }
    func wakeForGesture() {} // Drawable still busy, so all changes must survive in pendingCamera.
    func pace(_ link: Int, to: Pace) {}
""" + callbacks + r"""
}
for turnEndsFirst in [true, false] {
    let f = Coordinator(), pan = UIPanGestureRecognizer(), pinch = UIPinchGestureRecognizer()
    let rotation = UIRotationGestureRecognizer()
    var browsing = [Bool]()
    f.controller.onMapBrowsing = { browsing.append($0) }
    f.mapPan = pan
    f.handlePan(pan)
    f.handlePinch(pinch)
    rotation.rotation = 0.085
    f.handleTurn(rotation)
    pinch.state = .changed
    pinch.scale = 1.25
    f.handlePinch(pinch)
    let baseline = f.gestureCamera
    precondition(abs(baseline.scale - 16.25) < 1e-8 && abs(baseline.heading - 0.03) < 1e-8)
    pan.state = .changed
    pan.cumulative = x(-410)
    pan.numberOfTouches = 1
    f.handlePan(pan)
    rotation.state = .ended
    pinch.state = .ended
    if turnEndsFirst { f.handleTurn(rotation); f.handlePinch(pinch) }
    else { f.handlePinch(pinch); f.handleTurn(rotation) }
    precondition(f.panning && f.landings == 0 && f.reads == 0 && browsing == [true])
    precondition(f.gestureCamera == baseline)
    now += 0.012
    pan.cumulative = x(-406)
    f.handlePan(pan)
    let screen = f.gestureCamera.toScreen(x:baseline.centerX,y:baseline.centerY,viewport:viewport)
    precondition(abs(screen.x - 199) < 1e-7 && abs(screen.y - 422) < 1e-7)
    pan.state = .ended
    pan.speed = stale
    pan.numberOfTouches = 0
    f.handlePan(pan)
    f.handlePan(pan)
    precondition(f.landings == 1 && f.reads == 1 && browsing == [true,false])
    precondition(!f.isFlinging && f.animation == nil && f.pendingCamera == nil)
}
let north = Coordinator(), rot = UIRotationGestureRecognizer()
rot.rotation = -0.08
north.handleTurn(rot)
let pending = north.gestureCamera
rot.state = .ended
north.handleTurn(rot)
precondition(north.animation?.from == pending && north.animation?.to.heading == 0 && north.camera == pending)
precondition(north.link != nil && north.landings == 0)
let focus = Coordinator(), lastPan = UIPanGestureRecognizer()
lastPan.numberOfTouches = 1
lastPan.cumulative = x(45)
focus.handlePan(lastPan)
focus.animation = north.animation
lastPan.speed = x(850)
lastPan.state = .ended
focus.handlePan(lastPan)
precondition(focus.animation?.to == north.animation?.to && !focus.isFlinging && focus.pendingCamera == nil)
let interrupted = Coordinator(), another = UIRotationGestureRecognizer()
another.rotation = 0.08
interrupted.handleTurn(another)
another.state = .cancelled
interrupted.handleTurn(another)
precondition(interrupted.landings == 1 && interrupted.animation == nil && !interrupted.isFlinging)
// A pinch halves the scale while pinned against the left edge. Using the
// previous scale's world margin would leave only half the screen clearance.
let edge = Coordinator(), zoomOut = UIPinchGestureRecognizer()
edge.camera = MapCamera(centerX:3, centerY:450, scale:13)
edge.handlePinch(zoomOut)
zoomOut.state = .changed
zoomOut.scale = 0.5
edge.handlePinch(zoomOut)
let left = edge.gestureCamera.toScreen(x:0, y:450, viewport:viewport)
precondition(abs(left.x - 156) < 1e-7 && edge.gestureCamera.scale == 6.5)
zoomOut.state = .ended
edge.handlePinch(zoomOut)
precondition(edge.landings == 1 && edge.pendingCamera == nil)
precondition(abs(edge.camera.toScreen(x:0, y:450, viewport:viewport).x - left.x) < 1e-7)
print("PASS pinch at the left edge keeps 156pt at the new scale through lift-off")
print("PASS production gesture callbacks, both recognizer orders, one deferred landing, pending heading, focus and cancellation")
"""

with tempfile.TemporaryDirectory() as directory:
    main = Path(directory) / "main.swift"
    main.write_text(motion + "\n" + probe, encoding="utf-8")
    exe = Path(directory) / "handoff719.exe"
    subprocess.run(["swiftc", "-swift-version", "5",
                    base / "Core/Sources/LieguojiCore/02_GeographyGIS/MapCamera.swift",
                    render / "SpringCameraKinematics.swift", render / "GestureHandoff.swift",
                    main, "-o", exe], cwd=directory, check=True)
    subprocess.run([exe], cwd=directory, check=True)
