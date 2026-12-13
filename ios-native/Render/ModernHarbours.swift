import Foundation

extension PalaceMesh {
    /// Same bank origin as waterfront(sea:detail:). The local +y axis points
    /// towards water and the lane from town reaches the quay at (0, -1.18).
    static func modernQuay(kind: Int, detail: Bool) -> [Vertex] {
        if kind == 0 { return ModernHarbourMesh.make(detail: detail) }
        let yard = ModernQuayKit(detail: detail)
        switch kind {
        case 1: yard.terminal()
        case 2: yard.riverPort()
        case 3: yard.promenade()
        default: return []
        }
        return yard.vertices
    }
}

/// Shared, static scenery. Only the sea pier projects onto water. All river
/// fixtures stay on the bank, leaving the full channel clear at any width.
private final class ModernQuayKit {
    typealias V = PalaceMesh.V
    typealias Vertex = PalaceMesh.Vertex
    let detail: Bool
    var vertices = [Vertex]()
    let stone = PalaceMesh.stone, slate = PalaceMesh.tile, gold = PalaceMesh.ochre
    let zinc = V(0.68,0.75,0.73), ivory = V(0.93,0.89,0.76), glass = V(0.26,0.52,0.54)
    let brick = V(0.69,0.29,0.17), leaf = V(0.28,0.47,0.30), timber = V(0.48,0.32,0.20)

    init(detail: Bool) {
        self.detail = detail
        vertices.reserveCapacity(detail ? 2250 : 900)
    }

    private func tri(_ a: V, _ b: V, _ c: V, _ color: V, _ glow: Float = 0) {
        let paint = SIMD4<Float>(color, 0)
        vertices.append(Vertex(site: SIMD4(a,glow), paint: paint))
        vertices.append(Vertex(site: SIMD4(b,glow), paint: paint))
        vertices.append(Vertex(site: SIMD4(c,glow), paint: paint))
    }

    private func face(_ a: V, _ b: V, _ c: V, _ d: V, _ color: V, _ glow: Float = 0) {
        tri(a,b,c,color,glow)
        tri(a,c,d,color,glow)
    }

    /// Horizontal sections let a post rake in both axes without applying
    /// per-instance deformation. At either end the joint meets a flat plate.
    private func post(_ a: V, _ b: V, _ w: Float, _ d: Float, _ color: V, _ glow: Float = 0) {
        let u = V(w/2,0,0), v = V(0,d/2,0)
        face(a-u-v,a+u-v,b+u-v,b-u-v,color*0.96,glow)
        face(a+u-v,a+u+v,b+u+v,b+u-v,color*0.61,glow)
        face(a+u+v,a-u+v,b-u+v,b+u+v,color*0.74,glow)
        face(a-u+v,a-u-v,b-u-v,b-u+v,color*0.86,glow)
        face(b-u-v,b+u-v,b+u+v,b-u+v,color,glow)
    }

    private func box(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ z: Float, _ h: Float,
                     _ tint: V, _ glow: Float = 0) {
        post(V(x,y,z),V(x,y,z+h),w,d,tint,glow)
    }

    /// Open ring segments share their rims with the next course. A final
    /// zero radius closes the roof with a fan of non-degenerate triangles.
    private func ring(_ x: Float, _ y: Float, _ z: Float, _ top: Float, _ lo: Float,
                      _ hi: Float, _ tint: V, _ glow: Float = 0) {
        let n = detail ? 10 : 6
        let a = V(x,y,z), b = V(x,y,top)
        func ray(_ i: Int) -> V {
            let angle = Float(i % n) * (Float.pi * 2 / Float(n))
            return V(cos(angle),sin(angle),0)
        }
        for i in 0..<n {
            let u = ray(i), v = ray(i+1)
            let shade: Float = 0.84 - (u.x + u.y + v.x + v.y) * 0.055
            let color = tint * shade
            if hi == 0 { tri(a+u*lo,a+v*lo,b,color,glow) }
            else { face(a+u*lo,a+v*lo,b+v*hi,b+u*hi,color,glow) }
        }
    }

