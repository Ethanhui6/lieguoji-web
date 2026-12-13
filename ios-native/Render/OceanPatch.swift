import Foundation
import LieguojiCore

/// Fixed world lattice, trimmed to the current inverse-projected viewport.
/// A zero descriptor selects the original single quad. Water never changes
/// the picker, coast mask or land stencil.
struct OceanPatch {
    let descriptor: SIMD4<Float>
    let cells: Int
    static func visible(_ camera:MapCamera, width:Double, height:Double,
                        mapWidth:Float, mapHeight:Float) -> Self? {
        guard width.isFinite, height.isFinite, width>0, height>0,
              mapWidth>0, mapHeight>0, camera.scale>12, camera.pitch>0.02 else { return nil }
        let e=camera.halfExtents(width:width,height:height)
        let dx=1.5
        let l=floor(max(0,camera.centerX-e.x-2)/dx)
        let r=ceil(min(Double(mapWidth),camera.centerX+e.x+2)/dx)
        let t=floor(max(0,camera.centerY-e.y-2)/dx)
        let b=ceil(min(Double(mapHeight),camera.centerY+e.y+2)/dx)
        guard l.isFinite,t.isFinite,r.isFinite,b.isFinite,r>l,b>t,(r-l)*(b-t)<=16_384 else { return nil }
        return Self(descriptor:SIMD4(Float(l),Float(t),Float(r-l),Float(dx)),cells:Int((r-l)*(b-t)))
    }
}
