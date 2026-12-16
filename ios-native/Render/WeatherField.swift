import Foundation

/// A revision of the engine's weather events, before any camera projection.
/// R = snow, G = dry wind, B = rain, A = 128 + harvest or 128 - plague.
/// Atlas endpoints are never the source of game state. No rainfall or wind
/// strength is inferred from a nation's colour or from its position on screen.
struct WeatherField: Sendable {
    typealias Zone = (x: Float, y: Float, radius: Float, kind: Float)
    let columns: Int
    let rows: Int
    let rgba: [UInt8]
    let storms: CGRect
    let stormDisks: [SIMD3<Float>]
    let groundDisks: [SIMD3<Float>]

    /// Only run after a new disaster list, never on a new frame, zoom or turn.
    /// One texture sample replaces the separate per-fragment loops over the
    /// first twelve events. At most 256 KiB, regardless of map resolution.
    init?(width: Float, height: Float, zones: [Zone]) {
        guard !zones.isEmpty, width.isFinite, height.isFinite,
              width >= 1, height >= 1 else { return nil }
        let scale = 256 / max(width, height)
        let nx = max(1, Int((width * scale).rounded()))
        let ny = max(1, Int((height * scale).rounded()))
        let dx = width / Float(nx), dy = height / Float(ny)
        var pixels = [UInt8](repeating: 0, count: 4 * nx * ny)
        for i in stride(from: 3, to: pixels.count, by: 4) { pixels[i] = 128 }
        var covered = false
        var bounds = CGRect.null
        var airborne = [SIMD3<Float>](), ground = [SIMD3<Float>]()
        let filterMargin = (dx * dx + dy * dy).squareRoot()
        for z in zones {
            guard z.x >= 0, z.x <= width, z.y >= 0, z.y <= height,
                  z.radius.isFinite, z.radius > 0, z.kind >= 1, z.kind <= 5,
                  z.kind.rounded() == z.kind else { continue }
            let r = max(max(dx, dy) * 1.5, min(max(width, height), z.radius))
            let left = max(0, Int(max(0, z.x - r) / dx))
            let top = max(0, Int(max(0, z.y - r) / dy))
            let right = min(nx - 1, Int(min(width, z.x + r) / dx))
            let bottom = min(ny - 1, Int(min(height, z.y + r) / dy))
            guard left <= right, top <= bottom else { continue }
            let kind = Int(z.kind)
            // The texture uses linear filtering. Include the diagonal support
            // of one texel so that the last visible fringe is never dropped.
            let disk = SIMD3(z.x, z.y, r + filterMargin)
            if kind < 4 {
                airborne.append(disk)
                bounds = bounds.union(CGRect(x: Double(z.x - r - dx), y: Double(z.y - r - dy),
                                              width: 2 * Double(r + dx), height: 2 * Double(r + dy)))
            } else {
                ground.append(disk)
            }
            for y in top...bottom {
                let ry = ((Float(y) + 0.5) * dy - z.y) / r
                for x in left...right {
                    let rx = ((Float(x) + 0.5) * dx - z.x) / r
                    let d2 = rx * rx + ry * ry
                    if d2 >= 1 { continue }
                    // Flat centre, soft edge. A farther marker never overwrites
                    // a nearer one. Equal weights resolve independent of order.
                    let t = min(1, (1 - d2) / 0.94)
                    let alpha = t * t * (3 - 2 * t)
                    let i = (y * nx + x) * 4
                    if kind <= 3 {
                        let value = UInt8((255 * alpha).rounded())
                        let channel = i + kind - 1
                        pixels[channel] = max(pixels[channel], value)
                    } else {
                        let old = Int(pixels[i + 3]) - 128
                        let v = Int((127 * alpha).rounded()) * (kind == 4 ? -1 : 1)
                        if abs(v) > abs(old) || (abs(v) == abs(old) && v < old) {
                            pixels[i + 3] = UInt8(128 + v)
                        }
                    }
                    covered = true
                }
            }
        }
        guard covered else { return nil }
        columns = nx
        rows = ny
        rgba = pixels
        storms = bounds
        stormDisks = airborne
        groundDisks = ground
    }
}

