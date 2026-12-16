import Foundation
import LieguojiCore

/// Coordinates used to draw a settlement never replace the city's simulation or route anchor.
struct SettlementLayout: Sendable {
    /// This is only the centre of the visible seal. The route and terrain keep
    /// their original cell. Match the same order as MetalLabelRenderer.
    static func seatPoint(in province: Int, map: WorldMap, drawn: [Instance],
                          lakeCenters: [SIMD2<Float>: SIMD2<Float>]) -> SIMD2<Float>? {
        guard map.meta.provinces.indices.contains(province) else { return nil }
        let p = map.meta.provinces[province]
        func valid(_ point: SIMD2<Float>) -> Bool {
            point.x >= 0 && point.y >= 0 && point.x < map.width && point.y < map.height
        }
        let raw = SIMD2(p.x, p.y)
        let city = map.meta.cities.firstIndex { $0.province == province && $0.x == p.x && $0.y == p.y }
            ?? map.meta.cities.firstIndex { $0.province == province && valid(SIMD2($0.x, $0.y)) }
        if let city {
            if let site = drawn.first(where: { $0.city == city && $0.province == province }), valid(site.center) {
                return site.center
            }
            let c = map.meta.cities[city]
            let anchor = SIMD2(c.x, c.y)
            if let dry = lakeCenters[anchor], valid(dry) { return dry }
            if valid(anchor) { return anchor }
        }
        if let dry = lakeCenters[raw], valid(dry) { return dry }
        return valid(raw) ? raw : nil
    }

    enum Shore: UInt8, Sendable { case sea, river, lake }
    struct Bank: Equatable, Sendable {
        let point: SIMD2<Float>
        let outward: SIMD2<Float>       // from the dry plot towards the water
        let sea: Bool
        let distance: Float
        var lake = false
        var shore: Shore { lake ? .lake : (sea ? .sea : .river) }
        // A second existing street may reach the same landing without
        // crossing a boundary. The pier itself still faces the river.
        var streetAxis: SIMD2<Float>?
        // Only the quay and its approach narrow. The rest of the town,
        // including the public street where the walk starts, stays put.
        var quayScale: Float = 1
    }
    // Art families, not a replacement for the world's culture or faith.
    static func style(for culture: String) -> Int {
        switch culture {
        case "chinese": return 0
        case "japanese": return 4
        case "arab", "persian", "egyptian": return 5
        case "roman", "greek": return 6
        case "norse", "slavic": return 7
        case "mongol", "turkic": return 8
        case "indian": return 9
        case "inca": return 10
        case "aztec": return 11
        case "tibetan": return 12
        case "vietnamese": return 13
        case "dutch": return 14
        case "korean": return 15
        default: return 1
        }
    }
    static func openingStyles(_ map: WorldMap) -> [Int] {
        let styles = map.meta.nations.map { style(for: $0.culture) }
        return map.meta.provinces.map { styles.indices.contains($0.nation) ? styles[$0.nation] : 1 }
    }
    struct Instance: Equatable {
        let city: Int
        let province: Int
        let anchor: SIMD2<Float>
        let center: SIMD2<Float>
        let factor: Float
        let shape: Int                  // 3 palace, 2 modern, other values are town kits
        let detailed: Bool
        var bank: Bank? = nil
        var variation: UInt32 = 0
        var grade: SIMD2<Float> = .zero
        var medium = false
        var alternateWard = false
        var alternateQuay = false
        // Keep the street direction even before the landing is large enough to draw.
        var frontageDirection: SIMD2<Float>? = nil
        var frontageKind: Shore? = nil
        // The province's logical centre can be wet on older terrain.
        // A dry rendering of it never creates a gate for the army layer.
        var displayOnly = false
        var mainStreet: SIMD2<Float>? = nil
        var quarterTurn: SIMD2<Float> {
            guard shape != 3 else { return SIMD2(1,0) }
            // The waterfront has its own reserved south apron. Inland, put
            // this wider street on a verified approach. Quarter turns keep
            // all four exits, the garrison post and the square hit area fixed.
            if let n = bank?.outward ?? frontageDirection ?? mainStreet {
                if abs(n.x) > abs(n.y) { return SIMD2(0, n.x > 0 ? -1 : 1) }
                return SIMD2(n.y > 0 ? 1 : -1, 0)
            }
            switch variation & 3 {
            case 1: return SIMD2(0,1)
            case 2: return SIMD2(-1,0)
            case 3: return SIMD2(0,-1)
            default: return SIMD2(1,0)
            }
        }
        var half: SIMD2<Float> {
            (shape == 3 ? SIMD2<Float>(4.23, 3.73) : SIMD2<Float>(repeating: medium ? 4.16 : 2.96)) * factor
        }
        var labelRadius: Float {
            let building = max(half.x + abs(center.x - anchor.x), half.y + abs(center.y - anchor.y)) + factor * 0.3
            guard let bank else { return building }
            let offset = bank.point - anchor
            return max(building, max(abs(offset.x),abs(offset.y)) + 1.3 * factor * bank.quayScale)
        }
        /// From the nearest public street to the dry end of the pier or
        /// market. Turn along the edge of the district on an oblique shore.
        func quayLane(to edge: Bank) -> (start: SIMD2<Float>, bend: SIMD2<Float>, end: SIMD2<Float>) {
            let n = edge.streetAxis ?? edge.outward
            let eastWest = abs(n.x) > abs(n.y)
            let direction: Float = (eastWest ? n.x : n.y) > 0 ? 1 : -1
            let reach: Float = shape == 3 ? (eastWest ? 4.41 : 4.01) : (medium ? 4.06 : 2.90)
            let start = center + (eastWest ? SIMD2(direction*reach,shape == 3 ? 0.41 : 0)
                                           : SIMD2(0,direction*reach)) * factor
            let quay = factor * edge.quayScale
            let end = edge.point - edge.outward * (1.18 * quay)
            let bend = eastWest ? SIMD2(start.x,end.y) : SIMD2(end.x,start.y)
            let delta = bend-center
            let room = edge.distance - 0.22 * quay
            let keepCorner = edge.streetAxis != nil || delta.x*delta.x + delta.y*delta.y < room*room
            return (start, keepCorner ? bend : start, end)
        }
        /// Trim the turn inside the dry approach triangle. A gate at the
        /// water's edge can have a very short or inward lead: keep it intact.
        func quayWalk(to edge: Bank) -> (start: SIMD2<Float>, near: SIMD2<Float>, mid: SIMD2<Float>,
                                         far: SIMD2<Float>, end: SIMD2<Float>) {
            let lane = quayLane(to: edge)
            let corner = lane.bend
            let u = corner - lane.start, v = lane.end - corner
            let before = hypot(u.x,u.y), after = hypot(v.x,v.y)
            let advance = v.x * edge.outward.x + v.y * edge.outward.y
            let quay = factor * edge.quayScale
            let cut = min(quay * 0.60, min(before,after) * 0.48)
            guard quay > 0, cut > quay * 0.18, advance > 0 else {
                return (lane.start,corner,corner,corner,lane.end)
            }
            let a = corner - u * (cut/before)
            let b = corner + v * (cut/after)
            let mid = corner + ((a-corner) + (b-corner)) * 0.25
            return (lane.start,a,mid,b,lane.end)
        }
        fileprivate enum WaterfrontHit {
            case none, dryQuay, pierOverWater
        }
        func containsBuilding(_ p: SIMD2<Float>) -> Bool {
            let d = p - center, r = half
            if abs(d.x) <= r.x && abs(d.y) <= r.y { return true }
            guard shape == 3 else { return false }
            // PalaceMesh outer gatehouses and stone aprons project past the main walls
            // on all four sides (south/north to ±4.06, east/west to ±4.48 around y = 0.41).
            if d.y > r.y && d.y <= 4.06 * factor && abs(d.x) <= 0.85 * factor { return true }
            if d.y < -r.y && d.y >= -4.06 * factor && abs(d.x) <= 0.72 * factor { return true }
            if abs(d.x) > r.x && abs(d.x) <= 4.48 * factor && abs(d.y - 0.41 * factor) <= 0.45 * factor { return true }
            return false
        }
        func contains(_ p: SIMD2<Float>) -> Bool {
            if containsBuilding(p) { return true }
            return containsWaterfront(p)
        }
        private func waterfrontHit(atLocal p: SIMD2<Float>) -> WaterfrontHit {
            guard let bank else { return .none }
            let scale = factor * bank.quayScale
            guard scale > 0 else { return .none }
            let v = (p - bank.point) / scale, n = bank.outward
            let x = v.x*n.y - v.y*n.x, y = v.x*n.x + v.y*n.y
            if bank.sea && abs(x) < 0.35 && y >= 0 && y <= 1.11 { return .pierOverWater }
            if bank.sea && !bank.lake && alternateQuay && shape != 3 && shape != 2 && y > 0 && y <= 0.33 {
                let hoist = (variation & 4) != 0 ? -x : x
                if hoist >= 0.80 && hoist <= 1.12 { return .pierOverWater }
            }
            if y <= 0 && y >= -1.45 && abs(x) <= (bank.sea ? 1.62 : 1.38) { return .dryQuay }
            if bank.sea && y < -1.45 && y >= -1.50 && abs(x) <= 0.25 { return .dryQuay }
            return .none
        }
        func containsWaterfront(_ p: SIMD2<Float>) -> Bool {
            waterfrontHit(atLocal: p) != .none
        }
        fileprivate func waterfrontHit(_ raw: SIMD2<Float>, camera: MapCamera) -> WaterfrontHit {
            guard let bank else { return .none }
            let base = waterfrontHit(atLocal: raw)
            if base != .none { return base }
            let scale = factor * bank.quayScale, b = SIMD4<Float>(camera.basis)
            guard scale > 0, b.w != 0, b.z > 0 else { return .none }
            let along = SIMD2<Float>(b.y, b.x) * (scale * b.w / b.z)
            // Match the raised wooden jetty planks and stone quay deck (z ≈ 0.12) in tilted view.
            let deck = waterfrontHit(atLocal: raw + along * 0.12)
            if deck != .none { return deck }
            // Match the elevated timber hoist crane arm on trading seafronts without expanding open water.
            if bank.sea && !bank.lake && alternateQuay && shape != 3 && shape != 2 {
                for z: Float in [0.55, 1.05] {
                    let p = raw + along * z
                    let v = (p - bank.point) / scale, n = bank.outward
                    let x = v.x*n.y - v.y*n.x, y = v.x*n.x + v.y*n.y
                    let hoist = (variation & 4) != 0 ? -x : x
                    if hoist >= 0.80 && hoist <= 1.00 && y >= -0.67 && y <= 0.33 {
                        return y > 0 ? .pierOverWater : .dryQuay
                    }
                }
            }
            return .none
        }

        /// The walk is flat like the pier, not on the sloping district.
        /// Match the four actual paving strips drawn for sea, lake and river banks,
        /// including their small end overlaps. A bend never gives the town the whole enclosing box.
        func containsQuayWalk(_ raw: SIMD2<Float>, camera: MapCamera) -> Bool {
            guard let bank else { return false }
            let delta = raw-center, reach = bank.distance+2*factor
            guard abs(delta.x) <= reach, abs(delta.y) <= reach else { return false }
            let scale = factor*bank.quayScale, b = SIMD4<Float>(camera.basis)
            guard scale > 0, b.z > 0 else { return false }
            let p = raw + SIMD2(b.y,b.x)*(0.012*scale*b.w/b.z)
            func paved(_ a: SIMD2<Float>, _ end: SIMD2<Float>) -> Bool {
                let d = end-a, v = p-a, length = hypot(d.x,d.y)
                guard length > 0.001 else { return false }
                let along = d.x*v.x+d.y*v.y, margin = 0.09*scale*length
                return along >= -margin && along <= length*length+margin &&
                       abs(d.x*v.y-d.y*v.x) <= 0.16*scale*length
            }
            let path = quayWalk(to:bank)
            return paved(path.start,path.near) || paved(path.near,path.mid) ||
                   paved(path.mid,path.far) || paved(path.far,path.end)
        }

        func containsRiverWalk(_ raw: SIMD2<Float>, camera: MapCamera) -> Bool {
            guard let bank, !bank.sea, !bank.lake else { return false }
            return containsQuayWalk(raw, camera: camera)
        }
    }

    /// Screen-space circles in draw order, shared with a gesture until the
    /// next label pass. The text bounds and the soft shadow are not targets.
    struct Emblems {
        private struct Mark {
            let center: SIMD2<Float>
            let radius: Float
            let province: Int
        }
        private var marks = [Mark]()
        private var lens: MapCamera?
        private var size = SIMD2<Float>.zero

