import Foundation

/// Bespoke Classical Greco-Roman Mediterranean Imperial Capital (`style == 6`).
/// Hero landmarks: Acropolis Elevated Marble Doric Colonnade Temple with triangular pediment,
/// curved multi-tier elliptical Roman Amphitheater / Colosseum, monumental multi-arch stone Aqueduct,
/// triple-bay Triumphal Arch South Gate, marbled Forum & Basilicas, terracotta Atrium Domus villas,
/// slender Mediterranean cypress avenues, and NW Tholos Rotunda Grove (Precinct-compatible).
enum CapitalClassical {
    typealias V = SIMD3<Float>

    static func make(detail: Bool, markingCenterpiece: ((Range<Int>) -> Void)? = nil) -> [PalaceMesh.Vertex] {
        let b = CapitalBuilder(detail: detail, reserve: 46_000)

        let marble     = V(0.93, 0.90, 0.84)
        let travertine = V(0.84, 0.78, 0.67)
        let stone      = V(0.73, 0.68, 0.59)
        let terracotta = V(0.73, 0.36, 0.23)
        let ochre      = V(0.85, 0.72, 0.50)
        let azure      = V(0.22, 0.42, 0.62)
        let bronze     = V(0.88, 0.68, 0.28)
        let arenaSand  = V(0.86, 0.76, 0.55)
        let water      = V(0.18, 0.50, 0.56)
        let cypress    = V(0.15, 0.32, 0.19)
        let olive      = V(0.35, 0.46, 0.26)
        let darkArch   = V(0.28, 0.25, 0.22)
        let torchGlow  = V(0.96, 0.72, 0.30)

        // 1. Travertine & Marble Paved Road Network (Four Gates aligned with PalaceMesh)
        b.layCapitalFoundation(ground: travertine * 0.90, mainRoad: marble * 0.96, sideRoad: travertine * 1.02, trim: stone * 0.94)

        // 2. Ashlar Curtain Walls, Roman Square Watchtowers (Terracotta Hips) & Triple Triumphal South Gate
        for sign: Float in [-1, 1] {
            for offset: Float in [-1, 1] {
                b.block(sign * 2.24, offset * 3.52, 3.50, 0.25, 0.02, 0.42, travertine)
                b.block(sign * 2.24, offset * 3.52, 3.50, 0.27, 0.43, 0.04, marble)
                let near = 0.41 + offset * 0.28, far = offset * 3.52
                b.block(sign * 4.02, (near + far) * 0.5, 0.25, abs(far - near), 0.02, 0.42, travertine)
                b.block(sign * 4.02, (near + far) * 0.5, 0.27, abs(far - near), 0.43, 0.04, marble)

                // Square Roman Corner Bastion Watchtower with terracotta hipped roof (within 5.83 radius)
                let cx = sign * 3.96, cy = offset * 3.46
                b.block(cx, cy, 0.54, 0.54, 0.02, 0.70, travertine * 1.04)
                b.block(cx, cy, 0.58, 0.58, 0.72, 0.05, marble)
                b.hipRoof(cx, cy, 0.62, 0.62, 0.77, 0.21, terracotta, ridgeRatio: 0.28)
                if detail {
                    for i in 0..<14 {
                        b.block(sign * (0.72 + Float(i) * 0.22), offset * 3.53, 0.12, 0.23, 0.47, 0.07, travertine)
                        b.block(sign * 4.02, near + (far - near) * (Float(i) + 0.5) / 14, 0.23, 0.12, 0.47, 0.07, travertine)
                    }
                }
            }

            // South Gate: Monumental Triple-Bay Triumphal Arch; North Gate: Roman Porta
            let gateY: Float = sign < 0 ? -3.59 : 3.52
            let depth: Float = sign < 0 ? 0.42 : 0.56
            b.archGate(0, gateY, 0.02, 1.48, depth, 0.84, 0.64, 0.58, marble * 0.98, trim: travertine, facingY: true, pointed: false)
            // Attic frieze & golden quadriga chariot statue atop South Triumphal Arch
            b.block(0, gateY, 1.54, depth * 1.04, 0.86, 0.12, marble)
            b.block(0, gateY, 1.46, depth * 0.96, 0.98, 0.10, travertine)
            if sign > 0 {
                // Flanking decorative side triumphal arch niches & engaged columns
                for side: Float in [-1, 1] {
                    b.block(side * 0.54, gateY + 0.29, 0.18, 0.04, 0.05, 0.42, darkArch)
                    b.drum(side * 0.39, gateY + 0.29, 0.02, 0.036, 0.034, 0.82, marble, sides: 6)
                    b.drum(side * 0.68, gateY + 0.29, 0.02, 0.036, 0.034, 0.82, marble, sides: 6)
                    b.block(side * 0.54, gateY + 0.30, 0.08, 0.03, 0.56, 0.12, torchGlow, lamp: 1.02)
                }
                // Golden triumphal quadriga silhouette crowning the attic
                b.block(0, gateY, 0.44, 0.22, 1.08, 0.14, bronze * 0.92)
                b.block(0, gateY + 0.04, 0.34, 0.14, 1.22, 0.14, bronze * 1.12, lamp: 0.42)
            }

            // East & West Roman Arch Gates at (±4.02, 0.41)
            b.archGate(sign * 4.02, 0.41, 0.02, 1.08, 0.48, 0.68, 0.56, 0.50, travertine * 1.02, trim: marble, facingY: false, pointed: false)
            b.hipRoof(sign * 4.02, 0.41, 0.56, 1.12, 0.70, 0.20, terracotta, ridgeRatio: 0.45)
        }

        // 3. HERO CENTERPIECE: Acropolis Elevated Marble Doric Temple (x=0, y=-1.86)
        b.floor(0, -1.76, 3.36, 2.74, 0.048, marble * 0.94)
        // Stepped marble Acropolis crepidoma podium (3 crisp rising tiers!)
        b.block(0, -1.90, 2.28, 1.88, 0.048, 0.12, travertine * 1.04)
        b.block(0, -1.90, 2.10, 1.70, 0.168, 0.11, marble * 0.96)
        b.block(0, -1.90, 1.94, 1.54, 0.278, 0.09, marble * 1.02)
        // Broad ceremonial south marble staircase descending to the Forum
        for step in 0..<5 {
            let k = Float(step)
            b.block(0, -1.04 + k * 0.09, 1.14, 0.095, 0.048, 0.30 - k * 0.056, marble * 1.04)
        }
        let temZ: Float = 0.368
        let heroStart = b.vertices.count
        // Inner Cella Sanctuary (warm glowing temple interior visible between columns!)
        b.block(0, -1.92, 1.08, 0.92, temZ, 0.66, travertine * 1.04)
        b.windowsSouth(0, -1.46, temZ + 0.08, 0.64, 0.44, cols: 3, rows: 1, glass: torchGlow, glow: 1.06)
        // Peripteral Marble Doric Colonnade (8 front/back columns + 5 flank columns per side!)
        let colCountX = detail ? 8 : 6
        let colCountY = detail ? 6 : 4
        let colH: Float = 0.72
        let colW: Float = 1.66, colD: Float = 1.24
        for i in 0..<colCountX {
            let cx = -colW * 0.5 + Float(i) * (colW / Float(colCountX - 1))
            for sy: Float in [-1, 1] {
                let cy = -1.90 + sy * (colD * 0.5)
                b.drum(cx, cy, temZ, 0.056, 0.046, colH, marble, sides: 8)
                b.block(cx, cy, 0.12, 0.12, temZ + colH - 0.03, 0.045, marble * 1.04)
            }
        }
        for j in 1..<(colCountY - 1) {
            let cy = -1.90 - colD * 0.5 + Float(j) * (colD / Float(colCountY - 1))
            for sx: Float in [-1, 1] {
                let cx = sx * (colW * 0.5)
                b.drum(cx, cy, temZ, 0.056, 0.046, colH, marble, sides: 8)
                b.block(cx, cy, 0.12, 0.12, temZ + colH - 0.03, 0.045, marble * 1.04)
            }
        }
        // Entablature: Architrave + Azure-sculpted Triglyph Frieze + Cornice
        let entZ = temZ + colH
        b.block(0, -1.90, colW + 0.18, colD + 0.18, entZ, 0.09, marble * 1.02)
        b.block(0, -1.90, colW + 0.14, colD + 0.14, entZ + 0.09, 0.08, azure)
        b.block(0, -1.90, colW + 0.24, colD + 0.24, entZ + 0.17, 0.06, marble * 1.05)
        // Iconic Classical Triangular Marble Pediment & Terracotta Roof!
        b.gableRoof(0, -1.90, colW + 0.26, colD + 0.26, entZ + 0.23, 0.34, terracotta * 1.04, gableColor: marble * 1.04, alongX: false, ridgeTrim: bronze)
        // Golden acroterion finial at south pediment apex & corner acroteria + bronze pediment frieze
        let pedY = -1.90 + (colD + 0.26) * 0.5
        b.drum(0, pedY, entZ + 0.56, 0.05, 0, 0.16, bronze * 1.12, sides: 6, cap: false)
        if detail {
            for s: Float in [-1, 1] {
                b.drum(s * (colW + 0.22) * 0.5, pedY, entZ + 0.23, 0.036, 0, 0.11, bronze, sides: 6, cap: false)
            }
            // Recessed sculptural tympanum relief panel in golden-ochre bronze
            b.tri(V(-0.62, pedY + 0.012, entZ + 0.26), V(0.62, pedY + 0.012, entZ + 0.26), V(0, pedY + 0.012, entZ + 0.49), azure * 0.92)
            b.block(0, pedY + 0.018, 0.36, 0.02, entZ + 0.28, 0.11, bronze * 1.06)
        }
        if detail { markingCenterpiece?(heroStart..<b.vertices.count) }
        // Two glowing bronze sacred tripod braziers flanking the temple steps
        for s: Float in [-1, 1] {
            b.drum(s * 0.68, -0.96, 0.048, 0.065, 0.08, 0.22, bronze * 0.85, sides: 6)
            b.drum(s * 0.68, -0.96, 0.268, 0.08, 0.02, 0.10, torchGlow, sides: 6, lamp: 1.08)
        }

        // 4. SECONDARY HERO: Curved Multi-Tier Roman Amphitheater / Colosseum (NE Ward, x=3.02, y=-1.82)
        do {
            let ax: Float = 3.02, ay: Float = -1.86, az: Float = 0.044
            let segs = detail ? 20 : 12
            let rxOut: Float = 0.78, ryOut: Float = 0.96
            let rxIn: Float = 0.40, ryIn: Float = 0.54
            let step = (2 * Float.pi) / Float(segs)
            // Sandy elliptical arena floor
            for i in 0..<segs {
                let a0 = Float(i) * step, a1 = Float(i + 1) * step
                b.tri(V(ax, ay, az + 0.015),
                      V(ax + cos(a0) * rxIn, ay + sin(a0) * ryIn, az + 0.015),
                      V(ax + cos(a1) * rxIn, ay + sin(a1) * ryIn, az + 0.015),
                      arenaSand, kind: 1)
            }
            // Three stacked exterior travertine rings + stepped interior cavea seating!
            let tiers = detail ? 3 : 2
            let tierH: Float = 0.26
            for tier in 0..<tiers {
                let z0 = az + Float(tier) * tierH
                let z1 = z0 + tierH
                let rScale: Float = 1.0 - Float(tier) * 0.02
                let innerR0 = 0.52 + Float(tier) * 0.13
                let innerR1 = innerR0 + 0.13
                for i in 0..<segs {
                    let a0 = Float(i) * step, a1 = Float(i + 1) * step
                    let mid = (a0 + a1) * 0.5
                    let sun = 0.84 - 0.18 * cos(mid - 0.72) - 0.10 * sin(mid - 0.72)
                    // Outer facade alternates warm travertine piers & recessed dark arcade bays
                    let isArch = detail && i.isMultiple(of: 2)
                    let wallCol = (isArch ? travertine * 0.74 : travertine * 1.06) * max(0.58, min(1.12, sun))
                    let lamp: Float = (tier == 1 && i % 4 == 0) ? 0.92 : 0
                    let o0 = V(ax + cos(a0) * rxOut * rScale, ay + sin(a0) * ryOut * rScale, z0)
                    let o1 = V(ax + cos(a1) * rxOut * rScale, ay + sin(a1) * ryOut * rScale, z0)
                    let o2 = V(ax + cos(a1) * rxOut * rScale, ay + sin(a1) * ryOut * rScale, z1)
                    let o3 = V(ax + cos(a0) * rxOut * rScale, ay + sin(a0) * ryOut * rScale, z1)
                    b.quad(o0, o1, o2, o3, wallCol, lamp: lamp)
                    // Sculpted engaged travertine pilasters & dark recessed arch niches on outer facade
                    if detail {
                        let px = ax + cos(a0) * (rxOut * rScale + 0.018)
                        let py = ay + sin(a0) * (ryOut * rScale + 0.018)
                        b.block(px, py, 0.042, 0.042, z0, tierH, marble * max(0.65, min(1.08, sun)))
                        let nx0 = ax + cos(a0 + step * 0.20) * (rxOut * rScale + 0.008)
                        let ny0 = ay + sin(a0 + step * 0.20) * (ryOut * rScale + 0.008)
                        let nx1 = ax + cos(a1 - step * 0.20) * (rxOut * rScale + 0.008)
                        let ny1 = ay + sin(a1 - step * 0.20) * (ryOut * rScale + 0.008)
                        let archTop = z0 + tierH * 0.72
                        b.quad(V(nx0, ny0, z0 + 0.03), V(nx1, ny1, z0 + 0.03), V(nx1, ny1, archTop), V(nx0, ny0, archTop), darkArch, lamp: (tier == 1 && i % 3 == 0) ? 0.88 : 0)
                    }
                    // Interior stepped seating (cavea) sloping down toward arena
                    let i0 = V(ax + cos(a0) * rxOut * innerR0, ay + sin(a0) * ryOut * innerR0, z0)
                    let i1 = V(ax + cos(a1) * rxOut * innerR0, ay + sin(a1) * ryOut * innerR0, z0)
                    let i2 = V(ax + cos(a1) * rxOut * innerR1, ay + sin(a1) * ryOut * innerR1, z1)
                    let i3 = V(ax + cos(a0) * rxOut * innerR1, ay + sin(a0) * ryOut * innerR1, z1)
                    b.quad(i1, i0, i3, i2, marble * (0.86 + Float(tier) * 0.05))
                    // Top cornice rim on highest tier
                    if tier == tiers - 1 {
                        b.quad(o3, o2, i2, i3, marble * 1.05)
                    }
                }
            }
        }

        // 5. THIRD HERO: Monumental Multi-Arch Stone Aqueduct (Eastern Ward, x=3.12, y=1.08...2.92)
        do {
            let aqX: Float = 3.12
            let spanCount = detail ? 6 : 4
            let yStart: Float = 0.96, yEnd: Float = 3.10
            let bayLen = (yEnd - yStart) / Float(spanCount)
            for i in 0...spanCount {
                let py = yStart + Float(i) * bayLen
                b.block(aqX, py, 0.24, 0.13, 0.042, 0.72, travertine * 1.02)
                if detail {
                    // Stepped pier pedestal & capital collar
                    b.block(aqX, py, 0.28, 0.17, 0.042, 0.10, stone * 1.04)
                    b.block(aqX, py, 0.27, 0.16, 0.68, 0.04, marble)
                }
                // True 3D semicircular stone arch spandrels between adjacent piers!
                if i < spanCount {
                    let y0 = py + 0.065, y1 = py + bayLen - 0.065
                    let yc = (y0 + y1) * 0.5, r = (y1 - y0) * 0.5
                    let springZ: Float = 0.54, topZ: Float = 0.72
                    let archSegs = detail ? 6 : 4
                    for s: Float in [-1, 1] {
                        let fx = aqX + s * 0.115
                        for k in 0..<archSegs {
                            let t0 = Float(k) / Float(archSegs), t1 = Float(k + 1) / Float(archSegs)
                            let a0 = Float.pi * (1 - t0), a1 = Float.pi * (1 - t1)
                            let ay0 = yc + cos(a0) * r, az0 = springZ + sin(a0) * min(r, topZ - springZ - 0.01)
                            let ay1 = yc + cos(a1) * r, az1 = springZ + sin(a1) * min(r, topZ - springZ - 0.01)
                            let col = s > 0 ? travertine * 0.70 : travertine * 0.96
                            b.quad(V(fx, ay0, az0), V(fx, ay1, az1), V(fx, ay1, topZ), V(fx, ay0, topZ), col)
                        }
                    }
                }
            }
            // Upper arcade beam & gleaming water channel on top of aqueduct!
            let midY = (yStart + yEnd) * 0.5
            b.block(aqX, midY, 0.26, yEnd - yStart + 0.14, 0.72, 0.12, marble)
            b.floor(aqX, midY, 0.12, yEnd - yStart + 0.08, 0.845, water * 1.12, lamp: 0.25)
            // Aqueduct terminal nymphaeum fountain basin at south plaza
            b.fountain(aqX - 0.34, 1.32, 0.042, 0.18, marble, water, lamp: 0.42)
            // Cypress grove lining the aqueduct
            for i in 0..<4 {
                b.cypressTree(aqX + 0.36, 1.15 + Float(i) * 0.56, 0.042, 0.48)
                b.cypressTree(aqX - 0.38, 1.68 + Float(i) * 0.42, 0.042, 0.44)
            }
        }

        // 6. NW PRECINCT-COMPATIBLE CIRCULAR THOLOS ROTUNDA & OLIVE GROVE (x=-3.11, y=-2.56)
        b.floor(-3.11, -2.56, 1.44, 1.16, 0.044, travertine * 0.96)
        b.floor(-3.11, -2.56, 1.24, 0.96, 0.050, olive * 0.90)
        b.drum(-3.11, -2.56, 0.050, 0.38, 0.36, 0.12, marble, sides: 10)
        b.drum(-3.11, -2.56, 0.170, 0.22, 0.22, 0.34, travertine, sides: 10, lamp: 0.55)
        for i in 0..<8 {
            let a = Float(i) * Float.pi * 0.25
            b.drum(-3.11 + cos(a) * 0.31, -2.56 + sin(a) * 0.31, 0.170, 0.032, 0.028, 0.36, marble, sides: 6)
        }
        b.drum(-3.11, -2.56, 0.530, 0.38, 0, 0.22, terracotta, sides: 10, cap: false)
        b.cypressTree(-2.58, -2.20, 0.050, 0.44)
        b.cypressTree(-3.62, -2.20, 0.050, 0.42)
        b.cypressTree(-3.62, -2.92, 0.050, 0.46)

        // 7. GRAND FORUM PLAZA, BASILICAS & ROMAN ATRIUM DOMUS VILLAS
        b.floor(0, 0.41, 1.26, 0.98, 0.040, marble * 0.98)
        b.fountain(0, 0.41, 0.040, 0.22, marble, water, lamp: 0.46)

        // Two Civic Basilicas flanking the southern Forum avenue (±1.28, 1.46)
        for s: Float in [-1, 1] {
            let bx = s * 1.28, by: Float = 1.46
            b.floor(bx, by, 1.46, 1.18, 0.042, marble * 0.94)
            b.block(bx, by - 0.16, 1.22, 0.56, 0.042, 0.38, travertine * 1.04)
            b.hipRoof(bx, by - 0.16, 1.28, 0.62, 0.422, 0.20, terracotta, ridgeRatio: 0.62)
            // Front civic portico columns
            for c in 0..<5 {
                let cx = bx - 0.48 + Float(c) * 0.24
                b.drum(cx, by + 0.18, 0.042, 0.034, 0.030, 0.34, marble, sides: 6)
            }
            b.block(bx, by + 0.18, 1.12, 0.12, 0.382, 0.06, marble)
            b.windowsSouth(bx, by + 0.12, 0.10, 0.96, 0.24, cols: 4, rows: 1, glass: torchGlow, glow: 0.92)
            // Small terracotta courtyard pavilion & cypresses
            b.cypressTree(bx - 0.48, by + 0.40, 0.042, 0.38)
            b.cypressTree(bx + 0.48, by + 0.40, 0.042, 0.40)
        }

        // Roman Atrium Domus Villa Clusters (central impluvium pools surrounded by terracotta wings!)
        func domusWard(_ cx: Float, _ cy: Float, seed: Int) {
            b.floor(cx, cy, 1.46, 1.14, 0.041, travertine * 0.94)
            let roofs = [terracotta, terracotta * 0.88, V(0.76, 0.44, 0.26)]
            let walls = [marble * 0.96, travertine * 1.04, ochre * 1.02]
            // Two peristyle villas per block
            for side: Float in [-1, 1] {
                let vx = cx + side * 0.36
                let wallC = walls[(seed + (side > 0 ? 1 : 0)) % walls.count]
                let roofC = roofs[(seed + (side > 0 ? 2 : 0)) % roofs.count]
                let vh: Float = 0.22 + Float((seed + (side > 0 ? 1 : 2)) % 3) * 0.05
                // Courtyard & turquoise impluvium reflecting pool
                b.floor(vx, cy, 0.56, 0.84, 0.044, marble * 0.92)
                b.floor(vx, cy, 0.20, 0.26, 0.048, water)
                if detail {
                    // Four corner marble peristyle columns framing the impluvium
                    for cx0: Float in [-0.15, 0.15] {
                        for cy0: Float in [-0.15, 0.15] {
                            b.drum(vx + cx0, cy + cy0, 0.046, 0.020, 0.018, 0.19, marble, sides: 5)
                        }
                    }
                }
                // North & South tiled villa wings
                b.block(vx, cy - 0.32, 0.62, 0.26, 0.044, vh, wallC)
                b.hipRoof(vx, cy - 0.32, 0.66, 0.30, 0.044 + vh, 0.13, roofC, ridgeRatio: 0.55)
                b.block(vx, cy + 0.32, 0.62, 0.24, 0.044, vh * 0.90, wallC)
                b.hipRoof(vx, cy + 0.32, 0.66, 0.28, 0.044 + vh * 0.90, 0.12, roofC, ridgeRatio: 0.55)
                b.windowsSouth(vx, cy + 0.44, 0.08, 0.44, vh * 0.65, cols: 3, rows: 1, glass: torchGlow, glow: 0.86)
            }
            b.cypressTree(cx, cy, 0.044, 0.42)
        }

        domusWard(-3.11, -0.82, seed: 1)
        domusWard(-3.11, 1.46, seed: 2)
        domusWard(-1.28, 2.70, seed: 3)
        domusWard(-3.11, 2.70, seed: 4)
        domusWard(1.28, 2.70, seed: 5)

        // 8. Avenue Cypress Colonade & Bronze Street Braziers
        for sign: Float in [-1, 1] {
            for i in 0..<6 {
                b.streetLantern(sign * 0.36, 0.92 + Float(i) * 0.42, 0.036, marble, torchGlow, lamp: 1.06)
            }
            for i in 0..<4 {
                b.cypressTree(sign * 0.46, 0.98 + Float(i) * 0.64, 0.036, 0.42 + Float(i % 2) * 0.06, cypress)
            }
        }
        return b.vertices
    }
}
