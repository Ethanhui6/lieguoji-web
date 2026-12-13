import Foundation
import LieguojiCore

@main struct OceanPatchProbe {
    static func main() {
        let sizes:[(Double,Double)]=[(320,568),(390,844),(428,926),(844,390),(1024,768),(1440,900)]
        let map:(Double,Double)=(1667.125,936.25)
        var peak=0, total=0, skipped=0
        for (width,height) in sizes {
            for angle in -8...8 {
                for x in [0,0.125,13.51,833.75,map.0-0.16,map.0] {
                    for y in [0,0.25,map.1*0.5,map.1-0.081,map.1] {
                        for scale in [8,12,12.01,13,16,24,34,52] as [Double] {
                            let cam=MapCamera(centerX:x,centerY:y,scale:scale)
                                .oriented(heading:Double(angle)*0.311,pitch:MapCamera.tabletopPitch(at:scale))
                            let patch=OceanPatch.visible(cam,width:width,height:height,mapWidth:Float(map.0),mapHeight:Float(map.1))
                            if scale<=12 { precondition(patch==nil);continue }
                            guard let patch else { skipped+=1;continue }
                            let d=patch.descriptor
                            let w=Int(d.z),h=patch.cells/w
                            precondition(patch.cells<=16_384 && w*h==patch.cells && d.x.rounded()==d.x && d.y.rounded()==d.y)
                            let dx=Double(d.w)
                            let rect=(Double(d.x)*dx,Double(d.y)*dx,(Double(d.x)+Double(w))*dx,(Double(d.y)+Double(h))*dx)
                            let e=cam.halfExtents(width:width,height:height)
                            precondition(rect.0<=max(x-e.x,0) && rect.1<=max(y-e.y,0))
                            precondition(rect.2>=min(x+e.x,map.0) && rect.3>=min(y+e.y,map.1))
                            total+=1; peak=max(peak,patch.cells)
                        }
                    }
                }
            }
        }
        precondition(total>17500)
        let cam=MapCamera(centerX:200,centerY:200,scale:14).oriented(heading:0,pitch:0.5)
        precondition(OceanPatch.visible(cam,width:16000,height:10000,mapWidth:2000,mapHeight:1500)==nil)
        precondition(OceanPatch.visible(cam,width:0,height:1024,mapWidth:2000,mapHeight:1500)==nil)
        print("PASS clipped visible ocean cells",total,"peak cells",peak,"fallback",skipped)
    }
}
