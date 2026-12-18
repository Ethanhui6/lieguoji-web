import Foundation
import LieguojiCore

/// Map-space road and city reservations. A bit per bin keeps memory bounded
/// even where many roads meet. Coarsen only very large maps (256 KiB max).
struct LandscapeClearance {
    typealias P = SIMD2<Float>
    private let step: Float
    private let columns, rows: Int
    private var bits: [UInt64]

    private static let bitBudget = 2_097_152

    init(width: Float, height: Float, spacing: Float = 8, capacity: Int = bitBudget) {
        var unit = spacing
        while ceil(width/unit) * ceil(height/unit) > Float(capacity) { unit *= 2 }
        step = unit
        columns = max(1,Int(ceil(width/unit)))
        rows = max(1,Int(ceil(height/unit)))
        bits = Array(repeating:0,count:(columns*rows+63)/64)
    }

    /// Low reeds can sit closer to the street than full-size farmland.
    /// The two grids share the existing ceiling. If a very large map already
    /// uses most of it, keep the original conservative grid for both layers.
    func bankGrid(width: Float, height: Float, alongside other: Self? = nil) -> Self? {
        let free = Self.bitBudget - (bits.count + (other?.bits.count ?? 0))*64
        guard free >= 64, ceil(width/step)*ceil(height/step) <= Float(free) else { return nil }
        return Self(width:width,height:height,spacing:2,capacity:free)
    }

    private func bin(_ v: Float, _ count: Int) -> Int {
        Int(min(Float(count-1),max(0,v/step)))
    }

    /// Retain the full setback for shifted districts, their quay and the
    /// landward apron. Only discard bins that actually intersect the disk.
    mutating func reserveTown(_ center: P, radius: Float) {
        guard center.x.isFinite, center.y.isFinite else { return }
        for x in bin(center.x-radius,columns)...bin(center.x+radius,columns) {
            let dx = max(0,Float(x)*step-center.x,center.x-Float(x+1)*step)
            let half = max(0,radius*radius-dx*dx).squareRoot()
            for y in bin(center.y-half,rows)...bin(center.y+half,rows) {
                let i = y*columns+x
                bits[i >> 6] |= 1 << (i & 63)
            }
        }
    }

    func contains(_ p: P) -> Bool {
        let x = Int(p.x/step), y = Int(p.y/step)
        guard x >= 0, x < columns, y >= 0, y < rows else { return true }
        let i = y*columns+x
        return bits[i >> 6] & (1 << (i & 63)) != 0
    }

    func openness(at point: P, within reach: Float) -> Float {
        var nearest = reach*reach
        for row in bin(point.y-reach,rows)...bin(point.y+reach,rows) {
            let vertical = max(0,Float(row)*step-point.y,point.y-Float(row+1)*step)
            guard vertical*vertical < nearest else { continue }
            for column in bin(point.x-reach,columns)...bin(point.x+reach,columns) {
                let index = row*columns+column
                guard bits[index >> 6] & (1 << (index & 63)) != 0 else { continue }
                let horizontal = max(0,Float(column)*step-point.x,point.x-Float(column+1)*step)
                nearest = min(nearest,horizontal*horizontal+vertical*vertical)
            }
        }
        let distance = sqrt(nearest)/reach
        return distance*distance*(3-2*distance)
    }

    mutating func reserve(_ road: CityRoad) {
        if let upstream = road.upstream {
            reserve(upstream.start,upstream.crossing,margin:2)
            reserve(upstream.crossing,road.start,margin:2)
        }
        reserve(road.start,road.crossing,margin:2)
        reserve(road.crossing,road.end,margin:2)
        // An approach whose turn is already inside the city reserve can
        // bypass that turn and go straight to the visible gate.
        let turn = road.crossing-road.end
        if max(abs(turn.x),abs(turn.y)) <= 15 { reserve(road.start,road.end,margin:2) }
    }

    /// Every possible landing is inside the full-size lot. Reserve a
    /// widening approach from either the final bend or the upstream gate
    /// in case a shifted district no longer needs that bend.
    mutating func reserveEntrances(_ road: CityRoad, lot: SIMD3<Float>) {
        let center = P(lot.x,lot.y)
        func ray(_ start: P, _ part: Int) -> P { start + (center-start)*(Float(part)*0.25) }
        for i in 1...4 {
            let margin = 2 + lot.z*Float(i)*0.25
            reserve(ray(road.crossing,i-1),ray(road.crossing,i),margin:margin)
            if road.start != road.crossing {
                reserve(ray(road.start,i-1),ray(road.start,i),margin:margin)
            }
        }
    }

    mutating func reserve(_ start: P, _ end: P, margin: Float) {
        guard start.x.isFinite, start.y.isFinite, end.x.isFinite, end.y.isFinite else { return }
        // Traverse only the major-axis bins crossed by this segment. Clip
        // the line to each expanded slab before marking the other axis.
        let vertical = abs(end.y-start.y) > abs(end.x-start.x)
        var a = vertical ? P(start.y,start.x) : start
        var b = vertical ? P(end.y,end.x) : end
        if a.x > b.x { swap(&a,&b) }
        let slope = a.x == b.x ? 0 : (b.y-a.y)/(b.x-a.x)
        let width = vertical ? rows : columns
        let height = vertical ? columns : rows
        for x in bin(a.x-margin,width)...bin(b.x+margin,width) {
            let lo = max(a.x,Float(x)*step-margin)
            let hi = min(b.x,Float(x+1)*step+margin)
            let from = a.y + (lo-a.x)*slope
            let to = a.y + (hi-a.x)*slope
            for y in bin(min(from,to)-margin,height)...bin(max(from,to)+margin,height) {
                let i = vertical ? x*columns+y : y*columns+x
                bits[i >> 6] |= 1 << (i & 63)
            }
        }
    }
}

/// Deal one successful placement per populated region before returning to
/// dense regions. An empty, wet or obstructed region never strands a quota.
/// Only indices are shuffled; the world geometry and simulation RNG are untouched.
struct LandscapeOrder {
    private let zones: [[UInt32]]

    init(width: Float, height: Float, seed: UInt32, count: Int, at: (Int) -> SIMD2<Float>?) {
        var buckets = [[UInt32]](repeating:[],count:16*16)
        for i in 0..<count {
            guard let p = at(i), p.x >= 0, p.y >= 0, p.x <= width, p.y <= height else { continue }
            let x = min(15,Int(p.x/width*16)), y = min(15,Int(p.y/height*16))
            buckets[y*16+x].append(UInt32(i))
        }
        buckets.removeAll { $0.isEmpty }
        var state = seed
        func shuffle<T>(_ list: inout [T]) {
            for i in list.indices.dropFirst() {
                state = state &* 1_664_525 &+ 1_013_904_223
                let j = Int((UInt64(state)*UInt64(i+1)) >> 32)
                list.swapAt(i,j)
            }
        }
        for i in buckets.indices { shuffle(&buckets[i]) }
        shuffle(&buckets)
        zones = buckets
    }

