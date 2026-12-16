/// The land shader uses trilinear sampling. The separate relief layer can
/// use anisotropy. Reuse a sample only when even the compressed axis spans
/// at least two screen pixels per texel, including render scale and pitch.
enum ReliefComposition {
    static func canReuse(scale: Double, pitchCosine: Double, pixelsPerPoint: Double,
                         mapWidth: Float, mapHeight: Float, texelsX: Int, texelsY: Int) -> Bool {
        guard mapWidth >= 1, mapHeight >= 1, mapWidth.isFinite, mapHeight.isFinite,
              texelsX > 0, texelsY > 0, scale > 0, pitchCosine > 0, pixelsPerPoint > 0 else { return false }
        let pixels = scale * pitchCosine * pixelsPerPoint
        let density = max(Double(texelsX) / Double(mapWidth), Double(texelsY) / Double(mapHeight))
        return pixels.isFinite && pixels >= 2 * density
    }

    static func strength(depth: Float, terrain: Bool, thematic: Bool, satellite: Bool) -> Float {
        guard depth > 0.05, !satellite || terrain else { return 0 }
        let base: Float = terrain ? (satellite ? 0.34 : 0.68) : (thematic ? 0.22 : 0.42)
        return min(0.92, base * depth)
    }
}
