import Foundation

/// Cartographic miniatures. +X is the heading and +Z is height. Every piece
/// has a stable key; the atlas contains no instance data or simulation state.
enum FieldMiniatures {
    enum Kind: String, CaseIterable, Sendable {
        case infantry, spear, shield, archer, crossbow, cavalry, heavy, horseArcher, elite, elephant
        case fleet, transport, merchant, pier, beacon, motor, tracked, scout
        var water: Bool { self == .fleet || self == .transport || self == .merchant }
    }
    struct Key: Hashable, Sendable {
        let family: Int
        let kind: Kind
        var name: String { "\(family)-\(kind.rawValue)" }
    }
    static let families = [0,1,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18]
    static func choose(style: Int, era: String, role: String, unit: String, landing: Bool) -> Key {
        let family: Int
        switch era {
        case "ww1": family = 16
        case "ww2": family = 17
        case "modern","coldwar": family = 18
        default: family = style
        }
        let kind: Kind
        switch role {
        case "Fleet": kind = .fleet
        case "Transport": kind = .transport
        case "Merchant": kind = .merchant
        case "Port": kind = landing ? .pier : .beacon
        default:
            if family >= 16 {
                switch role {
                case "cavalry","horseArcher": kind = .motor
                case "infantry" where unit == "MechInfantry": kind = .motor
                case "heavy","crossbow": kind = .tracked
                case "elite","archer": kind = .scout
                default: kind = .infantry
                }
            } else { kind = Kind(rawValue: role) ?? .infantry }
        }
        return Key(family: kind == .elephant && family != 13 ? 9 : family,kind: kind)
    }
    static var catalog: [Key] {
        families.flatMap { f in
            let roster: [Kind] = f >= 16 ? [.infantry,.motor,.tracked,.scout] :
                [.infantry,.spear,.shield,.archer,.crossbow,.cavalry,.heavy,.horseArcher,.elite] +
                ([9,13].contains(f) ? [.elephant] : [])
            return (roster + [.fleet,.transport,.merchant,.pier,.beacon]).map { Key(family:f,kind:$0) }
        }
    }
    typealias P = SIMD3<Float>
    typealias Vertex = PalaceMesh.Vertex
    static let blue = P(0.205,0.304,0.36), iron = P(0.27,0.29,0.30), gold = P(0.95,0.71,0.32)
    static let cream = P(0.93,0.84,0.67), wood = P(0.53,0.33,0.19), skin = P(0.82,0.60,0.42)
    static let ink = P(0.115,0.145,0.16), stone = P(0.63,0.57,0.50), brick = P(0.64,0.32,0.22)
    // Negative paint.w is the fraction of cloth which receives the owner's colour.
    final class Sculpt {
        var v = [Vertex]()
        init() { v.reserveCapacity(1800) }
        // Elliptical sections share the same seam at every station. This lets
        // knees, shoes, cruppers and faces change contour without overlapping
        // boxes or stacking dozens of capped cylinders inside one another.
        typealias Section = (P, Float, Float)
        func loft(_ path: [Section], _ sides: Int, _ albedo: P, _ dye: Float = 0,
                  alongX: Bool = false, base: Bool = false, cap: Bool = true) {
            func point(_ station: Section, _ x: Float, _ y: Float) -> P {
                let (p, a, b) = station
                return p + (alongX ? P(0, a*x, b*y) : P(a*x, b*y, 0))
            }
            var x: Float = 1, y: Float = 0
            let first = point(path[0],1,0), last = point(path[path.count-1],1,0)
            for n in 1...sides {
                let a = Float(n)*2*Float.pi / Float(sides)
                let u: Float = n == sides ? 1 : cos(a)
                let v: Float = n == sides ? 0 : sin(a)
                let scale = alongX ? 0.84 + 0.12*y - 0.06*x : 0.84 + 0.12*x - 0.08*y
                var l = point(path[0],x,y), r = point(path[0],u,v)
                if base && n > 1 && n < sides { triangle(first,r,l,albedo*0.6,dye) }
                for i in 1..<path.count {
                    let a = point(path[i],x,y), b = point(path[i],u,v)
                    face(l,r,b,a,albedo*scale,dye)
                    l = a; r = b
                }
                if cap && n > 1 && n < sides { triangle(last,l,r,albedo,dye) }
                x = u; y = v
            }
        }
        func triangle(_ a: P, _ b: P, _ c: P, _ color: P, _ dye: Float = 0) {
            let paint = SIMD4<Float>(color,-dye)
            v.append(Vertex(site:SIMD4(a,0),paint:paint))
            v.append(Vertex(site:SIMD4(b,0),paint:paint))
            v.append(Vertex(site:SIMD4(c,0),paint:paint))
        }
        func face(_ a:P,_ b:P,_ c:P,_ d:P,_ color:P,_ dye:Float=0,_ lamp:Float=0) {
            let paint = SIMD4<Float>(color,-dye)
            func vertex(_ p:P)->Vertex { Vertex(site:SIMD4(p,lamp),paint:paint) }
            v.append(vertex(a)); v.append(vertex(b)); v.append(vertex(c))
            v.append(vertex(a)); v.append(vertex(c)); v.append(vertex(d))
        }
        func block(_ x:Float,_ y:Float,_ z:Float,_ w:Float,_ d:Float,_ h:Float,
                   _ c:P,_ dye:Float=0, taper:Float=1, shift:Float=0, lamp:Float=0) {
            let l=x-w/2,r=x+w/2,b=y-d/2,f=y+d/2,t=z+h
            let A=P(l,b,z),B=P(r,b,z),C=P(r,f,z),D=P(l,f,z)
            let a=P(x-w*taper/2+shift,y-d*taper/2,t),b1=P(x+w*taper/2+shift,y-d*taper/2,t)
            let c1=P(b1.x,y+d*taper/2,t),e=P(a.x,c1.y,t)
            face(A,B,b1,a,c*0.96,dye,lamp); face(B,C,c1,b1,c*0.78,dye,lamp)
            face(C,D,e,c1,c*0.64,dye,lamp); face(D,A,a,e,c*0.84,dye,lamp)
            face(a,b1,c1,e,c*1.08,dye,lamp)
        }
        /// Faceted caps, surcoats, towers and lamp houses with a closed crown.
        func ring(_ x:Float,_ y:Float,_ z:Float,_ radius:Float,_ top:Float,_ h:Float,
                  _ c:P,_ sides:Int=8,_ dye:Float=0,depth:Float=1,dx:Float=0) {
            let mid=P(x+dx,y,z+h)
            var bottom=P(x+radius,y,z), upper=mid+P(top,0,0)
            for n in 1...sides {
                let a = Float(n)*2*Float.pi/Float(sides)
                let u=P(cos(a),sin(a)*depth,0)
                let b=P(x,y,z)+u*radius, t=mid+u*top
                face(bottom,b,t,upper,c*(0.79+0.17*cos(a+0.9)),dye)
                if top > 0.0001 && n > 1 && n < sides {
                    triangle(mid+P(top,0,0),upper,t,c*1.07,dye)
                }
                bottom=b; upper=t
            }
        }
        func spar(_ a:P,_ b:P,_ width:Float,_ c:P,_ dye:Float=0) {
            let delta=b-a
            let horizontal=hypot(delta.x,delta.y)
            let u=horizontal < 0.0001 ? P(1,0,0) : P(delta.y,-delta.x,0)/horizontal
            let other=P(u.y*delta.z,-u.x*delta.z,u.x*delta.y-u.y*delta.x)
            let v=other/max(0.0001,hypot(horizontal,delta.z))
            let p=(u+v)*(width/2), q=(u-v)*(width/2)
            face(a+p,b+p,b+q,a+q,c*0.77,dye); face(a+q,b+q,b-p,a-p,c*0.58,dye)
            face(a-p,b-p,b-q,a-q,c*0.93,dye); face(a-q,b-q,b+p,a+p,c,dye)
            face(b+p,b+q,b-p,b-q,c*1.1,dye)
        }
        func pennant(_ x:Float,_ y:Float,_ z:Float,_ h:Float,_ length:Float, fork:Bool) {
            block(x,y,z,0.024,0.024,h,wood)
            block(x,y,z+h,0.043,0.043,0.052,gold,taper:0.23)
            let a=P(x,y,z+h-0.02),b=a+P(-length*0.53,0.041,-0.021)
            let d=P(0,0,-length*0.48)
            face(a,b,b+d,a+d,cream,0.96)
            let f=a+P(-length,-0.027,-0.012)
            if fork {
                let notch = f+d*0.5+P(length*0.19,0.027,0)
                face(b,f,notch,b+d*0.5,cream,0.87)
                face(b+d*0.5,notch,f+d,b+d,cream,0.86)
            } else { face(b,f,f+d,b+d,cream,0.92) }
            let trim=P(0,0,0.016)
            face(a,b,b+trim,a+trim,gold)
            face(b,f,f+trim,b+trim,gold)
        }
        func crown(_ f:Int,_ x:Float,_ z:Float) {
            let h=z+0.055
            switch f {
            case 0: // lacquered neck skirt, knob and horsehair plume
                ring(x-0.045,0,z-0.092,0.119,0.095,0.128,blue,8,0.22)
                ring(x,0,z,0.135,0.065,0.107,iron)
                ring(x,0,z+0.092,0.052,0.03,0.043,gold,6)
                loft([(P(x,0,z+0.121),0.031,0.021),(P(x-0.064,0,z+0.195),0.067,0.034),
                      (P(x-0.131,0,z+0.203),0.035,0.009)],5,brick,0.26)
            case 4: // flared rear guard and crescent
                ring(x-0.025,0,z-0.011,0.176,0.102,0.11,iron,8)
                for s in [-1,1] as [Float] { spar(P(x+0.105,0,h),P(x+0.118,s*0.148,h+0.155),0.031,gold) }
            case 5:
                ring(x,0,z-0.023,0.096,0.146,0.085,cream,9)
                ring(x-0.017,0,h,0.142,0.074,0.069,cream,9)
                block(x-0.117,0,z-0.142,0.055,0.132,0.23,cream,0.35)
            case 6:
                ring(x,0,z,0.126,0.065,0.082,gold)
                for k in -2...2 {
                    let t=Float(k)*0.48
                    spar(P(x+sin(t)*0.105,0,z+cos(t)*0.071),P(x+sin(t)*0.205,0,z+cos(t)*0.216),0.056,brick,0.71)
                }
            case 7:
                ring(x,0,z-0.015,0.137,0.023,0.145,iron,6)
                block(x+0.102,0,z-0.075,0.027,0.03,0.145,gold)
                for s in [-1,1] as [Float] { block(x,s*0.101,z-0.111,0.095,0.042,0.125,iron) }
            case 8:
                ring(x,0,z-0.011,0.143,0.148,0.044,wood,8)
                ring(x,0,z+0.023,0.126,0.021,0.15,blue,7,0.55,dx:-0.068)
            case 9:
                ring(x,0,z,0.15,0.106,0.127,cream,10,0.46)
                ring(x-0.021,0,z+0.095,0.086,0.031,0.075,gold)
                spar(P(x+0.096,0,z+0.061),P(x-0.028,0,z+0.257),0.043,cream)
            case 10:
                block(x,0,z,0.192,0.213,0.11,cream,0.71,taper:0.92)
                block(x,0,h+0.038,0.205,0.23,0.037,gold)
                spar(P(x,0,z+0.112),P(x-0.097,0,z+0.229),0.076,brick)
            case 11:
                ring(x,0,z,0.135,0.089,0.062,gold)
                for i in -2...2 {
                    let y=Float(i)*0.098
                    spar(P(x-0.053,y*0.34,h),P(x-0.123,y,h+0.247-abs(y)*0.41),0.056,blue,0.5)
                }
            case 12:
                ring(x,0,z-0.015,0.147,0.093,0.152,brick,6,0.36)
                ring(x,0,z+0.098,0.126,0.014,0.102,gold,6)
            case 13: ring(x,0,z-0.01,0.203,0.015,0.16,cream,10)
            case 14:
                ring(x,0,z-0.015,0.192,0.182,0.027,ink,8,0,depth:0.77)
                block(x,0,z,0.14,0.172,0.136,iron,0.41,taper:1.12)
                spar(P(x,0.06,h),P(x-0.176,0.105,h+0.124),0.05,cream)
            case 15:
                ring(x,0,z-0.02,0.18,0.097,0.056,blue)
                ring(x,0,z+0.036,0.103,0.044,0.113,iron)
                block(x,0,z+0.135,0.047,0.047,0.083,brick)
            case 16: ring(x,0,z-0.01,0.159,0.082,0.091,stone,9)
            case 17:
                ring(x,0,z-0.018,0.137,0.122,0.039,iron)
                ring(x,0,z+0.021,0.122,0.074,0.081,iron)
            case 18:
                ring(x,0,z-0.015,0.146,0.095,0.128,blue,6)
                block(x+0.113,0,z-0.049,0.041,0.166,0.074,ink)
            default:
                ring(x,0,z-0.012,0.118,0.064,0.182,iron,7)
                block(x+0.086,0,z-0.013,0.060,0.227,0.042,ink)
            }
        }
        func mount(_ k:Kind) -> Float {
            let elephant=k == .elephant, broad=k == .heavy
            let hide=elephant ? stone : (broad ? wood*0.74 : wood*1.16)
            let h:Float=elephant ? 0.89 : 0.67
            let girth:Float=elephant ? 0.291 : 0.167
            let depth:Float=elephant ? 0.238 : 0.174
            // Body profiles, from croup through the flank and shoulder to the breast.
            loft([(P(-0.47,0,h-depth),0.064,0.091),(P(-0.321,0,h-depth),girth,depth),
                  (P(-0.03,0,h-depth-0.018),girth*0.94,depth*0.94),
                  (P(0.244,0,h-depth),girth,depth),(P(0.409,0,h-depth),girth*0.48,0.109)],
                  8,hide,alongX:true,base:true)
            let tail=P(-0.381,0,h-0.077)
            loft([(P(-0.624,-0.044,h-0.482),0.014,0.026),
                  (P(-0.572,0,h-0.346),0.049,0.072),
                  (P(-0.505,0,h-0.143),0.038,0.047),(tail,0.031,0.044)],5,ink,cap:false)
            for s in [-1,1] as [Float] {
                for t in [-1,1] as [Float] {
                    let x:Float=t*0.294, y=s*girth*0.61
                    let toe=x+s*t*(elephant ? 0.052 : 0.107)
                    let ankle=P(toe,y,0.054)
                    let knee=P(x+0.051*s*t+0.046*t,y,elephant ? 0.271 : 0.206)
                    let thigh=P(x-0.039*t,y,h-depth-0.114)
                    let scale:Float=elephant ? 1.63 : 1
                    loft([(ankle,0.035*scale,0.033*scale),
                          (knee,0.048*scale,0.041*scale),
                          (thigh,0.089*scale,0.054*scale),
                          (P(x,y,h-depth),0.097*scale,0.057*scale)],5,hide,cap:false)
                    loft([(P(toe+0.016,y,0),0.061*scale,0.045*scale),
                          (P(toe,y,0.069),0.039*scale,0.036*scale)],6,elephant ? stone*0.76 : ink)
                }
            }
            // Cloth follows the back and falls on both flanks. A gilded hem and
            // girth stay outside the barrel rather than sinking into the saddle.
            for s in [-1,1] as [Float] {
                let a=P(-0.283,0,h+0.034), b=P(0.117,0,h+0.034)
                let c=P(0.151,s*girth*1.04,h-0.06), d=P(-0.316,s*girth*1.04,h-0.06)
                let p=P(0.114,s*girth*1.09,h-0.203), q=P(-0.313,s*girth*1.09,h-0.237)
                face(a,b,c,d,cream,0.84)
                face(d,c,p,q,cream,0.78)
                face(q,p,p-P(0,0,0.021),q-P(0,0,0.021),gold)
                let dy=P(0,s*0.003,0)
                face(d+dy,d+dy+P(0.042,0,0),q+dy+P(0.042,0,0),q+dy,wood)
            }
            if elephant {
                loft([(P(0.401,0,h-0.353),0.114,0.136),(P(0.496,0,h-0.142),0.209,0.249),
                      (P(0.474,0,h+0.075),0.148,0.176),(P(0.451,0,h+0.127),0.094,0.102)],
                     8,stone,base:true)
                loft([(P(0.851,0,h-0.473),0.027,0.025),(P(0.756,0,h-0.523),0.054,0.041),
                      (P(0.709,0,h-0.247),0.063,0.065),(P(0.591,0,h-0.087),0.094,0.099)],
                     6,stone,base:true)
                for s in [-1,1] as [Float] {
                    loft([(P(0.426,s*0.253,h-0.328),0.037,0.052),(P(0.43,s*0.262,h-0.117),0.086,0.153),
                          (P(0.407,s*0.202,h+0.069),0.063,0.134)],7,stone*0.82,base:true)
                    block(0.625,s*0.156,h-0.092,0.04,0.032,0.028,ink)
                }
            } else {
                // Crest, poll, cheek, bridge and soft muzzle. Forehead and reins
                // meet at the side of the cheek instead of crossing the eye.
                loft([(P(0.24,0,h-0.148),0.154,0.136),(P(0.327,0,h+0.032),0.132,0.097),
                      (P(0.411,0,h+0.217),0.087,0.071)],8,hide,cap:false)
                loft([(P(0.133,0,h-0.016),0.071,0.054),(P(0.211,0,h+0.088),0.06,0.047),
                      (P(0.347,0,h+0.223),0.071,0.047),(P(0.438,0,h+0.267),0.035,0.026)],5,ink)
                loft([(P(0.372,0,h+0.191),0.055,0.059),(P(0.469,0,h+0.181),0.094,0.111),
                      (P(0.548,0,h+0.153),0.077,0.076),(P(0.646,0,h+0.081),0.057,0.049)],
                     8,hide,alongX:true,base:true,cap:false)
                loft([(P(0.621,0,h+0.095),0.064,0.054),(P(0.691,0,h+0.063),0.059,0.051),
                      (P(0.708,0,h+0.061),0.044,0.039)],6,hide*0.71,alongX:true)
                for s in [-1,1] as [Float] {
                    loft([(P(0.408,s*0.045,h+0.223),0.032,0.024),(P(0.39,s*0.065,h+0.346),0.007,0.006)],4,hide)
                    let eye=P(0.51,s*0.08,h+0.193)
                    face(eye+P(-0.022,s*0.012,0),eye+P(0,s*0.009,0.013),
                         eye+P(0.024,-s*0.005,0),eye+P(0,s*0.01,-0.014),ink)
                    let bit=P(0.573,s*0.082,h+0.118)
                    spar(P(0.426,s*0.096,h+0.206),bit,0.018,gold)
                    let held = s > 0 && k == .cavalry ? P(0.122,0.191,h+0.229) :
                        (s < 0 && k == .horseArcher ? P(0.315,-0.175,h+0.196) : P(0.155,s*0.171,h+0.144))
                    spar(bit,held,0.013,wood*0.63)
                    if broad {
                        let a=P(0.108,s*0.178,h-0.079), b=P(0.342,s*0.192,h-0.015)
                        let c=P(0.424,s*0.159,h-0.229), d=P(0.177,s*0.194,h-0.279)
                        face(a,b,c,d,iron)
                        face(c,d,d+P(0,0,-0.025),c+P(0,0,-0.025),gold)
                        face(b,c,P(0.479,0,h-0.237),P(0.488,0,h-0.002),blue)
                        face(a,b,P(0.312,s*0.076,h-0.018),P(0.104,s*0.089,h-0.059),iron)
                        face(b,P(0.488,0,h-0.002),P(0.411,0,h+0.005),P(0.312,s*0.076,h-0.018),iron)
                    }
                }
            }
            return h+0.025
        }
        func figure(_ f:Int,_ k:Kind) {
            let riding=[Kind.cavalry,.heavy,.horseArcher,.elephant].contains(k)
            let h=riding ? mount(k) : 0.385
            let armour=(k == .elite || k == .heavy) ? gold*0.87 : blue
            let shooting=k == .horseArcher || k == .archer
            let lean:Float=shooting ? 0.066 : 0.018
            let covered=k == .shield || k == .heavy
            for s in [-1,1] as [Float] {
                let side:Float=k == .elephant ? 0.333 : 0.215
                let foot=P(riding ? 0.037 : -s*0.059,s*(riding ? side : 0.089),riding ? h-0.235 : 0.063)
                let knee=P(riding ? 0.121 : foot.x*0.61+0.037,foot.y,h-(riding ? 0.098 : 0.16))
                loft([(foot,0.04,0.036),(knee,0.059,0.047),
                      (P(0,s*0.054,h+0.055),0.071,0.049)],5,ink,cap:false)
                let sole=foot-P(0,0,0.063)
                loft([(sole+P(0.036,0,0),0.094,0.054),(sole+P(0.028,0,0.041),0.086,0.052),
                      (foot+P(0,0,0.031),0.047,0.045)],6,wood*0.76)
                var hand=P(0.155,s*0.171,h+0.119)
                if covered && s > 0 { hand=P(0.191,0.204,h+0.135) }
                if shooting && s < 0 { hand=P(0.315,-0.175,h+0.171) }
                if k == .crossbow { hand=P(s > 0 ? 0.257 : 0.189,s*0.14,h+0.176) }
                if k == .spear || k == .cavalry {
                    if s > 0 { hand=P(0.122,0.191,h+0.204) }
                }
                if k == .elite || k == .scout {
                    if s > 0 { hand=P(0.066,0.194,h+0.107) }
                }
                let shoulder=P(lean,s*0.14,h+0.255)
                let elbow=P(lean+0.029,s*0.195,h+0.099)
                loft([(elbow,0.051,0.046),(shoulder,0.071,0.066)],5,armour,0.32,base:true,cap:false)
                let wrist=hand+(elbow-hand)*0.08
                spar(elbow,wrist,0.077,wood*0.83)
                loft([(hand-P(0,0,0.042),0.032,0.029),(hand,0.048,0.038),
                      (hand+P(0,0,0.043),0.031,0.029)],5,skin,base:true)
                loft([(P(lean,s*0.145,h+0.189),0.092,0.067),(shoulder,0.096,0.071),
                      (P(lean,s*0.131,h+0.302),0.056,0.041)],5,armour,0.27)
            }
            let longCoat = [0,4,5,8,12,15].contains(f)
            let bottom = h-(riding ? 0.022 : (longCoat ? 0.152 : 0.079))
            let hem:Float=riding ? 0.154 : 0.188
            loft([(P(0,0,bottom),hem,0.182),(P(0,0,h+0.091),0.103,0.124)],7,cream,0.81,cap:false)
            loft([(P(0,0,bottom-0.016),hem+0.002,0.184),(P(0,0,bottom),hem,0.182)],7,
                 k == .elite ? gold : blue,cap:false)
            // Tailored waist, ribcage and neckline. The short overlapping lapel
            // sits directly on the chest plane, with no detached hanging bars.
            loft([(P(0,0,h+0.071),0.101,0.12),(P(lean,0,h+0.232),0.131,0.153),
                  (P(lean,0,h+0.299),0.095,0.12)],8,armour,0.35)
            loft([(P(0,0,h+0.077),0.117,0.137),(P(lean*0.33,0,h+0.122),0.121,0.142)],8,wood,cap:false)
            block(0.123+lean*0.26,0,h+0.077,0.025,0.055,0.046,gold)
            loft([(P(lean+0.008,0,h+0.284),0.057,0.063),(P(lean+0.011,0,h+0.34),0.086,0.084),
                  (P(lean,0,h+0.398),0.099,0.094),(P(lean,0,h+0.46),0.098,0.093)],8,skin,cap:false)
            for s in [-1,1] as [Float] {
                let brow=P(lean+0.104,0,h+0.384), edge=P(lean+0.08,s*0.059,h+0.388)
                let drop=P(-0.001,0,-0.014)
                let inner=brow+(edge-brow)*0.24
                face(inner,edge,edge+drop,inner+drop,ink)
                let neck=P(lean+0.084,s*0.067,h+0.297)
                let chest=P(lean+0.128,s*0.031,h+0.228)
                let end=P(lean*0.51+0.119,0,h+0.122)
                let tape=P(0.005,s*0.021,0)
                face(neck,chest,chest+tape,neck+tape,cream)
                face(chest,end,end+tape,chest+tape,cream)
            }
            let nose=P(lean+0.113,0,h+0.352)
            triangle(P(lean+0.091,-0.018,h+0.345),nose,P(lean+0.1,0,h+0.385),skin*0.82)
            triangle(P(lean+0.1,0,h+0.385),nose,P(lean+0.091,0.018,h+0.345),skin)
            crown(f,lean,h+0.427)
            if covered {
                // Domed boss and a contrasting rim around a curved face.
                let center=P(0.245,0.236,h+0.136)
                let width:Float=riding ? 0.138 : 0.178
                loft([(center-P(0.031,0,0),width,0.211),(center,width+0.007,0.217)],10,gold,alongX:true,base:true,cap:false)
                loft([(center,width+0.007,0.217),(center+P(0.012,0,0),width-0.009,0.201)],10,gold,alongX:true,cap:false)
                loft([(center+P(0.012,0,0),width-0.009,0.201),(center+P(0.043,0,0),0.058,0.066)],10,cream,0.83,alongX:true,cap:false)
                loft([(center+P(0.043,0,0),0.058,0.066),(center+P(0.082,0,0),0.022,0.025)],10,gold,alongX:true)
            } else if shooting {
                let grip=P(0.326,-0.175,h+0.17)
                for s in [-1,1] as [Float] {
                    let mid=grip+P(-0.035,0,s*0.181)
                    spar(grip,mid,0.029,wood)
                    spar(mid,grip+P(-0.138,0,s*0.348),0.022,wood)
                }
                spar(P(-0.068,0.077,h+0.026),P(-0.142,0.118,h+0.356),0.081,wood)
            } else if k == .crossbow {
                spar(P(0.185,-0.137,h+0.167),P(0.265,0.205,h+0.189),0.055,wood)
                block(-0.115,0,h+0.058,0.133,0.222,0.287,stone)
            } else if k == .scout || k == .elite {
                for s in [-1,1] as [Float] {
                    let a=P(-0.065,0,h+0.275), b=P(-0.027,s*0.14,h+0.27)
                    let c=P(-0.218,s*0.202,h-0.116), d=P(-0.286,0,h-0.163)
                    face(a,b,c,d,brick,0.82)
                    face(c,d,d-P(0,0,0.018),c-P(0,0,0.018),gold)
                }
                pennant(0.066,0.194,h+0.021,0.748,0.392,fork:true)
            } else if k == .spear || k == .cavalry {
                spar(P(0.073,0.191,h-0.243),P(0.196,0.191,h+0.863),0.028,wood)
                block(0.16,0.19,h+0.704,0.148,0.026,0.091,cream,0.84)
            } else {
                block(-0.142,0,h+0.04,0.118,0.217,0.243,wood)
                pennant(-0.15,0.085,h,0.683,0.309,fork:false)
            }
        }

