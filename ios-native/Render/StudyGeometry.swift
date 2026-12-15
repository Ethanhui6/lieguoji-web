import Foundation

/// Hand-fitted Blender exports. They only replace a drawn part at the same
/// placement. Nothing in here can change a city, road, unit or simulation tick.
enum StudyKind: Int, CaseIterable, Sendable {
    case foot, gate, dome, wharf, cathedral, mosque, temple
    case tenshu, geunjeongjeon, shikhara, angkor, nordicHall, orduPalace
    case potala, andesSun, teocalli
    case imperialHall, onionCathedral
    case heavyCavalry, horseArcher, westFoot, islamicFoot
    case junkWarship, galleon, tank, battleship
    case mountainFort, clockTower
    case samurai, archer, warElephant
    case rifleman, armoredCar, merchantShip
    case pagoda, republicanHall
    case guildTower, lighthouse
    case halberdier, musketeer, fieldCannon
    case steamTransport, steppeIndianFoot, harborPier
    case islamicBazaar, classicalForum, eastAsianKura, industrialStation

    var name: String {
        switch self {
        case .foot: return "foot"
        case .gate: return "gate"
        case .dome: return "dome"
        case .wharf: return "wharf"
        case .cathedral: return "cathedral"
        case .mosque: return "mosque"
        case .temple: return "temple"
        case .tenshu: return "tenshu"
        case .geunjeongjeon: return "geunjeongjeon"
        case .shikhara: return "shikhara"
        case .angkor: return "angkor"
        case .nordicHall: return "nordic_hall"
        case .orduPalace: return "ordu_palace"
        case .potala: return "potala"
        case .andesSun: return "andes_sun"
        case .teocalli: return "teocalli"
        case .imperialHall: return "imperial_hall"
        case .onionCathedral: return "onion_cathedral"
        case .heavyCavalry: return "heavy_cavalry"
        case .horseArcher: return "horse_archer"
        case .westFoot: return "west_foot"
        case .islamicFoot: return "islamic_foot"
        case .junkWarship: return "junk_warship"
        case .galleon: return "galleon"
        case .tank: return "tank"
        case .battleship: return "battleship"
        case .mountainFort: return "mountain_fort"
        case .clockTower: return "clock_tower"
        case .samurai: return "samurai"
        case .archer: return "archer"
        case .warElephant: return "war_elephant"
        case .rifleman: return "rifleman"
        case .armoredCar: return "armored_car"
        case .merchantShip: return "merchant_ship"
        case .pagoda: return "pagoda"
        case .republicanHall: return "republican_hall"
        case .guildTower: return "guild_tower"
        case .lighthouse: return "lighthouse"
        case .halberdier: return "halberdier"
        case .musketeer: return "musketeer"
        case .fieldCannon: return "field_cannon"
        case .steamTransport: return "steam_transport"
        case .steppeIndianFoot: return "steppe_indian_foot"
        case .harborPier: return "harbor_pier"
        case .islamicBazaar: return "islamic_bazaar"
        case .classicalForum: return "classical_forum"
        case .eastAsianKura: return "east_asian_kura"
        case .industrialStation: return "industrial_station"
        }
    }

    static func building(slot: Int) -> Self? {
        guard slot % 2 == 1 else { return nil }
        switch slot / 2 {
        case 3: return .gate
        case SettlementArchitecture.Model.bund.id: return .dome
        case SettlementArchitecture.Model.victoria.id: return .clockTower
        case SettlementArchitecture.Model.hillFort.id: return .mountainFort
        case SettlementArchitecture.Model.eastGuild.id: return .pagoda
        case SettlementArchitecture.Model.republican.id: return .republicanHall
        case SettlementArchitecture.Model.guildhall.id: return .guildTower
        case SettlementArchitecture.Model.coastalDepot.id: return .lighthouse
        case SettlementArchitecture.Model.souk.id: return .islamicBazaar
        case SettlementArchitecture.Model.basilica.id: return .classicalForum
        case SettlementArchitecture.Model.kura.id: return .eastAsianKura
        case SettlementArchitecture.Model.steam.id: return .industrialStation
        case SettlementArt.coast: return .wharf
        case SettlementArchitecture.Model.capitalWestern.id: return .cathedral
        case SettlementArchitecture.Model.capitalIslamic.id: return .mosque
        case SettlementArchitecture.Model.capitalClassical.id: return .temple
        case SettlementArchitecture.Model.capitalJapanese.id: return .tenshu
        case SettlementArchitecture.Model.capitalKorean.id: return .geunjeongjeon
        case SettlementArchitecture.Model.capitalIndian.id: return .shikhara
        case SettlementArchitecture.Model.capitalSoutheastAsia.id: return .angkor
        case SettlementArchitecture.Model.capitalNordic.id: return .nordicHall
        case SettlementArchitecture.Model.capitalSlavic.id: return .onionCathedral
        case SettlementArchitecture.Model.capitalSteppe.id: return .orduPalace
        case SettlementArchitecture.Model.capitalTibetan.id: return .potala
        case SettlementArchitecture.Model.capitalInca.id: return .andesSun
        case SettlementArchitecture.Model.capitalAztec.id: return .teocalli
        default: return nil
        }
    }

    static func buildings(slot: Int) -> [Self] {
        guard slot % 2 == 1 else { return [] }
        if slot / 2 == 3 { return [.gate, .imperialHall] }
        return building(slot: slot).map { [$0] } ?? []
    }

    /// Inverse of the linear scale applied in `place(_:)` so LGM2 normals stay unit-accurate.
    var normalInverseScale: SIMD3<Float> {
        switch self {
        case .dome: return SIMD3(1 / 2.05, 1 / 2.80, 1 / 2.05)
        case .wharf: return SIMD3(1 / 1.06, 1 / 0.85, 1)
        case .cathedral: return SIMD3(1 / 1.66, 1 / 1.58, 1 / 1.58)
        case .temple: return SIMD3(1 / 1.54, 1 / 1.24, 1 / 1.54)
        case .tenshu: return SIMD3(1 / 1.72, 1 / 1.72, 1 / 1.60)
        case .shikhara: return SIMD3(1 / 1.66, 1 / 1.38, 1 / 1.56)
        case .nordicHall: return SIMD3(1 / 1.72, 1 / 1.68, 1 / 1.55)
        case .andesSun: return SIMD3(1 / 1.72, 1 / 1.56, 1 / 1.72)
        case .teocalli: return SIMD3(1 / 1.58, 1 / 1.46, 1 / 1.60)
        case .imperialHall: return SIMD3(1 / 1.90, 1 / 2.02, 1 / 1.94)
        case .onionCathedral: return SIMD3(1 / 1.58, 1 / 1.58, 1 / 1.60)
        case .mountainFort: return SIMD3(1 / 1.76, 1 / 1.38, 1 / 1.18)
        case .clockTower: return SIMD3(1 / 0.66, 1 / 0.66, 1 / 1.36)
        default: return SIMD3(1, 1, 1)
        }
    }

    static let footKey = FieldMiniatures.Key(family: 0, kind: .infantry)
    static let maxFigures = 24
    static let maxTotalFigures = 72