        mutating func clear() {
            marks.removeAll(keepingCapacity:true)
            lens = nil
        }
        mutating func begin(_ camera: MapCamera, width: Float, height: Float) {
            clear()
            lens = camera
            size = SIMD2(width,height)
        }
        mutating func add(_ province: Int, at center: SIMD2<Float>, radius: Float) {
            marks.append(Mark(center:center,radius:radius,province:province))
        }
        func matches(_ camera: MapCamera, viewport: (width: Double, height: Double)) -> Bool {
            lens == camera && size == SIMD2(Float(viewport.width),Float(viewport.height))
        }
        func province(at raw: SIMD2<Float>, camera: MapCamera, map: WorldMap) -> Int? {
            guard !marks.isEmpty, lens == camera,
                  raw.x >= 0, raw.y >= 0, raw.x < map.width, raw.y < map.height else { return nil }
            let xy = camera.toScreen(x:Double(raw.x),y:Double(raw.y),viewport:(Double(size.x),Double(size.y)))
            let p = SIMD2(Float(xy.x),Float(xy.y))
            for mark in marks.reversed() {
                let d = p-mark.center
                if d.x*d.x+d.y*d.y <= mark.radius*mark.radius,
                   map.meta.provinces.indices.contains(mark.province) { return mark.province }
            }
            return nil
        }
    }

    /// A cheap snapshot of the last drawn lots. The array is shared until
    /// the renderer changes it. A drag never needs to run a picking pass.
    struct Inspection {
        let camera: MapCamera
        let sites: [Instance]
        var emblems = Emblems()

        private func isValidCity(_ site: Instance, map: WorldMap) -> Bool {
            map.meta.cities.indices.contains(site.city) &&
            map.meta.provinces.indices.contains(site.province) &&
            map.meta.cities[site.city].province == site.province
        }

        /// Taps reuse the picker's ground result. nil is open water, a negative province is unclaimed land.
        func cityProvince(at raw: SIMD2<Float>, map: WorldMap, landProvince: Int? = nil) -> Int? {
            guard raw.x >= 0, raw.y >= 0, raw.x < map.width, raw.y < map.height else { return nil }
            // 1. Main buildings and palace gates keep priority over any neighbouring waterfront.
            var buildingWinner: (province: Int, dist2: Float)?
            for site in sites where isValidCity(site, map: map) {
                let ground = SettlementGrade.unproject(raw, around: site.center, slope: site.grade, camera: camera)
                guard site.containsBuilding(ground) else { continue }
                let d = ground - site.center
                let d2 = d.x * d.x + d.y * d.y
                if buildingWinner == nil || d2 < buildingWinner!.dist2 {
                    buildingWinner = (site.province, d2)
                }
            }
            if let hit = buildingWinner {
                // A display-only shore seat can be inspected. It still has
                // no authority to create a port, a gate or an army order.
                return hit.province
            }
            // 2. Waterfront decks, sea piers and trading hoists (without a dead gap on sloped coastal lots).
            var waterfrontWinner: (province: Int, dist2: Float)?
            for site in sites where site.bank != nil && isValidCity(site, map: map) {
                let hit = site.waterfrontHit(raw, camera: camera)
                guard hit != .none, let bank = site.bank else { continue }
                // An over-water pier must never steal a press on another province's dry shore across a strait.
                if hit == .pierOverWater, let landProvince, landProvince != site.province { continue }
                let d = raw - bank.point
                let d2 = d.x * d.x + d.y * d.y
                if waterfrontWinner == nil || d2 < waterfrontWinner!.dist2 {
                    waterfrontWinner = (site.province, d2)
                }
            }
            if let hit = waterfrontWinner { return hit.province }
            if let hit = emblems.province(at: raw, camera: camera, map: map) { return hit }
            // Existing buildings, quays and emblems keep priority over a
            // footpath. This fallback is for inspection, never march orders.
            var walkWinner: (province: Int, dist2: Float)?
            for site in sites where isValidCity(site, map: map) && site.containsQuayWalk(raw, camera: camera) {
                let d = raw - site.center
                let d2 = d.x * d.x + d.y * d.y
                if walkWinner == nil || d2 < walkWinner!.dist2 {
                    walkWinner = (site.province, d2)
                }
            }
            return walkWinner?.province
        }

        func pressProvince(at raw: SIMD2<Float>, map: WorldMap, picker: CellPicker) -> Int? {
            guard raw.x >= 0, raw.y >= 0, raw.x < map.width, raw.y < map.height else { return nil }
            let landProvince: Int?
            if let cell = picker.cell(atX: raw.x, y: raw.y), map.isLand(cell), map.province.indices.contains(cell) {
                landProvince = Int(map.province[cell])
            } else {
                landProvince = nil
            }
            if let province = cityProvince(at: raw, map: map, landProvince: landProvince) {
                return province
            }
            // No nearest-city snap for an empty patch of water.
            guard let landProvince, map.meta.provinces.indices.contains(landProvince) else { return nil }
            return landProvince
        }
    }

    private struct Edge {
        // Minimum rectangular scale meeting a segment. In normalized space
        // max(|x|,|y|) is piecewise linear. Its minimum is at an endpoint
        // or where the segment crosses one of the two diagonals.
        func firstContact(from center: SIMD2<Float>, half: SIMD2<Float>) -> Float {
            let p = (a-center)/half, v = delta/half
            func radius(_ t: Float) -> Float { max(abs(p.x+t*v.x),abs(p.y+t*v.y)) }
            var r = min(radius(0),radius(1))
            for sign: Float in [-1,1] {
                let slope = v.x + sign*v.y
                if slope == 0 { continue }
                let t = -(p.x + sign*p.y)/slope
                if t > 0 && t < 1 { r = min(r,radius(t)) }
            }
            return r
        }
        let a: SIMD2<Float>
        let delta: SIMD2<Float>
        let inverse: Float
        func closest(_ p: SIMD2<Float>) -> SIMD2<Float> {
            let d = p - a
            let t = max(0, min(1, (d.x * delta.x + d.y * delta.y) * inverse))
            return a + delta * t
        }
    }

    private struct Plot: Sendable {
        let index: Int
        let province: Int
        let point: SIMD2<Float>
        var center: SIMD2<Float>
        var clearance: Float
        var neighbor: Float
        let isSeat: Bool
        let largeSeat: Bool
        let localStyle: Int
        var bank: Bank?
        // The nearest water still limits building size. Only the landing
        // and its footpath may slide along that same river bank.
        var riverLanding: (edge: Bank, radius: Float, limit: Float)?
        // Additional frontage is valid only for the exact full-size plot checked at setup.
        var verifiedLanding: (edge: Bank, radius: Float, factor: Float)?
        var jointRiverSite = false
        let variation: UInt32
        var grade: SIMD2<Float>
        var alternateWard = false
        var alternateQuay = false
        var displayOnly = false
        var reclaimedCoast = false
        var mainStreet: SIMD2<Float>?
        var adjacentPalace: (city: Int, radius: Float)?
        var room: Float { min(clearance, neighbor) }
        /// Full-size ground clearance over all eras and capital states.
        var footprint: Float {
            var extent: Float = 0
            func include(capital: Bool?, modern: Bool) {
                let size = scaleClass(capital:capital,modern:modern)
                let factor = min(size.target,room/size.radius)
                extent = max(extent, factor*size.radius)
                if let edge = frontage(factor:factor,radius:size.radius) {
                    extent = max(extent,edge.distance+1.95*factor*edge.quayScale)
                }
            }
            include(capital:nil,modern:false)
            include(capital:true,modern:false)
            include(capital:false,modern:false)
            include(capital:nil,modern:true)
            return extent
        }
        func scaleClass(capital: Bool?, modern: Bool) -> (palace: Bool, medium: Bool, target: Float, radius: Float) {
            let palace = capital == true && !modern
            let portTown = modern && reclaimedCoast && isSeat && room >= 2.85
            let medium = !palace && (capital != nil || largeSeat || portTown) && room >= 2.85
            let target: Float = portTown ? 1.10 : (palace ? 1 : (capital != nil ? 0.96 : (medium ? 0.74 : 0.55)))
            var radius: Float = palace ? 5.83 : (medium ? 5.92 : 4.22)
            // A diagonal landing needs clearance for both the corner of
            // the last house and the dry platform behind the waterline.
            if let bank, !medium, bank.distance <= target * (radius + 1.35) {
                let n = bank.outward
                let support = abs(n.x)*(palace ? 4.23 : 2.72) + abs(n.y)*(palace ? 3.73 : 2.72)
                radius = max(radius, support + 1.46)
            }
            return (palace, medium, target, radius)
        }
        func frontage(factor: Float, radius: Float) -> Bank? {
            if let checked = verifiedLanding, checked.radius == radius, checked.factor == factor {
                return checked.edge
            }
            if jointRiverSite, let riverLanding {
                return riverLanding.edge.distance <= factor*(radius+3.5) ? riverLanding.edge : nil
            }
            guard let bank, bank.distance > 0, bank.distance <= factor * (radius + 1.35) else { return nil }
            if bank.distance + 1.3 * factor <= neighbor {
                if let riverLanding, radius == riverLanding.radius, factor <= riverLanding.limit {
                    return riverLanding.edge
                }
                return bank
            }
            // A pier facing back towards the original anchor does not extend
            // the inland displacement a second time. Check its actual reach.
            guard reclaimedCoast else { return nil }
            let offset = center - point, pier = bank.point - point
            let lot = neighbor + hypot(offset.x, offset.y)
            return hypot(pier.x, pier.y) + 1.3 * factor <= lot ? bank : nil
        }

        func fittedScale(_ factor: Float, medium: Bool) -> Float {
            guard medium, let bank else { return factor }
            let n = bank.outward
            let corner: Float = alternateWard ? 5.46 : 4.79
            let support = min(corner, 4.16 * (abs(n.x) + abs(n.y)))
            return min(factor, bank.distance / (support + 1.46))
        }
    }

