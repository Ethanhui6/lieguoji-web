import Foundation

/// Bespoke Japanese Azuchi-Momoyama Castle Capital (`style == 4`, `japanese`).
/// Hero landmarks: battered stone Ishigaki citadel plateau crowned by a 5-tier Tenshu keep,
/// surrounding castle moat (Hori) & vermilion drawbridge, Otemon twin-wing castle gates,
/// 4 corner Yagura watchtowers, NE Golden Pavilion (Kinkaku) & Torii shrine amid sakura trees,
/// NW Zen Karesansui raked-gravel garden (Precinct-compatible), and Machiya/Kura merchant wards.
enum CapitalJapanese {
    typealias V = SIMD3<Float>

    static func make(detail: Bool, markingCenterpiece: ((Range<Int>) -> Void)? = nil) -> [PalaceMesh.Vertex] {
        let b = CapitalBuilder(detail: detail, reserve: 46_000)

        let ishigaki  = V(0.49, 0.50, 0.51)
        let plaster   = V(0.93, 0.91, 0.87)
        let slateRoof = V(0.22, 0.25, 0.31)
        let timber    = V(0.30, 0.20, 0.14)
        let vermilion = V(0.79, 0.22, 0.16)
        let gold      = V(0.94, 0.76, 0.28)
        let gravel    = V(0.76, 0.74, 0.69)
        let cobble    = V(0.60, 0.59, 0.55)
        let moat      = V(0.16, 0.43, 0.48)
        let pine      = V(0.18, 0.36, 0.21)
        let sakura    = V(0.95, 0.71, 0.78)
        let lantern   = V(0.96, 0.76, 0.36)

        // 1. Stone-paved Castle Town Foundation, Outer South Moat & Vermilion Bridge
        b.layCapitalFoundation(ground: gravel * 0.92, mainRoad: cobble * 1.15, sideRoad: cobble * 1.04, trim: ishigaki * 1.08)
        for s: Float in [-1, 1] {
            b.floor(s * 2.18, 3.83, 3.44, 0.34, 0.015, moat)
            b.floor(s * 2.18, 3.83, 3.48, 0.38, 0.010, ishigaki * 0.88)
        }
        // Vermilion-railed timber bridge across the south castle moat
        b.floor(0, 3.82, 0.74, 0.44, 0.038, timber * 1.32)
        for s: Float in [-1, 1] {
            b.block(s * 0.36, 3.82, 0.042, 0.42, 0.038, 0.095, vermilion)
            if detail {
                b.drum(s * 0.36, 4.02, 0.133, 0.025, 0.01, 0.04, gold, sides: 6)
            }
        }

        // 2. Battered Ishigaki Ramparts, White-Plaster Dobei Walls & 4 Corner Yagura Watchtowers
        for sign: Float in [-1, 1] {
            for offset: Float in [-1, 1] {
                // Sloped Ishigaki base + white plaster wall + dark kawara tile coping
                b.block(sign * 2.24, offset * 3.52, 3.50, 0.30, 0.02, 0.22, ishigaki, taper: 0.88)
                b.block(sign * 2.24, offset * 3.52, 3.48, 0.20, 0.24, 0.21, plaster)
                b.gableRoof(sign * 2.24, offset * 3.52, 3.52, 0.28, 0.45, 0.07, slateRoof, gableColor: plaster, alongX: true)

                let near = 0.41 + offset * 0.28, far = offset * 3.52
                let midY = (near + far) * 0.5, spanY = abs(far - near)
                b.block(sign * 4.02, midY, 0.30, spanY, 0.02, 0.22, ishigaki, taper: 0.88)
                b.block(sign * 4.02, midY, 0.20, spanY, 0.24, 0.21, plaster)
                b.gableRoof(sign * 4.02, midY, 0.28, spanY, 0.45, 0.07, slateRoof, gableColor: plaster, alongX: false)

                // Corner Sumi-Yagura (2-tier Japanese corner watchtower on battered stone base)
                let cx = sign * 3.96, cy = offset * 3.46
                b.block(cx, cy, 0.62, 0.62, 0.02, 0.30, ishigaki * 1.04, taper: 0.84)
                b.block(cx, cy, 0.48, 0.48, 0.32, 0.26, plaster)
                b.hipRoof(cx, cy, 0.64, 0.64, 0.57, 0.15, slateRoof, ridgeRatio: 0.35)
                b.block(cx, cy, 0.34, 0.34, 0.70, 0.20, plaster * 1.02)
                b.hipRoof(cx, cy, 0.50, 0.50, 0.89, 0.16, slateRoof * 1.06, ridgeRatio: 0.42)
                if detail {
                    b.block(cx, cy, 0.22, 0.032, 1.04, 0.038, gold)
                    b.block(cx, cy + offset * 0.24, 0.08, 0.02, 0.40, 0.09, lantern, lamp: 0.86)
                }
            }

            // North & South Otemon Castle Gates (clear opening |x| <= 0.31, lintel z >= 0.57)
            let gateY: Float = sign < 0 ? -3.59 : 3.52
            let depth: Float = sign < 0 ? 0.42 : 0.54
            b.archGate(0, gateY, 0.02, 1.44, depth, 0.74, 0.64, 0.58, ishigaki * 1.06, trim: timber, facingY: true, pointed: false)
            b.block(0, gateY, 1.38, depth * 0.90, 0.76, 0.24, plaster)
            b.hipRoof(0, gateY, 1.66, depth + 0.32, 0.99, 0.25, slateRoof * 1.05, ridgeRatio: 0.58)
            if detail {
                b.block(0, gateY, 0.98, 0.036, 1.23, 0.042, gold)
                for s: Float in [-1, 1] {
                    b.block(s * 0.48, gateY + sign * (depth * 0.46), 0.08, 0.02, 0.82, 0.11, lantern, lamp: 0.98)
                }
            }

            // East & West Yagura-mon Gates at (±4.02, 0.41)
            b.archGate(sign * 4.02, 0.41, 0.02, 1.08, 0.46, 0.68, 0.56, 0.50, ishigaki, trim: timber, facingY: false, pointed: false)
            b.block(sign * 4.02, 0.41, 0.42, 1.02, 0.70, 0.18, plaster)
            b.hipRoof(sign * 4.02, 0.41, 0.62, 1.26, 0.87, 0.20, slateRoof, ridgeRatio: 0.52)
        }

        // 3. HERO CENTERPIECE: Honmaru Ishigaki Citadel Plateau & 5-Tier Tenshu Keep (x=0, y=-1.86)
        b.floor(0, -1.78, 3.38, 2.76, 0.044, gravel * 0.96)
        // Inner castle moat ribbon flanking the Honmaru stone citadel + corner Tamon-yagura turret wings
        for s: Float in [-1, 1] {
            b.floor(s * 1.44, -1.86, 0.32, 2.26, 0.048, moat)
            b.block(s * 1.18, -2.56, 0.42, 0.42, 0.044, 0.24, ishigaki * 1.06, taper: 0.86)
            b.block(s * 1.18, -2.56, 0.34, 0.34, 0.284, 0.20, plaster)
            b.hipRoof(s * 1.18, -2.56, 0.48, 0.48, 0.484, 0.14, slateRoof, ridgeRatio: 0.36)
            b.oakTree(s * 1.38, -0.58, 0.046, 0.42, sakura)
            b.streetLantern(s * 0.72, -0.64, 0.046, ishigaki, lantern, lamp: 1.06)
            b.oakTree(s * 1.16, -0.92, 0.046, 0.36, sakura * 0.98)
        }
        // Battered Ishigaki citadel base terrace (top at z = 0.220, footprint 2.24 × 1.88)
        b.block(0, -1.86, 2.44, 2.08, 0.044, 0.176, ishigaki * 1.05, taper: 0.91)
        b.floor(0, -1.86, 2.20, 1.86, 0.221, gravel * 1.02)
        for step in 0..<4 {
            let k = Float(step)
            b.block(0, -0.82 + k * 0.085, 0.92, 0.09, 0.044, 0.176 - k * 0.040, ishigaki * 1.12)
        }
        let tZ: Float = 0.220
        let heroStart = b.vertices.count
        // Procedural 5-tier Azuchi-Momoyama Tenshu fallback (hot-swapped by sculpted tenshu.lgm when close)
        b.block(0, -1.88, 1.46, 1.22, tZ, 0.24, ishigaki * 0.98, taper: 0.84)
        let tiers: [(w: Float, d: Float, z: Float, h: Float, rh: Float)] = [
            (1.18, 0.98, tZ + 0.24, 0.21, 0.12),
            (0.96, 0.80, tZ + 0.52, 0.19, 0.11),
            (0.76, 0.64, tZ + 0.77, 0.18, 0.11),
            (0.58, 0.48, tZ + 1.00, 0.17, 0.11),
            (0.42, 0.36, tZ + 1.22, 0.16, 0.17)
        ]
        for (idx, tier) in tiers.enumerated() {
            b.block(0, -1.88, tier.w, tier.d, tier.z, tier.h, plaster * (0.98 + Float(idx) * 0.01))
            b.windowsSouth(0, -1.88 + tier.d * 0.5, tier.z + 0.03, tier.w * 0.72, tier.h * 0.62,
                           cols: max(2, 5 - idx), rows: 1, glass: lantern, glow: idx == 4 ? 1.05 : 0.78)
            b.hipRoof(0, -1.88, tier.w + 0.26, tier.d + 0.24, tier.z + tier.h - 0.01, tier.rh, slateRoof * 1.06, ridgeRatio: 0.48)
            if idx == 1 || idx == 3 {
                // Iconic triangular Chidori-hafu gable facing south
                b.gableRoof(0, -1.88 + tier.d * 0.42, tier.w * 0.46, 0.22, tier.z + tier.h - 0.01, tier.rh * 1.15, slateRoof, gableColor: plaster, alongX: false, ridgeTrim: gold)
            }
        }
        // Golden Shachihoko ridge finials at top apex (z ≈ 1.88 < 1.98)
        let apexZ = tZ + 1.54
        b.block(0, -1.88, 0.26, 0.036, apexZ, 0.04, gold)
        for s: Float in [-1, 1] {
            b.drum(s * 0.13, -1.88, apexZ + 0.02, 0.028, 0.01, 0.10, gold * 1.08, sides: 6, cap: false)
        }
        if detail { markingCenterpiece?(heroStart..<b.vertices.count) }

        // 4. SECONDARY HERO: Golden Pavilion (Kinkaku) Reflection Pond & Vermilion Torii (NE Ward, x=3.02, y=-1.96)
        b.floor(3.04, -1.96, 1.54, 1.88, 0.044, pine * 0.72)
        b.floor(3.04, -1.96, 1.24, 1.44, 0.050, moat * 1.06)
        // Island stone base & two-tier gilded Kinkaku pavilion
        b.block(3.04, -2.04, 0.64, 0.56, 0.050, 0.08, ishigaki)
        b.block(3.04, -2.04, 0.54, 0.46, 0.13, 0.20, plaster)
        b.hipRoof(3.04, -2.04, 0.68, 0.60, 0.32, 0.11, slateRoof, ridgeRatio: 0.36)
        b.block(3.04, -2.04, 0.40, 0.34, 0.42, 0.20, gold * 0.96, lamp: 0.45)
        b.hipRoof(3.04, -2.04, 0.54, 0.48, 0.61, 0.14, slateRoof * 1.08, ridgeRatio: 0.25)
        b.drum(3.04, -2.04, 0.75, 0.035, 0, 0.12, gold * 1.12, sides: 6, cap: false)
        // Vermilion Torii gate at southern shrine approach
        for s: Float in [-1, 1] {
            b.drum(3.04 + s * 0.22, -1.16, 0.046, 0.032, 0.028, 0.42, vermilion, sides: 6)
        }
        b.block(3.04, -1.16, 0.62, 0.06, 0.44, 0.055, vermilion)
        b.block(3.04, -1.16, 0.66, 0.07, 0.495, 0.035, slateRoof)
        // Blossoming Sakura & Japanese Black Pines framing the pond
        b.oakTree(2.44, -2.56, 0.046, 0.44, sakura)
        b.oakTree(3.62, -2.52, 0.046, 0.48, sakura * 0.96)
        b.oakTree(2.46, -1.36, 0.046, 0.42, sakura * 1.02)
        b.cypressTree(3.60, -1.38, 0.046, 0.44, pine)

        // 5. NW PRECINCT-COMPATIBLE ZEN KARESANSUI GARDEN & TEA HOUSE (x=-3.11, y=-2.56)
        b.floor(-3.11, -2.56, 1.44, 1.18, 0.044, gravel * 1.05)
        b.block(-3.11, -2.96, 1.12, 0.26, 0.046, 0.24, timber * 1.25)
        b.hipRoof(-3.11, -2.96, 1.26, 0.38, 0.28, 0.13, slateRoof, ridgeRatio: 0.60)
        // Sculpted garden moss rocks & sakura trees
        b.drum(-3.36, -2.42, 0.046, 0.14, 0.09, 0.11, ishigaki * 0.92, sides: 7)
        b.drum(-2.86, -2.46, 0.046, 0.11, 0.07, 0.09, ishigaki * 0.96, sides: 7)
        b.oakTree(-2.56, -2.20, 0.046, 0.40, sakura)
        b.cypressTree(-3.62, -2.22, 0.046, 0.42, pine)

        // 6. SE & SW CASTLE-TOWN MACHIYA & KURA WARDS + PAPER LANTERNS
        func machiya(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ h: Float, kura: Bool) {
            b.block(x, y, w, d, 0.042, h, kura ? plaster : timber * 1.18)
            if detail {
                b.windowsSouth(x, y + d * 0.5, 0.06, w * 0.72, h * 0.55, cols: 3, rows: 1, glass: lantern, glow: 0.85)
            }
            b.gableRoof(x, y, w + 0.08, d + 0.08, 0.042 + h, 0.15, slateRoof * (kura ? 0.95 : 1.08),
                        gableColor: plaster, alongX: w >= d)
        }
        // SW samurai quarter, 3-tier Vermilion Sanjunoto Pagoda & sakura garden
        machiya(-1.30, 1.46, 0.86, 0.46, 0.28, kura: false)
        machiya(-1.30, 2.18, 0.84, 0.44, 0.30, kura: true)
        machiya(-1.30, 2.86, 0.86, 0.44, 0.26, kura: false)
        machiya(-3.04, 1.24, 0.96, 0.46, 0.30, kura: false)
        machiya(-3.04, 2.74, 0.92, 0.46, 0.32, kura: true)
        // Iconic 3-tier Vermilion & Slate Pagoda (Sanjunoto) at (-3.04, 1.98)
        b.block(-3.04, 1.98, 0.62, 0.62, 0.044, 0.10, ishigaki * 1.06)
        for pt in 0..<3 {
            let k = Float(pt)
            let w = 0.48 - k * 0.09
            let pz = 0.144 + k * 0.28
            b.block(-3.04, 1.98, w, w, pz, 0.17, vermilion * (0.96 + k * 0.04))
            b.hipRoof(-3.04, 1.98, w + 0.20, w + 0.20, pz + 0.16, 0.12, slateRoof * 1.06, ridgeRatio: 0.20)
        }
        b.drum(-3.04, 1.98, 0.98, 0.025, 0.008, 0.26, gold * 1.10, sides: 6, cap: false)
        b.oakTree(-2.48, 1.98, 0.044, 0.44, sakura)
        b.cypressTree(-3.56, 1.98, 0.044, 0.46, pine)
        // SE merchant quarter, arched canal garden & wooden drum-bell tower
        machiya(1.30, 1.46, 0.86, 0.46, 0.30, kura: true)
        machiya(1.30, 2.18, 0.84, 0.44, 0.28, kura: false)
        machiya(1.30, 2.86, 0.86, 0.44, 0.30, kura: true)
        machiya(3.08, 2.66, 0.94, 0.48, 0.30, kura: false)
        b.block(3.06, 1.48, 0.44, 0.44, 0.044, 0.48, timber * 1.20)
        b.block(3.06, 1.48, 0.38, 0.38, 0.52, 0.18, plaster)
        b.hipRoof(3.06, 1.48, 0.56, 0.56, 0.69, 0.18, slateRoof, ridgeRatio: 0.32)
        b.floor(3.06, 2.04, 0.96, 0.38, 0.046, moat)
        b.floor(3.06, 2.04, 0.22, 0.44, 0.056, vermilion)
        b.oakTree(2.48, 1.98, 0.044, 0.44, sakura)
        b.oakTree(3.60, 1.98, 0.044, 0.42, sakura * 0.96)

        // Glowing chochin street lanterns along the main avenue
        for ly: Float in [-0.45, 0.98, 2.15, 3.05] {
            for s: Float in [-1, 1] {
                b.streetLantern(s * 0.46, ly, 0.044, timber, lantern, lamp: 1.05)
            }
        }
        return b.vertices
    }
}