    func take(_ limit: Int, accept: (Int) -> Bool) {
        var remaining = limit
        var active = Array(zones.indices)
        var cursors = [Int](repeating:0,count:zones.count)
        while remaining > 0 && !active.isEmpty {
            var next = 0
            for slot in active.indices {
                let zone = active[slot], list = zones[zone]
                while cursors[zone] < list.count {
                    let i = Int(list[cursors[zone]])
                    cursors[zone] += 1
                    if accept(i) {
                        remaining -= 1
                        if remaining == 0 { return }
                        break
                    }
                }
                if cursors[zone] < list.count {
                    active[next] = zone
                    next += 1
                }
            }
            active.removeLast(active.count-next)
        }
    }
}

/// One off-thread pass shares city reserves, approach lanes and the exact
/// river/lake footprint across the small near-view landscape batches.
struct LandscapePlots {
    typealias P = SIMD2<Float>
    typealias Site = SIMD4<Float>   // centre, scale, bearing
    /// v42.0.6：离线程预烘焙朝向三角函数与坡度支座，高倍缩放每帧零 Dictionary 查表、零 cos/sin。
    struct PackedSite {
        let x: Float
        let y: Float
        let scale: Float
        let cosW: Float
        let sinW: Float
        let basisZ: Float
        let basisW: Float
        let offset: SIMD4<Float>
    }
    // Flat conifers retain the original batch. Broad crowns and all
    // mountain groves share the terrain batches and their exact supports.
    var trees = [Site]()
    var ground = [[Site]](repeating:[],count:GroundPatch.allCases.count)
    // Grade xy, unexaggerated lift and altitude from the actual ridge vertex.
    var supports = [P:SIMD4<Float>]()
    var banks = [Site]()
    var fields = [Site]()
    // The gate is a point on the saved water triangle, never a notional
    // irrigation source. All unlisted plots receive rain only.
    var fieldIntakes = [P:P]()

    static func soilSeed(_ p: P) -> Float {
        var h = p.x.bitPattern &* 0x9e3779b9 ^ p.y.bitPattern
        h = (h ^ (h >> 16)) &* 0x85ebca6b
        return Float((h ^ (h >> 13)) & 65535) / 65536
    }

    /// Match the contour-space polynomial in palaceFragment. Both end
    /// points are exact. Intermediate stations, including the banks, must
    /// pass the same clearance checks as the original dry plot.
    static func feederOffset(at t: Float, soil: Float) -> Float {
        let bend = (soil < 0.5 ? Float(-1) : 1) * (0.24 + 0.12*abs(soil-0.5))
        return bend * (4*t*(1-t)) * (1.40 - 3.25*t)
    }

    var packedTrees = [PackedSite]()
    var packedGround = [[PackedSite]](repeating:[],count:GroundPatch.allCases.count)
    var packedBanks = [PackedSite]()

    private static func pack(_ sites: [Site], supports: [P:SIMD4<Float>], terrain: Bool) -> [PackedSite] {
        var out: [PackedSite] = []
        out.reserveCapacity(sites.count)
        for site in sites {
            let foot = terrain ? supports[P(site.x,site.y)] : nil
            let offset = foot.map { SIMD4($0.x,$0.y,$0.z,-0.375) } ?? SIMD4(0,0,1,0)
            out.append(PackedSite(
                x: site.x,
                y: site.y,
                scale: site.z,
                cosW: cos(site.w),
                sinW: sin(site.w),
                basisZ: 1,
                basisW: foot?.w ?? 1,
                offset: offset
            ))
        }
        return out
    }

