import Foundation

extension PalaceMesh {
    /// The renderer instances the centre and outskirts separately so small
    /// and medium towns share the inner geometry on the GPU.
    static func outerWard(variant: Int, detail: Bool) -> [Vertex] {
        let ward = TownKit(detail: detail)
        ward.outerStreets(variant)
        return ward.vertices
    }

    /// A second set of lots around the same town centre, shared per art family.
    static func alternateWard(variant: Int, detail: Bool) -> [Vertex] {
        guard (0...15).contains(variant), variant != 3 else { return [] }
        let ward = TownKit(detail: detail)
        ward.alternateStreets(variant)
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

// Keep the centre's four streets open right to the plot boundary. Only the
// alleys vary: open courts, continuous shopfronts or individual paths to lots.
// The last strip by the south edge is free for the turn onto a slanted quay.
private extension TownKit {
    func alternateStreets(_ style: Int) {
        let granite = V(0.44,0.47,0.48)
        let road = style == 2 ? granite*1.22 : (style == 8 ? clay : stone)*1.14
        let track = [7,8,10,13].contains(style)
        let frontage = [1,4,5,6,9,14].contains(style)
        for s in sides {
            yard(0,s*3.56,0.39,1.20,road,z: 0.011)
            yard(s*3.56,0,1.20,0.30,style == 2 ? granite*1.13 : road*0.96,z: 0.009)
            if track {
                yard(s*1.25,-3.02,2.20,0.13,road*0.85)
                yard(s*3.00,s*0.44,0.15,3.50,road*0.84)
            } else {
                yard(s*1.58,-2.99,2.85,frontage ? 0.22 : 0.15,road*0.95)
                yard(s*2.97,0,0.18,5.96,road*0.89,z: 0.005)
                yard(s*1.58,2.96,2.86,0.16,road*0.91)
            }
        }
        switch style {
        case 2: glassWorkshops()
        case 5,6,9: tradingSquares(style)
        case 8: caravanPens()
        case 10,11,12: highlandStores(style)
        case 13: stiltGranaries()
        case 14: steppedGables()
        default: pitchedLanes(style)
        }
    }

    /// Roof lines follow each plot, from narrow shop gables to long winter halls.
    func pitchedLanes(_ style: Int) {
        func row(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ h: Float,
                 _ tiles: V, _ walls: V, _ rise: Float) {
            house(x,y,w,d,h,walls: walls,tiles: tiles,rise: rise,across: d > w)
        }
        switch style {
        case 0: // A covered cloth market, paired dye houses and a screen wall.
            row(-1.52,-3.54,2.21,0.81,0.41,tile,plaster,0.24)
            for i in 0..<3 { stall(0.76+Float(i)*0.63,-3.42,[brick,ochre,blue][i]) }
            for s in sides {
                row(s*3.50,-1.51,0.76,2.03,0.42,tile*0.90,clay,0.22)
                row(s*3.49,0.91,0.70,1.01,0.34,tile,plaster,0.18)
                tree(s*3.33,1.95,0.72)
                row(s*2.10,3.43,1.16,0.64,0.36,tile*1.11,timber,0.21)
                block(s*2.88,3.45,0.11,0.72,0,0.26,plaster)
            }
        case 1: // Bakers' gables and a cobbled fair at the east gate.
            for i in 0..<4 {
                let x = -2.61+Float(i)*0.63
                row(x,-3.56,0.56,0.83,i == 1 ? 0.61 : 0.43,i%2 == 0 ? brick : tile,plaster,0.33)
                if detail { block(x+0.16,-3.68,0.09,0.12,0.45,0.43,stone) }
            }
            row(1.21,-3.54,1.68,0.79,0.47,brick,stone,0.35)
            row(-3.51,-1.62,0.80,1.76,0.36,tile,clay,0.36)
            row(-3.55,1.15,0.75,1.56,0.53,brick,plaster,0.31)
            yard(3.52,-1.48,0.84,2.38,stone*1.07)
            for i in 0..<3 { stall(3.59,-0.68-Float(i)*0.75,[blue,brick,ochre][i]) }
            tree(3.49,0.76,0.67)
            row(3.53,1.85,0.78,1.27,0.34,tile,stone,0.32)
            row(-2.43,3.46,1.45,0.68,0.40,brick,plaster,0.32)
        case 4: // Deep timber shops, projecting awnings and a detached storehouse.
            for s in sides {
                for i in 0..<3 {
                    let x = s*(0.79+Float(i)*0.74)
                    row(x,-3.58,0.69,0.77,i == 1 ? 0.53 : 0.36,tile,cedar*1.42,0.24)
                    block(x,-3.19,0.60,0.16,0.23,0.042,i == 2 ? brick : blue)
                }
                row(s*3.53,1.64,0.80,1.96,0.35,tile,timber,0.23)
                tree(s*3.46,-1.93,0.80)
            }
            row(-3.48,-0.86,0.69,0.93,0.53,tile,plaster,0.23)
            row(2.44,3.49,1.56,0.74,0.44,tile,plaster,0.29)
            row(3.47,-0.82,0.70,0.82,0.36,straw,cedar,0.31)
        case 7: // Longhouses with ridge vents facing a loose cluster of sheds.
            for s in sides {
                let x = s*1.49
                row(x,-3.55,2.10,0.85,0.39,straw,cedar*1.30,0.45)
                block(x,-3.55,0.55,0.16,0.76,0.12,timber)
                row(s*3.46,s*1.54,0.74,2.11,0.34,straw*0.80,timber,0.39)
                tree(s*3.44,-s*2.15,0.87)
                tree(s*3.66,-s*1.60,0.67)
                row(s*3.43,-s*0.78,0.66,0.87,0.30,tile,cedar,0.34)
            }
            row(2.20,3.45,1.09,0.67,0.28,straw,timber,0.32)
        default: // Korean garden courts, tiled main wings and thatched annexes.
            for s in sides {
                yard(s*2.39,-3.51,2.17,0.77,clay)
                row(s*2.08,-3.57,1.94,0.78,0.36,tile,plaster,0.24)
                row(s*3.49,-2.61,0.75,1.96,0.32,tile,plaster,0.22)
                tree(s*0.68,-3.51,0.68)
                row(s*3.51,0.95,0.80,1.15,0.29,straw,clay,0.34)
                block(s*3.79,2.28,0.13,1.37,0,0.20,stone)
                tree(s*3.39,2.39,0.62)
                row(s*2.55,3.44,1.80,0.65,0.34,tile,plaster,0.21)
            }
        }
    }

    /// A sawtooth roof admits light through a vertical glazed face on each bay.
    /// The lower strip buildings have continuous windows instead of more towers.
    func glassWorkshops() {
        let glass = V(0.24,0.38,0.45), concrete = V(0.78,0.79,0.75)
        func strip(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ h: Float) {
            block(x,y,w,d,0,h,concrete,capped: false)
            block(x,y,w+0.018,d+0.018,h*0.41,h*0.42,glass,glow: 0.42,capped: false)
            block(x,y,w+0.066,d+0.066,h,0.05,concrete)
            if detail {
                for i in -1...1 { block(x+Float(i)*w*0.24,y,w*0.18,d*0.51,h+0.05,0.024,glass) }
            }
        }
        strip(-1.66,-3.53,2.38,0.76,0.42)
        strip(1.29,-3.47,1.62,0.63,0.52)
        strip(2.56,-3.47,0.76,0.63,0.30)
        strip(3.50,-1.38,0.69,2.05,0.61)
        strip(-3.53,-1.27,0.74,1.54,0.37)
        strip(2.67,3.47,1.98,0.66,0.30)
        block(-3.52,1.56,0.78,2.34,0,0.39,concrete)
        for i in 0..<4 {
            let y = 0.39+Float(i)*0.585
            let a = V(-3.91,y,0.39), b = V(-3.13,y,0.39)
            let c = a+V(0,0.585,0.25), d = b+V(0,0.585,0.25)
            let e = a+V(0,0.585,0), f = b+V(0,0.585,0)
            face(a,b,d,c,glass*1.29)
            face(c,d,f,e,blue,glow: 0.58)
            tri(a,c,e,concrete)
            tri(b,f,d,concrete*0.76)
        }
        yard(3.52,1.44,0.89,2.27,stone)
        for i in 0..<4 { tree(3.55,0.63+Float(i)*0.55,0.64) }
    }

    /// Walled souk, public colonnade or colourful awning courts. Each square
    /// opens onto a different street and leaves enough width for the footpath.
    func tradingSquares(_ style: Int) {
        switch style {
        case 5:
            flatHouse(-1.65,-3.65,2.49,0.51,0.44,clay,trim: brick)
            flatHouse(-3.48,-2.63,0.75,2.39,0.55,plaster,trim: blue)
            flatHouse(-3.45,-0.84,0.63,0.98,0.37,clay,trim: stone)
            for i in 0..<4 { stall(0.68+Float(i)*0.62,-3.47,i%2 == 0 ? blue : brick) }
            flatHouse(3.53,-1.26,0.76,1.62,0.38,plaster,trim: straw)
            for s in sides {
                tree(s*3.56,0.69,0.82,palm: true)
                flatHouse(s*3.48,1.89,0.69,1.41,0.43,clay,trim: blue)
                flatHouse(s*2.23,3.45,1.12,0.62,0.34,plaster,trim: straw)
            }
        case 6:
            yard(-1.63,-3.52,2.65,0.88,stone*1.18)
            colonnade(-1.63,-3.52,2.48,0.73,0,0.43,detail ? 7 : 4,plaster)
            roof(-1.63,-3.52,2.56,0.79,0.521,0.24,brick,ridge: 0.96)
            house(1.52,-3.56,2.13,0.78,0.39,walls: plaster,tiles: brick,rise: 0.25)
            for s in sides {
                house(s*3.49,-1.32,0.75,1.84,0.45,walls: plaster,tiles: brick,rise: 0.24,across: true)
                tree(s*3.49,0.69,0.69)
                tree(s*3.49,1.36,0.75)
                house(s*3.51,2.22,0.76,0.96,0.32,walls: stone,tiles: brick,rise: 0.22,across: true)
            }
            flatHouse(2.57,3.45,1.68,0.65,0.31,plaster,trim: brick)
        default:
            for s in sides {
                let x = s*0.91
                flatHouse(x,-3.56,0.89,0.76,0.40,clay,trim: brick)
                ring(x,-3.56,0.40,0.24,0.29,0.17,straw,count: detail ? 10 : 5)
                ring(x,-3.56,0.64,0.14,0.17,0,brick,count: detail ? 10 : 5)
                tree(s*1.87,-3.54,0.92,palm: true)
                flatHouse(s*2.62,-3.51,0.70,0.70,0.49,plaster,trim: ochre)
                yard(s*3.50,s*1.48,0.82,2.30,clay)
                for i in 0..<4 {
                    stall(s*3.50,s*(0.63+Float(i)*0.57),[blue,brick,ochre,blue][i])
                }
                flatHouse(s*3.53,-s*1.21,0.76,1.60,0.40,brick,trim: straw)
                tree(s*3.51,-s*2.49,0.83,palm: true)
            }
            house(-2.38,3.46,1.41,0.69,0.25,walls: clay,tiles: ochre,rise: 0.23)
        }
    }

    /// Open pens use low rails and gates instead of another row of houses.
    func caravanPens() {
        func tent(_ x: Float, _ y: Float, _ r: Float, _ band: V) {
            let n = detail ? 10 : 5
            ring(x,y,0,0.28,r,r,plaster,count: n)
            ring(x,y,0.28,0.21,r*1.04,r*0.24,clay*1.17,count: n,close: true)
            if detail { ring(x,y,0.22,0.05,r+0.006,r+0.006,band,count: n) }
            block(x,y+r,0.15,0.05,0,0.21,cedar,glow: 0.64)
        }
        for s in sides {
            tent(s*0.88,-3.56,0.39,brick)
            tent(s*1.88,-3.48,0.32,blue)
            tent(s*3.52,s*0.93,0.39,ochre)
            tent(s*3.46,s*1.90,0.32,brick)
            let x = s*3.54, y = -s*1.47
            yard(x,y,0.79,1.72,clay*0.85)
            for t in sides {
                block(x,y+t*0.86,0.81,0.05,0,0.20,cedar)
                block(x-s*0.38,y+t*0.58,0.05,0.54,0,0.20,cedar)
            }
            block(x+s*0.38,y,0.05,1.68,0,0.20,cedar)
            stall(s*2.18,3.43,s > 0 ? blue : brick)
        }
    }

    func highlandStores(_ style: Int) {
        switch style {
        case 10: // Clusters of circular stone granaries above stepped storehouses.
            for s in sides {
                for i in 0..<3 {
                    let x = s*(0.74+Float(i)*0.82), n = detail ? 10 : 6
                    ring(x,-3.51,0,0.37,0.32,0.28,stone,count: n)
                    ring(x,-3.51,0.37,0.32,0.38,0,straw,count: n)
                }
                for i in 0..<3 {
                    let y = s*(0.78+Float(i)*0.85), z = 0.10+Float(i)*0.09
                    block(s*3.52,y,0.84,0.81,0,z,stone,taper: 0.93)
                    house(s*3.52,y,0.72,0.70,0.22,walls: clay,tiles: straw,rise: 0.33,base: z)
                }
                house(s*3.47,-s*1.23,0.72,1.58,0.30,walls: stone,tiles: straw,rise: 0.38,across: true)
            }
            house(-2.54,3.46,1.46,0.69,0.27,walls: clay,tiles: straw,rise: 0.32)
        case 11: // Twin stepped platforms and a lower open trading court.
            for s in sides {
                let x = s*1.44
                block(x,-3.54,2.13,0.85,0,0.18,stone,taper: 0.90)
                block(x,-3.54,1.75,0.66,0.18,0.19,plaster,taper: 0.86)
                for t in sides {
                    block(x+t*0.39,-3.54,0.54,0.49,0.37,0.31,clay)
                    openings(x+t*0.39,-3.54,0.54,0.49,0.37,0.31,bays: 1)
                    block(x+t*0.39,-3.54,0.60,0.55,0.68,0.09,t < 0 ? brick : blue,taper: 0.88)
                }
                flatHouse(s*3.48,-1.32,0.71,1.89,0.35,clay,trim: brick)
                for i in 0..<3 { stall(s*3.50,0.70+Float(i)*0.65,i == 1 ? ochre : brick) }
                house(s*2.34,3.47,1.51,0.72,0.30,walls: plaster,tiles: straw,rise: 0.42)
            }
        default: // Battered walls, broad red bands and staggered heights.
            func store(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ h: Float) {
                block(x,y,w,d,0,h,plaster,taper: 0.83)
                block(x,y,w*0.88,d*0.88,h,0.09,brick)
                block(x,y,w*0.94,d*0.94,h+0.09,0.05,tile)
                for s in sides where detail || s > 0 {
                    block(x,y+s*d*0.46,0.16,0.10,0,h*0.61,cedar,glow: 0.58)
                }
            }
            for s in sides {
                store(s*1.13,-3.48,1.52,0.70,s > 0 ? 0.44 : 0.69)
                store(s*2.45,-3.55,0.92,0.81,s > 0 ? 0.63 : 0.37)
                store(s*3.52,-1.74,0.78,2.18,0.46)
                store(s*3.53,0.93,0.79,1.04,0.51)
                store(s*3.46,2.14,0.66,1.16,0.32)
            }
            store(-2.45,3.46,1.66,0.70,0.41)
        }
    }

    /// Shared decks rest on stilts, with a clear gap beneath the thatch.
    func stiltGranaries() {
        func lodge(_ x: Float, _ y: Float, _ w: Float, _ d: Float) {
            for s in sides {
                if detail {
                    for t in sides { block(x+s*w*0.33,y+t*d*0.33,0.07,0.07,0,0.21,cedar,capped: false) }
                } else {
                    block(x+s*w*0.33,y,0.07,d*0.67,0,0.21,cedar,capped: false)
                }
            }
            block(x,y,w*0.97,d*0.96,0.21,0.06,timber)
            house(x,y,w,d,0.25,walls: timber*1.31,tiles: straw,rise: 0.31,base: 0.27,across: d > w)
        }
        for s in sides {
            lodge(s*1.22,-3.54,1.59,0.81)
            tree(s*2.54,-3.49,0.82,palm: true)
            lodge(s*3.52,s*1.67,0.78,1.91)
            lodge(s*3.53,-s*1.11,0.79,1.28)
            tree(s*3.39,-s*2.24,0.78,palm: true)
            lodge(s*2.32,3.47,1.24,0.68)
        }
    }

    /// Brick rows have stepped parapets on their short ends. Leave a weighing
    /// yard in the west, with longer stock sheds behind the east road.
    func steppedGables() {
        for s in sides {
            for i in 0..<3 {
                let x = s*(0.72+Float(i)*0.74), h: Float = i == 1 ? 0.60 : 0.44
                let wall = i == 2 ? cedar : brick
                block(x,-3.58,0.64,0.76,0,h,wall)
                openings(x,-3.58,0.64,0.76,0,h)
                roof(x,-3.58,0.65,0.74,h,0.31,tile,ridge: 0.95,across: true)
                for j in 0..<3 {
                    let t = Float(j)
                    block(x,-3.18,0.61-t*0.19,0.064,h+t*0.11,0.11,wall)
                }
            }
            house(3.53,s*1.57,0.78,2.12,0.49,walls: brick,tiles: tile,rise: 0.31,across: true)
            house(s*2.32,3.45,1.44,0.68,0.38,walls: timber,tiles: brick,rise: 0.34)
        }
        yard(-3.53,-1.49,0.81,2.06,stone)
        for i in 0..<3 { stall(-3.54,-0.80-Float(i)*0.63,i == 1 ? blue : ochre) }
        house(-3.54,1.21,0.75,1.38,0.37,walls: plaster,tiles: brick,rise: 0.35,across: true)
    }
}

extension PalaceMesh {
    static func historicalQuay(kind: Int, sea: Bool, detail: Bool) -> [Vertex] {
        let kit = TownKit(detail: detail)
        kit.landing(kind, sea: sea)
        return kit.vertices
    }
}

private extension TownKit {
    /// Local +y points at water. Leave a continuous lane between the two
    /// buildings and a free channel at the foot of the river steps.
    func landing(_ kind: Int, sea: Bool) {
        let deck: Float = 0.12
        let width: Float = sea ? 3.16 : 2.72
        if sea {
            PalaceMesh.seaLanding(half:width/2,deck:deck,stone:stone,detail:detail,into:&vertices)
        } else { block(0,-0.765,width,0.69,0,deck,stone) }
        block(0,-1.27,0.45,0.35,0,0.075,clay)
        for sign in sides {
            let open: Float = sea ? 0.86 : 0.34
            let x = sign * (width/4+open/2)
            let front: Float = sea ? -0.114 : -0.05
            if !sea { block(x,-0.21,width/2-0.34,0.42,0,deck,stone*1.06) }
            block(x,front,width/2-open,0.1,deck,0.075,clay)
            if detail {
                let pieces = sea ? 3 : 4
                for i in 0..<pieces {
                    block(sign*(open+0.09+Float(i)*0.232),front-0.002,0.026,0.101,deck,0.078,stone*0.83)
                }
            }
        }
        if sea {
            block(0,0.54,0.52,1.08,0.036,0.061,cedar)
            let count = detail ? 13 : 1
            let depth = 1.08 / Float(count)
            for i in 0..<count {
                block(0,(Float(i)+0.5)*depth,0.55,depth*0.96,0.097,0.024,timber*(1.23+Float(i%3)*0.09))
            }
            for sign in sides {
                for y: Float in [0.07,0.57,1.04] {
                    block(sign*0.294,y,0.071,0.082,0,0.21,cedar)
                    if detail { block(sign*0.294,y,0.078,0.09,0.195,0.022,clay) }
                }
            }
        } else {
            for i in 0..<5 {
                block(0,-0.378+Float(i)*0.084,0.68,0.084,0,0.11-Float(i)*0.023,clay)
            }
        }
        func beacon(_ x: Float, _ height: Float) {
            block(x,-0.255,0.06,0.06,deck,height,cedar)
            block(x,-0.255,0.115,0.11,deck+height,0.13,ochre,glow: 1.12)
            roof(x,-0.255,0.18,0.16,deck+height+0.13,0.085,tile,ridge: 0.14)
        }
        switch kind {
        case 0:
            // Open timber galleries. Twin ridges and a raised watch pavilion.
            for s in sides {
                let x = s * 0.81, h: Float = s < 0 ? 0.57 : 0.41
                for j in 0..<(detail ? 3 : 2) {
                    let u = x + (Float(j) * (detail ? 0.36 : 0.72) - 0.36)
                    for v: Float in [-0.91,-0.45] {
                        block(u,v,0.06,0.06,deck,h,brick)
                    }
                }
                block(x,-0.68,0.83,0.51,deck+h-0.06,0.06,timber)
                roof(x,-0.68,1.04,0.79,deck+h,0.22,tile,ridge: 0.62)
                if s < 0 {
                    block(x,-0.68,0.43,0.23,deck+h+0.15,0.19,clay)
                    roof(x,-0.68,0.72,0.45,deck+h+0.34,0.165,tile)
                }
                if detail {
                    block(x,-0.85,0.69,0.055,deck+0.11,0.038,brick)
                    for side in sides {
                        block(x+side*0.235,-0.41,0.088,0.082,deck+h-0.19,0.136,ochre,glow: 0.93)
                    }
                }
                beacon(s*0.48,0.205)
            }
        case 1:
            // Narrow goods houses with high end gables and a loading hatch.
            for (i,x) in [Float(-1.06),-0.599,0.82].enumerated() {
                let w: Float = i == 2 ? 0.69 : 0.411
                let h: Float = [0.54,0.77,0.44][i]
                let wall = i == 1 ? brick : (i == 0 ? clay : plaster)
                block(x,-0.731,w,0.58,deck,h,wall)
                roof(x,-0.731,w+0.04,0.696,deck+h,0.246,i == 1 ? tile : brick,ridge: 0.97,across: true)
                block(x,-0.426,w*0.51,0.042,deck,0.253,cedar)
                block(x,-0.416,w*0.45,0.042,deck+h-0.11,0.083,ochre,glow: 0.82)
                if detail {
                    block(x,-0.445,0.04,0.31,deck+h+0.067,0.042,cedar)
                    block(x,-0.301,0.02,0.02,deck+0.178,h-0.11,cedar)
                    block(x,-0.30,0.15,0.117,deck+0.098,0.118,straw)
                }
            }
            beacon(1.18,0.32)
        case 2:
            // Turquoise tiled cupola and a sloped striped trading canopy.
            block(-0.82,-0.683,0.84,0.75,deck,0.49,plaster)
            block(-0.82,-0.683,0.9,0.8,0.59,0.064,clay)
            let count = detail ? 12 : 6
            ring(-0.82,-0.683,0.654,0.144,0.325,0.343,blue,count: count)
            ring(-0.82,-0.683,0.798,0.162,0.343,0.211,blue*1.12,count: count)
            ring(-0.82,-0.683,0.96,0.114,0.211,0,blue,count: count)
            block(-0.82,-0.683,0.035,0.035,1.057,0.16,ochre)
            openings(-0.82,-0.683,0.84,0.75,deck,0.49)
            for x: Float in [0.43,1.19] {
                block(x,-0.92,0.045,0.045,deck,0.5,cedar)
                block(x,-0.33,0.045,0.045,deck,0.36,timber)
            }
            for i in 0..<7 {
                let l = 0.355+Float(i)*0.13, r = l+0.13
                let cloth = i.isMultiple(of: 2) ? brick : plaster
                face(V(l,-1,0.65),V(r,-1,0.65),V(r,-0.237,0.459),V(l,-0.237,0.459),cloth)
                if detail { face(V(l,-0.237,0.46),V(r,-0.237,0.46),V(r,-0.237,0.4),V(l,-0.237,0.4),cloth*0.8) }
            }
            block(0.81,-0.52,0.67,0.28,deck,0.133,timber)
            beacon(-0.45,0.21)
        default:
            // A stone beacon above a colonnaded terrace.
            let x: Float = 0.82, y: Float = -0.66
            block(x,y,0.76,0.71,deck,0.178,stone,taper: 0.87)
            let n = detail ? 10 : 6
            ring(x,y,0.298,0.61,0.285,0.19,plaster,count: n)
            ring(x,y,0.908,0.084,0.26,0.26,clay,count: n,close: true)
            block(x,y,0.243,0.242,0.992,0.22,ochre,glow: 1.15)
            ring(x,y,1.212,0.201,0.235,0,brick,count: n)
            block(-0.826,-0.66,0.935,0.68,deck,0.092,clay)
            for k in 0..<(detail ? 4 : 2) {
                let u = -1.21 + Float(k) * (detail ? 0.255 : 0.765)
                for v: Float in [-0.88,-0.436] {
                    block(u,v,0.075,0.075,0.212,0.386,plaster)
                    if detail { block(u,v,0.115,0.115,0.553,0.045,clay) }
                }
            }
            block(-0.826,-0.66,0.91,0.585,0.598,0.061,plaster)
            roof(-0.826,-0.66,1.011,0.722,0.659,0.18,brick,ridge: 0.98)
        }
    }
}

extension PalaceMesh {
    static func alternateCentre(variant: Int, detail: Bool) -> [Vertex] {
        let kit = TownKit(detail: detail)
        switch variant {
        case 1, 14:
            kit.streets(variant)
            if variant == 14 { kit.weighHouse() } else { kit.timberSquare() }
        case 2: kit.stationDistrict()
        default: return []
        }
        return kit.vertices
    }
}

private extension TownKit {
    /// The central weighing hall replaces the windmill in this row of canal houses.
    func weighHouse() {
        let x: Float = -1.40
        yard(x,-1.39,2.13,2.08,clay)
        block(x,-1.58,1.88,1.22,0,0.16,stone,taper: 0.91)
        block(x,-1.58,1.66,1.04,0.16,0.65,brick)
        openings(x,-1.58,1.66,1.04,0.16,0.65,bays: 5)
        roof(x,-1.58,1.87,1.23,0.81,0.53,tile,ridge: 0.80)
        block(x,-0.942,0.52,0.48,0,1.31,brick)
        block(x,-0.942,0.59,0.55,1.27,0.087,plaster)
        block(x,-0.942,0.386,0.386,1.357,0.271,cedar)
        for s in sides {
            block(x,-0.942+s*0.195,0.215,0.025,1.404,0.162,ochre,glow: 0.91)
            block(x+s*0.195,-0.942,0.025,0.215,1.404,0.162,ochre,glow: 0.91)
        }
        ring(x,-0.942,1.628,0.16,0.368,0.176,tile,count: 8)
        ring(x,-0.942,1.788,0.37,0.176,0,blue,count: 8)
        block(x,-0.685,0.268,0.048,0,0.48,cedar)
        if detail {
            for i in 0...2 { block(x,-0.67,0.49,0.045,0.65+Float(i)*0.29,0.048,plaster) }
        }
        for i in 0..<3 {
            let u = 0.72+Float(i)*0.656, h: Float = i == 0 ? 1.08 : 0.72
            let tint = [blue,cedar,brick][i]
            block(u,-1.54,0.58,1.59,0,h,tint)
            openings(u,-1.54,0.58,1.59,0,h*0.6,bays: 2)
            roof(u,-1.54,0.599,1.615,h,0.36,brick,ridge: 1,across: true)
            for j in 0..<3 { block(u,-0.714,0.58-0.16*Float(j),0.068,h+Float(j)*0.116,0.116,tint) }
            if detail { openings(u,-1.54,0.58,1.59,h*0.61,h*0.36,bays: 2) }
        }
        house(-1.54,1.05,1.79,1.13,0.51,walls: brick,tiles: tile,rise: 0.39)
        yard(1.48,1.22,1.94,1.56,stone*1.12)
        for k in 0..<3 { stall(0.79+Float(k)*0.62,0.87,k == 1 ? blue : brick) }
        for s in sides { tree(s*2.14,2.04,0.82) }
    }

    /// Merchant houses with exposed posts, an open timber hall and a market well.
    func timberSquare() {
        func lodge(_ x: Float, _ y: Float, _ height: Float, _ tint: V) {
            house(x,y,0.94,1.18,height,walls: plaster,tiles: tint,rise: 0.51,across: true)
            for side in sides {
                block(x+side*0.379,y,0.049,1.045,0,height,timber)
                if detail {
                    block(x,y+side*0.529,0.84,0.035,height*0.49,0.056,cedar)
                    for i in -1...1 { block(x+Float(i)*0.24,y+side*0.523,0.034,0.033,height*0.52,height*0.46,cedar) }
                }
            }
        }
        lodge(-1.96,-1.73,0.81,tile)
        lodge(-0.88,-1.73,1.08,brick)
        lodge(1.90,1.30,0.74,brick)
        lodge(0.85,1.30,0.53,tile)
        yard(1.37,-1.31,2.04,1.85,clay)
        ring(1.32,-1.21,0,0.18,0.44,0.4,stone,count: 8,close: true)
        ring(1.32,-1.21,0.18,0.013,0.311,0.311,blue,count: 8,close: true)
        for s in sides {
            block(1.32+s*0.352,-1.21,0.067,0.067,0.16,0.59,cedar)
            tree(1.4+s*0.772,-2.08,0.91)
        }
        roof(1.32,-1.21,0.97,0.74,0.75,0.294,brick)
        for i in 0..<4 {
            let x = -2.27+Float(i)*0.56
            block(x,0.62,0.10,0.10,0,0.68,timber)
            block(x,1.46,0.10,0.10,0,0.68,timber)
            if detail { stall(x,1.095,i%2 == 0 ? straw : brick) }
        }
        block(-1.43,1.04,1.94,1.10,0.619,0.101,cedar)
        roof(-1.43,1.04,2.13,1.32,0.72,0.54,tile,ridge: 0.79)
        if detail { for s in sides { stall(-1.45+s*0.43,2.074,s < 0 ? brick : blue) } }
    }

    /// Glazed station vault, a pair of stepped offices and a tree-lined forecourt.
    func stationDistrict() {
        let glass = V(0.215,0.415,0.502), stone = V(0.796,0.801,0.751)
        let asphalt = V(0.45,0.48,0.49)
        yard(0,0,0.42,5.92,asphalt,z: 0.013)
        yard(0,0,5.92,0.32,asphalt,z: 0.011)
        func office(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ levels: Int) {
            let h = Float(levels)*0.236
            block(x,y,w,d,0,h,glass)
            for i in 0...levels where detail || i%2 == 0 || i == levels {
                let z = Float(i)*0.236
                block(x,y,w+0.034,d+0.034,z,0.057,stone)
                if detail && i < levels {
                    for s in sides {
                        block(x+s*w*0.256,y+d*0.5,0.197,0.016,z+0.09,0.094,glass*1.36,glow: i%3==0 ? 0.64 : 0.06)
                        block(x+s*w*0.5,y,0.021,d*0.69,z+0.09,0.103,glass*1.22,glow: i%2==0 ? 0.26 : 0.08)
                    }
                }
            }
            block(x,y,w*0.54,d*0.61,h+0.057,0.16,asphalt)
            if detail { block(x,y,w*0.49,d*0.55,h+0.217,0.038,stone) }
        }
        office(-1.76,-1.55,1.18,1.49,7)
        office(-0.748,-1.02,0.62,1.14,4)
        office(-1.46,0.872,1.97,0.76,2)
        office(1.40,1.54,1.60,0.922,3)
        block(1.414,-1.41,1.94,1.65,0,0.29,stone)
        block(1.414,-1.41,1.954,1.67,0.22,0.202,glass,glow: 0.32)
        let spans = detail ? 8 : 4
        for k in 0..<spans {
            func arch(_ j: Int, _ y: Float) -> V {
                let a = Float(j)*Float.pi/Float(spans)
                return V(1.414+0.99*cos(a),y,0.42+0.464*sin(a))
            }
            let a=arch(k,-2.27), b=arch(k+1,-2.27), c=arch(k+1,-0.55), d=arch(k,-0.55)
            face(a,b,c,d,glass*(0.96+0.039*Float(k)))
            tri(a,b,V(1.414,-2.27,0.42),blue)
            tri(d,c,V(1.414,-0.55,0.42),blue,glow: 0.38)
            if detail {
                for y: Float in [-2.27,-1.72,-1.14,-0.59] {
                    let lift=V(0,0,0.011)
                    face(arch(k,y)+lift,arch(k+1,y)+lift,arch(k+1,y+0.04)+lift,arch(k,y+0.04)+lift,stone)
                }
            }
        }
        for s in sides {
            block(s*0.42,2.21,0.118,0.161,0,0.51,stone)
            block(s*0.42,2.31,0.095,0.05,0.39,0.098,glass,glow: 0.91)
            if detail {
                for i in -2...2 { yard(s*0.143,Float(i)*1.075,0.027,0.49,stone,z: 0.017) }
            }
        }
        block(0,2.21,1.054,0.26,0.509,0.08,glass)
        for i in 0...3 { tree(-2.26+Float(i)*0.46,1.92,0.78) }
    }
}

/// Only an actual status supplied by the native frame may open a precinct.
/// A silhouette is a regional building convention, never a claim about
/// the site's religion, construction date or identity.
enum SettlementPrecinct {
    struct Uses: OptionSet {
        let rawValue: UInt8
        static let holy = Uses(rawValue: 1)
        static let wonder = Uses(rawValue: 2)
        static let ruin = Uses(rawValue: 4)
    }

    enum Piece: Int, CaseIterable {
        case lanternTower, ribbedDome, portico, stairCourt, belfry
        case observatory, glassLantern, excavations
        case smallWonder, smallRuin

        var name: String {
            switch self {
            case .lanternTower: return "重檐塔院"
            case .ribbedDome: return "鼓座穹顶院"
            case .portico: return "石柱前廊"
            case .stairCourt: return "层台祭院"
            case .belfry: return "钟楼礼堂"
            case .observatory: return "观象高阁"
            case .glassLantern: return "玻璃灯厅"
            case .excavations: return "断柱与基址"
            case .smallWonder: return "前院华表"
            case .smallRuin: return "前院遗址"
            }
        }
    }

    static func sanctuary(style: Int) -> Piece {
        switch style {
        case 0,3,4,13,15: return .lanternTower
        case 5,8,9: return .ribbedDome
        case 6: return .portico
        case 10,11,12: return .stairCourt
        default: return .belfry
        }
    }

    /// No duplicate monuments when two or three overlays refer to one city.
    /// Their two smaller courts have their own clear lots beside the gate.
    static func visit(_ uses: Uses, style: Int, modern: Bool, _ add: (Piece) -> Void) {
        if uses.contains(.holy) { add(sanctuary(style: style)) }
        if uses.contains(.wonder) {
            add(uses.contains(.holy) ? .smallWonder : (modern ? .glassLantern : .observatory))
        }
        if uses.contains(.ruin) { add(uses == .ruin ? .excavations : .smallRuin) }
    }

    static func index(holy: [SIMD2<Float>], wonders: [SIMD2<Float>], ruins: [SIMD2<Float>]) -> [SIMD2<Float>:Uses] {
        var result = [SIMD2<Float>:Uses]()
        for p in holy { result[p,default:[]].insert(.holy) }
        for p in wonders { result[p,default:[]].insert(.wonder) }
        for p in ruins { result[p,default:[]].insert(.ruin) }
        return result
    }

    /// Select whole triangles once during asset preparation. Keep the original
    /// vertex buffer intact for ordinary towns. The palace has a smaller,
    /// walled northwest temple yard, independent of its axial halls.
    static func kept(_ source: UnsafeBufferPointer<PalaceMesh.Vertex>, palace: Bool) -> [UInt32] {
        var kept = [UInt32]()
        kept.reserveCapacity(source.count)
        for i in stride(from: 0, to: source.count, by: 3) {
            let a = source[i].site, b = source[i+1].site, c = source[i+2].site
            let center = (a + b + c) / 3
            if palace {
                if abs(center.x + 3.11) < 0.79 && abs(center.y + 2.56) < 0.633 { continue }
            } else if center.x < -0.11 && center.y < -0.10 && max(a.z,b.z,c.z) > 0.017 {
                continue
            }
            let n = UInt32(i)
            kept.append(n)
            kept.append(n+1)
            kept.append(n+2)
        }
        return kept
    }

    static func mesh(_ piece: Piece, palace: Bool, detail: Bool) -> [PalaceMesh.Vertex] {
        let kit = TownKit(detail: detail)
        kit.precinct(piece, foot: palace ? -0.062 : 0)
        if palace {
            for i in kit.vertices.indices {
                var p = kit.vertices[i].site
                p.x = -3.11 + (p.x + 1.48) * 0.56
                p.y = -2.56 + (p.y + 1.48) * 0.47
                p.z = max(0, 0.052 + p.z * 0.84)
                kit.vertices[i].site = p
            }
        }
        return kit.vertices
    }
}

private extension TownKit {
    func precinct(_ piece: SettlementPrecinct.Piece, foot: Float) {
        let x: Float = -1.48, y: Float = -1.82
        let bronze = V(0.36,0.49,0.42), pale = plaster * 0.93
        let segments = detail ? 12 : 6
        switch piece {
        case .smallWonder:
            block(-2.20,-0.72,0.37,0.38,0.04,0.12,pale)
            block(-2.20,-0.72,0.18,0.18,0.16,0.73,bronze,taper: 0.61)
            block(-2.20,-0.72,0.24,0.24,0.89,0.08,ochre,glow: 0.39)
            if detail {
                ring(-2.20,-0.72,0.97,0.18,0.10,0,bronze,count: 6)
            }
            return
        case .smallRuin:
            block(-0.74,-0.72,0.45,0.42,0.04,0.05,clay)
            block(-0.82,-0.79,0.14,0.15,0.09,0.33,pale)
            block(-0.63,-0.75,0.12,0.12,0.09,0.18,stone)
            if detail { block(-0.76,-0.58,0.30,0.09,0.09,0.06,stone*1.1) }
            return
        default: break
        }

        // Stagger the entrance, forecourt and main terrace. The fixed gap
        // between court and road leaves room for the original gate animation.
        block(x,-1.48,2.31,2.30,foot,0.028-foot,stone*0.93)
        yard(x,-1.48,2.18,2.16,clay*0.92,z:0.04)
        yard(x,-0.66,0.34,0.96,pale,z:0.047)
        for sign in sides {
            block(x+sign*1.11,-1.50,0.063,2.20,0.035,0.15,stone)
            block(x+sign*0.72,-0.39,0.82,0.072,0.035,0.12,stone)
            block(x+sign*0.28,-0.39,0.095,0.090,0.03,0.41,cedar)
            if detail {
                block(x+sign*0.28,-0.33,0.06,0.04,0.29,0.095,ochre,glow: 0.94)
                block(x+sign*1.11,-1.50,0.092,2.22,0.18,0.029,tile)
            }
        }
        block(x,-0.39,0.83,0.18,0.43,0.067,bronze)
        if piece == .lanternTower { roof(x,-0.39,0.87,0.25,0.49,0.14,tile) }
        for step in 0..<3 {
            let h = Float(step)
            block(x,-1.02-h*0.093,0.64-h*0.06,0.095,0.043,0.047*(h+1),pale)
        }
        block(x,y,1.72,1.22,0.041,0.149,stone*1.20,taper: 0.94)
        switch piece {
        case .lanternTower:
            if detail {
                for side in sides {
                    block(x+side*0.71,y,0.058,0.69,0.19,0.10,cedar)
                    for bay in -1...1 {
                        block(x+side*0.71,y+Float(bay)*0.29,0.056,0.057,0.29,0.14,ochre,glow:0.63)
                    }
                }
            }
            for tier in 0..<4 {
                let h = Float(tier), z = 0.19+h*0.385, w = 1.31-h*0.16
                block(x,y,w*0.61,w*0.59,z,0.266,timber)
                openings(x,y,w*0.61,w*0.59,z,0.266)
                roof(x,y,w,w*0.88,z+0.258,0.255,tile*1.14,ridge: 0.27)
                if detail {
                    for s in sides {
                        // Short ridge caps sit directly on the two gable ridges.
                        block(x+w*s*0.29,y,0.062,0.035,z+0.355,0.090,ochre)
                    }
                }
            }
            ring(x,y,1.845,0.32,0.07,0,ochre,count: segments)
        case .ribbedDome:
            block(x,y,1.19,1.00,0.19,0.60,pale)
            openings(x,y,1.19,1.00,0.19,0.60,bays: 5)
            ring(x,y,0.79,0.20,0.51,0.51,bronze,count: segments)
            ring(x,y,0.99,0.24,0.55,0.49,blue,count: segments)
            ring(x,y,1.23,0.26,0.49,0.24,blue*1.1,count: segments)
            ring(x,y,1.49,0.12,0.24,0,blue*1.2,count: segments)
            for s in sides {
                let u = x+s*0.695
                ring(u,y+0.39,0.19,0.98,0.117,0.085,pale,count: 6)
                ring(u,y+0.39,1.17,0.10,0.145,0.145,bronze,count: 6,close: true)
                ring(u,y+0.39,1.27,0.31,0.114,0,blue,count: 6)
            }
            if detail { block(x,y,1.58,0.037,0.037,0.20,ochre) }
        case .portico:
            block(x,y-0.15,1.12,0.56,0.19,0.75,stone)
            openings(x,y-0.15,1.12,0.56,0.19,0.75)
            for i in 0..<6 {
                let u = x+Float(i)*0.26-0.65
                for s in sides {
                    ring(u,y+0.45*s,0.19,0.74,0.074,0.058,pale,count:detail ? 8 : 4)
                    if detail { block(u,y+0.45*s,0.19,0.19,0.87,0.08,pale) }
                }
            }
            block(x,y,1.59,1.12,0.93,0.11,pale)
            roof(x,y,1.64,1.23,1.04,0.41,brick,ridge: 0.92,across: true)
        case .stairCourt:
            for i in 0..<4 {
                let n = Float(i), w = 1.52-0.24*n, d = 1.02-0.17*n
                block(x,y-0.09,w,d,0.19+n*0.20,0.20,clay*(1.09-n*0.064),taper:0.90)
                block(x,y+0.495-n*0.087,0.29,0.09,0.19,0.20*(n+1),pale)
            }
            house(x,y-0.09,0.59,0.48,0.36,walls: pale,tiles: brick,rise: 0.16,base: 0.99)
        case .belfry:
            house(x,y-0.14,1.44,0.75,0.66,walls: pale,tiles: tile,rise: 0.47,base: 0.19)
            block(x,y+0.28,0.51,0.50,0.19,1.17,stone*1.1)
            openings(x,y+0.28,0.51,0.50,0.19,1.17)
            block(x,y+0.28,0.59,0.56,1.36,0.09,pale)
            roof(x,y+0.28,0.60,0.60,1.45,0.68,tile,ridge:0.08)
        case .observatory:
            for i in 0..<3 {
                let n = Float(i), r = 0.55-n*0.094, z = 0.19+n*0.39
                ring(x,y,z,0.31,r,r*0.82,stone*1.12,count: 8)
                ring(x,y,z+0.31,0.08,r*1.11,r*1.11,bronze,count: 8,close:true)
            }
            for s in sides { block(x+0.22*s,y,0.051,0.054,1.36,0.34,timber) }
            ring(x,y,1.45,0.23,0.025,0.216,ochre,count: segments)
            ring(x,y,1.68,0.23,0.216,0,ochre,count: segments)
        case .glassLantern:
            for s in sides {
                block(x+0.57*s,y,0.24,0.84,0.19,1.40,pale)
                if detail {
                    for i in 0..<6 { block(x+0.57*s,y+0.426,0.18,0.021,0.32+Float(i)*0.21,0.076,blue,glow: 0.54) }
                }
            }
            block(x,y,0.89,0.69,0.19,1.17,blue)
            block(x,y,1.49,1.02,1.59,0.10,stone)
            for i in -2...2 {
                block(x+Float(i)*0.17,y+0.354,0.024,0.03,0.19,1.40,bronze)
            }
        case .excavations:
            // Exposed masonry and varying column heights identify an excavation.
            for i in 0..<5 {
                let u = x-0.61+Float(i)*0.30
                let h: Float = [0.91,0.37,0.23,0.66,1.03][i]
                ring(u,y-0.28,0.19,h,0.105,0.085,pale,count:segments,close:true)
                if i == 0 || i == 4 { block(u,y-0.28,0.23,0.22,0.19+h,0.063,stone) }
                block(u,y+0.31,0.22,0.16,0.19,0.115+Float(i%3)*0.06,stone)
            }
            block(x,y+0.08,0.86,0.18,0.19,0.16,bronze)
        case .smallWonder,.smallRuin: break
        }
    }
}
