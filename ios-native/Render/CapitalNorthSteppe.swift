import Foundation

/// Bespoke Nordic & Slavic Citadel Capital (`style == 7`, `norse` & `slavic`).
/// Hero landmarks: raised granite Ring-Fort terrace crowned by a multi-tier steep dragon-gable Stave Great Hall,
/// battered timber-and-stone palisade walls with shingled hoardings & twin round spire watchtowers,
/// NE gilded Slavic onion-dome Sobor chapel & runestone circle amid northern spruces,
/// NW Shipwright Drydock Hall (Precinct-compatible), Viking longhouses & roaring hearth braziers.
enum CapitalNordic {
    typealias V = SIMD3<Float>

    static func make(detail: Bool, markingCenterpiece: ((Range<Int>) -> Void)? = nil) -> [PalaceMesh.Vertex] {
        let b = CapitalBuilder(detail: detail, reserve: 46_000)

        let granite   = V(0.56, 0.58, 0.61)
        let darkPine  = V(0.30, 0.21, 0.15)
        let paleLog   = V(0.52, 0.39, 0.26)
        let shingle   = V(0.24, 0.28, 0.34)
        let redOchre  = V(0.66, 0.24, 0.18)
        let whitewash = V(0.88, 0.87, 0.84)
        let gold      = V(0.94, 0.77, 0.30)
        let frost     = V(0.74, 0.76, 0.78)
        let spruce    = V(0.14, 0.29, 0.20)
        let hearth    = V(0.98, 0.66, 0.22)

        // 1. Cobble-and-Timber Paved Ring-Fort Foundation
        b.layCapitalFoundation(ground: granite * 0.86, mainRoad: frost * 0.92, sideRoad: paleLog * 0.94, trim: darkPine * 1.15)

        // 2. Battered Granite Base + Palisade Timber Hoardings & 4 Steep-Spire Round Bastions
        for sign: Float in [-1, 1] {
            for offset: Float in [-1, 1] {
                b.block(sign * 2.24, offset * 3.52, 3.50, 0.30, 0.02, 0.24, granite, taper: 0.88)
                b.block(sign * 2.24, offset * 3.52, 3.48, 0.22, 0.26, 0.22, darkPine)
                b.gableRoof(sign * 2.24, offset * 3.52, 3.52, 0.28, 0.48, 0.08, shingle, gableColor: darkPine, alongX: true)

                let near = 0.41 + offset * 0.28, far = offset * 3.52
                let midY = (near + far) * 0.5, spanY = abs(far - near)
                b.block(sign * 4.02, midY, 0.30, spanY, 0.02, 0.24, granite, taper: 0.88)
                b.block(sign * 4.02, midY, 0.22, spanY, 0.26, 0.22, darkPine)
                b.gableRoof(sign * 4.02, midY, 0.28, spanY, 0.48, 0.08, shingle, gableColor: darkPine, alongX: false)

                // Round Stone-and-Timber Watchtower crowned with steep Nordic tent spire
                let cx = sign * 3.96, cy = offset * 3.46
                b.drum(cx, cy, 0.02, 0.35, 0.31, 0.46, granite * 1.04, sides: 10)
                b.drum(cx, cy, 0.48, 0.35, 0.35, 0.22, darkPine * 1.15, sides: 10)
                b.drum(cx, cy, 0.70, 0.37, 0, 0.52, shingle * 1.06, sides: 10, cap: false)
                b.drum(cx, cy, 1.21, 0.032, 0, 0.14, gold, sides: 6, cap: false)
                if detail {
                    b.block(cx, cy + offset * 0.34, 0.06, 0.02, 0.52, 0.10, hearth, lamp: 0.94)
                }
            }

            // North & South Fortified Stone-and-Timber Gatehouses (|x| <= 0.31, lintel z >= 0.57)
            let gateY: Float = sign < 0 ? -3.59 : 3.52
            let depth: Float = sign < 0 ? 0.44 : 0.56
            b.archGate(0, gateY, 0.02, 1.46, depth, 0.78, 0.64, 0.58, granite * 1.04, trim: darkPine, facingY: true, pointed: false)
            b.block(0, gateY, 1.30, depth * 0.90, 0.80, 0.22, paleLog)
            b.gableRoof(0, gateY, 1.44, depth + 0.20, 1.02, 0.28, shingle * 1.06, gableColor: redOchre, alongX: true, ridgeTrim: gold)
            for s: Float in [-1, 1] {
                b.drum(s * 0.58, gateY, 0.02, 0.20, 0.18, 0.84, granite, sides: 8)
                b.drum(s * 0.58, gateY, 0.86, 0.22, 0, 0.38, shingle, sides: 8, cap: false)
                if detail {
                    b.block(s * 0.58, gateY + sign * 0.20, 0.06, 0.02, 0.54, 0.12, hearth, lamp: 1.02)
                }
            }

            // East & West Palisade Gatehouses at (±4.02, 0.41)
            b.archGate(sign * 4.02, 0.41, 0.02, 1.08, 0.48, 0.68, 0.56, 0.50, granite, trim: darkPine, facingY: false, pointed: false)
            b.gableRoof(sign * 4.02, 0.41, 0.62, 1.16, 0.70, 0.24, shingle, gableColor: paleLog, alongX: false)
        }

        // 3. HERO CENTERPIECE: Elevated Thing Citadel Terrace & Multi-Tier Nordic Stave Great Hall (x=0, y=-1.86)
        b.floor(0, -1.78, 3.38, 2.78, 0.044, frost * 0.92)
        b.block(0, -1.86, 2.40, 1.98, 0.044, 0.176, granite * 1.06, taper: 0.92)
        b.floor(0, -1.86, 2.22, 1.82, 0.221, paleLog * 0.92)
        for step in 0..<4 {
            let k = Float(step)
            b.block(0, -0.82 + k * 0.085, 0.92, 0.09, 0.044, 0.176 - k * 0.040, granite * 1.12)
        }
        let nZ: Float = 0.220
        let heroStart = b.vertices.count
        // Procedural multi-tiered Nordic Stave Great Hall fallback (hot-swapped by sculpted nordic_hall.lgm)
        b.block(0, -1.88, 1.68, 1.24, nZ, 0.34, darkPine * 1.06)
        b.windowsSouth(0, -1.26, nZ + 0.07, 1.16, 0.20, cols: 4, rows: 1, glass: hearth, glow: 0.96)
        b.gableRoof(0, -1.88, 1.92, 1.44, nZ + 0.34, 0.36, shingle * 1.02, gableColor: redOchre, alongX: false, ridgeTrim: gold)
        // Second narrower clerestory stave tier
        b.block(0, -1.88, 1.08, 0.86, nZ + 0.64, 0.28, darkPine * 1.14)
        b.gableRoof(0, -1.88, 1.28, 1.04, nZ + 0.92, 0.36, shingle * 1.08, gableColor: paleLog, alongX: false, ridgeTrim: gold)
        // Central soaring lantern spire turret + twin flanking stone defense towers (peak z ≈ 1.90)
        b.block(0, -1.88, 0.42, 0.42, nZ + 1.12, 0.22, redOchre)
        b.drum(0, -1.88, nZ + 1.34, 0.24, 0, 0.26, shingle * 1.12, sides: 8, cap: false)
        b.drum(0, -1.88, nZ + 1.59, 0.025, 0, 0.09, gold * 1.12, sides: 6, cap: false)
        for s: Float in [-1, 1] {
            b.drum(s * 0.86, -1.88, nZ, 0.22, 0.20, 0.64, granite * 1.04, sides: 8)
            b.drum(s * 0.86, -1.88, nZ + 0.64, 0.24, 0, 0.36, shingle, sides: 8, cap: false)
        }
        if detail { markingCenterpiece?(heroStart..<b.vertices.count) }

        // 4. SECONDARY HERO: Gilded Slavic Onion-Dome Sobor Chapel & Runestone Ring (NE Ward, x=3.02, y=-1.94)
        b.floor(3.02, -1.94, 1.54, 1.88, 0.044, frost * 0.94)
        b.block(3.02, -2.02, 0.84, 0.84, 0.046, 0.46, whitewash)
        b.drum(3.02, -2.02, 0.506, 0.22, 0.21, 0.22, whitewash * 1.04, sides: 8)
        b.dome(3.02, -2.02, 0.726, 0.25, 0.32, gold * 1.02, trim: gold * 1.15, pointed: 0.58, ribs: true, finial: true)
        for sx: Float in [-0.30, 0.30] {
            for sy: Float in [-0.30, 0.30] {
                b.drum(3.02 + sx, -2.02 + sy, 0.506, 0.09, 0.085, 0.12, whitewash, sides: 6)
                b.dome(3.02 + sx, -2.02 + sy, 0.626, 0.105, 0.14, shingle * 1.15, trim: gold, pointed: 0.55, ribs: false, finial: true)
            }
        }
        // Standing Runestones & northern spruces
        for rx: Float in [-0.38, 0, 0.38] {
            b.block(3.02 + rx, -1.24, 0.08, 0.05, 0.046, 0.22, granite * 1.12, taper: 0.72)
        }
        b.cypressTree(2.42, -2.56, 0.046, 0.48, spruce)
        b.cypressTree(3.62, -2.54, 0.046, 0.46, spruce)
        b.cypressTree(2.42, -1.34, 0.046, 0.44, spruce)

        // 5. NW PRECINCT-COMPATIBLE SHIPWRIGHT HALL & TIMBER YARD (x=-3.11, y=-2.56)
        b.floor(-3.11, -2.56, 1.44, 1.18, 0.044, paleLog * 0.88)
        b.block(-3.11, -2.92, 1.18, 0.34, 0.046, 0.26, darkPine * 1.15)
        b.gableRoof(-3.11, -2.92, 1.30, 0.44, 0.306, 0.20, shingle, gableColor: redOchre, alongX: true)
        b.cypressTree(-2.54, -2.22, 0.046, 0.44, spruce)
        b.cypressTree(-3.64, -2.22, 0.046, 0.46, spruce)

        // 6. SE & SW STEEP-PITCHED VIKING LONGHOUSES & HEARTH SQUARE
        func longhouse(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ h: Float, painted: Bool) {
            b.block(x, y, w, d, 0.044, h, painted ? redOchre : darkPine * 1.18)
            if detail {
                b.windowsSouth(x, y + d * 0.5, 0.07, w * 0.68, h * 0.56, cols: 3, rows: 1, glass: hearth, glow: 0.90)
            }
            b.gableRoof(x, y, w + 0.10, d + 0.12, 0.044 + h, 0.24, shingle, gableColor: paleLog, alongX: w >= d, ridgeTrim: paleLog)
        }
        longhouse(-1.30, 1.44, 0.92, 0.46, 0.22, painted: true)
        longhouse(-1.30, 2.66, 0.90, 0.46, 0.22, painted: false)
        // Roaring circular Viking Thing Bonfire Hearth Plaza at (-1.30, 2.04) & (1.30, 2.04)
        for sx: Float in [-1.30, 1.30] {
            b.drum(sx, 2.04, 0.044, 0.34, 0.32, 0.05, granite * 1.06, sides: 10)
            b.drum(sx, 2.04, 0.094, 0.14, 0.06, 0.12, hearth, sides: 8, lamp: 1.06)
        }
        longhouse(-3.04, 1.36, 1.00, 0.46, 0.24, painted: false)
        longhouse(-3.04, 2.70, 0.96, 0.46, 0.22, painted: true)
        // Carved Viking Dragon-Prow Longship (Drakkar) on timber drydock stocks at (-3.04, 2.02)
        b.block(-3.04, 2.02, 0.92, 0.22, 0.048, 0.12, darkPine * 1.24, taper: 0.78)
        for s: Float in [-1, 1] {
            b.block(-3.04 + s * 0.48, 2.02, 0.08, 0.06, 0.12, 0.24, redOchre)
            b.drum(-3.04 + s * 0.48, 2.02, 0.36, 0.04, 0.01, 0.08, gold, sides: 6)
        }
        b.drum(-3.04, 2.02, 0.168, 0.024, 0.018, 0.44, paleLog, sides: 6)
        b.block(-3.04, 2.02, 0.34, 0.04, 0.34, 0.22, redOchre * 1.06)
        longhouse(1.30, 1.44, 0.92, 0.46, 0.22, painted: false)
        longhouse(1.30, 2.66, 0.90, 0.46, 0.22, painted: true)
        longhouse(3.04, 1.48, 1.00, 0.50, 0.24, painted: true)
        longhouse(3.04, 2.52, 0.96, 0.48, 0.22, painted: false)
        b.cypressTree(-2.46, 2.02, 0.046, 0.46, spruce)
        b.cypressTree(2.46, 2.00, 0.046, 0.46, spruce)
        b.cypressTree(3.58, 2.00, 0.046, 0.44, spruce)

        for ly: Float in [-0.45, 0.98, 2.15, 3.05] {
            for s: Float in [-1, 1] {
                b.streetLantern(s * 0.46, ly, 0.046, darkPine, hearth, lamp: 1.08)
            }
        }
        // Thing forecourt framing spruces & ceremonial iron fire-bowls flanking the grand steps
        for s: Float in [-1, 1] {
            b.cypressTree(s * 1.44, -0.62, 0.046, 0.46, spruce)
            b.drum(s * 0.76, -0.66, 0.046, 0.11, 0.10, 0.07, granite * 1.08, sides: 8)
            b.drum(s * 0.76, -0.66, 0.116, 0.075, 0.03, 0.09, hearth, sides: 6, lamp: 1.08)
        }
        return b.vertices
    }
}