    func terminal() {
        // A long glazed concourse with twin folded roofs. The gangway
        // between the concourse and beacon continues directly onto the pier.
        PalaceMesh.seaLanding(half:1.62,deck:0.105,stone:stone*1.08,detail:detail,into:&vertices)
        box(0,-1.28,0.46,0.32,0,0.075,zinc)
        box(0,0.55,0.56,1.10,0.04,0.065,zinc)
        for s in [-1 as Float,1] {
            box(s*0.27,0.54,0.045,1.08,0.105,0.07,ivory)
            box(s*0.28,1.04,0.09,0.11,0,0.24,slate)
            if detail {
                box(s*0.28,1.04,0.095,0.115,0.24,0.039,gold,1.04)
                for y: Float in [0.12,0.54,0.94] {
                    box(s*0.28,y,0.069,0.064,0,0.25,slate)
                }
                box(s*0.28,0.52,0.035,1.04,0.25,0.027,ivory)
                box(s*1.225,-0.098,0.73,0.073,0.105,0.075,ivory)
            }
        }
        box(-0.91,-0.66,1.18,0.68,0.105,0.39,glass,0.22)
        box(-0.91,-0.66,1.27,0.77,0.472,0.046,ivory)
        for i in 0..<2 {
            let x = -1.22 + Float(i)*0.62
            for sign in [-1 as Float,1] {
                let side = x + sign * 0.31
                let a = V(x,-1.04,0.69), b = V(x,-0.28,0.79)
                let c = V(side,-0.28,0.518), d = V(side,-1.04,0.518)
                face(a,b,c,d,glass*(sign < 0 ? 1.39 : 0.94))
                tri(a,d,V(x,-1.04,0.518),glass)
                tri(b,c,V(x,-0.28,0.518),glass*0.81,0.23)
                if detail {
                    for k in 0..<4 {
                        let t = Float(k)/4
                        let p = a+(b-a)*t+V(0,0,0.005), q = d+(c-d)*t+V(0,0,0.005)
                        face(p,q,q+V(0,0.022,0),p+V(0,0.022,0),ivory)
                    }
                }
            }
            if detail {
                box(x,-0.316,0.28,0.028,0.105,0.27,slate)
                box(x,-0.24,0.47,0.19,0.375,0.026,ivory)
                box(x,-0.31,0.26,0.036,0.402,0.043,gold,0.87)
            }
        }
        if detail {
            for i in 0...6 {
                box(-1.5 + Float(i)*0.196,-0.66,0.029,0.692,0.105,0.367,ivory)
            }
            // The approach can face either side after mirroring. Keep a
            // visible ribbon of windows on both short elevations.
            for x: Float in [-1.519,-0.305] {
                for k in 0..<4 {
                    let y = -0.949+Float(k)*0.153
                    face(V(x,y,0.246),V(x,y+0.131,0.246),V(x,y+0.131,0.446),V(x,y,0.446),
                         glass*0.79,k % 3 == 0 ? 0.64 : 0.14)
                }
            }
            box(0.61,-0.855,0.59,0.25,0.105,0.16,brick)
            box(0.61,-0.855,0.63,0.29,0.265,0.041,ivory)
        }
        // White lantern house, terra-cotta belt and warm lantern gallery.
        let x: Float = 1.07, y: Float = -0.42
        ring(x,y,0.105,0.53,0.305,0.242,ivory)
        ring(x,y,0.53,0.72,0.242,0.214,brick)
        ring(x,y,0.72,1.12,0.214,0.155,ivory)
        ring(x,y,1.12,1.19,0.246,0.246,slate)
        ring(x,y,1.19,1.19,0.246,0.146,ivory)
        ring(x,y,1.19,1.42,0.146,0.146,gold,1.12)
        ring(x,y,1.42,1.60,0.211,0,brick)
        if detail {
            box(x,y+0.288,0.115,0.047,0.105,0.22,slate)
            for s in [-1 as Float,1] {
                box(x+s*0.142,y,0.026,0.026,1.19,0.23,slate)
                box(x,y+s*0.142,0.026,0.026,1.19,0.23,slate)
            }
        }
    }