        // Waterline and rig are drawn in the direction of travel. Bow, stern, sail
        // geometry and deck cargo distinguish families even in a silhouette view.
        func ship(_ f:Int,_ k:Kind) {
            let open = [7,8,10,11,12,13].contains(f)
            let deep = k == .transport
            let cargo = k == .merchant
            let steel = f >= 16
            let breadth:Float = (deep ? 0.247 : (cargo ? 0.20 : 0.166)) * (open ? 0.86 : 1)
            let top:Float = steel ? 0.194 : (open ? 0.118 : 0.156)
            let ends: (Float,Float,Float)
            switch f {
            case 0: ends=(0.25,0.117,0.9) // broad stern
            case 4: ends=(0.184,0.192,0.61)
            case 5: ends=(0.146,0.183,0.42)
            case 6: ends=(0.202,0.07,0.3)
            case 7: ends=(0.31,0.32,0.08)
            case 8: ends=(0.118,0.151,0.67)
            case 9: ends=(0.142,0.253,0.49)
            case 10: ends=(0.062,0.071,0.98)
            case 11: ends=(0.107,0.128,0.52)
            case 12: ends=(0.137,0.143,0.82)
            case 13: ends=(0.176,0.212,0.23)
            case 14: ends=(0.35,0.12,0.72)
            case 15: ends=(0.095,0.19,1.0)
            default: ends=(0.078,0.099,0.63)
            }
            // Sweep the sheer through three strakes. A darker waterline marks
            // the draft; the upper rail follows the exact curve of the deck.
            let sections: [(Float,Float,Float)] = [
                (-0.78,ends.2,ends.0),(-0.669,0.68+ends.2*0.25,ends.0*0.34),
                (-0.54,0.92,0.018),(-0.09,1,0),(0.38,0.89,0.007),
                (0.514,0.76,ends.1*0.17),(0.631,0.543,ends.1*0.39),(0.81,0.029,ends.1)]
            func deck(_ i:Int,_ side:Float)->P { let (x,w,h)=sections[i]; return P(x,side*w*breadth,top+h) }
            func keel(_ i:Int,_ side:Float)->P { let (x,w,_)=sections[i]; return P(x*0.837,side*w*breadth*0.58,0.006) }
            let hull = steel ? blue : wood
            let wale = steel ? cream : gold
            let rim = P(0,0,0.023)
            for i in 1..<sections.count {
                for s in [-1,1] as [Float] {
                    let a=deck(i-1,s), b=deck(i,s), l=keel(i-1,s), r=keel(i,s)
                    let p=l+(a-l)*0.41+P(0,a.y*0.153,0)
                    let q=r+(b-r)*0.41+P(0,b.y*0.153,0)
                    let light:Float=s>0 ? 0.84 : 1
                    face(l,r,q,p,hull*(light*0.58))
                    face(p,q,b,a,hull*light)
                    let inset=P(0,-s*0.012,0)
                    face(a,b,b+rim,a+rim,wale*0.82,0.13)
                    face(a+rim,b+rim,b+rim+inset,a+rim+inset,wale)
                    if (2...4).contains(i) {
                        for u in [0.27,0.69] as [Float] {
                            let x=a+(b-a)*u
                            let y=p+(q-p)*u
                            let half=(b-a)*(i==2 ? 0.088 : 0.062)
                            let low=x+(y-x)*0.53+P(0,s*0.005,0)
                            let high=x+(y-x)*0.21+P(0,s*0.005,0)
                            face(low-half,low+half,high+half,high-half,ink)
                        }
                    }
                }
                face(deck(i-1,-1),deck(i-1,1),deck(i,1),deck(i,-1),steel ? stone : wood*1.24)
            }
            for i in [0,sections.count-1] {
                let a=deck(i,-1),b=deck(i,1),l=keel(i,-1),r=keel(i,1)
                let p=l+(a-l)*0.41+P(0,a.y*0.153,0),q=r+(b-r)*0.41+P(0,b.y*0.153,0)
                face(l,r,q,p,hull*0.54)
                face(p,q,b,a,hull*0.87)
                face(a,b,b+rim,a+rim,wale)
            }
            if steel {
                let x:Float = f == 18 ? -0.415 : -0.318
                block(x,0,top,0.313,breadth*1.41,0.183,cream,taper:0.91)
                block(x+0.052,0,top+0.18,0.221,breadth*1.67,0.068,ink)
                block(x+0.052,0,top+0.248,0.248,breadth*1.81,0.033,cream)
                if f == 18 {
                    block(x-0.11,0,top+0.195,0.117,0.117,0.312,blue,0.6,taper:0.52)
                    block(x-0.11,0,top+0.499,0.059,0.239,0.049,stone)
                } else {
                    for i in 0..<(f == 16 ? 2 : 1) {
                        let x = -0.066+Float(i)*0.136
                        ring(x,0,top,0.049,0.046,0.352,brick,7,0.24,dx:-0.032)
                        ring(x-0.032,0,top+0.34,0.052,0.052,0.066,ink)
                    }
                }
            } else if open && f != 13 {
                for i in -2...2 {
                    let x=Float(i)*0.19
                    block(x,0,top,0.057,breadth*1.71,0.049,cream)
                    if f == 7 || f == 11 {
                        for s in [-1,1] as [Float] {
                            spar(P(x,0,top+0.071),P(x-0.142,s*0.328,0.017),0.024,wood)
                        }
                    }
                }
                if f == 10 {
                    for s in [-1,1] as [Float] { block(0,s*breadth,0.011,1.447,0.107,0.073,cream) }
                }
                if f == 12 { ring(-0.302,0,top,0.119,0.125,0.076,stone) }
            } else {
                let masts = [0,4,14,15].contains(f) ? 2 : 1
                for i in 0..<masts {
                    let x:Float=masts == 2 ? (i==0 ? -0.16 : 0.37) : 0.095
                    let h:Float=i==0 ? 0.89 : 0.648
                    block(x,0,top,0.031,0.031,h,wood)
                    let high=top+h-0.074, low=top+(cargo || deep ? 0.245 : 0.201)
                    if f == 5 || f == 9 || f == 13 {
                        let aft=P(x-0.47,0.056,high+0.083), fore=P(x+0.355,0.012,low)
                        let belly=P(x-0.284,0.112,low+0.035)
                        spar(aft,fore,0.021,wood)
                        let mid=(fore+aft)*0.5
                        let puff=(aft+belly+fore)/3+P(0,0.089,0)
                        triangle(aft,mid,puff,cream)
                        triangle(mid,fore,puff,cream*0.93)
                        triangle(fore,belly,puff,cream*0.87,0.2)
                        triangle(belly,aft,puff,cream*0.92)
                        spar(P(x,0,high),aft,0.009,ink)
                        spar(P(x,0,high),P(x-0.269,-breadth*0.965,top+0.018),0.009,ink)
                    } else {
                        let east = [0,4,15].contains(f)
                        let width:Float=i==1 ? 0.126 : 0.239
                        func point(_ row:Int,_ s:Float)->P {
                            let u=Float(row)/4
                            let bow:Float=f == 4 ? 0.127 : 0.076
                            let fullness=bow*sin(u*Float.pi)*(1-s*s*0.51)
                            let span=s*width*(east ? 1-0.33*u : 1)
                            return P(x+span+fullness*0.57+0.018,-s*width*0.63+fullness+0.016,
                                     low+u*(high-low)+(east ? s*u*0.054 : 0)-0.019*(1-s*s)*(1-u))
                        }
                        for j in 1...4 {
                            for side in [-1,1] as [Float] {
                                let a=point(j,side),b=point(j,0),c=point(j-1,0),d=point(j-1,side)
                                face(a,b,c,d,cream*(side>0 ? 0.94 : 1),j==2 ? 0.63 : 0.04)
                                let lip=P(0.002,0.003,0.011)
                                if east || j == 4 {
                                    face(a,b,b+lip,a+lip,wood)
                                }
                                let seam=P(0.008*side,-0.005*side,0)
                                face(a,d,d+seam,a+seam,wood*1.29)
                            }
                        }
                        spar(point(4,-1),point(4,1),0.017,wood)
                        for side in [-1,1] as [Float] {
                            spar(point(4,side),P(x,0,top+h-0.011),0.008,wood*0.72)
                            spar(P(x,0,high),P(x-0.28,side*breadth*0.942,top+0.018),0.009,ink)
                        }
                    }
                }
                if f == 14 || f == 0 { block(-0.543,0,top+0.022,0.252,0.276,0.191,wood,taper:1.15) }
                if f == 6 {
                    for side in [-1,1] as [Float] {
                        for i in -3...3 { spar(P(Float(i)*0.135,0,top),P(Float(i)*0.135-0.15,side*0.41,0.018),0.029,cream) }
                    }
                }
            }
            // Working decks and region-specific stern silhouettes.
            switch f {
            case 0:
                block(-0.54,0,top+0.193,0.33,0.35,0.091,blue,taper:0.53)
                for side in [-1,1] as [Float] {
                    for i in -1...1 {
                        let x = -0.542 + Float(i)*0.078
                        let a=P(x,side*0.152,top+0.105), b=P(x,side*0.158,top+0.168)
                        let w=P(0.026,0,0)
                        face(a-w,a+w,b+w,b-w,ink)
                    }
                }
            case 1:
                for s in [-1,1] as [Float] { spar(P(-0.67,s*0.071,top+0.12),P(-0.39,s*0.147,top+0.308),0.039,wood) }
            case 4:
                block(-0.541,0,top+0.033,0.206,0.224,0.181,cream,taper:0.92)
                block(-0.541,0,top+0.202,0.251,0.311,0.113,blue,taper:0.31)
            case 5:
                spar(P(-0.487,0,top+0.043),P(-0.852,0,top+0.36),0.061,wood)
            case 7:
                spar(P(0.73,0,top+0.192),P(0.829,0,top+0.373),0.084,wood)
                block(0.797,0,top+0.358,0.132,0.092,0.076,gold)
            case 8:
                for i in 0...2 { ring(-0.354+Float(i)*0.108,0,top+0.05,0.049,0.045,0.091,wood) }
            case 9:
                for side in [-1,1] as [Float] {
                    spar(P(-0.318,0,top+0.023),P(-0.31,side*0.411,0.096),0.033,wood)
                    block(-0.223,side*0.401,0.034,0.522,0.059,0.081,wood,taper:0.84)
                }
            case 11:
                block(-0.317,0,top+0.05,0.264,0.218,0.166,brick,0.48,taper:0.81)
            case 13:
                for x in [-0.512,-0.314] as [Float] { block(x,0,top+0.06,0.11,0.172,0.14,wood) }
                block(-0.41,0,top+0.179,0.351,0.294,0.076,cream,taper:0.61)
            case 14:
                block(-0.577,0,top+0.208,0.126,0.284,0.082,blue,taper:0.81)
            case 15:
                block(-0.514,0,top+0.028,0.24,0.231,0.139,blue,taper:0.72)
                for side in [-1,1] as [Float] { block(-0.526,side*0.132,top+0.132,0.268,0.05,0.078,wood) }
            default: break
            }
            for side in [-1,1] as [Float] {
                for i in 2...4 {
                    let a=deck(i,side)
                    block(a.x,side*(abs(a.y)+0.002),a.z,0.019,0.023,0.079,wood)
                    if i < 4 { spar(a+P(0,0,0.074),deck(i+1,side)+P(0,0,0.074),0.012,cream) }
                }
            }
            if cargo {
                for i in 0..<3 {
                    let x=0.15+Float(i)*0.116
                    let height:Float=i==1 ? 0.165 : 0.105
                    block(x,0,top+0.005,0.105,breadth*1.33,height,i==1 ? brick : cream,0.17)
                    block(x,0,top+0.005,0.013,breadth*1.36,height+0.003,wood*0.77)
                }
            } else if deep {
                block(0.257,0,top,0.37,breadth*1.62,0.139,stone)
                block(0.257,0,top+0.139,0.392,breadth*1.76,0.065,cream,0.53,taper:0.62)
            } else {
                block(0.348,0,top,0.176,0.205,0.089,blue,taper:0.83)
                if [0,4,14,15].contains(f) {
                    block(0.348,0,top+0.088,0.175,0.198,0.018,wood)
                } else {
                    pennant(0.348,0,top+0.087,0.323,0.193,fork:true)
                }
            }
            pennant(-0.689,0,top+ends.0*0.56,0.318,0.221,fork:false)
        }
        // A mooring at the game port, never an invented extension of the coastline.
        func harbour(_ f:Int,_ pier:Bool) {
            let modern=f>=16
            let base:Float=pier ? 0.122 : 0.101
            if pier {
                for y in [-0.22,0.22] as [Float] {
                    for x in [-0.604,-0.212,0.196,0.594] as [Float] {
                        loft([(P(x,y,0),0.041,0.041),(P(x,y,0.197),0.037,0.037)],6,wood)
                        loft([(P(x,y,0.169),0.039,0.039),(P(x,y,0.182),0.039,0.039)],6,cream,cap:false)
                    }
                }
                block(0,0,0.057,1.368,0.489,0.064,wood*0.79)
                for i in -6...6 {
                    let x=Float(i)*0.104
                    let a=P(x-0.049,-0.231,0.133), b=P(x+0.049,-0.231,0.133)
                    let d=P(0,0.462,0), h=P(0,0,0.013)
                    face(a,b,b+d,a+d,i%3 == 0 ? stone*1.15 : stone*1.04)
                    face(a,b,b-h,a-h,wood); face(a+d,b+d,b+d-h,a+d-h,wood)
                }
                // The warehouse, hatch, casements and lintels sit on the same
                // pilings as the cargo. A two-sided eave shades the light wall.
                block(-0.468,0,0.129,0.273,0.372,0.232,cream)
                block(-0.468,0,0.346,0.313,0.408,0.029,wood)
                block(-0.468,0,0.371,0.341,0.458,0.112,blue,taper:0.39)
                block(-0.468,0,0.477,0.15,0.031,0.022,iron)
                block(-0.329,0,0.133,0.013,0.126,0.171,wood)
                for side in [-1,1] as [Float] {
                    let low=P(-0.552,side*0.189,0.213), high=low+P(0,0,0.099)
                    let w=P(0.161,0,0)
                    face(low,low+w,high+w,high,blue*0.78)
                    let off=P(0,side*0.002,0)
                    for u in [0,0.5,1] as [Float] {
                        let a=low+w*u+off,b=high+w*u+off,t=P(0.014,0,0)
                        face(a,b,b+t,a+t,wood)
                    }
                    let cap=P(0,0,0.012)
                    face(low,low-cap,low+w-cap,low+w,wood)
                    face(high,high+cap,high+w+cap,high+w,wood)
                }
                for i in 0...1 {
                    let x=0.389+Float(i)*0.162
                    let height:Float=i==0 ? 0.189 : 0.124
                    block(x,0,base,0.149,0.201,height,wood*1.22)
                    for s in [-1,1] as [Float] {
                        let a=P(x-0.069,s*0.102,0.139),b=P(x+0.069,s*0.102,base+height)
                        let t=P(0,0,-0.014)
                        face(a,b,b+t,a+t,wood*0.68)
                    }
                    block(x,0,base+height,0.144,0.015,0.006,wood*0.68)
                }
            } else {
                ring(0,0,0.006,0.392,0.306,0.114,stone,8)
                ring(0,0,base,0.272,0.237,0.098,stone*1.14,8)
                for side in [-1,1] as [Float] {
                    block(0.054,side*0.147,0.219,0.052,0.036,0.101,wood)
                    block(0.054,side*0.147,0.32,0.064,0.042,0.013,stone)
                    block(0,side*0.15,0.475,0.048,0.023,0.089,ink,taper:0.7)
                }
                for i in 0..<3 {
                    let t=Float(i)
                    block(0.339-t*0.045,0,0.049,0.083,0.141,0.069+t*0.042,stone*(0.93+t*0.065))
                }
            }
            if modern && pier {
                let tower:Float=f == 16 ? 0.406 : (f == 17 ? 0.551 : 0.688)
                let p=P(-0.059,0,base+tower)
                for side in [-1,1] as [Float] { spar(P(-0.094,side*0.166,base),p,0.052,blue) }
                let jib=p+P(0.59,0,f==18 ? 0 : 0.197)
                spar(p,jib,0.053,gold); spar(jib,jib-P(0,0,0.227),0.017,ink)
                spar(p+P(0,0,0.176),jib,0.017,stone)
                block(p.x,p.y,p.z,0.123,0.139,0.175,brick)
                if f == 18 { block(0.249,0.13,base,0.414,0.124,0.129,blue,0.65) }
                if f == 16 { ring(0.21,0,base,0.082,0.069,0.146,iron) }
                return
            }
            // Daymarks keep a characteristic silhouette even if their lamps are dark.
            let shaft:Float=pier ? 0.089 : 0.18
            let z:Float=base+(pier ? 0.422 : 0.67)
            let upper=z+0.182
            ring(0,0,base,shaft,shaft*0.66,z-base,cream,6)
            ring(0,0,z-0.213,shaft*0.82,shaft*0.748,0.123,brick,6,0.44)
            ring(0,0,z-0.052,shaft*0.71,0.193,0.052,stone,8)
            ring(0,0,z,0.218,0.197,0.039,wood,8)
            block(0,0,z+0.033,0.212,0.221,0.162,gold,lamp:1)
            for s in [-1,1] as [Float] {
                for x in [-0.106,0.106] as [Float] {
                    block(x,s*0.111,z+0.029,0.023,0.022,0.157,blue)
                }
            }
            ring(0,0,upper-0.017,0.198,0.196,0.021,wood,8)
            func roof(_ r:Float,_ h:Float,_ up:Float=0,_ sides:Int=6) {
                ring(0,0,upper+up,r,0.046,h,blue,sides)
            }
            switch f {
            case 0: roof(0.279,0.143); roof(0.176,0.147,0.108)
            case 4: roof(0.308,0.161,0,4); block(0,0,upper+0.122,0.251,0.073,0.077,wood)
            case 5: ring(0,0,upper,0.183,0.205,0.112,blue); roof(0.206,0.151,0.11,9)
            case 6: block(0,0,upper,0.419,0.404,0.173,stone,taper:0.217)
            case 7: roof(0.23,0.314,0,4); block(0,0,upper+0.244,0.235,0.034,0.044,gold)
            case 8: roof(0.245,0.192); pennant(0,0,upper+0.12,0.346,0.21,fork:true)
            case 9: roof(0.24,0.12,0,8); ring(0,0,upper+0.105,0.093,0.031,0.201,gold)
            case 10: for i in 0...2 { let a=Float(i); block(0,0,upper+a*0.071,0.399-a*0.092,0.4-a*0.102,0.075,stone) }
            case 11: roof(0.234,0.101,0,4); for i in -1...1 { block(Float(i)*0.062,0,upper+0.051,0.041,0.048,0.19,brick,taper:0.52) }
            case 12: block(0,0,upper,0.418,0.425,0.094,brick); roof(0.166,0.124,0.089,4)
            case 13: roof(0.317,0.193,0,8); roof(0.139,0.145,0.167,8)
            case 14: roof(0.217,0.138); ring(0,0,upper+0.122,0.072,0.056,0.157,iron); roof(0.104,0.102,0.257)
            case 15: roof(0.333,0.118,0,4); roof(0.226,0.104,0.105,4); roof(0.119,0.114,0.208,4)
            case 16: roof(0.218,0.134,0,10); ring(0,0,upper+0.083,0.027,0.021,0.185,iron)
            case 17: ring(0,0,upper,0.213,0.164,0.084,brick); pennant(0,0,upper+0.077,0.269,0.185,fork:false)
            case 18: block(0,0,upper,0.333,0.313,0.058,iron); block(0,0,upper+0.052,0.038,0.036,0.304,blue); block(0,0,upper+0.232,0.296,0.031,0.061,cream)
            default: roof(0.207,0.254,0,7)
            }
        }
        func carrier(_ f:Int,_ tracked:Bool) {
            let tire:Float=tracked ? 0.14 : 0.117
            for s in [-1,1] as [Float] {
                for x in [-0.411,0,0.411] as [Float] {
                    let center=P(x,s*0.299,tire)
                    let width=P(0,s*0.091,0), lip=P(0,s*0.009,0)
                    var previous=P(tire,0,0)
                    for i in 1...10 {
                        let angle=Float(i)*Float.pi/5
                        let next=P(cos(angle)*tire,0,sin(angle)*tire)
                        let a=center+previous,b=center+next
                        let p=center+previous*0.54+lip,q=center+next*0.54+lip
                        face(a,b,b-width,a-width,ink*(0.83+0.15*sin(angle)))
                        face(a,b,q,p,tracked ? iron : ink*1.27)
                        triangle(p,q,center+lip,stone)
                        previous=next
                    }
                }
                if tracked { block(0,s*0.236,0.018,1.161,0.122,0.219,iron,taper:1.112) }
            }
            block(0,0,0.166,1.123,0.498,0.188,blue,0.371,taper:0.94)
            if tracked {
                block(0.024,0,0.341,0.882,0.455,0.158,stone,0.58,taper:0.73)
                ring(f == 16 ? -0.215 : 0,0,0.485,0.207,0.145,0.148,blue,6,0.53)
                if f == 16 {
                    for side in [-1,1] as [Float] {
                        spar(P(-0.534,side*0.25,0.164),P(-0.334,side*0.25,0.462),0.096,iron)
                        spar(P(-0.334,side*0.25,0.462),P(0.312,side*0.25,0.462),0.096,iron)
                        spar(P(0.312,side*0.25,0.462),P(0.525,side*0.25,0.164),0.096,iron)
                    }
                }
                if f == 18 { block(-0.282,0,0.497,0.178,0.335,0.119,ink,taper:0.821) }
            } else {
                block(0.187,0,0.337,0.336,0.434,0.316,stone,0.4,taper:0.904)
                block(0.196,0,0.466,0.331,0.428,0.113,ink,taper:0.965)
                for s in [-1,1] as [Float] {
                    block(0.55,s*0.159,0.256,0.028,0.072,0.048,cream,lamp:1)
                    block(0.17,s*0.211,0.462,0.023,0.021,0.119,blue)
                }
                block(0.187,0,0.642,0.339,0.443,0.031,blue)
                block(-0.277,0,0.337,0.471,0.438,0.279,cream,0.29,taper:f == 16 ? 0.593 : 0.946)
                if f == 18 { block(-0.338,0,0.606,0.302,0.294,0.076,blue) }
            }
            pennant(-0.401,0.177,0.384,0.392,0.237,fork:false)
        }
    }

