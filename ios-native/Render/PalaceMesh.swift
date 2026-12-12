import Foundation

/// Original, stylised East Asian capital. Local axes are east, south, height.
/// One static mesh per detail level. No game RNG, external assets or save data.
enum PalaceMesh {
    struct Vertex {
        var site: SIMD4<Float>     // xy in map units, z above ground, w lamp emission
        var paint: SIMD4<Float>    // day albedo with baked directional light, w material
    }
    typealias V = SIMD3<Float>
    static let extent: Float = 4.5
    static let stone = V(0.66, 0.59, 0.48)
    static let timber = V(0.46, 0.215, 0.115)
    static let tile = V(0.246, 0.33, 0.36)
    static let ochre = V(0.78, 0.49, 0.19)
    static let clay = V(0.79, 0.68, 0.50)

    static func make(detail: Bool) -> [Vertex] {
        var out = [Vertex]()
        out.reserveCapacity(detail ? 72000 : 20000)
        func face(_ a: V, _ b: V, _ c: V, _ d: V, _ color: V, lamp: Float = 0, kind: Float = 0) {
            let paint = SIMD4<Float>(color, kind)
            func point(_ p: V) -> Vertex { Vertex(site: SIMD4(p, lamp), paint: paint) }
            out.append(point(a)); out.append(point(b)); out.append(point(c))
            out.append(point(a)); out.append(point(c)); out.append(point(d))
        }
        func floor(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ z: Float, _ col: V, lamp: Float = 0) {
            let l = x-w/2, r = x+w/2, f = y+d/2, b = y-d/2
            face(V(l,b,z),V(r,b,z),V(r,f,z),V(l,f,z), col, lamp: lamp, kind: 1)
        }
        func block(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ z: Float, _ h: Float, _ col: V, lamp: Float = 0) {
            let l = x-w/2, r = x+w/2, f = y+d/2, b = y-d/2, t = z+h
            face(V(l,b,z), V(r,b,z), V(r,b,t), V(l,b,t), col*0.96, lamp: lamp)
            face(V(l,f,z), V(l,b,z), V(l,b,t), V(l,f,t), col*0.86, lamp: lamp)
            face(V(r,f,z), V(l,f,z), V(l,f,t), V(r,f,t), col*0.71, lamp: lamp)
            face(V(r,b,z), V(r,f,z), V(r,f,t), V(r,b,t), col*0.56, lamp: lamp)
            face(V(l,b,t), V(r,b,t), V(r,f,t), V(l,f,t), col, lamp: lamp)
        }
        // Each hip is a shallow concave curve. Corner rafters lift clear of the eaves.
        func roof(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ z: Float, _ h: Float, _ col: V, ornate: Bool) {
            let length = w * 0.5, depth = d * 0.5, ridge = length * 0.57
            let rows = detail && ornate ? 4 : 2
            let columns = detail && ornate ? 8 : 4
            for side in [-1 as Float, 1] {
                func surface(_ a: Float, _ t: Float) -> V {
                    let e = 1 - t
                    let lift = (0.14 * a*a*a*a + 0.04) * e
                    return V(x + a * (length*e + ridge*t), y + side * depth * e, z + h * (t*t*0.6 + t*0.4 + lift))
                }
                for j in 0..<rows {
                    let t = Float(j)/Float(rows), next = Float(j+1)/Float(rows)
                    let light: Float = side < 0 ? 1.1 : 0.81
                    let tint = col * (light + t * 0.12)
                    for i in 0..<columns {
                        let a = 2 * Float(i)/Float(columns) - 1, b = 2 * Float(i+1)/Float(columns) - 1
                        face(surface(a,t), surface(b,t), surface(b,next), surface(a,next), tint * (i.isMultiple(of: 2) ? 1 : 0.96))
                        if j == 0 && detail {
                            let drop = V(0,0,0.036)
                            face(surface(a,0)-drop, surface(b,0)-drop, surface(b,0), surface(a,0), ornate ? ochre*0.93 : tile*0.63)
                        }
                    }
                    for end in [-1 as Float, 1] {
                        func mid(_ u: Float) -> V {
                            let p = surface(end, u)
                            return V(p.x, y, p.z)
                        }
                        face(surface(end,t), surface(end,next), mid(next), mid(t), col * (end < 0 ? 0.94 : 0.66))
                    }
                }
            }
            if detail || ornate {
                block(x, y, 2*ridge+0.045, 0.042, z+h-0.012, 0.047, ornate ? ochre*1.16 : col*1.22)
            }
        }
        func hall(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ z: Float, _ h: Float, _ paint: V, grand: Bool = false) {
            let body = grand ? timber : clay
            let cap = h*0.59
            if z < 0.10 {
                floor(x+h*0.16,y+h*0.16,w*0.99,d*1.09,z+0.002,stone*0.80)
                floor(x+h*0.09,y+h*0.09,w*0.93,d*0.97,z+0.004,stone*0.53)
            }
            block(x,y,w*0.88,d*0.82,z,h,body)
            if detail || grand {
                let bays = grand ? 7 : 3
                for i in 0..<bays {
                    let q = x+(Float(i)+0.5-Float(bays)*0.5)*w*0.82/Float(bays)
                    let hue = i.isMultiple(of: 2) ? 0.92 as Float : 0.46
                    block(q,y+d*0.416,w*0.48/Float(bays),0.024,z+h*0.13,h*0.57,timber*0.52,lamp:hue)
                    if grand {
                        block(q-w*0.38/Float(bays),y+d*0.47,0.043,0.05,z,h, V(0.68,0.26,0.135))
                    }
                }
            }
            roof(x,y,w*1.11,d*1.18,z+h-0.018,cap,paint,ornate:grand)
        }
        func tower(_ x: Float,_ y: Float,_ z: Float,_ w: Float) {
            hall(x,y,w,w*0.76,z,w*0.30,tile,grand:true)
            hall(x,y,w*0.79,w*0.6,z+w*0.40,w*0.24,tile*1.1,grand:true)
        }
        func tree(_ x: Float, _ y: Float, _ h: Float) {
            if detail { block(x,y,0.044,0.044,0.04,h*0.57,timber) }
            let a = V(x,y,h+0.03), b = V(x,y,h*0.24)
            let hue = V(0.19,0.34,0.23) * (0.83 + (h-0.33)*1.4)
            for i in 0..<6 {
                func branch(_ k: Int) -> V {
                    let t = Float(k) * Float.pi/3
                    return V(x+cos(t)*h*0.37,y+sin(t)*h*0.37,h*0.54)
                }
                face(a,branch(i),b,branch(i+1),hue * (i < 3 ? 0.8 : 1.2))
            }
        }
        floor(0,0,8.46,7.45,0.004,stone*0.62)
        floor(0,0,8.27,7.26,0.021,clay*0.88)
        // Imperial avenue, cross streets, paved aprons.
        floor(0,0,0.77,7.45,0.034,stone*1.28)
        floor(0,0.41,8.46,0.54,0.036,stone*1.18)
        if detail {
            for i in -10...12 { floor(0,Float(i)*0.28,0.72,0.022,0.046,stone*0.9) }
        }
        for sign in [-1 as Float, 1] {
            floor(2.15*sign,0,0.28,7.2,0.034,stone*1.18)
            for i in -3...3 where i != 0 {
                tree(sign*0.44, Float(i)*0.47+1.49,0.37+Float(abs(i)%3)*0.058)
            }
            for row in 0...3 {
                let y = [-2.56 as Float,-0.85,1.35,2.67][row]
                for col in 0..<2 {
                    if row <= 1 && col == 0 { continue }
                    let x = sign*(col == 0 ? 1.28 : 3.11)
                    floor(x,y,1.52,1.20,0.041,stone*0.86)
                    floor(x,y,1.46,1.14,0.054,clay)
                    let code = row * 5 + col + (sign > 0 ? 7 : 0)
                    let house = tile * (0.82+Float(code%4)*0.105)
                    if row == 0 && sign < 0 {
                        // Stepped temple precinct, tapering five-storey tower and bronze finial.
                        floor(x+0.12,y+0.09,1.06,1.02,0.059,stone*0.67)
                        block(x,y,0.98,0.94,0.06,0.13,stone*1.15)
                        for level in 0..<5 {
                            let k = Float(level)
                            let width = 0.96 - k*0.095, z = 0.19 + k*0.298
                            block(x,y,width*0.57,width*0.57,z,0.208,timber)
                            roof(x,y,width,width,z+0.174,0.184,tile*1.24,ornate:true)
                            if detail {
                                for side in [-1 as Float,1] {
                                    block(x+side*width*0.155,y+width*0.29,0.053,0.021,z+0.045,0.092,ochre,lamp:0.94)
                                }
                            }
                        }
                        block(x,y,0.04,0.04,1.714,0.21,ochre)
                        tree(x-0.58,y+0.28,0.61)
                        tree(x+0.62,y-0.29,0.41)
                        continue
                    }
                    if (row == 1 && sign > 0) || (row == 3 && sign < 0 && col == 1) {
                        // Walled garden, staggered banks and a narrow bridge to the pavilion.
                        floor(x,y,1.40,1.09,0.057,V(0.35,0.44,0.26))
                        for i in -3...3 {
                            let j = Float(i)
                            let bank = 0.49 - j*j*0.029
                            floor(x+j*0.145,y+0.07+0.035*j,0.15,bank,0.065,stone*0.88)
                            floor(x+j*0.145,y+0.07+0.035*j,0.15,bank-0.06,0.071,V(0.18,0.43,0.45))
                        }
                        block(x+0.08,y+0.18,0.113,0.64,0.072,0.043,clay*1.24)
                        hall(x-0.13,y-0.32,0.56,0.32,0.062,0.28,tile*1.16)
                        for j in 0..<5 {
                            let a = Float(j)
                            tree(x+(j%2==0 ? -0.54 : 0.54),y-0.39+a*0.197,0.34+a*0.06)
                        }
                        continue
                    }
                    if row == 2 && col == 0 {
                        hall(x,y-0.32,1.15,0.37,0.055,0.32,house)
                        for j in -1...1 {
                            let xx = x + Float(j)*0.42
                            let fabric = j == 0 ? ochre : (sign == 1 ? V(0.33,0.53,0.53) : V(0.65,0.28,0.16))
                            floor(xx+0.05,y+0.28,0.375,0.43,0.061,stone*0.65)
                            block(xx,y+0.23,0.323,0.26,0.06,0.13,timber)
                            for end in [-1 as Float,1] {
                                block(xx+end*0.14,y+0.25,0.025,0.035,0.187,0.18,timber)
                            }
                            roof(xx,y+0.23,0.39,0.42,0.35,0.123,fabric,ornate:false)
                            block(xx+0.15,y+0.427,0.071,0.07,0.22,0.116,ochre,lamp:1.16)
                        }
                        continue
                    }
                    let offset: Float = code.isMultiple(of: 2) ? 0.12 : -0.09
                    hall(x+offset,y-0.26,1.03,0.45,0.055,0.29+Float(code%3)*0.062,house)
                    for flank in [-1 as Float,1] {
                        let xx = x + flank*0.34
                        hall(xx,y+0.29,0.48+0.06*flank*sign,0.34,0.055,0.217+flank*0.035,house*1.16)
                    }
                    tree(x-0.61,y+0.04,row == 2 ? 0.38 : 0.52)
                }
            }
            // Broken wall spans leave open gates.
            for offset in [-1 as Float,1] {
                block(sign*2.23,offset*3.52,3.55,0.24,0.02,0.43,stone)
                let near = 0.41 + offset*0.28, far = offset*3.52
                block(sign*4.02,(near+far)*0.5,0.24,abs(far-near),0.02,0.43,stone)
                tower(sign*3.99,offset*3.5,0.4,0.68)
                block(offset*0.46,sign*3.52,0.30,0.58,0.02,0.57,stone)
                if detail {
                    for i in 0..<17 {
                        block(sign*(0.62+Float(i)*0.19),offset*3.53,0.112,0.22,0.45,0.082,stone)
                        block(sign*4.02,near+(far-near)*(Float(i)+0.5)/17,0.21,0.107,0.45,0.084,stone)
                    }
                }
            }
            block(0,sign*3.52,1.21,0.54,0.57,0.15,stone)
            tower(0,sign*3.52,0.72,1.02)
            tower(sign*4.02,0.41,0.55,0.72)
            block(sign*4.02,0.41,0.48,0.86,0.46,0.10,stone)
            block(sign*1.74,-1.69,0.09,2.93,0.06,0.24,timber)
            for row in 0..<3 {
                let y = -2.67+Float(row)*0.88
                hall(sign*1.24,y,0.57,0.5,0.07,0.39,tile)
            }
            if detail {
                for row in 0..<9 {
                    let y = Float(row)*0.37
                    block(sign*0.31,y,0.022,0.022,0.05,0.28,timber)
                    block(sign*0.31,y,0.083,0.083,0.32,0.12,ochre,lamp:1.1)
                }
            }
        }
        floor(0,-1.68,3.44,2.91,0.06,stone*1.04)
        // Three terraces and a double-eaved hall above the north court.
        for step in 0..<3 {
            let k = Float(step)
            block(0,-2.12,1.93-k*0.12,1.38-k*0.10,0.06+k*0.087,0.087,stone*1.27)
        }
        hall(0,-2.12,1.72,0.98,0.32,0.56,ochre,grand:true)
        hall(0,-2.12,1.34,0.75,1.05,0.37,ochre*1.13,grand:true)
        for step in 0..<6 {
            let k = Float(step)
            block(0,-1.46+k*0.095,0.69,0.13,0.06,0.245-k*0.038,stone*1.35)
        }
        hall(0,-0.43,1.29,0.46,0.06,0.39,ochre,grand:true)
        return out
    }
}
