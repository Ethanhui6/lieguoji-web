import Foundation
import LieguojiCore

/// Side streets extend the existing four land approaches. A riverside facade
/// never creates a usable dock, and no visual choice changes a simulation ID.
enum SettlementArchitecture {
    enum Model: Int, CaseIterable, Sendable {
        case bund, victoria, republican, arcade, hillStation
        case shikumen, hillside, eastGuild, granaries, wares, craftKilns
        case kura, hanok, delta, souk, basilica, timber, pasture, stepwell
        case andes, terraces, highland, canals, guildhall
        case steam, freight, textile, exchange, turbine, marina
        case walledMarket, courtyardBlocks
        case hillFort, riverFair, promenade
        case courtLane, marketLane, modernMews
        case passMarket, merchantYard
        case coastalDepot, riverArcade
        case capitalWestern, capitalIslamic, capitalClassical
        case capitalJapanese, capitalKorean, capitalIndian, capitalSoutheastAsia
        case capitalNordic, capitalSlavic, capitalSteppe, capitalTibetan, capitalInca, capitalAztec

        var id: Int { SettlementArt.count + rawValue }
        var capital: Bool {
            rawValue >= Self.capitalWestern.rawValue
        }
        var localTown: Bool {
            (Self.hillFort.rawValue...Self.modernMews.rawValue).contains(rawValue)
                || self == .coastalDepot || self == .riverArcade
        }
        var core: Bool { rawValue <= Self.hillStation.rawValue || rawValue >= Self.hillFort.rawValue }
        /// Catalog captions describe the authored scene, not construction
        /// records, historical landmark claims or a new production bonus.
        var caption: String {
            switch self {
            case .bund: return "滨水都会 · 外滩钟楼、穹顶商馆、里弄与厂房"
            case .victoria: return "港湾商埠 · 坡地骑楼、红砖钟塔与花岗岩柱廊"
            case .republican: return "近代省城 · 青瓦公署、翼楼与照壁"
            case .arcade: return "南方商埠 · 跨街拱廊与窄面排屋"
            case .hillStation: return "近代山城 · 台阶住宅与观景回廊"
            case .shikumen: return "近代里弄 · 石库门支弄与纱厂天窗"
            case .hillside: return "港湾坡街 · 半山梯街与通风长廊"
            case .eastGuild: return "江南 · 沿街会馆与折廊"
            case .granaries: return "中原 · 高台仓廒、通风脊与晒场"
            case .wares: return "江岸 · 层架货栈与茶棚"
            case .craftKilns: return "东亚 · 窑场和露天作坊"
            case .kura: return "城下町 · 白壁土藏与防火山墙"
            case .hanok: return "半岛 · 曲尺院与架空木厅"
            case .delta: return "河网 · 高脚米仓与晒台"
            case .souk: return "绿洲 · 穹顶市集与风塔"
            case .basilica: return "地中海 · 石柱交易厅与连拱廊"
            case .timber: return "北境 · 陡顶长屋与木材堆场"
            case .pasture: return "草原 · 毡帐、围栏与驿亭"
            case .stepwell: return "南亚 · 阶井广场与穹亭"
            case .andes: return "山地 · 斜墙粮库与梯田"
            case .terraces: return "高原 · 叠层集市与露台"
            case .highland: return "雪域 · 收分碉楼与石砌偏院"
            case .canals: return "低地 · 风磨与阶梯山墙"
            case .guildhall: return "西欧 · 钟楼行会与街心摊档"
            case .steam: return "蒸汽时代 · 券拱站棚与水塔"
            case .freight: return "近代滨水 · 吊货楼与连排货仓"
            case .textile: return "近代工业 · 锯齿厂房与砖烟道"
            case .exchange: return "近代都会 · 退台商厦与电报楼"
            case .turbine: return "现代 · 机房、冷却构架与管廊"
            case .marina: return "现代滨水 · 弧面客运厅与遮阳廊"
            case .walledMarket: return "古代通衢 · 夯土外垣、角楼与沿街铺舍"
            case .courtyardBlocks: return "近现代内陆 · 沿街商铺与退院住宅"
            case .hillFort: return "山地小城 · 石台阶、短垣与坡顶望楼"
            case .riverFair: return "滨水小城 · 夹街铺面、木廊与棚市"
            case .promenade: return "近现代河埠 · 骑楼、临街阳台与滨水小广场"
            case .courtLane: return "东亚小城 · 短垣、双厢院与树下小径"
            case .marketLane: return "东亚小城 · 错落铺舍、横巷与井亭"
            case .modernMews: return "近现代小城 · 连排砖楼、里巷与转角阳台"
            case .passMarket: return "近代山城 · 石阶、坡顶客栈与低街铺面"
            case .merchantYard: return "近代商镇 · 穿院货栈、横巷与沿街商行"
            case .coastalDepot: return "古代海城 · 高台仓院、石阶与临港货巷"
            case .riverArcade: return "古代河镇 · 沿岸廊市、进深窄院与过街小巷"
            case .capitalWestern: return "西欧王都 · 双塔哥特大教堂、护城堡垒与钟楼市集"
            case .capitalIslamic: return "绿洲圣都 · 琉璃穹顶清真寺、四塔宣礼与拱廊巴扎"
            case .capitalClassical: return "古典名都 · 大理石列柱神庙、斗兽场与高架引水渠"
            case .capitalJapanese: return "东瀛城下町 · 石垣五重天守阁、护城濠池与金阁樱庭"
            case .capitalKorean: return "汉阳王都 · 双层月台勤政殿、光化门楼与庆会水阁"
            case .capitalIndian: return "天竺圣都 · 砂岩锡卡拉神庙、阶井水池与大理石穹亭"
            case .capitalSoutheastAsia: return "南洋水都 · 吴哥五塔莲花佛殿、护城圣池与金塔藏经阁"
            case .capitalNordic: return "北境厅堡 · 维京龙头木石大殿、圆塔木栅与鎏金教堂"
            case .capitalSlavic: return "罗斯圣都 · 红砖克里姆林燕尾城垣、彩绘洋葱顶大教堂与钟楼商廊"
            case .capitalSteppe: return "草原汗庭 · 八角御台黄金大帐、苏鲁锭旗阵与仪仗毡帐"
            case .capitalTibetan: return "雪域日光城 · 阶梯白台布达拉红宫、金顶佛殿与白塔群"
            case .capitalInca: return "安第斯太阳都 · 巨石梯田太阳神庙、圆形梯井与石渠"
            case .capitalAztec: return "湖心圣都 · 双庙大神庙金字塔、球场与湖上浮园"
            }
        }
    }

    static let count = SettlementArt.count + Model.allCases.count
    struct Plan: Equatable, Sendable {
        let centre: Int?
        let ward: Int?
        init(_ centre: Model? = nil, _ ward: Model? = nil) {
            self.centre = centre?.id
            self.ward = ward?.id
        }
    }

    enum Place: Sendable {
        case ordinary, shanghai, hongKong, nanjing, canton
        init(_ name: String) {
            switch name {
            case "上海", "上海市": self = .shanghai
            case "香港", "香港島", "香港岛": self = .hongKong
            case "南京", "南京市": self = .nanjing
            case "广州", "廣州", "广州市": self = .canton
            default: self = .ordinary
            }
        }
    }
    struct Site: Sendable {
        let style: Int
        let place: Place
        let upland: Bool
        let junction: Bool
        let populated: Bool
        let reserves: Bool
        var pattern: Int = 0
        var slavic: Bool = false
    }
    struct Index: Sendable {
        var sites = [Site]()
        init() {}

        /// Build once with the static road layout. Do not rescan economic
        /// records on a frame, or redraw a different roof when a town changes flag.
        init(map: WorldMap, styles: [Int]) {
            var roads = [Int](repeating: 0, count: map.meta.cities.count)
            for road in map.cityRoads where roads.indices.contains(road.city) { roads[road.city] += 1 }
            let census = map.meta.economy?.provinces ?? []
            var byProvince = [Int: EconomyStart.Province]()
            for entry in census where entry.population > 0 { byProvince[entry.province] = entry }
            let people = byProvince.values.map(\.population).sorted()
            let grain = byProvince.values.map(\.grain).filter { $0 > 0 }.sorted()
            let urban = people.isEmpty ? Int.max : people[people.count * 2 / 3]
            let reserve = grain.isEmpty ? Int.max : grain[grain.count * 3 / 4]
            // One prior town per square and style. Nine bounded lookups at
            // map load keep adjacent streets varied without a per-frame scan.
            var nearby = [SIMD3<Int>: Int]()
            sites.reserveCapacity(map.meta.cities.count)
            for (i, city) in map.meta.cities.enumerated() {
                let p = city.province, trade = byProvince[p]
                let terrain = map.meta.provinces.indices.contains(p) ? map.meta.provinces[p].terrain : ""
                let mountain = terrain == "mountain" || terrain == "highland" || terrain == "hills"
                let style = styles.indices.contains(p) ? styles[p] : 1
                let culture: String = {
                    guard map.meta.provinces.indices.contains(p) else { return "" }
                    let nid = map.meta.provinces[p].nation
                    guard map.meta.nations.indices.contains(nid) else { return "" }
                    return map.meta.nations[nid].culture.lowercased()
                }()
                let isSlavic = culture == "slavic" || culture == "russian" || culture == "polish"
                let seed = city.id.utf8.reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 }
                var pattern = Int((seed >> 12) % 3)
                if !mountain, abs(city.x) < 1e7, abs(city.y) < 1e7 {
                    let x = Int(floor(city.x / 24)), y = Int(floor(city.y / 24))
                    var closest: Float = 24 * 24, previous = -1
                    for a in (x-1)...(x+1) {
                        for b in (y-1)...(y+1) {
                            guard let j = nearby[SIMD3(a,b,style)] else { continue }
                            let other = map.meta.cities[j], dx = other.x-city.x, dy = other.y-city.y
                            let distance = dx*dx + dy*dy
                            if distance < closest { closest = distance; previous = sites[j].pattern }
                        }
                    }
                    if previous == pattern { pattern = (pattern + 1) % 3 }
                    nearby[SIMD3(x,y,style)] = i
                }
                sites.append(Site(style: style,
                                  place: Place(city.name), upland: mountain, junction: roads[i] >= 3,
                                  populated: (trade?.population ?? 0) >= urban,
                                  reserves: (trade?.grain ?? 0) >= reserve, pattern: pattern,
                                  slavic: isSlavic))
            }
        }

