import Foundation

extension PalaceMesh {
    /// The renderer instances the centre and outskirts separately so small
    /// and medium towns share the inner geometry on the GPU.
    static func outerWard(variant: Int, detail: Bool) -> [Vertex] {
        let ward = TownKit(detail: detail)
        ward.outerStreets(variant)
        return ward.vertices
    }

    static func mediumTown(variant: Int, detail: Bool) -> [Vertex] {
        let inner = variant < 3 ? town(variant: variant, detail: detail)
                                : culturalTown(variant: variant, detail: detail)
        return inner + outerWard(variant: variant, detail: detail)
    }

    /// Shared streets for the military overlay. Lots are local to each kit and do
    /// not imply a new city, passable road, waterway or place of worship.
    static func culturalTown(variant: Int, detail: Bool) -> [Vertex] {
        let town = TownKit(detail: detail)
        town.streets(variant)
        switch variant {
        case 4: town.castleTown()
        case 5: town.courtyardMarket()
        case 6: town.forum()
        case 7: town.longhouses()
        case 8: town.steppeStation()
        case 9: town.bazaar()
        case 10: town.terraces()
        case 11: town.steppedPlaza()
        case 12: town.plateauFort()
        case 13: town.raisedLanes()
        case 14: town.gabledWarehouses()
        case 15: town.gardenCourts()
        default: return PalaceMesh.town(variant: 1, detail: detail)
        }
        return town.vertices
    }
}

/// Built only when the shared meshes are prepared. All lengths use the same
/// east, south, up axes as the palace. No random sampling or per-frame work.
private final class TownKit {
    typealias V = PalaceMesh.V
    typealias Vertex = PalaceMesh.Vertex
    let detail: Bool
    var vertices = [Vertex]()

    private let stone = PalaceMesh.stone, timber = PalaceMesh.timber, tile = PalaceMesh.tile
    private let ochre = PalaceMesh.ochre, clay = PalaceMesh.clay
    private let plaster = V(0.91, 0.85, 0.72), brick = V(0.68, 0.30, 0.17)
    private let cedar = V(0.32, 0.20, 0.14), pine = V(0.23, 0.39, 0.28)
    private let blue = V(0.23, 0.49, 0.51), straw = V(0.73, 0.55, 0.30)
    private let sides: [Float] = [-1, 1]

    init(detail: Bool) {
        self.detail = detail
        vertices.reserveCapacity(detail ? 4800 : 1200)
    }

    private func tri(_ a: V, _ b: V, _ c: V, _ color: V, glow: Float = 0, ground: Float = 0) {
        let paint = SIMD4<Float>(color, ground)
        vertices.append(Vertex(site: SIMD4(a, glow), paint: paint))
        vertices.append(Vertex(site: SIMD4(b, glow), paint: paint))
        vertices.append(Vertex(site: SIMD4(c, glow), paint: paint))
    }

    private func face(_ a: V, _ b: V, _ c: V, _ d: V, _ color: V, glow: Float = 0, ground: Float = 0) {
        tri(a,b,c,color,glow: glow, ground: ground)
        tri(a,c,d,color,glow: glow, ground: ground)
    }

    private func yard(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ color: V, z: Float = 0.006) {
        face(V(x-w/2,y-d/2,z), V(x+w/2,y-d/2,z), V(x+w/2,y+d/2,z), V(x-w/2,y+d/2,z),color,ground: 1)
    }

    /// A reduced upper footprint forms a batter on a stone base or terrace.
    private func block(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ z: Float, _ h: Float,
                       _ color: V, taper: Float = 1, glow: Float = 0, capped: Bool = true) {
        let a = w/2, b = d/2, u = a*taper, v = b*taper, t = z+h
        let nw = V(x-u,y-v,t), ne = V(x+u,y-v,t), se = V(x+u,y+v,t), sw = V(x-u,y+v,t)
        // Ground only large walls. Two narrow, stepped shadow strips let the
        // terrain remain visible between buildings without a town-sized slab.
        if detail && z == 0 && w > 0.34 && d > 0.29 && h > 0.25 {
            for (reach, level, tint) in [(0.29 as Float,0.007 as Float,stone*0.84),(0.14,0.008,stone*0.67)] {
                let offset = V(reach*h*0.68,reach*h,0)
                let e = V(x+a,y-b,level), s = V(x-a,y+b,level), corner = V(x+a,y+b,level)
                face(e,e+offset,corner+offset,corner,tint*0.93)
                face(corner,corner+offset,s+offset,s,tint)
            }
        }
        face(V(x-a,y-b,z),V(x+a,y-b,z),ne,nw,color*0.96,glow: glow)
        face(V(x+a,y-b,z),V(x+a,y+b,z),se,ne,color*0.61,glow: glow)
        face(V(x+a,y+b,z),V(x-a,y+b,z),sw,se,color*0.74,glow: glow)
        face(V(x-a,y+b,z),V(x-a,y-b,z),nw,sw,color*0.86,glow: glow)
        if capped { face(nw,ne,se,sw,color,glow: glow) }
    }

    /// A ridge may run parallel or perpendicular to the street.
    private func roof(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ z: Float, _ h: Float,
                      _ color: V, ridge: Float = 0.68, across: Bool = false) {
        let a = (across ? d : w)/2, b = (across ? w : d)/2
        func at(_ u: Float, _ v: Float, _ t: Float) -> V {
            across ? V(x-v,y+u,z+t) : V(x+u,y+v,z+t)
        }
        let l = at(-ridge*a,0,h), r = at(ridge*a,0,h)
        for sign in sides {
            let p = at(-a,sign*b,0), q = at(a,sign*b,0)
            let lit = across ? sign > 0 : sign < 0
            face(p,q,r,l,color*(lit ? 1.11 : 0.79))
            tri(at(sign*a,-b,0), at(sign*a,b,0),sign < 0 ? l : r,color*(sign < 0 ? 0.94 : 0.67))
            if detail {
                let drop = V(0,0,0.028)
                face(p-drop,q-drop,q,p,color*0.56)
            }
        }
        if detail {
            let length = 2*ridge*a+0.018
            block(x,y,across ? 0.036 : length,across ? length : 0.036,z+h-0.016,0.032,color*1.04)
        }
    }

