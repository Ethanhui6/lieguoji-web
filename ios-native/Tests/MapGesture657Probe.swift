import Foundation
import LieguojiCore

/// Standalone CPU probe. Build with Render/MapGestureMotion.swift and LieguojiCore.
/// UIKit gesture delivery, display cadence and draw time still require device checks.
@main enum MapGesture657Probe {
    static let map = (width: 1600.0, height: 900.0)
    static let vp = (width: 390.0, height: 844.0)
    static let bounds = MapCamera.scaleBounds(map: map, viewport: vp)
    static let start = MapCamera(centerX: 800, centerY: 450, scale: 6)
    static let margin = 26.0

    static func replay(_ hz: Double, stride: Int = 1, from: MapCamera = start,
                       velocity: CGPoint = CGPoint(x: 1100, y: 0)) -> (end: MapCamera, frames: Int) {
        var pan = MapPanMotion(), camera = from, frames = 0
        pan.release(velocity, at: 0, allowAfter: 0)
        while pan.isMoving {
            frames += 1
            precondition(frames < 200)
            camera = pan.advance(camera, at: Double(stride * frames) / hz, map: map, viewport: vp, margin: margin)!
        }
        return (camera, frames)
    }

    static func checkGlide() {
        let reference = replay(60)
        let dx = reference.end.toScreen(x: start.centerX, y: start.centerY, viewport: vp).x - vp.width / 2
        precondition(abs(dx - 63.188446724) < 1e-6)
        for (hz, stride) in [(120.0, 1), (60, 1), (30, 1), (20, 1), (15, 1), (10, 1), (60, 2), (120, 3)] {
            let run = replay(hz, stride: stride)
            let seconds = Double(run.frames * stride) / hz
            precondition(abs(run.end.centerX - reference.end.centerX) < 1e-9 && run.end.centerY == start.centerY)
            precondition(seconds >= 0.280 && seconds <= 0.282 + Double(stride) / hz)
            print("Hz \(Int(hz)) stride \(stride) end \(run.end.centerX), \(run.frames) callbacks, \(seconds * 1000) ms")
        }
        let reverse = replay(120, from: replay(30).end, velocity: CGPoint(x: -1100, y: 0))
        precondition(abs(reverse.end.centerX - start.centerX) < 1e-9)
        let edge = MapCamera(centerX: -100, centerY: 450, scale: 6).clamped(map: map, viewport: vp, margin: margin)
        let diagonal = replay(120, from: edge, velocity: CGPoint(x: 900, y: 500))
        precondition(diagonal.end.centerX == edge.centerX && diagonal.end.centerY < edge.centerY && diagonal.frames > 1)
        precondition(replay(120, from: edge, velocity: CGPoint(x: 1100, y: 0)).frames == 1)
        // Reach the edge with under 0.5 pt per frame remaining. One stationary
        // callback should end the glide, even on a 120 Hz display.
        let near = edge.panned(dx: -12.4, dy: 0)
        let tail = replay(120, from: near, velocity: CGPoint(x: 300, y: 0))
        precondition(tail.end == edge && tail.frames == 13)
        let rotated = start.oriented(heading: 0.71, pitch: 0.5)
        let tilted = replay(30, from: rotated, velocity: CGPoint(x: 2400, y: 0)).end
        let screen = tilted.toScreen(x: start.centerX, y: start.centerY, viewport: vp)
        precondition(abs(screen.x - vp.width / 2 - dx) < 1e-8 && abs(screen.y - vp.height / 2) < 1e-8)
        print("Glide distance \(dx) pt, reverse residual \(reverse.end.centerX - start.centerX)")
    }