    // Lots are indexed by city. XY is the corrected dry centre, Z the
    // maximum district and landing radius across eras. Zero means unknown.
    static func prepare(_ map: WorldMap, relief: UnsafeBufferPointer<PalaceMesh.Vertex>? = nil,
                        lots: [SIMD3<Float>] = [], historical: Bool = false) -> Self {
        let n = map.cellCount
        // 史诗档实际有 120,120 格。沿用同一批地面候选和每层限额，拒绝超出已支持网格的输入。
        guard n > 0, n <= MapResolutionTier.ultra120K.expectedCells, map.elevation.count == n,
              map.sites.count == 2*n, map.biome.count == n,
              map.province.count == n, map.offsets.count == n+1,
              map.rivers.count <= 1_200_000, map.width.isFinite, map.height.isFinite,
              map.width > 0, map.height > 0 else { return Self() }
        let fineCells = n > 90_000
        let seed = map.meta.seed.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
        var blocked = LandscapeClearance(width:map.width,height:map.height)
        var bankReserve = blocked.bankGrid(width:map.width,height:map.height)
        // Use only spare bits of the existing 256 KiB clearance budget.
        // When there is no spare grid, retain the original town clearances.
        let known = !lots.isEmpty && lots.count == map.meta.cities.count
        var woods = known ? blocked.bankGrid(width:map.width,height:map.height,alongside:bankReserve) : nil
        func footprint(_ i: Int) -> SIMD3<Float>? {
            guard known, lots.indices.contains(i) else { return nil }
            let p = lots[i]
            guard p.x >= 0, p.x < map.width, p.y >= 0, p.y < map.height,
                  p.z > 0, p.z.isFinite else { return nil }
            return p
        }
        var seats = [Int:P]()
        for (i,city) in map.meta.cities.enumerated() {
            let p = P(city.x,city.y)
            blocked.reserve(p,p,margin:15)
            bankReserve?.reserveTown(p,radius:15)
            if let lot = footprint(i) {
                let at = P(lot.x,lot.y)
                if historical, seats[city.province] == nil { seats[city.province] = at }
                // A crown fits in one unit. Keep an additional margin at
                // the wall, plus the link back to the true order anchor.
                woods?.reserveTown(at,radius:lot.z+1.55)
                woods?.reserve(p,at,margin:2)
                bankReserve?.reserveTown(at,radius:lot.z+1.55)
                if woods == nil {
                    blocked.reserveTown(at,radius:lot.z+1.55)
                    blocked.reserve(p,at,margin:2)
                    bankReserve?.reserve(p,at,margin:2)
                }
            } else {
                woods?.reserveTown(p,radius:15)
            }
        }
        for road in map.cityRoads {
            blocked.reserve(road)
            bankReserve?.reserve(road)
            woods?.reserve(road)
            if let lot = footprint(road.city) {
                woods?.reserveEntrances(road,lot:lot)
                if woods == nil {
                    blocked.reserveEntrances(road,lot:lot)
                    bankReserve?.reserveEntrances(road,lot:lot)
                }
            }
        }
        let forestReserve = woods ?? bankReserve ?? blocked
        // Follow the local contour instead of lining fields up on a screen grid.
        // Use settled lowland plains and grassland. This marks no economic land use.
        let settled = Set(map.meta.cities.map(\.province))
        func plain(_ i: Int) -> Bool {
            let province = Int(map.province[i])
            guard (21...34).contains(map.elevation[i]), (3...8).contains(map.biome[i]),
                  map.meta.provinces.indices.contains(province), settled.contains(province) else { return false }
            // Historic rice-growing plains may have humid forest climate.
            // Preserve tree and shore placements before considering any plots.
            return map.biome[i] <= 4 || map.meta.provinces[province].terrain == "plain"
        }
        // A high river terrace is possible only on a settled, grassy
        // bench. The final test uses the actual rock mesh and river below.
        func riverBench(_ i: Int) -> Bool {
            guard relief != nil, (44...60).contains(map.elevation[i]),
                  (3...4).contains(map.biome[i]) else { return false }
            let province = Int(map.province[i])
            return map.meta.provinces.indices.contains(province) && settled.contains(province)
        }
        var grades = [P](repeating:.zero,count:n)
        // 每格只需记录一次禁用状态，避免大图沿每条边反复扩张和查询哈希表。
        var unsuitable = [Bool](repeating:false,count:n)
        var cliff = [Bool](repeating:false,count:n)
        var cover = [SIMD2<UInt8>](repeating:.zero,count:n)
        let edgeScale = 12 / sqrt(max(0.001,map.width*map.height/Float(n)))
        func wooded(_ i: Int) -> Bool {
            map.province[i] >= 0 && map.isLand(i) && (5...9).contains(map.biome[i])
        }
        for edge in map.edges {
            let a = Int(edge.a), b = Int(edge.b)
            guard a >= 0, a < n, b >= 0, b < n else { continue }
            let treeA = wooded(a), treeB = wooded(b)
            // A sand cell and a forest cell are disjoint. Reuse the same two
            // bytes per site for neighbouring sand / total neighbours.
            if map.biome[a] == 1 && cover[a].y < 255 {
                cover[a].y += 1
                if map.biome[b] == 1 && map.isLand(b) { cover[a].x += 1 }
            }
            if map.biome[b] == 1 && cover[b].y < 255 {
                cover[b].y += 1
                if map.biome[a] == 1 && map.isLand(a) { cover[b].x += 1 }
            }
            if treeA || treeB {
                let length = hypot(edge.x2-edge.x1,edge.y2-edge.y1)
                let weight = UInt8(min(16,max(1,(length*edgeScale).rounded())))
                if treeA {
                    let amount = min(weight,255-cover[a].y)
                    cover[a].y += amount
                    if treeB { cover[a].x += amount }
                }
                if treeB {
                    let amount = min(weight,255-cover[b].y)
                    cover[b].y += amount
                    if treeA { cover[b].x += amount }
                }
            }
            if map.elevation[a] < 20 || map.elevation[a] >= 40 { unsuitable[b] = true }
            if map.elevation[b] < 20 || map.elevation[b] >= 40 { unsuitable[a] = true }
            let rise = Float(map.elevation[b]) - Float(map.elevation[a])
            if abs(rise) > 12 { cliff[a] = true; cliff[b] = true }
            guard rise != 0 && (plain(a) || plain(b) || riverBench(a) || riverBench(b)) else { continue }
            let d = P(map.sites[b*2]-map.sites[a*2],map.sites[b*2+1]-map.sites[a*2+1])
            let slope = d * (rise / max(1,d.x*d.x+d.y*d.y))
            grades[a] += slope
            grades[b] += slope
        }
        let water = RiverBankIndex(map.rivers)
        var result = Self()
        func inside(_ p: P, _ cell: Int, radius: Float = 1) -> Bool {
            let start = Int(map.offsets[cell]), end = Int(map.offsets[cell+1])
            guard end-start >= 3, end <= map.vertices.count/2 else { return false }
            var odd = false, j = end-1
            for i in start..<end {
                let a = P(map.vertices[i*2],map.vertices[i*2+1])
                let b = P(map.vertices[j*2],map.vertices[j*2+1])
                let d = b-a, u = p-a
                let t = min(1,max(0,(u.x*d.x+u.y*d.y) / max(1e-8,d.x*d.x+d.y*d.y)))
                let r = u-d*t
                guard r.x*r.x+r.y*r.y > radius*radius else { return false }
                if (a.y > p.y) != (b.y > p.y), p.x < d.x*u.y/d.y + a.x { odd.toggle() }
                j = i
            }
            return odd
        }
        // Reuse one order for all cell-based layers. Expensive polygon and
        // shoreline checks stop as soon as each layer has filled its budget.
        let cells = LandscapeOrder(width:map.width,height:map.height,seed:seed,count:n) { i in
            guard map.province[i] >= 0 else { return nil }
            if !(20...37).contains(map.elevation[i]) {
                guard relief != nil, map.elevation[i] >= 44, !cliff[i],
                      GroundPatch(biome:map.biome[i]) != nil else { return nil }
            }
            return P(map.sites[i*2],map.sites[i*2+1])
        }
        func hash(_ i: Int) -> UInt32 {
            var h = seed ^ (UInt32(truncatingIfNeeded:i) &* 2_654_435_761)
            h = (h ^ (h >> 16)) &* 2_246_822_519
            return h ^ (h >> 13)
        }
        let phase = Float(seed & 1023) * (2 * Float.pi / 1024)
        var high = Set<P>()
        // Reserve candidates before scattering the grass. Reuse the same
        // ridge vertex scan, and the existing field quota for accepted beds.
        var terraces = [Int:Site]()
        if relief != nil && !map.rivers.isEmpty {
            cells.take(historical && woods != nil && !seats.isEmpty ? 128 : 256) { i in
                guard riverBench(i), !cliff[i] else { return false }
                let p = P(map.sites[2*i],map.sites[2*i+1])
                let h = hash(i), g = grades[i]
                let inclination = hypot(g.x,g.y)
                let scale = 0.70 + 0.004*Float((h >> 8) & 63)
                let radius = 1.51*scale
                guard inclination < 2.1, p.x > radius, p.y > radius,
                      p.x < map.width-radius, p.y < map.height-radius,
                      !(woods?.contains(p) ?? blocked.contains(p)),
                      inside(p,i,radius:radius), let bank = water.nearest(to:p,within:9.5),
                      hypot(bank.x-p.x,bank.y-p.y) > radius+0.16 else { return false }
                let turn = inclination > 0.035 ? atan2(-g.x,g.y) : atan2(p.x-bank.x,bank.y-p.y)
                terraces[i] = Site(p.x,p.y,scale,turn)
                high.insert(p)
                return true
            }
        }
        // A high, level river basin may be classified as a continuous
        // snowfield by the coarse climate grid, even under an occupied
        // town. Reserve only a few nearby dry earthen beds. Never reuse
        // this exception for an uninhabited slope or a distant summit.
        var basins = [SIMD2<Int>:[Int]]()
        func bucket(_ p: P) -> SIMD2<Int> { SIMD2(Int(p.x/8),Int(p.y/8)) }
        var catchment = [Int:P]()
        var capitals = [SIMD2<Int>:[P]]()
        func district(_ p: P) -> SIMD2<Int> { SIMD2(Int(p.x/20),Int(p.y/20)) }
        if historical, relief != nil, woods != nil, !seats.isEmpty, !map.rivers.isEmpty {
            // At close zoom the visible valley can cross a provincial
            // boundary. Keep the actual capital in reach on either bank.
            for nation in map.meta.nations.prefix(1024) {
                guard let lot = footprint(nation.capital) else { continue }
                let p = P(lot.x,lot.y), key = district(p)
                for x in -1...1 { for y in -1...1 {
                    capitals[SIMD2(key.x+x,key.y+y),default:[]].append(p)
                } }
            }
            func reserve(_ i: Int, capital: Bool, range: Float = 20) -> Bool {
                let province = Int(map.province[i])
                guard terraces[i] == nil, catchment[i] == nil, seats[province] != nil,
                      map.elevation[i] >= 44, !cliff[i],
                      (3...8).contains(map.biome[i]) || (10...11).contains(map.biome[i]) else { return false }
                let c = P(map.sites[2*i],map.sites[2*i+1])
                let seat = capital ? capitals[district(c)]?.first(where:{ hypot(c.x-$0.x,c.y-$0.y) < 20 }) : seats[province]
                guard let town = seat, hypot(c.x-town.x,c.y-town.y) < range, water.nearest(to:c,within:14) != nil else { return false }
                let key = bucket(c)
                for x in -1...1 { for y in -1...1 { basins[SIMD2(key.x+x,key.y+y),default:[]].append(i) } }
                catchment[i] = town
                return true
            }
            let quota = min(128,256-terraces.count)
            cells.take(min(quota,96)) { reserve($0,capital:true,range:12) }
            cells.take(min(quota,112)-catchment.count) { reserve($0,capital:true) }
            cells.take(quota-catchment.count) { reserve($0,capital:false) }
        }
        var seatsLeft = catchment.count
        cells.take(2048) { i in
            guard terraces[i] == nil else { return false }
            let onRidge = map.elevation[i] >= 44
            guard onRidge || !unsuitable[i] else { return false }
            guard let kind = GroundPatch(map,cell:i), map.elevation[i] >= 21 else { return false }
            if kind == .dune {
                let j = 3*i
                guard !cliff[i], map.biomeRGB.indices.contains(j+2),
                      GroundPatch.drySand(red: map.biomeRGB[j], green: map.biomeRGB[j+1], blue: map.biomeRGB[j+2]),
                      water.nearest(to: P(map.sites[2*i],map.sites[2*i+1]), within: 3.4) == nil else { return false }
            }
            if kind.forest {
                guard !cliff[i], onRidge ? map.elevation[i] <= 73 : (22...36).contains(map.elevation[i])
                else { return false }
            }
            // Keep the settled plots already earmarked for crop beds.
            let center = P(map.sites[i*2],map.sites[i*2+1])
            if plain(i) && hash(i) & 3 != 0 && !(woods?.contains(center) ?? blocked.contains(center)) { return false }
            guard var site = kind.placement(center,biome:map.biome[i],roll:hash(i+90_001),
                                            phase:phase,cover:cover[i],onRidge:onRidge)
            else { return false }
            // Every ridge site is an existing vertex. Keep its exact
            // coordinate, even when the flatland kit uses lateral jitter.
            if onRidge { site.x = center.x; site.y = center.y }
            let radius = max(kind.forest ? 1 : 0,kind.radius*site.z)
            func fits(_ p: P) -> Bool {
                let reserved = kind.forest ? forestReserve.contains(p) : (bankReserve ?? blocked).contains(p)
                return p.x > radius && p.y > radius && p.x < map.width-radius && p.y < map.height-radius
                    && !reserved && inside(p,i,radius:radius) && water.nearest(to:p,within:radius+0.12) == nil
            }
            var p = P(site.x,site.y)
            if !fits(p) {
                // 细格有时容不下平地的横向散布。只在本格真中心再试一次，保留原尺寸和全部避让。
                guard fineCells, !onRidge, fits(center) else { return false }
                p = center
                site.x = p.x
                site.y = p.y
            }
            if kind.forest {
                let openness = forestReserve.openness(at:p,within:5.5)
                let fringe = Float(hash(i+180_002) >> 16)/65536
                guard fringe < 0.64 + 0.36*openness else { return false }
                site.z *= 0.78 + 0.22*openness
            }
            if onRidge {
                // Terraces and vegetation share the same support budget.
                guard high.count < 2048-seatsLeft else { return false }
                high.insert(p)
            }
            if kind == .pine && !onRidge { result.trees.append(site) }
            else { result.ground[kind.rawValue].append(site) }
            return true
        }
        func ordered(_ a: Site, _ b: Site) -> Bool { a.x == b.x ? a.y < b.y : a.x < b.x }
        // Scan the already uploaded, CPU-readable mesh once off the main
        // thread. Store only chosen supports, never a second terrain mesh.
        if let relief, !high.isEmpty || seatsLeft > 0 {
            for vertex in relief where vertex.site.w >= 44 && vertex.paint.z > 0.94 {
                let p = P(vertex.site.x,vertex.site.y)
                let grade = -P(vertex.paint.x,vertex.paint.y) / vertex.paint.z
                if high.remove(p) == nil {
                    // Include actual subdivision points between sites. These
                    // have the same height and normal as the visible ridge.
                    guard seatsLeft > 0, vertex.paint.z > 0.990, vertex.site.z > 0,
                          p.x >= 0, p.y >= 0, p.x < map.width, p.y < map.height,
                          let choices = basins[bucket(p)], woods?.contains(p) == false else { continue }
                    var found = false
                    for i in choices where terraces[i] == nil {
                        let h = hash(i), scale = 0.86+0.002*Float((h >> 8) & 63)
                        let radius = 1.51*scale
                        guard let town = catchment[i],
                              hypot(town.x-p.x,town.y-p.y) <= 18,
                              inside(p,i,radius:radius), let bank = water.nearest(to:p,within:8.5),
                              hypot(bank.x-p.x,bank.y-p.y) > radius+0.25 else { continue }
                        let turn = hypot(grade.x,grade.y) > 0.03 ? atan2(-grade.x,grade.y) : atan2(bank.x-p.x,p.y-bank.y)
                        terraces[i] = Site(p.x,p.y,scale,turn)
                        seatsLeft -= 1
                        found = true
                        break
                    }
                    if !found { continue }
                }
                result.supports[p] = SIMD4(grade.x,grade.y,vertex.site.z,vertex.site.w)
                if high.isEmpty && seatsLeft == 0 { break }
            }
            // No underlying triangle or a steep normal: leave the pass clear.
            if !high.isEmpty {
                for i in result.ground.indices { result.ground[i].removeAll { high.contains(P($0.x,$0.y)) } }
            }
        }
        result.trees.sort(by:ordered)
        // Discard the neighbourhood of an existing cluster. A two-unit bin
        // and its neighbours leave ample room for both meshes at full scale.
        var claimed = Set<SIMD2<Int>>()
        func block(_ p: P) -> SIMD2<Int> { SIMD2(Int(p.x/2),Int(p.y/2)) }
        func claim(_ p: P) {
            let k = block(p)
            for x in -1...1 { for y in -1...1 { claimed.insert(SIMD2(k.x+x,k.y+y)) } }
        }
        for site in result.trees { claim(P(site.x,site.y)) }
        for i in result.ground.indices {
            result.ground[i].sort(by:ordered)
            for site in result.ground[i] { claim(P(site.x,site.y)) }
        }

        let lakes = Set(InlandWater.displayLakeCells(map))
        func canGrow(_ i: Int) -> Bool {
            map.province[i] >= 0 && (20...37).contains(map.elevation[i]) &&
                ((3...9).contains(map.biome[i]) || map.biome[i] == 12)
        }
        func bank(_ boundary: P, _ inland: P, _ i: Int, _ h: UInt32) -> Bool {
            let d = hypot(inland.x,inland.y)
            guard d > 0.001, d.isFinite else { return false }
            let normal = inland/d
            let p = boundary + normal * (0.57 + Float(h & 31)*0.004)
            guard p.x > 0.6, p.y > 0.6, p.x < map.width-0.6, p.y < map.height-0.6,
                  !(bankReserve?.contains(p) ?? blocked.contains(p)), !claimed.contains(block(p)),
                  inside(p,i,radius:0.52), water.nearest(to:p,within:0.52) == nil else { return false }
            // Local +y points toward the water. The whole base stays on land.
            let angle = atan2(normal.x,-normal.y)
            result.banks.append(Site(p.x,p.y,0.67 + Float((h >> 8) & 63)*0.005,angle))
            claim(p)
            return true
        }
        if !lakes.isEmpty {
            func shoreCell(_ edge: WorldMap.Edge) -> Int? {
                let a = Int(edge.a), b = Int(edge.b)
                guard a >= 0, a < n, b >= 0, b < n else { return nil }
                let i = lakes.contains(a) ? b : (lakes.contains(b) ? a : -1)
                return i >= 0 && canGrow(i) ? i : nil
            }
            let shores = LandscapeOrder(width:map.width,height:map.height,
                                        seed:seed ^ 0xB41C,count:map.edges.count) { j in
                guard let i = shoreCell(map.edges[j]) else { return nil }
                return P(map.sites[i*2],map.sites[i*2+1])
            }
            func lakeBank(_ j: Int, second: Bool) -> Bool {
                let edge = map.edges[j]
                guard let i = shoreCell(edge) else { return false }
                let h = hash(j), from = P(edge.x1,edge.y1), to = P(edge.x2,edge.y2)
                let line = to-from
                let long = line.x*line.x+line.y*line.y >= 7*7
                guard long || !second else { return false }
                // A long bank can have a usable end even if the centre runs
                // behind a quay. Check the other end only after the first
                // pass has visited all shores; it gets no extra quota.
                let jitter = Float((h>>16)&63)
                var t = long ? 0.18+jitter*0.0017 : 0.31+jitter*0.006
                if long && ((h & 128 != 0) != second) { t = 1-t }
                let boundary = from + line*t
                var normal = P(-line.y,line.x)
                let dry = P(map.sites[i*2],map.sites[i*2+1])-boundary
                if normal.x*dry.x+normal.y*dry.y < 0 { normal = -normal }
                return bank(boundary,normal,i,h)
            }
            shores.take(384) { lakeBank($0,second:false) }
            shores.take(384-result.banks.count) { lakeBank($0,second:true) }
        }
        // Vector bays and channels use the nearest point on the saved water
        // triangles. A bend or second arm inside the footprint rejects a site.
        if !map.rivers.isEmpty {
            let stride = max(1,(n+11_999)/12_000)
            let start = Int(seed % UInt32(stride))
            // 细格地图的河岸可能只占一小片。按分区轮流取适生陆格，仍最多查 12,000 次河带。
            var remaining = 12_000
            cells.take(1024-result.banks.count) { i in
                guard (fineCells ? remaining > 0 : i % stride == start), canGrow(i) else { return false }
                if fineCells { remaining -= 1 }
                let center = P(map.sites[i*2],map.sites[i*2+1])
                guard center.x > 0, center.y > 0, center.x < map.width, center.y < map.height,
                      let edge = water.nearest(to:center,within:7.5) else { return false }
                return bank(edge,center-edge,i,hash(i))
            }
        }
        result.banks.sort(by:ordered)

        // Keep all vertices inside one dry cell. A field needs more room
        // than reeds, so the adjacent two-unit bins must be vacant as well.
        func spaceForField(_ p: P) -> Bool {
            let k = block(p)
            for x in -1...1 {
                for y in -1...1 where claimed.contains(SIMD2(k.x+x,k.y+y)) { return false }
            }
            return true
        }
        // A reserved approach often runs through a lowland cell's centre.
        // Try a smaller dry bed inside that same polygon, facing town. The
        // neighbouring hill can veto the centre, not a surveyed level inset.
        var insets = [Site]()
        func townField(_ i: Int, center: P) {
            guard insets.count < 2048, !cliff[i], hypot(grades[i].x,grades[i].y) < 2.9,
                  let town = capitals[district(center)]?.first(where: { hypot($0.x-center.x,$0.y-center.y) < 16 })
            else { return }
            let start = Int(map.offsets[i]), end = Int(map.offsets[i+1])
            guard end-start >= 3, end <= map.vertices.count/2 else { return }
            let size: Float = 0.69, radius = 1.51*size
            func consider(_ q: P) {
                guard insets.count < 2048, q.x > radius, q.y > radius,
                      q.x < map.width-radius, q.y < map.height-radius,
                      spaceForField(q), inside(q,i,radius:radius),
                      water.nearest(to:q,within:radius+0.12) == nil else { return }
                let direction = town-q
                insets.append(Site(q.x,q.y,size,atan2(direction.y,direction.x)))
            }
            for j in start..<min(end,start+10) {
                let corner = P(map.vertices[j*2],map.vertices[j*2+1])
                let k = j+1 == end ? start : j+1
                let edge = P(map.vertices[k*2],map.vertices[k*2+1])-corner
                let middle = center + (corner+edge*0.5-center)*0.62
                consider(middle)
                consider(center + (corner-center)*0.46)
                // A channel can clip the middle of a long side but leave
                // dry ground between it and the reserved street corner.
                let quarter = edge*(0.62*0.25)
                if quarter.x*quarter.x+quarter.y*quarter.y >= radius*radius*0.25 {
                    consider(middle-quarter)
                    consider(middle+quarter)
                }
                if insets.count == 2048 { break }
            }
        }
        cells.take(1024) { i in
            if let terrace = terraces[i] {
                let p = P(terrace.x,terrace.y)
                guard let base = result.supports[p], base.z > 0, base.w <= 68,
                      base.x*base.x + base.y*base.y < 0.0225, spaceForField(p) else { return false }
                // The visible mesh is the final authority on slope. A
                // contour running along a valley avoids the uphill stripe.
                var plot = terrace
                if hypot(base.x,base.y) > 0.015 { plot.w = atan2(-base.x,base.y) }
                result.fields.append(plot)
                terraces.removeValue(forKey:i)
                claim(p)
                return true
            }
            guard plain(i) else { return false }
            let p = P(map.sites[2*i],map.sites[2*i+1])
            if historical, unsuitable[i] || woods?.contains(p) == true { townField(i,center:p) }
            guard !unsuitable[i] else { return false }
            let h = hash(i)
            guard h & 3 != 0 else { return false }
            let base = 0.76 + 0.004*Float((h >> 8) & 63)
            let radius = 1.51 * base
            guard p.x > radius, p.y > radius, p.x < map.width-radius, p.y < map.height-radius,
                  !(woods?.contains(p) ?? blocked.contains(p)), spaceForField(p),
                  inside(p,i,radius:radius), water.nearest(to:p,within:radius+0.12) == nil else { return false }
            let g = grades[i]
            let inclination = hypot(g.x,g.y)
            guard inclination < 2.9 else { return false }
            let bank = water.nearest(to:p,within:8)
            let flow = bank.map { $0 - p }
            let reach = flow.map { hypot($0.x,$0.y) } ?? 9
            // Expand only into measured dry clearance. Never scale the
            // patch with the camera. The 2-unit exclusion bins still apply.
            let reserve = woods ?? blocked
            let broad = min(1.23, base * (1.35 - 0.08*inclination))
            let edge = 1.51*broad
            let room = edge < reach-0.12 && inside(p,i,radius:edge)
                && reserve.openness(at:p,within:edge) >= 0.999
            let scale = room ? broad : base
            // A reach provides orientation on a level plain. Dry flat
            // plains use one continuous regional trend, never random spins.
            var turn = inclination > 0.035 ? atan2(-g.x,g.y)
                : (flow.map { atan2(-$0.x,$0.y) } ?? (phase + 0.34*sin(p.x*0.031 + p.y*0.017)))
            if let bank, let flow, reach <= scale*3.6, inclination < 1.35,
               abs(flow.x*g.x + flow.y*g.y) >= 0.65*reach*inclination,
               inside(bank,i,radius:0.08) {
                // Reject feeds crossing a road, a town, a grove or a cell
                // boundary. Nothing is inferred from terrain colour alone.
                let soil = Self.soilSeed(p)
                let side = P(flow.y,-flow.x) * (scale / reach)
                let clear = (1...16).allSatisfy { j in
                    let t = Float(j)/16
                    let q = p + flow*t + side*Self.feederOffset(at:t,soil:soil)
                    let clearance = min(0.12*scale,0.08+0.2*(1-t))
                    guard inside(q,i,radius:clearance) else { return false }
                    for point in [q,q-side*0.065,q+side*0.065] {
                        if reserve.contains(point) || claimed.contains(block(point)) { return false }
                    }
                    return true
                }
                if clear {
                    turn = atan2(-flow.x,flow.y)
                    result.fieldIntakes[p] = bank
                    claim(bank)
                }
            }
            result.fields.append(Site(p.x,p.y,scale,turn))
            claim(p)
            return true
        }
        // The two-unit occupancy grid rejects an entire square even when
        // the road only clips its corner. Test the actual setback for these
        // few small insets. They never displace an existing field or grove.
        if !insets.isEmpty && result.fields.count < 1024 {
            let index = UniformGrid2D(points:insets.map { (Double($0.x),Double($0.y)) },
                                      minX:0,minY:0,maxX:Double(map.width),maxY:Double(map.height))
            var excluded = [Bool](repeating:false,count:insets.count)
            func protect(_ a: P, _ b: P, _ radius: Float = 2) {
                let d = b-a, size = max(1e-6,d.x*d.x+d.y*d.y)
                index.forEachInBox(minX:Double(min(a.x,b.x)-radius),minY:Double(min(a.y,b.y)-radius),
                                   maxX:Double(max(a.x,b.x)+radius),maxY:Double(max(a.y,b.y)+radius)) { i in
                    guard !excluded[i] else { return }
                    let v = P(insets[i].x,insets[i].y)-a
                    let delta = v-d*min(1,max(0,(v.x*d.x+v.y*d.y)/size))
                    excluded[i] = delta.x*delta.x+delta.y*delta.y <= radius*radius
                }
            }
            for (i,city) in map.meta.cities.enumerated() {
                let p = P(city.x,city.y)
                guard let lot = footprint(i) else { protect(p,p,15); continue }
                let q = P(lot.x,lot.y)
                protect(p,q)
                protect(q,q,lot.z+1.55)
            }
            for road in map.cityRoads {
                protect(road.start,road.crossing)
                protect(road.crossing,road.end)
                protect(road.start,road.end)
                if let up = road.upstream {
                    protect(up.start,up.crossing)
                    protect(up.crossing,road.start)
                }
                if let lot = footprint(road.city) {
                    let q = P(lot.x,lot.y)
                    protect(road.start,q)
                    protect(road.crossing,q)
                }
            }
            let limit = min(1024,result.fields.count+96)
            for (i,site) in insets.enumerated() where !excluded[i] {
                let q = P(site.x,site.y)
                guard spaceForField(q) else { continue }
                result.fields.append(site)
                claim(q)
                if result.fields.count == limit { break }
            }
        }
        // Drop unused supports when a nearby patch or the global field
        // quota wins. Only confirmed visible landforms survive preparation.
        for unused in terraces.values {
            result.supports.removeValue(forKey:P(unused.x,unused.y))
        }
        result.fields.sort(by:ordered)
        result.packedTrees = pack(result.trees, supports: result.supports, terrain: false)
        result.packedGround = result.ground.map { pack($0, supports: result.supports, terrain: true) }
        result.packedBanks = pack(result.banks, supports: result.supports, terrain: false)
        return result
    }
}

