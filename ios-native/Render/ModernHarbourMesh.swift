import Foundation

/// Static quay furniture, sharing the sea frontage's bank origin and +y seaward axis.
/// No vessel silhouettes: the fleet layer owns every ship and boarding location.
enum ModernHarbourMesh {
    private typealias V = SIMD3<Float>

    static func make(detail: Bool) -> [PalaceMesh.Vertex] {
        var mesh = Builder(detail: detail)
        mesh.quay()
        mesh.warehouse()
        mesh.freight()
        mesh.crane()
        return mesh.out
    }

    private struct Builder {
        let detail: Bool
        var out: [PalaceMesh.Vertex] = []
        let zinc = V(0.72,0.78,0.77)
        let steel = V(0.32,0.41,0.44)
        let glass = V(0.22,0.39,0.45)
        let coal = V(0.155,0.205,0.22)
        let ivory = V(0.94,0.90,0.76)
        let ochre = V(0.94,0.57,0.19)
        let oxide = V(0.79,0.345,0.17)

        init(detail: Bool) {
            self.detail = detail
            out.reserveCapacity(detail ? 2700 : 900)
        }

        mutating func tri(_ a: V, _ b: V, _ c: V, _ color: V, _ lamp: Float = 0) {
            let pigment = SIMD4<Float>(color, 0)
            out.append(.init(site: SIMD4(a,lamp), paint: pigment))
            out.append(.init(site: SIMD4(b,lamp), paint: pigment))
            out.append(.init(site: SIMD4(c,lamp), paint: pigment))
        }

        mutating func quad(_ a: V, _ b: V, _ c: V, _ d: V, _ color: V, _ lamp: Float = 0) {
            tri(a,b,c,color,lamp)
            tri(a,c,d,color,lamp)
        }

        mutating func block(_ x: Float, _ y: Float, _ w: Float, _ d: Float,
                            _ z: Float, _ h: Float, _ tint: V, _ lamp: Float = 0) {
            let l = x-w/2, r = x+w/2, b = y-d/2, f = y+d/2, t = z+h
            quad(V(l,b,t),V(r,b,t),V(r,f,t),V(l,f,t),tint,lamp)
            quad(V(l,f,z),V(l,b,z),V(l,b,t),V(l,f,t),tint*0.86,lamp)
            quad(V(l,b,z),V(r,b,z),V(r,b,t),V(l,b,t),tint*0.96,lamp)
            quad(V(r,b,z),V(r,f,z),V(r,f,t),V(r,b,t),tint*0.58,lamp)
            quad(V(r,f,z),V(l,f,z),V(l,f,t),V(r,f,t),tint*0.73,lamp)
        }

        /// Solid rectangular strut between two joints. Both ends sit inside
        /// the joints, so no end caps or camera-facing line primitives are needed.
        mutating func strut(_ a: V, _ b: V, _ width: Float, _ tint: V) {
            let d = b-a
            let axis = d / hypot(hypot(d.x,d.y),d.z)
            let v = abs(axis.z) > 0.8 ? V(axis.z,0,-axis.x) : V(-axis.y,axis.x,0)
            let u = v * (0.5 * width / hypot(hypot(v.x,v.y),v.z))
            let n = V(axis.y*u.z-axis.z*u.y,axis.z*u.x-axis.x*u.z,axis.x*u.y-axis.y*u.x)
            quad(a-u+n,b-u+n,b+u+n,a+u+n,tint)
            quad(a+u-n,b+u-n,b-u-n,a-u-n,tint*0.55)
            quad(a+u+n,b+u+n,b+u-n,a+u-n,tint*0.74)
            quad(a-u-n,b-u-n,b-u+n,a-u+n,tint*0.88)
        }

        mutating func quay() {
            // The central approach lines up with quayLane at y = -1.18.
            PalaceMesh.seaLanding(half:1.62,deck:0.105,stone:V(0.61,0.61,0.56),detail:detail,into:&out)
            block(0,-1.285,0.46,0.33,0,0.075,steel*1.47)
            block(0,0.55,0.58,1.10,0.038,0.067,zinc*0.94)
            for sign in [-1 as Float, 1] {
                let x = sign*0.291
                block(x,1.014,0.079,0.10,0,0.285,steel*0.80)
                block(x,1.014,0.071,0.085,0.285,0.061,ivory,1.06)
                if detail {
                    for y: Float in [0.09,0.54] {
                        block(x,y,0.084,0.103,0,0.162,coal)
                        block(x,y,0.09,0.11,0.162,0.022,zinc)
                    }
                    for k in 0..<4 {
                        let y = -1.035+Float(k)*0.51, a = sign*0.204, b = sign*0.22
                        quad(V(a,y,0.107),V(b,y,0.107),V(b,y+0.34,0.107),V(a,y+0.34,0.107),ivory)
                    }
                    for k in 0..<3 {
                        block(sign*(0.94+Float(k)*0.29),-0.037,0.102,0.042,0.013,0.107,coal)
                    }
                }
            }
        }

