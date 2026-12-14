import Foundation

/// Shared high-craft 3D procedural geometry builder for bespoke civilization capitals.
/// Local coordinate convention matches `PalaceMesh`:
/// +X east, +Y south (main south gate at `(0, 3.52)`), +Z height above ground.
/// Footprint stays strictly within `|x|, |y| <= 4.5`, `0 <= z < 1.98`, `radius < 5.83`,
/// with zero degenerate triangles so depth, weather, precinct cuts and probes stay exact.
final class CapitalBuilder {
    typealias V = SIMD3<Float>
    typealias Vertex = PalaceMesh.Vertex

    let detail: Bool
    private(set) var vertices = [Vertex]()

    init(detail: Bool, reserve: Int = 36_000) {
        self.detail = detail
        vertices.reserveCapacity(detail ? reserve : reserve / 3)
    }

    // MARK: - Core Non-Degenerate Primitives

    func tri(_ a: V, _ b: V, _ c: V, _ color: V, lamp: Float = 0, kind: Float = 0) {
        let u = b - a, v = c - a
        let cr = V(u.y * v.z - u.z * v.y, u.z * v.x - u.x * v.z, u.x * v.y - u.y * v.x)
        if abs(cr.x) + abs(cr.y) + abs(cr.z) < 1e-7 { return }
        let paint = SIMD4<Float>(color, kind)
        vertices.append(Vertex(site: SIMD4(a, lamp), paint: paint))
        vertices.append(Vertex(site: SIMD4(b, lamp), paint: paint))
        vertices.append(Vertex(site: SIMD4(c, lamp), paint: paint))
    }

    func quad(_ a: V, _ b: V, _ c: V, _ d: V, _ color: V, lamp: Float = 0, kind: Float = 0) {
        tri(a, b, c, color, lamp: lamp, kind: kind)
        tri(a, c, d, color, lamp: lamp, kind: kind)
    }

    func floor(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ z: Float, _ color: V, lamp: Float = 0) {
        let l = x - w * 0.5, r = x + w * 0.5, n = y - d * 0.5, s = y + d * 0.5
        quad(V(l, n, z), V(r, n, z), V(r, s, z), V(l, s, z), color, lamp: lamp, kind: 1)
    }

    func block(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ z: Float, _ h: Float,
               _ color: V, lamp: Float = 0, taper: Float = 1) {
        guard w > 1e-4, d > 1e-4, h > 1e-4 else { return }
        let a = w * 0.5, b = d * 0.5, ta = a * taper, tb = b * taper, t = z + h
        let n0 = V(x - a, y - b, z), n1 = V(x + a, y - b, z)
        let s1 = V(x + a, y + b, z), s0 = V(x - a, y + b, z)
        let tn0 = V(x - ta, y - tb, t), tn1 = V(x + ta, y - tb, t)
        let ts1 = V(x + ta, y + tb, t), ts0 = V(x - ta, y + tb, t)
        quad(n0, n1, tn1, tn0, color * 0.96, lamp: lamp) // north
        quad(s0, n0, tn0, ts0, color * 0.87, lamp: lamp) // west
        quad(s1, s0, ts0, ts1, color * 0.72, lamp: lamp) // south
        quad(n1, s1, ts1, tn1, color * 0.58, lamp: lamp) // east
        if taper > 0.02 {
            quad(tn0, tn1, ts1, ts0, color * 1.03, lamp: lamp) // top
        }
    }

    /// Extruded cylinder, frustum, or cone with NW directional light shading.
    func drum(_ x: Float, _ y: Float, _ z: Float, _ rBot: Float, _ rTop: Float, _ h: Float,
              _ color: V, sides: Int = 10, cap: Bool = true, lamp: Float = 0, phase: Float = 0) {
        let n = detail ? sides : max(6, sides * 2 / 3)
        guard h > 1e-4, max(rBot, rTop) > 1e-4 else { return }
        let step = (2 * Float.pi) / Float(n)
        func pt(_ i: Int, _ r: Float, _ zz: Float) -> V {
            let a = phase + Float(i % n) * step
            return V(x + cos(a) * r, y + sin(a) * r, zz)
        }
        let apex = V(x, y, z + h)
        for i in 0..<n {
            let midAngle = phase + (Float(i) + 0.5) * step
            let sun = 0.80 - 0.16 * cos(midAngle - 0.72) - 0.12 * sin(midAngle - 0.72)
            let shade = color * max(0.54, min(1.12, sun))
            let a = pt(i, rBot, z), b = pt(i + 1, rBot, z)
            if rTop <= 0.002 {
                tri(a, b, apex, shade, lamp: lamp)
            } else {
                let c = pt(i + 1, rTop, z + h), d = pt(i, rTop, z + h)
                quad(a, b, c, d, shade, lamp: lamp)
                if cap {
                    tri(d, c, apex, color * 1.04, lamp: lamp)
                }
            }
        }
    }