/// Low relief uses the ordinary near-view mesh, lighting and weather pass.
/// Kinds share the grove budget, both across the map and on screen.
enum GroundPatch: Int, CaseIterable {
    typealias V = SIMD3<Float>
    typealias P = SIMD2<Float>
    case grass, dune, gravel, tundra, snowfield, broadleaf, pine

    var forest: Bool { self == .broadleaf || self == .pine }

    init?(biome: UInt8) {
        switch biome {
        case 1: self = .dune
        case 2: self = .gravel
        case 3, 4: self = .grass
        case 5...8: self = .broadleaf
        case 9: self = .pine
        case 10: self = .tundra
        case 11: self = .snowfield
        default: return nil
        }
    }

    init?(_ map: WorldMap, cell i: Int) {
        self.init(biome:map.biome[i])
        guard self == .broadleaf else { return }
        // Match the northern mixed forest in MapLayers.grove. Above its
        // upper bound, temperate woods gain conifers toward the snowline.
        let pick = (UInt32(truncatingIfNeeded:i &* 2_654_435_761) >> 16) % 100
        let north = map.sites[2*i+1] < map.height*0.26 && pick < 55
        let temperate = map.biome[i] == 6 || map.biome[i] == 8
        let high = temperate && (48...73).contains(map.elevation[i])
            && Int(pick) < (Int(map.elevation[i])-47)*3
        if north || high { self = .pine }
    }