    /// The simulation owns the town centre. Where a border cuts the old
    /// quay path, follow the actual river on its dry side, without moving
    /// the settlement, widening its lot or granting a new harbour.
    private static func localLanding(_ plot: Plot, map: WorldMap, picker: CellPicker,
                                     river: RiverBankIndex, roads: SettlementRoads,
                                     previousTown: Instance? = nil) -> (Bank,Float,Float)? {
        typealias P = SIMD2<Float>
        let size = plot.scaleClass(capital:nil,modern:false)
        let full = min(size.target,plot.room/size.radius)
        guard !plot.displayOnly, !plot.reclaimedCoast, full > 0,
              let bank = previousTown == nil ? plot.frontage(factor:full,radius:size.radius) : plot.bank,
              !bank.sea, !bank.lake else { return nil }
        let f = plot.fittedScale(full,medium:size.medium)
        let site = Instance(city:plot.index,province:plot.province,anchor:plot.point,center:plot.center,
                            factor:f,shape:plot.localStyle,detailed:true,bank:bank,medium:size.medium)
        func home(_ p: P) -> Bool {
            guard let cell = picker.cell(atX:p.x,y:p.y), map.isLand(cell) else { return false }
            return Int(map.province[cell]) == plot.province
        }
        let before = previousTown ?? site, origin = before.bank ?? bank
        let previous = before.quayLane(to:origin)
        guard home(plot.center), previousTown != nil || !home(previous.start) || !home(previous.end) else { return nil }
        let tangent = P(-bank.outward.y,bank.outward.x)
        func accepts(_ edge: Bank) -> Bool {
            let n = edge.outward, t = P(-n.y,n.x)
            let quay = f*edge.quayScale
            let path = site.quayWalk(to:edge)
            if previousTown != nil {
                guard origin.outward.x*n.x+origin.outward.y*n.y > 0.5,
                      square(edge.point-origin.point) <= 5.6*5.6 else { return false }
            }
            guard home(path.start), home(path.end), roads.drySetback(from:previous.end,to:path.end),
                  square(site.quayLane(to:edge).bend-plot.center) <= plot.neighbor*plot.neighbor else { return false }
            // Require a continuous nearby waterfront and a dry connection
            // between the two platforms, not a jump to the opposite bank.
            for u: Float in [0.25,0.5,0.75] {
                let q = origin.point+(edge.point-origin.point)*u
                if river.nearest(to:q,within:max(f,before.factor)*1.5) == nil { return false }
            }
            for i: Float in [-1,0,1] {
                let shore = edge.point+t*(1.38*quay*i)
                let lip = shore-n*(0.06*quay), back = shore-n*(1.45*quay)
                guard max(square(shore-plot.center),square(back-plot.center)) <= plot.neighbor*plot.neighbor,
                      home(lip), home(back), roads.drySetback(from:lip,to:back) else { return false }
            }
            let points = [path.start,path.near,path.mid,path.far,path.end]
            for (a,b) in zip(points,points.dropFirst()) where a != b {
                let d = b-a, side = P(-d.y,d.x)*(0.15*quay/hypot(d.x,d.y))
                for offset in [-side,P.zero,side] {
                    guard home(a+offset), home(b+offset), home((a+b)*0.5+offset),
                          roads.drySetback(from:a+offset,to:b+offset) else { return false }
                }
            }
            var moved = site
            moved.bank = edge
            let half = P(1.38,0.725)*quay
            for road in roads.links[site.city] ?? [] {
                if let lane = roads.approach(road,site:moved) {
                    if lane.overlaps(centre:edge.point-n*half.y,half:half,normal:n) { return false }
                } else if roads.shoreConnection(road,site:before,avoiding:[before]) != nil &&
                          roads.shoreConnection(road,site:moved,avoiding:[moved]) == nil { return false }
            }
            return true
        }
        // Only the handful of affected towns reach this bounded search.
        // Project from dry land to actual water, never to a guessed line.
        var alternatives = [Bank]()
        for step in 0...48 {
            for side: Float in [-1,1] where step != 0 || side < 0 {
                let probe = bank.point+tangent*(side*Float(step)*f*0.125)-bank.outward*(f*1.4)
                // Behind the inside of a bend the water can retreat a little
                // farther from the tangent. Keep all lot and bank limits.
                guard let foot = step == 0 ? bank.point : river.nearest(to:probe,within:f*3) else { continue }
                let delta = foot-plot.center, offset = foot-probe
                let distance = hypot(delta.x,delta.y), gap = hypot(offset.x,offset.y)
                guard gap > f*0.08, distance >= bank.distance-0.001,
                      distance <= f*(size.radius+3.5), distance <= plot.neighbor else { continue }
                for n in (step == 0 ? [bank.outward] : [offset/gap,delta/distance]) {
                    guard n.x*bank.outward.x+n.y*bank.outward.y > 0.62,
                          n.x*delta.x+n.y*delta.y > distance*0.55 else { continue }
                    var edge = Bank(point:foot,outward:n,sea:false,distance:distance)
                    if accepts(edge) { return (edge,size.radius,full) }
                    alternatives.append(edge)
                    let sideStreet = abs(n.x) > abs(n.y) ? P(0,delta.y) : P(delta.x,0)
                    guard max(abs(sideStreet.x),abs(sideStreet.y)) > distance*0.20 else { continue }
                    edge.streetAxis = sideStreet
                    if accepts(edge) { return (edge,size.radius,full) }
                    alternatives.append(edge)
                }
            }
        }
        // Keep every existing full-size solution. Reuse the projected
        // shoreline positions instead of searching the river index again.
        for scale: Float in [0.85,0.70,0.58,0.48] {
            // A smaller shed must still have a usable walk. A turn near
            // the water can put the dry end beside a different side street
            // even when the tip of the quay is straight ahead.
            if scale < 0.70 && f*scale < 0.20 { break }
            for var edge in alternatives {
                edge.quayScale = scale
                if accepts(edge) { return (edge,size.radius,full) }
                guard scale < 0.70, edge.streetAxis == nil else { continue }
                let n = edge.outward, end = site.quayLane(to:edge).end-plot.center
                let eastWest = abs(n.x) > abs(n.y)
                let side = eastWest ? P(0,end.y) : P(end.x,0)
                let clear = eastWest ? abs(end.x) > site.half.x : abs(end.y) > site.half.y
                guard clear, square(side) > f*f*0.04 else { continue }
                edge.streetAxis = side
                if accepts(edge) { return (edge,size.radius,full) }
            }
        }
        return nil
    }

    /// On a narrow bend, the first dry lot and its nearest bank can lie
    /// on different sides of a provincial boundary. Only keep a new town
    /// when the whole district, the river landing and every road fit.
    private static func riverDistrict(_ plot: Plot, rims: [Edge], available: Float,
                                      map: WorldMap, picker: CellPicker, roads: SettlementRoads,
                                      river: RiverBankIndex,
                                      clearance: (SIMD2<Float>) -> (Float,SIMD2<Float>,Bank?)) -> Plot {
        typealias P = SIMD2<Float>
        let size = plot.scaleClass(capital:nil,modern:false)
        let old = min(size.target,plot.room/size.radius)
        guard !size.medium, !plot.displayOnly, old >= 0.12,
              let current = picker.cell(atX:plot.center.x,y:plot.center.y), map.isLand(current),
              Int(map.province[current]) != plot.province,
              let bank = plot.frontage(factor:old,radius:size.radius), !bank.sea, !bank.lake,
              let links = roads.links[plot.index], !links.isEmpty else { return plot }
        let before = Instance(city:plot.index,province:plot.province,anchor:plot.point,center:plot.center,
                              factor:old,shape:plot.localStyle,detailed:true,bank:bank)
        let serving = links.compactMap { roads.lane($0,site:before) }
        guard !serving.isEmpty else { return plot }
        let near = rims.filter { square($0.closest(plot.point)-plot.point) < 5.6*5.6 }
        // A few saved targets lie inside a river triangle. They already
        // have a dry district. Use that bank as the reference, never an
        // imaginary dry line out of the water. The target remains fixed.
        let inRiver = plot.center != plot.point && river.nearest(to:plot.point,within:0) == plot.point
        let ratios: [Float] = inRiver ? [1,0.83,0.75,0.67,0.50] : [1,0.83,0.67,0.50]
        let steps: [Float] = inRiver ? [0,-0.35,0.35,-0.7,0.7,-1.4,1.4,-2.1,2.1] : [0,-0.7,0.7]
        for ratio in ratios {
            let factor = old*ratio
            guard factor >= min(old,0.13) else { break }
            let reach = factor*2.96, half = P(repeating:reach)
            for rim in near {
                let foot = rim.closest(plot.point), v = foot-plot.point
                let t = rim.delta*rim.inverse.squareRoot()
                var n = P(-t.y,t.x)
                if n.x*v.x+n.y*v.y < 0 { n = -n }
                for side in steps {
                    let q = foot+t*side+n*(reach*(abs(n.x)+abs(n.y))+0.05)
                    let distance = square(q-plot.point).squareRoot()
                    guard distance <= 5.6, distance+4.22*factor <= available,
                          let cell = picker.cell(atX:q.x,y:q.y), map.isLand(cell),
                          Int(map.province[cell]) == plot.province,
                          rims.allSatisfy({ $0.firstContact(from:q,half:half) > 1 }),
                          inRiver || roads.drySetback(from:plot.point,to:q),
                          roads.drySetback(from:plot.center,to:q) else { continue }
                    let (room,_,edge) = clearance(q)
                    guard let edge, !edge.sea, !edge.lake, room >= 4.22*factor, room <= factor*9 else { continue }
                    var candidate = plot
                    candidate.center = q
                    candidate.bank = edge
                    candidate.clearance = 4.22*factor
                    candidate.neighbor = available-distance
                    let fit = candidate.scaleClass(capital:nil,modern:false)
                    guard !fit.medium, fit.radius*factor <= min(room,candidate.neighbor),
                          room <= factor*(fit.radius+3.5) else { continue }
                    candidate.clearance = fit.radius*factor
                    let after = Instance(city:plot.index,province:plot.province,anchor:plot.point,center:q,
                                         factor:factor,shape:plot.localStyle,detailed:true,bank:edge)
                    guard serving.allSatisfy({ lane in
                              guard let next = roads.lane(lane.road,site:after) else { return false }
                              return next.gate == lane.gate && next.bridges.count == lane.bridges.count
                          }),
                          let landing = localLanding(candidate,map:map,picker:picker,river:river,roads:roads,
                                                     previousTown:before) else { continue }
                    candidate.riverLanding = landing
                    candidate.jointRiverSite = true
                    return candidate
                }
            }
        }
        return plot
    }

    /// Some older province centres fall just across a border. Only take a
    /// plot immediately inside the adjoining home cell, with room for the
    /// whole district and every previously open gate. The order destination
    /// stays where the map put it. Wet anchors use their own rules.
    private static func homeDistrict(_ original: Plot, rims: [Edge], origin: Int, capital: Bool?,
                                     picker: CellPicker, map: WorldMap, roads: SettlementRoads,
                                     anchorRoom: Float, available: Float,
                                     clearance: (SIMD2<Float>) -> (Float,SIMD2<Float>,Bank?)) -> Plot {
        let size = original.scaleClass(capital:capital,modern:false)
        let oldScale = min(size.target,original.room/size.radius)
        let oldBank = original.frontage(factor:oldScale,radius:size.radius)
        guard oldScale > 0, anchorRoom > 0,
              let current = picker.cell(atX:original.center.x,y:original.center.y), map.isLand(current),
              let links = roads.links[original.index], !links.isEmpty else { return original }
        // A prior setback can put the centre back in the correct province
        // while leaving part of the outer ward on the wrong side of a bend.
        if current != origin {
            let half = SIMD2<Float>(repeating:(size.medium ? 4.16 : 2.96)*oldScale)
            guard oldBank == nil, Int(map.province[current]) == original.province,
                  rims.contains(where: { $0.firstContact(from:original.center,half:half) <= 1 }) else { return original }
        }
        func site(_ p: Plot, _ scale: Float, _ medium: Bool) -> Instance {
            Instance(city:p.index,province:p.province,anchor:p.point,center:p.center,factor:scale,
                     shape:p.localStyle,detailed:true,medium:medium)
        }
        // Most displaced seats have no usable common edge at all. Defer the
        // full road/bridge audit until there is a real candidate to check.
        let before = site(original,oldScale,size.medium)
        var serving: [CityRoad]?, courtRoads: [CityRoad]?
        func sameBank(_ old: Bank, _ new: Bank, scale: Float) -> Bool {
            let n = new.outward, tangent = SIMD2(n.y,-n.x)
            guard old.sea == new.sea, old.outward.x*n.x + old.outward.y*n.y > 0.5,
                  square(old.point-new.point) <= 5.6*5.6 else { return false }
            func cell(_ q: SIMD2<Float>) -> Int? { picker.cell(atX:q.x,y:q.y) }
            if new.sea {
                guard let wet = cell(old.point+old.outward*0.04), !map.isLand(wet),
                      cell(new.point+n*0.04) == wet, cell(new.point+n*(1.10*scale)) == wet else { return false }
            }
            guard roads.drySetback(from:old.point-old.outward*(1.18*oldScale),
                                   to:new.point-n*(1.18*scale)) else { return false }
            // The platform as well as the shops must be in the home province.
            for side: Float in [-1,0,1] {
                let end = new.point + tangent*(side*scale*(new.sea ? 1.62 : 1.38))
                let lip = end-n*(0.02*scale), back = end-n*(1.45*scale)
                guard let a = cell(lip), let b = cell(back), map.isLand(a), map.isLand(b),
                      Int(map.province[a]) == original.province, Int(map.province[b]) == original.province,
                      roads.drySetback(from:lip,to:back) else { return false }
            }
            return true
        }
        // Preserve a full district wherever it already fits. On a narrow
        // shoulder the smaller four-gate core needs no outer row of houses.
        var options: [(scale: Float, medium: Bool)] = []
        if oldBank == nil {
            for ratio: Float in [1,0.88,0.76] { options.append((oldScale*ratio,size.medium)) }
        }
        let compact = min(0.55,oldScale)
        for ratio: Float in [1,0.76,0.55,0.4] {
            let scale = compact*ratio
            guard scale >= min(0.15,oldScale) else { break }
            if let last = options.last, !last.medium, scale >= last.scale { continue }
            options.append((scale,false))
        }
        if compact > 0.15, (options.last?.scale ?? 0) > 0.15 { options.append((0.15,false)) }
        var best = original, bestRank = options.count, bestDistance: Float = .infinity
        func consider(_ foot: SIMD2<Float>, _ n: SIMD2<Float>, retry: Bool = false) {
            let near = foot - n*0.01, far = foot + n*0.01
            guard picker.cell(atX:near.x,y:near.y) == origin,
                  let home = picker.cell(atX:far.x,y:far.y), map.isLand(home),
                  Int(map.province[home]) == original.province else { return }
            for (rank,option) in options.enumerated() {
                guard rank <= bestRank else { break }
                let scale = option.scale, reach = (option.medium ? 4.16 : 2.96)*scale
                // Don't halve an already home-centred town or disturb a
                // working waterfront just to improve an outer row of houses.
                guard current == origin || scale >= oldScale*0.5 else { continue }
                let q = foot + n * (reach * (abs(n.x)+abs(n.y)) + 0.03)
                let distance = square(q-original.point).squareRoot()
                let room = (option.medium ? 5.92 : 4.22)*scale
                guard distance <= 5.6, available-distance >= room, rank < bestRank || distance < bestDistance,
                      picker.cell(atX:q.x,y:q.y) == home,
                      rims.allSatisfy({ $0.firstContact(from:q,half:SIMD2(repeating:reach)) > 1 }) else { continue }
                let (space,_,bank) = clearance(q)
                guard space >= room, anchorRoom+space > distance+0.005 ||
                      roads.drySetback(from:original.point,to:q) else { continue }
                var candidate = original
                candidate.center = q
                candidate.clearance = room
                candidate.neighbor = available-distance
                candidate.bank = bank
                let fit = candidate.scaleClass(capital:capital,modern:false)
                guard fit.medium == option.medium, fit.radius*scale <= min(space,candidate.neighbor) else { continue }
                candidate.clearance = fit.radius*scale
                guard candidate.scaleClass(capital:capital,modern:false).medium == option.medium else { continue }
                let landing = candidate.frontage(factor:scale,radius:fit.radius)
                if let oldBank {
                    guard let landing, sameBank(oldBank,landing,scale:scale) else { continue }
                    candidate.bank?.lake = oldBank.lake
                } else if landing != nil {
                    // A newly compact inland court may approach a shoreline.
                    // The move alone cannot create a new quay.
                    guard retry else { continue }
                    candidate.bank = nil
                    candidate.clearance = room
                }
                if serving == nil { serving = links.filter { roads.lane($0,site:before) != nil } }
                // The same town can have a smaller footprint in the valley
                // of a palace. Check those gates at the actual capped scale
                // as well as at the full modern one.
                let after = site(candidate,scale,option.medium)
                guard let serving, serving.allSatisfy({ roads.lane($0,site:after) != nil }) else { continue }
                if let cap = original.adjacentPalace?.radius {
                    if courtRoads == nil {
                        let old = site(original,min(oldScale,cap/(size.medium ? 4.16 : 2.96)),size.medium)
                        courtRoads = links.filter { roads.lane($0,site:old) != nil }
                    }
                    let capped = site(candidate,min(scale,cap/(option.medium ? 4.16 : 2.96)),option.medium)
                    guard let courtRoads, courtRoads.allSatisfy({ roads.lane($0,site:capped) != nil }) else { continue }
                }
                best = candidate
                bestRank = rank
                bestDistance = distance
                break
            }
        }
        // A perpendicular through a boundary vertex may land in the wrong
        // cell, or straddle both edges of a tight corner. Only retry locally
        // along that same shared edge, without a ring search around each town.
        var corners: [(SIMD2<Float>, SIMD2<Float>, Edge)] = []
        for edge in rims {
            let foot = edge.closest(original.point), delta = foot - original.point
            let gap = hypot(delta.x,delta.y)
            guard gap < min(5.6,available), gap > 0.001 else { continue }
            var n = SIMD2(-edge.delta.y,edge.delta.x) * edge.inverse.squareRoot()
            if n.x*delta.x + n.y*delta.y < 0 { n = -n }
            consider(foot,n)
            corners.append((foot,n,edge))
        }
        if bestRank == options.count {
            for (foot,n,edge) in corners {
                let t = SIMD2(n.y,-n.x)
                for shift: Float in [0,-0.48,0.48,-0.8,0.8,-1.8,1.8,-3.2,3.2] {
                    if shift == 0 && oldBank != nil { continue }
                    let point = foot + t * shift
                    guard square(point-original.point) < 5.6*5.6,
                          square(edge.closest(point)-point) < 0.000001 else { continue }
                    consider(point,n,retry:true)
                    if bestRank == 0 { break }
                }
            }
        }
        return best
    }