    var isMiniature: Bool {
        switch self {
        case .foot, .heavyCavalry, .horseArcher, .westFoot, .islamicFoot,
             .junkWarship, .galleon, .tank, .battleship,
             .samurai, .archer, .warElephant,
             .rifleman, .armoredCar, .merchantShip,
             .halberdier, .musketeer, .fieldCannon,
             .steamTransport, .steppeIndianFoot, .harborPier:
            return true
        default: return false
        }
    }

    static func acceptsFoot(_ key: FieldMiniatures.Key, unit: String, era: String) -> Bool {
        key == footKey && unit == "Infantry" && (era.isEmpty || era == "antiquity" || era == "medieval")
    }

    static func miniature(for key: FieldMiniatures.Key, unit: String, era: String) -> StudyKind? {
        if acceptsFoot(key, unit: unit, era: era) { return .foot }
        if key.kind == .pier || key.kind == .beacon { return .harborPier }
        if unit == "FieldArtillery" || unit == "HeavyArtillery" || (era == "gunpowder" && key.kind == .crossbow) {
            return .fieldCannon
        }
        if key.family >= 16 {
            switch key.kind {
            case .tracked: return .tank
            case .fleet: return .battleship
            case .transport, .merchant: return .steamTransport
            case .motor, .scout: return .armoredCar
            case .infantry, .spear, .shield, .elite, .archer, .crossbow: return .rifleman
            default: return nil
            }
        }
        let ancient = era.isEmpty || era == "antiquity" || era == "medieval"
        if key.kind == .merchant || key.kind == .transport {
            return (ancient || era == "gunpowder") ? .merchantShip : nil
        }
        if key.kind == .fleet {
            if ancient && [0, 4, 13, 15].contains(key.family) { return .junkWarship }
            if (ancient || era == "gunpowder") && [1, 5, 6, 7, 14].contains(key.family) { return .galleon }
            return nil
        }
        if era == "gunpowder" {
            switch key.kind {
            case .heavy, .cavalry: return .heavyCavalry
            case .horseArcher: return .horseArcher
            case .infantry, .spear, .shield, .elite, .archer: return .musketeer
            default: return nil
            }
        }
        if unit == "LineInfantry" || unit == "MatchlockAshigaru" || unit == "Streltsy" {
            return .musketeer
        }
        guard ancient else { return nil }
        switch key.kind {
        case .heavy, .cavalry:
            return .heavyCavalry
        case .horseArcher:
            return .horseArcher
        case .archer, .crossbow:
            return .archer
        case .elephant:
            return .warElephant
        case .spear:
            return .halberdier
        case .infantry, .shield, .elite:
            if key.family == 0 { return .halberdier }
            if [1, 6, 7, 14].contains(key.family) { return .westFoot }
            if [4, 15].contains(key.family) { return .samurai }
            if key.family == 5 { return .islamicFoot }
            if [8, 9, 10, 11, 12, 13].contains(key.family) { return .steppeIndianFoot }
            return nil
        default:
            return nil
        }
    }