    /// Polygonal drums, tent roofs, domes and crowns. A zero upper radius is a
    /// single apex, with one triangle per side and no collapsed faces.
    private func ring(_ x: Float, _ y: Float, _ z: Float, _ h: Float, _ r: Float, _ top: Float,
                      _ color: V, count: Int, close: Bool = false) {
        func point(_ i: Int, _ radius: Float, _ height: Float) -> V {
            let t = Float(i % count)*2*Float.pi/Float(count)
            return V(x+radius*cos(t), y+radius*sin(t),height)
        }
        for i in 0..<count {
            let a = point(i,r,z), b = point(i+1,r,z)
            let c = point(i+1,top,z+h), d = point(i,top,z+h)
            let theta = (Float(i)+0.5)*2*Float.pi/Float(count)
            let lit = color*(0.86 - 0.13*cos(theta) - 0.12*sin(theta))
            if top == 0 {
                tri(a,b,c,lit)
            } else {
                face(a,b,c,d,lit)
                if close { tri(d,c,V(x,y,z+h),color) }
            }
        }
    }

    private func openings(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ z: Float,
                          _ h: Float, bays: Int = 3) {
        let n = detail ? bays : 1
        for i in 0..<n {
            let u = x + ((Float(i)+0.5)/Float(n)-0.5)*w*0.86
            let a = min(0.073,w*0.24/Float(n))
            let base = z+h*(i == n/2 ? 0.02 : 0.29), top = z+h*0.73
            let glow: Float = i == n/2 ? 0.76 : (i.isMultiple(of: 2) ? 0.36 : 0.08)
            for side in sides where detail || side > 0 {
                let v = y + side*(d/2+0.004)
                face(V(u-a,v,base),V(u+a,v,base),V(u+a,v,top),V(u-a,v,top),cedar*0.75,glow: glow)
            }
        }
    }

    private func house(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ h: Float,
                       walls: V, tiles: V, rise: Float, base: Float = 0, across: Bool = false) {
        block(x,y,w*0.88,d*0.86,base,h,walls)
        openings(x,y,w*0.88,d*0.86,base,h)
        roof(x,y,w,d,base+h,rise,tiles,across: across)
        if detail {
            block(x,y,w*0.90,d*0.88,base+h*0.81,h*0.08,tiles*0.73)
        }
    }

    private func tree(_ x: Float, _ y: Float, _ height: Float, palm: Bool = false) {
        if detail { block(x,y,0.042,0.042,0,height*0.73,cedar) }
        if palm {
            let tip = V(x,y,height*0.82)
            if !detail { block(x,y,0.05,0.05,0,tip.z,cedar) }
            for i in 0..<7 {
                let t = Float(i)*2*Float.pi/7
                let extent = V(cos(t),sin(t),0)*height*0.34
                let rib = V(-extent.y,extent.x,0)*0.20
                let outer = tip+extent-V(0,0,height*0.15)
                let center = tip+extent*0.52+V(0,0,height*0.08)
                face(tip,center-rib,outer,center+rib,pine*(i.isMultiple(of: 2) ? 1.22 : 0.91))
            }
        } else {
            let base = detail ? height*0.22 : 0
            ring(x,y,base,height-base,height*0.32,0,pine,count: 6)
            if detail { ring(x,y,height*0.52,height*0.57,height*0.24,0,pine*1.11,count: 7) }
        }
    }

