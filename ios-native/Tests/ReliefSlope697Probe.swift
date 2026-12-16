@main enum ReliefSlope697Probe {
    static func main() {
        func run(_ h: ContiguousArray<UInt8>, width w: Int) -> [UInt32] {
            let result = ReliefSlopeField.bake(h, width: w, height: h.count / w, seaLevel: 20)!
            for i in h.indices {
                precondition(result[i] >> 16 == h[i])
                precondition((result[i] & 65535 == 0) == (h[i] < 20))
            }
            return result.map { $0 & 65535 }
        }
        for w in [1, 15, 896, 1536] {
            let flat = ContiguousArray<UInt8>(repeating: 255, count: w * 15)
            precondition(run(flat, width: w).allSatisfy { $0 == 255 * 256 })
            var coast = ContiguousArray<UInt8>(repeating: 77, count: w * 15)
            for i in coast.indices where (i % w < w / 3 || i % 53 == 0) { coast[i] = 3 }
            precondition(run(coast, width: w).allSatisfy { $0 == 0 || $0 == 77 * 256 })
        }
        let profile: [UInt8] = [24,24,24,24,57,57,88,88,88,57,57,24,24,24,24]
        let ridge = run(ContiguousArray(profile), width: 15)
        let valley = run(ContiguousArray(profile.map { 112 - $0 }), width: 1)
        precondition(ridge == Array(ridge.reversed()) && ridge[3] < ridge[4] && ridge[4] < ridge[5])
        precondition(ridge[5] < ridge[6] && ridge[6] < ridge[7] && valley[6] > valley[7])
        for i in profile.indices { precondition(abs(Int(ridge[i]) + Int(valley[i]) - 112 * 256) <= 1) }
        precondition(ReliefSlopeField.bake([1,2], width: 0, height: 1, seaLevel: 20) == nil)
        print("PASS original elevations and coastline, max height, smooth opposite ridge/valley, all radii, invalid shape")
    }
}