    /// The nearest city may be behind a displaced seat. For a dry remnant
    /// only, fit a single courtyard against the actual surrounding lots. The
    /// simulation point stays fixed and no working waterfront is moved.
    private static func compactInland(_ original: Plot, rims: [Edge], slot: Int, plots: [Plot],
                                      capital: Bool?, picker: CellPicker, map: WorldMap, roads: SettlementRoads,
                                      clearance: (SIMD2<Float>) -> (Float,SIMD2<Float>,Bank?)) -> Plot {
        guard original.center == original.point, original.room >= 0.64,
              let links = roads.links[original.index], !links.isEmpty else { return original }
        let anchor = original.point
        func site(_ p: Plot, palace: Bool, limit: Float?) -> Instance {
            let size = p.scaleClass(capital:palace ? true : (capital == nil ? nil : false),modern:false)
            var scale = min(size.target,p.room/size.radius)
            if let limit { scale = min(scale,limit/(size.medium ? 4.16 : 2.96)) }
            return Instance(city:p.index,province:p.province,anchor:p.point,center:p.center,factor:scale,
                            shape:palace ? 3 : p.localStyle,detailed:true,
                            bank:p.frontage(factor:scale,radius:size.radius),medium:size.medium)
        }
        // Check both a founding court and its modern successor, as well as
        // any smaller town serving a nearby capital in the ancient view.
        var views: [(Bool,Float?)] = [(false,nil)]
        if capital == true { views.append((true,nil)) }
        if capital == nil, let limit = original.adjacentPalace?.radius { views.append((false,limit)) }
        var gates: [(Bool,Float?,[CityRoad])] = []
        for (palace,limit) in views {
            let before = site(original,palace:palace,limit:limit)
            guard before.bank == nil else { return original }
            let served = links.filter { roads.lane($0,site:before) != nil }
            guard !served.isEmpty else { return original }
            gates.append((palace,limit,served))
        }
        let edges = rims.filter { square($0.closest(anchor)-anchor) < 5.6*5.6 }
        guard !edges.isEmpty else { return original }
        var neighbours: [(SIMD2<Float>,Float)] = []
        for step in [-1,1] {
            var j = slot + step
            while plots.indices.contains(j) {
                let other = plots[j]
                if abs(other.point.x-anchor.x) > 26 { break }
                j += step
                guard abs(other.point.y-anchor.y) <= 26 else { continue }
                // Protect the neighbour's entire reserved lot including any
                // offset shoreline, even if that city is currently off screen.
                let offset = square(other.center-other.point).squareRoot()
                neighbours.append((other.point,other.neighbor + offset + 0.08))
            }
        }
        for room: Float in [2.3,1.85,1.34,0.94,0.64] where room <= original.room {
            // Include the projecting palace gate even on a map currently
            // displaying a modern capital. Both eras use the same position.
            let half = capital == true ? SIMD2<Float>(4.45,4.06)*(room/5.83)
                                       : SIMD2<Float>(repeating:2.96*room/4.22)
            let radius = max(room,hypot(half.x,half.y))
            for edge in edges {
                let foot = edge.closest(anchor), v = foot-anchor
                let t = edge.delta * edge.inverse.squareRoot()
                var n = SIMD2(-t.y,t.x)
                if n.x*v.x+n.y*v.y < 0 { n = -n }
                let inset = abs(n.x)*half.x + abs(n.y)*half.y + 0.035
                for side: Float in [0,1,-1,2,-2] {
                    let q = foot + n*inset + t*(side*room)
                    guard square(q-anchor) <= 5.6*5.6,
                          let cell = picker.cell(atX:q.x,y:q.y), map.isLand(cell),
                          map.province.indices.contains(cell), Int(map.province[cell]) == original.province,
                          !neighbours.contains(where: { square(q-$0.0) < ($0.1+radius)*($0.1+radius) }),
                          rims.allSatisfy({ $0.firstContact(from:q,half:half) > 1 }),
                          clearance(q).0 >= radius, roads.drySetback(from:anchor,to:q) else { continue }
                    var candidate = original
                    candidate.center = q
                    candidate.neighbor = radius
                    candidate.clearance = room
                    candidate.bank = nil
                    if gates.allSatisfy({ palace,limit,served in
                        let after = site(candidate,palace:palace,limit:limit)
                        return served.allSatisfy { roads.lane($0,site:after) != nil }
                    }) { return candidate }
                }
            }
        }
        return original
    }

    // A capital's logical seat in older saves may lie on the other side of
    // a province boundary. Only relocate its artwork. A disk test at the
    // centre alone misses corners and concave cuts between the four corners.
    private static func inlandCourt(_ original: Plot, rims: [Edge], picker: CellPicker,
                                    map: WorldMap, roads: SettlementRoads?, anchorRoom: Float, lot: Float,
                                    clearance: (SIMD2<Float>) -> (Float,SIMD2<Float>,Bank?)) -> Plot {
        let size = original.scaleClass(capital:true,modern:false)
        let oldScale = min(1,original.room / size.radius)
        guard !rims.isEmpty, oldScale > 0,
              original.frontage(factor:oldScale,radius:size.radius) == nil else { return original }
        func owns(_ q: SIMD2<Float>) -> Bool {
            guard let cell = picker.cell(atX:q.x,y:q.y), map.isLand(cell),
                  map.province.indices.contains(cell) else { return false }
            return Int(map.province[cell]) == original.province
        }
        // Include the projecting gate, corner towers and both LODs.
        let half = SIMD2<Float>(4.45,4.06)
        func limit(_ q: SIMD2<Float>) -> Float {
            var value: Float = 1.01
            for edge in rims {
                value = min(value,edge.firstContact(from:q,half:half))
            }
            return max(0,value - 0.004)
        }
        if owns(original.center), limit(original.center) >= oldScale { return original }
        func site(_ plot: Plot, _ scale: Float) -> Instance {
            Instance(city:plot.index,province:plot.province,anchor:plot.point,center:plot.center,
                     factor:scale,shape:3,detailed:true)
        }
        let before = site(original,oldScale)
        let connected = (roads?.links[original.index] ?? []).filter { roads?.lane($0,site:before) != nil }
        var best = original, score: Float = 0
        // Deterministic, bounded setup pass. Never move the anchor, cross a
        // river or disconnect a previously valid gate to recover a larger lot.
        func consider(_ q: SIMD2<Float>, distance: Float) {
            guard owns(q) else { return }
            let upper = min(oldScale,limit(q),(lot-distance)/5.83)
            guard upper > score else { return }
            let (room,_,edge) = clearance(q)
            guard room + anchorRoom > distance + 0.005 else { return }
            var candidate = original
            candidate.center = q
            candidate.neighbor = lot-distance
            candidate.bank = edge
            candidate.clearance = min(room,upper * 5.83)
            let target = candidate.scaleClass(capital:true,modern:false)
            let scale = min(1,candidate.room/target.radius)
            guard scale > score, scale >= min(oldScale,0.30),
                  candidate.frontage(factor:scale,radius:target.radius) == nil else { return }
            let after = site(candidate,scale)
            guard connected.allSatisfy({ roads?.lane($0,site:after) != nil }) else { return }
            best = candidate
            score = scale
        }
        consider(original.point,distance:0)
        for ring in 1...18 {
            let step = Float(ring) * 0.375
            if score >= oldScale || lot - step <= score * 5.83 { break }
            for axis in 0..<32 {
                let angle = Float(axis) * .pi / 16
                consider(original.point + SIMD2(cos(angle),sin(angle)) * step,distance:step)
                if score >= oldScale { break }
            }
        }
        return best
    }

    // The nearest projection of an offshore seat can be at the very end of
    // its shore. Centre a tight quay on that same shared edge. The real port,
    // water cell, travel endpoint and display-only status must never change.
    private static func coastalSeat(_ original: Plot, shore: Edge, dry: Int, wet: Int,
                                    picker: CellPicker, map: WorldMap,
                                    clearance: (SIMD2<Float>) -> (Float,SIMD2<Float>,Bank?)) -> Plot {
        let size = original.scaleClass(capital:nil,modern:false)
        let factor = min(size.target,original.room / size.radius)
        guard let bank = original.frontage(factor:factor,radius:size.radius), bank.sea, !bank.lake,
              !size.medium, original.displayOnly else { return original }
        let length = hypot(shore.delta.x,shore.delta.y)
        let along = shore.delta / length
        let middle = shore.a + shore.delta * 0.5
        let off = bank.point - middle
        guard abs(off.x*along.y-off.y*along.x) < 0.001,
              abs(off.x*along.x+off.y*along.y) + 1.62*factor > length*0.5 else { return original }
        var n = SIMD2(-along.y,along.x)
        if n.x * bank.outward.x + n.y * bank.outward.y < 0 { n = -n }
        func cell(_ point: SIMD2<Float>) -> Int? { picker.cell(atX:point.x,y:point.y) }
        // A continuous shore may span two edges of one province. Keep
        // such frontage untouched if both ends already stand on home land.
        let tangent = SIMD2(bank.outward.y,-bank.outward.x)
        let overrun = [-1 as Float,1].contains { side in
            let end = bank.point + tangent * (side * factor * 1.62)
            for depth: Float in [0.02,0.56,1.12] {
                let q = end - bank.outward * (depth*factor)
                guard let id = cell(q), map.isLand(id), map.province.indices.contains(id),
                      Int(map.province[id]) == original.province else { return true }
            }
            return false
        }
        guard overrun, cell(middle + n * 0.04) == wet, cell(middle - n * 0.04) == dry else { return original }
        let fit = min(factor,(length*0.5-0.012) / 1.62)
        guard fit >= factor * 0.75 else { return original }
        let radius = max(4.22,2.72*(abs(n.x)+abs(n.y)) + 1.46)
        let depth = radius * fit, center = middle - n * depth
        let offset = center - original.point, old = original.center - original.point
        let free = original.neighbor + hypot(old.x,old.y) - hypot(offset.x,offset.y)
        let (space,_,_) = clearance(center)
        guard cell(center) == dry, free >= depth+1.3*fit, space >= fit*4.22,
              cell(middle + n*min(1.08,depth*0.255)) == wet else { return original }
        for side: Float in [-1,0,1] {
            let end = middle + along * (side * fit * 1.62)
            guard cell(end - n * 0.005) == dry, cell(end - n * (1.12*fit)) == dry,
                  cell(end + n * 0.005) == wet else { return original }
        }
        var candidate = original
        candidate.center = center
        candidate.neighbor = free
        candidate.bank = Bank(point:middle,outward:n,sea:true,distance:depth)
        candidate.clearance = min(depth,space)
        return candidate
    }