    /// Outer craft lanes. The south quay stays open between the two gardens.
    /// Unlike a scaled-up village, these blocks have a second street network.
    func outerStreets(_ style: Int) {
        let road = (style == 8 ? clay : stone)*1.14
        let east = [0,4,13,15].contains(style)
        let terrace = [2,5,9,11,12].contains(style)
        let steep = [1,7,14].contains(style)
        let eaves = east ? tile : (style == 7 || style == 10 ? straw : brick)
        let wall = style == 7 || style == 13 ? timber*1.24 : (style == 14 ? brick : plaster)
        func workshop(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ h: Float, _ n: Int) {
            let tint: Float = 0.85 + Float((style + n) % 4)*0.06
            if terrace {
                let trim = style == 12 ? brick : (style == 2 ? tile : blue)
                let height = style == 2 ? h*1.8 : h
                flatHouse(x,y,w-0.068,d-0.068,height,(style == 11 ? clay : wall)*tint,trim: trim)
                if n == 0 || n == 5 {
                    if style == 5 || style == 9 {
                        ring(x,y,height,0.19,0.26,0.15,trim,count: detail ? 12 : 6)
                        ring(x,y,height+0.19,0.085,0.15,0,trim*1.1,count: detail ? 12 : 6)
                    } else {
                        block(x,y,w*0.62,d*0.58,height,0.25,trim,taper: 0.91)
                    }
                }
            } else if style == 8 {
                let r = min(w,d)*0.45, segments = detail ? 10 : 6
                ring(x,y,0,0.26,r,r,plaster*tint,count: segments)
                ring(x,y,0.26,0.185,r*1.05,0.075,clay*1.18,count: segments,close: true)
                if detail {
                    ring(x,y,0.20,0.035,r+0.004,r+0.004,n%2 == 0 ? brick : blue,count: segments)
                    block(x,y+r,0.14,0.046,0,0.20,cedar,glow: 0.6)
                }
            } else {
                let high = steep && n.isMultiple(of: 2)
                let shade = style == 14 && high ? tile : eaves
                house(x,y,w,d,h*(high ? 1.34 : 1),walls: wall*tint,tiles: shade*tint,
                      rise: steep ? 0.34 : (east ? 0.19 : 0.24),across: d > w || style == 14)
            }
        }
        for s in sides {
            yard(0,s*3.56,0.39,1.20,road,z: 0.011)
            yard(s*3.56,0,1.20,0.30,road*0.96,z: 0.009)
            yard(s*2.91,-0.12,0.22,5.40,road*0.89,z: 0.006)
            yard(s*1.58,-2.93,2.85,0.19,road*0.94,z: 0.005)
            yard(s*2.02,2.94,1.80,0.18,road*0.92,z: 0.005)
            let stagger: Float = s < 0 ? 0.11 : 0
            workshop(s*0.90,-3.55,1.19,0.80,0.53+stagger,0)
            workshop(s*2.06,-3.44,0.86,0.69,0.35,1)
            workshop(s*3.46,-1.94,0.75,1.06,0.37,2)
            workshop(s*3.58,-0.84,0.87,0.91,0.46+stagger,3)
            workshop(s*3.51,0.77,0.81,0.89,0.42,4)
            if s > 0 && !terrace {
                yard(3.46,1.92,0.84,1.11,clay*0.98)
                stall(3.46,1.64,blue)
                stall(3.46,2.19,brick)
            } else {
                workshop(s*3.41,1.95,0.73,1.03,0.51,5)
            }
            workshop(s*2.29,3.40,0.84,0.64,0.36,6)
            tree(s*2.83,-2.72,0.78,palm: style == 5 || style == 9)
            tree(s*2.89,2.70,0.64,palm: style == 5 || style == 9)
            if detail {
                tree(s*2.98,3.22,0.46)
                block(s*0.37,-3.94,0.10,0.10,0,0.42,cedar)
                block(s*0.37,-3.94,0.12,0.12,0.42,0.10,ochre,glow: 1.1)
            }
        }
    }

    /// South entry leaves 0.60 open at ground level and a clear apron from
    /// y=2.52 to the shore. The four exits match the standard town mesh.
    func streets(_ variant: Int) {
        let road = (variant == 8 ? clay : stone)*1.14
        yard(0,0,0.39,5.92,road,z: 0.011)
        yard(0,0,5.92,0.30,road*0.96,z: 0.009)
        let wood = [4,7,8,13,15].contains(variant)
        let pier = wood ? cedar : stone
        for side in sides {
            let x = 0.38*side
            block(x,2.22,0.16,0.19,0,0.53,pier)
            block(x,2.325,0.073,0.053,0.30,0.116,ochre,glow: 1.0)
            if detail {
                block(x,2.22,0.195,0.21,0.46,0.055,wood ? timber : plaster)
                yard(side*0.211,0,0.022,5.56,road*1.08,z: 0.013)
            }
        }
        if variant == 8 {
            for sign in sides { block(sign*0.38,2.22,0.075,0.08,0.53,0.23,timber) }
        } else {
            block(0,2.22,1.03,0.23,0.53,0.095,pier)
            if [4,7,13,15].contains(variant) {
                roof(0,2.22,1.14,0.48,0.625,0.23,variant == 7 || variant == 13 ? straw : tile)
            } else {
                block(0,2.22,1.12,0.29,0.625,0.055,variant == 11 ? brick : plaster)
            }
        }
    }

    /// Stone batter and a stepped keep face an L-shaped approach. The long
    /// storefronts and the short lanes are offset from the inner compound.
    func castleTown() {
        let x: Float = -1.35, y: Float = -1.43
        block(x,y,1.80,1.57,0,0.36,stone*0.86,taper: 0.82)
        for i in 0..<3 {
            let w = 1.50-Float(i)*0.31, d = w*0.81, z = 0.36+Float(i)*0.405
            block(x,y,w*0.81,d*0.83,z,0.28,plaster)
            openings(x,y,w*0.81,d*0.83,z,0.28,bays: 5)
            roof(x,y,w,d,z+0.28,0.30,tile,ridge: 0.53)
            if detail {
                block(x,y,w*0.82,d*0.84,z+0.022,0.045,cedar)
                for side in sides {
                    block(x+side*w*0.267,y,0.04,0.066,z+0.568,0.067,ochre)
                }
            }
        }
        for i in 0..<4 {
            let a = Float(i)
            block(-0.77,-0.375-a*0.083,0.43,0.092,0,0.09*(a+1),stone*1.14)
        }
        for i in 0..<3 {
            let x = 0.66+Float(i)*0.665
            house(x,-1.94,0.63,1.09,0.46,walls: plaster,tiles: tile,rise: 0.26,across: true)
            house(x,-0.79,0.63,0.88,0.32,walls: clay,tiles: tile*1.18,rise: 0.22,across: true)
            if detail {
                for j in -2...2 {
                    block(x+Float(j)*0.09,-0.401,0.025,0.026,0,0.26,cedar)
                }
            }
        }
        for side in sides {
            house(side*1.02,0.67,1.30,0.65,0.38,walls: plaster,tiles: tile,rise: 0.23)
            house(side*1.42,1.61,1.44,0.72,0.41,walls: timber,tiles: tile*1.12,rise: 0.30)
            tree(side*2.09,0.69,0.78)
        }
        tree(-1.91,-0.49,0.51)
        tree(-2.39,-1.98,0.62)
    }