        func plan(city: Int, era: String, modern: Bool, capital: Bool, waterfront: Bool, alternate: Bool,
                  small: Bool = false, grade: SIMD2<Float> = .zero, mainStreet: SIMD2<Float>? = nil,
                  shore: SettlementLayout.Shore? = nil) -> Plan {
            guard sites.indices.contains(city) else { return Plan() }
            let site = sites[city]
            if capital {
                guard !modern else { return Plan() }
                if site.slavic { return Plan(.capitalSlavic) }
                switch site.style {
                case 1, 14: return Plan(.capitalWestern)
                case 4: return Plan(.capitalJapanese)
                case 5: return Plan(.capitalIslamic)
                case 6: return Plan(.capitalClassical)
                case 7: return Plan(.capitalNordic)
                case 8: return Plan(.capitalSteppe)
                case 9: return Plan(.capitalIndian)
                case 10: return Plan(.capitalInca)
                case 11: return Plan(.capitalAztec)
                case 12: return Plan(.capitalTibetan)
                case 13: return Plan(.capitalSoutheastAsia)
                case 15: return Plan(.capitalKorean)
                default: return Plan()
                }
            }
            let trading = site.populated || site.junction
            if modern {
                if era == "ww2" {
                    switch site.place {
                    case .shanghai: return Plan(.bund, .shikumen)
                    case .hongKong: return Plan(.victoria, .hillside)
                    case .nanjing: return Plan(.republican, .exchange)
                    case .canton: return Plan(.arcade, .freight)
                    case .ordinary: break
                    }
                }
                if small && !waterfront && !site.upland && alternate && site.pattern != 0 {
                    return Plan(.modernMews)
                }
                let promenade = waterfront && !site.upland && !alternate && !site.populated
                if era == "modern" || era == "coldwar" {
                    if waterfront {
                        if promenade { return Plan(.promenade, .marina) }
                        if trading {
                            if site.upland { return Plan(.victoria, .hillside) }
                            if alternate && site.pattern != 1 { return Plan(.victoria, .marina) }
                            return Plan(.bund, [0, 4, 13, 15].contains(site.style) ? .shikumen : .marina)
                        }
                        if site.upland { return Plan(.victoria, .marina) }
                        return Plan(nil, .marina)
                    }
                    let inlandCore: Model? = ((site.populated || (!alternate && site.junction)) && !site.upland && site.pattern == 0)
                        ? .republican : nil
                    return Plan(inlandCore, site.junction ? .turbine : .courtyardBlocks)
                }
                if promenade { return Plan(.promenade, .freight) }
                var core: Model? = site.upland ? .hillStation : nil
                if waterfront {
                    if trading {
                        if site.upland { return Plan(.victoria, .hillside) }
                        if alternate && site.pattern != 1 { return Plan(.victoria, .freight) }
                        return Plan(.bund, [0, 4, 13, 15].contains(site.style) ? .shikumen : .freight)
                    }
                    if !site.upland && alternate && [0, 4, 6, 9, 13, 15].contains(site.style) {
                        core = .arcade
                    }
                    return Plan(core, .freight)
                }
                // Local +Y is the verified entrance after the quarter-turn.
                // Only put rising terraces behind a lower approach. A level
                // trading town has room for a through yard and loading bay.
                if !small, trading, let front = mainStreet, era == "ww1" || era == "ww2" {
                    let approach = front.x*grade.x + front.y*grade.y
                    if site.upland && approach < -0.007 {
                        core = .passMarket
                    } else if grade.x*grade.x + grade.y*grade.y < 0.014*0.014,
                              site.populated || site.reserves || site.pattern != 0 {
                        core = .merchantYard
                    }
                }
                // Global major inland industrial/modern cities reuse the sculpted republican hall
                // across ALL civilizations and custom worlds when not using a mountain/yard core.
                if core == nil && (site.populated || (!alternate && site.junction)) && !site.upland && site.pattern == 0 {
                    core = .republican
                }
                if (era == "ww1" && site.junction)
                    || (era == "ww2" && site.junction && !site.upland && !alternate && site.pattern == 1) {
                    return Plan(core, .steam)
                }
                if site.upland || (site.populated && !site.junction) { return Plan(core, .courtyardBlocks) }
                if trading { return Plan(core, alternate ? .textile : .exchange) }
                return Plan(core, site.reserves ? .granaries : .courtyardBlocks)
            }
            // Global pre-modern mountain fortresses and coastal beacon depots work
            // across ALL civilizations and custom worlds (never locked to one style).
            if small && waterfront && shore == .sea {
                let steep = grade.x*grade.x + grade.y*grade.y >= 0.024*0.024
                if steep || site.reserves || (trading && alternate) {
                    if site.style == 0 { return Plan(.coastalDepot, .wares) }
                    return Plan(.coastalDepot)
                }
            }
            let globalHillFort: Model? = (!waterfront && site.upland && !site.populated) ? .hillFort : nil
            switch site.style {
            case 0:
                // Use the same full-size frontage as the street orientation,
                // even while the landing is too small to draw. Lakes have
                // their own bank and never qualify as open-coast depots.
                if small && waterfront {
                    if shore == .river && (site.populated || site.pattern == 1 || (site.pattern == 2 && site.junction && alternate)) {
                        return Plan(.riverArcade, .wares)
                    }
                }
                if waterfront { return Plan(alternate && site.junction ? nil : .riverFair, .wares) }
                if small && !site.upland && site.pattern != 0 {
                    return Plan(site.pattern == 1 ? .courtLane : .marketLane)
                }
                if site.reserves { return Plan(nil, .granaries) }
                if site.junction && !alternate { return Plan(globalHillFort, .walledMarket) }
                if trading && alternate { return Plan(globalHillFort, .eastGuild) }
                return Plan(globalHillFort, site.upland ? .craftKilns : nil)
            case 4: return Plan(globalHillFort, trading && alternate ? .eastGuild : .kura)
            case 5: return Plan(globalHillFort, .souk)
            case 6: return Plan(globalHillFort, .basilica)
            case 7: return Plan(globalHillFort, trading && alternate ? .guildhall : .timber)
            case 8: return Plan(globalHillFort, .pasture)
            case 9: return Plan(globalHillFort, .stepwell)
            case 10: return Plan(globalHillFort, .andes)
            case 11: return Plan(globalHillFort, .terraces)
            case 12: return Plan(globalHillFort, .highland)
            case 13: return Plan(globalHillFort, trading && alternate ? .eastGuild : .delta)
            case 14: return Plan(globalHillFort, trading && alternate ? .guildhall : .canals)
            case 15: return Plan(globalHillFort, trading && alternate ? .eastGuild : (site.pattern == 1 ? .kura : .hanok))
            default: return Plan(globalHillFort, trading ? .guildhall : nil)
            }
        }
    }

    /// Shared by all four sides. Its local +Y faces the verified road.
    static func marketGate() -> [PalaceMesh.Vertex] {
        let kit = CityMasonry(true)
        kit.marketGate()
        return kit.vertices
    }

    /// Reports all replaceable triangle-list spans for a supported close-up.
    /// Single-span meshes route directly through `marking:`; multi-span meshes (e.g. Imperial
    /// Capital South Gate + Main Hall) emit multiple sorted non-overlapping `StudyReplacement` entries.
    static func meshParts(_ id: Int, detail: Bool, marking: ((StudyReplacement) -> Void)? = nil) -> [PalaceMesh.Vertex] {
        if id == 3 {
            var spans = [StudyReplacement]()
            let original = PalaceMesh.make(
                detail: detail,
                markingSouthGate: { spans.append(StudyReplacement(kind: .gate, span: $0)) },
                markingMainHall: { spans.append(StudyReplacement(kind: .imperialHall, span: $0)) }
            )
            let court = CityMasonry(detail)
            court.imperialSteps()
            if detail {
                for item in spans.sorted(by: { $0.span.lowerBound < $1.span.lowerBound }) {
                    marking?(item)
                }
            }
            return original + court.vertices
        }
        let slot = id * 2 + (detail ? 1 : 0)
        return mesh(id, detail: detail) { span in
            if let kind = StudyKind.building(slot: slot) {
                marking?(StudyReplacement(kind: kind, span: span))
            }
        }
    }

    /// Reports a single replaceable span of triangle-list vertices for a supported
    /// close-up. The returned mesh is complete even if no replacement is available.
    static func mesh(_ id: Int, detail: Bool, marking: ((Range<Int>) -> Void)? = nil) -> [PalaceMesh.Vertex] {
        guard let model = Model(rawValue: id - SettlementArt.count) else {
            if id == SettlementArt.coast {
                return PalaceMesh.waterfront(sea: true, detail: detail, markingHoist: marking)
            }
            guard id == 3 else { return SettlementArt.mesh(id, detail: detail) }
            let original = PalaceMesh.make(detail: detail, markingSouthGate: marking)
            let court = CityMasonry(detail)
            court.imperialSteps()
            return original + court.vertices
        }
        switch model {
        case .capitalWestern: return CapitalWestern.make(detail: detail, markingCenterpiece: marking)
        case .capitalIslamic: return CapitalIslamic.make(detail: detail, markingCenterpiece: marking)
        case .capitalClassical: return CapitalClassical.make(detail: detail, markingCenterpiece: marking)
        case .capitalJapanese: return CapitalJapanese.make(detail: detail, markingCenterpiece: marking)
        case .capitalKorean: return CapitalKorean.make(detail: detail, markingCenterpiece: marking)
        case .capitalIndian: return CapitalIndian.make(detail: detail, markingCenterpiece: marking)
        case .capitalSoutheastAsia: return CapitalSoutheastAsia.make(detail: detail, markingCenterpiece: marking)
        case .capitalNordic: return CapitalNordic.make(detail: detail, markingCenterpiece: marking)
        case .capitalSlavic: return CapitalSlavic.make(detail: detail, markingCenterpiece: marking)
        case .capitalSteppe: return CapitalSteppe.make(detail: detail, markingCenterpiece: marking)
        case .capitalTibetan: return CapitalTibetan.make(detail: detail, markingCenterpiece: marking)
        case .capitalInca: return CapitalInca.make(detail: detail, markingCenterpiece: marking)
        case .capitalAztec: return CapitalAztec.make(detail: detail, markingCenterpiece: marking)
        default: break
        }
        let kit = CityMasonry(detail)
        if model.core { kit.centre(model, marking: marking) } else { kit.outskirts(model, marking: marking) }
        return kit.vertices
    }
}

