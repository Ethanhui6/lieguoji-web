/// A shallow, bent drainage cut between two raised earth shoulders. The
/// beds meet at shared vertices so tilting the camera cannot open cracks.
enum FieldBanks {
    typealias V = SIMD3<Float>
    static func growth(at scale: Float) -> Float {
        let f = min(1,max(0,(scale-9)/3))
        return f*f*(3-2*f)
    }

    static func mesh(overview: Bool = false) -> [PalaceMesh.Vertex] {
        var mesh = [PalaceMesh.Vertex]()
        // min x, max x, cross-field position, elevation above the plain.
        let sections: [SIMD4<Float>] = [
            SIMD4(-0.83, 0.96,-0.83,0.000), SIMD4(-0.88, 1.04,-0.75,0.076),
            SIMD4(-0.93, 1.07,-0.66,0.043), SIMD4(-1.14, 1.16,-0.25,0.048),
            SIMD4(-1.17, 1.19,-0.16,0.134), SIMD4(-1.18, 1.20,-0.094,0.018),
            SIMD4(-1.19, 1.20,0.082,0.018), SIMD4(-1.18, 1.19,0.154,0.116),
            SIMD4(-1.15, 1.16,0.23,0.033), SIMD4(-1.03, 0.94,0.69,0.029),
            SIMD4(-0.95, 0.91,0.78,0.000)
        ]
        let soil = V(0.49,0.37,0.23), rim = V(0.81,0.69,0.43)
        let damp = V(0.29,0.30,0.21), channel = V(0.24,0.48,0.48)
        let grain = V(0.65,0.69,0.34), shoots = V(0.46,0.59,0.30)
        let near = [soil,rim,grain*1.05,soil*1.17,soil*0.60+rim*0.40,channel*0.86,damp,rim,shoots*0.86,soil*1.08]
        let far = [rim,soil,grain*0.88,rim,damp,channel+V(0.17,0.16,0.12),rim*0.85,soil,shoots*1.11,soil*0.75]
        func point(_ i: Int, _ column: Int) -> V {
            let s = sections[i]
            let shoulder = i == 4 || i == 7
            let fall: Float = s.w == 0 ? 0 : (shoulder ? 0.014 : 0.006)
            if column == 0 { return V(s.x,s.z+0.10,s.w+fall) }
            if column == 1 { return V(0.08-s.z*0.24,s.z-0.09,s.w+(shoulder ? 0.017 : 0)) }
            return V(s.y,s.z*0.94+0.07,s.w-fall)
        }
        // From town height the narrow shoulders share their neighbouring
        // bed colour. The outside corners and channel never change position.
        let rows = overview ? [0,4,5,6,7,10] : Array(sections.indices)
        mesh.reserveCapacity((rows.count-1)*12)
        for (start,end) in zip(rows,rows.dropFirst()) {
            let material = overview && start == 0 ? 2 : (overview && start == 7 ? 8 : start)
            let crop = material == 2 || material == 8
            let light: [Float] = crop ? [0.94,1.04,0.87] : [0.95,1.03,0.92]
            func vertex(_ row: Int, _ column: Int) -> PalaceMesh.Vertex {
                let dye = row == start ? near[material] : far[material]
                return PalaceMesh.Vertex(site:SIMD4(point(row,column),0),paint:SIMD4(dye*light[column],crop ? 1 : 0))
            }
            for column in 0..<2 {
                let left = vertex(start,column), right = vertex(start,column+1)
                let upper = vertex(end,column+1), lower = vertex(end,column)
                mesh.append(contentsOf:[left,right,upper,left,upper,lower])
            }
        }
        return mesh
    }
}