    /// Sculpted multi-ring dome with optional raised meridian ribs & gilded finial spire.
    func dome(_ x: Float, _ y: Float, _ z: Float, _ radius: Float, _ height: Float,
              _ color: V, trim: V? = nil, pointed: Float = 0.25, ribs: Bool = true, finial: Bool = true) {
        let rings = detail ? 5 : 3
        let sides = detail ? 14 : 8
        let step = (2 * Float.pi) / Float(sides)
        func profile(_ t: Float) -> (r: Float, h: Float) {
            let ang = t * Float.pi * 0.5
            let bulge = sin(ang) * (1 + pointed * 0.18 * (1 - t))
            let r = radius * max(0, cos(ang) * (1 + pointed * 0.16 * sin(t * Float.pi)))
            let lift = height * (bulge * (1 - pointed * 0.22) + t * t * pointed * 0.22)
            return (r, lift)
        }
        for k in 0..<rings {
            let t0 = Float(k) / Float(rings), t1 = Float(k + 1) / Float(rings)
            let p0 = profile(t0), p1 = profile(t1)
            let z0 = z + p0.h, z1 = z + p1.h
            let ringLift = 0.94 + t0 * 0.16
            for i in 0..<sides {
                let a0 = Float(i) * step, a1 = Float(i + 1) * step
                let mid = (a0 + a1) * 0.5
                let ribTone: Float = (ribs && detail && i.isMultiple(of: 2)) ? 1.07 : 0.96
                let sun = (0.82 - 0.18 * cos(mid - 0.72) - 0.10 * sin(mid - 0.72)) * ringLift * ribTone
                let shade = color * max(0.55, min(1.18, sun))
                let v0 = V(x + cos(a0) * p0.r, y + sin(a0) * p0.r, z0)
                let v1 = V(x + cos(a1) * p0.r, y + sin(a1) * p0.r, z0)
                if k == rings - 1 {
                    tri(v0, v1, V(x, y, z + height), shade)
                } else {
                    let v2 = V(x + cos(a1) * p1.r, y + sin(a1) * p1.r, z1)
                    let v3 = V(x + cos(a0) * p1.r, y + sin(a0) * p1.r, z1)
                    quad(v0, v1, v2, v3, shade)
                }
            }
        }
        if finial {
            let gold = trim ?? V(0.92, 0.73, 0.30)
            let base = z + height - 0.01
            drum(x, y, base, radius * 0.10, radius * 0.03, radius * 0.26, gold, sides: 6, cap: false)
            drum(x, y, base + radius * 0.14, radius * 0.075, 0, radius * 0.12, gold * 1.1, sides: 6, cap: false)
        }
    }

    /// Steep pitched gable roof (runs along X when `alongX == true`, else along Y).
    func gableRoof(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ z: Float, _ h: Float,
                   _ roofColor: V, gableColor: V, alongX: Bool = true, ridgeTrim: V? = nil) {
        let hw = w * 0.5, hd = d * 0.5, top = z + h
        if alongX {
            let lR = V(x - hw, y, top), rR = V(x + hw, y, top)
            let nw = V(x - hw, y - hd, z), ne = V(x + hw, y - hd, z)
            let se = V(x + hw, y + hd, z), sw = V(x - hw, y + hd, z)
            quad(nw, ne, rR, lR, roofColor * 1.09)
            quad(se, sw, lR, rR, roofColor * 0.76)
            tri(sw, nw, lR, gableColor * 0.88)
            tri(ne, se, rR, gableColor * 0.62)
            if let trim = ridgeTrim, detail {
                block(x, y, w + 0.03, 0.032, top - 0.01, 0.036, trim)
            }
        } else {
            let nR = V(x, y - hd, top), sR = V(x, y + hd, top)
            let nw = V(x - hw, y - hd, z), ne = V(x + hw, y - hd, z)
            let se = V(x + hw, y + hd, z), sw = V(x - hw, y + hd, z)
            quad(sw, nw, nR, sR, roofColor * 1.02)
            quad(ne, se, sR, nR, roofColor * 0.68)
            tri(nw, ne, nR, gableColor * 0.96)
            tri(se, sw, sR, gableColor * 0.74)
            if let trim = ridgeTrim, detail {
                block(x, y, 0.032, d + 0.03, top - 0.01, 0.036, trim)
            }
        }
    }