    static func drySand(red: UInt8, green: UInt8, blue: UInt8) -> Bool {
        Int(red) >= Int(green) + 3 && Int(green) >= Int(blue) + 8
    }

    var radius: Float { self == .dune ? 1.22 : 0.85 }

    func placement(_ center: P, biome: UInt8, roll: UInt32, phase: Float,
                   cover: SIMD2<UInt8>, onRidge: Bool) -> SIMD4<Float>? {
        // Continuous changes in density break up the original site lattice.
        let band = sin(center.x*0.074 + center.y*0.052 + phase)
                 * cos(center.y*0.101 - center.x*0.036)
        let chance = Float((roll >> 8) & 255) / 255
        let size = Float((roll >> 16) & 255) / 255
        let bearing = Float(roll & 255) * (2 * Float.pi / 256)
        let spot = center + P(cos(bearing),sin(bearing)) * (0.32 + 0.57*size)
        switch self {
        case .broadleaf, .pine:
            // Climate 7 and 8 are wetter forest types. Feather both height
            // and density at a clearing, keeping exposed slopes more open.
            let woods = Float(cover.x)/Float(max(1,cover.y))
            let damp: Float = biome == 7 || biome == 8 ? 1 : 0
            let canopy = woods*woods*(3-2*woods)
            let density = 0.10 + 0.47*canopy + 0.095*damp + (0.07+0.06*canopy)*band
            guard chance < density * (onRidge ? 0.68 : 1) else { return nil }
            let scale = 0.61 + 0.265*canopy + 0.19*size + 0.052*damp + 0.042*band
            return SIMD4(spot.x,spot.y,scale*(onRidge ? 0.88 : 1),bearing)
        case .grass:
            let dry = biome == 3
            guard chance < (dry ? 0.36 : 0.62) + band * 0.24 else { return nil }
            let scale = (dry ? 0.68 : 0.82) + size * 0.27
            return SIMD4(spot.x,spot.y,scale,bearing + band*0.45)
        case .dune:
            guard biome == 1, !onRidge, cover.x >= 3, Int(cover.x)*3 >= Int(cover.y)*2 else { return nil }
            let core = Float(cover.x)/Float(max(1,cover.y))
            guard chance < (0.19 + 0.18*band)*core else { return nil }
            // A shared regional wind, with broken alignment at each dune.
            let wind = phase + 0.41*band + 0.16*sin(bearing)
            return SIMD4(spot.x,spot.y,0.70 + size*0.48,wind)
        case .gravel:
            guard chance < 0.41 - band*0.17 else { return nil }
            return SIMD4(spot.x,spot.y,0.72 + size*0.42,bearing)
        case .tundra, .snowfield:
            let ice = self == .snowfield
            guard chance < (ice ? 0.24 : 0.36) + band*0.16 else { return nil }
            let scale = (ice ? 0.82 : 0.71) + size*0.33
            return SIMD4(spot.x,spot.y,scale,bearing + band*0.37)
        }
    }