    // The gate's standard opening is only 22% of its source width. Scale the
    // jambs separately so the original 0.62 road and its line of lamps stay clear.
    func place(_ v: inout PalaceMesh.Vertex) {
        let p = v.site
        switch self {
        case .foot: break // packed with the soles and heading of the native unit
        case .gate:
            let x = abs(p.x)
            // Keep the piers on the original 1.22 by 0.58 stone bed.
            // Only the eaves may project beyond it.
            let overhang = min(1,max(0,(p.z-0.32) / 0.083))
            let span = min(x,0.11) * 2.9 + max(0,x - 0.11) * (0.74 + overhang*0.58)
            let depth = p.y * (0.572 + overhang*0.288)
            v.site = SIMD4(p.x < 0 ? -span : span, 3.52 + depth, 0.02 + p.z*1.94, p.w)
        case .dome:
            // Front edge meets the quay-facing limestone landing at y = 2.06.
            v.site = SIMD4(1.43 + p.x*2.05, 1.31 + p.y*2.80, p.z*2.05, p.w)
        case .wharf:
            // The arm may overhang the water. All feet stand on the right of
            // the stone deck, leaving its gangway on x = 0 untouched.
            v.site = SIMD4(0.94 + p.x*1.06, -0.414 + p.y*0.85, 0.105 + p.z, p.w)
        case .cathedral:
            // Rests flush on the CapitalWestern stepped parvis terrace (z = 0.208, y = -1.76, 2.24x1.88).
            v.site = SIMD4(p.x * 1.66, -1.78 + p.y * 1.58, 0.206 + p.z * 1.58, p.w)
        case .mosque:
            // Rests flush on the north sanctuary terrace of CapitalIslamic (z = 0.198, behind the Sahn courtyard).
            v.site = SIMD4(p.x * 1.96, -2.18 + p.y * 1.96, 0.196 + p.z * 1.96, p.w)
        case .temple:
            // Rests flush on the CapitalClassical Acropolis crepidoma top tier (z = 0.368, 1.94x1.54).
            v.site = SIMD4(p.x * 1.54, -1.90 + p.y * 1.24, 0.366 + p.z * 1.54, p.w)
        case .tenshu:
            // Rests flush on the CapitalJapanese Honmaru Ishigaki plateau (z = 0.220, 2.20x1.86).
            v.site = SIMD4(p.x * 1.72, -1.86 + p.y * 1.72, 0.218 + p.z * 1.60, p.w)
        case .geunjeongjeon:
            // Rests flush on the CapitalKorean Woldae royal forecourt terrace (z = 0.240, 2.30x1.74).
            v.site = SIMD4(p.x * 1.92, -1.86 + p.y * 1.92, 0.238 + p.z * 1.92, p.w)
        case .shikhara:
            // Rests flush on the CapitalIndian sandstone Jagati sanctuary platform (z = 0.240, 2.20x1.78).
            v.site = SIMD4(p.x * 1.66, -1.88 + p.y * 1.38, 0.238 + p.z * 1.56, p.w)
        case .angkor:
            // Rests flush on the CapitalSoutheastAsia cruciform gallery plinth (z = 0.220, 2.24x1.84).
            v.site = SIMD4(p.x * 1.80, -1.88 + p.y * 1.80, 0.218 + p.z * 1.80, p.w)
        case .nordicHall:
            // Rests flush on the CapitalNordic granite Thing citadel terrace (z = 0.220, 2.22x1.82).
            v.site = SIMD4(p.x * 1.72, -1.86 + p.y * 1.68, 0.218 + p.z * 1.55, p.w)
        case .orduPalace:
            // Rests flush on the CapitalSteppe octagonal marble khaganate dais (z = 0.220, radius 1.22).
            v.site = SIMD4(p.x * 1.66, -1.86 + p.y * 1.66, 0.218 + p.z * 1.66, p.w)
        case .potala:
            // Rests flush on the CapitalTibetan Marpo Ri top terrace (z = 0.300, 2.04x1.66).
            v.site = SIMD4(p.x * 1.88, -1.88 + p.y * 1.88, 0.298 + p.z * 1.88, p.w)
        case .andesSun:
            // Rests flush on the CapitalInca Andenes top granite tier (z = 0.300, 1.92x1.54).
            v.site = SIMD4(p.x * 1.72, -1.88 + p.y * 1.56, 0.298 + p.z * 1.72, p.w)
        case .teocalli:
            // Rests flush on the CapitalAztec Sacred Precinct terrace (z = 0.220, 2.24x1.84).
            v.site = SIMD4(p.x * 1.58, -1.88 + p.y * 1.46, 0.218 + p.z * 1.60, p.w)
        case .imperialHall:
            // Rests flush on the PalaceMesh north court stone pavement (z = 0.060, clear of side halls ±0.955 and foregate y = -0.66).
            v.site = SIMD4(p.x * 1.90, -1.96 + p.y * 2.02, 0.058 + p.z * 1.94, p.w)
        case .onionCathedral:
            // Rests flush on the CapitalSlavic Red-Square sanctuary terrace (z = 0.220, 2.24x1.84) with circular onion domes.
            v.site = SIMD4(p.x * 1.58, -1.86 + p.y * 1.58, 0.218 + p.z * 1.60, p.w)
        case .heavyCavalry:
            // Scaled to match native FieldMiniatures heavy cavalry length (~1.36) and rider height.
            v.site = SIMD4(p.x * 1.36, p.y * 1.36, p.z * 1.36, p.w)
        case .horseArcher:
            // Agile steppe mounted archer scaled to native horse proportions (~1.34).
            v.site = SIMD4(p.x * 1.34, p.y * 1.34, p.z * 1.34, p.w)
        case .westFoot:
            // European knightly foot soldier scaled to match native infantry height (~1.00–1.12).
            v.site = SIMD4(p.x * 1.12, p.y * 1.12, p.z * 1.12, p.w)
        case .islamicFoot:
            // Oasis turbaned scimitar guard scaled flush with native infantry height (~1.12).
            v.site = SIMD4(p.x * 1.04, p.y * 1.04, p.z * 1.04, p.w)
        case .junkWarship:
            // Multi-masted East Asian tower-ship scaled to match native fleet length (~1.52).
            v.site = SIMD4(p.x * 1.52, p.y * 1.52, p.z * 1.52, p.w)
        case .galleon:
            // Three-masted full-rigged galleon scaled to match native fleet length (~1.54).
            v.site = SIMD4(p.x * 1.54, p.y * 1.54, p.z * 1.54, p.w)
        case .tank:
            // Modern tracked main battle tank scaled to match native armored vehicle footprint (~1.48).
            v.site = SIMD4(p.x * 1.48, p.y * 1.48, p.z * 1.48, p.w)
        case .battleship:
            // Steel twin-turret battleship scaled to match native modern warship silhouette (~1.58).
            v.site = SIMD4(p.x * 1.58, p.y * 1.58, p.z * 1.58, p.w)
        case .mountainFort:
            // Rests flush on the .hillFort upper stone terrace (-1.403, -1.833, z = 0.412, 1.91x0.989).
            v.site = SIMD4(-1.403 + p.x * 1.76, -1.853 + p.y * 1.38, 0.410 + p.z * 1.18, p.w)
        case .clockTower:
            // Rests flush on the .victoria granite clock-tower plinth (-0.936, 1.612, z = 0.155, 0.78x0.74).
            v.site = SIMD4(-0.936 + p.x * 0.66, 1.612 + p.y * 0.66, 0.152 + p.z * 1.36, p.w)
        case .samurai:
            // Sengoku O-yoroi samurai scaled to match native elite infantry stature (~1.12) with tall sashimono.
            v.site = SIMD4(p.x * 1.12, p.y * 1.12, p.z * 1.12, p.w)
        case .archer:
            // Ancient composite-bow archer scaled flush with native foot soldiers (~1.08).
            v.site = SIMD4(p.x * 1.08, p.y * 1.08, p.z * 1.08, p.w)
        case .warElephant:
            // South/Southeast Asian armored war elephant with howdah scaled to imposing battlefield stature (~1.62).
            v.site = SIMD4(p.x * 1.62, p.y * 1.62, p.z * 1.62, p.w)
        case .rifleman:
            // WW1/WW2/Modern steel-helmeted rifleman scaled cleanly to native infantry stature (~1.10).
            v.site = SIMD4(p.x * 1.10, p.y * 1.10, p.z * 1.10, p.w)
        case .armoredCar:
            // Six-wheel motorized armored reconnaissance car scaled alongside native armor (~1.42).
            v.site = SIMD4(p.x * 1.42, p.y * 1.42, p.z * 1.42, p.w)
        case .merchantShip:
            // Deep-water billowing merchant/transport caravel scaled slightly below capital warships (~1.44).
            v.site = SIMD4(p.x * 1.44, p.y * 1.44, p.z * 1.44, p.w)
        case .pagoda:
            // Seven-story octagonal pagoda centred in the NW .eastGuild frontage (-1.382, -3.623), clear of side shops (±0.638).
            v.site = SIMD4(-1.382 + p.x * 1.46875, -3.623 + p.y * 1.46875, p.z * 1.46875, p.w)
        case .republicanHall:
            // Nanjing Republican Revival grand municipal hall centred on the .republican main lot (-1.44, -1.923, 1.94x0.86x1.15).
            v.site = SIMD4(-1.44 + p.x * 1.94, -1.923 + p.y * 1.94, p.z * 1.94, p.w)
        case .guildTower:
            // Medieval Gothic guild belfry centred on the .guildhall NW lot tower (-0.640, -3.543, 0.48x0.48x1.44).
            v.site = SIMD4(-0.640 + p.x * 1.2857143, -3.543 + p.y * 1.2857143, p.z * 1.2857143, p.w)
        case .lighthouse:
            // Fortified stone coastal lighthouse & keeper watchhouse flush on the .coastalDepot west terrace (-1.41, -1.87, z = 0.227).
            v.site = SIMD4(-1.41 + p.x * 1.78, -1.87 + p.y * 1.78, 0.226 + p.z * 1.78, p.w)
        case .halberdier:
            // Global polearm/halberdier scaled flush with native foot soldiers (~1.12) and towering halberd silhouette.
            v.site = SIMD4(p.x * 1.12, p.y * 1.12, p.z * 1.12, p.w)
        case .musketeer:
            // Global gunpowder-era matchlock/flintlock musketeer scaled to crisp infantry proportions (~1.14).
            v.site = SIMD4(p.x * 1.14, p.y * 1.14, p.z * 1.14, p.w)
        case .fieldCannon:
            // Global wheeled bronze field artillery & crewman scaled to commanding artillery stature (~1.44).
            v.site = SIMD4(p.x * 1.44, p.y * 1.44, p.z * 1.44, p.w)
        case .steamTransport:
            // Industrial/modern twin-funnel steel troopship scaled alongside naval cruisers (~1.54).
            v.site = SIMD4(p.x * 1.54, p.y * 1.54, p.z * 1.54, p.w)
        case .steppeIndianFoot:
            // Global steppe, South Asian, highland & Americas curved-saber infantryman (~1.12).
            v.site = SIMD4(p.x * 1.12, p.y * 1.12, p.z * 1.12, p.w)
        case .harborPier:
            // Universal coastal ashlar quay, customs warehouse, jib crane & beacon lighthouse (~1.50).
            v.site = SIMD4(p.x * 1.50, p.y * 1.50, p.z * 1.50, p.w)
        case .islamicBazaar, .classicalForum, .eastAsianKura, .industrialStation:
            // Global outer-ward civilization & era landmarks centred flush on the NW frontage bay (-1.382, -3.543, 1.90x0.76).
            v.site = SIMD4(-1.382 + p.x * 1.90, -3.543 + p.y * 1.90, p.z * 1.90, p.w)
        }
    }
}

