@main enum ReliefComposition706Probe {
    static func main() {
        func reuse(_ scale: Double, _ pitch: Double = 1, _ output: Double = 1,
                   w: Int = 4096, h: Int = 2048) -> Bool {
            ReliefComposition.canReuse(scale: scale, pitchCosine: pitch, pixelsPerPoint: output,
                                       mapWidth: 1024, mapHeight: 512, texelsX: w, texelsY: h)
        }
        precondition(!reuse(7.99) && reuse(8))
        precondition(!reuse(13, 0.5) && reuse(13, 0.5, 2))
        precondition(!reuse(13, 1, 1, h: 4096) && reuse(23, 1, 1, h: 4096))
        precondition(!reuse(.nan) && !reuse(.infinity) && !reuse(34, 0))
        precondition(!reuse(34, 1, 1, w: 0))
        for depth in [Float(0), 0.05, 0.051, 0.5, 1, 1.6] {
            for terrain in [true, false] {
                for thematic in [true, false] {
                    for satellite in [true, false] {
                        let mix: Float = terrain ? (satellite ? 0.34 : 0.68) : (thematic ? 0.22 : 0.42)
                        let old: Float = depth > 0.05 && (!satellite || terrain) ? min(0.92, mix * depth) : 0
                        precondition(ReliefComposition.strength(depth: depth, terrain: terrain,
                                                               thematic: thematic, satellite: satellite) == old)
                    }
                }
            }
        }
        print("PASS projected texel size, pitch, render scale, invalid inputs and 48 relief strengths")
    }
}
