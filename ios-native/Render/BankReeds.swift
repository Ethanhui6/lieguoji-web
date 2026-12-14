/// Two low, uneven stones and a tuft of reeds. Local +y faces the channel.
/// One instance fits a disk of radius 0.51, including the tips of the stems.
enum BankReeds {
    typealias P = SIMD3<Float>

    static func mesh() -> [PalaceMesh.Vertex] {
        var mesh = [PalaceMesh.Vertex]()
        mesh.reserveCapacity(126)
        func triangle(_ first: P, _ second: P, _ third: P, _ pigment: P, _ highlight: P) {
            for (point,dye) in [(first,pigment),(second,pigment),(third,highlight)] {
                mesh.append(PalaceMesh.Vertex(site:SIMD4(point,0),paint:SIMD4(dye,0)))
            }
        }
        func stone(_ center: P, _ scale: P, _ color: P) {
            let foot = [P(-0.172,-0.017,0),P(-0.088,-0.116,0),P(0.069,-0.122,0),
                        P(0.171,0.009,0),P(0.092,0.108,0),P(-0.075,0.119,0)].map { center + $0*scale }
            let rim = [P(-0.101,-0.022,0.096),P(0.052,-0.065,0.117),P(0.048,0.058,0.089)]
                .map { center + $0*scale }
            let light: [Float] = [1.03,1.09,0.96,0.78,0.70,0.84]
            for index in rim.indices {
                let next = (index+1)%3, corner = 2*index
                let first = color*light[corner], second = color*light[corner+1]
                triangle(foot[corner],foot[corner+1],rim[index],first*0.79,first*1.09)
                triangle(foot[corner+1],foot[next*2],rim[next],second*0.79,second*1.09)
                triangle(rim[next],rim[index],foot[corner+1],(first+second)*0.55,(first+second)*0.40)
            }
            triangle(rim[0],rim[1],rim[2],color*1.17,color)
        }
        stone(P(-0.25,-0.08,0),P(1.16,0.91,1.19),P(0.57,0.54,0.46))
        stone(P(0.27,-0.048,0),P(0.71,0.89,0.65),P(0.45,0.48,0.43))
        let roots = [P(-0.18,0.081,0),P(-0.096,0.137,0),P(-0.03,0.047,0),P(0.092,0.105,0),P(0.163,0.069,0)]
        let stems = [P(-0.115,0.087,0.31),P(-0.016,0.068,0.55),P(0.071,0.018,0.405),
                     P(0.036,0.114,0.485),P(0.123,0.05,0.268)]
        for (index,foot) in roots.enumerated() {
            let stem = stems[index], tip = foot + stem
            let mid = foot + stem*0.54 + P(-0.017,-0.014,0)
            let side: Float = index < 2 ? -1 : 1
            let blade = mid + P(side*0.12,-0.094,stem.z*0.23)
            let color = index.isMultiple(of:2) ? P(0.38,0.48,0.24) : P(0.55,0.58,0.30)
            let sun = color + P(0.17,0.12,0.052)
            // Crossed facets keep the reeds visible at quarter turns.
            let right = foot + P(0.023,0,0)
            triangle(foot-P(0.023,0,0),right,mid,color*0.68,color)
            triangle(mid,right,tip,color,sun)
            triangle(foot-P(0,0.021,0),foot+P(0,0.021,0),tip,color*0.62,color)
            triangle(foot,mid,blade,color*0.82,sun)
            if index == 1 || index == 3 {
                let base = foot + stem*0.89
                triangle(base-P(0.023,0,0),base+P(0.023,0,0),tip+P(0.014,0.009,0.071),
                         P(0.62,0.47,0.25),P(0.87,0.75,0.49))
            }
        }
        return mesh
    }
}