    static func checkInterruption() {
        var pan = MapPanMotion()
        for x in [220.0, -220, 0, Double.infinity, Double.nan] {
            pan.release(CGPoint(x: x, y: 0), at: 10, allowAfter: 0)
            precondition(!pan.isMoving)
        }
        let fast = CGPoint(x: 1100, y: 0)
        pan.release(fast, at: 10, allowAfter: 10.12)
        precondition(!pan.isMoving)
        pan.release(fast, at: 10.13, allowAfter: 10.12)
        precondition(pan.isMoving)
        for time in [10.13, 10, Double.nan] {
            precondition(pan.advance(start, at: time, map: map, viewport: vp, margin: margin) == nil)
        }
        let one = pan.advance(start, at: 10.13 + 1.0 / 60, map: map, viewport: vp, margin: margin)!
        precondition(abs((start.centerX - one.centerX) * start.scale - 715.0 / 60) < 1e-7)
        pan.stop()
        precondition(!pan.isMoving && pan.advance(one, at: 15, map: map, viewport: vp, margin: margin) == nil)
        pan.release(CGPoint(x: -1100, y: 0), at: 15, allowAfter: 10.12)
        let reversed = pan.advance(one, at: 15 + 1.0 / 60, map: map, viewport: vp, margin: margin)!
        precondition(abs(reversed.centerX - start.centerX) < 1e-7)
        pan.stop()
        var sum = 0.0
        for x in [5.0, 13, 26.5, 26.5, -8, -9] { sum += Double(pan.delta(CGPoint(x: x, y: 0)).x) }
        precondition(sum == -9)
        pan.resetTranslation()
        precondition(pan.delta(CGPoint(x: 2, y: 3)) == CGPoint(x: 2, y: 3))
        print("Pan threshold, multi-touch guard, interruption and cumulative translation OK")
    }
    static func checkZoom() {
        let p = CGPoint(x: 340, y: 750)
        for tabletop in [false, true] {
            let initial = tabletop
              ? MapCamera(centerX: 800, centerY: 450, scale: 13).oriented(heading: 0.52, pitch: MapCamera.tabletopPitch(at: 13))
              : start
            let world = initial.toWorld(x: Double(p.x), y: Double(p.y), viewport: vp)
            for factor in [2.0, 0.5] {
                let end = initial.zoomed(by: factor, anchorX: Double(p.x), anchorY: Double(p.y), viewport: vp, bounds: bounds, tabletop: tabletop)
                let flight = MapCameraFlight(from: initial, to: end, start: 0, duration: 0.38, zoomAnchor: p, tabletop: tabletop, viewport: vp, bounds: bounds)
                var worst = 0.0
                for i in 0...120 {
                    let value = flight.sample(Double(i) / 120, viewport: vp, bounds: bounds)
                    let screen = value.toScreen(x: world.x, y: world.y, viewport: vp)
                    worst = max(worst, hypot(screen.x - Double(p.x), screen.y - Double(p.y)))
                }
                precondition(worst < 1e-7 && flight.sample(1, viewport: vp, bounds: bounds) == end)
                print("Zoom \(factor) tabletop \(tabletop) max drift \(worst) pt")
            }
        }
        let pending = start.panned(dx: 40, dy: 0)
        let target = pending.zoomed(by: 2, anchorX: vp.width / 2, anchorY: vp.height / 2, viewport: vp, bounds: bounds)
        let next = MapCameraFlight(from: pending, to: target, start: 1, duration: 0.3,
                                   zoomAnchor: CGPoint(x: vp.width / 2, y: vp.height / 2), tabletop: false, viewport: vp, bounds: bounds)
        precondition(next.sample(0.1, viewport: vp, bounds: bounds).centerX == pending.centerX)
        let far = MapCamera(centerX: 200, centerY: 275, scale: 20)
        let flight = MapCameraFlight(from: start, to: far, start: 0, duration: 0.6, zoomAnchor: nil, tabletop: true, viewport: vp, bounds: bounds)
        precondition(flight.sample(0, viewport: vp, bounds: bounds) == start)
        precondition(flight.sample(1, viewport: vp, bounds: bounds) == far)
        var previous = start
        for i in 1...120 {
            let current = flight.sample(Double(i) / 120, viewport: vp, bounds: bounds)
            precondition(current.isValid && bounds.contains(current.scale))
            precondition(abs(current.centerX - far.centerX) <= abs(previous.centerX - far.centerX) + 1e-9)
            previous = current
        }
        print("Pending drag and long-distance arc OK")
    }

    static func main() {
        checkGlide()
        checkInterruption()
        checkZoom()
    }
}