    /// Low Mediterranean hipped roof for classical villas & towers.
    func hipRoof(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ z: Float, _ h: Float,
                 _ color: V, ridgeRatio: Float = 0.55) {
        let hw = w * 0.5, hd = d * 0.5, top = z + h
        let nw = V(x - hw, y - hd, z), ne = V(x + hw, y - hd, z)
        let se = V(x + hw, y + hd, z), sw = V(x - hw, y + hd, z)
        if w >= d {
            let r = hw * ridgeRatio
            let lR = V(x - r, y, top), rR = V(x + r, y, top)
            quad(nw, ne, rR, lR, color * 1.10)
            quad(se, sw, lR, rR, color * 0.78)
            tri(sw, nw, lR, color * 0.90)
            tri(ne, se, rR, color * 0.65)
        } else {
            let r = hd * ridgeRatio
            let nR = V(x, y - r, top), sR = V(x, y + r, top)
            quad(sw, nw, nR, sR, color * 1.00)
            quad(ne, se, sR, nR, color * 0.68)
            tri(nw, ne, nR, color * 1.06)
            tri(se, sw, sR, color * 0.76)
        }
    }

    /// Multi-pane lit windows along south (`+Y`), north (`-Y`), east (`+X`), or west (`-X`) walls.
    func windowsSouth(_ x: Float, _ yWall: Float, _ zBase: Float, _ spanW: Float, _ h: Float,
                      cols: Int, rows: Int = 1, glass: V, glow: Float = 0.88, north: Bool = false) {
        let cCount = detail ? cols : max(1, cols / 2)
        let rCount = detail ? rows : 1
        let y = yWall + (north ? -0.008 : 0.008)
        let cellW = spanW / Float(cCount)
        let cellH = h / Float(rCount)
        for r in 0..<rCount {
            let zb = zBase + (Float(r) + 0.22) * cellH
            let zt = zb + cellH * 0.52
            for c in 0..<cCount {
                let l = x - spanW * 0.5 + (Float(c) + 0.20) * cellW
                let ri = l + cellW * 0.60
                let lit: Float = ((c + r * 2) % 3 == 0) ? glow : glow * 0.28
                if north {
                    quad(V(ri, y, zb), V(l, y, zb), V(l, y, zt), V(ri, y, zt), glass, lamp: lit)
                } else {
                    quad(V(l, y, zb), V(ri, y, zb), V(ri, y, zt), V(l, y, zt), glass, lamp: lit)
                }
            }
        }
    }

    /// Radial glowing Gothic stained-glass rose window facing south (`+Y`).
    func roseWindow(_ x: Float, _ y: Float, _ zCenter: Float, _ radius: Float,
                    frame: V, glass: V, lamp: Float = 1.08) {
        let segs = detail ? 12 : 8
        let step = (2 * Float.pi) / Float(segs)
        let center = V(x, y + 0.016, zCenter)
        for i in 0..<segs {
            let a0 = Float(i) * step, a1 = Float(i + 1) * step
            let p0 = V(x + cos(a0) * radius * 0.78, y + 0.014, zCenter + sin(a0) * radius * 0.78)
            let p1 = V(x + cos(a1) * radius * 0.78, y + 0.014, zCenter + sin(a1) * radius * 0.78)
            let o0 = V(x + cos(a0) * radius, y + 0.010, zCenter + sin(a0) * radius)
            let o1 = V(x + cos(a1) * radius, y + 0.010, zCenter + sin(a1) * radius)
            let petalColor = i.isMultiple(of: 2) ? glass : V(min(1, glass.x + 0.18), glass.y * 0.85, min(1, glass.z + 0.15))
            tri(center, p0, p1, petalColor, lamp: lamp)
            quad(p0, o0, o1, p1, frame * 0.82)
        }
    }