        mutating func warehouse() {
            // Sawtooth roof: two zinc pitches, glazed clerestories and
            // triangular end walls. Keep the apron between doors and water clear.
            let left: Float = -1.54, right: Float = -0.365
            block((left+right)/2,-0.735,right-left,0.62,0.105,0.322,zinc*0.92)
            for i in 0..<2 {
                let y = -1.045+Float(i)*0.31, front = y+0.31
                let a = V(left,front,0.535), b = V(right,front,0.535)
                let c = V(right,y,0.427), d = V(left,y,0.427)
                quad(V(left,front,0.427),V(right,front,0.427),b,a,glass,0.39)
                quad(a,b,c,d,zinc*(i == 0 ? 1.02 : 0.91))
                tri(a,d,V(left,front,0.427),zinc*0.84)
                tri(b,V(right,front,0.427),c,zinc*0.65)
                if detail {
                    for k in 1..<8 {
                        let x = left+Float(k)*(right-left)/8
                        quad(V(x,front,0.538),V(x+0.009,front,0.538),V(x+0.009,y,0.430),V(x,y,0.430),steel*1.42)
                        quad(V(x,front+0.002,0.427),V(x+0.014,front+0.002,0.427),
                             V(x+0.014,front+0.002,0.535),V(x,front+0.002,0.535),steel*0.72)
                    }
                }
            }
            for i in 0..<3 {
                let x = -1.33+Float(i)*0.378
                quad(V(x-0.128,-0.423,0.106),V(x+0.128,-0.423,0.106),
                     V(x+0.128,-0.423,0.365),V(x-0.128,-0.423,0.365),steel*0.72)
                if detail {
                    block(x,-0.417,0.225,0.012,0.302,0.045,ivory,0.83)
                    block(x,-0.362,0.313,0.135,0.365,0.021,glass)
                    quad(V(x-0.097,-0.293,0.366),V(x+0.097,-0.293,0.366),
                         V(x+0.097,-0.293,0.382),V(x-0.097,-0.293,0.382),ivory,0.96)
                    for sign in [-1 as Float,1] {
                        let u = x+sign*0.134
                        quad(V(u,-0.411,0.107),V(u+0.012,-0.411,0.107),
                             V(u+0.012,-0.127,0.107),V(u,-0.127,0.107),ivory*0.87)
                        quad(V(u,-0.128,0.107),V(u-sign*0.07,-0.128,0.107),
                             V(u-sign*0.07,-0.111,0.107),V(u,-0.111,0.107),ochre)
                    }
                    for k in 1...3 {
                        let z = 0.11+Float(k)*0.046
                        quad(V(x-0.117,-0.42,z),V(x+0.117,-0.42,z),
                             V(x+0.117,-0.42,z+0.01),V(x-0.117,-0.42,z+0.01),steel)
                    }
                }
            }
        }

        mutating func freight() {
            let jade = V(0.20,0.51,0.50), blue = V(0.23,0.40,0.55)
            // ISO-like proportions. The staggered stack leaves an open path
            // between the gantry feet for freight crossing the apron.
            for (x,y,z,paint) in [(0.59 as Float,-0.954 as Float,0.105 as Float,oxide),
                                  (1.215,-0.954,0.105,blue),(1.215,-0.954,0.299,ochre),
                                  (0.59,-0.731,0.105,jade),(1.215,-0.731,0.105,oxide)] {
                block(x,y,0.527,0.19,z,0.194,paint)
                if detail {
                    let f = y+0.096
                    for k in 0..<7 {
                        let u = x-0.228+Float(k)*0.073
                        quad(V(u,f,z+0.016),V(u+0.022,f,z+0.016),
                             V(u+0.022,f,z+0.178),V(u,f,z+0.178),paint*0.56)
                    }
                    for sign in [-1 as Float,1] {
                        let u = x+sign*0.244
                        quad(V(u-0.009,y-0.09,z+0.196),V(u+0.009,y-0.09,z+0.196),
                             V(u+0.009,y+0.09,z+0.196),V(u-0.009,y+0.09,z+0.196),paint*0.83)
                    }
                }
            }
        }

        mutating func crane() {
            // Ship-to-shore gantry. Footings and operator cabin stay ashore.
            // Only its unloaded spreader and upper outreach cross the bank.
            let middle: Float = 0.90
            for side in [-1 as Float,1] {
                let x = middle+side*0.118, foot = middle+side*0.31
                let apex = V(x,-0.331,1.398)
                for y: Float in [-0.536,-0.101] {
                    strut(V(foot,y,0.105),V(x,-0.331,0.931),0.083,oxide)
                    if detail { block(foot,y,0.132,0.134,0.105,0.073,coal) }
                }
                strut(V(x,-0.331,0.92),apex,0.047,ochre)
                strut(apex,V(x,0.281,0.958),0.022,steel)
                strut(apex,V(x,-0.935,0.958),0.022,steel)
                if detail {
                    strut(apex,V(x,0.019,0.968),0.014,coal)
                    strut(V(x,0.20,0.883),V(x,0.20,0.611),0.017,coal)
                    block(x,-0.334,0.046,1.294,0.971,0.033,ochre)
                }
            }
            block(middle,-0.333,0.286,1.294,0.882,0.089,oxide)
            block(middle,-0.331,0.294,0.063,1.38,0.059,ochre)
            block(middle,-0.82,0.36,0.259,0.742,0.14,steel)
            if !detail { strut(V(middle,0.20,0.882),V(middle,0.20,0.61),0.026,coal) }
            block(middle,0.2,0.318,0.098,0.557,0.054,ochre)
            if detail {
                block(middle,-0.331,0.05,0.05,1.439,0.055,ochre,1.15)
                block(middle,-0.091,0.207,0.168,0.719,0.163,ivory)
                block(middle,-0.090,0.215,0.176,0.765,0.083,glass,0.53)
                block(middle,0.2,0.298,0.114,0.839,0.046,steel)
                for side in [-1 as Float,1] {
                    block(middle+side*0.115,0.275,0.042,0.042,1.004,0.032,ivory,1.02)
                }
            }
        }
    }
}
