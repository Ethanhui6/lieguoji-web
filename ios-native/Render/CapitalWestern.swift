import Foundation

/// Bespoke Western European Gothic Imperial Capital (`style == 1` & `style == 14`).
/// Hero landmarks: twin-spire Gothic Cathedral with flying buttresses & glowing rose window,
/// fortified limestone curtain walls with 4 round turret spires & moat barbican south gate,
/// Norman-Gothic royal stone keep, Flemish guildhall clocktower, civic fountain plaza,
/// steep slate/terracotta medieval townhouses, and NW monastic cloister (Precinct-compatible).
enum CapitalWestern {
    typealias V = SIMD3<Float>

    static func make(detail: Bool, markingCenterpiece: ((Range<Int>) -> Void)? = nil) -> [PalaceMesh.Vertex] {
        let b = CapitalBuilder(detail: detail, reserve: 44_000)

        let ashlar    = V(0.70, 0.66, 0.58)
        let limestone = V(0.82, 0.78, 0.69)
        let cobble    = V(0.61, 0.58, 0.52)
        let slate     = V(0.26, 0.31, 0.38)
        let clayRoof  = V(0.64, 0.30, 0.21)
        let timber    = V(0.39, 0.25, 0.16)
        let plaster   = V(0.86, 0.81, 0.71)
        let gold      = V(0.90, 0.71, 0.28)
        let glass     = V(0.24, 0.36, 0.48)
        let roseGlass = V(0.86, 0.32, 0.42)
        let moatWater = V(0.18, 0.41, 0.47)
        let lawn      = V(0.31, 0.46, 0.25)

        // 1. Paved urban ground, four-gate avenues & south moat channel flanking drawbridge
        b.layCapitalFoundation(ground: cobble * 0.94, mainRoad: cobble * 1.20, sideRoad: cobble * 1.12, trim: ashlar * 0.92)
        for sign: Float in [-1, 1] {
            // Shimmering south moat channel outside the south curtain wall, clear of the drawbridge
            b.floor(sign * 2.18, 3.83, 3.44, 0.34, 0.014, moatWater)
            b.floor(sign * 2.18, 3.83, 3.48, 0.38, 0.010, ashlar * 0.82)
        }
        // Timber & stone drawbridge deck over south moat
        b.floor(0, 3.82, 0.74, 0.44, 0.038, timber * 1.28)
        if detail {
            for sign: Float in [-1, 1] {
                b.block(sign * 0.35, 3.82, 0.04, 0.42, 0.038, 0.08, ashlar)
            }
        }

        // 2. Fortified Stone Curtain Walls, Battlements & 4 Round Corner Turrets with Conical Spires
        for sign: Float in [-1, 1] {
            for offset: Float in [-1, 1] {
                b.block(sign * 2.24, offset * 3.52, 3.50, 0.25, 0.02, 0.44, ashlar)
                let near = 0.41 + offset * 0.28, far = offset * 3.52
                b.block(sign * 4.02, (near + far) * 0.5, 0.25, abs(far - near), 0.02, 0.44, ashlar)
                // Round corner bastion turret + machicolated ring + conical slate spire
                let cx = sign * 3.99, cy = offset * 3.50
                b.drum(cx, cy, 0.02, 0.33, 0.31, 0.64, ashlar * 1.04, sides: 10)
                b.drum(cx, cy, 0.66, 0.35, 0.35, 0.09, limestone, sides: 10)
                b.drum(cx, cy, 0.75, 0.33, 0, 0.54, slate * 1.08, sides: 10, cap: false)
                b.drum(cx, cy, 1.28, 0.03, 0, 0.14, gold, sides: 6, cap: false)
                if detail {
                    // Heraldic crimson & gold corner turret pennant
                    let fx = cx + sign * 0.015, fy = cy
                    b.quad(V(fx, fy, 1.33), V(fx + 0.16, fy - 0.04, 1.34), V(fx + 0.14, fy - 0.03, 1.40), V(fx, fy, 1.41), V(0.76, 0.18, 0.16))
                    // Crenelated stone merlons along curtain walls
                    for i in 0..<14 {
                        b.block(sign * (0.72 + Float(i) * 0.22), offset * 3.53, 0.11, 0.24, 0.46, 0.08, limestone)
                        b.block(sign * 4.02, near + (far - near) * (Float(i) + 0.5) / 14, 0.24, 0.11, 0.46, 0.08, limestone)
                    }
                    // Warm torch slit on outer corner turret
                    b.block(cx, cy + offset * 0.31, 0.05, 0.02, 0.42, 0.11, glass, lamp: 0.82)
                }
            }

            // North & South Barbican Gates (exact clear opening: |x| <= 0.31, lintel z >= 0.57)
            let gateY: Float = sign < 0 ? -3.59 : 3.52
            let depth: Float = sign < 0 ? 0.42 : 0.56
            b.archGate(0, gateY, 0.02, 1.32, depth, 0.74, 0.64, 0.57, ashlar * 1.04, trim: limestone, facingY: true, pointed: true)
            // Twin round barbican gatehouse towers
            for side: Float in [-1, 1] {
                let tx = side * 0.56
                let th: Float = sign > 0 ? 0.92 : 0.78
                b.drum(tx, gateY, 0.02, 0.23, 0.21, th, limestone, sides: 8)
                b.drum(tx, gateY, th + 0.02, 0.25, 0.25, 0.07, ashlar, sides: 8)
                b.drum(tx, gateY, th + 0.09, 0.23, 0, 0.42, slate, sides: 8, cap: false)
                b.drum(tx, gateY, th + 0.50, 0.025, 0, 0.11, gold, sides: 6, cap: false)
                if detail {
                    b.block(tx, gateY + sign * 0.22, 0.05, 0.02, 0.52, 0.12, glass, lamp: 0.96)
                }
            }
            // Central barbican parapet gable + heraldic lantern
            b.block(0, gateY, 0.84, depth * 0.86, 0.74, 0.18, limestone)
            if detail {
                b.block(0, gateY + sign * (depth * 0.44), 0.14, 0.025, 0.76, 0.12, gold, lamp: 0.95)
            }

            // East & West arched stone gatehouses at (±4.02, 0.41)
            b.archGate(sign * 4.02, 0.41, 0.02, 1.06, 0.48, 0.68, 0.56, 0.50, ashlar * 1.02, trim: limestone, facingY: false, pointed: true)
            b.gableRoof(sign * 4.02, 0.41, 0.56, 1.12, 0.68, 0.28, slate, gableColor: limestone, alongX: false, ridgeTrim: gold)
        }

        // 3. HERO CENTERPIECE: Grand Twin-Spire Gothic Cathedral (North Citadel, centered at x=0, y=-1.74)
        b.floor(0, -1.72, 3.34, 2.74, 0.048, cobble * 1.18)
        // Stepped cathedral parvis terrace
        b.block(0, -1.76, 2.38, 2.02, 0.048, 0.09, limestone * 0.94)
        b.block(0, -1.76, 2.24, 1.88, 0.138, 0.07, limestone * 1.02)
        // Broad south cathedral steps descending toward civic avenue
        for step in 0..<4 {
            let k = Float(step)
            b.block(0, -0.78 + k * 0.085, 1.02, 0.09, 0.048, 0.16 - k * 0.036, limestone * 1.06)
        }
        let cathZ: Float = 0.208
        let heroStart = b.vertices.count
        // Main vaulted Nave + Choir + Semi-octagonal North Apse
        b.block(0, -1.80, 0.76, 1.48, cathZ, 0.68, limestone)
        b.gableRoof(0, -1.80, 0.84, 1.54, cathZ + 0.68, 0.36, slate * 1.10, gableColor: limestone, alongX: false, ridgeTrim: gold)
        // Side aisles (lower flanking volumes)
        for s: Float in [-1, 1] {
            b.block(s * 0.52, -1.78, 0.30, 1.24, cathZ, 0.40, ashlar * 1.04)
            b.gableRoof(s * 0.52, -1.78, 0.34, 1.26, cathZ + 0.40, 0.13, slate * 0.92, gableColor: ashlar, alongX: false)
        }
        // Transept cross-arms (Latin cross plan!)
        b.block(0, -1.88, 1.66, 0.54, cathZ, 0.64, limestone * 0.98)
        b.gableRoof(0, -1.88, 1.72, 0.60, cathZ + 0.64, 0.34, slate * 1.05, gableColor: limestone, alongX: true, ridgeTrim: gold)
        // North apse rotunda + gilded choir lantern
        b.drum(0, -2.54, cathZ, 0.37, 0.36, 0.60, limestone * 1.02, sides: 8)
        b.drum(0, -2.54, cathZ + 0.60, 0.39, 0, 0.28, slate * 1.05, sides: 8, cap: false)
        // Crossing Flèche (slender central spire above nave-transept intersection)
        b.drum(0, -1.88, cathZ + 0.96, 0.12, 0.10, 0.22, limestone, sides: 8)
        b.drum(0, -1.88, cathZ + 1.18, 0.11, 0, 0.52, slate * 1.15, sides: 8, cap: false)
        b.drum(0, -1.88, cathZ + 1.69, 0.022, 0, 0.08, gold, sides: 6, cap: false)
        // Twin Gothic Westwerk / South Bell Towers + Ornate Spires (reaching z = 1.94!)
        for s: Float in [-1, 1] {
            let tx = s * 0.43, ty: Float = -1.06
            b.block(tx, ty, 0.36, 0.36, cathZ, 0.88, limestone * 1.03)
            b.block(tx, ty, 0.39, 0.39, cathZ + 0.88, 0.07, ashlar)
            b.block(tx, ty, 0.30, 0.30, cathZ + 0.95, 0.24, limestone * 1.06)
            // Pierced Gothic octagonal bell-spire
            b.drum(tx, ty, cathZ + 1.19, 0.17, 0, 0.46, slate * 1.14, sides: 8, cap: false)
            b.drum(tx, ty, cathZ + 1.64, 0.024, 0, 0.09, gold, sides: 6, cap: false)
            // Illuminated lancet belfry openings
            b.windowsSouth(tx, ty + 0.18, cathZ + 0.46, 0.24, 0.36, cols: 2, rows: 1, glass: glass, glow: 0.95)
            if detail {
                // Four pinnacle spirelets crowning each tower corner
                for px: Float in [-0.14, 0.14] {
                    for py: Float in [-0.14, 0.14] {
                        b.drum(tx + px, ty + py, cathZ + 1.18, 0.032, 0, 0.14, limestone * 1.10, sides: 4, cap: false)
                    }
                }
            }
        }
        // Grand Cathedral South Portal + Glowing Rose Window!
        b.archGate(0, -1.04, cathZ, 0.58, 0.24, 0.44, 0.32, 0.34, limestone * 1.08, trim: ashlar, facingY: true, pointed: true)
        b.roseWindow(0, -1.05, cathZ + 0.62, 0.185, frame: limestone, glass: roseGlass, lamp: 1.08)
        if detail {
            // 5 pairs of 3D flying buttresses bracing both sides of the nave!
            for row in 0..<5 {
                let by = -1.36 - Float(row) * 0.24
                if abs(by + 1.88) < 0.20 { continue }
                for s: Float in [-1, 1] {
                    b.flyingButtress(s * 0.72, s * 0.38, by, cathZ, 0.46, cathZ + 0.58, limestone)
                }
            }
            // Glowing nave clerestory stained-glass windows along transepts & south portal tympanum
            for s: Float in [-1, 1] {
                b.windowsSouth(s * 0.60, -1.61, cathZ + 0.18, 0.34, 0.32, cols: 3, rows: 1, glass: roseGlass * 0.9, glow: 0.96)
                // Clerestory stained-glass bays along east/west nave walls
                for row in 0..<4 {
                    let wy = -1.32 - Float(row) * 0.26
                    if abs(wy + 1.88) < 0.22 { continue }
                    let wx = s * 0.388
                    b.quad(V(wx, wy - 0.06, cathZ + 0.42), V(wx, wy + 0.06, cathZ + 0.42),
                           V(wx, wy + 0.06, cathZ + 0.63), V(wx, wy - 0.06, cathZ + 0.63), roseGlass * 0.95, lamp: 0.94)
                }
            }
            // Pointed decorative gablet crowning the main south portal arch
            b.tri(V(-0.30, -0.91, cathZ + 0.42), V(0.30, -0.91, cathZ + 0.42), V(0, -0.91, cathZ + 0.58), limestone * 1.12)
        }
        if detail { markingCenterpiece?(heroStart..<b.vertices.count) }

        // 4. SECONDARY HERO: Royal Stone Keep & Curtain Citadel (NE Ward, x=3.02, y=-2.18)
        b.floor(3.04, -2.18, 1.56, 1.72, 0.044, cobble * 1.05)
        b.block(3.04, -2.26, 0.96, 0.88, 0.044, 0.92, ashlar * 1.05)
        b.block(3.04, -2.26, 1.02, 0.94, 0.964, 0.09, limestone)
        b.gableRoof(3.04, -2.26, 0.82, 0.72, 1.054, 0.24, slate, gableColor: limestone, alongX: true, ridgeTrim: gold)
        // Four corner watch turrets on the Royal Keep
        for kx: Float in [-0.46, 0.46] {
            for ky: Float in [-0.42, 0.42] {
                b.drum(3.04 + kx, -2.26 + ky, 0.044, 0.15, 0.14, 1.08, limestone * 1.02, sides: 8)
                b.drum(3.04 + kx, -2.26 + ky, 1.124, 0.15, 0, 0.28, slate * 1.10, sides: 8, cap: false)
            }
        }
        b.windowsSouth(3.04, -1.82, 0.30, 0.66, 0.54, cols: 3, rows: 2, glass: glass, glow: 0.92)
        if detail {
            // Royal keep banner mast & crenellated watch parapet
            b.drum(3.04, -2.26, 1.29, 0.022, 0.014, 0.38, gold, sides: 6, cap: false)
            b.quad(V(3.05, -2.26, 1.48), V(3.32, -2.30, 1.50), V(3.28, -2.29, 1.62), V(3.05, -2.26, 1.64), V(0.78, 0.18, 0.16))
            for k in -2...2 {
                b.block(3.04 + Float(k) * 0.21, -1.80, 0.10, 0.08, 1.054, 0.08, limestone * 1.06)
            }
        }
        // Guardhouse wing south of keep
        b.block(3.04, -1.48, 1.24, 0.30, 0.044, 0.32, ashlar)
        b.gableRoof(3.04, -1.48, 1.28, 0.34, 0.364, 0.15, clayRoof, gableColor: plaster, alongX: true)

        // 5. NW PRECINCT-COMPATIBLE MONASTIC CLOISTER GARDEN (x=-3.11, y=-2.56)
        b.floor(-3.11, -2.56, 1.44, 1.16, 0.044, cobble * 1.08)
        b.floor(-3.11, -2.56, 0.92, 0.72, 0.052, lawn)
        b.fountain(-3.11, -2.56, 0.052, 0.16, limestone, moatWater, lamp: 0.30)
        // Low cloister galleries around perimeter
        b.block(-3.11, -3.02, 1.26, 0.18, 0.048, 0.24, limestone)
        b.gableRoof(-3.11, -3.02, 1.30, 0.22, 0.288, 0.12, clayRoof * 0.95, gableColor: limestone, alongX: true)
        b.block(-3.66, -2.56, 0.18, 0.96, 0.048, 0.24, limestone)
        b.gableRoof(-3.66, -2.56, 0.22, 1.00, 0.288, 0.12, clayRoof * 0.95, gableColor: limestone, alongX: false)
        b.oakTree(-2.58, -2.24, 0.048, 0.42, lawn * 0.92)
        b.oakTree(-3.42, -2.14, 0.048, 0.38, lawn * 1.04)

        // 6. CIVIC PLAZA, FOUNTAIN & FLEMISH GUILDHALL CLOCKTOWER (Center & South-East)
        b.floor(0, 0.41, 1.18, 0.96, 0.040, limestone * 1.02)
        b.fountain(0, 0.41, 0.040, 0.20, limestone, moatWater, lamp: 0.42)

        // Guildhall with stepped gable & Belfry Clocktower (x=1.28, y=1.42)
        b.floor(1.28, 1.46, 1.44, 1.18, 0.042, cobble * 1.12)
        b.block(1.28, 1.28, 1.12, 0.50, 0.042, 0.44, plaster * 0.96)
        b.gableRoof(1.28, 1.28, 1.18, 0.56, 0.482, 0.26, slate * 1.04, gableColor: plaster, alongX: true, ridgeTrim: gold)
        b.windowsSouth(1.28, 1.53, 0.12, 0.92, 0.30, cols: 5, rows: 2, glass: glass, glow: 0.94)
        // Belfry Clocktower rising behind guildhall
        b.block(1.28, 1.12, 0.34, 0.34, 0.042, 0.92, limestone * 1.04)
        b.drum(1.28, 1.12, 0.962, 0.18, 0, 0.42, slate * 1.12, sides: 8, cap: false)
        b.drum(1.28, 1.12, 1.37, 0.025, 0, 0.10, gold, sides: 6, cap: false)
        // Golden clock face glowing at night
        b.block(1.28, 1.30, 0.17, 0.025, 0.72, 0.17, gold, lamp: 1.04)
        // Market awning stalls in front of Guildhall
        for j in -1...1 {
            let sx = 1.28 + Float(j) * 0.40
            let awning = j == 0 ? V(0.76, 0.24, 0.18) : (j < 0 ? V(0.24, 0.44, 0.56) : gold * 0.90)
            b.block(sx, 1.78, 0.30, 0.24, 0.044, 0.14, timber)
            b.gableRoof(sx, 1.78, 0.34, 0.28, 0.184, 0.09, awning, gableColor: timber, alongX: true)
        }

        // 7. MEDIEVAL HALF-TIMBERED TOWNHOUSE WARDS (SW, W, SE, E)
        func townhouseCluster(_ cx: Float, _ cy: Float, seed: Int) {
            b.floor(cx, cy, 1.48, 1.16, 0.041, cobble * 0.98)
            let roofs = [clayRoof, slate * 1.08, clayRoof * 0.84, V(0.54, 0.32, 0.22)]
            let walls = [plaster, limestone * 0.96, V(0.82, 0.74, 0.62), plaster * 0.92]
            // North row (2-3 snug steep-gabled townhouses)
            for i in 0..<3 {
                let hx = cx + (Float(i) - 1) * 0.45
                let hh: Float = 0.26 + Float((seed + i * 3) % 3) * 0.07
                let roofC = roofs[(seed + i) % roofs.count]
                let wallC = walls[(seed + i * 2) % walls.count]
                b.block(hx, cy - 0.28, 0.41, 0.44, 0.042, hh, wallC)
                b.gableRoof(hx, cy - 0.28, 0.44, 0.48, 0.042 + hh, 0.20, roofC, gableColor: wallC, alongX: false)
                b.windowsSouth(hx, cy - 0.06, 0.10, 0.28, hh * 0.72, cols: 2, rows: 2, glass: glass, glow: 0.86)
                if detail {
                    // Half-timber horizontal tie beam & brick chimney stack
                    b.block(hx, cy - 0.055, 0.42, 0.025, 0.042 + hh * 0.52, 0.032, timber)
                    if (seed + i).isMultiple(of: 2) {
                        b.block(hx + 0.11, cy - 0.34, 0.065, 0.065, 0.042 + hh + 0.08, 0.16, clayRoof * 0.85)
                    }
                }
            }
            // South row (2 broader guild houses + tree courtyard)
            for i in 0..<2 {
                let hx = cx + (i == 0 ? -0.34 : 0.36)
                let hh: Float = 0.24 + Float((seed + i + 1) % 3) * 0.06
                let roofC = roofs[(seed + i + 2) % roofs.count]
                let wallC = walls[(seed + i + 1) % walls.count]
                b.block(hx, cy + 0.29, 0.56, 0.40, 0.042, hh, wallC)
                b.gableRoof(hx, cy + 0.29, 0.60, 0.44, 0.042 + hh, 0.19, roofC, gableColor: wallC, alongX: true)
                b.windowsSouth(hx, cy + 0.49, 0.09, 0.42, hh * 0.70, cols: 3, rows: 1, glass: glass, glow: 0.84)
                if detail {
                    // Projecting attic dormer gable on street-facing roof slope
                    b.block(hx, cy + 0.41, 0.15, 0.12, 0.042 + hh + 0.02, 0.10, wallC * 1.04)
                    b.gableRoof(hx, cy + 0.41, 0.18, 0.14, 0.042 + hh + 0.12, 0.07, roofC * 1.06, gableColor: wallC, alongX: false)
                }
            }
            b.oakTree(cx, cy + 0.24, 0.042, 0.34, lawn * (seed.isMultiple(of: 2) ? 0.95 : 1.08))
        }

        // West middle & south-west wards
        townhouseCluster(-3.11, -0.82, seed: 1)
        townhouseCluster(-1.28, 1.46, seed: 3)
        townhouseCluster(-3.11, 1.46, seed: 5)
        townhouseCluster(-1.28, 2.70, seed: 7)
        townhouseCluster(-3.11, 2.70, seed: 9)
        // East middle & south-east wards
        townhouseCluster(3.11, -0.56, seed: 2)
        townhouseCluster(3.11, 1.46, seed: 4)
        townhouseCluster(1.28, 2.70, seed: 6)
        townhouseCluster(3.11, 2.70, seed: 8)

        // 8. Avenue Trees & Warm Gas/Oil Street Lanterns
        for sign: Float in [-1, 1] {
            for i in 0..<6 {
                let ly = 0.92 + Float(i) * 0.42
                b.streetLantern(sign * 0.36, ly, 0.036, timber, gold, lamp: 1.08)
            }
            for i in 0..<3 {
                let ty = 1.15 + Float(i) * 0.82
                b.oakTree(sign * 0.46, ty, 0.036, 0.34 + Float(i % 2) * 0.06, lawn)
            }
        }
        return b.vertices
    }
}