/// A single replaceable triangle-list vertex span inside a settlement mesh.
struct StudyReplacement: Equatable, Sendable {
    let kind: StudyKind
    let span: Range<Int>
}

struct StudyGeometry {
    typealias Vertex = PalaceMesh.Vertex
    static let lgm1Magic: Int = 0x314d474c
    static let lgm2Magic: Int = 0x324d474c
    let vertices: [Vertex]
    /// Packed snorm8x3 outward smooth normal ([-127, 127]) + unorm7 glossiness ([0, 127]).
    let normals: [SIMD4<Int8>]
    let indices: [UInt16]
    var byteCount: Int {
        vertices.count * (MemoryLayout<Vertex>.stride + MemoryLayout<SIMD4<Int8>>.stride)
            + indices.count * 2
    }

    /// LGM1 / LGM2 are bounded, little-endian indexed meshes. Only bundled files are
    /// permitted. Never bind bytes before validating layout, floats and indices.
    init?(_ data: Data, kind: StudyKind) {
        guard data.count >= 16, data.count <= 320 * 1024,
              MemoryLayout<Vertex>.stride == 32,
              MemoryLayout<SIMD4<Int8>>.stride == 4 else { return nil }
        let header = data.withUnsafeBytes { raw in
            (0..<4).map { Int(UInt32(littleEndian: raw.loadUnaligned(fromByteOffset:$0*4, as:UInt32.self))) }
        }
        let magic = header[0], n = header[2], count = header[3]
        let isLGM2: Bool
        if magic == Self.lgm1Magic {
            isLGM2 = false
        } else if magic == Self.lgm2Magic {
            isLGM2 = true
        } else {
            return nil
        }
        let normalBytes = isLGM2 ? n * 4 : 0
        guard header[1] == kind.rawValue,
              n >= 3, n <= 6600, count > 0, count <= 18_000, count.isMultiple(of:3),
              16 + n*32 + normalBytes + count*2 == data.count else { return nil }
        var points: [Vertex] = []
        var packedNormals: [SIMD4<Int8>] = []
        var corners: [UInt16] = []
        points.reserveCapacity(n+100)
        if isLGM2 { packedNormals.reserveCapacity(n+100) }
        corners.reserveCapacity(count+100)
        let valid = data.withUnsafeBytes { raw -> Bool in
            for i in 0..<n {
                let start = 16 + i*32
                let p = raw.loadUnaligned(fromByteOffset:start, as:SIMD4<Float>.self)
                let c = raw.loadUnaligned(fromByteOffset:start+16, as:SIMD4<Float>.self)
                guard abs(p.x) <= 0.501, abs(p.y) <= 0.86, (0...1.15).contains(p.z),
                      (0...1.05).contains(p.w), !kind.isMiniature || p.w == 0,
                      (0...1).contains(c.x), (0...1).contains(c.y), (0...1).contains(c.z),
                      (-1...0).contains(c.w), kind.isMiniature || c.w == 0 else { return false }
                var vertex = Vertex(site:p, paint:c)
                kind.place(&vertex)
                points.append(vertex)
            }
            if isLGM2 {
                let normalBase = 16 + n*32
                let invScale = kind.normalInverseScale
                for i in 0..<n {
                    let rawN = raw.loadUnaligned(fromByteOffset:normalBase + i*4, as:SIMD4<Int8>.self)
                    guard rawN.w >= 0 else { return false }
                    var nf = SIMD3<Float>(Float(rawN.x), Float(rawN.y), Float(rawN.z)) * invScale
                    let len = hypot(hypot(nf.x, nf.y), nf.z)
                    guard len > 0.01 else { return false }
                    nf /= len
                    packedNormals.append(Self.packNormal(nf, gloss: rawN.w))
                }
            }
            let indexBase = 16 + n*32 + normalBytes
            for i in 0..<count {
                let index = raw.loadUnaligned(fromByteOffset:indexBase+i*2, as:UInt16.self)
                guard index < n else { return false }
                corners.append(index)
            }
            return true
        }
        guard valid else { return nil }
        if !isLGM2 || kind == .gate {
            // Reconstruct crease-preserving smooth normals directly in placed geometry space.
            packedNormals = Self.buildSmoothNormals(vertices: points, indices: corners, kind: kind, existingGloss: isLGM2 ? packedNormals : nil)
        }
        let trim = FieldMiniatures.Sculpt()
        switch kind {
        case .foot:
            // Keep the faction-dyed pennant, mounted behind the left shoulder.
            trim.pennant(-0.073,0.088,0.48,0.675,0.309,fork:false)
            // Short brush strokes follow the curvature of the face. The wide
            // helmet shadow stays on the original mesh, not on a flat billboard.
            let ink = SIMD3<Float>(0.225,0.156,0.115)
            for side in [-1,1] as [Float] {
                let shift: Float = side > 0 ? 0.001 : 0
                let a = SIMD3<Float>(0.139+shift,side*0.009,0.986)
                let b = SIMD3<Float>(0.129,side*0.032,0.989)
                trim.face(a,b,b+SIMD3(0,0,0.004),a+SIMD3(0,0,0.005),ink)
                let c = SIMD3<Float>(0.140+shift,side*0.008,0.998)
                let d = SIMD3<Float>(0.128,side*0.033,1.001)
                trim.face(c,d,d+SIMD3(0,0,0.002),c+SIMD3(0,0,0.004),ink*1.42)
            }
            trim.face(SIMD3(0.131,-0.012,0.954),SIMD3(0.131,0.012,0.954),
                      SIMD3(0.131,0.012,0.957),SIMD3(0.131,-0.012,0.957),ink*1.68)
        case .gate:
            // A continuous band of inset timber lattice behind the balcony,
            // measured between the two eaves. Narrow mullions catch the light.
            for side in [-1,1] as [Float] {
                let y: Float = side > 0 ? 3.743 : 3.293
                let wood = PalaceMesh.timber * 1.14
                for i in -3...3 {
                    let x = Float(i)*0.125
                    let light: Float = i.isMultiple(of:2) ? 0.54 : 0.23
                    let ink = SIMD3<Float>(0.20,0.157,0.135)
                    for post in [-1,1] as [Float] {
                        let cx = x + 0.026*post
                        trim.face(SIMD3(cx-0.021,y,1.163),SIMD3(cx+0.021,y,1.163),
                                  SIMD3(cx+0.021,y,1.317),SIMD3(cx-0.021,y,1.317),ink,0,light)
                    }
                }
                trim.block(0,y,1.315,0.935,0.023,0.019,wood)
                trim.block(0,y,1.277,0.918,0.014,0.009,PalaceMesh.ochre*0.86)
            }
            // Paired warm lanterns suspended below the outer eave. Keep the
            // gate centre, wall walk and interior lamp procession open.
            for x in [-0.446,0.446] as [Float] {
                trim.block(x,3.929,0.748,0.017,0.017,0.113,PalaceMesh.timber)
                trim.block(x,3.929,0.660,0.066,0.067,0.091,PalaceMesh.ochre,lamp:1.04)
                trim.block(x,3.929,0.752,0.086,0.083,0.017,PalaceMesh.tile)
                trim.block(x,3.929,0.645,0.072,0.073,0.015,PalaceMesh.timber)
            }
        case .wharf:
            // The outer beam end is at (1.016, 0.31, 0.84). Tackle terminates
            // on the two bindings of a suspended crate, clear of the gangway.
            let cord = FieldMiniatures.wood * 0.68
            trim.block(1.016,0.241,0.453,0.176,0.133,0.139,PalaceMesh.ochre)
            trim.block(1.016,0.241,0.698,0.016,0.016,0.163,cord)
            for x in [0.966,1.066] as [Float] {
                trim.spar(SIMD3(1.016,0.241,0.702),SIMD3(x,0.241,0.592),0.012,cord)
                trim.block(x,0.241,0.451,0.015,0.137,0.144,cord)
            }
        case .dome:
            // Window bays measured on the stone front and both returns. Keep
            // the projecting steps and central portico open, even after mirroring.
            let glass = SIMD3<Float>(0.245,0.337,0.36)
            for side in [-1,1] as [Float] {
                for i in 0..<6 {
                    let front = i < 3
                    let v: Float = [0.206,0.267,0.397,-0.179,-0.066,0.049][i]
                    func point(_ t: Float, _ z: Float) -> SIMD3<Float> {
                        if front {
                            let depth: Float = i == 2 ? 0.128 : 0.126
                            return SIMD3(1.43+side*v*2.05+t,1.31+depth*2.8,z)
                        }
                        return SIMD3(1.43+side*0.485*2.05,1.31+v*2.80+t,z)
                    }
                    func pane(_ a: Float, _ b: Float, _ w: Float, _ glow: Float) {
                        trim.face(point(-w,a),point(w,a),point(w,b),point(-w,b),glass,0,glow)
                    }
                    let light: Float = (i + (side > 0 ? 1 : 0)).isMultiple(of:3) ? 0.50 : 0.21
                    let w: Float = front ? 0.036 : 0.056
                    pane(0.115,0.239,w,light*0.68)
                    pane(0.359,0.543,w,light)
                    pane(0.570,0.680,w,light*0.85)
                }
            }
        case .cathedral:
            // Glowing rose window, twin belfry lancets & overhead belfry/crossing beacons on the Gothic facade.
            let rose = SIMD3<Float>(0.88, 0.36, 0.42)
            let belfry = SIMD3<Float>(0.94, 0.74, 0.36)
            let fy: Float = -1.030
            trim.face(SIMD3(-0.102, fy, 0.76), SIMD3(0.102, fy, 0.76),
                      SIMD3(0.102, fy, 0.96), SIMD3(-0.102, fy, 0.96), rose, 0, 1.05)
            for side in [-1, 1] as [Float] {
                let tx = side * 0.304
                trim.face(SIMD3(tx - 0.034, -1.024, 1.05), SIMD3(tx + 0.034, -1.024, 1.05),
                          SIMD3(tx + 0.034, -1.024, 1.22), SIMD3(tx - 0.034, -1.024, 1.22), belfry, 0, 0.95)
                trim.block(tx, -1.087, 1.24, 0.17, 0.17, 0.055, belfry, lamp: 1.04)
            }
            trim.block(0, -1.78, 1.22, 0.14, 0.14, 0.055, belfry, lamp: 1.02)
            trim.face(SIMD3(-0.090, -1.026, 0.26), SIMD3(0.090, -1.026, 0.26),
                      SIMD3(0.090, -1.026, 0.47), SIMD3(-0.090, -1.026, 0.47), belfry * 0.92, 0, 0.85)
        case .mosque:
            // Warm sanctuary lantern glow in the front Pishtaq Iwan archway and minaret sherefe balconies.
            let amber = SIMD3<Float>(0.95, 0.74, 0.34)
            trim.face(SIMD3(-0.125, -1.585, 0.24), SIMD3(0.125, -1.585, 0.24),
                      SIMD3(0.125, -1.585, 0.62), SIMD3(-0.125, -1.585, 0.62), amber, 0, 0.98)
            for sx in [-1, 1] as [Float] {
                for sy in [-0.275, 0.185] as [Float] {
                    let mx = sx * 0.43 * 1.96, my = -2.18 + sy * 1.96
                    trim.block(mx, my, 1.06, 0.14, 0.14, 0.045, amber, lamp: 1.02)
                }
            }
        case .temple:
            // Warm sacred hearth glow inside the front cella doorway + twin bronze altar tripods visible from overhead.
            let flame = SIMD3<Float>(0.96, 0.73, 0.32)
            trim.face(SIMD3(-0.115, -1.495, 0.50), SIMD3(0.115, -1.495, 0.50),
                      SIMD3(0.115, -1.495, 0.90), SIMD3(-0.115, -1.495, 0.90), flame, 0, 1.04)
            for sx in [-0.54, 0.54] as [Float] {
                trim.block(sx, -1.24, 0.42, 0.11, 0.11, 0.08, flame, lamp: 1.04)
            }
            trim.block(0, -1.90, 1.40, 0.14, 0.14, 0.05, flame, lamp: 0.98)
        case .tenshu:
            // Warm paper-lantern glow at top belvedere veranda, karahafu doorway & overhead watchtower cornice beacons.
            let glow = SIMD3<Float>(0.96, 0.76, 0.36)
            trim.face(SIMD3(-0.15, -1.66, 1.38), SIMD3(0.15, -1.66, 1.38),
                      SIMD3(0.15, -1.66, 1.54), SIMD3(-0.15, -1.66, 1.54), glow, 0, 1.04)
            trim.face(SIMD3(-0.12, -1.16, 0.42), SIMD3(0.12, -1.16, 0.42),
                      SIMD3(0.12, -1.16, 0.58), SIMD3(-0.12, -1.16, 0.58), glow * 0.94, 0, 0.94)
            trim.block(0, -1.86, 1.50, 0.26, 0.22, 0.055, glow, lamp: 1.04)
            for sx in [-0.76, 0.76] as [Float] {
                trim.block(sx, -1.14, 0.26, 0.10, 0.10, 0.10, glow, lamp: 1.05)
                trim.block(sx, -2.54, 0.26, 0.10, 0.10, 0.10, glow, lamp: 0.98)
            }
        case .geunjeongjeon:
            // Warm golden lattice lantern light across south throne-hall facade + overhead courtyard bronze braziers.
            let glow = SIMD3<Float>(0.95, 0.76, 0.38)
            trim.face(SIMD3(-0.46, -1.42, 0.62), SIMD3(0.46, -1.42, 0.62),
                      SIMD3(0.46, -1.42, 0.84), SIMD3(-0.46, -1.42, 0.84), glow, 0, 1.02)
            for sx in [-0.66, 0.66] as [Float] {
                trim.block(sx, -1.16, 0.28, 0.11, 0.11, 0.09, glow, lamp: 1.04)
            }
            trim.block(0, -1.86, 1.46, 0.20, 0.12, 0.05, glow, lamp: 0.96)
        case .shikhara:
            // Warm sanctuary diya oil-lamp glow inside mandapa entrance + overhead terrace diya beacons & shikhara crown.
            let glow = SIMD3<Float>(0.98, 0.74, 0.30)
            trim.face(SIMD3(-0.16, -1.20, 0.44), SIMD3(0.16, -1.20, 0.44),
                      SIMD3(0.16, -1.20, 0.68), SIMD3(-0.16, -1.20, 0.68), glow, 0, 1.04)
            for sx in [-0.82, 0.82] as [Float] {
                for sy in [-1.14, -2.56] as [Float] {
                    trim.block(sx, sy, 0.28, 0.11, 0.11, 0.09, glow, lamp: 1.05)
                }
            }
            trim.block(0, -1.52, 0.98, 0.18, 0.18, 0.06, glow, lamp: 1.02)
        case .angkor:
            // Warm sanctuary lantern glow at south gopura entrance + overhead lotus-tower & terrace fire basins.
            let glow = SIMD3<Float>(0.96, 0.75, 0.32)
            trim.face(SIMD3(-0.14, -1.18, 0.52), SIMD3(0.14, -1.18, 0.52),
                      SIMD3(0.14, -1.18, 0.76), SIMD3(-0.14, -1.18, 0.76), glow, 0, 1.02)
            for sx in [-0.68, 0.68] as [Float] {
                trim.block(sx, -1.16, 0.26, 0.11, 0.11, 0.09, glow, lamp: 1.04)
            }
            trim.block(0, -1.88, 1.48, 0.16, 0.16, 0.06, glow, lamp: 1.02)
        case .nordicHall:
            // Roaring hearth-fire glow inside south stone ring-gate, dragon-gable lantern & overhead ridge/brazier fires.
            let hearth = SIMD3<Float>(0.98, 0.66, 0.22)
            trim.face(SIMD3(-0.12, -1.08, 0.28), SIMD3(0.12, -1.08, 0.28),
                      SIMD3(0.12, -1.08, 0.48), SIMD3(-0.12, -1.08, 0.48), hearth, 0, 1.04)
            trim.face(SIMD3(-0.09, -1.52, 1.16), SIMD3(0.09, -1.52, 1.16),
                      SIMD3(0.09, -1.52, 1.32), SIMD3(-0.09, -1.52, 1.32), hearth * 0.96, 0, 0.98)
            trim.block(0, -1.86, 1.46, 0.18, 0.18, 0.06, hearth, lamp: 1.05)
            for sx in [-0.74, 0.74] as [Float] {
                trim.block(sx, -1.14, 0.26, 0.12, 0.12, 0.10, hearth, lamp: 1.06)
                trim.block(sx, -2.52, 0.26, 0.10, 0.10, 0.09, hearth, lamp: 0.98)
            }
        case .orduPalace:
            // Khaganate brazier glow at the crimson draped entrance & top gilded toono skylight crown.
            let brazier = SIMD3<Float>(0.98, 0.70, 0.26)
            trim.face(SIMD3(-0.14, -1.26, 0.36), SIMD3(0.14, -1.26, 0.36),
                      SIMD3(0.14, -1.26, 0.64), SIMD3(-0.14, -1.26, 0.64), brazier, 0, 1.04)
            trim.block(0, -1.86, 1.28, 0.26, 0.26, 0.08, brazier, lamp: 1.05)
        case .potala:
            // Butter-lamp window bands across the crimson Red Palace south facade & golden roof beacons.
            let butter = SIMD3<Float>(0.98, 0.76, 0.30)
            trim.face(SIMD3(-0.34, -1.42, 0.96), SIMD3(0.34, -1.42, 0.96),
                      SIMD3(0.34, -1.42, 1.18), SIMD3(-0.34, -1.42, 1.18), butter, 0, 1.04)
            for s in [-1, 1] as [Float] {
                trim.block(s * 0.54, -1.86, 1.12, 0.14, 0.14, 0.05, butter, lamp: 0.98)
            }
            trim.block(0, -1.88, 1.56, 0.22, 0.14, 0.05, butter, lamp: 1.04)
        case .andesSun:
            // Sacred Inti solar doorway glow & gilded rooftop altar brazier on Coricancha.
            let solar = SIMD3<Float>(0.98, 0.74, 0.24)
            trim.face(SIMD3(-0.14, -1.20, 0.42), SIMD3(0.14, -1.20, 0.42),
                      SIMD3(0.14, -1.20, 0.68), SIMD3(-0.14, -1.20, 0.68), solar, 0, 1.04)
            trim.block(0, -1.94, 1.38, 0.20, 0.20, 0.06, solar, lamp: 1.05)
        case .teocalli:
            // Twin summit shrine sacrificial braziers (Tlaloc West & Huitzilopochtli East) + stair torches.
            let torch = SIMD3<Float>(0.98, 0.68, 0.22)
            for sx in [-0.22, 0.22] as [Float] {
                trim.block(sx, -1.68, 1.32, 0.12, 0.12, 0.08, torch, lamp: 1.06)
                trim.block(sx * 1.4, -1.18, 0.42, 0.09, 0.09, 0.08, torch, lamp: 0.98)
            }
        case .imperialHall:
            // Warm palace veranda lanterns, grand throne-hall lattice glow & flanking imperial bronze braziers.
            let imperial = SIMD3<Float>(0.99, 0.78, 0.34)
            trim.face(SIMD3(-0.52, -1.52, 0.64), SIMD3(0.52, -1.52, 0.64),
                      SIMD3(0.52, -1.52, 0.90), SIMD3(-0.52, -1.52, 0.90), imperial, 0, 1.04)
            for sx in [-0.62, 0.62] as [Float] {
                trim.block(sx, -1.32, 0.48, 0.11, 0.11, 0.08, imperial, lamp: 1.05)
                trim.block(sx * 0.72, -1.96, 1.34, 0.12, 0.12, 0.05, imperial, lamp: 0.98)
            }
        case .onionCathedral:
            // Warm candlelit sanctuary portal & overhead golden cupola lanterns visible from tabletop zoom.
            let candle = SIMD3<Float>(0.99, 0.76, 0.32)
            trim.face(SIMD3(-0.14, -1.24, 0.30), SIMD3(0.14, -1.24, 0.30),
                      SIMD3(0.14, -1.24, 0.56), SIMD3(-0.14, -1.24, 0.56), candle, 0, 1.04)
            for sx in [-0.46, 0.46] as [Float] {
                for sy in [-2.28, -1.44] as [Float] {
                    trim.block(sx, sy, 0.92, 0.10, 0.10, 0.05, candle, lamp: 1.02)
                }
            }
            trim.block(0, -1.86, 1.54, 0.12, 0.12, 0.06, candle, lamp: 1.06)
        case .heavyCavalry, .horseArcher, .westFoot, .islamicFoot,
             .junkWarship, .galleon, .tank, .battleship,
             .samurai, .archer, .warElephant,
             .rifleman, .armoredCar, .merchantShip,
             .halberdier, .musketeer, .fieldCannon,
             .steamTransport, .steppeIndianFoot, .harborPier,
             .islamicBazaar, .classicalForum, .eastAsianKura, .industrialStation:
            break
        case .mountainFort:
            // Warm frontier beacon-tower fire braziers and arrow-tower gate lantern visible at night.
            let beacon = SIMD3<Float>(0.99, 0.68, 0.24)
            trim.block(-1.403, -1.853, 1.44, 0.14, 0.10, 0.05, beacon, lamp: 1.04)
            trim.block(-2.02, -1.853, 1.16, 0.12, 0.12, 0.09, beacon, lamp: 1.08)
            trim.block(-0.78, -1.853, 1.04, 0.11, 0.11, 0.08, beacon, lamp: 1.04)
        case .clockTower:
            // Glowing four-faced Victorian clock dials & verdigris cupola harbor beacon at night.
            let dial = SIMD3<Float>(0.99, 0.88, 0.56)
            let cx: Float = -0.936, cy: Float = 1.612
            for side in [-1, 1] as [Float] {
                trim.face(SIMD3(cx - 0.085, cy + side * 0.195, 1.06), SIMD3(cx + 0.085, cy + side * 0.195, 1.06),
                          SIMD3(cx + 0.085, cy + side * 0.195, 1.24), SIMD3(cx - 0.085, cy + side * 0.195, 1.24), dial, 0, 1.06)
                trim.face(SIMD3(cx + side * 0.195, cy - 0.085, 1.06), SIMD3(cx + side * 0.195, cy + 0.085, 1.06),
                          SIMD3(cx + side * 0.195, cy + 0.085, 1.24), SIMD3(cx + side * 0.195, cy - 0.085, 1.24), dial, 0, 1.06)
            }
            trim.block(cx, cy, 1.56, 0.11, 0.11, 0.06, dial, lamp: 1.04)
        case .pagoda:
            // Warm tiered pagoda lantern bays & glowing gilded spire finial visible at night.
            let lantern = SIMD3<Float>(0.99, 0.78, 0.34)
            let px: Float = -1.382, py: Float = -3.623
            for z: Float in [0.34, 0.68, 1.02] {
                trim.face(SIMD3(px - 0.07, py + 0.28, z), SIMD3(px + 0.07, py + 0.28, z),
                          SIMD3(px + 0.07, py + 0.28, z + 0.11), SIMD3(px - 0.07, py + 0.28, z + 0.11), lantern, 0, 1.02)
            }
            trim.block(px, py, 1.62, 0.09, 0.09, 0.06, lantern, lamp: 1.06)
        case .republicanHall:
            // Warm glowing south portico arches, upper hall windows & rooftop cupola lantern at night.
            let glow = SIMD3<Float>(0.99, 0.84, 0.44)
            let hx: Float = -1.44, hy: Float = -1.923
            for dx: Float in [-0.52, 0.0, 0.52] {
                trim.face(SIMD3(hx + dx - 0.11, hy + 0.435, 0.16), SIMD3(hx + dx + 0.11, hy + 0.435, 0.16),
                          SIMD3(hx + dx + 0.11, hy + 0.435, 0.38), SIMD3(hx + dx - 0.11, hy + 0.435, 0.38), glow, 0, 1.02)
            }
            trim.block(hx, hy, 1.13, 0.16, 0.12, 0.06, glow, lamp: 1.04)
        case .guildTower:
            // Glowing four-faced Gothic gilded belfry clock dials & lancet spire lantern at night.
            let dial = SIMD3<Float>(0.99, 0.86, 0.48)
            let gx: Float = -0.640, gy: Float = -3.543
            for side in [-1, 1] as [Float] {
                trim.face(SIMD3(gx - 0.065, gy + side * 0.175, 0.82), SIMD3(gx + 0.065, gy + side * 0.175, 0.82),
                          SIMD3(gx + 0.065, gy + side * 0.175, 0.96), SIMD3(gx - 0.065, gy + side * 0.175, 0.96), dial, 0, 1.04)
                trim.face(SIMD3(gx + side * 0.175, gy - 0.065, 0.82), SIMD3(gx + side * 0.175, gy + 0.065, 0.82),
                          SIMD3(gx + side * 0.175, gy + 0.065, 0.96), SIMD3(gx + side * 0.175, gy - 0.065, 0.96), dial, 0, 1.04)
            }
            trim.block(gx, gy, 1.40, 0.08, 0.08, 0.05, dial, lamp: 1.06)
        case .lighthouse:
            // Warm harbor beacon lantern room & watchhouse window glow visible across dark coastal waters.
            let beacon = SIMD3<Float>(1.0, 0.88, 0.46)
            let lx: Float = -1.16, ly: Float = -1.87
            trim.block(lx, ly, 1.42, 0.22, 0.22, 0.16, beacon, lamp: 1.10)
            trim.face(SIMD3(-1.82, ly + 0.50, 0.40), SIMD3(-1.58, ly + 0.50, 0.40),
                      SIMD3(-1.58, ly + 0.50, 0.56), SIMD3(-1.82, ly + 0.50, 0.56), beacon, 0, 1.02)
        }
        // Append procedural trim (pennants, stained glass, lanterns, cargo) with exact triangle normals.
        let trimVerts = trim.v
        var ti = 0
        while ti + 2 < trimVerts.count {
            let a = trimVerts[ti], b = trimVerts[ti + 1], c = trimVerts[ti + 2]
            let pa = SIMD3<Float>(a.site.x, a.site.y, a.site.z)
            let pb = SIMD3<Float>(b.site.x, b.site.y, b.site.z)
            let pc = SIMD3<Float>(c.site.x, c.site.y, c.site.z)
            let u = pb - pa, v = pc - pa
            let cross = SIMD3<Float>(u.y * v.z - u.z * v.y, u.z * v.x - u.x * v.z, u.x * v.y - u.y * v.x)
            let len = hypot(hypot(cross.x, cross.y), cross.z)
            let nrm = len > 1e-8 ? cross / len : SIMD3<Float>(0, 0, 1)
            for vertex in [a, b, c] {
                let gloss: Int8 = vertex.site.w > 0.05 ? 0 : 42
                corners.append(UInt16(points.count))
                points.append(vertex)
                packedNormals.append(Self.packNormal(nrm, gloss: gloss))
            }
            ti += 3
        }
        vertices = points
        normals = packedNormals
        indices = corners
    }