    /// The old half-distance budget is centred on the original anchor and capped
    /// even when there is no neighbour nearby. A setback can consume that budget
    /// twice. Check the actual settled plots and measured shore once, without
    /// changing the town, an approach graph endpoint, or the navigation mesh.
    private static func verifiedLanding(_ plot: Plot, slot: Int, plots: [Plot], capital: Bool?,
                                        map: WorldMap, picker: CellPicker, rivers: RiverBankIndex,
                                        roads: SettlementRoads, lakes: Set<Int>,
                                        clearance: (SIMD2<Float>) -> (Float,SIMD2<Float>,Bank?))
        -> (Bank, Float, Float)? {
        typealias P = SIMD2<Float>
        guard !plot.displayOnly, !plot.jointRiverSite, let bank = plot.bank else { return nil }
        let size = plot.scaleClass(capital: capital, modern: true)
        let full = min(size.target, plot.room / size.radius)
        guard full > 0, bank.distance <= full * (size.radius + 3.5),
              plot.frontage(factor: full, radius: size.radius) == nil else { return nil }
        let f = plot.fittedScale(full, medium: size.medium)
        var room: Float = 12.48 - square(plot.center - plot.point).squareRoot()
        for step in [-1, 1] {
            var j = slot + step
            while plots.indices.contains(j) {
                let other = plots[j]
                if abs(other.point.x - plot.point.x) > 26 { break }
                j += step
                if abs(other.point.y - plot.point.y) > 26 { continue }
                let distance = square(other.center - plot.center).squareRoot()
                room = min(room, distance - other.footprint - 0.14)
                if room < bank.distance + 1.95*f { return nil }
            }
        }
        func home(_ p: P) -> Bool {
            guard let cell = picker.cell(atX: p.x, y: p.y), map.isLand(cell),
                  map.province.indices.contains(cell), Int(map.province[cell]) == plot.province else { return false }
            return rivers.nearest(to: p, within: 0) == nil
        }
        guard home(plot.center) else { return nil }
        func fits(_ edge: Bank) -> Bool {
            guard edge.distance + 1.95*f <= room, edge.distance <= full * (size.radius + 3.5) else { return false }
            let n = edge.outward, t = P(n.y, -n.x)
            let width = (edge.sea ? Float(1.62) : 1.38) * f
            for side: Float in [-1, 0, 1] {
                let shore = edge.point + t * (side * width)
                let lip = shore - n * (0.06*f), back = shore - n * (1.45*f)
                guard home(lip), home(back), roads.drySetback(from: lip, to: back) else { return false }
            }
            if edge.sea {
                for offset: Float in [0.04, 0.55*f, 1.11*f] {
                    let tip = edge.point + n * offset
                    guard let cell = picker.cell(atX: tip.x, y: tip.y), !map.isLand(cell),
                          lakes.contains(cell) == edge.lake else { return false }
                }
            } else if rivers.nearest(to: edge.point, within: 0.01) == nil { return false }
            let site = Instance(city: plot.index, province: plot.province, anchor: plot.point,
                                center: plot.center, factor: f, shape: 2, detailed: true,
                                bank: edge, variation: plot.variation, medium: size.medium)
            let walk = site.quayWalk(to: edge)
            let points = [walk.start, walk.near, walk.mid, walk.far, walk.end]
            for (a,b) in zip(points, points.dropFirst()) where a != b {
                let d = b-a, side = P(-d.y,d.x) * (0.16*f/hypot(d.x,d.y))
                for offset in [-side, P.zero, side] {
                    guard home(a+offset), home(b+offset), home((a+b)*0.5+offset),
                          roads.drySetback(from: a+offset, to: b+offset) else { return false }
                }
            }
            let half = P(width, 0.725*f)
            for road in roads.links[plot.index] ?? [] {
                if let lane = roads.approach(road, site: site),
                   lane.overlaps(centre: edge.point - n * half.y, half: half, normal: n) { return false }
            }
            return true
        }
        if fits(bank) { return (bank, size.radius, full) }
        // A corner can be the nearest point but have no room for the apron.
        // Reproject a few probes along this shore, retaining its water type.
        let tangent = P(bank.outward.y, -bank.outward.x)
        for shift: Float in [-0.75, 0.75, -1.5, 1.5, -2.25, 2.25] {
            let probe = bank.point + (tangent * shift - bank.outward * 1.5) * f
            guard home(probe), let edge = clearance(probe).2, edge.sea == bank.sea,
                  square(edge.point-bank.point) <= 9*f*f,
                  edge.outward.x*bank.outward.x + edge.outward.y*bank.outward.y > 0.75 else { continue }
            let distance = square(edge.point - plot.center).squareRoot()
            let moved = Bank(point: edge.point, outward: edge.outward, sea: bank.sea,
                             distance: distance, lake: bank.lake)
            if fits(moved) { return (moved, size.radius, full) }
        }
        return nil
    }

    /// Global recovery for dry coastal, riverside and densely packed cities whose
    /// anchor sits too close to water or a neighboring seat. Searches strictly inside
    /// the home province against actual settled neighbor footprints so shrunk seats
    /// (e.g. Yangtze/Pearl River Delta or crowded custom-world coastlines) regain
    /// full readable scale without ever clipping into water or overlapping neighbors.
    private static func recoverCrampedLot(_ original: Plot, slot: Int, plots: [Plot],
                                          origin: Int?, capital: Bool?,
                                          anchorClearance: Float, anchorNormal: SIMD2<Float>,
                                          lakes: Set<Int>, map: WorldMap, picker: CellPicker,
                                          rivers: RiverBankIndex, roads: SettlementRoads?,
                                          clearance: (SIMD2<Float>) -> (Float, SIMD2<Float>, Bank?)) -> Plot {
        typealias P = SIMD2<Float>
        let size = original.scaleClass(capital: capital, modern: false)
        let targetRoom: Float = size.medium ? 3.40 : 2.32
        guard !original.displayOnly, original.room < targetRoom,
              anchorClearance > 0.01 || original.room > 0.01 || roads != nil else { return original }
        let anchor = original.point
        let mustStayInProvince = origin.map {
            map.province.indices.contains($0) && Int(map.province[$0]) == original.province
        } ?? true

        // Collect actual settled neighbor footprints within 26 units.
        var nearby: [(center: P, reserve: Float)] = []
        var nearestNeighbor: P?
        var nearestDist2: Float = .infinity
        for step in [-1, 1] {
            var j = slot + step
            while plots.indices.contains(j) {
                let other = plots[j]
                if abs(other.point.x - anchor.x) > 26 { break }
                j += step
                guard other.index != original.index, abs(other.point.y - anchor.y) <= 26 else { continue }
                let d2 = square(other.center - anchor)
                if d2 < nearestDist2 {
                    nearestDist2 = d2
                    nearestNeighbor = other.center
                }
                let reserve = max(other.room, other.footprint) + 0.14
                nearby.append((other.center, reserve))
            }
        }

        let links = roads?.links[original.index] ?? []
        let beforeFactor = min(size.target, original.room / size.radius)
        let beforeSite = Instance(city: original.index, province: original.province, anchor: anchor,
                                  center: original.center, factor: beforeFactor, shape: original.localStyle,
                                  detailed: true, bank: original.frontage(factor: beforeFactor, radius: size.radius),
                                  medium: size.medium)
        let served = roads.map { r in links.filter { r.lane($0, site: beforeSite) != nil } } ?? []

        // Build deterministic search directions: away from shore/river, away from closest neighbor, plus 16-way compass.
        var directions: [P] = []
        directions.reserveCapacity(28)
        func addDir(_ v: P) {
            let len = hypot(v.x, v.y)
            guard len > 0.001 else { return }
            directions.append(v / len)
        }
        if hypot(anchorNormal.x, anchorNormal.y) > 0.001 {
            for angle: Float in [0, 0.22, -0.22, 0.52, -0.52, 0.92, -0.92] {
                addDir(anchorNormal * cos(angle) + P(-anchorNormal.y, anchorNormal.x) * sin(angle))
            }
        }
        if let nearestNeighbor {
            let away = anchor - nearestNeighbor
            let len = hypot(away.x, away.y)
            if len > 0.001 {
                let n = away / len
                for angle: Float in [0, 0.32, -0.32, 0.68, -0.68] {
                    addDir(n * cos(angle) + P(-n.y, n.x) * sin(angle))
                }
            }
        }
        for k in 0..<16 {
            let a = Float(k) * .pi / 8
            directions.append(P(cos(a), sin(a)))
        }

        func dryPoint(_ pt: P, requireProvince: Bool) -> Bool {
            guard let c = picker.cell(atX: pt.x, y: pt.y), map.isLand(c) else { return false }
            if rivers.nearest(to: pt, within: 0) != nil { return false }
            if requireProvince {
                guard map.province.indices.contains(c), Int(map.province[c]) == original.province else { return false }
            }
            return true
        }

        var best = original
        var bestRoom = original.room
        var bestHadSea = original.bank?.sea == true && original.bank?.lake != true
        let origSea = bestHadSea

        for step: Float in [0.45, 0.90, 1.45, 2.05, 2.75, 3.50, 4.30, 5.10, 5.55] {
            if bestRoom >= 4.20 { break }
            for dir in directions {
                let q = anchor + dir * step
                guard let cell = picker.cell(atX: q.x, y: q.y), map.isLand(cell) else { continue }
                let inHome = (map.province.indices.contains(cell) && Int(map.province[cell]) == original.province)
                    || (!mustStayInProvince && origin == cell)
                guard inHome else { continue }

                var free: Float = 6.24
                for (otherCenter, otherReserve) in nearby {
                    let d = hypot(q.x - otherCenter.x, q.y - otherCenter.y)
                    free = min(free, d - otherReserve)
                    if free <= bestRoom + 0.04 { break }
                }
                guard free > bestRoom + 0.04 else { continue }

                let (space, _, rawEdge) = clearance(q)
                let candRoom = min(space, free)
                guard candRoom > bestRoom + 0.04 else { continue }

                // Never jump across a river channel or body of water from a dry anchor.
                let clearPath = anchorClearance + space > step + 0.005
                    || rivers.nearest(to: (anchor + q) * 0.5, within: step * 0.5 + 0.001) == nil
                guard clearPath else { continue }
                if anchorClearance > 0.01, let roads, !roads.drySetback(from: anchor, to: q) { continue }

                // Validate sea/lake bank exactly as in Pass 1.
                var validBank = rawEdge
                if let edge = validBank, edge.sea {
                    for offset in [Float(0.04), min(1.08, edge.distance * 0.255)] {
                        let tip = edge.point + edge.outward * offset
                        guard let tc = picker.cell(atX: tip.x, y: tip.y), !map.isLand(tc) else {
                            validBank = nil
                            break
                        }
                        if lakes.contains(tc) { validBank?.lake = true }
                    }
                }

                var candidate = original
                candidate.center = q
                candidate.clearance = space
                candidate.neighbor = free
                candidate.bank = validBank
                let isOpenSea = validBank?.sea == true && validBank?.lake != true
                candidate.reclaimedCoast = original.reclaimedCoast || (origSea && isOpenSea)

                // Verify ground foundations across BOTH historical and modern scales stay 100% dry.
                var foundationsOk = true
                for isModern in [false, true] {
                    let sClass = candidate.scaleClass(capital: capital, modern: isModern)
                    let rawFactor = min(sClass.target, candidate.room / sClass.radius)
                    let frontage = candidate.frontage(factor: rawFactor, radius: sClass.radius)
                    let fitted = candidate.fittedScale(rawFactor, medium: sClass.medium && frontage != nil)
                    let inst = Instance(city: original.index, province: original.province, anchor: anchor,
                                        center: q, factor: fitted, shape: isModern ? 2 : original.localStyle,
                                        detailed: true, bank: frontage, variation: original.variation,
                                        medium: sClass.medium, alternateWard: original.alternateWard)
                    for gx: Float in [-1, 0, 1] {
                        for gy: Float in [-1, 0, 1] {
                            let corner = q + P(gx, gy) * inst.half
                            if !dryPoint(corner, requireProvince: false) {
                                foundationsOk = false
                                break
                            }
                            if mustStayInProvince && original.room >= 1.4 {
                                let inner = q + P(gx, gy) * (inst.half * 0.55)
                                if !dryPoint(inner, requireProvince: true) {
                                    foundationsOk = false
                                    break
                                }
                            }
                        }
                        if !foundationsOk { break }
                    }
                    if !foundationsOk { break }
                    if let bank = frontage {
                        let n = bank.outward, t = P(n.y, -n.x)
                        let quay = inst.factor * bank.quayScale
                        for sx: Float in [-1, 0, 1] {
                            let dock = bank.point + (t * sx - n * 0.2) * quay
                            if !dryPoint(dock, requireProvince: false) || !inst.contains(dock) {
                                foundationsOk = false
                                break
                            }
                        }
                        if !foundationsOk { break }
                        let walk = inst.quayWalk(to: bank)
                        let pts = [walk.start, walk.near, walk.mid, walk.far, walk.end]
                        for (a, b) in zip(pts, pts.dropFirst()) where a != b {
                            for k in 1...4 {
                                let pt = a + (b - a) * (Float(k) / 4)
                                if !dryPoint(pt, requireProvince: false) {
                                    foundationsOk = false
                                    break
                                }
                            }
                            if !foundationsOk { break }
                        }
                        if !foundationsOk { break }
                        if bank.sea {
                            let tip = bank.point + n * (1.05 * inst.factor)
                            guard let tc = picker.cell(atX: tip.x, y: tip.y), !map.isLand(tc), inst.contains(tip) else {
                                foundationsOk = false
                                break
                            }
                        }
                    }
                }
                guard foundationsOk else { continue }

                // Preserve every previously connected road gate.
                if !served.isEmpty, let roads {
                    let sClass = candidate.scaleClass(capital: capital, modern: false)
                    let f = min(sClass.target, candidate.room / sClass.radius)
                    let afterSite = Instance(city: original.index, province: original.province, anchor: anchor,
                                             center: q, factor: f, shape: original.localStyle, detailed: true,
                                             bank: candidate.frontage(factor: f, radius: sClass.radius),
                                             medium: sClass.medium)
                    guard served.allSatisfy({ roads.lane($0, site: afterSite) != nil }) else { continue }
                }

                // Prefer preserving open sea frontage once spacious enough, otherwise take the widest dry lot.
                if bestHadSea && !isOpenSea && bestRoom >= 2.85 && candRoom < bestRoom + 0.80 {
                    continue
                }
                best = candidate
                bestRoom = candRoom
                bestHadSea = isOpenSea
                if bestRoom >= 4.20 { break }
            }
        }
        return best
    }

