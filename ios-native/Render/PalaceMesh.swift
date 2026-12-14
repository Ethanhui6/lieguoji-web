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

    /// Two slip stairs flank the jetty. All the stonework stays on the dry
    /// side of the measured shoreline (y <= 0), inside the original lot.
    static func seaLanding(half w: Float, deck h: Float, stone tint: V, detail: Bool, into out: inout [Vertex]) {
        func face(_ a: V, _ b: V, _ c: V, _ d: V, _ shade: Float) {
            let paint = SIMD4<Float>(tint * shade, 0)
            func vertex(_ p: V) -> Vertex { Vertex(site: SIMD4(p,0), paint: paint) }
            out.append(vertex(a)); out.append(vertex(b)); out.append(vertex(c))
            out.append(vertex(a)); out.append(vertex(c)); out.append(vertex(d))
        }
        let back: Float = -1.11, lip: Float = -0.208
        let inner: Float = 0.36, outer: Float = 0.84
        face(V(-w,back,h),V(w,back,h),V(w,lip,h),V(-w,lip,h),1)
        face(V(w,back,0),V(-w,back,0),V(-w,back,h),V(w,back,h),0.77)
        if !detail {
            // At map scale the entire flight is less than a pixel tall.
            // Keep the same paved shoulder with a single sloping face.
            face(V(-w,lip,h),V(w,lip,h),V(w,0,h*0.68),V(-w,0,h*0.68),0.88)
            face(V(-w,0,0),V(w,0,0),V(w,0,h*0.68),V(-w,0,h*0.68),0.61)
            for sign: Float in [-1,1] {
                let x = sign*w
                face(V(x,back,0),V(x,lip,0),V(x,lip,h),V(x,back,h),0.74)
                face(V(x,lip,0),V(x,0,0),V(x,0,h*0.68),V(x,lip,h),0.69)
            }
            return
        }
        face(V(-inner,lip,h),V(inner,lip,h),V(inner,0,h),V(-inner,0,h),1.04)
        face(V(-inner,0,0),V(inner,0,0),V(inner,0,h),V(-inner,0,h),0.71)
        for sign: Float in [-1,1] {
            let a = sign * inner, b = sign * outer, x = sign * w
            let side: Float = sign > 0 ? 0.67 : 0.82
            face(V(x,back,0),V(x,lip,0),V(x,lip,h),V(x,back,h),side)
            // Splay each shoulder at the waterline. A low wet-stone band
            // below the cap gives the wall a sloping toe at close range.
            let y: Float = -0.064, toe = x - sign * 0.051
            face(V(b,lip,h),V(x,lip,h),V(x,y,h),V(b,y,h),1.05)
            face(V(x,lip,0),V(toe,0,0),V(x,y,h),V(x,lip,h),side)
            face(V(b,y,h),V(x,y,h),V(toe,0,0),V(b,0,0),0.61)
            let steps = 3
            for k in 0..<steps {
                let t = Float(k)/Float(steps), u = Float(k+1)/Float(steps)
                let start = lip * (1-t), end = lip * (1-u)
                let high = h * (1-0.80*t), low = h * (1-0.80*u)
                face(V(a,start,high),V(b,start,high),V(b,start,low),V(a,start,low),0.69-0.2*t)
                face(V(a,start,low),V(b,start,low),V(b,end,low),V(a,end,low),1.11-0.34*t)
                face(V(a,start,low),V(a,end,low),V(a,end,h),V(a,start,h),side)
                face(V(b,start,low),V(b,end,low),V(b,end,h),V(b,start,h),0.72)
            }
            face(V(a,0,0),V(b,0,0),V(b,0,h*0.20),V(a,0,h*0.20),0.53)
        }
    }

    static func make(
        detail: Bool,
        markingSouthGate: ((Range<Int>) -> Void)? = nil,
        markingMainHall: ((Range<Int>) -> Void)? = nil
    ) -> [Vertex] {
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
        // Stop paving under the ramparts. The ground outside belongs to the map,
        // except for short gate aprons, which narrow into the local paths.
        floor(0,0,8.04,7.04,0.021,clay*0.88)
        floor(0,0,0.77,7.04,0.034,stone*1.28)
        floor(0,0.41,8.04,0.54,0.036,stone*1.18)
        // The north gate opens behind the main hall. Join the inner east
        // street instead of sending the column across the raised terraces.
        floor(1.075,-3.25,2.43,0.24,0.043,stone*1.18)
        for sign in [-1 as Float, 1] {
            face(V(-0.37,3.52*sign,0.034),V(0.37,3.52*sign,0.034),
                 V(0.22,4.06*sign,0.008),V(-0.22,4.06*sign,0.008),stone*1.18,kind:1)
            face(V(4.02*sign,0.14,0.036),V(4.02*sign,0.68,0.036),
                 V(4.48*sign,0.57,0.008),V(4.48*sign,0.25,0.008),stone*1.12,kind:1)
        }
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
                if detail {
                    for i in 0..<17 {
                        block(sign*(0.62+Float(i)*0.19),offset*3.53,0.112,0.22,0.45,0.082,stone)
                        block(sign*4.02,near+(far-near)*(Float(i)+0.5)/17,0.21,0.107,0.45,0.084,stone)
                    }
                }
            }
            // Group the entire gate, never the street, wall spans or corner towers.
            // South opening at (0, 3.52) faces +y. Keep the x = 0 route clear
            // between the piers (0.62 wide, lintel at z = 0.57).
            let gateStart = out.count
            // The north lane turns at y = -3.25. Keep the outer face at -3.81
            // and recess the inside face to -3.37 so the shoulders clear the turn.
            let gateY: Float = sign < 0 ? -3.59 : 3.52
            for offset in [-1 as Float,1] {
                block(offset*0.46,gateY,0.30,sign < 0 ? 0.44 : 0.58,0.02,0.57,stone)
            }
            block(0,gateY,1.21,sign < 0 ? 0.40 : 0.54,0.57,0.15,stone)
            tower(0,sign*3.52,0.72,1.02)
            if detail && sign > 0 { markingSouthGate?(gateStart..<out.count) }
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
        let hallStart = out.count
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
        if detail { markingMainHall?(hallStart..<out.count) }
        hall(0,-0.43,1.29,0.46,0.06,0.39,ochre,grand:true)
        return out
    }
}