    static func packNormal(_ n: SIMD3<Float>, gloss: Int8) -> SIMD4<Int8> {
        let len = hypot(hypot(n.x, n.y), n.z)
        let u = len > 1e-6 ? n / len : SIMD3<Float>(0, 0, 1)
        func q(_ v: Float) -> Int8 { Int8(max(-127, min(127, Int((v * 127).rounded())))) }
        return SIMD4<Int8>(q(u.x), q(u.y), q(u.z), max(0, gloss))
    }

    private struct PosBucket: Hashable {
        let x: Int32
        let y: Int32
        let z: Int32
    }

    /// Reconstructs smooth area-weighted vertex normals across welded positions while
    /// preserving hard architectural creases (> ~53 deg dihedral) and inferring material gloss.
    private static func buildSmoothNormals(
        vertices: [Vertex],
        indices: [UInt16],
        kind: StudyKind,
        existingGloss: [SIMD4<Int8>]?
    ) -> [SIMD4<Int8>] {
        let n = vertices.count
        var local = [SIMD3<Float>](repeating: .zero, count: n)
        var t = 0
        while t + 2 < indices.count {
            let ia = Int(indices[t]), ib = Int(indices[t + 1]), ic = Int(indices[t + 2])
            let pa = vertices[ia].site, pb = vertices[ib].site, pc = vertices[ic].site
            let ux = pb.x - pa.x, uy = pb.y - pa.y, uz = pb.z - pa.z
            let vx = pc.x - pa.x, vy = pc.y - pa.y, vz = pc.z - pa.z
            let fn = SIMD3<Float>(uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx)
            local[ia] += fn
            local[ib] += fn
            local[ic] += fn
            t += 3
        }
        var unitLocal = [SIMD3<Float>](repeating: SIMD3<Float>(0, 0, 1), count: n)
        var buckets = [PosBucket: [Int]]()
        buckets.reserveCapacity(n)
        for i in 0..<n {
            let v = local[i]
            let len = hypot(hypot(v.x, v.y), v.z)
            if len > 1e-9 { unitLocal[i] = v / len }
            let p = vertices[i].site
            let key = PosBucket(
                x: Int32((p.x * 2000).rounded()),
                y: Int32((p.y * 2000).rounded()),
                z: Int32((p.z * 2000).rounded())
            )
            buckets[key, default: []].append(i)
        }
        var out = [SIMD4<Int8>]()
        out.reserveCapacity(n)
        let creaseCos: Float = 0.60
        for i in 0..<n {
            let p = vertices[i].site
            let key = PosBucket(
                x: Int32((p.x * 2000).rounded()),
                y: Int32((p.y * 2000).rounded()),
                z: Int32((p.z * 2000).rounded())
            )
            let ref = unitLocal[i]
            var acc = local[i]
            if let siblings = buckets[key], siblings.count > 1 {
                for j in siblings where j != i {
                    let other = unitLocal[j]
                    if ref.x * other.x + ref.y * other.y + ref.z * other.z >= creaseCos {
                        acc += local[j]
                    }
                }
            }
            let gloss: Int8 = existingGloss?[i].w ?? inferGloss(vertex: vertices[i], normal: ref, kind: kind)
            out.append(packNormal(acc, gloss: gloss))
        }
        return out
    }