/// Authored in the same east/south/up convention as PalaceMesh. The local
/// origin of a shop is its footprint centre; +Y is its street frontage.
private final class CityMasonry {
    typealias P = SIMD3<Float>
    typealias Model = SettlementArchitecture.Model
    var vertices = [PalaceMesh.Vertex]()
    private let detail: Bool
    private var origin = P.zero, axis = P(1,0,0)
    private let limestone = P(0.86,0.80,0.67), wall = P(0.94,0.87,0.74)
    private let brick = P(0.62,0.29,0.19), slate = PalaceMesh.tile, clay = PalaceMesh.clay
    private let wood = P(0.38,0.23,0.15), beam = PalaceMesh.timber, stone = PalaceMesh.stone
    private let green = P(0.24,0.40,0.33), copper = P(0.27,0.46,0.45)
    private let glass = P(0.20,0.29,0.33), gold = P(0.91,0.65,0.29)
    private let sides: [Float] = [-1,1]

    init(_ detail: Bool) {
        self.detail = detail
        vertices.reserveCapacity(detail ? 3100 : 1040)
    }

    private func face(_ a: P, _ b: P, _ c: P, _ d: P, _ color: P, glow: Float = 0, ground: Float = 0) {
        let tone = SIMD4<Float>(color, ground)
        func corner(_ p: P) -> PalaceMesh.Vertex {
            let q = origin + P(axis.x*p.x-axis.y*p.y, axis.x*p.y+axis.y*p.x, p.z)
            return PalaceMesh.Vertex(site: SIMD4<Float>(q, glow), paint: tone)
        }
        let u = corner(a), v = corner(b), w = corner(c)
        vertices.append(u); vertices.append(v); vertices.append(w)
        if a != d {
            vertices.append(u); vertices.append(w); vertices.append(corner(d))
        }
    }
    private func yard(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ color: P, _ z: Float = 0.006) {
        let a = w/2, b = d/2
        face(P(x-a,y-b,z),P(x+a,y-b,z),P(x+a,y+b,z),P(x-a,y+b,z),color,ground:1)
    }
    private func block(_ x: Float, _ y: Float, _ z: Float, _ w: Float, _ d: Float, _ h: Float,
                       _ color: P, _ taper: Float = 1) {
        let a = w/2, b = d/2, u = a*taper, v = b*taper, t = z+h
        let n = P(x-u,y-v,t), e = P(x+u,y-v,t), s = P(x+u,y+v,t), l = P(x-u,y+v,t)
        face(P(x-a,y-b,z), P(x+a,y-b,z),e,n,color*0.97)
        face(P(x+a,y-b,z), P(x+a,y+b,z),s,e,color*0.68)
        face(P(x+a,y+b,z), P(x-a,y+b,z),l,s,color*0.81)
        face(P(x-a,y+b,z), P(x-a,y-b,z),n,l,color*0.88)
        face(n,e,s,l,color*1.05)
    }
    private func drum(_ x: Float, _ y: Float, _ z: Float, _ r: Float, _ top: Float, _ h: Float,
                      _ color: P, facets: Int = 8) {
        let n = detail ? facets : min(6,facets)
        func point(_ i: Int, _ r: Float, _ z: Float) -> P {
            let t = Float(i%n)*2*Float.pi/Float(n)
            return P(x+r*cos(t), y+r*sin(t), z)
        }
        for i in 0..<n {
            let a = point(i,r,z), b = point(i+1,r,z)
            let c = point(i+1,top,z+h), d = point(i,top,z+h)
            let tint = color*(0.85-0.14*sin(Float(i)*2*Float.pi/Float(n)))
            face(a,b,c,top == 0 ? a : d,tint)
            if top > 0 { face(c,d,P(x,y,z+h),c,color) }
        }
    }
    private func dome(_ x: Float, _ y: Float, _ z: Float, _ radius: Float, _ tone: P) {
        drum(x,y,z,radius,radius*0.93,radius*0.32,tone,facets:12)
        drum(x,y,z+radius*0.32,radius*0.93,radius*0.62,radius*0.42,tone*1.09,facets:12)
        drum(x,y,z+radius*0.74,radius*0.62,0,radius*0.24,tone*1.22,facets:12)
    }
    private func hip(_ x: Float, _ y: Float, _ z: Float, _ w: Float, _ d: Float, _ rise: Float,
                     _ tone: P, ridge: Float = 0.65, curve: Bool = false) {
        let a = w/2, b = d/2, left = P(x-a*ridge,y,z+rise), right = P(x+a*ridge,y,z+rise)
        for side in sides {
            let u = P(x-a,y+side*b,z), v = P(x+a,y+side*b,z)
            let c = tone*(side > 0 ? 0.83 : 1.10)
            if curve && detail {
                let q = P(x-a*0.86,y+side*b*0.56,z+rise*0.23)
                let r = P(x+a*0.86,y+side*b*0.56,z+rise*0.23)
                face(u,v,r,q,c*0.9)
                face(q,r,right,left,c)
            } else { face(u,v,right,left,c) }
            let p = P(x+side*a,y-b,z), s = P(x+side*a,y+b,z)
            let peak = side > 0 ? right : left
            if curve && detail {
                let i = P(x+side*a*0.86,y-b*0.56,z+rise*0.23)
                let j = P(x+side*a*0.86,y+b*0.56,z+rise*0.23)
                face(p,s,j,i,c*0.77)
                face(i,j,peak,i,c*0.85)
            } else { face(p,s,peak,p,c*0.82) }
        }
        if detail { block(x,y,z+rise-0.014,w*ridge+0.036,0.037,0.036,tone*1.24) }
    }

    private func windows(_ x: Float, _ front: Float, _ base: Float, _ w: Float, _ h: Float,
                         _ n: Int, _ courses: Int = 1, back: Bool = false) {
        let cols = detail ? n : min(n,2)
        let rows = detail ? courses : min(courses,2)
        for row in 0..<rows {
            let z = base + (Float(row)+0.26)*h/Float(rows), t = z + h*0.45/Float(rows)
            for col in 0..<cols {
                let a = w/Float(cols), l = x-w/2+(Float(col)+0.18)*a, r = l+a*0.63
                let light: Float = (col+2*row)%3 == 0 ? 0.86 : 0.11
                let y = front+(back ? -0.005 : 0.005)
                face(P(l,y,z),P(r,y,z),P(r,y,t),P(l,y,t),glass,glow:light)
            }
        }
    }
    private func shop(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ h: Float, _ color: P,
                      roof: P? = nil, z: Float = 0, floors: Int = 1) {
        block(x,y,z,w*0.92,d*0.86,h,color)
        windows(x,y+d*0.43,z,w*0.81,h,4,floors)
        if detail { windows(x,y-d*0.43,z,w*0.74,h,w > 1.2 ? 4 : 2,floors,back:true) }
        if let roof {
            hip(x,y,z+h,w,d,min(0.29,d*0.34),roof,curve:true)
        } else {
            block(x,y,z+h,w,d,0.043,limestone)
            if detail && w > 1.2 && h < 0.63 && floors == 1 {
                block(x-w*0.21,y,z+h+0.043,w*0.295,d*0.41,0.047,stone)
            }
        }
    }

