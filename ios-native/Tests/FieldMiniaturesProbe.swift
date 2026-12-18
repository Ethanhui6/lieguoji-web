import Foundation

/// Build the actual display geometry. Dump positions as well as the palette so
/// reviewers can check silhouettes independently of Metal, colour and lighting.
@main struct FieldMiniaturesProbe {
    static func main() throws {
        let keys=FieldMiniatures.catalog
        let dir=CommandLine.arguments.count>1 ? URL(fileURLWithPath:CommandLine.arguments[1]) : nil
        precondition(Set(keys).count == keys.count)
        var shapes = Set<Data>()
        var manifest = [[String:Any]]()
        var bytes = Data()
        for key in keys {
            let vertices=FieldMiniatures.mesh(key)
            let shore = key.kind.water || key.kind == .pier || key.kind == .beacon
            let contact = FieldMiniatures.contact(key.kind)
            precondition((contact == nil) == shore)
            if let contact {
                precondition(contact.count == 6)
                for edge in contact {
                    let p = edge.site
                    precondition(p.z == 0 && p.w == -8 && edge.paint.x * p.x > 0 && edge.paint.y * p.y > 0)
                    precondition(abs(edge.paint.x) == 1 && abs(edge.paint.y) == 1)
                }
                let rx = abs(contact[0].site.x), ry = abs(contact[0].site.y)
                let feet = vertices.filter { $0.site.z < 0.011 }
                precondition(!feet.isEmpty && feet.contains { abs($0.site.x) < rx && abs($0.site.y) < ry }, key.name)
            }
            precondition(!vertices.isEmpty && vertices.count%3 == 0)
            let era = [16:"ww1",17:"ww2",18:"modern"][key.family] ?? "medieval"
            let style = key.family<16 ? key.family : 0
            let roles:[FieldMiniatures.Kind:String]=[.merchant:"Merchant",.transport:"Transport",.fleet:"Fleet",
                .motor:"cavalry",.tracked:"heavy",.scout:"elite",.pier:"Port",.beacon:"Port"]
            let role=roles[key.kind] ?? key.kind.rawValue
            let selected=FieldMiniatures.choose(style:style,era:era,role:role,unit:"",landing:key.kind == .pier)
            precondition(selected == key,"Unreachable \(key.name)")
            var xyz=[Float]()
            for v in vertices {
                let a=v.site
                precondition(a.x.isFinite && a.y.isFinite && a.z.isFinite && a.z >= -0.0001 && a.z <= 2)
                precondition(abs(a.x)<=1 && abs(a.y)<=1)
                xyz += [a.x,a.y,a.z]
            }
            let data=xyz.withUnsafeBytes { Data($0) }
            precondition(shapes.insert(data).inserted,"Duplicate \(key.name)")
            manifest.append(["id":key.name,"start":bytes.count/32,"count":vertices.count])
            vertices.withUnsafeBytes { bytes.append(contentsOf:$0) }
        }
        precondition(shapes.count>=200 && bytes.count<=12*1024*1024)
        let start=Date()
        var total=0
        for _ in 0..<5 {for k in keys { total+=FieldMiniatures.mesh(k).count }}
        print("Unique position streams", shapes.count,"vertices",bytes.count/32,"bytes",bytes.count)
        print("Mean ms per complete atlas",Date().timeIntervalSince(start)*200,"five-pass vertices",total)
        if let dir {
            try bytes.write(to:dir.appendingPathComponent("figures.bin"))
            try JSONSerialization.data(withJSONObject:manifest,options:[.sortedKeys]).write(to:dir.appendingPathComponent("figures.json"))
        }
    }
}