    private func flatHouse(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ h: Float,
                           _ color: V, trim: V) {
        block(x,y,w,d,0,h,color)
        openings(x,y,w,d,0,h)
        if detail {
            for side in sides {
                block(x,y+side*(d/2-0.021),w,0.042,h,0.074,color*0.94)
                block(x+side*(w/2-0.021),y,0.042,d-0.084,h,0.074,trim)
            }
            block(x,y,w+0.032,d+0.032,h-0.049,0.034,trim)
        }
    }

    private func stall(_ x: Float, _ y: Float, _ color: V) {
        block(x,y,0.39,0.30,0,0.16,cedar)
        for i in 0..<(detail ? 5 : 1) {
            let w: Float = detail ? 0.10 : 0.50
            let l = x-0.25+Float(i)*w, r = l+w
            let tint = i.isMultiple(of: 2) ? color : plaster
            face(V(l,y-0.19,0.46),V(r,y-0.19,0.46),V(r,y+0.22,0.35),V(l,y+0.22,0.35),tint)
            if detail {
                face(V(l,y+0.22,0.35),V(r,y+0.22,0.35),V(r,y+0.22,0.30),V(l,y+0.22,0.30),tint*0.83)
            }
        }
        for sign in sides { block(x+sign*0.168,y-0.13,0.027,0.032,0.16,0.29,timber) }
    }

    /// Low connected roof terraces wrap an open patio. A shaded souk faces
    /// another court with a faceted bath-house dome, without a religious marker.
    func courtyardMarket() {
        let sand = clay*1.11
        yard(-1.37,-1.29,1.90,1.81,clay)
        flatHouse(-1.37,-2.02,1.98,0.62,0.54,sand,trim: straw)
        flatHouse(-2.04,-1.14,0.64,1.10,0.72,plaster,trim: stone)
        flatHouse(-0.66,-1.02,0.56,1.31,0.41,clay,trim: stone)
        flatHouse(-1.59,-0.54,0.89,0.37,0.35,plaster,trim: straw)
        tree(-1.32,-1.24,0.87,palm: true)
        flatHouse(1.16,-1.55,1.36,1.36,0.62,sand,trim: blue)
        let n = detail ? 16 : 8
        ring(1.16,-1.55,0.62,0.16,0.51,0.51,plaster,count: n)
        ring(1.16,-1.55,0.78,0.28,0.51,0.43,blue,count: n)
        ring(1.16,-1.55,1.06,0.20,0.43,0.23,blue*1.08,count: n)
        ring(1.16,-1.55,1.26,0.065,0.23,0,blue*1.16,count: n)
        flatHouse(2.19,-1.13,0.56,1.54,0.38,clay,trim: straw)
        flatHouse(1.08,-0.57,1.41,0.46,0.28,plaster,trim: stone)
        yard(1.44,1.24,2.10,1.70,sand)
        for i in 0..<3 {
            let x = 0.63+Float(i)*0.58
            stall(x,0.61,[brick,blue,ochre][i])
            stall(x,1.49,[ochre,brick,blue][i])
        }
        flatHouse(-1.66,0.70,1.46,0.62,0.45,sand,trim: brick)
        flatHouse(-1.91,1.61,0.95,1.07,0.34,plaster,trim: stone)
        flatHouse(-0.88,1.50,0.88,0.78,0.60,clay,trim: straw)
        tree(2.28,1.56,0.86,palm: true)
        tree(-0.58,0.69,0.67,palm: true)
    }

    private func colonnade(_ x: Float, _ y: Float, _ w: Float, _ d: Float,
                           _ z: Float, _ h: Float, _ bays: Int, _ color: V) {
        for i in 0..<bays {
            let q = x+w*(Float(i)/Float(bays-1)-0.5)*0.86
            for sign in sides {
                let r = y+sign*d*0.36
                block(q,r,0.077,0.077,z,h,plaster,taper: 0.81)
                if detail {
                    block(q,r,0.106,0.106,z+h-0.066,0.066,plaster)
                    block(q,r,0.116,0.116,z,0.054,stone*1.19)
                }
            }
        }
        block(x,y,w,d,z+h,0.091,color)
    }

    /// A public square, portico, stepped speaker's platform and an offset
    /// residential block. The square is paved separately from the roads.
    func forum() {
        yard(-1.35,-1.45,2.05,2.20,plaster*0.87)
        block(-1.36,-1.68,1.86,1.16,0,0.14,stone*1.21)
        colonnade(-1.36,-1.68,1.73,1.06,0.14,0.63,5,plaster)
        roof(-1.36,-1.68,1.87,1.15,0.861,0.32,brick,ridge: 1)
        for i in 0..<3 { block(-1.36,-0.85-Float(i)*0.10,1.21,0.10,0,0.04*Float(i+1),stone*1.17) }
        yard(1.37,-1.42,2.07,2.10,clay*1.03)
        colonnade(1.39,-2.13,1.93,0.50,0,0.39,5,plaster)
        roof(1.39,-2.13,1.98,0.57,0.481,0.20,brick*1.10)
        block(1.29,-1.12,0.61,0.46,0,0.16,stone)
        block(1.29,-1.12,0.19,0.19,0.16,0.78,plaster,taper: 0.70)
        block(1.29,-1.12,0.24,0.24,0.94,0.12,ochre)
        for i in 0..<2 {
            let y = 0.69+Float(i)*0.95
            house(-1.26,y,1.76,0.70,0.49,walls: plaster,tiles: brick,rise: 0.23)
            house(0.93,y,1.10,0.76,0.39,walls: clay,tiles: brick*0.93,rise: 0.26)
        }
        house(2.03,1.21,0.76,1.72,0.44,walls: plaster,tiles: brick,rise: 0.25,across: true)
        tree(2.04,-0.69,0.78)
        tree(-2.34,1.07,0.56)
    }