    /// Slim two-tone crowns in the gaps beside the streets. They stay clear
    /// of the approach lane, the reserve for the quay and all historic roofs.
    private func tree(_ x: Float, _ y: Float, _ h: Float, evergreen: Bool) {
        block(x,y,0,0.049,0.045,h*0.57,wood)
        let spread: Float = evergreen ? 0.091 : 0.122
        let tone = evergreen ? green*0.85 : P(0.37,0.46,0.26)
        drum(x,y,h*0.32,spread*0.76,spread,h*0.31,tone,facets:5)
        drum(x,y,h*0.63,spread,evergreen ? 0 : spread*0.41,h*0.37,tone*1.15,facets:5)
    }

    /// A stone balustrade follows the six real treads of the old palace.
    /// Keep the old route, palace outline and ceremonial courtyard intact.
    func imperialSteps() {
        for s in sides {
            let x = s*0.388
            for i in 0..<6 {
                let y = -1.46+Float(i)*0.095, h = 0.245-Float(i)*0.038
                block(x,y,0.06,0.077,0.095,h+0.07,limestone)
                if i == 0 || i == 5 || (detail && i == 3) {
                    block(x,y,0.13+h,0.067,0.065,0.075,wall)
                    drum(x,y,0.205+h,0.051,0.021,0.04,gold,facets:6)
                }
            }
        }
    }

    private func bay(_ x: Float, _ y: Float, turn: Float = 0) {
        origin = P(x,y,0)
        axis = turn == 0 ? P(1,0,0) : P(0,turn,0)
    }
    private func staircase(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ h: Float, steps: Int = 5) {
        let n = detail ? steps : 3, tread = d/Float(n)
        for i in 0..<n {
            block(x,y-d*0.5+(Float(i)+0.5)*tread,0,w,tread,h*(1-Float(i)/Float(n)),limestone)
        }
    }
    private func colonnade(_ x: Float, _ y: Float, _ w: Float, _ z: Float, _ h: Float, _ n: Int, _ color: P) {
        let panels = detail ? n : max(2,n/2)
        block(x,y,z+h,w+0.1,0.16,0.058,color)
        for i in 0...panels {
            let p = x + w*(Float(i)/Float(panels)-0.5)
            block(p,y,z,0.075,0.076,h,color,0.88)
            if detail { block(p,y,z+h-0.064,0.106,0.11,0.064,color) }
        }
    }
    /// A continuous sawtooth north-light roof, including the exposed gables.
    private func mill(_ x: Float, _ y: Float, _ w: Float, _ d: Float, _ h: Float, _ bays: Int) {
        block(x,y,0,w,d,h,brick)
        windows(x,y+d/2,0,w*0.9,h,2*bays)
        if detail { windows(x,y-d/2,0,w*0.85,h,bays,back:true) }
        let pitch = w/Float(bays)
        let b = y-d/2, f = y+d/2, r = h+min(pitch*0.39,0.27)
        for i in 0..<bays {
            let a = x-w/2+Float(i)*pitch, t = a+pitch*0.79, e = a+pitch
            face(P(a,b,h),P(t,b,r),P(t,f,r),P(a,f,h),slate)
            face(P(t,b,r),P(e,b,h),P(e,f,h),P(t,f,r),copper*1.46,glow:0.37)
            for v in [b,f] { face(P(a,v,h),P(t,v,r),P(e,v,h),P(a,v,h),brick*0.9) }
        }
    }
    private func tower(_ x: Float, _ y: Float, _ base: Float, _ width: Float, _ h: Float, _ tone: P) {
        let w = width, z = base+h
        block(x,y,base,w,w,h,tone,0.92)
        block(x,y,z,w*1.09,w*1.09,0.075,limestone)
        block(x,y,z+0.075,w*0.87,w*0.87,0.25,tone)
        hip(x,y,z+0.325,w,w,0.22,copper,ridge:0.21)
        if detail {
            for s in sides {
                block(x+s*w*0.41,y+w*0.48,base,0.044,0.055,h,limestone)
            }
        }
        // A clock on each exposed side survives a camera turn.
        for s in sides {
            let c = z-w*0.49, r = w*0.28
            for f in [P(s,0,0),P(0,s,0)] {
                let p = P(x,y,c) + f*(w*0.479), u = P(f.y,-f.x,0), v = P(0,0,1)
                for i in 0..<8 {
                    let a = Float(i)*Float.pi/4, b = a+Float.pi/4
                    let m = p+(u*cos(a)+v*sin(a))*r, n = p+(u*cos(b)+v*sin(b))*r
                    face(p,m,n,p,wall,glow:0.66)
                }
                if detail {
                    let d = p+f*0.005
                    face(d-u*0.012,d+u*0.012,d+v*(r*0.85),d,glass)
                    face(d-v*0.012,d+v*0.012,d+u*(r*0.67),d,glass)
                }
            }
        }
    }
    private func terrace(_ x: Float, _ y: Float, _ width: Float, _ count: Int, _ z: Float = 0) {
        let step = width / Float(count)
        for i in 0..<count {
            let u = x-width/2+(Float(i)+0.5)*step
            let shade = i%2 == 0 ? brick : clay
            shop(u,y,step*0.966,0.67,0.45,shade,roof:slate,z:z,floors:2)
            if detail {
                block(u,y+0.298,z,step*0.24,0.039,0.21,wood)
                block(u,y+0.309,z+0.21,step*0.43,0.055,0.043,limestone)
            }
        }
    }
    private func arcade(_ width: Float, _ y: Float, _ n: Int) {
        let step = width/Float(n)
        for i in 0..<n {
            let x = -width*0.5+step*(Float(i)+0.5)
            let h: Float = 0.42 + Float(i%3)*0.087
            let shade = [wall,clay,limestone][i%3]
            block(x,y-0.123,0,step*0.94,0.44,0.26,shade)
            shop(x,y,step*0.998,0.71,h,shade,z:0.26,floors:2)
            block(x,y+0.312,h+0.29,step*0.64,0.067,0.075,shade)
        }
        colonnade(0,y+0.281,width-0.056,0,0.253,n,limestone)
    }