    let roads: SettlementRoads?
    /// The emblem and name use the same final dry centre as the street model.
    /// The original anchor remains the key for saves, orders and road targets.
    let lakeCenters: [SIMD2<Float>: SIMD2<Float>]
    private let plots: [Plot]           // west to east, built once per city layout
    // CreationStatics selects the first city in world order, even if its
    // model is culled, too close to the shore or superseded by a capital.
    let firstCity: [Int: Int]
    private static func square(_ d: SIMD2<Float>) -> Float { d.x*d.x + d.y*d.y }
    init(_ map: WorldMap, picker existing: CellPicker? = nil, openingStyles: [Int]? = nil) {
        let picker = existing ?? CellPicker(map: map)
        // A legacy or edited map can omit the coast topology. Do not infer
        // dry clearance or index malformed coast edges from local artwork.
        let count = map.cellCount
        let safeRoads = !map.cityRoads.isEmpty && !map.edges.isEmpty && map.edges.allSatisfy {
            ($0.a < 0 || Int($0.a) < count) && ($0.b < 0 || Int($0.b) < count)
        }
        var approaches = safeRoads ? SettlementRoads(map: map, picker: picker, roads: map.cityRoads) : nil
        let cities = map.meta.cities, marks = MapLayers.cityMarks(map)
        let styles = openingStyles ?? Self.openingStyles(map)
        let courts = Set(map.meta.nations.compactMap { nation -> Int? in
            guard cities.indices.contains(nation.capital) else { return nil }
            let province = cities[nation.capital].province
            return styles.indices.contains(province) && styles[province] == 0 ? nation.capital : nil
        })
        // Use the opening population, not a live census that could make a block
        // disappear during a march. Hand-drawn maps may have no economic data.
        var population: [Int: Int] = [:]
        for p in map.meta.economy?.provinces ?? [] where p.population > 0 {
            population[p.province] = p.population
        }
        let counts = population.values.sorted()
        let median = counts.isEmpty ? 0 : counts[counts.count / 2]
        var destinations: [Int: Int] = [:]
        for i in cities.indices where destinations[cities[i].province] == nil {
            destinations[cities[i].province] = i
        }
        firstCity = destinations

        // Some historical travel graphs end at a province centroid which
        // falls just offshore on the display mesh. Only consider seats with
        // a real inbound edge to this exact anchor. Index by the containing
        // water cell once, never search the map while the camera moves.
        let lakes = Set(InlandWater.displayLakeCells(map))
        var offshore: [Int: [Int]] = [:]
        var shores: [Int: [(SIMD2<Float>, SIMD2<Float>)]] = [:]
        var dryLots: [Int: (cell: Int, shore: SIMD2<Float>, gap: Float, wet:Int, side:Edge)] = [:]
        let capitals = Set(map.meta.nations.map(\.capital))
        var seats = Set(courts.map { cities[$0].province })
        var displaced = Set<Int>()
        var rims = [Int:[Edge]]()
        var origins = [Int?](repeating:nil, count:cities.count)
        var order = cities.indices.filter { i in
            let c = cities[i]
            guard map.meta.provinces.indices.contains(c.province), c.x.isFinite, c.y.isFinite,
                  let cell = picker.cell(atX:c.x, y:c.y) else { return false }
            if map.isLand(cell) {
                origins[i] = cell
                if safeRoads, !courts.contains(i), map.province.indices.contains(cell),
                   Int(map.province[cell]) != c.province,
                   approaches?.links[i] != nil {
                    seats.insert(c.province)
                    displaced.insert(i)
                }
                return true
            }
            if safeRoads, destinations[c.province] == i, approaches?.links[i]?.contains(where: {
                $0.province == c.province && $0.end == SIMD2(c.x,c.y)
            }) == true {
                offshore[cell,default:[]].append(i)
            }
            return false
        }
        // Only nearby coasts can constrain a footprint. Never rescan all shore segments while panning.
        let span: Float = 16
        func bucket(_ x: Float) -> Int { Int(floor(x / span)) }
        var bins: [SIMD2<Int>: [Edge]] = [:]
        func add(_ x: Float, _ y: Float, _ x2: Float, _ y2: Float) {
            guard x.isFinite, y.isFinite, x2.isFinite, y2.isFinite,
                  min(x,x2) >= -span, min(y,y2) >= -span, max(x,x2) <= map.width+span, max(y,y2) <= map.height+span else { return }
            let v = SIMD2(x2 - x, y2 - y), s = Self.square(v)
            guard s > 1e-9 else { return }
            let edge = Edge(a: SIMD2(x,y), delta: v, inverse: 1/s)
            for i in bucket(min(x,x2))...bucket(max(x,x2)) {
                for j in bucket(min(y,y2))...bucket(max(y,y2)) {
                    bins[SIMD2(i,j),default: []].append(edge)
                }
            }
        }
        // Classify each cell once, not twice per edge in the coastline pass.
        let land = (0..<count).map { map.isLand($0) }
        // Use the actual land mesh, not province ownership. Unclaimed land is still dry.
        for e in map.edges {
            guard e.a >= 0, e.b >= 0, Int(e.a) < count, Int(e.b) < count else { continue }
            let a = Int(e.a), b = Int(e.b)
            if land[a] == land[b] {
                guard !seats.isEmpty, land[a], map.province.indices.contains(a), map.province.indices.contains(b),
                      map.province[a] != map.province[b] else { continue }
                let left = Int(map.province[a]), right = Int(map.province[b])
                guard seats.contains(left) || seats.contains(right) else { continue }
                let u = SIMD2(e.x1,e.y1), v = SIMD2(e.x2,e.y2)-u, l = Self.square(v)
                guard l.isFinite, l > 1e-9 else { continue }
                let boundary = Edge(a:u,delta:v,inverse:1/l)
                if seats.contains(left) { rims[left,default:[]].append(boundary) }
                if seats.contains(right) { rims[right,default:[]].append(boundary) }
                continue
            }
            add(e.x1,e.y1,e.x2,e.y2)
            if offshore.isEmpty { continue }
            let (wet,dry) = land[Int(e.a)] ? (Int(e.b),Int(e.a)) : (Int(e.a),Int(e.b))
            guard let nearby = offshore[wet], map.province.indices.contains(dry) else { continue }
            let first = SIMD2(e.x1,e.y1), v = SIMD2(e.x2,e.y2) - first
            let length2 = Self.square(v)
            guard length2 > 1e-9 else { continue }
            let side = Edge(a:first, delta:v, inverse:1/length2)
            for i in nearby where cities[i].province == Int(map.province[dry]) {
                shores[i,default:[]].append((first, SIMD2(e.x2,e.y2)))
                let anchor = SIMD2(cities[i].x,cities[i].y)
                let foot = side.closest(anchor), gap = Self.square(foot-anchor).squareRoot()
                // A closed basin can span a whole cell between its logical
                // travel face and the only verified bank. Keep the stricter
                // limit at sea and never jump over a second water cell.
                guard gap > 0.001, gap <= (lakes.contains(wet) ? 3.2 : 1.6) else { continue }
                if let old = dryLots[i], old.gap < gap || (old.gap == gap && old.cell <= dry) { continue }
                dryLots[i] = (dry, foot, gap, wet, side)
            }
        }
        if bins.isEmpty && map.coast.count >= 4 {
            for i in stride(from: 0, through: map.coast.count - 4, by: 4) {
                add(map.coast[i],map.coast[i+1],map.coast[i+2],map.coast[i+3])
            }
        }
        let rivers = RiverBankIndex(map.rivers)
        let relief = SettlementGrade(map)
        func clearance(_ p: SIMD2<Float>) -> (Float,SIMD2<Float>,Bank?) {
            var best = min(8, max(0,min(min(p.x,map.width-p.x),min(p.y,map.height-p.y))))
            var direction = SIMD2<Float>.zero
            var bank: Bank?
            for x in bucket(p.x-8)...bucket(p.x+8) {
                for y in bucket(p.y-8)...bucket(p.y+8) {
                    guard let edges = bins[SIMD2(x,y)] else { continue }
                    for e in edges {
                        let v = p - e.closest(p), d = Self.square(v)
                        if d < best * best {
                            best = d.squareRoot()
                            direction = v / max(0.0001,best)
                            bank = Bank(point: p-v, outward: -direction, sea: true, distance: best)
                        }
                    }
                }
            }
            if let edge = rivers.nearest(to: p, within: best) {
                best = Self.square(p-edge).squareRoot()
                direction = (p-edge) / max(0.0001,best)
                bank = Bank(point: edge, outward: -direction, sea: false, distance: best)
            }
            return (best,direction,bank)
        }
        // A wet cell can span a strait. Two disconnected banks in the
        // same province do not establish which shore the seat belongs on.
        for (i,edges) in shores where edges.count > 1 && dryLots[i] != nil {
            var remaining = edges
            let first = remaining.removeLast()
            var joined: Set<SIMD2<Float>> = [first.0,first.1]
            while let index = remaining.firstIndex(where: { joined.contains($0.0) || joined.contains($0.1) }) {
                let edge = remaining.remove(at:index)
                joined.insert(edge.0)
                joined.insert(edge.1)
            }
            if !remaining.isEmpty { dryLots.removeValue(forKey:i) }
        }
        order.append(contentsOf: dryLots.keys)
        order.sort { cities[$0].x == cities[$1].x ? $0 < $1 : cities[$0].x < cities[$1].x }
        // Local corrections must not flip the alternating ward and quay
        // variants or change the scale of unrelated neighbouring towns.
        var artLots = [Int:Plot]()
        var borderLots = [Int:(origin: Int, room: Float, available: Float)]()
        var anchorClearances = [Int:(room: Float, normal: SIMD2<Float>)]()
        var points = [Plot]()
        points.reserveCapacity(order.count)
        for (row,i) in order.enumerated() {
            let city = cities[i], p = SIMD2(city.x,city.y)
            let (d,normal,initial) = clearance(p)
            anchorClearances[i] = (d, normal)
            let cramped = d > 0.001 && d < 1.85 && initial != nil && dryLots[i] == nil && safeRoads
                && approaches?.links[i]?.contains(where: { $0.province == city.province && $0.end == p }) == true
            // A seat almost on the shoreline has to move inland before it
            // can fit a district. Check its actual neighbours over that reach.
            var nearest2: Float = cramped || courts.contains(i) || displaced.contains(i) ? 26 * 26 : 169
            for sign in [-1,1] {
                var j = row + sign
                while order.indices.contains(j) {
                    let other = cities[order[j]]
                    let dx = other.x - p.x
                    if dx*dx >= nearest2 { break }
                    nearest2 = min(nearest2,Self.square(SIMD2(dx,other.y-p.y)))
                    j += sign
                }
            }
            let available = nearest2.squareRoot() * 0.48
            let neighbor = cramped ? available : min(13*0.48,available)
            var center = p, room = min(d,neighbor), bank = initial
            var reclaimedCoast = false
            func consider(_ inward: SIMD2<Float>, _ step: Float) {
                let inland = p + inward * step
                let (space,_,edge) = clearance(inland)
                let better = min(space,neighbor-step)
                if better > room + 0.01, let cell = picker.cell(atX: inland.x, y: inland.y),
                   map.isLand(cell), map.province.indices.contains(cell),
                   // A legacy dry seat can disagree with a province vote.
                   // In that case stay inside its existing dry polygon.
                   Int(map.province[cell]) == city.province || origins[i] == cell {
                    center = inland
                    room = better
                    bank = edge
                }
            }
            if let lot = dryLots[i] {
                // The bank must be shared with the original wet cell. Only
                // accept a point just inside that same land polygon. Keep the
                // entire model in the available dry radius and neighbour lot.
                let across = (lot.shore - p) / lot.gap
                let reach = min(1.85, (neighbor - lot.gap) * 0.48)
                guard reach > 0.3 else { continue }
                room = 0
                for inset in [reach, reach * 0.6, reach * 0.35] {
                    let q = p + across * (lot.gap + inset)
                    guard picker.cell(atX:q.x,y:q.y) == lot.cell else { continue }
                    consider(across, lot.gap + inset)
                    if room >= 1.5 { break }
                }
                guard room > 0 else { continue }
            } else if d < 5.8, let initial {
                // A river in the old map may run directly through the anchor.
                // In that case choose a dry adjacent plot, never stamp over it.
                let step = min(neighbor * 0.28, min(1.6, 5.8-d))
                if !initial.sea && d <= 0.01 {
                    for k in 0..<8 {
                        let a = Float(k) * .pi / 4
                        consider(SIMD2(cos(a),sin(a)),step)
                    }
                } else if d > 0.01 {
                    consider(normal,initial.sea ? min(d * 0.9,step) : step)
                }
            }
            // Distance to the shore is a clearance, not a maximum safe
            // inward stride. Search only cramped, road-backed seats in
            // their own dry cell. An empty diameter disk excludes river
            // crossings. Overlapping clearances give the same guarantee.
            if cramped, room < 2.85,
               let origin = origins[i],
               map.province.indices.contains(origin), Int(map.province[origin]) == city.province {
                let limit = min(5.6, neighbor * 0.5)
                // Prefer a proven road and the original kind of frontage
                // to a marginally larger plot hidden behind a river bend.
                // Keep >= 78% of the best clear radius and a full district.
                let wantsPier = initial?.sea == true && marks[i] != .city
                var frontage: [(Float,SIMD2<Float>,Bank)] = []
                // Tiny riverside slivers can be narrower than half a unit.
                // Keep one short legal setback before falling back to a dot.
                for fraction: Float in [1, 0.9, 0.68, 0.4, 0.18, 0.12] {
                    let step = limit * fraction
                    let threshold = wantsPier ? min(room, max(2.85,room * 0.78)) : room
                    guard step + d > threshold + 0.01 else { break }
                    for angle: Float in [0, 0.11, -0.11, 0.22, -0.22, 0.52, -0.52] {
                        let dir = normal * cos(angle) + SIMD2(-normal.y, normal.x) * sin(angle)
                        let q = p + dir * step
                        let (space,_,edge) = clearance(q)
                        let capacity = min(space, neighbor - step)
                        let access = wantsPier && edge?.sea == true && capacity >= max(2.85,room * 0.78)
                        let qCell = picker.cell(atX: q.x, y: q.y)
                        let sameProvince = qCell.map { c in
                            c == origin || (map.isLand(c) && map.province.indices.contains(c) && Int(map.province[c]) == city.province)
                        } ?? false
                        guard capacity > room + 0.01 || access,
                              sameProvince,
                              d + space > step + 0.001 ||
                              rivers.nearest(to: (p + q) * 0.5, within: step * 0.5 + 0.001) == nil else { continue }
                        if access, let edge { frontage.append((capacity,q,edge)) }
                        guard capacity > room + 0.01 else { continue }
                        center = q
                        room = capacity
                        bank = edge
                        reclaimedCoast = initial?.sea == true
                        if !wantsPier && room >= min(neighbor-step,step+d) * 0.96 { break }
                    }
                }
                if !frontage.isEmpty, let approaches, let links = approaches.links[i] {
                    // Full road validation includes both shoulders and bridges.
                    // Check at most five of the widest options, once at setup.
                    for (space,q,edge) in frontage.sorted(by: { $0.0 > $1.0 }).prefix(5) {
                        guard space >= room * 0.78 else { break }
                        let n = edge.outward
                        let radius = max(5.92, min(4.79,4.16 * (abs(n.x)+abs(n.y))) + 1.46)
                        let test = Instance(city:i, province:city.province, anchor:p, center:q,
                                            factor:min(1.10,space / radius), shape:2, detailed:true, medium:true)
                        if links.contains(where: { approaches.lane($0, site:test) != nil }) {
                            center = q
                            room = space
                            bank = edge
                            reclaimedCoast = true
                            break
                        }
                    }
                }
            }
            // At a confluence, walking away from the nearest bank can run
            // directly into a second bank. Search the other dry directions
            // once, never during zoom. Keep the original route and province.
            if courts.contains(i), room < 4.1, dryLots[i] == nil, initial?.sea == false,
               let origin = picker.cell(atX:p.x,y:p.y), map.isLand(origin) {
                let original = (center,room,bank)
                let limit = min(3.2, neighbor * 0.55)
                for step in [limit*0.50, limit*0.75, limit*0.90, limit] where neighbor - step > room + 0.01 {
                    for axis in 0..<32 {
                        let theta = Float(axis) * .pi / 16
                        let dir = SIMD2(cos(theta),sin(theta))
                        let q = p + dir * step
                        guard let cell = picker.cell(atX:q.x,y:q.y), map.isLand(cell),
                              map.province.indices.contains(cell), Int(map.province[cell]) == city.province else { continue }
                        // Starting on dry ground, never move through a river
                        // or across a channel to gain building space.
                        let (space,_,edge) = clearance(q)
                        let better = min(space,neighbor-step)
                        guard better > room + 0.01, edge?.sea != true,
                              d + space > step + 0.005 else { continue }
                        center = q
                        room = better
                        bank = edge
                    }
                }
                if center != original.0, let approaches, let links = approaches.links[i] {
                    // A larger hall cannot cost a previously connected gate.
                    // Use the same bank setback as the final instance.
                    func hall(_ q: SIMD2<Float>, _ space: Float, _ shore: Bank?) -> Instance {
                        let lot = Plot(index:i, province:city.province, point:p, center:q,
                                       clearance:space, neighbor:neighbor, isSeat:true, largeSeat:true,
                                       localStyle:0, bank:shore, variation:0, grade:.zero)
                        let radius = lot.scaleClass(capital:true,modern:false).radius
                        return Instance(city:i,province:city.province,anchor:p,center:q,
                                        factor:min(1,space/radius),shape:3,detailed:true)
                    }
                    let before = hall(original.0,original.1,original.2)
                    let after = hall(center,room,bank)
                    if after.factor <= before.factor || links.contains(where: {
                        approaches.lane($0,site:before) != nil && approaches.lane($0,site:after) == nil
                    }) {
                        (center,room,bank) = original
                    }
                }
            }
            let style = styles.indices.contains(city.province) ? styles[city.province] : 1
            let seed = city.id.utf8.reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 }
            let free = neighbor - Self.square(center-p).squareRoot()
            if let edge = bank, edge.sea {
                // A closest point can be a concave vertex shared by several
                // cells. The radial extension must actually enter water.
                for offset in [Float(0.04), min(1.08,edge.distance * 0.255)] {
                    let tip = edge.point + edge.outward * offset
                    guard let cell = picker.cell(atX: tip.x, y: tip.y), !map.isLand(cell) else {
                        bank = nil
                        break
                    }
                    if lakes.contains(cell) { bank?.lake = true }
                }
            }
            if bank?.lake == true { reclaimedCoast = false }
            let large = population[city.province].map { $0 >= median } ?? (room >= 3.3)
            var plot = Plot(index:i,province:city.province,point:p,center:center,clearance:room,neighbor:free,
                            isSeat:marks[i] != .city,largeSeat:marks[i] != .city && large,
                            localStyle:style,bank:bank,variation:seed,grade:.zero,
                            displayOnly:dryLots[i] != nil,reclaimedCoast:reclaimedCoast)
            let artLot = plot
            if let lot = dryLots[i] {
                plot = Self.coastalSeat(plot,shore:lot.side,dry:lot.cell,wet:lot.wet,picker:picker,map:map,clearance:clearance)
            } else if courts.contains(i), let rim = rims[city.province] {
                plot = Self.inlandCourt(plot,rims:rim,picker:picker,map:map,
                                        roads:approaches,anchorRoom:d,lot:available,clearance:clearance)
            } else if displaced.contains(i), let origin = origins[i], !plot.reclaimedCoast {
                borderLots[points.count] = (origin,d,available)
            }
            if plot.center != artLot.center || plot.clearance != artLot.clearance {
                artLots[i] = artLot
            }
            points.append(plot)
        }
        // Break up repetitions once in world space. A camera pan, change of
        // government or second level of detail must never reshuffle these lots.
        // Only compare candidate wards with wards and landings with landings.
        var lastWard: [Int: Int] = [:]
        var lastQuay: [Bool: Int] = [:]
        for i in points.indices {
            let p = artLots[points[i].index] ?? points[i]
            let (_, wide, target, radius) = p.scaleClass(capital: nil, modern: false)
            points[i].alternateWard = p.variation & 0x100 != 0
            if wide {
                if let j = lastWard[p.localStyle] { points[i].alternateWard = !points[j].alternateWard }
                lastWard[p.localStyle] = i
            }
            points[i].alternateQuay = p.variation & 0x200 != 0
            if let edge = p.frontage(factor: min(target,p.room/radius), radius: radius), !edge.lake {
                if let j = lastQuay[edge.sea] { points[i].alternateQuay = !points[j].alternateQuay }
                lastQuay[edge.sea] = i
            }
        }
        // Cap only the neighbouring town footprint in a confined valley.
        // Use a static catchment, independent of viewport and pan direction.
        for (k, court) in points.enumerated() where courts.contains(court.index) && !court.displayOnly {
            let lot = artLots[court.index] ?? court
            let section = lot.scaleClass(capital:true,modern:false)
            let size = min(1, lot.room / section.radius)
            guard size < 0.88 else { continue }
            for direction in [-1,1] {
                var j = k + direction
                while points.indices.contains(j) {
                    let slot = j, other = points[j]
                    let delta = other.point - court.point
                    if abs(delta.x) > 16 { break }
                    j += direction
                    guard !other.displayOnly, other.localStyle == court.localStyle,
                          Self.square(delta) < 256, !courts.contains(other.index) else { continue }
                    let fade = min(1,max(0,(Self.square(delta).squareRoot()-12)/4))
                    let radius = max(1.23,size*3.28) + fade*3.2
                    if radius < (other.adjacentPalace?.radius ?? .infinity) {
                        points[slot].adjacentPalace = (court.index,radius)
                    }
                }
            }
        }
        // Only now are the compact valley limits known. Keep the original
        // lot order and neighbouring art choices, even when a row is removed.
        for slot in points.indices {
            var plot = points[slot]
            let i = plot.index
            if let pending = borderLots[slot], let rim = rims[plot.province], let approaches {
                plot = Self.homeDistrict(plot,rims:rim,origin:pending.origin,capital:capitals.contains(i) ? false : nil,
                                         picker:picker,map:map,
                                         roads:approaches,anchorRoom:pending.room,
                                         available:pending.available,clearance:clearance)
                if !capitals.contains(i), plot.bank?.sea == false {
                    plot = Self.riverDistrict(plot,rims:rim,available:pending.available,map:map,picker:picker,
                                              roads:approaches,river:rivers,clearance:clearance)
                }
            }
            points[slot] = plot
        }
        // Pass 2: Global spacious recovery for any coastal, riverside or densely
        // packed dry city that remained shrunk after Pass 1. Uses settled neighbor
        // footprints so coastal deltas and dense clusters expand without overlap.
        for slot in points.indices {
            let plot = points[slot]
            let i = plot.index
            guard !plot.displayOnly, !courts.contains(i), borderLots[slot] == nil || plot.room < 1.20 else { continue }
            let cap: Bool? = capitals.contains(i) ? false : nil
            let anchorInfo = anchorClearances[i] ?? (plot.clearance, .zero)
            let recovered = Self.recoverCrampedLot(
                plot, slot: slot, plots: points, origin: origins[i], capital: cap,
                anchorClearance: anchorInfo.room, anchorNormal: anchorInfo.normal,
                lakes: lakes, map: map, picker: picker, rivers: rivers,
                roads: approaches, clearance: clearance
            )
            if recovered.center != plot.center || recovered.clearance != plot.clearance {
                points[slot] = recovered
            }
        }
        // All standard lots and quays are now settled. A residual foreign
        // anchor can use the clear side of its lot, once at world setup.
        var displayCenters = [SIMD2<Float>: SIMD2<Float>]()
        for slot in points.indices {
            var plot = points[slot]
            let i = plot.index
            if (borderLots[slot] != nil || courts.contains(i)), plot.center == plot.point,
               let cell = origins[i], map.province.indices.contains(cell), Int(map.province[cell]) != plot.province,
               let rim = rims[plot.province], let approaches {
                plot = Self.compactInland(plot,rims:rim,slot:slot,plots:points,
                                          capital:capitals.contains(i) ? courts.contains(i) : nil,
                                          picker:picker,map:map,roads:approaches,clearance:clearance)
            }
            // Publish only after the inland, shoreline and compact choices
            // have finished. Never invent a point for an emblem-only seat.
            if plot.center != plot.point && plot.room > 0 {
                displayCenters[plot.point] = plot.center
            }
            plot.grade = relief.slope(at:plot.center)
            if let approaches, plot.bank?.sea == false, !capitals.contains(i), !plot.jointRiverSite {
                plot.riverLanding = Self.localLanding(plot,map:map,picker:picker,river:rivers,roads:approaches)
            }
            if map.meta.regionalMapRegion != nil, let approaches {
                plot.verifiedLanding = Self.verifiedLanding(plot, slot: slot, plots: points,
                    capital: capitals.contains(i) ? false : nil, map: map, picker: picker,
                    rivers: rivers, roads: approaches, lakes: lakes, clearance: clearance)
            }
            if let approaches, !plot.displayOnly, approaches.links[i] != nil {
                let size = plot.scaleClass(capital:capitals.contains(i) ? false : nil, modern:false)
                let factor = min(size.target,plot.room/size.radius)
                if plot.frontage(factor:factor,radius:size.radius) == nil {
                    let site = Instance(city:i,province:plot.province,anchor:plot.point,center:plot.center,
                                        factor:factor,shape:plot.localStyle,detailed:true,variation:plot.variation,
                                        grade:plot.grade,medium:size.medium)
                    plot.mainStreet = approaches.mainStreet(at:site)
                }
            }
            points[slot] = plot
        }
        lakeCenters = displayCenters
        plots = points
        approaches?.reserveTowns(points.map { ($0.index,$0.center,$0.footprint) })
        roads = approaches
    }


    /// Conservative bounds at full zoom, including a possible capital or
    /// change of era. Ground details use the same corrected sites as the
    /// visible neighbourhoods, without instantiating a camera or any meshes.
    func forEachTownFootprint(_ visit: (_ city: Int, _ center: SIMD2<Float>, _ radius: Float) -> Void) {
        for plot in plots { visit(plot.index,plot.center,plot.footprint) }
    }

    /// A genuine historical seafront. The renderer separately confirms that
    /// the requested hoist was actually drawn before taking the picture.
    func tourHoist() -> SIMD2<Float>? {
        var result: SIMD2<Float>?
        var best: Float = 0
        for plot in plots where plot.alternateQuay && !plot.displayOnly {
            let (_,_,target,radius) = plot.scaleClass(capital:nil,modern:false)
            let factor = min(target,plot.room/radius)
            if factor > best, factor*34 >= target*18,
               let bank = plot.frontage(factor:factor,radius:radius), bank.sea, !bank.lake {
                result = bank.point
                best = factor
            }
        }
        return result
    }

    // Screenshot tour only. Select real non-capitals with room for a full-size town.
    // The shore sample needs a measured shift and a coast visible at the target zoom.
    func tourSites(excluding capitals: Set<Int>) -> (town: Int?, shore: Int?, river: Int?, medium: Int?) {
        var town: Int?, shore: Int?, river: Int?, medium: Int?
        var best: Float = 0, bestRiver: Float = 0
        for plot in plots where !capitals.contains(plot.index) {
            let displacement = Self.square(plot.center - plot.point)
            let (_,wide,target,radius) = plot.scaleClass(capital: nil, modern: false)
            let factor = min(target, plot.room / radius)
            guard factor * 34 >= target * 18 else { continue }
            if let bank = plot.frontage(factor: factor, radius: radius) {
                if bank.sea && !bank.lake && (shore == nil || displacement > best) { best = displacement; shore = plot.index }
                if !bank.sea && factor > bestRiver { bestRiver = factor; river = plot.index }
            } else if displacement == 0 && factor == target {
                if wide && medium == nil { medium = plot.index }
                if !wide && town == nil { town = plot.index }
            }
        }
        return (town, shore, river, medium)
    }

    /// Prefer an actual pair with enough room for both silhouettes. Only used
    /// by the screenshot tour and the pan regression, never by live scrolling.
    func tourPair() -> (Int, Int)? {
        var pair: (Int, Int)?
        var best: Float = 0
        for (i, a) in plots.enumerated() where a.room >= 1.5 {
            for b in plots[(i+1)...] {
                if b.point.x - a.point.x > 18 { break }
                let distance = Self.square(a.point - b.point)
                guard distance >= 49, distance <= 324, b.room >= 1.5 else { continue }
                let score = min(a.room,b.room) + (a.localStyle == b.localStyle ? 0 : 0.5)
                if score > best { best = score; pair = (a.index,b.index) }
            }
        }
        return pair
    }

    func visible(camera: MapCamera, viewport: (width: Double, height: Double), modern: Bool,
                 capitals: [Int: Bool], previous: [Instance]) -> [Instance] {
        guard camera.pitch > 0.02, camera.scale > 8, viewport.width > 0, viewport.height > 0 else { return [] }
        let e = camera.halfExtents(width: viewport.width, height: viewport.height)
        // A widened shore lot may move up to 5.6 units from its anchor.
        // The whole lot, including its pier, stays within 26 * 0.48.
        let lower = Float(camera.centerX - e.x) - 13, upper = Float(camera.centerX + e.x) + 13
        var lo = 0, hi = plots.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if plots[mid].point.x < lower { lo = mid + 1 } else { hi = mid }
        }
        var result: [Instance] = []
        let scale = Float(camera.scale)
        let t = min(1, (scale-8)/5)
        let growth = 0.26 + 0.74*t*t*(3-2*t)
        let old = Set(previous.lazy.filter { $0.detailed }.map { $0.city })
        // At most 64 visible models; keep the old emblem for any below the screen-space budget.
        // Dry plots were already clipped to < half the nearest anchor distance.
        // Tilt foreshortens the gap between them, not their ground separation.
        var candidates: [(rank: Int, item: Instance)] = []
        for plot in plots[lo...] {
            if plot.point.x > upper { break }
            if abs(Double(plot.point.y) - camera.centerY) > e.y + 13 { continue }
            let capital = capitals[plot.index]
            let (palace,medium,target,radius) = plot.scaleClass(capital: capital, modern: modern)
            var ceiling = target
            if capital == nil, !modern, let court = plot.adjacentPalace, capitals[court.city] == true {
                ceiling = min(target, court.radius / (medium ? 4.16 : 2.96))
            }
            let factor = min(ceiling * growth,plot.room/radius)
            if factor*scale < (palace ? 0.82 : 1.9) { continue }
            let center = plot.center
            let p = camera.toScreen(x: Double(center.x),y: Double(center.y),viewport: viewport)
            let waterfront = plot.frontage(factor: factor, radius: radius)
            let reach = waterfront.map { $0.distance + 1.3 * factor * $0.quayScale } ?? 0
            let extent = Double(max(factor*radius, reach)*scale)
            if p.x < -extent || p.y < -extent || p.x > viewport.width+extent || p.y > viewport.height+extent { continue }
            // Above the growth band both checks use exactly the same lot.
            let full = min(ceiling,plot.room/radius)
            let frontage = full == factor ? waterfront : plot.frontage(factor: full, radius: radius)
            let facing = frontage?.outward
            // The same plot must keep its LOD across a change of era,
            // including while the camera is inside the hysteresis band.
            let detailRoom: Float = capital == true ? 3.20 : radius * target
            let detailScale = scale * min(growth, plot.room / detailRoom)
            let high = detailScale >= (old.contains(plot.index) ? 16.5 : 18)
            // Preserve the lot, area rank, quay selection and LOD hysteresis.
            // Only reduce the displayed assembly if its outer corner would
            // reach the back of the landing. Both meshes share this scale.
            let fitted = plot.fittedScale(factor,medium:medium && (facing != nil || waterfront != nil))
            let instance = Instance(city: plot.index,province: plot.province,
                                    anchor: plot.point,center: center,factor: fitted,
                                    shape: palace ? 3 : (modern ? 2 : plot.localStyle),detailed: high,
                                    bank: waterfront,variation: plot.variation,grade: plot.grade,medium: medium,
                                    alternateWard: plot.alternateWard,alternateQuay: plot.alternateQuay,
                                    frontageDirection: facing, frontageKind: frontage?.shore, displayOnly: plot.displayOnly,
                                    mainStreet: plot.mainStreet)
            let rank = palace ? 0 : (capital != nil ? 1 : (plot.isSeat ? 2 : 3))
            candidates.append((rank,instance))
        }
        if candidates.isEmpty { return [] }
        if candidates.count == 1 { return [candidates[0].item] }
        candidates.sort { a,b in
            if a.0 != b.0 { return a.0 < b.0 }
            return a.1.city < b.1.city
        }
        var palaces = 0
        for (rank,instance) in candidates {
            guard result.count < 64 else { break }
            if rank == 0 && palaces >= 4 { continue }
            if rank == 0 { palaces += 1 }
            result.append(instance)
        }
        return result
    }
}

/// Keep the label priority order from setCities. A full view uses the original order directly.
/// A small viewport only sorts the indices of the intersecting buckets, never the entire map.
struct CityViewport {
    private let grid: UniformGrid2D?
    private let order: [Int]
    private let area: Double
    init(points: [(Double,Double)], width: Double, height: Double) {
        area = width * height
        order = Array(points.indices)
        grid = points.count >= 384 && width > 0 && height > 0
            ? UniformGrid2D(points: points, minX: 0, minY: 0, maxX: width, maxY: height) : nil
    }

    func candidates(x: Float, y: Float, halfWidth: Float, halfHeight: Float) -> [Int] {
        guard let grid, Double(halfWidth) * Double(halfHeight) * 4 < area * 0.075 else { return order }
        var result: [Int] = []
        result.reserveCapacity(96)
        // Leave an allowance for Float rounding. The renderer still performs its exact bounds test.
        grid.forEachInBox(minX: Double(x-halfWidth)-0.01, minY: Double(y-halfHeight)-0.01,
                          maxX: Double(x+halfWidth)+0.01, maxY: Double(y+halfHeight)+0.01) { result.append($0) }
        result.sort()
        return result
    }
}