    // Ground-space ellipses share the exact heading, scale and formation
    // offset used by both the atlas sculpt and the high-detail study mesh.
    private static func impression(_ x: Float, _ y: Float) -> [Vertex] {
        let uv: [SIMD2<Float>] = [SIMD2(-1,-1), SIMD2(1,-1), SIMD2(-1,1),
                                   SIMD2(-1,1), SIMD2(1,-1), SIMD2(1,1)]
        return uv.map { p in
            Vertex(site: SIMD4(p.x * x, p.y * y, 0, -8), paint: SIMD4(p.x, p.y, 0, 0))
        }
    }
    private static let foot = impression(0.25, 0.23)
    private static let hoof = impression(0.51, 0.27)
    private static let broad = impression(0.69, 0.38)
    static func contact(_ kind: Kind) -> [Vertex]? {
        switch kind {
        case .pier, .beacon, .fleet, .merchant, .transport: return nil
        case .cavalry, .heavy, .horseArcher: return hoof
        case .elephant, .motor, .tracked: return broad
        default: return foot
        }
    }

    static func mesh(_ key: Key) -> [Vertex] {
        let m = Sculpt()
        switch key.kind {
        case .fleet,.merchant,.transport: m.ship(key.family,key.kind)
        case .pier,.beacon: m.harbour(key.family,key.kind == .pier)
        case .motor,.tracked: m.carrier(key.family,key.kind == .tracked)
        default: m.figure(key.family,key.kind)
        }
        return m.v
    }
}
