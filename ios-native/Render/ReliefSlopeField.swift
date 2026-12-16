/// A pair of box filters gives a tent-shaped neighbourhood for the normals.
/// Land heights and weights are summed independently, so an inlet never
/// lowers a summit. Source altitude stays exact for coast, snow and biomes.
enum ReliefSlopeField {
    static func radius(width: Int) -> Int { min(3, max(1, width / 436)) }

    static func bake(_ heightMap: ContiguousArray<UInt8>, width: Int, height: Int, seaLevel: UInt8) -> [UInt32]? {
        guard width > 0, height > 0, width <= heightMap.count / height,
              width * height == heightMap.count else { return nil }
        let radius = Self.radius(width: width)
        // Upper 12 bits count samples, lower 20 sum their heights. Four
        // 7-wide passes weigh at most 2401 samples (612255 at UInt8.max).
        let unit: UInt32 = 1 << 20
        var field = heightMap.map { $0 < seaLevel ? UInt32(0) : unit + UInt32($0) }
        var row = [UInt32](repeating: 0, count: max(width, height))
        // Work in place. A line is copied before its sliding window writes it.
        for _ in 0..<2 {
            for vertical in [false, true] {
                let span = vertical ? height : width
                let count = vertical ? width : height
                let stride = vertical ? width : 1
                for i in 0..<count {
                    let offset = vertical ? i : i * width
                    for j in 0..<span { row[j] = field[offset + j * stride] }
                    var sum: UInt32 = 0
                    for j in 0..<min(span, radius) { sum += row[j] }
                    for j in 0..<span {
                        if j > radius { sum -= row[j - radius - 1] }
                        if j + radius < span { sum += row[j + radius] }
                        field[offset + j * stride] = sum
                    }
                }
            }
        }
        for i in field.indices {
            let raw = UInt32(heightMap[i])
            let count = field[i] >> 20
            let total = field[i] & (unit - 1)
            let surface = raw < seaLevel || count == 0 ? 0 : ((total << 8) + count / 2) / count
            field[i] = raw << 16 | surface
        }
        return field
    }
}
