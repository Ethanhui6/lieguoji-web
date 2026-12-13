/// Two low, uneven stones and a tuft of reeds. Local +y faces the channel.
/// One instance fits a disk of radius 0.51, including the tips of the stems.
enum BankReeds {
    typealias P = SIMD3<Float>

    static func mesh() -> [PalaceMesh.Vertex] {
        var mesh = [PalaceMesh.Vertex]()
        func triangle(_ a: P, _ b: P, _ c: P, _ pigment: P) {
            let paint = SIMD4(pigment,Float(0))
            for p in [a,b,c] { mesh.append(PalaceMesh.Vertex(site:SIMD4(p,0),paint:paint)) }
        }
        func stone(_ center: P, _ scale: Float, _ color: P) {
            let shape = [P(-0.16,-0.03,0),P(-0.065,-0.14,0),P(0.16,-0.081,0),
                         P(0.14,0.086,0),P(-0.053,0.114,0)]
            let light: [Float] = [1.14,1.02,0.64,0.72,0.96]
            let cap = center + P(-0.046,-0.032,0.154)*scale
            for k in 0..<5 {
                triangle(center + shape[k]*scale,center + shape[(k+1)%5]*scale,cap,color*light[k])
            }
        }
        stone(P(-0.26,-0.08,0),1.08,P(0.58,0.54,0.45))
        stone(P(0.29,-0.02,0),0.74,P(0.46,0.47,0.41))
        for i in 0..<6 {
            let t = Float(i)
            let foot = P(-0.182+t*0.073, i.isMultiple(of:2) ? 0.06 : 0.113,0)
            let tip = foot + P((t-2.5)*0.034,0.056,0.29+Float((i*17)%7)*0.043)
            let mid = foot + (tip-foot)*0.54
            let color = i.isMultiple(of:2) ? P(0.38,0.47,0.23) : P(0.57,0.58,0.32)
            // Crossed facets keep the reeds visible at quarter turns.
            triangle(foot-P(0.021,0,0),foot+P(0.021,0,0),tip,color)
            triangle(foot-P(0,0.021,0),foot+P(0,0.021,0),tip,color*0.78)
            triangle(foot,mid,mid+P((t-2.3)*0.03,-0.09,0.092),color*1.09)
            if i == 1 || i == 3 || i == 4 {
                let base = tip-P(0,0,0.053)
                triangle(base-P(0.023,0,0),base+P(0.023,0,0),tip+P(0.009,0,0.074),P(0.79,0.68,0.41))
            }
        }
        return mesh
    }
}