    /// Gothic flying buttress rib connecting an outer stone pier to an upper nave wall.
    func flyingButtress(_ xPier: Float, _ xWall: Float, _ y: Float, _ zBase: Float, _ hPier: Float, _ zJoin: Float, _ stone: V) {
        block(xPier, y, 0.095, 0.095, zBase, hPier, stone)
        drum(xPier, y, zBase + hPier, 0.052, 0, 0.14, stone * 1.08, sides: 4, cap: false)
        // Upper and lower arched stone flyers
        let thick: Float = 0.042
        let midX = (xPier + xWall) * 0.5
        let midZ = (zBase + hPier * 0.78 + zJoin) * 0.5 + 0.055
        let p0 = V(xPier, y, zBase + hPier * 0.78), p1 = V(midX, y, midZ), p2 = V(xWall, y, zJoin)
        func flyer(_ a: V, _ b: V) {
            let dy = V(0, thick * 0.5, 0), dz = V(0, 0, thick)
            quad(a - dy, b - dy, b - dy + dz, a - dy + dz, stone * 0.92)
            quad(b + dy, a + dy, a + dy + dz, b + dy + dz, stone * 0.72)
            quad(a - dy + dz, b - dy + dz, b + dy + dz, a + dy + dz, stone * 1.05)
        }
        flyer(p0, p1)
        flyer(p1, p2)
    }

    /// True open 3D arched gateway (aligned along X facing ±Y when `facingY == true`, else aligned along Y facing ±X).
    func archGate(_ x: Float, _ y: Float, _ z: Float, _ totalW: Float, _ depth: Float, _ totalH: Float,
                  _ clearW: Float, _ clearH: Float, _ stone: V, trim: V, facingY: Bool = true, pointed: Bool = false) {
        let pierW = max(0.10, (totalW - clearW) * 0.5)
        let offset = (clearW + pierW) * 0.5
        let topH = max(0.10, totalH - clearH)
        if facingY {
            block(x - offset, y, pierW, depth, z, clearH, stone)
            block(x + offset, y, pierW, depth, z, clearH, stone)
            block(x, y, totalW, depth, z + clearH, topH, stone)
            // Ornamental recessed arch voussoir fascia springing cleanly above army head-height
            let segs = detail ? 6 : 4
            let halfC = clearW * 0.5
            let archRise = min(clearH * 0.22, halfC * (pointed ? 0.50 : 0.42))
            let springZ = z + clearH - archRise
            for s: Float in [-1, 1] {
                let fy = y + s * (depth * 0.5 + 0.008)
                for i in 0..<segs {
                    let t0 = Float(i) / Float(segs), t1 = Float(i + 1) / Float(segs)
                    let a0 = Float.pi * (1 - t0), a1 = Float.pi * (1 - t1)
                    let x0 = x + cos(a0) * halfC, x1 = x + cos(a1) * halfC
                    let z0 = springZ + sin(a0) * archRise + (pointed ? (1 - abs(t0 * 2 - 1)) * archRise * 0.24 : 0)
                    let z1 = springZ + sin(a1) * archRise + (pointed ? (1 - abs(t1 * 2 - 1)) * archRise * 0.24 : 0)
                    let spandrelZ = z + clearH + 0.02
                    if s > 0 {
                        quad(V(x0, fy, z0), V(x1, fy, z1), V(x1, fy, spandrelZ), V(x0, fy, spandrelZ), trim * 0.85)
                    } else {
                        quad(V(x1, fy, z1), V(x0, fy, z0), V(x0, fy, spandrelZ), V(x1, fy, spandrelZ), trim * 0.96)
                    }
                }
            }
        } else {
            block(x, y - offset, depth, pierW, z, clearH, stone)
            block(x, y + offset, depth, pierW, z, clearH, stone)
            block(x, y, depth, totalW, z + clearH, topH, stone)
        }
    }

    /// Stepped civic fountain with shimmering turquoise basin water.
    func fountain(_ x: Float, _ y: Float, _ z: Float, _ radius: Float, _ stone: V, _ water: V, lamp: Float = 0.35) {
        drum(x, y, z, radius, radius * 0.96, 0.08, stone * 1.05, sides: 8)
        drum(x, y, z + 0.072, radius * 0.82, radius * 0.82, 0.02, water, sides: 8, lamp: lamp)
        drum(x, y, z + 0.08, radius * 0.24, radius * 0.16, 0.22, stone * 1.12, sides: 6)
        drum(x, y, z + 0.28, radius * 0.36, radius * 0.30, 0.05, stone * 1.08, sides: 8)
        drum(x, y, z + 0.32, radius * 0.26, radius * 0.26, 0.015, water * 1.15, sides: 8, lamp: lamp * 1.2)
        if detail {
            drum(x, y, z + 0.33, radius * 0.08, 0, 0.14, V(0.84, 0.95, 0.98), sides: 6, cap: false)
        }
    }

