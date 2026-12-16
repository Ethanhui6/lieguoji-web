import Foundation

@main enum MarchGait691Probe {
    static func main() {
        var gait = MarchGait()
        let valley = SIMD2<Float>(1, 1), ridge = SIMD2<Float>(5, 1), ferry = SIMD2<Float>(9, 1)
        var budget = 3
        var reads = 0
        func ground(_ point: SIMD2<Float>) -> Int16? {
            reads += 1
            if point == ferry { return nil }
            return point == valley ? 30 : 52
        }
        func slope(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ revision: UInt64 = 0) -> Float {
            gait.terrain(from: a, to: b, revision: revision, budget: &budget, height: ground)
        }
        for _ in 0..<60 { precondition(slope(valley, ridge) == 1) }
        precondition(reads == 2 && budget == 2)
        precondition(slope(ridge, valley) == -1 && slope(valley, ferry) == 0)
        precondition(budget == 0 && slope(valley, ridge) == 0 && reads == 6)
        budget = 2
        precondition(slope(valley, ridge) == 1 && slope(valley, ridge, 1) == 1 && budget == 0)

        func walk(_ speed: Float, _ slope: Float, _ fps: Int) -> MarchGait {
            var result = MarchGait()
            for tick in 0...fps {
                let point = SIMD2<Float>(speed * Float(tick) / Float(fps), 0)
                result.advance(position: point, speed: speed, dt: 1 / Double(fps),
                               damping: 1, walking: true, playing: true, slope: slope)
            }
            return result
        }
        let slow = walk(0.5, 0, 60), fast = walk(1.5, 0, 60)
        precondition(slow.phase > 0 && fast.phase > slow.phase)
        precondition(abs(walk(1.5, 0, 120).phase - fast.phase) < 0.001)
        let climb = walk(1.5, 1, 60), descent = walk(1.5, -1, 60)
        precondition(climb.phase == descent.phase && climb.blend > descent.blend)
        var still = fast
        still.advance(position: ferry, speed: 80, dt: 2, damping: 1, walking: true, playing: false, slope: 0)
        precondition(still.phase == fast.phase && still.blend == fast.blend)
        still.advance(position: ferry, speed: 80, dt: 2, damping: 1, walking: true, playing: true, slope: 0)
        precondition(still.phase == fast.phase)
        still.advance(position: ridge, speed: 80, dt: 2, damping: 1, walking: false, playing: true, slope: 0)
        precondition(still.phase == fast.phase)
        still.advance(position: valley, speed: 80, dt: 2, damping: 1, walking: true, playing: true, slope: 0)
        precondition(still.phase - fast.phase < 0.61 && still.phase > fast.phase)
        still.advance(position: valley, speed: 0, dt: 0.02, damping: 1, walking: true, playing: true, slope: 0)
        precondition(still.blend == 0)
        print("PASS terrain cache and budget, uphill, downhill, water, pause, held position, turns, 60/120Hz and speed cap")
    }
}