    private static func inferGloss(vertex: Vertex, normal: SIMD3<Float>, kind: StudyKind) -> Int8 {
        if vertex.site.w > 0.05 { return 0 }
        let r = vertex.paint.x, g = vertex.paint.y, b = vertex.paint.z
        let mx = max(r, max(g, b)), mn = min(r, min(g, b))
        let sat = mx > 0.001 ? (mx - mn) / mx : 0
        if kind.isMiniature {
            // Armour & brass gleam; cloth and skin stay matte.
            if vertex.paint.w < -0.1 { return 24 }
            if r > 0.62 && g > 0.44 && b < 0.36 { return 108 } // brass buckle/crest
            if b >= r && mx < 0.56 { return 94 }               // iron helm/cuirass
            return 22
        }
        // Glazed ceramic roofs, turquoise/lapis domes, slate tiles & gilded finials.
        if r > 0.66 && g > 0.46 && b < 0.36 && sat > 0.32 { return 112 } // gold/bronze
        if b > r + 0.05 && g > r * 0.85 { return 104 }                   // turquoise/lapis/glazed tile
        if b > r + 0.03 && mx < 0.52 { return 86 }                       // blue slate roof
        if normal.z > 0.45 && vertex.site.z > 0.36 { return 64 }         // sunlit roof slope
        return 26                                                         // carved stone/masonry/timber
    }