/// Bespoke Mongol & Turkic Steppe Imperial Ordu Capital (`style == 8`, `mongol` & `turkic`).
/// Hero landmarks: raised octagonal marble imperial dais crowned by the Golden Ordu Grand Ger Palace,
/// rammed-earth ochre ramparts with turquoise tile ribbons & crimson horsetail Tug corner standards,
/// NE Silver Tree Fountain Pavilion & Horse Corral, NW Silk-Road Caravanserai (Precinct-compatible),
/// and concentric rings of ivory-felt imperial yurts (Gers) with warm brazier glow.
enum CapitalSteppe {
    typealias V = SIMD3<Float>

    static func make(detail: Bool, markingCenterpiece: ((Range<Int>) -> Void)? = nil) -> [PalaceMesh.Vertex] {
        let b = CapitalBuilder(detail: detail, reserve: 44_000)

        let rammed    = V(0.76, 0.65, 0.49)
        let felt      = V(0.94, 0.91, 0.84)
        let crimson   = V(0.74, 0.20, 0.17)
        let gold      = V(0.95, 0.77, 0.28)
        let turquoise = V(0.16, 0.56, 0.60)
        let timber    = V(0.42, 0.28, 0.18)
        let marble    = V(0.91, 0.88, 0.81)
        let steppe    = V(0.65, 0.59, 0.42)
        let brazier   = V(0.98, 0.70, 0.26)

        // 1. Packed Steppe Earth & Flagstone Khaganate Boulevard
        b.layCapitalFoundation(ground: steppe * 0.95, mainRoad: marble * 0.94, sideRoad: rammed * 1.04, trim: gold * 0.88)

        // 2. Rammed-Earth & Turquoise-Trimmed Curtain Walls, Octagonal Bastions & Tug Banner Standards
        for sign: Float in [-1, 1] {
            for offset: Float in [-1, 1] {
                b.block(sign * 2.24, offset * 3.52, 3.50, 0.28, 0.02, 0.40, rammed, taper: 0.90)
                b.block(sign * 2.24, offset * 3.52, 3.48, 0.26, 0.42, 0.04, turquoise)
                let near = 0.41 + offset * 0.28, far = offset * 3.52
                b.block(sign * 4.02, (near + far) * 0.5, 0.28, abs(far - near), 0.02, 0.40, rammed, taper: 0.90)
                b.block(sign * 4.02, (near + far) * 0.5, 0.26, abs(far - near), 0.42, 0.04, turquoise)

                // Octagonal Corner Watch-Bastion topped with gilded yurt canopy & crimson Tug banner
                let cx = sign * 3.96, cy = offset * 3.46
                b.drum(cx, cy, 0.02, 0.34, 0.30, 0.54, rammed * 1.05, sides: 8)
                b.drum(cx, cy, 0.56, 0.32, 0.32, 0.06, crimson, sides: 8)
                b.dome(cx, cy, 0.62, 0.26, 0.24, gold * 0.96, trim: gold * 1.12, pointed: 0.35, ribs: true, finial: true)
                if detail {
                    // Tall horsetail Tug standard beside bastion
                    b.drum(cx - sign * 0.20, cy - offset * 0.20, 0.56, 0.02, 0.015, 0.52, timber, sides: 5)
                    b.drum(cx - sign * 0.20, cy - offset * 0.20, 0.96, 0.08, 0.02, 0.14, crimson, sides: 6)
                }
            }

            // North & South Ceremonial Ordu Timber-and-Brick Arch Gates (|x| <= 0.31, lintel z >= 0.57)
            let gateY: Float = sign < 0 ? -3.59 : 3.52
            let depth: Float = sign < 0 ? 0.44 : 0.56
            b.archGate(0, gateY, 0.02, 1.48, depth, 0.76, 0.64, 0.58, rammed * 1.04, trim: gold, facingY: true, pointed: true)
            b.block(0, gateY, 1.42, depth * 0.92, 0.78, 0.14, crimson)
            b.hipRoof(0, gateY, 1.62, depth + 0.26, 0.92, 0.24, turquoise * 1.04, ridgeRatio: 0.55)
            b.drum(0, gateY, 1.16, 0.04, 0, 0.18, gold * 1.12, sides: 6, cap: false)
            if detail {
                for s: Float in [-1, 1] {
                    b.block(s * 0.46, gateY + sign * (depth * 0.46), 0.10, 0.02, 0.80, 0.10, brazier, lamp: 1.04)
                }
            }

            // East & West Ordu Gates at (±4.02, 0.41)
            b.archGate(sign * 4.02, 0.41, 0.02, 1.08, 0.48, 0.66, 0.56, 0.50, rammed, trim: turquoise, facingY: false, pointed: true)
            b.dome(sign * 4.02, 0.41, 0.68, 0.24, 0.22, gold * 0.95, trim: gold, pointed: 0.32, ribs: false, finial: true)
        }

        // 3. HERO CENTERPIECE: Octagonal Marble Imperial Dais & Golden Ordu Grand Ger Palace (x=0, y=-1.86)
        b.floor(0, -1.76, 3.44, 2.82, 0.044, rammed * 0.94)
        // Two-stepped octagonal khaganate dais (top at z = 0.220, radius ~ 1.24)
        b.drum(0, -1.86, 0.044, 1.38, 1.32, 0.096, marble * 0.96, sides: 8)
        b.drum(0, -1.86, 0.140, 1.24, 1.22, 0.080, marble * 1.04, sides: 8)
        for step in 0..<4 {
            let k = Float(step)
            b.block(0, -0.68 + k * 0.085, 0.92, 0.09, 0.044, 0.176 - k * 0.040, marble * 1.05)
        }
        let oZ: Float = 0.220
        let heroStart = b.vertices.count
        // Procedural Golden Ordu Grand Ger Palace fallback (hot-swapped by sculpted ordu_palace.lgm)
        b.drum(0, -1.88, oZ, 0.86, 0.84, 0.46, felt * 1.02, sides: 16)
        b.drum(0, -1.88, oZ + 0.36, 0.87, 0.87, 0.10, crimson, sides: 16)
        b.drum(0, -1.88, oZ + 0.46, 0.92, 0.86, 0.06, gold, sides: 16)
        b.dome(0, -1.88, oZ + 0.52, 0.86, 0.62, gold * 0.98, trim: gold * 1.15, pointed: 0.42, ribs: true, finial: false)
        // Gilded Toono crown cupola + glowing clerestory + Sulde trident finial (to z ≈ 1.88)
        b.drum(0, -1.88, oZ + 1.12, 0.26, 0.24, 0.14, brazier, sides: 12, lamp: 1.05)
        b.dome(0, -1.88, oZ + 1.26, 0.26, 0.22, turquoise * 1.08, trim: gold, pointed: 0.38, ribs: false, finial: true)
        // Ceremonial crimson draped portal facing south
        b.block(0, -1.04, 0.42, 0.18, oZ, 0.46, crimson)
        b.block(0, -0.96, 0.28, 0.04, oZ + 0.04, 0.34, brazier, lamp: 1.02)
        // Flanking imperial council yurts on the terrace wings
        for s: Float in [-1, 1] {
            b.drum(s * 0.96, -1.86, oZ, 0.30, 0.29, 0.24, felt, sides: 10)
            b.drum(s * 0.96, -1.86, oZ + 0.18, 0.31, 0.31, 0.05, turquoise, sides: 10)
            b.dome(s * 0.96, -1.86, oZ + 0.24, 0.31, 0.22, felt * 1.04, trim: gold, pointed: 0.25, ribs: true, finial: true)
        }
        if detail { markingCenterpiece?(heroStart..<b.vertices.count) }

        // 4. SECONDARY HERO: Karakorum Silver Tree Pavilion & Imperial Corral (NE Ward, x=3.02, y=-1.96)
        b.floor(3.02, -1.96, 1.54, 1.86, 0.044, marble * 0.92)
        b.drum(3.02, -2.02, 0.046, 0.48, 0.46, 0.10, marble, sides: 8)
        b.drum(3.02, -2.02, 0.146, 0.07, 0.04, 0.56, V(0.84, 0.87, 0.90), sides: 8)
        b.dome(3.02, -2.02, 0.54, 0.26, 0.22, V(0.88, 0.91, 0.94), trim: gold, pointed: 0.30, ribs: true, finial: true)
        // Flanking ornate silk tents around the Silver Tree court
        for sx: Float in [-0.46, 0.46] {
            b.drum(3.02 + sx, -1.36, 0.046, 0.24, 0.23, 0.22, crimson, sides: 8)
            b.dome(3.02 + sx, -1.36, 0.266, 0.25, 0.20, gold * 0.95, trim: gold, pointed: 0.30, ribs: false, finial: true)
        }

        // 5. NW PRECINCT-COMPATIBLE SILK-ROAD CARAVANSERAI YARD (x=-3.11, y=-2.56)
        b.floor(-3.11, -2.56, 1.44, 1.18, 0.044, rammed * 0.92)
        b.block(-3.11, -2.96, 1.22, 0.26, 0.046, 0.26, rammed * 1.06)
        b.block(-3.11, -2.96, 1.24, 0.28, 0.306, 0.04, turquoise)
        for s: Float in [-1, 1] {
            b.drum(-3.11 + s * 0.44, -2.36, 0.046, 0.22, 0.21, 0.18, felt, sides: 8)
            b.dome(-3.11 + s * 0.44, -2.36, 0.226, 0.23, 0.16, felt * 1.04, trim: crimson, pointed: 0.20, ribs: false, finial: false)
        }

        // 6. SE & SW IMPERIAL YURT (GER) QUARTERS & BRAZIER LANTERNS
        func yurt(_ x: Float, _ y: Float, _ r: Float, sash: V) {
            b.drum(x, y, 0.044, r, r * 0.98, r * 0.72, felt * 1.02, sides: 10)
            b.drum(x, y, 0.044 + r * 0.50, r * 1.02, r * 1.02, r * 0.16, sash, sides: 10)
            b.dome(x, y, 0.044 + r * 0.72, r * 1.03, r * 0.64, felt * 1.05, trim: gold, pointed: 0.22, ribs: false, finial: false)
            if detail {
                b.drum(x, y, 0.044 + r * 1.34, r * 0.16, r * 0.14, 0.04, brazier, sides: 6, lamp: 0.96)
            }
        }
        let gerSites: [(Float, Float, Float, V)] = [
            (-1.26, 1.44, 0.30, crimson), (-1.26, 2.26, 0.28, turquoise), (-1.26, 2.98, 0.26, gold),
            (-2.98, 1.46, 0.34, gold), (-2.98, 2.38, 0.30, crimson), (-3.52, 1.94, 0.25, turquoise),
            (1.26, 1.44, 0.30, turquoise), (1.26, 2.26, 0.28, crimson), (1.26, 2.98, 0.26, gold),
            (2.98, 1.46, 0.34, crimson), (2.98, 2.38, 0.30, gold), (3.52, 1.94, 0.25, turquoise)
        ]
        for (gx, gy, gr, sash) in gerSites {
            yurt(gx, gy, gr, sash: sash)
        }

        for ly: Float in [-0.45, 0.98, 2.15, 3.05] {
            for s: Float in [-1, 1] {
                b.streetLantern(s * 0.46, ly, 0.046, crimson, brazier, lamp: 1.08)
            }
        }
        return b.vertices
    }
}