    func mesh() -> [PalaceMesh.Vertex] {
        var out = [PalaceMesh.Vertex]()
        out.reserveCapacity(72)
        func face(_ a: V, _ b: V, _ c: V, _ dye: V, _ tip: V? = nil) {
            out.append(PalaceMesh.Vertex(site:SIMD4(a,0),paint:SIMD4(dye,0)))
            out.append(PalaceMesh.Vertex(site:SIMD4(b,0),paint:SIMD4(dye,0)))
            out.append(PalaceMesh.Vertex(site:SIMD4(c,0),paint:SIMD4(tip ?? dye,0)))
        }
        func mantle(_ skirt: [V], _ rim: [V], shade: V, sun: V) {
            let center = (skirt[0]+skirt[3])*0.5
            let light = skirt.map { point -> Float in
                let offset = point-center
                return 0.90 - 0.135*(offset.x+offset.y)/max(0.001,hypot(offset.x,offset.y))
            }
            for index in rim.indices {
                let next = (index+1)%3, start = 2*index, middle = start+1, end = 2*next
                let first = (light[start]+light[middle])*0.5
                let last = (light[middle]+light[end])*0.5
                face(skirt[start],skirt[middle],rim[index],shade*first,sun*light[start])
                face(skirt[middle],skirt[end],rim[next],shade*last,sun*light[end])
                face(rim[next],rim[index],skirt[middle],sun*((first+last)*0.5),shade*light[middle])
            }
        }
        switch self {
        case .pine:
            return ForestEdge.mesh()
        case .broadleaf:
            // Two uneven, overhanging crowns. The shaded underside wraps
            // down to the trunk, leaving a broad shoulder above the gap.
            func tree(_ root: V, _ scale: Float, _ leaves: V, _ turn: Float) {
                let axis = V(cos(turn),sin(turn),0)*scale
                let side = V(-axis.y,axis.x,0)
                func point(_ across: Float, _ depth: Float, _ lift: Float) -> V {
                    root + axis*across + side*depth + V(0,0,lift*scale)
                }
                let skirt = [point(-0.373,-0.026,0.48),point(-0.181,-0.272,0.414),point(0.195,-0.29,0.51),
                             point(0.378,0.018,0.457),point(0.139,0.301,0.39),point(-0.207,0.247,0.49)]
                let rim = [point(-0.191,-0.032,0.802),point(0.123,-0.145,0.755),point(0.095,0.145,0.692)]
                let fork = (rim[0]+rim[1]+rim[2])/3
                face(root-axis*0.070,root+axis*0.070,fork,V(0.39,0.29,0.18),V(0.24,0.21,0.14))
                face(root-side*0.064,root+side*0.064,fork,V(0.29,0.23,0.15))
                let shadow = leaves*V(0.68,0.78,0.91), sun = leaves + V(0.14,0.105,0.041)
                mantle(skirt,rim,shade:shadow,sun:sun)
                face(rim[0],rim[1],rim[2],sun*1.045,leaves)
            }
            tree(V(-0.25,0.10,0),1.12,V(0.30,0.49,0.25),0.14)
            tree(V(0.27,-0.155,0),0.83,V(0.42,0.55,0.25),-0.55)
        case .grass:
            // Three asymmetric tussocks. Each leaf bends away from the root
            // along its own crease, exposing the lighter side at the tip.
            func tuft(_ center: V, _ scale: Float, _ turn: Float, _ dye: V) {
                for i in 0..<4 {
                    let angle = turn + Float(i)*2.39
                    let axis = V(cos(angle),sin(angle),0)
                    let side = V(-axis.y,axis.x,0) * ((0.036+0.008*Float(i%3))*scale)
                    let root = center + axis * (0.038*scale)
                    let lift = 0.28 + 0.055*Float((i*3)%4)
                    let knee = root - side*0.55 + (axis*0.073 + V(0.019,0,lift*0.62))*scale
                    let tip = root + (axis*(0.31-lift*0.35) + V(0.073,0.032,lift))*scale
                    let light = dye*(0.92+Float(i)*0.046)
                    face(root-side,root+side,knee,dye*V(0.63,0.71,0.74),light)
                    face(knee,root+side,tip,light*0.88,light+V(0.18,0.13,0.054))
                }
            }
            tuft(V(-0.27,0.11,0),0.87,0.63,V(0.40,0.51,0.22))
            tuft(V(0.07,-0.23,0),1.0,0.96,V(0.58,0.59,0.27))
            tuft(V(0.38,0.19,0),0.65,1.72,V(0.48,0.56,0.25))
        case .dune:
            // One broad, asymmetric sand sheet. The foot is transparent on
            // both slopes; height varies continuously towards either end.
            let axis = [V(-1.14,0.16,0), V(-0.87,0.095,0.041), V(-0.57,0.014,0.105),
                        V(-0.20,-0.058,0.16), V(0.16,-0.088,0.145), V(0.50,-0.061,0.116),
                        V(0.88,-0.016,0.051), V(1.15,0.061,0)]
            func sand(_ p: V, _ light: Float) {
                out.append(.init(site: SIMD4(p,-7), paint: SIMD4(0.79*light,0.69*light,0.48*light,0)))
            }
            for i in 1..<axis.count {
                let a = axis[i-1], b = axis[i]
                for slope: Float in [-3.72, 1.92] {
                    let c = V(a.x-0.36*a.z, a.y+slope*a.z, 0), d = V(b.x-0.36*b.z, b.y+slope*b.z, 0)
                    let light: Float = slope < 0 ? 1.08 : 0.79
                    if a.z > 0 { sand(a,light); sand(b,light); sand(c,0.97) }
                    if b.z > 0 { sand(c,0.97); sand(b,light); sand(d,0.97) }
                }
            }
        case .gravel:
            // Isolated flints on a colder, grey ochre desert floor.
            func flint(_ base: V, _ scale: V, _ dye: V) {
                let foot = [V(-0.23,-0.055,0),V(0.018,-0.16,0),V(0.24,0.04,0),V(-0.053,0.14,0)]
                    .map { base + $0*scale }
                let edge = base + V(-0.113,-0.036,0.201)*scale
                let lip = base + V(0.102,0.014,0.131)*scale
                let sun = dye + V(0.14,0.11,0.068), shade = dye*V(0.68,0.73,0.81)
                face(foot[0],foot[1],edge,dye,sun)
                face(foot[1],lip,edge,dye*1.10,sun)
                face(foot[1],foot[2],lip,dye*0.93,dye*1.02)
                face(foot[2],foot[3],lip,shade*0.89,shade)
                face(foot[3],edge,lip,shade,dye*0.88)
                face(foot[3],foot[0],edge,dye*0.81,dye*1.08)
            }
            flint(V(-0.36,0.12,0),V(1.18,1.08,1.18),V(0.48,0.42,0.35))
            flint(V(0.08,-0.22,0),V(0.83,0.66,0.54),V(0.61,0.53,0.42))
            flint(V(0.41,0.03,0),V(0.72,1.14,0.93),V(0.43,0.40,0.36))
            flint(V(0.18,0.36,0),V(0.55,0.42,0.36),V(0.69,0.56,0.40))
        case .tundra, .snowfield:
            // The cap wraps down one shoulder of each glacial stone. In the
            // tundra, the same wind direction leaves more dark rock exposed.
            let ice = self == .snowfield
            let rock = ice ? V(0.48,0.57,0.64) : V(0.37,0.39,0.38)
            let snow = ice ? V(0.89,0.94,0.97) : V(0.77,0.84,0.85)
            func block(_ base: V, _ scale: Float, _ turn: Float) {
                func place(_ v: V) -> V {
                    let x = v.x*cos(turn) - v.y*sin(turn)
                    let y = v.x*sin(turn) + v.y*cos(turn)
                    return base + V(x,y,v.z)*scale
                }
                let foot = [V(-0.341,-0.067,0),V(-0.127,-0.211,0),V(0.14,-0.23,0),
                            V(0.33,0.041,0),V(0.115,0.219,0),V(-0.153,0.174,0)].map(place)
                let rim = ice
                    ? [V(-0.295,-0.053,0.16),V(0.126,-0.20,0.091),V(0.112,0.205,0.043)]
                    : [V(-0.234,-0.046,0.254),V(0.115,-0.15,0.191),V(0.092,0.17,0.115)]
                let shoulder = rim.map(place)
                let top = place(V(-0.060,-0.033,ice ? 0.295 : 0.348))
                let frost = rock + (snow-rock)*(ice ? 0.64 : 0.24)
                mantle(foot,shoulder,shade:rock*0.85,sun:frost)
                let shade: [Float] = [0.99,0.80,0.92]
                let drift = snow*V(0.90,0.94,0.98)
                for index in shoulder.indices {
                    face(shoulder[index],shoulder[(index+1)%3],top,drift*shade[index],snow)
                }
            }
            block(V(-0.25,-0.09,0),1.10,-0.13)
            block(V(0.33,0.16,0),ice ? 0.86 : 0.63,0.76)
        }
        return out
    }
}