    func longhouses() {
        func hall(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ h: Float, _ thatch: V) {
            let height = d*0.66
            block(x,y,w*0.92,d*0.80,0,h,timber)
            openings(x,y,w*0.92,d*0.80,0,h,bays: 5)
            roof(x,y,w,d,h,height,thatch,ridge: 0.92)
            for sign in sides {
                let end = x+sign*w*0.46
                block(end,y,0.058,0.059,h+height-0.058,0.19,cedar)
                if detail {
                    for i in -2...2 {
                        let u = x+Float(i)*w*0.21
                        block(u,y+sign*d*0.41,0.047,0.046,0,h,cedar)
                        let beam = V(0.023,0,0)
                        let a = V(u,y+sign*d*0.50,h+0.009), b = V(u,y,h+height+0.01)
                        face(a-beam,a+beam,b+beam,b-beam,cedar*1.21)
                    }
                }
            }
        }
        hall(-1.47,-1.45,2.19,1.23,0.52,straw*0.83)
        hall(1.33,-0.86,1.98,0.88,0.36,pine*0.87)
        hall(1.12,-1.94,1.43,0.79,0.32,straw)
        hall(-1.03,0.82,1.39,0.91,0.31,straw*0.88)
        hall(-1.47,1.84,1.74,0.88,0.32,pine)
        hall(1.56,1.48,1.72,1.02,0.37,straw)
        for sign in sides {
            tree(sign*2.36,-0.52,0.64)
            tree(sign*2.20,-2.20,0.81)
            tree(sign*1.99,0.55,0.68)
        }
        if detail {
            for i in 0..<5 {
                let x = 0.54+Float(i)*0.221
                block(x,0.50,0.15,0.28,0,0.125,cedar)
                block(x,0.50,0.15,0.28,0.127,0.125,timber)
            }
        }
    }

    /// Fixed timber posting house and stock enclosure, with felt dwellings
    /// arranged around two small courts. Neither lot is a simulated camp.
    func steppeStation() {
        func ger(_ x: Float, _ y: Float, _ r: Float, _ band: V) {
            let n = detail ? 14 : 7, h = r*0.77
            ring(x,y,0,h,r,r,plaster,count: n)
            ring(x,y,h,r*0.51,r*1.04,r*0.21,plaster*1.02,count: n)
            ring(x,y,h+r*0.51,r*0.086,r*0.21,r*0.18,cedar,count: n,close: true)
            if detail {
                for t: Float in [0.13,0.78] { ring(x,y,h*t,h*0.09,r+0.006,r+0.006,band,count: n) }
            }
            block(x,y+r*0.95,r*0.43,r*0.16,0,h*0.86,band)
            if detail {
                openings(x,y+r*0.95,r*0.43,r*0.16,0,h*0.86,bays: 1)
                for i in 0..<n {
                    let angle = 2*Float.pi*Float(i)/Float(n)
                    let radial = V(cos(angle),sin(angle),0)
                    let width = V(-radial.y,radial.x,0)*0.009
                    let foot = V(x,y,h+0.006) + radial*(r*1.04)
                    let head = V(x,y,h+r*0.51+0.006) + radial*(r*0.21)
                    face(foot-width,foot+width,head+width,head-width,stone*0.92)
                }
            }
        }
        ger(-1.26,-1.22,0.78,brick)
        ger(-2.11,-2.12,0.385,blue)
        ger(-0.73,-2.28,0.35,brick)
        ger(-2.26,-0.61,0.36,ochre)
        ger(0.90,0.84,0.46,blue)
        ger(1.95,0.86,0.48,brick)
        ger(1.49,1.87,0.48,blue)
        house(1.40,-1.81,1.88,0.96,0.46,walls: timber,tiles: tile,rise: 0.34)
        house(1.96,-0.79,0.84,0.72,0.32,walls: clay,tiles: straw,rise: 0.22)
        yard(-1.51,1.18,1.71,1.52,clay*0.85)
        for side in sides {
            block(-1.51+side*0.85,1.20,0.047,1.55,0,0.19,cedar)
            block(-1.51,1.20+side*0.77,1.65,0.046,0,0.19,cedar)
            if detail {
                for i in -3...3 {
                    block(-1.51+side*0.85,1.20+Float(i)*0.24,0.066,0.052,0,0.27,timber)
                }
            }
        }
        if detail {
            for i in -1...1 { block(-1.77+Float(i)*0.19,0.71,0.16,0.31,0,0.21,straw) }
        }
    }

    /// Shop courts and an upper pavilion frame a stepped square. The steps
    /// face the market itself; only the separate waterfront kit can add a quay.
    func bazaar() {
        let rose = V(0.76,0.43,0.32)
        yard(-1.34,-1.36,2.07,2.04,clay)
        flatHouse(-1.31,-1.56,1.67,1.36,0.65,rose,trim: plaster)
        colonnade(-1.31,-1.56,1.26,0.92,0.65,0.39,4,plaster)
        let n = detail ? 16 : 8
        ring(-1.31,-1.56,1.131,0.16,0.31,0.38,brick,count: n)
        ring(-1.31,-1.56,1.291,0.19,0.38,0.29,rose,count: n)
        ring(-1.31,-1.56,1.481,0.24,0.29,0,rose*1.11,count: n)
        for i in 0..<4 {
            block(-1.31,-0.43-Float(i)*0.12,0.79,0.12,0,0.13*Float(i+1),plaster*0.91)
        }
        flatHouse(0.89,-2.05,0.93,0.67,0.82,straw,trim: brick)
        flatHouse(1.85,-1.87,0.87,1.02,0.51,plaster,trim: rose)
        flatHouse(2.05,-0.86,0.64,0.86,0.65,rose,trim: ochre)
        yard(1.04,-0.90,1.25,1.12,clay*1.05)
        tree(1.13,-1.03,0.97,palm: true)
        for side in sides {
            let shades = [blue,brick,ochre]
            for i in 0..<3 {
                stall(side*(0.63+Float(i)*0.61),0.65,shades[side < 0 ? i : 2-i])
            }
            flatHouse(side*1.24,1.60,1.23,0.63,0.40,side < 0 ? rose : clay,trim: plaster)
            tree(side*2.20,1.55,0.90,palm: true)
        }
    }

