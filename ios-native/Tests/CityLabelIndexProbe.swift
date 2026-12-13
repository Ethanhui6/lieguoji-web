import Foundation
import LieguojiCore

@main struct CityLabelIndexProbe {
    typealias Tier = MapLODLayout.CityTier
    @inline(never) static func query(_ ordered:[Int],_ index:CityLabelIndex?,_ values:[(Tier,Int)],_ scale:Float,_ selected:Int?) -> [Int] {
        let candidates=index?.visible(scale:scale,selection:selected) ?? ordered
        var result=[Int]()
        for i in candidates {
            let t=values[i]
            if MapLODLayout.cityEmblemAlpha(tier:t.0,scale:scale,selected:t.1==selected)>0.02 {
                result.append(i)
            }
        }
        return result
    }
    static func main() throws {
        let base=URL(fileURLWithPath:CommandLine.arguments[1])
        func read(_ file:String)throws->Data{try Data(contentsOf:base.appendingPathComponent(file))}
        try NativeEngine.loadCatalogs(traits:read("Catalog/traits.json"),nobleCultures:read("Catalog/noble-cultures.json"),cultures:read("World/cultures.json"))
        let engine=try NativeEngine(world:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2])),requirePlayableMap:true)
        guard let map=engine.directMap else { fatalError("no map") }
        let marks=MapLayers.cityMarks(map)
        let values:[(Tier,Int)] = map.meta.cities.enumerated().map { i,c in
            let tier: Tier = marks[i] == .capital ? .capital : (marks[i] == .provinceSeat ? .provinceSeat : .county)
            return (tier,c.province)
        }
        let zooms:[Float]=[0.25,0.72,0.727,0.729,0.84,1.3,2,2.051,2.06,2.08,3,3.2,3.209,3.211,8,17,40]
        for repetition in [1,6] {
            var items=[(Tier,Int)]()
            for i in 0..<repetition { items.append(contentsOf:values.map{($0.0,$0.1+map.meta.provinces.count*i)}) }
            let index=CityLabelIndex(items)
            let all=Array(items.indices)
            let selections:[Int?]=[nil,0,150,234,77,108,28,99,333,999,1678,3456]
            for z in zooms {
                for selection in selections {
                    let before=query(all,nil,items,z,selection)
                    precondition(before==query(all,index,items,z,selection))
                }
            }
            func sample(_ target:CityLabelIndex?) -> (Double,Int) {
                var sum=0
                let start=Date()
                for i in 0..<240 {
                    let z=zooms[i%12]
                    let result=query(all,target,items,z,selections[(i%7)==0 ? 2 : 0])
                    sum += result.count + (result.first ?? 0) + (result.last ?? 0)
                }
                return (Date().timeIntervalSince(start)*1000,sum)
            }
            var a=[Double](), b=[Double]()
            for i in 0..<23 {
                let first=sample(i%2==0 ? nil : index), second=sample(i%2==0 ? index : nil)
                precondition(first.1==second.1)
                a.append(i%2==0 ? first.0 : second.0)
                b.append(i%2==0 ? second.0 : first.0)
            }
            print("cities",items.count,"equal selections",zooms.count*selections.count,"23 pairs × 240 distant queries ms median",a.sorted()[11],b.sorted()[11],"p95",a.sorted()[21],b.sorted()[21])
        }
    }
}