/// Two saplings share a small mesh. Their whole footprint must fit the same
/// dry forest polygon, clear of the surveyed road, river and city reserves.
enum ForestEdge {
    typealias V = SIMD3<Float>
    typealias Site = LandscapePlots.Site
    static func sites(_ map: WorldMap) -> [Site] {
        let plots = LandscapePlots.prepare(map)
        return (plots.trees + plots.ground[GroundPatch.broadleaf.rawValue]).sorted {
            $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x
        }
    }

    static func mesh() -> [PalaceMesh.Vertex] {
        var out = [PalaceMesh.Vertex]()
        out.reserveCapacity(72)
        func vertex(_ point: V, _ dye: V) {
            out.append(PalaceMesh.Vertex(site:SIMD4(point,0),paint:SIMD4(dye,0)))
        }
        func pine(_ root: V, _ scale: Float, _ turn: Float, _ lean: Float) {
            let fork = root + V(lean,0.012,0.52)*scale
            for axis in [V(0.067,0,0),V(0,0.063,0)] {
                vertex(root-axis*scale,V(0.41,0.30,0.19))
                vertex(root+axis*scale,V(0.33,0.24,0.16))
                vertex(fork,V(0.20,0.20,0.14))
            }
            func crown(_ level: Float, _ radius: Float, _ height: Float, _ phase: Float, _ dye: V) {
                let center = root + V(lean*level,0.012*level,level)*scale
                let tip = root + V(lean*height,0.021*height,height)*scale
                let ring = (0..<5).map { index -> V in
                    let angle = phase + Float(index)*(2*Float.pi/5)
                    let spread = radius*(0.95+0.093*cos(angle*3+turn))
                    return V(cos(angle)*spread,sin(angle)*spread*0.92,0.037*sin(angle*2+turn))*scale
                }
                for index in ring.indices {
                    let first = ring[index], second = ring[(index+1)%ring.count]
                    let sun = 0.5 - (first.x+second.x+first.y+second.y)/(5*radius*scale)
                    let shade = dye*V(0.63,0.72,0.86) + V(0.16,0.14,0.032)*sun
                    vertex(center+first,shade)
                    vertex(center+second,shade*1.045)
                    vertex(tip,dye + V(0.115,0.092,0.021)*sun)
                }
            }
            crown(0.157,0.306,0.686,turn,V(0.215,0.395,0.272))
            crown(0.402,0.224,0.954,turn+0.58,V(0.30,0.49,0.305))
        }
        pine(V(-0.228,0.108,0),1,0.18,-0.041)
        pine(V(0.238,-0.166,0),0.762,-0.33,0.064)
        return out
    }
}
