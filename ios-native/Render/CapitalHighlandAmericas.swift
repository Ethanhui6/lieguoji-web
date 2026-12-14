import Foundation

/// Bespoke Tibetan Highland Potala Capital (`style == 12`, `tibetan`).
/// Hero landmarks: 3-tier battered whitewashed Marpo Ri hillside plinth crowned by the Crimson Potala Red Palace
/// with golden gabled roofs, maroon Penbe frieze curtain walls flanked by white Chorten stupas,
/// NE Jokhang Golden Monastery & Butter-Lamp Court, NW Prayer-Wheel Cloister (Precinct-compatible).
enum CapitalTibetan {
    typealias V = SIMD3<Float>

    static func make(detail: Bool, markingCenterpiece: ((Range<Int>) -> Void)? = nil) -> [PalaceMesh.Vertex] {
        let b = CapitalBuilder(detail: detail, reserve: 44_000)

        let whitewash = V(0.94, 0.92, 0.87)
        let redPalace = V(0.62, 0.18, 0.16)
        let ochre     = V(0.84, 0.67, 0.34)
        let slate     = V(0.36, 0.38, 0.42)
        let gold      = V(0.96, 0.78, 0.26)
        let stone     = V(0.66, 0.63, 0.58)
        let lamp      = V(0.98, 0.76, 0.30)

        b.layCapitalFoundation(ground: stone * 0.94, mainRoad: whitewash * 0.92, sideRoad: stone * 1.02, trim: redPalace * 0.90)

        for sign: Float in [-1, 1] {
            for offset: Float in [-1, 1] {
                b.block(sign * 2.24, offset * 3.52, 3.50, 0.30, 0.02, 0.42, whitewash, taper: 0.86)
                b.block(sign * 2.24, offset * 3.52, 3.46, 0.26, 0.44, 0.06, redPalace)
                let near = 0.41 + offset * 0.28, far = offset * 3.52
                b.block(sign * 4.02, (near + far) * 0.5, 0.30, abs(far - near), 0.02, 0.42, whitewash, taper: 0.86)
                b.block(sign * 4.02, (near + far) * 0.5, 0.26, abs(far - near), 0.44, 0.06, redPalace)

                // Corner Battered White Dzong Tower crowned with Golden Gyaltsen Finial
                let cx = sign * 3.96, cy = offset * 3.46
                b.block(cx, cy, 0.60, 0.60, 0.02, 0.64, whitewash * 1.02, taper: 0.80)
                b.block(cx, cy, 0.48, 0.48, 0.66, 0.09, redPalace)
                b.hipRoof(cx, cy, 0.56, 0.56, 0.75, 0.16, gold * 0.96, ridgeRatio: 0.42)
            }

            // North & South Stupa-Flanked Tibetan Ceremonial Gates (|x| <= 0.31, lintel z >= 0.57)
            let gateY: Float = sign < 0 ? -3.59 : 3.52
            let depth: Float = sign < 0 ? 0.44 : 0.56
            b.archGate(0, gateY, 0.02, 1.50, depth, 0.82, 0.64, 0.58, whitewash * 0.98, trim: redPalace, facingY: true, pointed: false)
            b.block(0, gateY, 1.46, depth * 0.92, 0.84, 0.10, redPalace)
            b.hipRoof(0, gateY, 1.56, depth + 0.24, 0.94, 0.24, gold * 1.02, ridgeRatio: 0.56)
            // Twin White Chorten Stupas flanking the gate
            for s: Float in [-1, 1] {
                b.block(s * 0.72, gateY, 0.24, 0.24, 0.02, 0.24, whitewash)
                b.dome(s * 0.72, gateY, 0.26, 0.13, 0.18, whitewash * 1.04, trim: gold, pointed: 0.38, ribs: false, finial: true)
            }

            b.archGate(sign * 4.02, 0.41, 0.02, 1.08, 0.48, 0.68, 0.56, 0.50, whitewash, trim: redPalace, facingY: false, pointed: false)
            b.hipRoof(sign * 4.02, 0.41, 0.58, 1.14, 0.70, 0.18, gold, ridgeRatio: 0.50)
        }

        // HERO CENTERPIECE: Stepped Marpo Ri Hillside Plinth & Potala Red Palace (x=0, y=-1.88, z=0.30)
        b.floor(0, -1.78, 3.38, 2.78, 0.044, stone * 0.96)
        b.block(0, -1.88, 2.46, 2.00, 0.044, 0.136, whitewash * 0.98, taper: 0.90)
        b.block(0, -1.88, 2.22, 1.80, 0.180, 0.120, whitewash * 1.02, taper: 0.92)
        for step in 0..<5 {
            let k = Float(step)
            b.block(0, -0.84 + k * 0.085, 0.96, 0.09, 0.044, 0.256 - k * 0.046, whitewash * 1.04)
        }
        let pZ: Float = 0.300
        let heroStart = b.vertices.count
        // White Palace wings + commanding central Crimson Red Palace + gilded roofs (z ≈ 1.88)
        for s: Float in [-1, 1] {
            b.block(s * 0.76, -1.88, 0.62, 1.16, pZ, 0.62, whitewash, taper: 0.86)
            b.block(s * 0.76, -1.88, 0.54, 1.02, pZ + 0.62, 0.08, redPalace)
            b.windowsSouth(s * 0.76, -1.34, pZ + 0.10, 0.44, 0.42, cols: 2, rows: 2, glass: slate, glow: 0.78)
        }
        b.block(0, -1.90, 1.08, 1.24, pZ, 0.98, redPalace * 1.04, taper: 0.84)
        b.windowsSouth(0, -1.32, pZ + 0.16, 0.76, 0.66, cols: 4, rows: 3, glass: lamp, glow: 0.96)
        b.block(0, -1.90, 0.94, 1.06, pZ + 0.98, 0.09, ochre)
        // Three golden Tibetan pagoda roofs atop Red Palace
        b.hipRoof(0, -1.90, 0.96, 0.76, pZ + 1.07, 0.24, gold * 1.04, ridgeRatio: 0.56)
        for s: Float in [-1, 1] {
            b.hipRoof(s * 0.34, -1.90, 0.38, 0.42, pZ + 1.14, 0.18, gold * 1.10, ridgeRatio: 0.40)
            b.drum(s * 0.34, -1.90, pZ + 1.32, 0.03, 0, 0.12, gold * 1.15, sides: 6, cap: false)
        }
        b.drum(0, -1.90, pZ + 1.31, 0.04, 0, 0.16, gold * 1.15, sides: 6, cap: false)
        if detail { markingCenterpiece?(heroStart..<b.vertices.count) }

        // NE Jokhang Monastery & White Stupa Cluster
        b.floor(3.02, -1.94, 1.54, 1.88, 0.044, stone * 0.98)
        b.block(3.02, -2.04, 1.06, 0.86, 0.046, 0.42, whitewash, taper: 0.90)
        b.block(3.02, -2.04, 0.98, 0.78, 0.466, 0.08, redPalace)
        b.hipRoof(3.02, -2.04, 1.04, 0.84, 0.546, 0.22, gold * 1.02, ridgeRatio: 0.52)
        for sx: Float in [-0.36, 0, 0.36] {
            b.block(3.02 + sx, -1.28, 0.22, 0.22, 0.046, 0.18, whitewash)
            b.dome(3.02 + sx, -1.28, 0.226, 0.12, 0.16, whitewash * 1.04, trim: gold, pointed: 0.40, ribs: false, finial: true)
        }

        // NW Precinct-compatible Prayer Cloister
        b.floor(-3.11, -2.56, 1.44, 1.18, 0.044, stone * 0.95)
        b.block(-3.11, -2.96, 1.18, 0.28, 0.046, 0.28, whitewash, taper: 0.90)
        b.block(-3.11, -2.96, 1.08, 0.26, 0.326, 0.06, redPalace)
        b.dome(-3.11, -2.42, 0.046, 0.16, 0.22, whitewash, trim: gold, pointed: 0.38, ribs: false, finial: true)

        // SE & SW Battered Flat-Roofed Highland Manors
        func manor(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ h: Float, trim: V) {
            b.block(x, y, w, d, 0.044, h, whitewash, taper: 0.88)
            b.block(x, y, w * 0.90, d * 0.90, 0.044 + h, 0.06, trim)
            if detail {
                b.windowsSouth(x, y + d * 0.46, 0.08, w * 0.66, h * 0.55, cols: 3, rows: 1, glass: lamp, glow: 0.86)
            }
        }
        // White Chorten Stupa procession & prayer-flag pylons flanking the Marpo Ri hillside approach
        for s: Float in [-1, 1] {
            for k in 0..<2 {
                let sy = -0.82 - Float(k) * 0.48
                b.block(s * 1.44, sy, 0.24, 0.24, 0.044, 0.16, whitewash)
                b.dome(s * 1.44, sy, 0.204, 0.13, 0.18, whitewash * 1.04, trim: gold, pointed: 0.42, ribs: false, finial: true)
            }
        }
        manor(-1.30, 1.46, 0.86, 0.50, 0.34, trim: redPalace)
        manor(-1.30, 2.58, 0.84, 0.48, 0.28, trim: ochre)
        b.block(-1.30, 2.02, 0.88, 0.22, 0.046, 0.18, whitewash * 1.04)
        b.block(-1.30, 2.02, 0.84, 0.20, 0.226, 0.04, gold)
        manor(-3.04, 1.42, 0.96, 0.52, 0.36, trim: ochre)
        manor(-3.04, 2.62, 0.92, 0.50, 0.30, trim: redPalace)
        // Barkhor White Stupa Plaza & Prayer Wheel Pavilion at (-3.04, 2.02)
        b.block(-3.04, 2.02, 0.44, 0.44, 0.046, 0.20, whitewash * 1.04)
        b.dome(-3.04, 2.02, 0.246, 0.22, 0.30, whitewash * 1.06, trim: gold, pointed: 0.45, ribs: true, finial: true)
        manor(1.30, 1.46, 0.86, 0.50, 0.32, trim: ochre)
        manor(1.30, 2.58, 0.84, 0.48, 0.30, trim: redPalace)
        b.block(1.30, 2.02, 0.88, 0.22, 0.046, 0.18, whitewash * 1.04)
        b.block(1.30, 2.02, 0.84, 0.20, 0.226, 0.04, redPalace)
        manor(3.04, 1.48, 0.96, 0.54, 0.36, trim: redPalace)
        manor(3.04, 2.52, 0.92, 0.52, 0.30, trim: ochre)

        for ly: Float in [-0.45, 0.98, 2.15, 3.05] {
            for s: Float in [-1, 1] {
                b.streetLantern(s * 0.46, ly, 0.046, redPalace, lamp, lamp: 1.06)
            }
        }
        return b.vertices
    }
}