    /// These streets stand on their own at village scale. They also meet
    /// the four existing outer-ward roads without needing a larger lot.
    /// Northern courts stay inside the two independently turning 2.8 lots.
    private func localTown(_ model: Model, marking: ((Range<Int>) -> Void)? = nil) {
        let road = model == .promenade || model == .modernMews ? limestone : stone * 1.09
        yard(0,0,0.39,5.92,road,0.011)
        yard(0,0,5.92,0.30,road*0.93,0.009)
        for s in sides {
            let x = s*1.403
            switch model {
            case .courtLane:
                // Open the two side wings towards an inner yard. The low
                // walls stop on either side of the walking path.
                yard(x,-1.383,2.173,2.189,clay*1.18)
                shop(x,-2.077,2.07,0.71,0.397,wall,roof:slate)
                for side in sides {
                    bay(x+side*0.779,-1.067,turn:side)
                    shop(0,0,1.089,0.494,0.267,limestone,roof:beam)
                    bay(0,0)
                    block(x+side*0.662,-0.39,0,0.782,0.094,0.162,clay)
                }
                tree(x-s*0.227,-1.264,0.68,evergreen:false)
                yard(x,1.377,0.278,2.52,stone)
                for side in sides {
                    let u = x+side*0.672
                    shop(u,0.818,0.839,0.876,side == s ? 0.464 : 0.321,wall,roof:slate)
                    shop(u,1.89,0.904,0.952,0.272,wood,roof:beam)
                    if detail { block(u,2.493,0,0.912,0.105,0.18,clay) }
                }
            case .marketLane:
                // A staggered shop row faces a transverse lane. Leave the
                // centre of the southern market square free around its well.
                for k in 0..<3 {
                    let u = x + Float(k-1)*0.734
                    let setback: Float = k == 1 ? 0.297 : 0
                    shop(u,-1.944-setback,0.686,0.613,0.337+setback*0.59,wall,roof:k == 1 ? green : slate)
                }
                yard(x,-1.45,2.294,0.225,stone)
                shop(x-s*0.385,-0.788,1.35,0.736,0.316,wood,roof:slate)
                shop(x+s*0.723,-0.929,0.676,0.581,0.244,limestone,roof:beam)
                yard(x,1.307,2.236,2.088,clay*1.21)
                bay(s*2.13,1.37,turn:s)
                shop(0,0,2.082,0.71,0.384,wall,roof:slate)
                bay(0,0)
                shop(s*0.99,0.64,1.303,0.573,0.296,wood,roof:green)
                let u = s*1.034
                drum(u,1.686,0,0.233,0.22,0.144,stone,facets:8)
                for side in sides { block(u+side*0.258,1.686,0,0.062,0.081,0.469,beam) }
                hip(u,1.686,0.469,0.769,0.641,0.194,slate)
                if detail { drum(u,1.686,0.144,0.169,0.169,0.006,glass,facets:8) }
            case .modernMews:
                // Narrow brick terraces and a long back lane, with a break
                // at the corner for a stepped entrance and projecting balcony.
                yard(x,-1.4,2.235,2.156,stone)
                for k in 0..<3 {
                    let u = x + Float(k-1)*0.724
                    let h: Float = k == (s < 0 ? 0 : 2) ? 0.843 : 0.57
                    shop(u,-1.916,0.701,0.915,h,k == 1 ? wall : brick,floors:h > 0.6 ? 3 : 2)
                    if detail { block(u,-1.506,0.286,0.609,0.175,0.039,limestone) }
                }
                shop(x-s*0.278,-0.735,1.604,0.658,0.368,limestone)
                tree(x+s*0.81,-0.747,0.699,evergreen:false)
                yard(x,1.193,2.151,0.295,limestone)
                shop(x,0.679,2.04,0.687,0.519,brick,floors:2)
                shop(s*1.871,1.939,1.149,1.064,0.741,wall,floors:3)
                shop(s*0.763,2.066,0.795,0.707,0.419,brick,floors:2)
                block(s*1.871,2.433,0.49,1.14,0.176,0.047,limestone)
                if detail {
                    block(s*1.871,2.433,0.24,1.14,0.176,0.047,limestone)
                    staircase(s*0.766,1.528,0.55,0.337,0.116,steps:4)
                    block(s*2.163,1.908,0.784,0.317,0.359,0.141,stone)
                }
            case .hillFort:
                // Two stepped plots rather than a tall structure on a flat plinth.
                let upper: Float = s < 0 ? 0.412 : 0.286
                block(x,-1.833,0,1.91,0.989,upper,stone,0.955)
                let keepStart = vertices.count
                shop(x,-1.853,1.701,0.811,s < 0 ? 0.489 : 0.355,wall,roof:slate,z:upper)
                if detail && s < 0 { marking?(keepStart..<vertices.count) }
                staircase(s*0.653,-0.866,0.346,0.921,upper)
                shop(s*1.719,-0.83,1.173,0.714,0.283,wood,roof:beam)
                block(x,-2.456,0,2.144,0.128,0.263,clay,0.96)
                block(s*2.465,-1.357,0,0.133,2.089,0.256,clay,0.91)
                block(s*2.497,1.33,0,0.148,2.032,0.257,clay,0.91)
                block(s*1.355,2.303,0,2.018,0.179,0.298,stone,0.93)
                block(s*2.282,2.242,0,0.424,0.415,0.442,stone,0.86)
                block(s*2.282,2.242,0.442,0.318,0.307,0.243,beam)
                hip(s*2.282,2.242,0.685,0.534,0.497,0.174,slate)
                shop(s*1.416,0.767,1.772,0.683,0.358,wall,roof:green)
                shop(s*1.544,1.639,1.178,0.669,0.251,wood,roof:slate)
                if detail {
                    for i in 0..<4 { block(s*(0.531+Float(i)*0.416),2.303,0.298,0.169,0.127,0.077,stone) }
                    tree(s*0.624,1.643,0.61,evergreen:true)
                }
            case .coastalDepot:
                // The upper storehouses and their steps open onto the cross
                // street. Two parallel cargo lanes run down to the dry apron.
                yard(x,-1.37,2.14,2.23,clay*1.15)
                block(x,-1.78,0,2.13,1.36,0.227,stone)
                if s < 0 {
                    let keepStart = vertices.count
                    shop(x,-1.87,2.01,1.03,0.66,wall,roof:slate,z:0.227)
                    if detail { marking?(keepStart..<vertices.count) }
                } else {
                    shop(x,-1.87,2.01,1.03,0.47,wall,roof:slate,z:0.227)
                }
                staircase(x,-0.73,0.93,0.74,0.227)
                for end in sides {
                    block(x+end*0.79,-1.216,0.227,0.52,0.14,0.093,limestone)
                }
                yard(x,1.39,0.67,2.50,stone*1.18,0.012)
                bay(s*2.051,1.39,turn:s)
                shop(0,0,1.96,0.69,0.381,wood,roof:slate)
                bay(0,0)
                shop(s*0.741,0.836,0.724,0.927,0.333,limestone,roof:green)
                block(s*0.761,1.938,0,0.709,0.81,0.107,wood)
                for t in sides {
                    block(s*0.761,1.935+t*0.173,0.107,0.51,0.30,0.157,clay)
                    if detail {
                        block(s*0.761,1.935+t*0.173,0.264,0.071,0.30,0.014,wood)
                        block(x+t*0.718,-1.421,0.227,0.41,0.063,0.361,wood)
                    }
                }
            case .riverArcade:
                // Long narrow lots face a shared courtyard. The transverse
                // gallery follows the shore and leaves a passage at each end.
                yard(x,-1.4,0.637,2.40,clay*1.17)
                for end in sides {
                    bay(x+end*0.705,-1.423,turn:end)
                    shop(0,0,2.045,0.77,end == s ? 0.491 : 0.328,wall,roof:end == s ? slate : green)
                    bay(0,0)
                }
                block(x,-2.312,0,0.653,0.133,0.221,limestone)
                yard(x,1.28,2.179,2.05,stone*1.23)
                shop(x,0.819,2.094,0.81,0.604,limestone,roof:slate,floors:2)
                colonnade(x,1.837,1.897,0,0.343,5,beam)
                hip(x,1.566,0.401,2.132,0.898,0.163,green)
                for end in sides {
                    block(x+end*0.663,1.419,0,0.48,0.248,0.189,wood)
                    if detail {
                        block(x+end*0.663,1.419,0.189,0.372,0.186,0.077,clay)
                        block(x+end*0.681,2.146,0,0.59,0.088,0.104,stone)
                    }
                }
            case .riverFair:
                // Deep shop fronts and shallow roadside stalls. All of this
                // is on the dry side. The existing shoreline owns the pier.
                shop(x,-1.991,2.044,0.756,0.394,wall,roof:slate)
                for k in 0..<2 {
                    let u = x + (Float(k)-0.5)*1.039
                    shop(u,-0.861,0.883,0.782,k == 0 ? 0.33 : 0.472,wood,roof:k == 0 ? green : slate)
                }
                yard(x,1.341,2.062,1.9,clay*1.17)
                shop(x,0.807,2.01,0.793,0.398,limestone,roof:slate)
                colonnade(x,1.337,1.921,0,0.313,5,beam)
                hip(x,1.27,0.367,2.12,0.444,0.119,slate)
                for i in 0..<3 {
                    let u = x+Float(i-1)*0.672
                    block(u,2.083,0,0.521,0.312,0.106,wood)
                    for end in sides { block(u+end*0.221,2.013,0.106,0.038,0.039,0.24,beam) }
                    hip(u,2.053,0.346,0.607,0.501,0.127,i == 1 ? green : brick)
                    if detail { block(u,2.133,0.106,0.326,0.089,0.057,gold) }
                }
            case .promenade:
                // Low arcades face the water. Set the deeper residential
                // blocks behind the cross street, with a lane between them.
                let rise: Float = s < 0 ? 0.823 : 0.647
                shop(x,-1.956,2.058,0.804,rise,limestone,floors:3)
                shop(s*0.884,-0.871,0.924,0.848,0.58,brick,floors:2)
                shop(s*2.011,-0.901,0.812,1.016,0.378,wall,floors:2)
                yard(x,1.501,2.182,2.196,limestone)
                bay(x,0.891)
                arcade(2.021,0,3)
                bay(0,0)
                block(x,1.342,0.376,2.072,0.142,0.039,wall)
                staircase(x,1.691,1.81,0.398,0.104,steps:4)
                tree(s*2.271,2.164,0.746,evergreen:false)
                if detail {
                    for row: Float in [0.32,0.54] { block(x,-1.571,row,1.946,0.182,0.037,copper) }
                    for end in sides { block(s*1.283,end*0.211,0,1.831,0.069,0.038,stone) }
                    block(s*1.327,2.298,0,0.941,0.113,0.112,wood)
                }
            default: preconditionFailure("Expected a local town centre")
            }
        }
    }

