import Foundation

@main enum SkyViewport689Probe {
    static func main() {
        let size = CGSize(width: 300, height: 200)
        let sky = MapCamera(centerX: 800, centerY: 450, scale: 10)
        var air = SkyViewport()
        air.includeFlight(from: SIMD2(200, 524), to: SIMD2(1400, 524), expires: nil)
        // Neither endpoint nor the straight chord is visible. The actual
        // curved path passes through the middle of the screen.
        for i in 0..<16 {
            let tilted = sky.oriented(heading: Double(i) * .pi / 8, pitch: .pi / 4)
            precondition(air.visibility(camera: tilted, size: size).animate)
        }
        let distant = MapCamera(centerX: 800, centerY: 340, scale: 10)
        precondition(!air.visibility(camera: distant, size: size).draw)
        precondition(air.visibility(camera: sky, size: size).draw)
        air.reset()
        precondition(!air.visibility(camera: sky, size: size).draw)
        air.includeFlight(from: SIMD2(1500, 200), to: SIMD2(1450, 260), expires: nil)
        air.includeFlight(from: SIMD2(780, 450), to: SIMD2(820, 450), expires: 1)
        precondition(air.visibility(camera: sky, size: size, time: 0.99).animate)
        precondition(!air.visibility(camera: sky, size: size, time: 1).draw)
        // The remaining offscreen flight cannot keep a static ring animating.
        air.includeRing(center: SIMD2(774, 450), radius: 12, animated: false)
        let still = air.visibility(camera: sky, size: size, time: 2)
        precondition(still.draw && !still.animate)
        air.includeRing(center: SIMD2(828, 450), radius: 12, animated: true)
        precondition(!air.visibility(camera: sky, size: size, time: 2).animate)
        precondition(air.visibility(camera: sky, size: CGSize(width: 330, height: 200), time: 2).animate)
        air.reset()
        air.includeFlight(from: SIMD2(731, 450), to: SIMD2(781.5, 450), expires: nil)
        precondition(air.visibility(camera: sky, size: size).draw) // 35 pt beyond left edge
        air.reset()
        air.includeFlight(from: SIMD2(500, 450), to: SIMD2(800, 750), expires: nil)
        precondition(!air.visibility(camera: sky, size: size).draw) // empty corner of a diagonal path

        let field = WeatherField(width: 1600, height: 900,
                                 zones: [(100, 450, 24, 1), (1500, 450, 24, 3), (800, 450, 20, 4)])!
        var weather = SkyViewport(storms: field.stormDisks, ground: field.groundDisks)
        let ground = weather.visibility(camera: sky, size: size)
        precondition(ground.draw && !ground.animate)
        let empty = MapCamera(centerX: 1100, centerY: 450, scale: 10)
        precondition(!weather.visibility(camera: empty, size: size).draw)
        let snowy = MapCamera(centerX: 100, centerY: 450, scale: 10)
        precondition(weather.visibility(camera: snowy, size: size).animate)
        let wetEdge = MapCamera(centerX: 1458, centerY: 450, scale: 10)
        precondition(weather.visibility(camera: wetEdge, size: size).animate)
        let swept = MapCamera(centerX: 100, centerY: 495, scale: 10)
        precondition(!weather.visibility(camera: swept, size: size).animate)
        precondition(weather.visibility(camera: swept.oriented(heading: 0, pitch: .pi / 4), size: size).animate)
        precondition(!weather.visibility(camera: empty, size: size).animate)
        print("PASS curved crossing, tilted lens, edge effects, fading, static rings, weather gaps and resume")
    }
}