    /// Terraces follow the slope in three runs with a continuous side stair.
    /// Pitched straw roofs distinguish the highland dwellings from the plaza.
    func terraces() {
        let rock = V(0.53,0.51,0.43)
        for i in 0..<3 {
            let t = Float(i), z = 0.215*t, w = 1.94-t*0.21, d = 2.13-t*0.54
            let y = -1.39-t*0.21
            block(-1.30,y,w,d,z,0.215,rock*(1+t*0.09),taper: 0.94)
            if detail {
                for j in -3...3 {
                    block(-1.30+Float(j)*w*0.127,y+d*0.491,w*0.115,0.034,z+0.053,0.080,stone)
                }
            }
        }
        house(-1.30,-1.82,1.34,0.90,0.42,walls: stone,tiles: straw,rise: 0.57,base: 0.645)
        for i in 0..<9 {
            block(-2.42,-0.39-Float(i)*0.161,0.27,0.161,0,0.071*Float(i+1),stone*1.03)
        }
        for i in 0..<3 {
            let y = -0.66-Float(i)*0.72, z = Float(3-i)*0.119
            block(1.41,y,1.97,0.69,0,z,rock,taper: 0.94)
            house(1.40,y,1.62,0.61,0.27,walls: stone,tiles: straw,rise: 0.33,base: z)
        }
        for side in sides {
            yard(side*1.46,1.22,1.86,1.76,stone*1.08)
            house(side*1.38,0.72,1.68,0.67,0.35,walls: rock,tiles: straw*0.97,rise: 0.36)
            house(side*1.99,1.69,0.73,1.04,0.31,walls: stone,tiles: straw,rise: 0.44,across: true)
            block(side*1.05,1.93,0.89,0.14,0,0.17,rock)
            if detail {
                for i in 0..<3 {
                    let x = side*(0.73+Float(i)*0.28)
                    block(x,1.56,0.21,0.24,0,0.15,clay)
                    roof(x,1.56,0.23,0.28,0.15,0.15,straw)
                }
            }
        }
    }

    /// Paired upper rooms, an open stair and perimeter galleries. The plaza
    /// has no artificial lake or bridge and leaves the underlying land intact.
    func steppedPlaza() {
        let lime = V(0.83,0.79,0.65)
        yard(-1.37,-1.44,2.14,2.29,lime*0.89)
        for i in 0..<4 {
            let t = Float(i), w = 1.97-t*0.234, d = 1.60-t*0.241, z = t*0.225
            block(-1.36,-1.63,w,d,z,0.225,lime*0.93,taper: 0.88)
            if detail {
                block(-1.36,-1.63,w*0.94,d*0.94,z+0.173,0.049,brick*1.03)
            }
        }
        for side in sides {
            let x = -1.36+side*0.286
            block(x,-1.63,0.48,0.62,0.90,0.46,lime)
            openings(x,-1.63,0.48,0.62,0.90,0.46,bays: 1)
            block(x,-1.63,0.53,0.68,1.36,0.125,side < 0 ? brick : blue,taper: 0.81)
            block(x,-1.76,0.42,0.12,1.485,0.22,lime)
        }
        let stairs = detail ? 12 : 5
        let run = 0.93/Float(stairs)
        for i in 0..<stairs {
            block(-1.36,-0.40-(Float(i)+0.5)*run,0.61,run,0,0.90*Float(i+1)/Float(stairs),lime)
        }
        yard(1.44,-1.29,2.01,1.96,lime*0.83)
        flatHouse(1.44,-2.01,1.99,0.52,0.47,lime,trim: brick)
        flatHouse(2.17,-0.99,0.52,1.42,0.38,lime,trim: blue)
        block(1.12,-1.10,0.58,0.58,0,0.26,brick,taper: 0.72)
        block(1.12,-1.10,0.50,0.50,0.26,0.09,stone)
        for side in sides {
            house(side*0.88,0.80,0.99,0.88,0.29,walls: lime,tiles: straw,rise: 0.47)
            house(side*1.95,0.86,0.92,0.94,0.34,walls: clay,tiles: straw,rise: 0.45)
            flatHouse(side*1.55,1.76,1.64,0.53,0.39,lime,trim: brick)
            tree(side*2.51,1.68,0.65,palm: true)
        }
    }
}