    func centre(_ model: Model, marking: ((Range<Int>) -> Void)?) {
        if model.localTown { localTown(model, marking: marking); return }
        let paving = stone*1.19
        yard(0,0,0.39,5.92,paving,0.011)
        yard(0,0,5.92,0.30,paving*0.96,0.009)
        for s in sides {
            tree(s*2.59,-1.364,0.529,evergreen:model == .republican)
            tree(s*2.577,1.296,0.434,evergreen:true)
            if detail {
                tree(s*2.59,-0.537,0.44,evergreen:false)
                tree(s*2.59,2.269,0.513,evergreen:false)
            }
            yard(s*1.43,-1.41,2.28,2.22,stone*1.06)
            yard(s*1.43,1.35,2.25,2.10,clay*0.98)
            yard(s*1.44,2.554,2.38,0.192,paving)
            for y: Float in [-1.39,1.26] {
                yard(s*1.38,y,2.38,0.16,paving*1.05,0.008)
            }
            block(s*0.373,2.24,0,0.113,0.117,0.398,stone)
            block(s*0.373,2.24,0.398,0.138,0.132,0.053,wall)
            windows(s*0.373,2.306,0.397,0.124,0.067,1)
        }

        switch model {
        case .bund:
            // Customs House, rather than a generic skyline. Its tower stands
            // beside the lower mass of the bank and the river-facing steps.
            shop(-1.42,1.50,2.00,1.27,0.78,limestone,floors:3)
            shop(-1.98,0.64,0.68,0.46,0.62,wall,floors:2)
            colonnade(-1.43,2.097,1.74,0,0.71,7,wall)
            tower(-0.976,1.52,0.821,0.577,0.94,limestone)
            block(-1.91,1.46,0.82,0.39,0.53,0.165,stone)
            // Preserve the platform and stair at +y. The bank is centred at
            // (1.43, 1.31), footprint 2.05 by 1.51, lantern tip z = 1.486.
            block(1.43,2.059,0,1.91,0.19,0.118,limestone)
            staircase(1.43,2.294,1.35,0.276,0.11)
            let bankStart = vertices.count
            shop(1.43,1.31,2.05,1.51,0.69,wall,floors:2)
            colonnade(1.43,2.067,1.76,0.113,0.58,8,limestone)
            drum(1.43,1.31,0.727,0.565,0.466,0.206,limestone,facets:12)
            dome(1.43,1.31,0.933,0.464,copper)
            drum(1.43,1.31,1.38,0.096,0.055,0.106,copper)
            if detail { marking?(bankStart..<vertices.count) }
            terrace(-1.43,-2.02,2.06,4)
            terrace(-1.54,-0.85,1.78,3)
            mill(1.45,-2.01,1.95,0.83,0.44,4)
            drum(2.33,-1.24,0,0.112,0.066,1.23,brick)
            shop(1.18,-0.813,1.62,0.67,0.38,brick,roof:slate)
        case .victoria, .hillStation:
            // Steps and short retaining walls follow the upper street. The
            // front of Victoria is kept low to frame the open clock tower.
            for s in sides {
                for i in 0..<2 {
                    let y = -0.86-Float(i)*1.038, z = Float(i+1)*0.238
                    block(s*1.59,y,0,1.84,0.91,z,stone,0.978)
                    if s > 0 { terrace(1.60,y-0.06,1.70,3,z) }
                    else { shop(-1.60,y-0.074,1.68,0.65,0.52,wall,roof:clay,z:z,floors:2) }
                    staircase(s*0.493,y,0.29,0.86,z)
                }
            }
            if model == .victoria {
                block(-0.936,1.612,0,0.78,0.74,0.155,stone)
                let towerStart = vertices.count
                tower(-0.936,1.612,0.154,0.44,1.35,brick)
                if detail { marking?(towerStart..<vertices.count) }
                shop(-1.933,0.89,0.98,0.86,0.57,brick,roof:clay)
                shop(-1.97,1.904,0.84,0.73,0.325,wall,roof:green)
                bay(1.386,0.814); arcade(1.89,0,4)
                shop(0,0.977,1.896,0.73,0.405,limestone,roof:clay)
                colonnade(0,1.37,1.77,0,0.36,6,wall)
            } else {
                for s in sides {
                    shop(1.41*s,0.82,1.73,0.76,0.57,clay,roof:green,floors:2)
                    block(1.42*s,1.83,0,1.8,0.76,0.21,limestone)
                    colonnade(1.42*s,2.07,1.63,0.21,0.38,5,wall)
                    hip(1.42*s,1.83,0.65,1.92,0.86,0.27,slate)
                }
            }
        case .republican:
            let hallStart = vertices.count
            shop(-1.44,-1.923,1.97,0.83,0.61,limestone,roof:slate,floors:2)
            if detail { marking?(hallStart..<vertices.count) }
            for x: Float in [-2.154,-0.726] {
                shop(x,-0.95,0.51,0.97,0.46,wall,roof:slate)
            }
            block(-1.44,-0.534,0,0.78,0.069,0.243,limestone)
            hip(-1.44,-0.534,0.24,0.84,0.12,0.061,slate)
            block(1.42,-1.54,0,1.86,1.32,0.166,stone)
            shop(1.42,-1.53,1.74,1.12,0.77,wall,roof:slate,z:0.166,floors:2)
            colonnade(1.42,-0.99,1.52,0.168,0.69,6,brick)
            staircase(1.42,-0.677,0.96,0.37,0.16)
            for s in sides {
                terrace(1.42*s,0.81,2.01,3)
                shop(1.42*s,1.91,1.74,0.8,0.376,wall,roof:slate)
            }
        case .arcade:
            for s in sides {
                bay(1.41*s,0)
                arcade(2.02,-1.977,4)
                arcade(1.92,-0.811,3)
                terrace(0,0.842,1.64,3)
                arcade(2.067,1.883,4)
            }
        case .passMarket:
            // An inn looks over a landing halfway up the west stair.
            // The shorter flight comes in from the side alley below it.
            block(-1.41,-1.96,0,2.04,1.01,0.38,stone,0.965)
            shop(-1.41,-2.04,1.82,0.68,0.63,wall,roof:slate,z:0.38,floors:2)
            colonnade(-1.41,-1.61,1.71,0.38,0.32,5,limestone)
            block(-1.45,-1.28,0,1.96,0.37,0.19,stone)
            staircase(-0.67,-0.76,0.37,0.70,0.19)
            staircase(-2.12,-1.26,0.36,0.40,0.38)
            shop(-1.59,-0.71,1.10,0.54,0.31,brick,roof:clay)
            for i in 0..<3 {
                let y = -0.72-Float(i)*0.68, z = 0.10+Float(i)*0.13
                block(1.60,y,0,1.62,0.65,z,stone)
                shop(1.60,y,1.49,0.57,0.32,limestone,roof:i == 1 ? green : slate,z:z)
                staircase(0.572,y,0.28,0.65,z)
            }
            bay(-1.42,0.85)
            arcade(1.92,0,3)
            bay(0,0)
            shop(1.77,0.88,1.12,0.86,0.64,brick,roof:slate,floors:2)
            yard(1.38,1.53,2.18,0.25,limestone)
            terrace(1.39,2.02,1.56,3)
            shop(-1.98,1.98,0.76,0.74,0.43,clay,roof:green)
            if detail { tree(-1.09,1.94,0.48,evergreen:false) }
        case .merchantYard:
            // Two facing loading sheds leave a straight service court.
            // Across the cross street the open entrances split a shop row.
            for side in sides {
                let x = side*1.42
                yard(x,-1.38,0.64,2.37,limestone,0.014)
                shop(x-0.68,-1.45,0.57,1.94,0.44,brick,roof:slate)
                shop(x+0.68,-1.45,0.57,1.94,0.54,wall,roof:green)
                block(x,-1.872,0,0.60,0.265,0.132,wood)
                if detail {
                    for shift: Float in [-0.151,0.119] {
                        block(x+shift,-1.87,0.132,0.184,0.21,0.135,clay)
                    }
                }
                yard(x,1.45,0.38,2.10,stone*1.27,0.013)
                shop(x-0.61,1.88,0.73,0.81,0.68,limestone,floors:2)
                shop(x+0.61,1.88,0.73,0.81,0.87,brick,floors:3)
                block(x,2.085,0.47,0.54,0.15,0.094,wall)
                if detail { block(x,2.17,0.491,0.41,0.025,0.061,gold) }
            }
            mill(-1.41,0.85,1.85,0.78,0.50,3)
            shop(1.43,0.80,1.93,0.70,0.52,wall,roof:slate)
            colonnade(1.43,1.16,1.72,0,0.37,5,limestone)
        default: preconditionFailure("Expected a city centre")
        }
    }

    private func tenements(_ w: Float, _ roof: P, timber: Bool = false) {
        shop(-0.421,-0.02,1.124,w,0.369,timber ? beam : limestone,roof:roof)
        shop(0.664,0.031,0.697,w*0.83,0.291,timber ? wood : clay,roof:roof)
    }
    private func stalls(_ roof: P) {
        for k in -1...1 {
            let x = Float(k)*0.693
            block(x,0.074,0,0.45,0.31,0.164,wood)
            for s in sides { block(x+s*0.209,-0.14,0,0.044,0.047,0.279,wood) }
            hip(x,0,0.275,0.597,0.521,0.103,k == 0 ? clay : roof)
        }
    }
    private func warehouse(_ raised: Bool) {
        for s in sides {
            let x = s*0.542, z: Float = raised ? 0.203 : 0.107
            if raised {
                for dx in sides {
                    for dy in sides { block(x+dx*0.322,dy*0.214,0,0.069,0.074,z,wood) }
                }
            } else { block(x,0,0,0.922,0.739,z,stone) }
            shop(x,0,0.91,0.681,0.348,clay,roof:raised ? wood : slate,z:z)
            if !raised { block(x,0,z+0.553,0.513,0.138,0.074,wood) }
        }
    }
    private func windmill() {
        drum(-0.475,-0.127,0,0.257,0.146,0.71,stone)
        drum(-0.475,-0.127,0.71,0.208,0,0.227,brick)
        let hub = P(-0.475,0.142,0.661)
        for k in 0..<4 {
            let t = Float(k)*Float.pi/2+0.39
            let arm = P(cos(t),0,sin(t)), edge = P(-arm.z,0,arm.x)
            face(hub-edge*0.016,hub+edge*0.016,hub+arm*0.482+edge*0.097,hub+arm*0.482,wall)
        }
        for k in 0..<2 {
            let x = Float(k)*0.432+0.319
            shop(x,0,0.41,0.65,0.51,brick)
            block(x,0.24,0.552,0.29,0.155,0.109,brick)
            block(x,0.24,0.661,0.17,0.155,0.115,brick)
        }
    }

