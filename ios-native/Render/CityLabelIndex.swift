import LieguojiCore

/// Only omit tiers whose emblems AND names have zero contribution. The owner
/// can always inspect the selected province even below its normal reveal zoom.
struct CityLabelIndex {
    typealias Tier = MapLODLayout.CityTier
    private var capitals = [Int]()
    private var major = [Int]()
    private var byProvince = [Int:[Int]]()
    private var tiers = [Tier]()
    init(_ values: [(Tier,Int)] = []) {
        tiers.reserveCapacity(values.count)
        for (i, pair) in values.enumerated() {
            let (tier, province) = pair
            tiers.append(tier)
            byProvince[province,default:[]].append(i)
            if tier == .capital { capitals.append(i) }
            if tier != .county { major.append(i) }
        }
    }
    func visible(scale:Float, selection:Int?) -> [Int]? {
        guard !tiers.isEmpty && MapLODLayout.cityEmblemAlpha(tier:.county, scale:scale, selected:false) <= 0.02 else { return nil }
        let seats = MapLODLayout.cityEmblemAlpha(tier:.provinceSeat,scale:scale,selected:false) > 0.02
        let caps = MapLODLayout.cityEmblemAlpha(tier:.capital,scale:scale,selected:false) > 0.02
        let base = seats ? major : (caps ? capitals : [])
        guard let selection, let extras = byProvince[selection] else { return base }
        var result = base
        for idx in extras {
            let tier = tiers[idx]
            if (tier == .capital && caps) || (tier == .provinceSeat && seats) { continue }
            var lo=0, hi=result.count
            while lo < hi {
                let mid=(lo+hi)/2
                if result[mid] < idx { lo=mid+1 } else { hi=mid }
            }
            result.insert(idx,at:lo)
        }
        return result
    }
}
