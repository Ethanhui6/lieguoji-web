import Foundation

/// Bespoke Slavic / Kievan Rus' / Muscovite Kremlin Imperial Capital (`culture == slavic / russian / polish`).
/// Hero landmarks: raised Red-Square limestone & red-brick cathedral sanctuary terrace crowned by a
/// multi-dome St. Basil's Onion-Dome Cathedral (hot-swapped by sculpted `onion_cathedral.lgm`),
/// fortified red-brick Kremlin curtain walls with swallowtail merlons & 4 Spasskaya emerald-tent corner towers,
/// NE Ivan-the-Great whitewashed golden-domed Belfry & Boyar Terem palace,
/// NW Precinct-compatible Orthodox timber cloister garden, and vibrant painted boyar izba wards.
enum CapitalSlavic {
    typealias V = SIMD3<Float>

    static func make(detail: Bool, markingCenterpiece: ((Range<Int>) -> Void)? = nil) -> [PalaceMesh.Vertex] {
        let b = CapitalBuilder(detail: detail, reserve: 48_000)

        let brick     = V(0.67, 0.25, 0.20)
        let darkBrick = V(0.54, 0.20, 0.16)
        let limestone = V(0.89, 0.87, 0.82)
        let cobble    = V(0.58, 0.56, 0.54)
        let emerald   = V(0.16, 0.48, 0.34)
        let cobalt    = V(0.17, 0.35, 0.64)
        let gold      = V(0.95, 0.78, 0.28)
        let timber    = V(0.42, 0.27, 0.16)
        let paleLog   = V(0.58, 0.43, 0.27)
        let spruce    = V(0.14, 0.30, 0.20)
        let amber     = V(0.98, 0.72, 0.28)

        // 1. Red-Square Cobble Plaza & Four-Gate Stone Avenues
        b.layCapitalFoundation(ground: cobble * 0.90, mainRoad: limestone * 0.90, sideRoad: cobble * 1.12, trim: brick * 0.96)

        // 2. Fortified Red-Brick Kremlin Walls, Swallowtail Battlements & 4 Emerald-Tent Corner Towers
        for sign: Float in [-1, 1] {
            for offset: Float in [-1, 1] {
                b.block(sign * 2.24, offset * 3.52, 3.50, 0.26, 0.02, 0.44, brick)
                b.block(sign * 2.24, offset * 3.52, 3.52, 0.28, 0.44, 0.04, limestone * 0.96)
                let near = 0.41 + offset * 0.28, far = offset * 3.52
                let midY = (near + far) * 0.5, spanY = abs(far - near)
                b.block(sign * 4.02, midY, 0.26, spanY, 0.02, 0.44, brick)
                b.block(sign * 4.02, midY, 0.28, spanY, 0.44, 0.04, limestone * 0.96)

                if detail {
                    // Iconic Kremlin swallowtail merlons along north/south & east/west walls
                    for i in 0..<13 {
                        b.block(sign * (0.74 + Float(i) * 0.23), offset * 3.53, 0.11, 0.23, 0.48, 0.09, brick * 1.06)
                        b.block(sign * 4.02, near + (far - near) * (Float(i) + 0.5) / 13, 0.23, 0.11, 0.48, 0.09, brick * 1.06)
                    }
                }

                // Corner Kremlin Watchtower: battered red-brick square base -> white stone ring -> octagonal green tent spire
                let cx = sign * 3.96, cy = offset * 3.46
                b.block(cx, cy, 0.64, 0.64, 0.02, 0.50, darkBrick, taper: 0.90)
                b.block(cx, cy, 0.62, 0.62, 0.52, 0.07, limestone)
                b.drum(cx, cy, 0.59, 0.24, 0.22, 0.24, brick * 1.08, sides: 8)
                b.drum(cx, cy, 0.83, 0.26, 0, 0.48, emerald * 1.06, sides: 8, cap: false)
                b.drum(cx, cy, 1.30, 0.032, 0, 0.15, gold, sides: 6, cap: false)
                if detail {
                    b.block(cx, cy + offset * 0.24, 0.07, 0.025, 0.64, 0.11, amber, lamp: 0.96)
                }
            }

            // North & South Spasskaya-Style Kremlin Gatehouses (clear opening |x| <= 0.31, lintel z >= 0.58)
            let gateY: Float = sign < 0 ? -3.59 : 3.52
            let depth: Float = sign < 0 ? 0.44 : 0.56
            b.archGate(0, gateY, 0.02, 1.48, depth, 0.78, 0.64, 0.58, brick * 1.04, trim: limestone, facingY: true, pointed: false)
            b.block(0, gateY, 0.92, depth * 0.92, 0.80, 0.24, limestone * 0.98)
            b.drum(0, gateY, 1.04, 0.30, 0.26, 0.22, brick * 1.08, sides: 8)
            b.drum(0, gateY, 1.26, 0.28, 0, 0.44, emerald * 1.04, sides: 8, cap: false)
            b.drum(0, gateY, 1.69, 0.03, 0, 0.14, gold, sides: 6, cap: false)
            if detail {
                // Glowing golden Spasskaya clock dial on south/north gate tower
                b.block(0, gateY + sign * (depth * 0.48), 0.18, 0.03, 0.85, 0.16, gold, lamp: 1.05)
                for s: Float in [-1, 1] {
                    b.block(s * 0.56, gateY + sign * (depth * 0.50), 0.07, 0.025, 0.48, 0.12, amber, lamp: 0.96)
                }
            }

            // East & West Kremlin Gatehouses at (±4.02, 0.41)
            b.archGate(sign * 4.02, 0.41, 0.02, 1.08, 0.48, 0.68, 0.56, 0.50, brick, trim: limestone, facingY: false, pointed: false)
            b.drum(sign * 4.02, 0.41, 0.70, 0.26, 0, 0.36, emerald, sides: 8, cap: false)
            b.drum(sign * 4.02, 0.41, 1.05, 0.025, 0, 0.11, gold, sides: 6, cap: false)
        }

        // 3. HERO CENTERPIECE: Elevated Red-Square Sanctuary Terrace & Multi-Dome Onion Cathedral (x=0, y=-1.86)
        b.floor(0, -1.78, 3.40, 2.82, 0.044, limestone * 0.92)
        b.block(0, -1.86, 2.40, 1.98, 0.044, 0.176, brick * 1.02, taper: 0.93)
        b.floor(0, -1.86, 2.24, 1.84, 0.221, limestone * 0.98)
        for step in 0..<4 {
            let k = Float(step)
            b.block(0, -0.82 + k * 0.085, 0.96, 0.09, 0.044, 0.176 - k * 0.040, limestone * 1.04)
        }
        let cZ: Float = 0.220
        let heroStart = b.vertices.count
        // Procedural St. Basil's Onion-Dome Cathedral fallback (hot-swapped by sculpted onion_cathedral.lgm)
        b.block(0, -1.86, 1.56, 1.38, cZ, 0.26, brick * 1.05)
        b.block(0, -1.86, 1.60, 1.42, cZ + 0.26, 0.05, limestone)
        b.windowsSouth(0, -1.17, cZ + 0.06, 0.96, 0.16, cols: 3, rows: 1, glass: amber, glow: 0.98)
        // Central soaring tent-roof sanctuary spire
        b.drum(0, -1.86, cZ + 0.31, 0.36, 0.34, 0.42, brick * 1.08, sides: 8)
        b.drum(0, -1.86, cZ + 0.73, 0.35, 0.14, 0.48, brick * 1.12, sides: 8)
        b.drum(0, -1.86, cZ + 1.21, 0.15, 0.14, 0.14, limestone, sides: 8)
        b.dome(0, -1.86, cZ + 1.35, 0.18, 0.24, gold, trim: gold * 1.14, pointed: 0.62, ribs: true, finial: true)
        // 4 iconic colorful flanking onion domes (emerald, cobalt, terracotta-gold, jade-blue)
        let domes: [(Float, Float, V)] = [
            (-0.56, -2.32, emerald * 1.12),
            ( 0.56, -2.32, cobalt * 1.14),
            (-0.56, -1.40, cobalt * 1.08),
            ( 0.56, -1.40, emerald * 1.06),
        ]
        for (dx, dy, tint) in domes {
            b.drum(dx, dy, cZ + 0.31, 0.21, 0.20, 0.36, limestone * 0.98, sides: 8)
            b.dome(dx, dy, cZ + 0.67, 0.25, 0.34, tint, trim: gold, pointed: 0.60, ribs: true, finial: true)
        }
        if detail { markingCenterpiece?(heroStart..<b.vertices.count) }

        // 4. SECONDARY HERO: Ivan-the-Great Whitewashed Bell Tower & Boyar Terem Palace (NE Ward, x=3.02, y=-1.92)
        b.floor(3.02, -1.92, 1.54, 1.88, 0.044, cobble * 1.06)
        // Tall octagonal whitewashed bell tower crowned with gilded onion dome
        b.drum(3.16, -2.26, 0.046, 0.36, 0.34, 0.62, limestone * 1.02, sides: 8)
        b.drum(3.16, -2.26, 0.666, 0.28, 0.27, 0.46, limestone * 1.05, sides: 8)
        b.dome(3.16, -2.26, 1.126, 0.26, 0.32, gold * 1.04, trim: gold * 1.16, pointed: 0.56, ribs: true, finial: true)
        if detail {
            b.block(3.16, -1.96, 0.09, 0.025, 0.74, 0.14, amber, lamp: 0.96)
        }
        // Adjoining Boyar Terem Palace hall with steep emerald roof
        b.block(2.86, -1.48, 1.08, 0.54, 0.046, 0.36, brick * 1.04)
        b.block(2.86, -1.48, 0.86, 0.44, 0.406, 0.20, limestone * 0.98)
        b.gableRoof(2.86, -1.48, 0.96, 0.52, 0.606, 0.22, emerald * 1.08, gableColor: gold * 0.92, alongX: true, ridgeTrim: gold)
        b.cypressTree(2.40, -2.56, 0.046, 0.46, spruce)
        b.cypressTree(3.64, -2.56, 0.046, 0.44, spruce)

        // 5. NW PRECINCT-COMPATIBLE ORTHODOX TIMBER CLOISTER (x=-3.11, y=-2.56)
        b.floor(-3.11, -2.56, 1.44, 1.18, 0.044, limestone * 0.90)
        b.block(-3.11, -2.90, 1.04, 0.38, 0.046, 0.28, paleLog)
        b.gableRoof(-3.11, -2.90, 1.14, 0.46, 0.326, 0.22, emerald, gableColor: timber, alongX: true, ridgeTrim: gold)
        b.dome(-3.11, -2.90, 0.52, 0.13, 0.17, gold, trim: gold * 1.12, pointed: 0.58, ribs: false, finial: true)
        b.cypressTree(-2.52, -2.20, 0.046, 0.44, spruce)
        b.cypressTree(-3.66, -2.20, 0.046, 0.46, spruce)

        // 6. CIVIC LOBNOYE MESTO ROUND DAIS & GOSTINY DVOR TRADING ARCADE
        b.drum(0, 0.41, 0.040, 0.42, 0.40, 0.09, limestone * 1.02, sides: 12)
        b.drum(0, 0.41, 0.130, 0.32, 0.32, 0.03, brick * 1.05, sides: 12)

        // Gostiny Dvor merchant arcade (SE, x=1.28, y=1.42)
        b.floor(1.28, 1.46, 1.44, 1.18, 0.042, cobble * 1.10)
        b.block(1.28, 1.32, 1.22, 0.52, 0.042, 0.38, limestone * 0.98)
        b.gableRoof(1.28, 1.32, 1.28, 0.58, 0.422, 0.22, emerald * 1.04, gableColor: limestone, alongX: true, ridgeTrim: gold)
        b.windowsSouth(1.28, 1.58, 0.10, 1.02, 0.24, cols: 5, rows: 1, glass: amber, glow: 0.92)
        // Small chapel bell turret on Gostiny Dvor corner
        b.drum(1.74, 1.78, 0.044, 0.16, 0.15, 0.44, brick, sides: 8)
        b.dome(1.74, 1.78, 0.484, 0.17, 0.22, cobalt * 1.12, trim: gold, pointed: 0.56, ribs: false, finial: true)

        // 7. SLAVIC TIMBER IZBA & BOYAR COURTYARD WARDS
        func izbaWard(_ cx: Float, _ cy: Float, seed: Int) {
            b.floor(cx, cy, 1.46, 1.16, 0.041, cobble * 0.96)
            let walls = [paleLog, limestone * 0.96, brick * 0.96, timber * 1.24]
            let roofs = [emerald, darkBrick, cobalt * 0.95, timber * 0.92]
            for i in 0..<2 {
                let hx = cx + (i == 0 ? -0.35 : 0.35)
                let hh: Float = 0.22 + Float((seed + i) % 3) * 0.06
                let wc = walls[(seed + i) % walls.count]
                let rc = roofs[(seed + i * 2) % roofs.count]
                b.block(hx, cy - 0.26, 0.56, 0.42, 0.042, hh, wc)
                b.gableRoof(hx, cy - 0.26, 0.62, 0.48, 0.042 + hh, 0.21, rc, gableColor: wc, alongX: true, ridgeTrim: gold * 0.88)
                if detail {
                    b.windowsSouth(hx, cy - 0.05, 0.08, 0.38, hh * 0.65, cols: 2, rows: 1, glass: amber, glow: 0.86)
                }
            }
            for i in 0..<2 {
                let hx = cx + (i == 0 ? -0.34 : 0.36)
                let hh: Float = 0.20 + Float((seed + i + 1) % 3) * 0.05
                let wc = walls[(seed + i + 2) % walls.count]
                let rc = roofs[(seed + i + 1) % roofs.count]
                b.block(hx, cy + 0.28, 0.54, 0.38, 0.042, hh, wc)
                b.gableRoof(hx, cy + 0.28, 0.60, 0.44, 0.042 + hh, 0.19, rc, gableColor: wc, alongX: false)
            }
            b.cypressTree(cx, cy + 0.02, 0.042, 0.36, spruce)
        }

        izbaWard(-3.11, -0.82, seed: 1)
        izbaWard(-1.28, 1.46, seed: 3)
        izbaWard(-3.11, 1.46, seed: 5)
        izbaWard(-1.28, 2.70, seed: 7)
        izbaWard(-3.11, 2.70, seed: 9)
        izbaWard(3.11, -0.56, seed: 2)
        izbaWard(3.11, 1.46, seed: 4)
        izbaWard(1.28, 2.70, seed: 6)
        izbaWard(3.11, 2.70, seed: 8)

        // 8. Street Lanterns & Northern Spruces along South Avenue
        for sign: Float in [-1, 1] {
            for i in 0..<6 {
                let ly = 0.92 + Float(i) * 0.42
                b.streetLantern(sign * 0.36, ly, 0.036, timber, amber, lamp: 1.06)
            }
            for i in 0..<3 {
                let ty = 1.15 + Float(i) * 0.82
                b.cypressTree(sign * 0.48, ty, 0.036, 0.38 + Float(i % 2) * 0.06, spruce)
            }
        }
        return b.vertices
    }
}
