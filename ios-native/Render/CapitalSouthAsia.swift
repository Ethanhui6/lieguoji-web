import Foundation

/// Bespoke Indian Sandstone Imperial Capital (`style == 9`, `indian`).
/// Hero landmarks: carved rose-sandstone Jagati plinth crowned by a towering Nagara Shikhara temple,
/// red sandstone curtain walls with scalloped lotus merlons & white-marble Chhatri corner kiosks,
/// NE geometric stepped Baori stepwell pool with emerald water, NW Royal Observatory Courtyard
/// (Precinct-compatible), Haveli overhanging balconies, palms & glowing temple Diya lamps.
enum CapitalIndian {
    typealias V = SIMD3<Float>

    static func make(detail: Bool, markingCenterpiece: ((Range<Int>) -> Void)? = nil) -> [PalaceMesh.Vertex] {
        let b = CapitalBuilder(detail: detail, reserve: 46_000)

        let redStone  = V(0.76, 0.36, 0.26)
        let warmSand  = V(0.86, 0.68, 0.48)
        let cream     = V(0.93, 0.87, 0.76)
        let marble    = V(0.95, 0.93, 0.88)
        let saffron   = V(0.92, 0.58, 0.18)
        let gold      = V(0.95, 0.77, 0.30)
        let tealWater = V(0.14, 0.50, 0.52)
        let foliage   = V(0.22, 0.45, 0.20)
        let diyaGlow  = V(0.98, 0.74, 0.30)

        // 1. Warm Sandstone Paved Royal Avenues
        b.layCapitalFoundation(ground: warmSand * 0.90, mainRoad: cream * 0.96, sideRoad: warmSand * 0.98, trim: redStone * 0.92)

        // 2. Rose-Red Sandstone Curtain Walls, White Marble Inlay & Corner Chhatri Pavilions
        for sign: Float in [-1, 1] {
            for offset: Float in [-1, 1] {
                b.block(sign * 2.24, offset * 3.52, 3.50, 0.26, 0.02, 0.44, redStone)
                b.block(sign * 2.24, offset * 3.52, 3.50, 0.28, 0.43, 0.04, marble)
                let near = 0.41 + offset * 0.28, far = offset * 3.52
                b.block(sign * 4.02, (near + far) * 0.5, 0.26, abs(far - near), 0.02, 0.44, redStone)
                b.block(sign * 4.02, (near + far) * 0.5, 0.28, abs(far - near), 0.43, 0.04, marble)

                // Octagonal Red-Sandstone Corner Bastion topped with White-Marble Chhatri Kiosk
                let cx = sign * 3.96, cy = offset * 3.46
                b.drum(cx, cy, 0.02, 0.34, 0.32, 0.56, redStone * 1.05, sides: 8)
                b.drum(cx, cy, 0.58, 0.35, 0.35, 0.05, marble, sides: 8)
                b.drum(cx, cy, 0.63, 0.24, 0.24, 0.20, cream, sides: 8, lamp: 0.45)
                b.dome(cx, cy, 0.83, 0.25, 0.28, marble * 1.02, trim: gold, pointed: 0.42, ribs: true, finial: true)

                if detail {
                    for i in 0..<14 {
                        b.block(sign * (0.72 + Float(i) * 0.22), offset * 3.53, 0.10, 0.24, 0.47, 0.075, redStone * 1.08)
                        b.block(sign * 4.02, near + (far - near) * (Float(i) + 0.5) / 14, 0.24, 0.10, 0.47, 0.075, redStone * 1.08)
                    }
                }
            }

            // North & South Monumental Red-Sandstone Imperial Torana Arch Gates (|x| <= 0.31, lintel z >= 0.57)
            let gateY: Float = sign < 0 ? -3.59 : 3.52
            let depth: Float = sign < 0 ? 0.44 : 0.58
            b.archGate(0, gateY, 0.02, 1.48, depth, 0.86, 0.64, 0.58, redStone * 1.04, trim: marble, facingY: true, pointed: true)
            b.block(0, gateY, 1.52, depth * 0.96, 0.88, 0.07, marble)
            // Three white-marble Chhatri cupolas crowning the imperial gatehouse
            for gx: Float in [-0.46, 0, 0.46] {
                let s: Float = gx == 0 ? 1.15 : 0.84
                b.drum(gx, gateY, 0.95, 0.14 * s, 0.14 * s, 0.16 * s, cream, sides: 8, lamp: 0.72)
                b.dome(gx, gateY, 0.95 + 0.16 * s, 0.15 * s, 0.19 * s, marble, trim: gold, pointed: 0.40, ribs: false, finial: true)
            }

            // East & West Sandstone Gatehouses at (±4.02, 0.41)
            b.archGate(sign * 4.02, 0.41, 0.02, 1.08, 0.48, 0.70, 0.56, 0.50, redStone, trim: marble, facingY: false, pointed: true)
            b.dome(sign * 4.02, 0.41, 0.72, 0.24, 0.24, marble, trim: gold, pointed: 0.36, ribs: false, finial: true)
        }

        // 3. HERO CENTERPIECE: Stepped Jagati Plinth & Curvilinear Nagara Shikhara Temple (x=0, y=-1.88)
        b.floor(0, -1.76, 3.38, 2.78, 0.046, cream * 0.95)
        b.block(0, -1.88, 2.38, 1.96, 0.046, 0.11, redStone * 1.04)
        b.block(0, -1.88, 2.20, 1.78, 0.156, 0.084, warmSand * 1.06)
        for step in 0..<5 {
            let k = Float(step)
            b.block(0, -0.88 + k * 0.085, 0.96, 0.09, 0.046, 0.194 - k * 0.036, warmSand * 1.08)
        }
        let jZ: Float = 0.240
        let heroStart = b.vertices.count
        // Procedural Nagara Shikhara & Mandapa fallback (hot-swapped by sculpted shikhara.lgm)
        // Front pillared Mandapa assembly hall (y = -1.42)
        b.block(0, -1.42, 0.92, 0.64, jZ, 0.38, warmSand * 1.02)
        b.windowsSouth(0, -1.10, jZ + 0.06, 0.62, 0.26, cols: 3, rows: 1, glass: diyaGlow, glow: 1.02)
        for tier in 0..<4 {
            let k = Float(tier)
            b.block(0, -1.42, 0.96 - k * 0.16, 0.68 - k * 0.11, jZ + 0.38 + k * 0.09, 0.09, redStone * (0.98 + k * 0.04), taper: 0.85)
        }
        // Soaring curvilinear beehive Shikhara sanctuary spire (y = -2.12, rising to z ≈ 1.90)
        let shikharaSlices: [(w: Float, d: Float, z: Float, h: Float)] = [
            (1.16, 1.08, jZ, 0.28),
            (1.04, 0.98, jZ + 0.28, 0.26),
            (0.90, 0.84, jZ + 0.54, 0.25),
            (0.72, 0.68, jZ + 0.79, 0.24),
            (0.54, 0.50, jZ + 1.03, 0.22),
            (0.36, 0.34, jZ + 1.25, 0.18)
        ]
        for (i, s) in shikharaSlices.enumerated() {
            b.block(0, -2.12, s.w, s.d, s.z, s.h, (i.isMultiple(of: 2) ? warmSand : redStone * 1.08), taper: 0.88)
            if i < 4 {
                // Clustered Urushringa mini-spires hugging the 4 cardinal ribs
                for side: Float in [-1, 1] {
                    b.drum(side * (s.w * 0.48), -2.12, s.z, 0.11, 0.04, s.h * 1.28, warmSand * 1.06, sides: 6)
                    b.drum(0, -2.12 + side * (s.d * 0.48), s.z, 0.11, 0.04, s.h * 1.28, warmSand * 1.06, sides: 6)
                }
            }
        }
        // Fluted Amalaka stone disk & Golden Kalasha finial
        b.drum(0, -2.12, jZ + 1.43, 0.22, 0.20, 0.09, saffron, sides: 12)
        b.drum(0, -2.12, jZ + 1.52, 0.09, 0, 0.16, gold * 1.10, sides: 8, cap: false)
        if detail { markingCenterpiece?(heroStart..<b.vertices.count) }

        // 4. SECONDARY HERO: Geometric Stepped Baori Stepwell Pool (NE Ward, x=3.02, y=-1.92)
        b.floor(3.02, -1.92, 1.56, 1.88, 0.044, warmSand * 0.96)
        // Stepped descending stone terrace rings around emerald reservoir
        b.block(3.02, -1.92, 1.32, 1.52, 0.046, 0.09, redStone)
        b.block(3.02, -1.92, 1.08, 1.26, 0.052, 0.06, warmSand * 1.04)
        b.floor(3.02, -1.92, 0.84, 1.00, 0.056, tealWater)
        // 4 corner Chhatri pavilions framing the stepwell
        for sx: Float in [-0.58, 0.58] {
            for sy: Float in [-0.68, 0.68] {
                b.drum(3.02 + sx, -1.92 + sy, 0.136, 0.13, 0.13, 0.22, cream, sides: 6, lamp: 0.65)
                b.dome(3.02 + sx, -1.92 + sy, 0.356, 0.14, 0.16, marble, trim: gold, pointed: 0.38, ribs: false, finial: true)
            }
        }
        b.palmTree(2.38, -1.92, 0.046, 0.46, foliage)
        b.palmTree(3.66, -1.92, 0.046, 0.44, foliage)

        // 5. NW PRECINCT-COMPATIBLE ROYAL LOTUS & OBSERVATORY COURT (x=-3.11, y=-2.56)
        b.floor(-3.11, -2.56, 1.44, 1.18, 0.044, cream * 0.94)
        b.fountain(-3.11, -2.56, 0.048, 0.18, marble, tealWater, lamp: 0.42)
        b.block(-3.11, -2.98, 1.18, 0.24, 0.046, 0.26, redStone * 1.04)
        b.dome(-3.11, -2.98, 0.306, 0.18, 0.20, marble, trim: gold, pointed: 0.35, ribs: false, finial: true)
        b.palmTree(-2.58, -2.26, 0.046, 0.42, foliage)
        b.palmTree(-3.62, -2.26, 0.046, 0.42, foliage)

        // 6. SE & SW SANDSTONE HAVELI COURTYARD MANSIONS + SILK BAZAAR
        func haveli(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ h: Float, rose: Bool) {
            b.block(x, y, w, d, 0.044, h, rose ? redStone * 1.02 : warmSand * 1.04)
            b.block(x, y, w + 0.06, d + 0.06, 0.044 + h, 0.04, cream)
            b.dome(x, y, 0.084 + h, min(w, d) * 0.24, 0.16, marble, trim: gold, pointed: 0.35, ribs: false, finial: false)
            if detail {
                b.windowsSouth(x, y + d * 0.5, 0.08, w * 0.72, h * 0.58, cols: 3, rows: 1, glass: diyaGlow, glow: 0.88)
            }
        }
        haveli(-1.30, 1.56, 0.86, 0.62, 0.32, rose: true)
        haveli(-1.30, 2.46, 0.84, 0.56, 0.28, rose: false)
        haveli(-3.04, 1.54, 0.96, 0.66, 0.34, rose: false)
        haveli(-3.04, 2.48, 0.94, 0.58, 0.30, rose: true)
        haveli(1.30, 1.56, 0.86, 0.62, 0.30, rose: false)
        haveli(1.30, 2.46, 0.84, 0.56, 0.32, rose: true)
        haveli(3.04, 1.54, 0.96, 0.66, 0.36, rose: true)
        haveli(3.04, 2.48, 0.94, 0.58, 0.28, rose: false)
        b.palmTree(-2.54, 2.02, 0.046, 0.44, foliage)
        b.palmTree(2.54, 2.02, 0.046, 0.44, foliage)

        for ly: Float in [-0.45, 0.98, 2.15, 3.05] {
            for s: Float in [-1, 1] {
                b.streetLantern(s * 0.46, ly, 0.046, redStone, diyaGlow, lamp: 1.08)
            }
        }
        // Framing courtyard palms & ceremonial diya pedestals around the south Jagati forecourt
        for s: Float in [-1, 1] {
            b.palmTree(s * 1.46, -0.64, 0.046, 0.46, foliage)
            b.streetLantern(s * 0.76, -0.68, 0.046, redStone, diyaGlow, lamp: 1.06)
        }
        return b.vertices
    }
}

