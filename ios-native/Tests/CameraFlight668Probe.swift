import Foundation
import LieguojiCore

/// CPU geometry replay. A step is the preceding centre projected by the next
/// camera, measured in screen points. It does not measure rendering speed.
@main enum CameraFlight668Probe {
    static let view = (width: 390.0, height: 844.0)
    static let map = (width: 1600.0, height: 900.0)
    static let bounds = 0.18...40.0

    static func flight(_ from: MapCamera, _ to: MapCamera) -> MapCameraFlight {
        MapCameraFlight(from: from, to: to, start: 0, duration: 0.52, zoomAnchor: nil, tabletop: false,
                        viewport: view, bounds: bounds)
    }
    static func sweep(_ plan: MapCameraFlight, hz: Double, old: Bool) -> (Double,Int,Double) {
        var prior = plan.from, huge = 0, worst = 0.0, maxLogStep = 0.0
        let duration = old ? 0.52 : plan.duration
        for i in 1...Int(ceil(hz * duration)) {
            let u = min(1, (Double(i) / hz) / duration)
            let eased = u < 0.5 ? 4 * u * u * u : 1 - pow(-2 * u + 2, 3) / 2
            let next = old ? MapCamera.arcInterpolate(plan.from, plan.to, eased, bounds: bounds)
                           : plan.sample(u, viewport: view, bounds: bounds)
            let cur = next.clamped(map: map, viewport: view, margin: 26)
            let p = cur.toScreen(x: prior.centerX, y: prior.centerY, viewport: view)
            let jump = hypot(p.x - view.width/2, p.y - view.height/2)
            if jump > view.width { huge += 1 }
            maxLogStep = max(maxLogStep, abs(log(cur.scale/prior.scale)))
            prior = cur
            worst = max(worst, jump)
        }
        precondition(prior == plan.to)
        return (worst,huge,maxLogStep)
    }
    static func main() {
        for scale in [4.8,13.0,34.0] {
            let plan = flight(MapCamera(centerX:200,centerY:450,scale:scale),MapCamera(centerX:1400,centerY:450,scale:scale))
            for hz in [30.0,60.0,120.0] {
                let before = sweep(plan,hz:hz,old:true), after = sweep(plan,hz:hz,old:false)
                print(String(format:"%.1fx %.0fHz %.3fs peak %.2f -> %.2f pt overWidth %d -> %d logStep %.3f", scale,hz,plan.duration,
                             before.0,after.0,before.1,after.1,after.2))
                precondition(after.1 == 0 && after.0 < before.0)
            }
        }
        var count = 0
        for fromScale in [0.18,1.0,4.8,13.0,34.0,40.0] {
            for toScale in [0.18,0.999,4.8,10,34,40] {
                for shift in [0.0,0.0001,15,60,390,1200] {
                    let a = MapCamera(centerX:200,centerY:450,scale:fromScale).oriented(heading:3.04,pitch:0.05)
                    let b = MapCamera(centerX:200+shift,centerY:450,scale:toScale).oriented(heading:-3.04,pitch:0.45)
                    let p = flight(a,b)
                    precondition(p.duration >= 0.05 && p.duration <= 1.15)
                    precondition(p.sample(0,viewport:view,bounds:bounds) == a && p.sample(1,viewport:view,bounds:bounds) == b)
                    var prev = a
                    for i in 1...240 {
                        let q = p.sample(Double(i)/240,viewport:view,bounds:bounds)
                        precondition(q.isValid && q.centerX >= prev.centerX-1e-8 && q.centerX <= b.centerX+1e-8)
                        precondition(bounds.contains(q.scale) && abs(q.centerY-450) < 1e-8)
                        if i == 95 {
                            let take = flight(q,a)
                            precondition(take.sample(0,viewport:view,bounds:bounds) == q)
                        }
                        prev = q
                    }
                    count += 1
                }
            }
        }
        print("PASS \(count) flights, monotone centre, bounds, exact endpoints and takeover")
    }
}