private extension TownKit {
    /// Battered white towers rise above a zigzag stair. Recesses follow each
    /// wall's slope, so the upper row does not float in front of the parapet.
    func plateauFort() {
        let earth = V(0.52,0.20,0.15)
        func tower(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ z: Float, _ h: Float, _ color: V) {
            block(x,y,w,d,z,h,color,taper: 0.83)
            block(x,y,w*0.91,d*0.91,z+h,0.088,earth)
            block(x,y,w*0.94,d*0.94,z+h+0.088,0.038,plaster)
            let rows = detail && h > 0.72 ? 3 : 1
            let bays = detail ? 4 : 2
            for j in 0..<rows {
                let lo = (0.26+Float(j))/Float(rows), hi = lo+0.42/Float(rows)
                for i in 0..<bays {
                    let u = x+w*((Float(i)+0.5)/Float(bays)-0.5)*0.81
                    for s in sides where detail || s > 0 {
                        func slit(_ t: Float, _ dx: Float) -> V {
                            V(u+dx,y+s*(0.5*d*(1-0.17*t)+0.004),z+h*t)
                        }
                        let a = w*0.05
                        face(slit(lo,-a),slit(lo,a),slit(hi,a*1.26),slit(hi,-a*1.26),cedar,
                             glow: (i+j).isMultiple(of: 3) ? 0.61 : 0.08)
                    }
                }
            }
            if detail {
                for side in sides {
                    block(x+side*w*0.36,y,w*0.087,d*0.82,z+h+0.126,0.061,stone)
                }
            }
        }
        block(-1.46,-1.41,2.16,1.99,0,0.35,stone,taper: 0.92)
        tower(-1.39,-1.78,1.22,0.93,0.35,1.29,earth)
        tower(-2.11,-1.20,0.66,1.28,0.35,0.85,plaster)
        tower(-0.74,-1.18,0.59,1.17,0.35,0.68,plaster)
        tower(-1.40,-0.91,0.73,0.68,0.35,0.50,clay)
        for i in 0..<5 {
            block(-1.4,-0.245-Float(i)*0.072,0.52,0.072,0,0.076*Float(i+1),stone*1.17)
        }
        tower(0.84,-1.78,0.95,1.18,0,0.87,plaster)
        tower(1.84,-1.44,0.98,1.61,0,0.49,clay)
        tower(1.02,-0.77,1.12,0.71,0,0.43,plaster)
        tower(-1.79,0.93,1.33,1.10,0,0.51,clay)
        tower(-0.72,1.26,0.71,1.52,0,0.66,plaster)
        tower(-1.92,1.86,0.86,0.69,0,0.33,stone*1.25)
        yard(1.48,1.11,2.11,1.39,stone*1.15)
        tower(2.03,1.15,0.76,1.49,0,0.86,plaster)
        block(0.94,0.58,0.95,0.33,0,0.24,stone)
        if detail {
            for i in 0..<4 {
                let x = 0.49+Float(i)*0.29
                block(x,1.72,0.18,0.39,0,0.19,clay)
                block(x,1.72,0.22,0.43,0.19,0.032,earth)
            }
            for side in sides {
                block(-1.39+side*0.34,-1.75,0.046,0.046,1.766,0.14,ochre)
            }
        }
    }

    /// Detached piles and plank walks rest on the original terrain. There is
    /// no water geometry here; an actual river or shore is a separate layer.
    func raisedLanes() {
        let bamboo = V(0.65,0.43,0.23)
        func lodge(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ h: Float, _ shade: V) {
            let z: Float = 0.32
            for a in sides {
                for b in sides {
                    block(x+a*w*0.38,y+b*d*0.34,0.061,0.062,0,z,cedar,capped: false)
                }
            }
            block(x,y,w*0.98,d,z,0.067,bamboo)
            block(x,y-d*0.08,w*0.83,d*0.71,z+0.067,h,timber)
            openings(x,y-d*0.08,w*0.83,d*0.71,z+0.067,h,bays: 4)
            let top = z+0.067+h
            roof(x,y-d*0.08,w*1.03,d*0.97,top,d*0.53,shade,ridge: 0.75)
            if detail {
                for i in -2...2 {
                    block(x+Float(i)*w*0.196,y+d*0.456,0.029,0.026,z+0.067,0.155,cedar)
                }
                block(x,y+d*0.456,w*0.84,0.043,z+0.22,0.034,bamboo)
                for sign in sides {
                    let end = x+sign*w*0.375
                    let t = top+d*0.53
                    tri(V(end-sign*0.12,y-d*0.08,t),V(end+sign*0.075,y-d*0.08,t+0.11),
                        V(end,y-d*0.08,t-0.047),cedar)
                }
            }
        }
        func walk(_ x: Float, _ y: Float, _ width: Float) {
            block(x,y,width,0.24,0.265,0.055,bamboo)
            if detail {
                let n = Int(width/0.115)
                for i in 0..<n {
                    let w = width/Float(n), u = x-width/2+(Float(i)+0.5)*w
                    yard(u,y,w*0.93,0.24,i.isMultiple(of: 2) ? clay : straw,z: 0.322)
                }
                for s in sides { block(x+s*width*0.41,y,0.048,0.063,0,0.28,cedar) }
            }
        }
        lodge(-1.49,-1.86,1.95,0.99,0.45,straw)
        lodge(-1.19,-0.65,1.54,0.74,0.32,brick)
        lodge(0.91,-1.37,0.97,1.11,0.34,straw)
        lodge(2.04,-1.72,1.01,0.90,0.45,straw*0.85)
        lodge(-1.61,1.25,1.65,0.93,0.32,straw*0.89)
        lodge(1.50,0.87,1.80,0.79,0.37,brick)
        walk(-1.39,-1.22,1.65)
        walk(1.35,-0.69,1.84)
        walk(-1.52,1.82,1.47)
        walk(1.42,1.38,1.57)
        tree(-2.34,-0.63,0.88,palm: true)
        tree(2.13,-1.00,0.84,palm: true)
        tree(-0.63,0.60,0.92,palm: true)
        tree(2.10,1.98,0.90,palm: true)
        if detail {
            for sign in sides {
                for i in 0..<4 {
                    let u = sign*(0.369+Float(i)*0.093)
                    block(u,sign < 0 ? -1.22 : 1.38,0.093,0.24,0,Float(i+1)*0.08,bamboo)
                }
            }
        }
    }