    func riverPort() {
        // Twin grain silos with a service gallery and a low receiving shed.
        // Recess the wall behind the dark fenders to avoid coplanar faces.
        let inset: Float = detail ? 0.008 : 0
        box(0,-0.70-inset/2,2.76,1.40-inset,0,0.105,stone)
        for x: Float in [-1.05,-0.55] {
            ring(x,-1.05,0.105,0.84,0.227,0.227,zinc)
            ring(x,-1.05,0.84,0.99,0.227,0,slate)
            if detail {
                for z: Float in [0.24,0.51,0.78] {
                    ring(x,-1.05,z,z+0.03,0.234,0.234,slate*1.45)
                }
                box(x,-0.815,0.053,0.052,0.34,0.55,brick)
            }
        }
        box(-0.8,-1.05,0.65,0.117,0.951,0.084,brick)
        box(-0.81,-0.505,1.01,0.39,0.105,0.26,brick)
        box(-0.81,-0.505,1.09,0.47,0.365,0.047,slate)
        for x: Float in [-1.12,-0.81,-0.5] {
            box(x,-0.307,0.21,0.013,0.105,0.192,timber*0.76)
            if detail {
                box(x,-0.306,0.21,0.02,0.305,0.041,ivory,0.81)
                box(x,-0.184,0.195,0.171,0.105,0.107,gold)
            }
        }
        for i in 0...2 {
            let x = 0.44 + Float(i)*0.322
            box(x,-1.124,0.293,0.324,0.105,0.17,i == 1 ? timber : gold)
            if detail {
                for side in [-1 as Float,1] {
                    box(x+side*0.09,-1.124,0.022,0.331,0.105,0.175,ivory*0.92)
                }
            }
        }
        // A luffing derrick faces the channel. The load line drops to the
        // apron and stays entirely on the dry side, even on a narrow bend.
        box(0.96,-0.66,0.46,0.43,0.105,0.12,slate)
        post(V(0.96,-0.66,0.225),V(0.89,-0.59,0.62),0.26,0.26,slate*1.28)
        box(0.91,-0.63,0.48,0.43,0.62,0.085,brick)
        box(1.04,-0.674,0.234,0.31,0.705,0.22,glass,0.51)
        box(1.04,-0.674,0.265,0.329,0.925,0.046,ivory)
        let tip = V(0.333,-0.087,1.33)
        post(V(0.784,-0.508,0.705),tip,0.109,0.113,gold)
        post(V(0.78,-0.765,0.705),V(0.72,-0.686,1.153),0.076,0.076,brick)
        post(V(0.72,-0.686,1.153),tip,0.048,0.054,slate)
        box(0.333,-0.087,0.025,0.025,0.52,0.81,slate)
        box(0.333,-0.087,0.128,0.106,0.438,0.093,gold)
        if detail {
            box(0.333,-0.087,0.124,0.127,1.33,0.063,brick)
            box(0.333,-0.087,0.056,0.056,1.393,0.052,gold,1.1)
            box(1.04,-0.667,0.243,0.329,0.705,0.083,ivory)
            for sign in [-1 as Float,1] {
                post(V(0.78+sign*0.069,-0.508,0.705),tip+V(sign*0.049,0,0),0.034,0.035,brick)
                for k in 0..<4 {
                    box(sign*(0.38+Float(k)*0.296),-0.022,0.11,0.044,0.006,0.119,slate)
                }
            }
        }
    }

    func promenade() {
        // Broad stone steps parallel to the channel, with an open central
        // stair connecting the tram shelter to the lowest riverside walk.
        box(0,-0.92,2.76,0.96,0,0.145,stone*1.13)
        for i in 0..<4 {
            let k = Float(i)
            box(0,-0.385+0.11*k,2.76,0.11,0,0.12-k*0.029,ivory*(0.94-k*0.043))
        }
        // Glazed barrel vault on an open colonnade. Match the crown and
        // springing line at both levels of detail.
        let count = detail ? 8 : 4
        let left: Float = -1.31, right: Float = -0.27
        func arch(_ x: Float, _ i: Int) -> V {
            let t = Float(i) * Float.pi / Float(count)
            return V(x,-0.941-0.345*cos(t),0.56+0.254*sin(t))
        }
        for i in 0..<count {
            let a = arch(left,i), b = arch(right,i)
            let c = arch(right,i+1), d = arch(left,i+1)
            face(a,b,c,d,glass*(1.36-Float(i)*0.45/Float(count)))
            if detail {
                for j in 0...4 {
                    let x = left+0.252*Float(j)
                    let p = arch(x,i)+V(0,0,0.005), q = arch(x,i+1)+V(0,0,0.005)
                    face(p,p+V(0.032,0,0),q+V(0.032,0,0),q,ivory)
                }
            }
        }
        for y: Float in [-1.26,-0.621] {
            box(-0.79,y,1.05,0.064,0.536,0.046,ivory)
            for x: Float in [-1.252,-0.328] {
                box(x,y,0.047,0.047,0.145,0.393,slate)
            }
        }
        box(-0.79,-1.10,0.78,0.183,0.145,0.109,timber)
        box(-0.79,-1.165,0.78,0.047,0.254,0.139,timber)
        box(-0.79,-0.588,0.34,0.026,0.486,0.092,gold,0.82)
        for (x,y,z) in [(0.511 as Float,-0.93 as Float,0.79 as Float),(1.044,-1.013,0.974)] {
            box(x,y,0.111,0.11,0.145,0.36,timber)
            ring(x,y,0.404,z-0.183,0.115,0.25,leaf*0.84)
            ring(x,y,z-0.183,z,0.25,0,leaf*1.21)
            if detail {
                box(x,y,0.358,0.34,0.145,0.065,ivory)
                box(x,y,0.303,0.281,0.21,0.029,leaf)
            }
        }
        if detail {
            for sign in [-1 as Float,1] {
                let x = sign*1.246
                box(x,-0.48,0.041,0.042,0.145,0.43,slate)
                box(x,-0.48,0.085,0.086,0.575,0.115,ivory,1.05)
                box(x,-0.48,0.118,0.114,0.69,0.025,slate)
                for i in 0...3 {
                    box(sign*(0.38+Float(i)*0.297),-0.056,0.03,0.032,0.033,0.12,slate)
                }
                box(sign*0.825,-0.056,0.93,0.038,0.153,0.022,timber)
            }
        }
    }
}