    /// Primary and secondary buildings in the two lots opposite the upper
    /// wards. The side streets continue each trade without duplicating a core.
    private func frontage(_ model: Model, left: Bool, marking: ((Range<Int>) -> Void)? = nil) {
        switch model {
        case .shikumen:
            if left { terrace(0,0,2.02,4) }
            else { mill(0,0,1.94,0.752,0.433,5) }
        case .hillside:
            if left {
                for k in 0..<3 {
                    let x = Float(k-1)*0.696, h = Float(k+1)*0.14
                    block(x,0,0,0.691,0.764,h,stone)
                    shop(x,-0.103,0.627,0.49,0.51,wall,roof:clay,z:h,floors:2)
                    staircase(x,0.246,0.244,0.273,h)
                }
            } else { arcade(1.948,0,4) }
        case .eastGuild:
            if left {
                let pagodaStart = vertices.count
                shop(0,-0.08,1.21,0.577,0.48,beam,roof:green)
                colonnade(0,0.235,1.10,0,0.417,4,brick)
                if detail { marking?(pagodaStart..<vertices.count) }
                for s in sides { shop(s*0.831,0,0.386,0.784,0.277,wall,roof:slate) }
            } else { stalls(green) }
        case .granaries:
            if left { warehouse(false) }
            else {
                yard(0,0,2.021,0.684,clay*1.05)
                for x: Float in [-0.633,0,0.633] {
                    drum(x,0,0,0.244,0.254,0.215,clay)
                    drum(x,0,0.215,0.287,0,0.263,gold)
                }
            }
        case .wares:
            if left {
                for i in 0..<3 {
                    let x = Float(i-1)*0.671
                    block(x,-0.087,0,0.544,0.414,0.272,wood)
                    block(x,-0.11,0.272,0.418,0.351,0.169,clay)
                }
                colonnade(0,0.186,1.846,0,0.458,6,beam)
                hip(0,0,0.516,2.04,0.723,0.177,slate)
            } else { stalls(slate) }
        case .craftKilns:
            if left {
                for k in -1...1 {
                    let x = Float(k)*0.649
                    dome(x,0,0,0.307,brick)
                    drum(x,0,0.275,0.116,0.09,k == 0 ? 0.314 : 0.21,clay)
                    block(x,0.255,0,0.143,0.105,0.128,glass)
                }
            } else {
                colonnade(0,-0.154,1.798,0,0.363,5,wood)
                colonnade(0,0.154,1.798,0,0.363,5,wood)
                hip(0,0,0.418,2.019,0.562,0.156,beam)
            }
        case .kura:
            if left {
                let kuraStart = vertices.count
                for s in sides {
                    let x = s*0.53
                    shop(x,0,0.875,0.715,0.516,wall,roof:slate,floors:2)
                    block(x,0.315,0,0.229,0.048,0.253,wood)
                    for end in sides { block(x+end*0.428,0,0,0.069,0.731,0.571,limestone) }
                }
                if detail { marking?(kuraStart..<vertices.count) }
            } else { tenements(0.681,slate,timber:true) }
        case .hanok:
            if left {
                shop(-0.251,-0.165,1.478,0.388,0.294,wall,roof:slate)
                shop(0.649,0,0.539,0.752,0.308,limestone,roof:slate)
                block(-0.36,0.153,0,1.154,0.238,0.091,wood)
                colonnade(-0.36,0.181,1.055,0.091,0.237,3,beam)
                hip(-0.36,0.166,0.385,1.182,0.353,0.092,slate,curve:true)
            } else { warehouse(true) }
        case .delta:
            if left { warehouse(true) }
            else {
                block(0,0,0,1.94,0.68,0.089,wood)
                for k in -2...2 { block(Float(k)*0.37,0,0.089,0.253,0.49,0.047,clay) }
                hip(0,-0.243,0.246,1.96,0.273,0.118,green)
                for s in sides { block(s*0.878,-0.23,0,0.071,0.064,0.261,wood) }
            }
        case .souk:
            if left {
                let soukStart = vertices.count
                block(-0.217,0,0,1.448,0.658,0.297,clay)
                for s in sides { dome(-0.217+s*0.352,0,0.296,0.326,limestone) }
                block(0.771,0,0,0.342,0.378,0.706,limestone,0.85)
                windows(0.771,0.168,0.433,0.214,0.261,3)
                block(0.771,0,0.705,0.341,0.376,0.074,clay)
                if detail { marking?(soukStart..<vertices.count) }
            } else { stalls(beam) }
        case .basilica:
            if left {
                let basilicaStart = vertices.count
                block(0,0,0,1.922,0.735,0.091,limestone)
                block(0,-0.135,0.091,1.423,0.367,0.432,clay)
                colonnade(0,0.255,1.754,0.091,0.423,7,wall)
                hip(0,0,0.569,1.994,0.747,0.289,brick,ridge:0.94)
                if detail { marking?(basilicaStart..<vertices.count) }
            } else { colonnade(0,0,1.81,0,0.346,7,limestone); hip(0,0,0.402,2.018,0.444,0.146,brick) }
        case .timber:
            if left {
                block(0,0,0,1.789,0.571,0.235,wood)
                hip(0,0,0.23,1.956,0.748,0.604,beam,ridge:0.937)
                for s in sides { block(s*0.911,0,0.704,0.071,0.085,0.247,wood) }
            } else {
                for i in 0..<3 { block(0,0,Float(i)*0.119,1.889-Float(i)*0.11,0.678-Float(i)*0.14,0.119,wood) }
            }
        case .pasture:
            if left {
                for s in sides {
                    drum(s*0.476,0,0,0.337,0.337,0.213,limestone)
                    drum(s*0.476,0,0.213,0.368,0.075,0.229,wall)
                    block(s*0.476,0.319,0,0.128,0.053,0.183,wood)
                }
            } else {
                for s in sides {
                    block(-0.472,s*0.256,0,1.099,0.054,0.143,wood)
                    block(-0.472+s*0.532,0,0,0.042,0.47,0.143,wood)
                }
                shop(0.594,0,0.731,0.612,0.276,clay,roof:beam)
            }
        case .stepwell:
            if left {
                for s in sides {
                    for k in 0..<4 {
                        block(s*(0.433+Float(k)*0.161),0,0,0.16,0.706,0.072+Float(k)*0.084,limestone)
                    }
                }
                yard(0,0,0.68,0.612,green,0.028)
            } else {
                for s in sides {
                    colonnade(0.519*s,0.181,0.458,0,0.309,2,clay)
                    colonnade(0.519*s,-0.181,0.458,0,0.309,2,clay)
                    dome(0.519*s,0,0.365,0.349,limestone)
                }
            }
        case .andes:
            if left {
                for k in -1...1 {
                    let x = Float(k)*0.643
                    block(x,0,0,0.558,0.649,0.386,stone,0.76)
                    hip(x,0,0.386,0.578,0.711,0.253,clay,ridge:0.962)
                }
            } else {
                for i in 0..<3 {
                    let y = Float(i-1)*0.232, h = 0.26-Float(i)*0.074
                    block(0,y,0,1.925,0.232,h,stone)
                    block(0,y,h,1.854,0.17,0.024,green)
                }
            }
        case .terraces:
            if left {
                for k in 0...2 {
                    let f = Float(k)
                    block(0,0,f*0.148,1.94-f*0.364,0.759-f*0.153,0.148,limestone,0.91)
                }
                block(0,0,0.444,0.763,0.371,0.241,brick)
                staircase(0,0.289,0.371,0.174,0.438)
            } else { stalls(clay) }
        case .highland:
            if left {
                block(-0.565,0,0,0.784,0.754,0.807,wall,0.732)
                block(-0.565,0,0.806,0.642,0.606,0.125,brick)
                block(-0.565,0,0.93,0.703,0.663,0.062,wood)
                block(0.447,-0.126,0,1.048,0.392,0.387,wall)
                block(0.846,0.182,0,0.25,0.347,0.348,clay)
            } else { tenements(0.613,wood) }
        case .canals:
            if left { windmill() } else { shop(0,0,1.869,0.733,0.441,brick,roof:slate,floors:2) }
        case .guildhall:
            if left {
                shop(-0.23,0,1.446,0.714,0.458,clay,roof:brick)
                let towerStart = vertices.count
                tower(0.742,0,0,0.433,0.656,stone)
                if detail { marking?(towerStart..<vertices.count) }
            } else { stalls(green) }
        case .steam:
            if left {
                let steamStart = vertices.count
                colonnade(0,0.264,1.853,0,0.289,5,wood)
                colonnade(0,-0.264,1.853,0,0.289,5,wood)
                func vault(_ x: Float, _ i: Int) -> P {
                    let t = Float(i)*Float.pi/6
                    return P(x,0.342*cos(t),0.346+0.327*sin(t))
                }
                for i in 0..<6 {
                    face(vault(-0.973,i),vault(0.973,i),vault(0.973,i+1),vault(-0.973,i+1),i == 2 ? copper : slate)
                }
                if detail { marking?(steamStart..<vertices.count) }
            } else {
                drum(-0.643,0,0,0.167,0.131,0.58,brick)
                drum(-0.643,0,0.58,0.273,0.271,0.295,slate)
                shop(0.384,0,1.118,0.72,0.316,brick,roof:slate)
            }
        case .freight:
            if left {
                shop(-0.299,0,1.42,0.741,0.389,brick,roof:slate)
                block(0.681,-0.067,0,0.436,0.521,0.801,clay)
                block(0.681,0,0.796,0.116,0.756,0.064,wood)
                block(0.681,0.352,0.486,0.019,0.02,0.32,glass)
                block(0.681,0.342,0.415,0.116,0.115,0.084,beam)
            } else { mill(0,0,1.966,0.704,0.288,3) }
        case .textile:
            if left { mill(0,0,1.949,0.749,0.364,4) }
            else {
                mill(-0.284,0,1.388,0.654,0.287,3)
                for i in 0...1 {
                    let x = 0.577+Float(i)*0.299
                    drum(x,0,0,0.13,0.065,0.884-Float(i)*0.191,brick)
                }
            }
        case .exchange:
            if left {
                shop(0,0,1.834,0.736,0.428,limestone,floors:2)
                shop(0,0,1.101,0.55,0.316,wall,z:0.471)
                shop(0,0,0.463,0.32,0.292,limestone,z:0.830)
            } else {
                shop(-0.26,0,1.37,0.695,0.488,wall,roof:copper)
                block(0.682,0,0,0.417,0.417,0.689,stone,0.68)
                drum(0.682,0,0.687,0.091,0.011,0.49,slate,facets:6)
            }
        case .turbine:
            if left {
                for s in sides {
                    drum(s*0.473,0,0,0.349,0.205,0.502,stone)
                    drum(s*0.473,0,0.502,0.205,0.242,0.252,limestone)
                    drum(s*0.473,0,0.753,0.202,0.201,0.01,glass)
                }
            } else {
                for x: Float in [-0.748,0,0.748] { block(x,0,0,0.127,0.573,0.31,stone) }
                for s in sides { block(0,s*0.162,0.307,1.949,0.142,0.127,copper) }
            }
        case .marina:
            if left {
                for k in -2...2 {
                    let x = Float(k)*0.373, y = -0.138+pow(Float(k),2)*0.065
                    block(x,y,0,0.373,0.448,0.419,glass)
                    block(x,y,0.419,0.384,0.542,0.066,wall)
                }
            } else {
                colonnade(0,0,1.878,0,0.319,6,limestone)
                for k in -2...2 { hip(Float(k)*0.386,0,0.376,0.371,0.68,0.147,wall,ridge:0.184) }
            }
        default: preconditionFailure("Expected an outer district")
        }
    }

