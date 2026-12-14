import Foundation

/// Bespoke Islamic / Persian / Arab / Egyptian Imperial Capital (`style == 5`).
/// Hero landmarks: Great Ribbed Turquoise-Lapis Dome Imperial Mosque with 4 slender tiered minarets
/// & arched Sahn fountain courtyard, sandstone crenelated walls with recessed Iwan portal gates,
/// Charbagh oasis palm garden & royal pavilion, vaulted multi-dome Souk bazaar, windcatcher badgirs,
/// stepped sandstone courtyard residences, and NW Astronomer's Madrasa (Precinct-compatible).
enum CapitalIslamic {
    typealias V = SIMD3<Float>

    static func make(detail: Bool, markingCenterpiece: ((Range<Int>) -> Void)? = nil) -> [PalaceMesh.Vertex] {
        let b = CapitalBuilder(detail: detail, reserve: 46_000)

        let sandstone = V(0.84, 0.72, 0.54)
        let ochreWall = V(0.76, 0.62, 0.44)
        let cream     = V(0.92, 0.85, 0.71)
        let marble    = V(0.93, 0.90, 0.83)
        let turquoise = V(0.14, 0.60, 0.64)
        let lapis     = V(0.15, 0.34, 0.62)
        let terracotta = V(0.72, 0.39, 0.24)
        let gold      = V(0.94, 0.75, 0.30)
        let water     = V(0.15, 0.52, 0.57)
        let palmGreen = V(0.24, 0.47, 0.21)
        let shadowBay = V(0.32, 0.25, 0.18)
        let warmGlass = V(0.92, 0.72, 0.34)

        // 1. Sun-Baked Flagstone Urban Foundation & Ceremonial Avenues
        b.layCapitalFoundation(ground: sandstone * 0.88, mainRoad: cream * 0.96, sideRoad: sandstone * 0.96, trim: turquoise * 0.85)

        // 2. Sandstone Crenelated Curtain Walls, Turquoise Tile Frieze & 4 Octagonal Corner Bastions
        for sign: Float in [-1, 1] {
            for offset: Float in [-1, 1] {
                b.block(sign * 2.24, offset * 3.52, 3.50, 0.26, 0.02, 0.43, sandstone)
                // Turquoise glazed ceramic frieze ribbon along top of outer curtain walls
                b.block(sign * 2.24, offset * 3.52, 3.50, 0.27, 0.42, 0.04, turquoise)
                let near = 0.41 + offset * 0.28, far = offset * 3.52
                b.block(sign * 4.02, (near + far) * 0.5, 0.26, abs(far - near), 0.02, 0.43, sandstone)
                b.block(sign * 4.02, (near + far) * 0.5, 0.27, abs(far - near), 0.42, 0.04, turquoise)

                // Octagonal Corner Bastion crowned with turquoise mini-dome & gilded finial
                let cx = sign * 3.99, cy = offset * 3.50
                b.drum(cx, cy, 0.02, 0.34, 0.31, 0.62, sandstone * 1.04, sides: 8)
                b.drum(cx, cy, 0.64, 0.35, 0.35, 0.06, lapis, sides: 8)
                b.dome(cx, cy, 0.70, 0.28, 0.30, turquoise * 1.02, trim: gold, pointed: 0.35, ribs: false, finial: true)

                if detail {
                    for i in 0..<15 {
                        b.block(sign * (0.68 + Float(i) * 0.21), offset * 3.53, 0.10, 0.24, 0.46, 0.075, cream)
                        b.block(sign * 4.02, near + (far - near) * (Float(i) + 0.5) / 15, 0.24, 0.10, 0.46, 0.075, cream)
                    }
                }
            }

            // North & South Monumental Pishtaq Iwan Portal Gates (exact clearance |x| <= 0.31, lintel z >= 0.57)
            let gateY: Float = sign < 0 ? -3.59 : 3.52
            let depth: Float = sign < 0 ? 0.44 : 0.58
            b.archGate(0, gateY, 0.02, 1.38, depth, 0.94, 0.64, 0.58, cream * 0.98, trim: lapis, facingY: true, pointed: true)
            // Ornamental turquoise pishtaq portal frame & crowning merlons
            b.block(0, gateY, 1.42, depth * 0.94, 0.94, 0.08, turquoise)
            // Flanking slender gatehouse turrets with warm night lanterns
            for side: Float in [-1, 1] {
                let tx = side * 0.66
                let th: Float = sign > 0 ? 0.96 : 0.82
                b.drum(tx, gateY, 0.02, 0.16, 0.14, th, sandstone * 1.04, sides: 8)
                b.drum(tx, gateY, th + 0.02, 0.18, 0.18, 0.055, gold, sides: 8, lamp: 0.98)
                b.dome(tx, gateY, th + 0.075, 0.14, 0.22, lapis * 1.15, trim: gold, pointed: 0.45, ribs: false, finial: true)
            }

            // East & West arched Iwan Gates at (±4.02, 0.41)
            b.archGate(sign * 4.02, 0.41, 0.02, 1.08, 0.48, 0.72, 0.56, 0.50, cream * 0.96, trim: turquoise, facingY: false, pointed: true)
            b.dome(sign * 4.02, 0.41, 0.74, 0.24, 0.24, turquoise, trim: gold, pointed: 0.30, ribs: false, finial: true)
        }

        // 3. HERO CENTERPIECE: Great Turquoise-Lapis Imperial Mosque & 4 Slender Minarets (x=0, y=-1.75)
        b.floor(0, -1.72, 3.40, 2.80, 0.048, marble * 0.96)
        // Stepped marble platform
        b.block(0, -1.82, 2.64, 2.34, 0.048, 0.09, marble * 0.98)
        b.block(0, -1.82, 2.48, 2.18, 0.138, 0.06, marble * 1.02)
        for step in 0..<4 {
            let k = Float(step)
            b.block(0, -0.62 + k * 0.08, 1.06, 0.085, 0.048, 0.15 - k * 0.034, marble)
        }
        let mZ: Float = 0.198
        let heroStart = b.vertices.count

        // Sanctuary prayer hall (north half of mosque complex, y ≈ -2.14)
        b.block(0, -2.14, 2.08, 1.24, mZ, 0.54, cream)
        b.block(0, -2.14, 2.12, 1.28, mZ + 0.54, 0.055, lapis)
        // Monumental south Pishtaq Iwan Portal facing the courtyard
        b.block(0, -1.48, 0.76, 0.18, mZ, 0.82, lapis * 1.05)
        b.block(0, -1.46, 0.54, 0.16, mZ, 0.62, shadowBay * 0.90)
        b.block(0, -1.47, 0.42, 0.16, mZ + 0.06, 0.42, warmGlass, lamp: 1.02)
        // Central Octagonal Clerestory Drum with glowing arched windows
        b.drum(0, -2.14, mZ + 0.59, 0.68, 0.65, 0.28, cream * 1.02, sides: 12)
        b.drum(0, -2.14, mZ + 0.67, 0.67, 0.66, 0.12, warmGlass, sides: 12, cap: false, lamp: 0.98)
        // GRAND RIBBED TURQUOISE-LAPIS DOME (rising heroically with gilded crescent finial to z = 1.94!)
        b.dome(0, -2.14, mZ + 0.86, 0.67, 0.74, turquoise * 1.04, trim: gold, pointed: 0.42, ribs: true, finial: true)
        // Two flanking subsidiary turquoise domes over side bays
        for s: Float in [-1, 1] {
            b.drum(s * 0.78, -2.14, mZ + 0.59, 0.28, 0.27, 0.11, cream, sides: 8)
            b.dome(s * 0.78, -2.14, mZ + 0.70, 0.27, 0.30, lapis * 1.14, trim: gold, pointed: 0.32, ribs: false, finial: true)
        }

        // FOUR TALL SLENDER TIERED MINARETS framing the sanctuary & Sahn courtyard!
        let minaretCoords: [(Float, Float, Float)] = [
            (-1.14, -2.72, 1.38), (1.14, -2.72, 1.38),
            (-1.14, -0.92, 1.24), (1.14, -0.92, 1.24)
        ]
        for (mx, my, mh) in minaretCoords {
            b.block(mx, my, 0.25, 0.25, mZ, 0.24, sandstone * 1.04)
            b.drum(mx, my, mZ + 0.24, 0.105, 0.088, mh * 0.54, cream, sides: 8)
            // First cantilevered balcony (sherefe) glowing at dusk
            b.drum(mx, my, mZ + 0.24 + mh * 0.54, 0.138, 0.145, 0.06, gold, sides: 8, lamp: 1.08)
            b.drum(mx, my, mZ + 0.30 + mh * 0.54, 0.082, 0.068, mh * 0.24, cream * 1.04, sides: 8)
            // Second upper lantern balcony
            b.drum(mx, my, mZ + 0.30 + mh * 0.78, 0.108, 0.112, 0.05, turquoise * 1.12, sides: 8, lamp: 1.02)
            // Pointed turquoise-gold spirelet
            b.drum(mx, my, mZ + 0.35 + mh * 0.78, 0.072, 0, 0.25, lapis * 1.15, sides: 8, cap: false)
            b.drum(mx, my, mZ + 0.59 + mh * 0.78, 0.018, 0, 0.08, gold, sides: 6, cap: false)
        }
        if detail { markingCenterpiece?(heroStart..<b.vertices.count) }

        // Sahn Open Marble Ablution Courtyard (south half of mosque, y ≈ -1.06) + Cloister Arcades
        b.fountain(0, -1.08, mZ, 0.22, marble, water, lamp: 0.45)
        for s: Float in [-1, 1] {
            // Arched cloister wings flanking the Sahn
            b.block(s * 0.98, -1.16, 0.22, 0.88, mZ, 0.28, cream * 0.96)
            for k in 0..<3 {
                b.dome(s * 0.98, -1.42 + Float(k) * 0.26, mZ + 0.28, 0.105, 0.10, sandstone * 1.04, trim: gold, pointed: 0.2, ribs: false, finial: false)
            }
            b.palmTree(s * 0.56, -1.06, mZ, 0.44, palmGreen)
        }

        // 4. SECONDARY HERO: Royal Charbagh Oasis Garden & Palace Pavilion (NE Ward, x=3.02, y=-2.08)
        b.floor(3.04, -2.10, 1.54, 1.84, 0.044, sandstone * 0.94)
        // Four-part symmetrical Charbagh lawns & crossed turquoise canals
        for lx: Float in [-0.36, 0.36] {
            for ly: Float in [-0.42, 0.42] {
                b.floor(3.04 + lx, -2.10 + ly, 0.58, 0.68, 0.052, palmGreen * 0.85)
                b.palmTree(3.04 + lx, -2.10 + ly, 0.052, 0.44 + (lx > 0 ? 0.06 : 0), palmGreen)
            }
        }
        b.floor(3.04, -2.10, 0.18, 1.66, 0.056, water)
        b.floor(3.04, -2.10, 1.38, 0.18, 0.056, water)
        // Central octagonal garden pavilion with turquoise dome & glowing arches
        b.block(3.04, -2.10, 0.56, 0.56, 0.056, 0.10, marble)
        b.drum(3.04, -2.10, 0.156, 0.24, 0.24, 0.30, cream, sides: 8, lamp: 0.65)
        b.dome(3.04, -2.10, 0.456, 0.25, 0.28, turquoise * 1.08, trim: gold, pointed: 0.38, ribs: true, finial: true)

        // 5. NW PRECINCT-COMPATIBLE ASTRONOMER'S MADRASA COURTYARD (x=-3.11, y=-2.56)
        b.floor(-3.11, -2.56, 1.44, 1.16, 0.044, cream * 0.94)
        b.fountain(-3.11, -2.56, 0.048, 0.14, marble, water, lamp: 0.38)
        b.block(-3.11, -2.98, 1.24, 0.24, 0.046, 0.28, sandstone * 1.02)
        b.dome(-3.11, -2.98, 0.326, 0.18, 0.22, lapis * 1.12, trim: gold, pointed: 0.32, ribs: false, finial: true)
        for s: Float in [-1, 1] {
            b.block(-3.11 + s * 0.56, -2.56, 0.20, 0.72, 0.046, 0.24, ochreWall * 1.06)
        }
        b.cypressTree(-2.72, -2.26, 0.046, 0.42)
        b.cypressTree(-3.50, -2.26, 0.046, 0.40)

        // 6. CENTRAL OASIS CROSSROADS FOUNTAIN & VAULTED SOUK BAZAAR (SW & SE)
        b.floor(0, 0.41, 1.22, 0.98, 0.040, marble * 0.96)
        b.fountain(0, 0.41, 0.040, 0.22, marble, water, lamp: 0.50)

        // Grand Covered Souk / Vaulted Bazaar in SE & SW inner quarters (±1.28, 1.46)
        for s: Float in [-1, 1] {
            let bx = s * 1.28, by: Float = 1.46
            b.floor(bx, by, 1.46, 1.18, 0.042, sandstone * 0.94)
            // Long vaulted arcade hall topped by a row of 4 sunlit mudbrick domes!
            b.block(bx, by - 0.18, 1.26, 0.42, 0.042, 0.30, ochreWall * 1.06)
            for k in 0..<4 {
                let dx = bx - 0.45 + Float(k) * 0.30
                b.dome(dx, by - 0.18, 0.342, 0.145, 0.14, sandstone * 1.08, trim: gold, pointed: 0.22, ribs: false, finial: false)
            }
            b.windowsSouth(bx, by + 0.03, 0.09, 1.08, 0.20, cols: 5, rows: 1, glass: warmGlass, glow: 0.96)
            // Colourful silk bazaar stalls & awnings in front
            for j in -1...1 {
                let sx = bx + Float(j) * 0.40
                let cloth = j == 0 ? terracotta : (j < 0 ? turquoise * 0.95 : gold * 0.92)
                b.block(sx, by + 0.34, 0.30, 0.24, 0.044, 0.14, shadowBay)
                b.block(sx, by + 0.34, 0.34, 0.28, 0.184, 0.04, cloth)
            }
            // Traditional Persian Windcatcher (Badgir) cooling tower
            b.block(bx + s * 0.48, by - 0.40, 0.22, 0.18, 0.042, 0.62, cream * 0.96)
            b.block(bx + s * 0.48, by - 0.40, 0.24, 0.20, 0.662, 0.04, turquoise)
        }

        // 7. STEPPED SANDSTONE COURTYARD HOUSES & WIND TOWERS (Outer Wards)
        func oasisWard(_ cx: Float, _ cy: Float, seed: Int) {
            b.floor(cx, cy, 1.46, 1.14, 0.041, sandstone * 0.90)
            let hues = [sandstone, cream * 0.96, ochreWall * 1.06, V(0.86, 0.74, 0.58)]
            for i in 0..<3 {
                let hx = cx + (Float(i) - 1) * 0.45
                let hh: Float = 0.24 + Float((seed + i * 2) % 3) * 0.08
                let c = hues[(seed + i) % hues.count]
                b.block(hx, cy - 0.26, 0.40, 0.44, 0.042, hh, c)
                // Flat roof parapet rim
                b.block(hx, cy - 0.26, 0.42, 0.46, 0.042 + hh, 0.035, cream)
                if i == 1 && seed.isMultiple(of: 2) {
                    b.dome(hx, cy - 0.26, 0.077 + hh, 0.15, 0.16, c * 1.04, trim: gold, pointed: 0.25, ribs: false, finial: false)
                }
                b.windowsSouth(hx, cy - 0.04, 0.09, 0.28, hh * 0.70, cols: 2, rows: 1, glass: warmGlass, glow: 0.88)
            }
            for i in 0..<2 {
                let hx = cx + (i == 0 ? -0.35 : 0.35)
                let hh: Float = 0.20 + Float((seed + i) % 3) * 0.07
                let c = hues[(seed + i + 2) % hues.count]
                b.block(hx, cy + 0.28, 0.52, 0.38, 0.042, hh, c)
                b.block(hx, cy + 0.28, 0.54, 0.40, 0.042 + hh, 0.032, cream)
                b.windowsSouth(hx, cy + 0.47, 0.08, 0.38, hh * 0.68, cols: 3, rows: 1, glass: warmGlass, glow: 0.85)
            }
            // Private oasis courtyard palm
            b.palmTree(cx, cy + 0.26, 0.042, 0.38, palmGreen)
        }

        oasisWard(-3.11, -0.82, seed: 1)
        oasisWard(-3.11, 1.46, seed: 2)
        oasisWard(-1.28, 2.70, seed: 3)
        oasisWard(-3.11, 2.70, seed: 4)
        oasisWard(3.11, -0.56, seed: 5)
        oasisWard(3.11, 1.46, seed: 6)
        oasisWard(1.28, 2.70, seed: 7)
        oasisWard(3.11, 2.70, seed: 8)

        // 8. Avenue Date Palms & Warm Brass Lanterns
        for sign: Float in [-1, 1] {
            for i in 0..<6 {
                b.streetLantern(sign * 0.36, 0.92 + Float(i) * 0.42, 0.036, ochreWall, gold, lamp: 1.08)
            }
            for i in 0..<3 {
                b.palmTree(sign * 0.48, 1.15 + Float(i) * 0.84, 0.036, 0.40 + Float(i % 2) * 0.06, palmGreen)
            }
        }
        return b.vertices
    }
}