    /// Narrow merchant houses end in stepped brick fronts. A mill with four
    /// cloth sails stands beyond the storehouses, clear of the crossing.
    func gabledWarehouses() {
        func warehouse(_ x: Float, _ y: Float, _ d: Float, _ h: Float, _ facade: V) {
            let w: Float = 0.54
            block(x,y,w,d,0,h,facade)
            roof(x,y,w,d,h,0.34,brick,ridge: 1,across: true)
            let front = y+d*0.5+0.016
            for i in 0..<3 {
                let width = w-Float(i)*0.15, z = h+0.115*Float(i)
                block(x,front,width,0.058,z,0.115,facade)
                if detail { block(x,front,width+0.032,0.08,z+0.104,0.023,plaster) }
            }
            openings(x,y,w,d,0,h*0.53,bays: 1)
            if detail {
                openings(x,y,w,d,h*0.58,h*0.42,bays: 2)
                block(x,front+0.05,0.09,0.14,h+0.186,0.055,cedar)
                for s in sides { block(x+s*0.24,front,0.026,0.044,0,h,plaster) }
            }
        }
        for i in 0..<3 {
            warehouse(-2.01+Float(i)*0.61,-1.48,1.54,0.79+Float(i%2)*0.20,[brick,cedar,blue][i])
        }
        for i in 0..<2 {
            warehouse(0.76+Float(i)*0.60,0.99,1.09,0.68+0.16*Float(i),[cedar,brick][i])
        }
        let x: Float = 1.41, y: Float = -1.48
        ring(x,y,0,1.09,0.56,0.33,plaster,count: 8)
        ring(x,y,1.09,0.43,0.46,0,tile,count: 8)
        block(x,y+0.39,0.126,0.58,1.02,0.118,cedar)
        for i in 0..<4 {
            let t = Float.pi*(0.154+Float(i)*0.5)
            let spoke = V(cos(t),0,sin(t)), side = V(-sin(t),0,cos(t))
            let hub = V(x,y+0.675,1.085), tail = hub+spoke*0.87, start = hub+spoke*0.28
            face(hub-side*0.025,tail-side*0.025,tail+side*0.025,hub+side*0.025,cedar)
            face(start+side*0.025,tail+side*0.025,tail+side*0.20,start+side*0.145,plaster)
            if detail {
                for j in 0..<5 {
                    let r = hub+spoke*(0.37+Float(j)*0.12)+V(0,0.003,0)
                    face(r,r+spoke*0.014,r+spoke*0.014+side*0.18,r+side*0.18,timber)
                }
            }
        }
        house(-1.54,0.84,1.93,0.79,0.47,walls: brick,tiles: tile,rise: 0.35)
        house(-1.54,1.81,1.93,0.80,0.42,walls: clay,tiles: brick,rise: 0.33)
        house(2.12,1.25,0.76,1.57,0.44,walls: timber,tiles: tile,rise: 0.42,across: true)
        if detail {
            for i in 0..<5 {
                block(-1.98+Float(i)*0.32,-0.46,0.25,0.21,0,0.18,i.isMultiple(of: 2) ? clay : straw)
            }
        }
    }

    /// A low tiled compound, stone edging and timber screens enclose the
    /// central yard. The open southern court holds two thatched farmsteads.
    func gardenCourts() {
        let grey = V(0.30,0.35,0.37)
        func wing(_ x: Float, _ y: Float, _ w: Float, _ d: Float, across: Bool = false) {
            block(x,y,w*0.96,d*0.94,0,0.11,stone*1.15)
            block(x,y,w*0.79,d*0.69,0.11,0.38,plaster)
            openings(x,y,w*0.79,d*0.69,0.11,0.38,bays: across ? 1 : 5)
            roof(x,y,w,d,0.49,0.25,grey,ridge: 0.61,across: across)
            if detail {
                for s in sides {
                    let a: Float = across ? d : w
                    let b: Float = across ? w : d
                    for i in -2...2 {
                        let u = Float(i)*a*0.187, v = s*b*0.374
                        block(x+(across ? v : u),y+(across ? u : v),0.033,0.034,0.11,0.38,timber)
                    }
                    let edge = V(x,y,0.49)
                    let u = V(across ? 0 : 1,across ? 1 : 0,0)*a
                    let v = V(across ? 1 : 0,across ? 0 : 1,0)*b*s
                    for sign in sides {
                        let tip = edge+u*sign*0.50+v*0.50
                        tri(edge+u*sign*0.26+v*0.50,tip+V(0,0,0.075),tip,grey*1.2)
                    }
                }
            }
        }
        yard(-1.48,-1.35,2.01,1.98,clay*1.12)
        wing(-1.44,-2.04,2.09,0.76)
        wing(-2.12,-1.02,0.70,1.19,across: true)
        wing(-0.75,-1.02,0.70,1.19,across: true)
        wing(1.43,-1.73,1.96,0.82)
        wing(1.92,-0.81,0.82,0.93,across: true)
        tree(0.91,-0.93,0.83)
        for s in sides {
            block(s*1.51,1.01,1.76,1.22,0,0.093,stone)
            house(s*1.49,0.97,1.68,0.95,0.34,walls: clay,tiles: straw,rise: 0.39,base: 0.093)
            block(s*1.46,1.91,1.79,0.12,0,0.25,plaster)
            roof(s*1.46,1.91,1.89,0.21,0.25,0.09,grey,ridge: 0.91)
            if detail {
                for i in -1...1 {
                    let x = s*(1.32+Float(i)*0.205)
                    ring(x,1.47,0.093,0.12,0.063,0.086,cedar,count: 7)
                    ring(x,1.47,0.213,0.061,0.086,0.054,timber,count: 7,close: true)
                }
            }
        }
    }
}