extension PalaceMesh {
    /// Reusable local meshes. Both levels keep the same lots and an unobstructed crossing.
    /// The south gate at (0, 2.24) has 0.56 clear width. Roads end at ±2.96.
    static func town(variant: Int, detail: Bool) -> [Vertex] {
        let eastern = variant == 0, modern = variant == 2
        let plaster = modern ? V(0.78, 0.79, 0.75) : clay * 1.10
        let glass = V(0.24, 0.38, 0.45)
        let granite = modern ? V(0.44, 0.47, 0.48) : stone
        var out = [Vertex]()
        out.reserveCapacity(detail ? 6000 : 1350)
        func triangle(_ a: V, _ b: V, _ c: V, _ col: V, _ lamp: Float = 0, _ kind: Float = 0) {
            let paint = SIMD4<Float>(col, kind)
            out.append(Vertex(site: SIMD4(a, lamp), paint: paint))
            out.append(Vertex(site: SIMD4(b, lamp), paint: paint))
            out.append(Vertex(site: SIMD4(c, lamp), paint: paint))
        }
        func face(_ a: V, _ b: V, _ c: V, _ d: V, _ col: V, _ lamp: Float = 0, _ kind: Float = 0) {
            triangle(a,b,c,col,lamp,kind)
            triangle(a,c,d,col,lamp,kind)
        }
        func paving(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ z: Float, _ col: V) {
            let l = x-w/2, r = x+w/2, n = y-d/2, s = y+d/2
            face(V(l,n,z), V(r,n,z), V(r,s,z), V(l,s,z), col, 0, 1)
        }
        func block(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ z: Float, _ h: Float, _ col: V, _ lamp: Float = 0) {
            let l = x-w/2, r = x+w/2, n = y-d/2, s = y+d/2, t = z+h
            face(V(l,n,z), V(r,n,z), V(r,n,t), V(l,n,t), col*0.96, lamp)
            face(V(l,s,z), V(l,n,z), V(l,n,t), V(l,s,t), col*0.85, lamp)
            face(V(r,s,z), V(l,s,z), V(l,s,t), V(r,s,t), col*0.73, lamp)
            face(V(r,n,z), V(r,s,z), V(r,s,t), V(r,n,t), col*0.60, lamp)
            face(V(l,n,t), V(r,n,t), V(r,s,t), V(l,s,t), col, lamp)
        }
        // The same ridge stays in place at either distance. Curved tile eaves on
        // the court houses, straight gables and warm shingles on the market roofs.
        func roof(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ z: Float, _ h: Float, _ col: V) {
            let half = w/2, ridge = eastern ? w*0.29 : half
            for side in [-1 as Float, 1] {
                let a = V(x-ridge,y,z+h), b = V(x+ridge,y,z+h)
                let tint = col * (side < 0 ? 1.13 : 0.81)
                if detail && eastern {
                    func edge(_ i: Int) -> V {
                        let t = Float(i)*0.5
                        return V(x+t*half,y+side*d/2,z+h*0.19*t*t*t*t)
                    }
                    func bend(_ i: Int) -> V {
                        let t = Float(i)*0.5
                        return V(x+t*(half+ridge)/2,y+side*d*0.25,z+h*(0.32+0.068*t*t))
                    }
                    for i in -2..<2 {
                        let lo = edge(i), hi = edge(i+1), drop = V(0,0,0.033)
                        face(lo-drop,hi-drop,hi,lo,col*0.54)
                        face(lo,hi,bend(i+1),bend(i),tint)
                        let u = V(x+Float(i)*ridge/2,y,z+h)
                        let v = V(x+Float(i+1)*ridge/2,y,z+h)
                        face(bend(i),bend(i+1),v,u,tint*1.09)
                    }
                    let end = V(x+side*ridge,y,z+h), mid = V(x+side*half,y,z)
                    let k = side < 0 ? -2 : 2
                    let p = edge(k), q = bend(k)
                    let light = col * (side < 0 ? 0.96 : 0.67)
                    triangle(p,q,mid,light)
                    triangle(mid,q,end,light*1.06)
                    triangle(mid,end,V(q.x,2*y-q.y,q.z),light*1.06)
                    triangle(mid,V(q.x,2*y-q.y,q.z),V(p.x,2*y-p.y,p.z),light)
                } else {
                    let l = V(x-half,y+side*d/2,z), r = V(x+half,y+side*d/2,z)
                    face(l,r,b,a,tint)
                    triangle(V(x+side*half,y-d/2,z),V(x+side*half,y+d/2,z),
                             V(x+side*ridge,y,z+h), (eastern ? col : plaster) * (side < 0 ? 0.87 : 0.64))
                    if detail {
                        let drop = V(0,0,0.036)
                        face(l-drop,r-drop,r,l,col*0.54)
                    }
                }
            }
            if detail {
                block(x,y,2*ridge+0.034,0.047,z+h-0.014,0.043,col*1.22)
            }
        }
        func house(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ h: Float, _ code: Int) {
            let hue = 0.87 + Float(code%4)*0.055
            let body = modern && code%3 == 0 ? glass*1.46 : plaster*hue
            let wall = w*0.86, depth = d*0.84
            let belfry = !modern && !eastern && h > 1
            if detail { paving(x+0.04,y+0.055,w*0.94,d*0.96,0.014,granite*0.66) }
            block(x,y,wall,depth,0,h,body)
            if modern {
                block(x,y,wall+0.044,depth+0.044,h,0.042,plaster)
                if detail {
                    let deck = h+0.042
                    if code == 2 {
                        for i in -1...1 {
                            block(x+Float(i)*w*0.22,y,w*0.19,d*0.49,deck,0.027,glass*0.87)
                        }
                    } else if code == 1 {
                        block(x+w*0.24,y-d*0.19,w*0.26,d*0.31,deck,0.074,granite*1.24)
                    } else {
                        block(x-w*0.16,y-d*0.09,w*0.34,d*0.36,deck,0.097,granite*1.24)
                        block(x+w*0.21,y+d*0.13,w*0.20,d*0.26,deck,0.055,glass)
                    }
                    if h > 0.65 {
                        block(x,y+depth/2+0.048,w*0.39,0.135,0.198,0.029,granite*1.15)
                        for side in [-1 as Float,1] {
                            block(x+side*wall*0.48,y,0.027,depth+0.02,0,h,plaster*0.84)
                        }
                    }
                }
            } else if belfry {
                let apex = V(x,y,h+d*0.56-0.016), r = w*0.56
                block(x,y,wall+0.089,depth+0.086,h-0.11,0.11,stone*1.12)
                let eaves = [V(x-r,y-r,h),V(x+r,y-r,h),V(x+r,y+r,h),V(x-r,y+r,h)]
                for i in 0..<4 {
                    let light = [1.17 as Float,0.67,0.85,1.01][i]
                    triangle(eaves[i],eaves[(i+1)%4],apex,tile*light)
                }
                if detail {
                    block(x,y,0.033,0.033,apex.z-0.058,0.087,ochre)
                    block(x,y,wall+0.048,depth+0.048,h*0.60,0.034,stone)
                    for sign in [-1 as Float,1] {
                        block(x+sign*wall/2,y,0.03,depth*0.24,h*0.65,h*0.21,timber*0.53,0.46)
                    }
                }
            } else {
                let color = eastern ? tile : (code.isMultiple(of: 3) ? tile*1.12 : V(0.67,0.345,0.21))
                roof(x,y,w,d,h-0.016,d*(eastern ? 0.38 : 0.56),color*hue)
                if detail && !eastern && code%2 == 0 {
                    block(x-w*0.29,y-d*0.19,0.095,0.11,h,0.52*d,stone*1.12)
                }
                if detail && w >= 0.95 {
                    let front = y+depth/2
                    block(x,front,w*0.84,0.033,h-0.082,0.048,timber)
                    for side in [-1 as Float,1] {
                        block(x+side*wall*0.465,front,0.038,0.052,0,h-0.027,timber)
                    }
                    if !eastern {
                        let l = x-wall*0.41, r = x+wall*0.41
                        let shade = code == 0 ? ochre : V(0.25,0.48,0.45)
                        face(V(l,front,h*0.77),V(r,front,h*0.77),
                             V(r,front+0.13,h*0.61),V(l,front+0.13,h*0.61),shade)
                    }
                }
            }
            let floors = belfry ? 2 : (modern ? max(1,Int(h/0.235)) : 1)
            let bays = modern ? 4 : 3
            for j in 0..<floors {
                let sill = (Float(j)+0.32)*h/Float(floors), top = sill+h*0.38/Float(floors)
                for i in 0..<bays where detail || (i == 1 && j == 0) {
                    let q = x+wall*((Float(i)+0.5)/Float(bays)-0.5)
                    let dx = wall*(modern ? 0.092 : 0.095)
                    let lamp: Float = (i+code+j*2)%4 == 0 ? 0.95 : 0.10
                    for side in [-1 as Float,1] {
                        let f = y+side*(depth/2+0.005)
                        face(V(q-dx,f,sill),V(q+dx,f,sill),V(q+dx,f,top),V(q-dx,f,top),
                             modern ? glass*0.75 : timber*0.64, lamp)
                    }
                }
                if detail && modern {
                    for side in [-1 as Float,1] {
                        let f = x+side*(wall/2+0.005), dy = depth*0.31
                        face(V(f,y-dy,sill),V(f,y+dy,sill),V(f,y+dy,top),V(f,y-dy,top),glass*0.79,0.07)
                    }
                }
            }
        }
        func tree(_ x: Float, _ y: Float, _ h: Float) {
            let bark = h*0.29, r = h*0.285
            if detail { block(x,y,0.047,0.047,0,bark+0.06,timber) }
            let a = V(x-r*0.13,y,h), b = V(x,y,detail ? bark : 0)
            let crown = [V(x-r,y,h*0.60),V(x,y-r,h*0.53),V(x+r,y,h*0.65),V(x,y+r,h*0.51)]
            for i in 0..<4 {
                face(crown[i],a,crown[(i+1)%4],b,V(0.21,0.35,0.23)*(i == 0 ? 1.23 : 0.9))
            }
        }

        // Narrow road ribbons and individual yards leave the ground visible right
        // through the settlement. Keep the four road exits clear in every style.
        paving(0,0,0.39,5.92,0.011,granite*1.22)
        paving(0,0,5.92,0.30,0.009,granite*1.13)
        for sign in [-1 as Float,1] {
            block(sign*0.396,2.24,0.232,0.34,0,0.50,granite)
            block(sign*0.385,2.428,0.086,0.066,0.32,0.106,ochre,1.08)
            if detail {
                paving(sign*0.213,0,0.025,5.53,0.012,plaster*0.94)
                paving(sign*1.44,sign*0.13,0.15,3.71,0.007,granite*1.07)
            }
        }
        block(0,2.24,1.06,0.36,0.50,0.11,modern ? glass : timber)
        if eastern {
            roof(0,2.24,1.35,0.65,0.60,0.30,tile*1.14)
            block(0,2.24,0.65,0.32,0.76,0.24,timber)
            roof(0,2.24,0.96,0.56,0.99,0.25,tile)
            if detail {
                for sign in [-1 as Float,1] {
                    block(sign*0.28,2.24,0.041,0.048,1.239,0.030,ochre)
                    block(sign*0.46,2.54,0.083,0.076,0.452,0.142,ochre,1.08)
                    for i in -1...1 {
                        block(Float(i)*0.19,2.24+sign*0.162,0.108,0.018,0.84,0.113,ochre,0.57)
                    }
                }
            }
            for sign in [-1 as Float,1] {
                block(sign*1.08,2.24,1.12,0.18,0,0.26,stone)
                block(sign*1.67,2.08,0.16,0.50,0,0.26,stone)
                if detail {
                    block(sign*1.08,2.24,1.12,0.21,0.26,0.047,tile)
                    block(sign*1.67,2.08,0.19,0.51,0.26,0.047,tile)
                }
            }
            // A tiled clan hall and two inward-facing courtyards, with a looser
            // fringe of workshops beyond the lane on the east.
            paving(-1.08,-1.32,1.52,1.57,0.006,clay*0.92)
            house(-1.08,-1.99,1.69,0.78,0.59,3)
            house(-1.64,-1.23,0.58,0.63,0.34,2)
            house(-0.53,-1.23,0.56,0.63,0.35,1)
            house(-1.08,-0.58,1.42,0.51,0.31,2)
            house(-2.29,-0.91,0.57,0.85,0.29,0)
            house(0.92,-1.58,1.17,0.66,0.46,2)
            house(1.97,-1.85,0.71,0.59,0.32,0)
            house(0.86,-0.69,1.08,0.62,0.37,1)
            house(1.92,-0.62,0.82,0.59,0.29,3)
            house(-0.86,0.66,1.14,0.63,0.42,1)
            house(-1.95,0.73,0.88,0.65,0.36,3)
            house(-0.94,1.58,1.23,0.52,0.33,2)
            house(0.85,0.71,1.04,0.65,0.33,0)
            house(1.95,0.59,0.73,0.49,0.28,1)
            house(0.89,1.55,1.12,0.53,0.36,3)
            tree(-1.09,-1.22,0.61)
            tree(1.69,1.27,0.63)
            tree(2.33,-1.21,0.48)
        } else if !modern {
            // Stone gate, a belfry, offset gables and a row of open stalls.
            roof(0,2.24,1.22,0.55,0.60,0.31,V(0.61,0.32,0.20))
            for sign in [-1 as Float,1] {
                block(sign*0.42,2.24,0.28,0.383,0.45,0.05,stone*1.23)
                block(sign*0.85,2.24,0.63,0.16,0,0.16,stone*1.04)
            }
            paving(0.99,0.87,1.53,1.22,0.006,clay*0.93)
            house(-1.03,-0.72,1.42,0.82,0.57,0)
            house(-0.66,-1.83,0.68,0.76,1.18,3)
            house(-1.63,-1.75,1.05,0.66,0.39,2)
            house(-2.25,-0.73,0.80,0.63,0.35,1)
            house(0.78,-0.62,0.95,0.71,0.54,1)
            house(1.87,-0.74,1.09,0.79,0.41,2)
            house(1.26,-1.63,1.35,0.69,0.48,0)
            house(-0.79,0.72,0.88,0.74,0.56,2)
            house(-1.88,0.62,1.08,0.62,0.29,4)
            house(-1.38,1.59,1.49,0.77,0.37,1)
            house(-2.38,1.47,0.42,0.60,0.28,3)
            house(2.17,0.94,0.75,0.93,0.38,2)
            house(1.26,1.91,1.06,0.72,0.31,1)
            for i in 0..<3 {
                let x = 0.51+Float(i)*0.47
                let hue = [ochre, V(0.26,0.52,0.51), V(0.73,0.36,0.25)][i]
                block(x,0.66,0.35,0.26,0,0.16,timber)
                roof(x,0.66,0.43,0.44,0.30,0.105,hue)
                if detail {
                    for sign in [-1 as Float,1] { block(x+sign*0.14,0.66,0.03,0.04,0.15,0.20,timber) }
                    block(x,0.84,0.08,0.07,0.22,0.11,ochre,0.93)
                }
            }
            tree(0.66,1.33,0.61)
            tree(-1.98,-2.42,0.49)
            tree(2.01,-1.73,0.58)
        } else {
            // A station canopy and set-back office slabs frame a tree-lined square.
            block(0,2.24,1.31,0.51,0.61,0.065,plaster)
            paving(-1.06,0.97,1.53,1.26,0.006,granite*1.59)
            house(-0.84,-0.77,1.01,0.90,1.45,0)
            house(-1.94,-0.81,0.96,0.98,0.69,1)
            house(-1.28,-1.91,1.65,0.77,0.84,2)
            house(0.82,-0.69,1.04,0.75,1.07,2)
            house(1.93,-0.62,0.92,0.71,0.54,1)
            house(1.11,-1.64,1.41,0.82,0.65,3)
            house(2.12,-1.72,0.52,0.82,0.37,1)
            house(-2.09,0.91,0.94,1.12,0.61,2)
            house(-1.09,1.84,1.44,0.47,0.38,1)
            house(0.83,0.82,1.09,0.98,0.76,3)
            house(1.94,0.78,0.90,0.89,0.42,2)
            house(1.32,1.74,1.34,0.57,0.55,1)
            for i in 0..<3 { tree(-0.55-Float(i)*0.38,0.62,0.52) }
            if detail {
                block(-0.84,-0.77,0.042,0.042,1.49,0.34,granite)
                block(-0.84,-0.77,0.052,0.052,1.83,0.045,ochre,0.85)
                for i in 0..<5 {
                    let y = Float(i-2)*0.066
                    for sign in [-1 as Float,1] { paving(sign*0.34,y,0.13,0.03,0.016,plaster) }
                }
            }
        }
        return out
    }
}