/// Bespoke Korean Joseon Royal Capital (`style == 15`, `korean`).
/// Hero landmarks: Gyeongbokgung two-tier granite Woldae terrace & Geunjeongjeon double-eave throne hall,
/// royal Pumgyeseok rank-stone ceremonial forecourt, Gwanghwamun stone-arch south gate with Dancheong pavilion,
/// NE Gyeonghoeru pillared water banquet pavilion, NW Royal Academy (Precinct-compatible), and Hanok wards.
enum CapitalKorean {
    typealias V = SIMD3<Float>

    static func make(detail: Bool, markingCenterpiece: ((Range<Int>) -> Void)? = nil) -> [PalaceMesh.Vertex] {
        let b = CapitalBuilder(detail: detail, reserve: 44_000)

        let granite   = V(0.76, 0.75, 0.72)
        let paleStone = V(0.86, 0.84, 0.79)
        let giwaTile  = V(0.27, 0.30, 0.35)
        let dancheong = V(0.20, 0.48, 0.39)
        let crimson   = V(0.72, 0.22, 0.18)
        let wood      = V(0.45, 0.30, 0.20)
        let gold      = V(0.92, 0.74, 0.30)
        let pond      = V(0.18, 0.45, 0.49)
        let pine      = V(0.17, 0.35, 0.21)
        let warmGlow  = V(0.95, 0.76, 0.38)

        // 1. Granite Royal Boulevard & Four-Gate Approaches
        b.layCapitalFoundation(ground: granite * 0.90, mainRoad: paleStone * 0.98, sideRoad: granite * 1.02, trim: dancheong * 0.85)

        // 2. Dressed Granite Fortress Walls, Yeojang Parapets & Gwanghwamun South Gate
        for sign: Float in [-1, 1] {
            for offset: Float in [-1, 1] {
                b.block(sign * 2.24, offset * 3.52, 3.50, 0.26, 0.02, 0.42, granite)
                b.block(sign * 2.24, offset * 3.52, 3.50, 0.24, 0.44, 0.06, paleStone)
                let near = 0.41 + offset * 0.28, far = offset * 3.52
                b.block(sign * 4.02, (near + far) * 0.5, 0.26, abs(far - near), 0.02, 0.42, granite)
                b.block(sign * 4.02, (near + far) * 0.5, 0.24, abs(far - near), 0.44, 0.06, paleStone)

                // Corner Gakru Watch Pavilion (stone bastion + crimson pillars + Giwa hipped roof)
                let cx = sign * 3.96, cy = offset * 3.46
                b.block(cx, cy, 0.58, 0.58, 0.02, 0.44, granite * 1.04)
                b.block(cx, cy, 0.46, 0.46, 0.46, 0.24, crimson)
                b.block(cx, cy, 0.50, 0.50, 0.68, 0.05, dancheong)
                b.hipRoof(cx, cy, 0.66, 0.66, 0.73, 0.21, giwaTile, ridgeRatio: 0.40)
            }

            // North & South Gwanghwamun-style Stone Arch Gate + Two-Tier Dancheong Pavilion
            let gateY: Float = sign < 0 ? -3.59 : 3.52
            let depth: Float = sign < 0 ? 0.44 : 0.56
            b.archGate(0, gateY, 0.02, 1.54, depth, 0.72, 0.64, 0.58, paleStone * 0.96, trim: granite, facingY: true, pointed: false)
            b.block(0, gateY, 1.32, depth * 0.86, 0.74, 0.22, crimson)
            b.block(0, gateY, 1.38, depth * 0.92, 0.94, 0.05, dancheong)
            b.hipRoof(0, gateY, 1.64, depth + 0.32, 0.99, 0.24, giwaTile * 1.06, ridgeRatio: 0.56)
            if detail {
                b.block(0, gateY, 0.94, 0.036, 1.22, 0.04, paleStone)
                for s: Float in [-1, 1] {
                    b.block(s * 0.44, gateY + sign * (depth * 0.44), 0.10, 0.02, 0.79, 0.12, warmGlow, lamp: 1.02)
                }
            }

            // East & West Sungnyemun-style Side Gates at (±4.02, 0.41)
            b.archGate(sign * 4.02, 0.41, 0.02, 1.08, 0.46, 0.66, 0.56, 0.50, paleStone, trim: granite, facingY: false, pointed: false)
            b.block(sign * 4.02, 0.41, 0.40, 0.96, 0.68, 0.18, crimson)
            b.hipRoof(sign * 4.02, 0.41, 0.62, 1.22, 0.86, 0.20, giwaTile, ridgeRatio: 0.50)
        }

        // 3. HERO CENTERPIECE: Two-Tier Granite Woldae Terrace & Geunjeongjeon Throne Hall (x=0, y=-1.88)
        b.floor(0, -1.68, 3.44, 2.86, 0.046, paleStone * 0.95)
        // Imperial Pumgyeseok rank-stone colonnade forecourt & enclosing Haenggkak palace cloister wings
        b.floor(0, -0.52, 0.68, 0.64, 0.052, paleStone * 1.04)
        for s: Float in [-1, 1] {
            b.block(s * 1.48, -1.62, 0.26, 2.24, 0.046, 0.24, crimson * 0.96)
            b.block(s * 1.48, -1.62, 0.28, 2.26, 0.28, 0.04, dancheong)
            b.gableRoof(s * 1.48, -1.62, 0.38, 2.34, 0.32, 0.13, giwaTile, gableColor: paleStone, alongX: false)
            if detail {
                for r in 0..<4 {
                    b.block(s * 0.52, -0.76 + Float(r) * 0.18, 0.055, 0.04, 0.048, 0.11, granite * 1.08)
                }
            }
        }
        // Two-tier carved granite Woldae royal terrace (top at z = 0.240, footprint 2.34 × 1.76)
        b.block(0, -1.88, 2.48, 1.92, 0.046, 0.10, granite * 1.04)
        b.block(0, -1.88, 2.30, 1.74, 0.146, 0.094, paleStone * 1.02)
        // Triple ceremonial front stone stairs with central royal Dapdo ramp
        for sx: Float in [-0.46, 0, 0.46] {
            for step in 0..<4 {
                let k = Float(step)
                b.block(sx, -0.94 + k * 0.08, sx == 0 ? 0.36 : 0.24, 0.085, 0.046, 0.19 - k * 0.042, paleStone * 1.05)
            }
        }
        let wZ: Float = 0.240
        let heroStart = b.vertices.count
        // Procedural double-eave Geunjeongjeon fallback (hot-swapped by sculpted geunjeongjeon.lgm)
        b.block(0, -1.90, 1.76, 1.16, wZ, 0.44, crimson)
        b.block(0, -1.90, 1.84, 1.24, wZ + 0.42, 0.07, dancheong)
        b.windowsSouth(0, -1.32, wZ + 0.08, 1.36, 0.28, cols: 5, rows: 1, glass: warmGlow, glow: 0.96)
        b.hipRoof(0, -1.90, 2.16, 1.54, wZ + 0.49, 0.26, giwaTile * 1.04, ridgeRatio: 0.56)
        // Upper clerestory tier & majestic Paljak roof
        b.block(0, -1.90, 1.28, 0.80, wZ + 0.72, 0.32, crimson * 1.04)
        b.block(0, -1.90, 1.36, 0.88, wZ + 1.02, 0.06, dancheong * 1.08)
        b.windowsSouth(0, -1.50, wZ + 0.78, 0.96, 0.18, cols: 4, rows: 1, glass: warmGlow, glow: 1.02)
        b.hipRoof(0, -1.90, 1.78, 1.26, wZ + 1.08, 0.38, giwaTile * 1.10, ridgeRatio: 0.54)
        b.block(0, -1.90, 0.98, 0.042, wZ + 1.45, 0.05, paleStone)
        for s: Float in [-1, 1] {
            b.drum(s * 0.48, -1.90, wZ + 1.48, 0.032, 0.015, 0.09, gold, sides: 6)
        }
        if detail { markingCenterpiece?(heroStart..<b.vertices.count) }

        // 4. SECONDARY HERO: Gyeonghoeru Pillared Royal Water Pavilion (NE Ward, x=3.02, y=-1.96)
        b.floor(3.02, -1.96, 1.54, 1.86, 0.044, granite * 0.95)
        b.floor(3.02, -1.96, 1.34, 1.58, 0.050, pond)
        // Granite island + pillar colonnade + overhanging royal banquet hall
        b.block(3.02, -1.96, 0.92, 1.12, 0.050, 0.09, paleStone)
        for px: Float in [-0.34, 0, 0.34] {
            for py: Float in [-0.42, 0, 0.42] {
                b.block(3.02 + px, -1.96 + py, 0.06, 0.06, 0.14, 0.24, granite * 1.06)
            }
        }
        b.block(3.02, -1.96, 0.86, 1.04, 0.38, 0.22, crimson)
        b.block(3.02, -1.96, 0.92, 1.10, 0.58, 0.05, dancheong)
        b.hipRoof(3.02, -1.96, 1.12, 1.32, 0.63, 0.24, giwaTile * 1.06, ridgeRatio: 0.52)
        // Three granite footbridges linking the west bank to Gyeonghoeru
        for py: Float in [-0.28, 0, 0.28] {
            b.block(2.46, -1.96 + py, 0.26, 0.10, 0.054, 0.06, paleStone)
        }

        // 5. NW PRECINCT-COMPATIBLE SEONGGYUNGWAN ACADEMY COURT (x=-3.11, y=-2.56)
        b.floor(-3.11, -2.56, 1.44, 1.18, 0.044, paleStone * 0.94)
        b.block(-3.11, -2.96, 1.18, 0.28, 0.046, 0.26, wood * 1.15)
        b.hipRoof(-3.11, -2.96, 1.34, 0.42, 0.30, 0.15, giwaTile, ridgeRatio: 0.58)
        for s: Float in [-1, 1] {
            b.block(-3.11 + s * 0.54, -2.44, 0.22, 0.62, 0.046, 0.20, paleStone)
            b.gableRoof(-3.11 + s * 0.54, -2.44, 0.28, 0.68, 0.246, 0.11, giwaTile, gableColor: paleStone, alongX: false)
        }
        b.cypressTree(-3.11, -2.44, 0.046, 0.44, pine)

        // 6. SE & SW HANOK COURTYARD MANSIONS + BOSINGAK BELL PAVILION
        func hanok(_ x: Float, _ y: Float, _ w: Float, _ d: Float) {
            b.floor(x, y, w + 0.14, d + 0.14, 0.044, granite * 0.95)
            b.block(x, y - d * 0.28, w, d * 0.36, 0.046, 0.22, paleStone)
            b.hipRoof(x, y - d * 0.28, w + 0.10, d * 0.46, 0.266, 0.13, giwaTile, ridgeRatio: 0.55)
            b.block(x - w * 0.34, y + d * 0.14, w * 0.28, d * 0.50, 0.046, 0.20, wood * 1.25)
            b.gableRoof(x - w * 0.34, y + d * 0.14, w * 0.34, d * 0.56, 0.246, 0.11, giwaTile, gableColor: paleStone, alongX: false)
        }
        hanok(-1.32, 1.54, 0.90, 0.68)
        hanok(-1.32, 2.48, 0.88, 0.68)
        hanok(-3.04, 1.32, 0.98, 0.60)
        hanok(-3.04, 2.74, 0.96, 0.60)
        // Iconic Cheomseongdae bottle-shaped granite astronomical observatory in SW park
        b.block(-3.04, 2.02, 0.50, 0.50, 0.046, 0.08, granite * 1.06)
        b.drum(-3.04, 2.02, 0.126, 0.22, 0.16, 0.28, paleStone, sides: 12)
        b.drum(-3.04, 2.02, 0.406, 0.16, 0.12, 0.26, granite * 1.04, sides: 12)
        b.block(-3.04, 2.02, 0.28, 0.28, 0.666, 0.06, paleStone * 1.06)
        b.cypressTree(-2.52, 2.02, 0.046, 0.44, pine)
        b.cypressTree(-3.56, 2.02, 0.046, 0.42, pine)
        hanok(1.32, 1.54, 0.90, 0.68)
        hanok(1.32, 2.48, 0.88, 0.68)
        hanok(3.04, 2.50, 0.98, 0.72)
        // Bosingak Royal Bell Pavilion (SE square) + guardian pines
        b.block(3.04, 1.52, 0.68, 0.68, 0.046, 0.14, granite * 1.05)
        b.block(3.04, 1.52, 0.54, 0.54, 0.186, 0.30, crimson)
        b.block(3.04, 1.52, 0.58, 0.58, 0.46, 0.05, dancheong)
        b.hipRoof(3.04, 1.52, 0.78, 0.78, 0.51, 0.24, giwaTile * 1.08, ridgeRatio: 0.45)
        b.cypressTree(2.48, 1.52, 0.046, 0.42, pine)
        b.cypressTree(3.60, 1.52, 0.046, 0.42, pine)

        for ly: Float in [-0.45, 0.98, 2.15, 3.05] {
            for s: Float in [-1, 1] {
                b.streetLantern(s * 0.46, ly, 0.046, crimson, warmGlow, lamp: 1.04)
            }
        }
        return b.vertices
    }
}
