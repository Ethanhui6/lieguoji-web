import Foundation

extension PalaceMesh {
    /// Modular frontage. The origin sits on the measured bank, +y faces water.
    /// Only the piled jetty extends past the shore. These buildings never
    /// participate in the harbour, crossing or navigation tables.
    static func waterfront(sea: Bool, detail: Bool, markingHoist: ((Range<Int>) -> Void)? = nil) -> [Vertex] {
        var out: [Vertex] = []
        out.reserveCapacity(detail ? 2700 : 870)
        let wood = V(0.48,0.315,0.195), slate = V(0.235,0.32,0.35)
        let sand = V(0.79,0.695,0.52), linen = V(0.91,0.84,0.66)
        let sail = V(0.29,0.49,0.49), brick = V(0.66,0.305,0.19)
        func quad(_ a: V, _ b: V, _ c: V, _ d: V, _ color: V, _ glow: Float = 0) {
            let paint = SIMD4<Float>(color, 0)
            func vertex(_ p: V) -> Vertex { Vertex(site: SIMD4(p,glow), paint: paint) }
            out.append(vertex(a)); out.append(vertex(b)); out.append(vertex(c))
            out.append(vertex(a)); out.append(vertex(c)); out.append(vertex(d))
        }
        func box(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ base: Float,
                 _ h: Float, _ color: V, _ glow: Float = 0) {
            let l = x-w/2, r = x+w/2, b = y-d/2, f = y+d/2, t = base+h
            quad(V(l,b,t),V(r,b,t),V(r,f,t),V(l,f,t),color,glow)
            quad(V(l,b,base),V(l,f,base),V(l,f,t),V(l,b,t),color*0.86,glow)
            quad(V(r,b,base),V(l,b,base),V(l,b,t),V(r,b,t),color*0.96,glow)
            quad(V(r,f,base),V(r,b,base),V(r,b,t),V(r,f,t),color*0.63,glow)
            quad(V(l,f,base),V(r,f,base),V(r,f,t),V(l,f,t),color*0.74,glow)
        }
        func awning(_ x: Float, _ y: Float, _ width: Float, _ tint: V) {
            for s in [-1 as Float,1] {
                box(x+s*(width/2-0.055),y,0.042,0.042,0.11,0.49,wood)
                if detail { box(x+s*(width/2-0.055),y+0.035,0.075,0.062,0.39,0.102,ochre,1.14) }
            }
            let count = detail ? 7 : 3
            for i in 0..<count {
                let a = x - width/2 + Float(i)*width/Float(count), b = a + width/Float(count)
                let fabric = i.isMultiple(of: 2) ? tint : linen
                quad(V(a,y-0.21,0.6),V(b,y-0.21,0.6),V(b,y+0.21,0.51),V(a,y+0.21,0.51),fabric)
                quad(V(a,y+0.21,0.51),V(b,y+0.21,0.51),V(b,y+0.21,0.45),V(a,y+0.21,0.45),fabric*0.79)
            }
        }
        if sea {
            // Stone quay, timber break in the parapet, warehouse and a hoist.
            seaLanding(half:1.62,deck:0.105,stone:stone,detail:detail,into:&out)
            box(0,-1.30,0.46,0.40,0,0.055,sand)
            for sign in [-1 as Float,1] {
                box(sign*1.23,-0.122,0.76,0.12,0.105,0.056,sand)
                box(sign*0.22,0.52,0.055,1.18,0.04,0.067,wood*0.55)
                for i in 0..<3 {
                    let y = 0.06 + Float(i)*0.49
                    box(sign*0.295,y,0.073,0.08,0,0.21,wood*0.76)
                    if detail { box(sign*0.295,y,0.079,0.086,0.18,0.021,linen*0.83) }
                }
            }
            if detail {
                for i in 0..<14 {
                    box(0,Float(i)*0.08+0.03,0.55,0.076,0.096,0.031,wood*(1.21+Float(i%3)*0.058))
                }
            } else { box(0,0.55,0.56,1.12,0.096,0.03,wood*1.27) }
            box(-0.93,-0.70,1.15,0.63,0.105,0.46,sand*0.94)
            for sign in [-1 as Float,1] {
                let y = -0.70 + sign*0.415
                quad(V(-1.58,y,0.54),V(-0.28,y,0.54),V(-0.28,-0.7,0.81),V(-1.58,-0.7,0.81),
                     slate*(sign < 0 ? 1.28 : 0.89))
                let x = -0.93 + sign*0.575
                quad(V(x,-1.016,0.56),V(x,-0.70,0.785),V(x,-0.384,0.56),V(x,-0.7,0.55),sand*0.73)
                box(-0.93+sign*0.275,-0.376,0.31,0.028,0.11,0.315,wood*0.68)
                box(-0.93+sign*0.275,-0.355,0.23,0.01,0.44,0.069,ochre,0.95)
            }
            // Cargo bay on the right of the jetty. The landing stays at z = 0.105,
            // x = 0.35...1.62, y = -1.12...0. Only a high beam can reach over +y.
            let hoistStart = out.count
            box(0.88,-0.39,0.42,0.45,0.105,0.105,wood)
            box(0.88,-0.39,0.11,0.13,0.21,0.95,wood*0.84)
            box(0.88,-0.17,0.09,0.99,1.02,0.085,wood)
            box(0.88,0.24,0.02,0.021,0.53,0.5,wood*0.57)
            box(0.88,0.24,0.15,0.13,0.44,0.15,ochre)
            if detail {
                for i in 0..<4 {
                    let x = 0.47+Float(i)*0.252
                    box(x,-0.88,0.23,0.235,0.105,0.19,i%2 == 0 ? wood*1.34 : brick)
                    box(x,-0.88,0.049,0.239,0.105,0.193,linen*0.78)
                }
                box(0.88,-0.39,0.14,0.16,1.15,0.069,ochre,0.95)
                markingHoist?(hoistStart..<out.count)
            }
        } else {
            // Broad steps end at the river, with a covered market on either
            // side. Keep the water visible, even across a very narrow stream.
            box(0,-0.98,2.76,0.88,0,0.145,stone)
            for i in 0..<5 {
                let k = Float(i)
                box(0,-0.49+0.108*k,1.16+0.14*k,0.106,0,0.129-0.025*k,sand*(1.04-0.041*k))
            }
            for sign in [-1 as Float,1] {
                box(sign*1.15,-0.35,0.44,0.46,0,0.181,stone*1.05)
                box(sign*1.16,-0.31,0.082,0.082,0.18,0.43,wood)
                box(sign*1.16,-0.31,0.16,0.15,0.55,0.155,ochre,1.15)
                box(sign*1.16,-0.31,0.21,0.21,0.705,0.045,slate)
                awning(sign*0.808,-1.06,1.02,sign > 0 ? sail : brick)
                box(sign*0.808,-0.98,0.88,0.18,0.145,0.131,wood)
                if detail {
                    for i in -2...2 {
                        let x = sign*0.808 + Float(i)*0.17
                        box(x,-0.98,0.14,0.134,0.276,0.062,i%2 == 0 ? ochre : sail)
                    }
                }
            }
        }
        return out
    }
}