/// Display time belongs to one world. A pause may last for hours without
/// drawing a single frame. Resume from the old phase, never wall-clock time.
struct WeatherClock {
    private var previous: Double?
    private(set) var phase: Double = 0
    mutating func suspend() { previous = nil }
    mutating func tick(_ now: Double, moving: Bool) {
        guard moving, now.isFinite else { suspend(); return }
        defer { previous = now }
        guard let previous else { return }
        phase += max(0, min(0.1, now - previous))
    }
}

/// Ground accumulation is independent of the live storm. The two GPU
/// channels are deposited strength and remaining simulation days. Preserve
/// separate melt dates when a second storm ends in another province.
struct GroundSnow: Sendable {
    static let duration = 18
    private(set) var columns = 0, rows = 0, deposited = 0, remaining = 0
    private var falling = [UInt8]()
    private(set) var rg = [UInt8]()

    func age(on day: Int) -> Float? {
        guard day >= deposited, day-deposited < remaining else { return nil }
        return Float(day-deposited)
    }

    mutating func forgetDrifts() {
        rg = []
        remaining = 0
    }

    mutating func replace(with field: WeatherField?, day: Int) {
        guard day >= 0 else { self = Self(); return }
        if day < deposited { self = Self() }
        var fresh = [UInt8]()
        if let field {
            if field.columns != columns || field.rows != rows { self = Self() }
            columns = field.columns
            rows = field.rows
            for i in stride(from:0,to:field.rgba.count,by:4) where field.rgba[i] != 0 {
                // Mirror localWeather's snow/rain divide. Mixed fronts must
                // not deposit the unfiltered snow channel on the rainy side.
                let red = Float(field.rgba[i]), blue = Float(field.rgba[i+2])
                let t = max(0,min(1,((red-blue)/255 + 0.14)/0.28))
                let snow = red-min(red,blue)*(1-t*t*(3-2*t))
                guard snow >= 0.5 else { continue }
                if fresh.isEmpty { fresh = [UInt8](repeating:0,count:columns*rows) }
                fresh[i/4] = UInt8(snow.rounded())
            }
        }
        guard falling != fresh else { return }
        defer { falling = fresh }
        if falling.isEmpty && rg.isEmpty { return }
        let elapsed = min(Self.duration,day-deposited)
        let size = columns*rows
        if rg.isEmpty { rg = [UInt8](repeating:0,count:2*size) }
        remaining = 0
        for i in 0..<size {
            let was = falling.isEmpty ? 0 : falling[i]
            let now = fresh.isEmpty ? 0 : fresh[i]
            let old = rg[2*i]
            var days = max(0,Int(rg[2*i+1])-elapsed)
            var amount = days > 0 ? old : 0
            if was > now && (was >= amount || Int(was)*Self.duration > Int(amount)*days) {
                amount = was
                days = Self.duration
            }
            if now >= amount { amount = 0; days = 0 }
            rg[2*i] = amount
            rg[2*i+1] = UInt8(days)
            remaining = max(remaining,days)
        }
        deposited = day
        if remaining == 0 { rg = [] }
    }
}

/// The map's committed step advances even when the particle layer is off.
/// Replaying an older turn does not restore a historical weather roster.
struct SnowTimeline {
    private var epoch: Int?
    private var replay = false
    private(set) var day = 0

    mutating func advance(day next: Int, epoch nextEpoch: Int, replay nextReplay: Bool) -> Bool {
        let reset = nextEpoch != epoch || next < day || replay != nextReplay
        day = max(0,next)
        epoch = nextEpoch
        replay = nextReplay
        return reset
    }
}