/// Bespoke Inca Andean Sun Imperial Capital (`style == 10`, `inca`).
/// Hero landmarks: stepped granite Andenes sacred plateau crowned by the Coricancha Golden Temple of the Sun
/// with curved ashlar drum & gilded solar wall band, battered polygonal zigzag granite ramparts,
/// NE circular Moray amphitheater terraces, NW Qollqa granary court (Precinct-compatible), and Kancha compounds.
enum CapitalInca {
    typealias V = SIMD3<Float>

    static func make(detail: Bool, markingCenterpiece: ((Range<Int>) -> Void)? = nil) -> [PalaceMesh.Vertex] {
        let b = CapitalBuilder(detail: detail, reserve: 44_000)

        let granite  = V(0.62, 0.60, 0.56)
        let paleRock = V(0.75, 0.72, 0.66)
        let thatch   = V(0.72, 0.60, 0.34)
        let gold     = V(0.96, 0.78, 0.24)
        let terrace  = V(0.32, 0.48, 0.24)
        let canal    = V(0.18, 0.48, 0.54)
        let solar    = V(0.98, 0.74, 0.24)

        b.layCapitalFoundation(ground: granite * 0.92, mainRoad: paleRock * 0.98, sideRoad: granite * 1.04, trim: gold * 0.86)
        // Sparkling mountain spring irrigation canals flanking the central avenue
        for s: Float in [-1, 1] {
            b.floor(s * 0.50, 1.85, 0.10, 2.60, 0.040, canal)
        }

        // Cyclopean battered granite ramparts & trapezoidal gateways
        for sign: Float in [-1, 1] {
            for offset: Float in [-1, 1] {
                b.block(sign * 2.24, offset * 3.52, 3.50, 0.32, 0.02, 0.44, granite, taper: 0.80)
                let near = 0.41 + offset * 0.28, far = offset * 3.52
                b.block(sign * 4.02, (near + far) * 0.5, 0.32, abs(far - near), 0.02, 0.44, granite, taper: 0.80)
                let cx = sign * 3.96, cy = offset * 3.46
                b.block(cx, cy, 0.62, 0.62, 0.02, 0.68, paleRock * 0.96, taper: 0.78)
                b.block(cx, cy, 0.50, 0.50, 0.70, 0.06, gold * 0.92)
                b.gableRoof(cx, cy, 0.56, 0.56, 0.76, 0.22, thatch, gableColor: paleRock, alongX: true)
            }
            let gateY: Float = sign < 0 ? -3.59 : 3.52
            let depth: Float = sign < 0 ? 0.46 : 0.58
            b.archGate(0, gateY, 0.02, 1.54, depth, 0.84, 0.64, 0.58, paleRock * 0.96, trim: gold, facingY: true, pointed: false)
            b.block(0, gateY, 1.48, depth * 0.90, 0.86, 0.08, gold * 0.96)
            b.gableRoof(0, gateY, 1.52, depth + 0.16, 0.94, 0.24, thatch, gableColor: paleRock, alongX: true)

            b.archGate(sign * 4.02, 0.41, 0.02, 1.08, 0.48, 0.68, 0.56, 0.50, paleRock, trim: gold, facingY: false, pointed: false)
        }

        // HERO CENTERPIECE: 3-Tier Stepped Andenes & Coricancha Golden Temple of the Sun (x=0, y=-1.88, z=0.30)
        b.floor(0, -1.78, 3.38, 2.78, 0.044, terrace * 0.92)
        b.block(0, -1.88, 2.46, 2.02, 0.044, 0.092, granite * 1.04, taper: 0.92)
        b.block(0, -1.88, 2.26, 1.84, 0.136, 0.084, paleRock * 0.98, taper: 0.92)
        b.block(0, -1.88, 2.08, 1.66, 0.220, 0.080, granite * 1.08, taper: 0.92)
        for step in 0..<5 {
            let k = Float(step)
            b.block(0, -0.84 + k * 0.085, 0.96, 0.09, 0.044, 0.256 - k * 0.046, paleRock * 1.05)
        }
        let iZ: Float = 0.300
        let heroStart = b.vertices.count
        // Curved Coricancha ashlar Sun Temple drum + golden solar frieze + stepped Inti sanctuary
        b.drum(0, -1.96, iZ, 0.78, 0.70, 0.52, paleRock * 1.02, sides: 14)
        b.drum(0, -1.96, iZ + 0.44, 0.72, 0.72, 0.12, gold * 1.04, sides: 14)
        b.block(0, -1.56, 1.48, 0.78, iZ, 0.48, granite * 1.06, taper: 0.88)
        b.block(0, -1.56, 1.34, 0.72, iZ + 0.44, 0.08, gold * 1.02)
        b.windowsSouth(0, -1.18, iZ + 0.08, 0.92, 0.30, cols: 3, rows: 1, glass: solar, glow: 1.04)
        b.gableRoof(0, -1.56, 1.46, 0.84, iZ + 0.52, 0.32, thatch * 1.04, gableColor: gold, alongX: true, ridgeTrim: gold)
        // Elevated Golden Sun Shrine & Solar Disc crowning the curved drum (z ≈ 1.68)
        b.drum(0, -1.96, iZ + 0.56, 0.54, 0.46, 0.38, paleRock * 1.06, sides: 12)
        b.dome(0, -1.96, iZ + 0.94, 0.48, 0.34, gold * 1.05, trim: gold * 1.15, pointed: 0.35, ribs: true, finial: true)
        if detail { markingCenterpiece?(heroStart..<b.vertices.count) }

        // NE Circular Moray Stepped Agricultural Terraces & Intihuatana Sundial
        b.floor(3.02, -1.94, 1.54, 1.88, 0.044, granite * 0.94)
        for ring in 0..<4 {
            let k = Float(ring)
            b.drum(3.02, -1.94, 0.046 + k * 0.06, 0.68 - k * 0.14, 0.64 - k * 0.14, 0.06,
                   ring.isMultiple(of: 2) ? terrace * 1.06 : paleRock, sides: 12)
        }
        b.block(3.02, -1.94, 0.14, 0.14, 0.286, 0.26, gold, taper: 0.65)

        // NW Precinct-compatible Qollqa Highland Granaries
        b.floor(-3.11, -2.56, 1.44, 1.18, 0.044, terrace * 0.90)
        for gx: Float in [-3.46, -3.11, -2.76] {
            b.drum(gx, -2.92, 0.046, 0.15, 0.13, 0.26, paleRock, sides: 8)
            b.drum(gx, -2.92, 0.306, 0.17, 0, 0.14, thatch, sides: 8, cap: false)
        }

        // SE & SW Kancha Stone Courtyard Compounds
        func kancha(_ x: Float, _ y: Float, _ w: Float, _ d: Float) {
            b.block(x, y, w, d, 0.044, 0.26, granite * 1.04, taper: 0.88)
            b.gableRoof(x, y, w * 0.96, d * 0.96, 0.304, 0.20, thatch, gableColor: paleRock, alongX: w >= d)
            if detail {
                b.windowsSouth(x, y + d * 0.46, 0.08, w * 0.56, 0.14, cols: 2, rows: 1, glass: solar, glow: 0.84)
            }
        }
        // Flanking Sacsayhuaman stepped green Andenes terraces & Intihuatana solar plaza
        for s: Float in [-1, 1] {
            for t in 0..<3 {
                let k = Float(t)
                b.block(s * (1.42 + k * 0.04), -1.86, 0.36 - k * 0.06, 2.12 - k * 0.16, 0.044 + k * 0.065, 0.065,
                        t.isMultiple(of: 2) ? granite * 1.06 : terrace * 1.08)
            }
        }
        kancha(-1.30, 1.46, 0.88, 0.48)
        kancha(-1.30, 2.56, 0.86, 0.46)
        kancha(-3.04, 1.38, 0.96, 0.48)
        kancha(-3.04, 2.66, 0.94, 0.48)
        // SW Solar Sundial Courtyard & Golden Brazier Obelisk
        b.floor(-3.04, 2.02, 0.92, 0.54, 0.048, paleRock * 1.04)
        b.drum(-3.04, 2.02, 0.050, 0.24, 0.18, 0.14, granite * 1.08, sides: 8)
        b.block(-3.04, 2.02, 0.14, 0.14, 0.19, 0.32, gold * 1.04, lamp: 0.72, taper: 0.68)
        kancha(1.30, 1.46, 0.88, 0.48)
        kancha(1.30, 2.56, 0.86, 0.46)
        kancha(3.04, 1.48, 0.96, 0.52)
        kancha(3.04, 2.52, 0.94, 0.50)

        for ly: Float in [-0.45, 0.98, 2.15, 3.05] {
            for s: Float in [-1, 1] {
                b.streetLantern(s * 0.46, ly, 0.046, granite, solar, lamp: 1.06)
            }
        }
        return b.vertices
    }
}

