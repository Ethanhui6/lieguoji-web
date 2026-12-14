/// A shallow, bent drainage cut between two raised earth shoulders. The
/// beds meet at shared vertices so tilting the camera cannot open cracks.
enum FieldBanks {
    typealias V = SIMD3<Float>
    static func growth(at scale: Float) -> Float {
        let f = min(1,max(0,(scale-9.5)/4.5))
        return f*f*(3-2*f)
    }

    static func mesh(overview: Bool = false) -> [PalaceMesh.Vertex] {
        var mesh = [PalaceMesh.Vertex]()
        // min x, max x, cross-field position, elevation above the plain.
        let sections: [SIMD4<Float>] = [
            SIMD4(-0.83, 0.96,-0.83,0.000), SIMD4(-0.88, 1.04,-0.75,0.054),
            SIMD4(-0.93, 1.07,-0.66,0.024), SIMD4(-1.15, 1.17,-0.21,0.027),
            SIMD4(-1.17, 1.19,-0.14,0.078), SIMD4(-1.18, 1.20,-0.082,0.011),
            SIMD4(-1.19, 1.20,0.042,0.011), SIMD4(-1.18, 1.19,0.11,0.075),
            SIMD4(-1.16, 1.16,0.18,0.026), SIMD4(-1.03, 0.94,0.69,0.024),
            SIMD4(-0.95, 0.91,0.78,0.000)
        ]
        let soil = V(0.54,0.42,0.26), rim = V(0.75,0.64,0.38)
        let ink = V(0.31,0.34,0.22), channel = V(0.33,0.54,0.53)
        let tint = [soil,rim,V(0.61,0.68,0.33),rim,ink,channel,soil,rim,V(0.47,0.59,0.29),soil]
        func point(_ i: Int, _ column: Int) -> V {
            let s = sections[i]
            if column == 0 { return V(s.x,s.z+0.10,s.w) }
            if column == 1 { return V(0.08-s.z*0.24,s.z-0.09,s.w) }
            return V(s.y,s.z*0.91+0.07,s.w)
        }
        // From town height the narrow shoulders share their neighbouring
        // bed colour. The outside corners and channel never change position.
        let rows = overview ? [0,2,5,6,8,10] : Array(sections.indices)
        for k in 0..<(rows.count-1) {
            let i = rows[k], next = rows[k+1]
            let crop = i == 2 || i == 8
            for j in 0..<2 {
                let a = point(i,j), b = point(i,j+1), c = point(next,j+1), d = point(next,j)
                let dye = j == 0 ? tint[i] : tint[i] * (crop ? 0.87 : 0.94)
                let paint = SIMD4<Float>(dye, crop ? 1 : 0)
                for p in [a,b,c, a,c,d] {
                    mesh.append(PalaceMesh.Vertex(site:SIMD4(p,0),paint:paint))
                }
            }
        }
        return mesh
    }
}