    /// Precincts already draw through sorted retained indices. Never cut a
    /// district out of a different plot, even if the source mesh changes.
    static func retainedSpan(_ span: Range<Int>, in kept: [UInt32]) -> Range<Int>? {
        guard !span.isEmpty, let first = kept.firstIndex(of: UInt32(span.lowerBound)),
              first+span.count <= kept.count,
              kept[first+span.count-1] == UInt32(span.upperBound-1) else { return nil }
        return first..<(first+span.count)
    }

    /// Maps all non-overlapping replacement spans for a single mesh into the NW-retained index stream.
    static func retainedSpans(_ spans: [StudyReplacement], in kept: [UInt32]) -> [StudyReplacement] {
        spans.compactMap { entry in
            retainedSpan(entry.span, in: kept).map { StudyReplacement(kind: entry.kind, span: $0) }
        }.sorted { $0.span.lowerBound < $1.span.lowerBound }
    }
}


/// A failed read is a negative hit for the current visit. Ticket mismatch
/// drops late completions after zooming out, closing a world or memory pressure.
struct StudyResidency {
    private var clock = 0
    private var ticket = 0
    private var requests = [StudyKind:(token:Int, last:Int)]()
    private var near = false
    private var pressure = false

    mutating func purge(pressure: Bool = false) {
        requests.removeAll(keepingCapacity:true)
        near = false
        self.pressure = pressure
    }