/// Bespoke Aztec Tenochtitlan Lake Island Capital (`style == 11`, `aztec`).
/// Hero landmarks: white-stuccoed Sacred Precinct crowned by the Templo Mayor Twin-Shrine Stepped Pyramid
/// (blue Tlaloc & crimson Huitzilopochtli summit shrines), sparkling Chinampa lake moat & stone causeway,
/// NE Mesoamerican Tlachtli Ballcourt & round Quetzalcoatl Wind Temple, NW Calmécac court (Precinct-compatible).
enum CapitalAztec {
    typealias V = SIMD3<Float>

    static func make(detail: Bool, markingCenterpiece: ((Range<Int>) -> Void)? = nil) -> [PalaceMesh.Vertex] {
        let b = CapitalBuilder(detail: detail, reserve: 46_000)

        let lime      = V(0.92, 0.89, 0.82)
        let tezontle  = V(0.68, 0.26, 0.21)
        let tlalocBlu = V(0.16, 0.46, 0.66)
        let obsidian  = V(0.24, 0.26, 0.29)
        let gold      = V(0.94, 0.75, 0.26)
        let lake      = V(0.15, 0.49, 0.53)
        let chinampa  = V(0.25, 0.48, 0.22)
        let torch     = V(0.98, 0.68, 0.24)

        b.layCapitalFoundation(ground: lime * 0.90, mainRoad: lime * 1.02, sideRoad: tezontle * 1.04, trim: obsidian * 1.10)
        // Sparkling Lake Texcoco outer moat & raised stone causeway
        for s: Float in [-1, 1] {
            b.floor(s * 2.18, 3.83, 3.44, 0.36, 0.014, lake)
            b.floor(s * 2.18, 3.83, 3.48, 0.40, 0.010, lime * 0.86)
        }
        b.floor(0, 3.82, 0.78, 0.46, 0.038, lime * 1.02)

        // Coatepantli Serpent-Wall Ramparts & Stepped Talud-Tablero Gates
        for sign: Float in [-1, 1] {
            for offset: Float in [-1, 1] {
                b.block(sign * 2.24, offset * 3.52, 3.50, 0.28, 0.02, 0.40, lime, taper: 0.90)
                b.block(sign * 2.24, offset * 3.52, 3.48, 0.26, 0.42, 0.06, tezontle)
                let near = 0.41 + offset * 0.28, far = offset * 3.52
                b.block(sign * 4.02, (near + far) * 0.5, 0.28, abs(far - near), 0.02, 0.40, lime, taper: 0.90)
                b.block(sign * 4.02, (near + far) * 0.5, 0.26, abs(far - near), 0.42, 0.06, tezontle)

                let cx = sign * 3.96, cy = offset * 3.46
                b.block(cx, cy, 0.58, 0.58, 0.02, 0.40, lime, taper: 0.82)
                b.block(cx, cy, 0.42, 0.42, 0.42, 0.24, tezontle, taper: 0.86)
                b.block(cx, cy, 0.34, 0.34, 0.66, 0.14, lime * 1.04)
                if detail {
                    b.drum(cx, cy, 0.80, 0.07, 0.02, 0.10, torch, sides: 6, lamp: 0.98)
                }
            }
            let gateY: Float = sign < 0 ? -3.59 : 3.52
            let depth: Float = sign < 0 ? 0.44 : 0.56
            b.archGate(0, gateY, 0.02, 1.50, depth, 0.82, 0.64, 0.58, lime * 0.98, trim: tezontle, facingY: true, pointed: false)
            b.block(0, gateY, 1.44, depth * 0.92, 0.84, 0.12, tezontle)
            b.block(0, gateY, 1.24, depth * 0.80, 0.96, 0.10, lime)
            for s: Float in [-1, 1] {
                b.drum(s * 0.56, gateY, 0.96, 0.08, 0.02, 0.14, torch, sides: 6, lamp: 1.02)
            }
            b.archGate(sign * 4.02, 0.41, 0.02, 1.08, 0.48, 0.68, 0.56, 0.50, lime, trim: tezontle, facingY: false, pointed: false)
        }

        // HERO CENTERPIECE: Sacred Precinct & Templo Mayor Twin-Shrine Stepped Pyramid (x=0, y=-1.88, z=0.22)
        b.floor(0, -1.78, 3.42, 2.82, 0.044, lime * 0.96)
        b.block(0, -1.88, 2.38, 1.96, 0.044, 0.176, lime * 1.02, taper: 0.94)
        let z0: Float = 0.220
        let heroStart = b.vertices.count
        // 5-tier stepped Mesoamerican Teocalli pyramid with twin parallel south staircases
        let pyTiers: [(w: Float, d: Float, h: Float)] = [
            (1.96, 1.62, 0.22), (1.66, 1.36, 0.21), (1.38, 1.12, 0.20), (1.12, 0.90, 0.19), (0.88, 0.72, 0.18)
        ]
        var curZ = z0
        for (i, t) in pyTiers.enumerated() {
            b.block(0, -1.90, t.w, t.d, curZ, t.h, i.isMultiple(of: 2) ? lime * 1.02 : lime * 0.94, taper: 0.88)
            b.block(0, -1.90, t.w * 0.92, t.d * 0.92, curZ + t.h - 0.03, 0.035, tezontle * 0.92)
            curZ += t.h
        }
        // Twin steep ceremonial south staircases flanked by white Alfarda balustrades
        for sx: Float in [-0.24, 0.24] {
            for s in 0..<8 {
                let k = Float(s)
                let sy = -1.52 + k * 0.068
                let sh = 0.96 - k * 0.115
                b.block(sx, sy, 0.28, 0.072, z0, max(0.08, sh), lime * 1.06)
            }
        }
        // Iconic Twin Summit Shrines: West Blue Tlaloc (Rain) & East Crimson Huitzilopochtli (Sun/War)
        b.block(-0.24, -1.94, 0.34, 0.42, curZ, 0.32, lime * 1.04)
        b.block(-0.24, -1.94, 0.38, 0.46, curZ + 0.32, 0.22, tlalocBlu * 1.06, taper: 0.86)
        b.block(-0.24, -1.72, 0.16, 0.03, curZ + 0.04, 0.20, torch, lamp: 1.05)

        b.block(0.24, -1.94, 0.34, 0.42, curZ, 0.32, lime * 1.04)
        b.block(0.24, -1.94, 0.38, 0.46, curZ + 0.32, 0.22, tezontle * 1.08, taper: 0.86)
        b.block(0.24, -1.72, 0.16, 0.03, curZ + 0.04, 0.20, torch, lamp: 1.05)
        if detail { markingCenterpiece?(heroStart..<b.vertices.count) }

        // NE Tlachtli Ballcourt & Round Quetzalcoatl Wind Temple
        b.floor(3.02, -1.94, 1.54, 1.88, 0.044, lime * 0.92)
        // Round tiered Ehecatl-Quetzalcoatl temple
        b.drum(3.02, -2.38, 0.046, 0.38, 0.34, 0.24, lime, sides: 12)
        b.drum(3.02, -2.38, 0.286, 0.26, 0.24, 0.22, tezontle, sides: 10)
        b.drum(3.02, -2.38, 0.506, 0.28, 0, 0.24, gold * 0.92, sides: 10, cap: false)
        // I-shaped Tlachtli ballcourt
        b.floor(3.02, -1.42, 0.96, 0.52, 0.050, obsidian * 1.25)
        for sy: Float in [-0.26, 0.26] {
            b.block(3.02, -1.42 + sy, 0.98, 0.14, 0.048, 0.16, lime * 1.04)
        }

        // NW Precinct-compatible Calmécac & Chinampa Floating Gardens
        b.floor(-3.11, -2.56, 1.44, 1.18, 0.044, lake)
        for cx: Float in [-3.42, -2.80] {
            b.floor(cx, -2.56, 0.48, 0.94, 0.052, chinampa)
            b.oakTree(cx, -2.32, 0.052, 0.36, chinampa * 1.15)
        }
        b.block(-3.11, -2.96, 1.12, 0.24, 0.052, 0.24, lime)

        // SE & SW Noble Tecpan Flat-Roofed Palaces & Chinampa Canals
        func tecpan(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ h: Float, accent: V) {
            b.block(x, y, w, d, 0.044, h, lime * 1.02)
            b.block(x, y, w + 0.04, d + 0.04, 0.044 + h, 0.06, accent)
            if detail {
                b.windowsSouth(x, y + d * 0.5, 0.08, w * 0.64, h * 0.54, cols: 3, rows: 1, glass: torch, glow: 0.86)
            }
        }
        // Flanking Coatepantli ceremonial brazier pylons & SW Eagle-Warrior Cuauhcalli Shrine + Chinampa Canals
        for s: Float in [-1, 1] {
            b.block(s * 1.44, -0.96, 0.24, 0.24, 0.044, 0.26, lime * 1.04, taper: 0.86)
            b.drum(s * 1.44, -0.96, 0.304, 0.09, 0.02, 0.12, torch, sides: 6, lamp: 1.04)
            b.floor(s * 1.30, 2.02, 1.08, 0.34, 0.046, lake)
            b.floor(s * 1.30, 2.02, 0.24, 0.40, 0.056, lime * 1.04)
        }
        tecpan(-1.30, 1.44, 0.86, 0.48, 0.28, accent: tezontle)
        tecpan(-1.30, 2.60, 0.84, 0.48, 0.26, accent: tlalocBlu)
        tecpan(-3.04, 1.36, 0.96, 0.48, 0.30, accent: tlalocBlu)
        tecpan(-3.04, 2.68, 0.92, 0.48, 0.28, accent: tezontle)
        // SW Cuauhcalli Eagle-Warrior Circular Stepped Temple
        b.drum(-3.04, 2.02, 0.046, 0.34, 0.28, 0.22, lime * 1.04, sides: 10)
        b.drum(-3.04, 2.02, 0.266, 0.22, 0.20, 0.22, tezontle * 1.06, sides: 10)
        b.drum(-3.04, 2.02, 0.486, 0.24, 0, 0.20, gold * 0.96, sides: 10, cap: false)
        tecpan(1.30, 1.44, 0.86, 0.48, 0.28, accent: tlalocBlu)
        tecpan(1.30, 2.60, 0.84, 0.48, 0.26, accent: tezontle)
        tecpan(3.04, 1.46, 0.96, 0.52, 0.30, accent: tezontle)
        tecpan(3.04, 2.54, 0.92, 0.50, 0.28, accent: tlalocBlu)
        b.floor(3.04, 2.00, 1.06, 0.30, 0.046, lake)
        b.oakTree(2.56, 2.00, 0.046, 0.38, chinampa * 1.12)

        for ly: Float in [-0.45, 0.98, 2.15, 3.05] {
            for s: Float in [-1, 1] {
                b.streetLantern(s * 0.46, ly, 0.046, tezontle, torch, lamp: 1.06)
            }
        }
        return b.vertices
    }
}