    /// Ornamental trees tailored by climate: oak/broadleaf, slender cypress, or oasis palm.
    func oakTree(_ x: Float, _ y: Float, _ z: Float, _ h: Float, _ foliage: V) {
        let bark = V(0.36, 0.24, 0.14)
        if detail { block(x, y, 0.042, 0.042, z, h * 0.52, bark) }
        drum(x, y, z + h * 0.34, h * 0.22, h * 0.32, h * 0.28, foliage * 0.86, sides: 6, cap: false)
        drum(x, y, z + h * 0.62, h * 0.32, 0, h * 0.38, foliage * 1.10, sides: 6, cap: false)
    }

    func cypressTree(_ x: Float, _ y: Float, _ z: Float, _ h: Float, _ foliage: V = V(0.15, 0.31, 0.19)) {
        if detail { block(x, y, 0.032, 0.032, z, h * 0.24, V(0.35, 0.24, 0.15)) }
        drum(x, y, z + h * 0.18, h * 0.11, h * 0.14, h * 0.24, foliage * 0.85, sides: 6, cap: false)
        drum(x, y, z + h * 0.42, h * 0.14, 0, h * 0.58, foliage * 1.08, sides: 6, cap: false)
    }

    func palmTree(_ x: Float, _ y: Float, _ z: Float, _ h: Float, _ fronds: V = V(0.24, 0.45, 0.21)) {
        let trunk = V(0.49, 0.36, 0.23)
        drum(x, y, z, 0.042, 0.024, h * 0.82, trunk, sides: 5, cap: false)
        let crownZ = z + h * 0.80
        let count = detail ? 6 : 4
        for i in 0..<count {
            let a = Float(i) * (2 * Float.pi / Float(count)) + 0.35
            let dx = cos(a), dy = sin(a), px = -dy * 0.055, py = dx * 0.055
            let root = V(x, y, crownZ)
            let mid = V(x + dx * h * 0.24, y + dy * h * 0.24, crownZ + h * 0.14)
            let tip = V(x + dx * h * 0.44, y + dy * h * 0.44, crownZ - h * 0.04)
            let tint = fronds * (i < count / 2 ? 1.08 : 0.84)
            tri(root, mid + V(px, py, 0), mid - V(px, py, 0), tint)
            tri(mid + V(px, py, 0), tip, mid - V(px, py, 0), tint * 0.92)
        }
    }

    func streetLantern(_ x: Float, _ y: Float, _ z: Float, _ post: V, _ glow: V, lamp: Float = 1.06) {
        guard detail else { return }
        block(x, y, 0.024, 0.024, z, 0.26, post)
        block(x, y, 0.072, 0.072, z + 0.26, 0.095, glow, lamp: lamp)
    }

    /// Exact shared road/gate paving foundation matching `PalaceMesh` & `SettlementMarch.Street`
    /// so all 4 gates `(0, ±3.52)` / `(±4.02, 0.41)`, aprons, and north bypass align pixel-for-pixel.
    func layCapitalFoundation(ground: V, mainRoad: V, sideRoad: V, trim: V) {
        floor(0, 0, 8.04, 7.04, 0.021, ground)
        floor(0, 0, 0.77, 7.04, 0.034, mainRoad)
        floor(0, 0.41, 8.04, 0.54, 0.036, mainRoad * 0.95)
        floor(1.075, -3.25, 2.43, 0.24, 0.042, sideRoad)
        for sign: Float in [-1, 1] {
            floor(2.15 * sign, 0, 0.28, 7.04, 0.034, sideRoad)
            // Tapered exterior gate aprons matching PalaceMesh exact extents
            quad(V(-0.37, 3.52 * sign, 0.034), V(0.37, 3.52 * sign, 0.034),
                 V(0.22, 4.06 * sign, 0.008), V(-0.22, 4.06 * sign, 0.008), mainRoad * 0.95, kind: 1)
            quad(V(4.02 * sign, 0.14, 0.036), V(4.02 * sign, 0.68, 0.036),
                 V(4.48 * sign, 0.57, 0.008), V(4.48 * sign, 0.25, 0.008), mainRoad * 0.92, kind: 1)
        }
        if detail {
            for i in -9...11 {
                floor(0, Float(i) * 0.29, 0.70, 0.022, 0.044, trim)
            }
        }
    }
}