/// Bespoke Southeast Asian Angkor / Dai Viet Water Imperial Capital (`style == 13`, `vietnamese`).
/// Hero landmarks: cruciform sandstone sanctuary terrace & Angkor quincunx 5-tower lotus temple,
/// shimmering outer Baray reflection moat & Naga-balustrade causeway, Gopura lotus-crowned gates,
/// NE Golden Stupa & Twin Lotus Library Pavilions, NW Elephant Terrace (Precinct-compatible),
/// and teakwood saddle-roof canal market wards.
enum CapitalSoutheastAsia {
    typealias V = SIMD3<Float>

    static func make(detail: Bool, markingCenterpiece: ((Range<Int>) -> Void)? = nil) -> [PalaceMesh.Vertex] {
        let b = CapitalBuilder(detail: detail, reserve: 46_000)

        let laterite  = V(0.62, 0.44, 0.34)
        let sandstone = V(0.76, 0.69, 0.56)
        let mossStone = V(0.56, 0.58, 0.46)
        let gold      = V(0.95, 0.77, 0.28)
        let teak      = V(0.42, 0.26, 0.16)
        let clayTile  = V(0.70, 0.34, 0.20)
        let baray     = V(0.14, 0.46, 0.48)
        let jungle    = V(0.19, 0.42, 0.19)
        let warmGlow  = V(0.96, 0.75, 0.32)

        // 1. Stone Causeway Foundation & Shimmering South Baray Moat
        b.layCapitalFoundation(ground: sandstone * 0.88, mainRoad: sandstone * 1.06, sideRoad: laterite * 1.04, trim: gold * 0.86)
        for s: Float in [-1, 1] {
            b.floor(s * 2.18, 3.83, 3.44, 0.36, 0.014, baray)
            b.floor(s * 2.18, 3.83, 3.48, 0.40, 0.010, laterite * 0.88)
        }
        // Naga-balustrade stone causeway across the south Baray moat
        b.floor(0, 3.82, 0.78, 0.46, 0.038, sandstone * 1.04)
        for s: Float in [-1, 1] {
            b.block(s * 0.38, 3.82, 0.055, 0.44, 0.038, 0.09, mossStone * 1.08)
            b.drum(s * 0.38, 4.04, 0.128, 0.04, 0.01, 0.08, gold, sides: 6)
        }

        // 2. Laterite-Sandstone Curtain Walls & Carved Gopura Lotus-Tower Gates
        for sign: Float in [-1, 1] {
            for offset: Float in [-1, 1] {
                b.block(sign * 2.24, offset * 3.52, 3.50, 0.28, 0.02, 0.42, laterite * 1.04)
                b.block(sign * 2.24, offset * 3.52, 3.50, 0.26, 0.44, 0.05, sandstone)
                let near = 0.41 + offset * 0.28, far = offset * 3.52
                b.block(sign * 4.02, (near + far) * 0.5, 0.28, abs(far - near), 0.02, 0.42, laterite * 1.04)
                b.block(sign * 4.02, (near + far) * 0.5, 0.26, abs(far - near), 0.44, 0.05, sandstone)

                // Stepped Lotus-Prang Corner Bastion
                let cx = sign * 3.96, cy = offset * 3.46
                b.block(cx, cy, 0.56, 0.56, 0.02, 0.46, laterite * 1.06, taper: 0.90)
                b.block(cx, cy, 0.42, 0.42, 0.48, 0.20, sandstone, taper: 0.82)
                b.drum(cx, cy, 0.68, 0.20, 0.09, 0.26, sandstone * 1.06, sides: 8)
                b.drum(cx, cy, 0.94, 0.09, 0, 0.16, gold, sides: 6, cap: false)
            }

            // North & South Monumental Gopura Gates crowned by Lotus Spires (|x| <= 0.31, lintel z >= 0.57)
            let gateY: Float = sign < 0 ? -3.59 : 3.52
            let depth: Float = sign < 0 ? 0.44 : 0.56
            b.archGate(0, gateY, 0.02, 1.48, depth, 0.78, 0.64, 0.58, sandstone * 0.98, trim: laterite, facingY: true, pointed: true)
            // Central tall lotus Prang tower + flanking side Prangs atop Gopura
            b.block(0, gateY, 0.58, depth * 0.92, 0.80, 0.22, sandstone * 1.04, taper: 0.82)
            b.drum(0, gateY, 1.02, 0.24, 0.10, 0.28, sandstone * 1.08, sides: 8)
            b.drum(0, gateY, 1.30, 0.09, 0, 0.16, gold * 1.08, sides: 6, cap: false)
            for s: Float in [-1, 1] {
                b.drum(s * 0.52, gateY, 0.80, 0.16, 0.06, 0.26, sandstone, sides: 8)
                b.drum(s * 0.52, gateY, 1.06, 0.055, 0, 0.10, gold, sides: 6, cap: false)
                if detail {
                    b.block(s * 0.46, gateY + sign * (depth * 0.46), 0.08, 0.02, 0.54, 0.12, warmGlow, lamp: 0.96)
                }
            }

            // East & West Gopura Gates at (±4.02, 0.41)
            b.archGate(sign * 4.02, 0.41, 0.02, 1.08, 0.48, 0.68, 0.56, 0.50, sandstone, trim: laterite, facingY: false, pointed: true)
            b.drum(sign * 4.02, 0.41, 0.70, 0.22, 0.07, 0.28, sandstone * 1.04, sides: 8)
            b.drum(sign * 4.02, 0.41, 0.98, 0.065, 0, 0.12, gold, sides: 6, cap: false)
        }

        // 3. HERO CENTERPIECE: Cruciform Gallery Terrace & Angkor 5-Tower Lotus Sanctuary (x=0, y=-1.88)
        b.floor(0, -1.78, 3.42, 2.82, 0.044, mossStone * 0.96)
        // Twin reflecting lotus pools & outer sandstone gallery colonnades enclosing Angkor sanctuary
        for s: Float in [-1, 1] {
            b.floor(s * 1.06, -0.78, 0.88, 0.44, 0.050, baray * 1.06)
            b.block(s * 1.48, -1.86, 0.24, 2.08, 0.046, 0.24, sandstone * 0.96)
            b.gableRoof(s * 1.48, -1.86, 0.32, 2.14, 0.286, 0.12, laterite * 1.08, gableColor: sandstone, alongX: false)
            b.drum(s * 1.48, -0.82, 0.286, 0.14, 0.05, 0.24, sandstone * 1.06, sides: 8)
            b.drum(s * 1.48, -0.82, 0.526, 0.045, 0, 0.09, gold, sides: 6, cap: false)
            b.palmTree(s * 1.48, -0.52, 0.046, 0.44, jungle)
        }
        // Stepped sandstone cruciform plinth (top at z = 0.220, footprint 2.30 × 1.92)
        b.block(0, -1.88, 2.38, 1.98, 0.044, 0.096, laterite * 1.08)
        b.block(0, -1.88, 2.24, 1.84, 0.140, 0.080, sandstone * 1.02)
        for step in 0..<4 {
            let k = Float(step)
            b.block(0, -0.84 + k * 0.08, 0.86, 0.085, 0.044, 0.176 - k * 0.040, sandstone * 1.08)
        }
        let aZ: Float = 0.220
        let heroStart = b.vertices.count
        // Procedural Quincunx 5-Tower Angkor Sanctuary fallback (hot-swapped by sculpted angkor.lgm)
        b.block(0, -1.88, 1.94, 1.54, aZ, 0.24, sandstone * 0.98)
        b.block(0, -1.88, 1.58, 1.24, aZ + 0.24, 0.26, sandstone * 1.04)
        func prang(_ px: Float, _ py: Float, _ pz: Float, _ rad: Float, _ h: Float) {
            let tiers = detail ? 5 : 3
            for i in 0..<tiers {
                let t = Float(i) / Float(tiers)
                let r0 = rad * (1.0 - t * 0.62)
                let r1 = rad * (1.0 - (t + 1.0 / Float(tiers)) * 0.68)
                let sh = h / Float(tiers)
                b.drum(px, py, pz + Float(i) * sh, r0, max(0.03, r1), sh, sandstone * (0.98 + t * 0.12), sides: 8)
            }
            b.drum(px, py, pz + h, rad * 0.26, 0, h * 0.22, gold * 1.08, sides: 6, cap: false)
        }
        // Central soaring Lotus Prang (to z ≈ 1.92) + 4 symmetric corner Prangs
        prang(0, -1.88, aZ + 0.50, 0.36, 0.98)
        for sx: Float in [-0.66, 0.66] {
            for sy: Float in [-0.52, 0.52] {
                prang(sx, -1.88 + sy, aZ + 0.50, 0.22, 0.64)
            }
        }
        b.windowsSouth(0, -1.11, aZ + 0.06, 0.62, 0.18, cols: 3, rows: 1, glass: warmGlow, glow: 1.02)
        if detail { markingCenterpiece?(heroStart..<b.vertices.count) }

        // 4. SECONDARY HERO: Golden Stupa & Twin Lotus Library Pavilions (NE Ward, x=3.02, y=-1.94)
        b.floor(3.02, -1.94, 1.54, 1.88, 0.044, jungle * 0.85)
        b.floor(3.02, -1.94, 1.32, 1.56, 0.050, baray)
        b.block(3.02, -1.94, 0.84, 0.84, 0.050, 0.12, sandstone * 1.04)
        b.drum(3.02, -1.94, 0.17, 0.32, 0.28, 0.18, gold * 0.94, sides: 10)
        b.dome(3.02, -1.94, 0.35, 0.28, 0.34, gold * 1.04, trim: gold * 1.15, pointed: 0.48, ribs: true, finial: true)
        for sy: Float in [-0.58, 0.58] {
            b.block(3.02, -1.94 + sy, 0.62, 0.28, 0.054, 0.22, teak * 1.25)
            b.gableRoof(3.02, -1.94 + sy, 0.72, 0.38, 0.274, 0.16, clayTile, gableColor: gold, alongX: true, ridgeTrim: gold)
        }
        b.palmTree(2.38, -2.54, 0.046, 0.48, jungle)
        b.palmTree(3.64, -1.36, 0.046, 0.46, jungle)

        // 5. NW PRECINCT-COMPATIBLE ROYAL ELEPHANT TERRACE (x=-3.11, y=-2.56)
        b.floor(-3.11, -2.56, 1.44, 1.18, 0.044, sandstone * 0.94)
        b.block(-3.11, -2.96, 1.22, 0.30, 0.046, 0.24, laterite * 1.06)
        b.gableRoof(-3.11, -2.96, 1.34, 0.42, 0.286, 0.15, clayTile, gableColor: gold, alongX: true)
        b.palmTree(-2.58, -2.24, 0.046, 0.44, jungle)
        b.palmTree(-3.62, -2.24, 0.046, 0.44, jungle)

        // 6. SE & SW TEAKWOOD STILTED CANAL HOUSES + TROPICAL PALMS
        func stiltHall(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ h: Float) {
            b.block(x, y, w * 0.90, d * 0.90, 0.042, 0.08, laterite)
            b.block(x, y, w, d, 0.12, h, teak * 1.18)
            if detail {
                b.windowsSouth(x, y + d * 0.5, 0.14, w * 0.68, h * 0.56, cols: 3, rows: 1, glass: warmGlow, glow: 0.86)
            }
            b.gableRoof(x, y, w + 0.12, d + 0.12, 0.12 + h, 0.18, clayTile * 1.04, gableColor: gold * 0.92, alongX: w >= d)
        }
        stiltHall(-1.30, 1.44, 0.86, 0.46, 0.24)
        stiltHall(-1.30, 2.52, 0.84, 0.46, 0.24)
        b.floor(-1.30, 1.98, 1.12, 0.36, 0.046, baray)
        b.floor(-1.30, 1.98, 0.24, 0.42, 0.058, teak * 1.28)
        stiltHall(-3.04, 1.44, 0.96, 0.48, 0.26)
        stiltHall(-3.04, 2.52, 0.92, 0.48, 0.24)
        b.floor(-3.04, 1.98, 1.18, 0.36, 0.046, baray)
        b.drum(-3.04, 1.98, 0.052, 0.20, 0.16, 0.18, gold * 0.96, sides: 8)
        b.dome(-3.04, 1.98, 0.232, 0.17, 0.22, gold * 1.05, trim: gold, pointed: 0.46, ribs: false, finial: true)
        stiltHall(1.30, 1.44, 0.86, 0.46, 0.24)
        stiltHall(1.30, 2.52, 0.84, 0.46, 0.24)
        b.floor(1.30, 1.98, 1.12, 0.36, 0.046, baray)
        b.floor(1.30, 1.98, 0.24, 0.42, 0.058, teak * 1.28)
        stiltHall(3.04, 1.44, 0.96, 0.48, 0.26)
        stiltHall(3.04, 2.52, 0.92, 0.48, 0.24)
        b.floor(3.04, 1.98, 1.18, 0.36, 0.046, baray)
        b.palmTree(-2.46, 1.98, 0.046, 0.46, jungle)
        b.palmTree(2.46, 1.98, 0.046, 0.46, jungle)
        b.palmTree(3.58, 1.98, 0.046, 0.44, jungle)

        for ly: Float in [-0.45, 0.98, 2.15, 3.05] {
            for s: Float in [-1, 1] {
                b.streetLantern(s * 0.46, ly, 0.046, teak, warmGlow, lamp: 1.05)
            }
        }
        return b.vertices
    }
}