    mutating func beginFrame(scale: Double, enabled: Bool) {
        if !enabled || scale < 18 {
            if near || pressure { purge() }
            return
        }
        if scale >= 22 && !pressure { near = true }
        guard near else { return }
        clock &+= 1
        for kind in StudyKind.allCases {
            if let time = requests[kind]?.last, clock &- time > 90 { requests[kind] = nil }
        }
    }

    mutating func visit(_ kind: StudyKind) -> Int? {
        guard near else { return nil }
        if requests[kind] != nil {
            requests[kind]?.last = clock
            return nil
        }
        ticket &+= 1
        requests[kind] = (ticket,clock)
        return ticket
    }

    func contains(_ kind: StudyKind) -> Bool { requests[kind] != nil }
    func accepts(_ kind: StudyKind, ticket: Int) -> Bool { requests[kind]?.token == ticket }
    func lastUsed(_ kind: StudyKind) -> Int { requests[kind]?.last ?? Int.min }
    mutating func evict(_ kind: StudyKind) { requests[kind] = nil }

    /// Computes minimal least-recently-used evictions so `incomingBytes` fits inside `budget`.
    /// Active studies drawn in the current frame (`activeMask`) are protected from eviction.
    static func lruEvictions(
        cachedLastUsed: [StudyKind: Int],
        cachedBytes: [StudyKind: Int],
        activeMask: UInt64,
        incomingKind: StudyKind,
        incomingBytes: Int,
        budget: Int
    ) -> [StudyKind]? {
        let currentUsed = cachedBytes.values.reduce(0, +)
        if currentUsed + incomingBytes <= budget { return [] }
        let candidates = cachedBytes.keys
            .filter { kind in
                kind != incomingKind && (activeMask & (UInt64(1) << UInt64(kind.rawValue))) == 0
            }
            .sorted { a, b in
                let la = cachedLastUsed[a] ?? Int.min
                let lb = cachedLastUsed[b] ?? Int.min
                return la != lb ? la < lb : a.rawValue < b.rawValue
            }
        var freed = 0
        var victims: [StudyKind] = []
        for candidate in candidates {
            victims.append(candidate)
            freed += cachedBytes[candidate] ?? 0
            if currentUsed - freed + incomingBytes <= budget {
                return victims
            }
        }
        return nil
    }
}