    /// The stone sill reaches the end of the street. Both piers sit beyond
    /// the widest road shoulder; only the lookout spans the open passage.
    func marketGate() {
        yard(0,3.927,0.724,0.466,stone*1.18,0.014)
        for side in sides {
            let x = side*0.496
            block(x,4.007,0,0.229,0.252,0.397,stone,0.91)
            block(x,4.007,0.397,0.174,0.195,0.175,beam)
            block(x,4.007,0.534,0.237,0.262,0.066,wood)
            block(side*0.314,4.086,0.456,0.063,0.057,0.106,gold)
        }
        block(0,3.995,0.562,1.304,0.292,0.083,wood)
        block(0,3.963,0.645,1.115,0.248,0.236,clay)
        windows(0,4.087,0.645,0.982,0.236,5)
        windows(0,3.839,0.645,0.982,0.236,5,back:true)
        hip(0,3.883,0.881,1.487,0.544,0.212,slate,curve:true)
    }

    /// A compact octagonal enceinte. The four breaks line up with the
    /// existing road mouths. The wide south forecourt is kept clear.
    private func marketWalls() {
        let earth = clay * 1.06
        for side in sides {
            for end in sides {
                let gap: Float = end > 0 ? 1.42 : 0.34
                let span = 2.28 - gap
                block(side*(gap+span/2),end*4.04,0,span,0.145,0.236,earth,0.94)
                block(side*4.04,end*1.31,0,0.145,1.94,0.236,earth,0.94)
                // The bevel stays inside both the dry radius and the side streets.
                bay(side*3.16,end*3.16)
                axis = P(side*0.70710677,-end*0.70710677,0)
                block(0,0,0,2.51,0.143,0.236,earth,0.94)
                bay(0,0)
                let x = side*2.196, y = end*3.942
                block(x,y,0,0.319,0.292,0.37,stone,0.87)
                block(x,y,0.37,0.228,0.22,0.16,wood)
                hip(x,y,0.53,0.372,0.346,0.12,slate)
                if detail {
                    block(side*4.04,end*0.415,0,0.196,0.164,0.389,stone)
                    block(side*(gap+0.055),end*4.04,0,0.14,0.207,0.372,stone)
                    for k in 0..<4 {
                        block(side*4.04,end*(0.777+Float(k)*0.382),0.235,0.11,0.183,0.066,earth)
                    }
                }
            }
            shop(side*1.202,-3.531,1.64,0.623,0.34,wall,roof:slate)
            colonnade(side*1.202,-3.197,1.565,0,0.302,4,beam)
            for end in sides {
                bay(side*3.53,end*1.241,turn:side)
                shop(0,0,1.66,0.666,0.311,end < 0 ? wall : wood,roof:end < 0 ? slate : green)
                bay(0,0)
            }
            shop(side*1.765,3.463,0.687,0.612,0.249,brick,roof:slate)
        }
    }

    /// A continuous retail edge on the cross street, an open forecourt and
    /// staggered residential wings. No rail or harbour is inferred here.
    private func courtyardBlocks() {
        for s in sides {
            let x = s*1.373
            shop(x,-3.72,1.968,0.552,s < 0 ? 0.727 : 0.538,limestone,floors:3)
            shop(x+s*0.808,-3.292,0.355,0.348,0.379,brick,floors:2)
            yard(x,-3.27,1.251,0.342,stone*1.14)
            if detail {
                tree(x,-3.258,0.408,evergreen:false)
                block(x,-3.456,0.256,1.772,0.118,0.024,green)
            }
            for end in sides {
                bay(s*3.541,end*1.357,turn:s)
                let height: Float = s == end ? 0.812 : 0.596
                shop(-0.48,0,0.953,0.746,height,wall,floors:3)
                shop(0.555,-0.107,0.782,0.492,0.424,brick,floors:2)
                if detail { block(0.554,0.146,0.244,0.761,0.152,0.03,copper) }
                bay(0,0)
            }
            shop(s*1.885,3.543,0.939,0.831,0.382,limestone,floors:2)
        }
    }

    func outskirts(_ model: Model, marking: ((Range<Int>) -> Void)? = nil) {
        let paving = stone*1.163
        let industrial = model == .shikumen || model == .hillside || model.rawValue >= Model.steam.rawValue
        for s in sides {
            yard(0,s*3.56,0.39,1.20,paving,0.011)
            yard(s*3.56,0,1.20,0.30,paving*0.96,0.009)
            yard(s*2.91,-0.12,0.22,5.40,paving*0.89)
            yard(s*1.58,-2.93,2.85,0.19,paving*0.94,0.005)
            yard(s*2.02,2.94,1.80,0.18,paving*0.92,0.005)
            if detail && model != .pasture && model != .souk && model != .walledMarket {
                tree(s*3.411,2.748,0.563,evergreen:model == .timber || model == .highland)
                tree(s*3.542,-2.715,0.489,evergreen:true)
            }
        }
        if model == .walledMarket { marketWalls(); return }
        if model == .courtyardBlocks { courtyardBlocks(); return }
        for s in sides {
            bay(s*1.382,-3.543)
            frontage(model,left:s < 0, marking: s < 0 ? marking : nil)
            bay(s*3.534,-1.381,turn:s)
            if industrial {
                if model == .hillside { arcade(1.917,0,3) }
                else if model == .shikumen { terrace(0,0,2.04,4) }
                else { shop(-0.21,0,1.526,0.71,0.414,brick,floors:2); block(0.767,0,0,0.373,0.581,0.298,stone) }
            } else if model == .pasture || model == .stepwell || model == .terraces {
                stalls(wood)
            } else {
                tenements(0.718,s < 0 ? slate : beam,timber:model == .timber || model == .kura)
            }
            bay(s*3.513,1.374,turn:s)
            if model == .shikumen || model == .textile || model == .freight { mill(0,0,1.938,0.691,0.307,4) }
            else if s < 0 && !industrial { stalls(green) }
            else {
                let color = model == .souk || model == .highland ? limestone : clay
                shop(-0.428,0,1.136,0.689,0.302,color,roof:industrial ? nil : slate)
                shop(0.737,-0.066,0.541,0.517,0.397,stone,roof:industrial ? nil : beam)
            }
            bay(s*1.997,3.462)
            axis = P(-1,0,0)
            if industrial {
                shop(0,0,1.023,0.687,0.313,limestone,roof:model == .hillside ? clay : nil)
            } else {
                shop(0,0,0.961,0.607,0.302,clay,roof:model == .timber ? beam : slate)
            }
        }
    }
}
