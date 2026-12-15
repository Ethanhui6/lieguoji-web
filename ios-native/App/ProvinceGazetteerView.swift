import SwiftUI
import Foundation
import LieguojiCore

/// 反投影后的实测经纬度坐标（仅来源于 `WorldMap` 原始坐标与 `RegionalProjection`，绝不回退旧版经纬度方框）。
struct ProvinceGazetteerCoordinates: Equatable, Sendable {
    let region: HistoricalRegion
    let lon: Double
    let lat: Double
    let fromCitySite: Bool
    var originalSite: HistoricalCityReference? = nil

    static func resolve(
        map: WorldMap,
        province: WorldMeta.Province,
        city: WorldMeta.City?
    ) -> ProvinceGazetteerCoordinates? {
        guard let region = map.meta.regionalMapRegion,
              region != .custom,
              let projection = RegionalProjection(region: region),
              map.width > 1, map.height > 1 else {
            return nil
        }
        let rawX: Double
        let rawY: Double
        let usedCity: Bool
        if let city, city.x.isFinite, city.y.isFinite {
            rawX = Double(city.x)
            rawY = Double(city.y)
            usedCity = true
        } else if province.x.isFinite, province.y.isFinite {
            rawX = Double(province.x)
            rawY = Double(province.y)
            usedCity = false
        } else {
            return nil
        }
        guard let ll = projection.coordinates(
            x: rawX,
            y: rawY,
            width: Double(map.width),
            height: Double(map.height)
        ),
              ll.lon.isFinite,
              ll.lat.isFinite,
              (-180.0...180.0).contains(ll.lon),
              (-90.0...90.0).contains(ll.lat) else {
            return nil
        }
        return ProvinceGazetteerCoordinates(
            region: region,
            lon: ll.lon,
            lat: ll.lat,
            fromCitySite: usedCity,
            originalSite: usedCity ? map.meta.openingReference(province: province, longitude: ll.lon, latitude: ll.lat) : nil
        )
    }
}

/// v42.1.7 州郡方舆地理志：
/// - 严格分层呈现「本局历史归属（随推演变化）」与「现代地理方位 / 古今异名 / 周边山河关港（按实测投影反查）」；
/// - 首次访问 `HistoricalGazetteer.shared` 及所有邻域/异名检索全部离主线程执行；
/// - 自绘、架空、旧画幅或缺资料时稳妥回退，绝不编造伪史实。
struct ProvinceGazetteerView: View {
    let worldID: UUID
    let worldEpoch: Int
    let province: Int
    let provinceName: String
    let year: Int?
    let controllerName: String?
    let legalOwnerName: String?
    let isCapital: Bool
    let coordinates: ProvinceGazetteerCoordinates?

    private struct QueryKey: Equatable, Sendable {
        let worldID: UUID
        let worldEpoch: Int
        let province: Int
        let year: Int?
        let provinceName: String
        let coordinates: ProvinceGazetteerCoordinates?
    }

    private struct PrimaryMatch: Equatable, Sendable {
        let id: String
        let kind: HistoricalGazetteer.Kind
        let eraName: String
        let modernName: String
        let category: String
        let modernRegion: String
        let countryCode: String
        let distanceKm: Double
        let aliases: [String]
    }

    private struct FeatureItem: Identifiable, Equatable, Sendable {
        let id: String
        let kind: HistoricalGazetteer.Kind
        let eraName: String
        let modernName: String
        let category: String
        let distanceKm: Double
    }

    private struct Snapshot: Equatable, Sendable {
        let primary: PrimaryMatch?
        let landforms: [FeatureItem]
        let waters: [FeatureItem]
        let passesAndPorts: [FeatureItem]
        let featureRadiusKm: Double

        var hasAnyFeature: Bool {
            !landforms.isEmpty || !waters.isEmpty || !passesAndPorts.isEmpty
        }
    }

    private enum LoadState: Equatable, Sendable {
        case idle
        case loading
        case unavailable
        case loaded(Snapshot)
    }

    @State private var loadedKey: QueryKey? = nil
    @State private var loadState: LoadState = .idle
    @State private var showingLookup: Bool = false

    private var currentKey: QueryKey {
        QueryKey(
            worldID: worldID,
            worldEpoch: worldEpoch,
            province: province,
            year: year,
            provinceName: provinceName,
            coordinates: coordinates
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                SectionLabel("方舆地理志")
                Spacer(minLength: 4)
                if coordinates != nil, loadState != .unavailable {
                    Button {
                        GameFeel.shared.tap()
                        showingLookup = true
                    } label: {
                        HStack(spacing: 4) {
                            InkIcon(glyph: .search, size: 13, weight: 1.75)
                            Text("查古今异名")
                                .font(Theme.caption)
                                .lineLimit(1)
                        }
                        .foregroundStyle(Theme.tealInk)
                        .padding(.horizontal, 10)
                        .frame(minWidth: 44, minHeight: GiltTokens.Space.minTouch)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("检索古今地名与异名")
                    .padding(.trailing, max(0, Theme.Layout.pageInset - 10))
                }
            }

            if let coords = coordinates {
                Group2 {
                    VStack(alignment: .leading, spacing: 11) {
                        historicalLayer(snapshot: activeSnapshot)
                        Divider2()
                        modernLocationLayer(coords: coords)
                        if case .loaded(let snap) = effectiveState {
                            Divider2()
                            nearbyFeaturesLayer(snap: snap)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            } else {
                fallbackCard
                    .padding(.horizontal, Theme.Layout.pageInset)
            }
        }
        .task(id: currentKey) {
            let key = currentKey
            guard let coords = key.coordinates else {
                loadedKey = key
                loadState = .idle
                return
            }
            if loadedKey != key {
                loadState = .loading
            }
            let worker = Task.detached(priority: .utility) {
                Self.queryGazetteer(
                    coords: coords,
                    provinceName: key.provinceName,
                    year: key.year
                )
            }
            let outcome = await withTaskCancellationHandler(
                operation: { await worker.value },
                onCancel: { worker.cancel() }
            )
            guard !Task.isCancelled else { return }
            loadedKey = key
            loadState = outcome
        }
        .sheet(isPresented: $showingLookup) {
            GazetteerLookupSheet(
                year: year,
                initialSuggestions: lookupSuggestions
            )
            .presentationDetents([.medium, .fraction(0.86)])
            .presentationCornerRadius(Theme.Control.cornerSheet)
            .presentationBackground { MemorialPaper() }
            .presentationDragIndicator(.hidden)
        }
    }

    private var effectiveState: LoadState {
        loadedKey == currentKey ? loadState : (coordinates == nil ? .idle : .loading)
    }

    private var activeSnapshot: Snapshot? {
        if case .loaded(let snap) = effectiveState {
            return snap
        }
        return nil
    }

    private var lookupSuggestions: [String] {
        var list: [String] = []
        let trimmedProv = provinceName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedProv.isEmpty { list.append(trimmedProv) }
        if let primary = activeSnapshot?.primary {
            if !primary.eraName.isEmpty && !list.contains(primary.eraName) {
                list.append(primary.eraName)
            }
            if !primary.modernName.isEmpty && !list.contains(primary.modernName) {
                list.append(primary.modernName)
            }
            for alias in primary.aliases.prefix(2) where !alias.isEmpty && !list.contains(alias) {
                list.append(alias)
            }
        }
        return Array(list.prefix(4))
    }

    // MARK: - 第一层：本局历史归属

    @ViewBuilder
    private func historicalLayer(snapshot: Snapshot?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                PaperTag(text: "历史归属", color: Theme.seal, size: 10.5)
                if let year {
                    Text(Self.yearText(year))
                        .font(Theme.caption)
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink2)
                }
                Spacer(minLength: 4)
                if isCapital {
                    PaperTag(text: "国都", color: Theme.goldDeep, size: 10.5)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(provinceName)
                    .font(Theme.serif(16))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("·")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                Text(controllerName ?? "无主之地")
                    .font(Theme.body)
                    .foregroundStyle(controllerName != nil ? Theme.ink : Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let legalOwnerName, !legalOwnerName.isEmpty {
                Text("本局归属　\(legalOwnerName)")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.seal)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let primary = snapshot?.primary,
               !primary.eraName.isEmpty,
               primary.eraName != provinceName {
                let yearPrefix = year.map { "\(Self.yearText($0))地名　" } ?? "对应地名　"
                Text("\(yearPrefix)\(primary.eraName)\(primary.distanceKm >= 5 ? "（距此\(Self.distanceText(primary.distanceKm))）" : "")")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.tealInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - 第二层：现代地理方位与古今异名

    @ViewBuilder
    private func modernLocationLayer(coords: ProvinceGazetteerCoordinates) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                PaperTag(text: "现代方位", color: Theme.tealInk, size: 10.5)
                Text(coords.region.title)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(coords.fromCitySite ? "本局城址" : "州郡中心")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                    .lineLimit(1)
            }

            Text(Self.formattedCoordinates(lon: coords.lon, lat: coords.lat))
                .font(Theme.caption)
                .monospacedDigit()
                .foregroundStyle(Theme.ink)

            if let ref = coords.originalSite, ref.distanceKm >= 3 {
                Text("剧本原址　\(Self.formattedCoordinates(lon: ref.longitude, lat: ref.latitude))")
                    .font(Theme.caption)
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
                Text("本局城址距剧本原址\(Self.distanceText(ref.distanceKm))，地图点选和通行以本局城址为准。")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            switch effectiveState {
            case .idle, .loading:
                Text("正在查找地名…")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
            case .unavailable:
                Text("地名志暂不可用，仍可查看地图坐标。")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            case .loaded(let snap):
                if let primary = snap.primary {
                    let placeTitle = Self.primaryModernSummary(primary)
                    if !placeTitle.isEmpty {
                        Text("现代位置　\(placeTitle)")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !primary.aliases.isEmpty {
                        Text("古今异名　\(primary.aliases.joined(separator: " · "))")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .lineSpacing(2.5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("现代区域仅供定位，历史归属请看本局势力。")
                        .font(Theme.label)
                        .foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("附近尚未找到与该城名对应的记录。")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - 第三层：周边山河湖泊、关隘与港湾

    @ViewBuilder
    private func nearbyFeaturesLayer(snap: Snapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("周边山川水系与关港")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 4)
                Text("半径 \(Int(snap.featureRadiusKm)) 公里")
                    .font(Theme.label)
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink2)
            }

            if !snap.hasAnyFeature {
                Text("周边 \(Int(snap.featureRadiusKm)) 公里内暂无山川、水系、关隘或港湾收录。")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                if !snap.landforms.isEmpty {
                    featureGroupRow(title: "山川地貌", items: snap.landforms)
                }
                if !snap.waters.isEmpty {
                    featureGroupRow(title: "江河湖海", items: snap.waters)
                }
                if !snap.passesAndPorts.isEmpty {
                    featureGroupRow(title: "关隘港湾", items: snap.passesAndPorts)
                }
            }
        }
    }

    @ViewBuilder
    private func featureGroupRow(title: String, items: [FeatureItem]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(Theme.label)
                .foregroundStyle(Theme.ink2)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(items) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        InkIcon(glyph: Self.glyph(for: item.kind), size: 13, weight: 1.7)
                            .foregroundStyle(Self.tint(for: item.kind))
                            .frame(width: 16, alignment: .center)
                        Text(Self.featureDisplayName(item))
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        if let detail = Self.featureCategoryLabel(item) {
                            Text(detail)
                                .font(Theme.label)
                                .foregroundStyle(Theme.ink2)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Text(Self.distanceText(item.distanceKm))
                            .font(Theme.label)
                            .monospacedDigit()
                            .foregroundStyle(Theme.ink2)
                            .fixedSize()
                    }
                }
            }
        }
    }

    // MARK: - 自绘 / 架空 / 旧版画幅稳妥回退

    private var fallbackCard: some View {
        Group2 {
            HStack(alignment: .top, spacing: 10) {
                InkIcon(glyph: .compass, size: 16, weight: 1.7)
                    .foregroundStyle(Theme.ink2)
                    .frame(width: Theme.Layout.iconGutter, alignment: .center)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text("当前地图无实测地理坐标")
                        .font(Theme.body)
                        .foregroundStyle(Theme.ink)
                    Text("这张地图没有可核对的地理坐标。")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        }
    }

    // MARK: - 离主线程查询逻辑

    nonisolated private static func queryGazetteer(
        coords: ProvinceGazetteerCoordinates,
        provinceName: String,
        year: Int?
    ) -> LoadState {
        guard let gazetteer = HistoricalGazetteer.shared else {
            return .unavailable
        }
        if Task.isCancelled { return .loading }

        let localRadiusKm: Double
        let featureRadiusKm: Double
        switch coords.region {
        case .japanDetail:
            localRadiusKm = 45
            featureRadiusKm = 70
        case .world:
            localRadiusKm = 160
            featureRadiusKm = 260
        default:
            localRadiusKm = 85
            featureRadiusKm = 140
        }

        let settlementKinds: Set<HistoricalGazetteer.Kind> = [.city, .administration]
        let localHits = gazetteer.nearby(
            lon: coords.lon,
            lat: coords.lat,
            withinKm: localRadiusKm,
            kinds: settlementKinds,
            limit: 6
        )
        if Task.isCancelled { return .loading }

        let primary = pickPrimaryMatch(
            gazetteer: gazetteer,
            localHits: localHits,
            coords: coords,
            provinceName: provinceName,
            year: year,
            maxSearchKm: max(localRadiusKm, 160)
        )
        if Task.isCancelled { return .loading }

        let primaryID = primary?.id
        let landformHits = gazetteer.nearby(
            lon: coords.lon,
            lat: coords.lat,
            withinKm: featureRadiusKm,
            kinds: [.landform],
            limit: 4
        )
        if Task.isCancelled { return .loading }

        let waterHits = gazetteer.nearby(
            lon: coords.lon,
            lat: coords.lat,
            withinKm: featureRadiusKm,
            kinds: [.river, .lake, .sea, .strait],
            limit: 5
        )
        if Task.isCancelled { return .loading }

        let passPortHits = gazetteer.nearby(
            lon: coords.lon,
            lat: coords.lat,
            withinKm: featureRadiusKm,
            kinds: [.pass, .port],
            limit: 12
        ).filter { $0.place.isRelevant(in: year) }

        let snap = Snapshot(
            primary: primary,
            landforms: convertFeatures(landformHits, excluding: primaryID, year: year),
            waters: convertFeatures(waterHits, excluding: primaryID, year: year),
            passesAndPorts: convertFeatures(passPortHits, excluding: primaryID, year: year),
            featureRadiusKm: featureRadiusKm
        )
        return .loaded(snap)
    }

    nonisolated private static func pickPrimaryMatch(
        gazetteer: HistoricalGazetteer,
        localHits: [HistoricalGazetteer.Hit],
        coords: ProvinceGazetteerCoordinates,
        provinceName: String,
        year: Int?,
        maxSearchKm: Double
    ) -> PrimaryMatch? {
        let needle = provinceName.trimmingCharacters(in: .whitespacesAndNewlines)

        func matchesName(_ place: HistoricalGazetteer.Place) -> Bool {
            guard !needle.isEmpty else { return false }
            if place.name == needle { return true }
            if let year, place.name(in: year) == needle { return true }
            return place.aliases.contains(needle)
        }

        if let hit = localHits.first(where: { matchesName($0.place) }) {
            return makePrimary(place: hit.place, distanceKm: hit.distanceKm, year: year)
        }

        if !needle.isEmpty {
            let searched = gazetteer.search(needle, limit: 6)
            var bestPlace: HistoricalGazetteer.Place?
            var bestDistance = maxSearchKm
            for place in searched where (place.kind == .city || place.kind == .administration) && matchesName(place) {
                let d = haversineKm(lon1: coords.lon, lat1: coords.lat, lon2: place.lon, lat2: place.lat)
                if d <= bestDistance {
                    bestDistance = d
                    bestPlace = place
                }
            }
            if let bestPlace {
                return makePrimary(place: bestPlace, distanceKm: bestDistance, year: year)
            }
        }

        // A neighbouring settlement is not evidence of a historical alias.
        return nil
    }

    nonisolated private static func makePrimary(
        place: HistoricalGazetteer.Place,
        distanceKm: Double,
        year: Int?
    ) -> PrimaryMatch {
        let eraName = resolvedName(for: place, year: year)
        let aliases = deduplicatedAliases(for: place, excluding: eraName)
        return PrimaryMatch(
            id: place.id,
            kind: place.kind,
            eraName: eraName,
            modernName: place.name,
            category: place.category,
            modernRegion: place.modernRegion,
            countryCode: place.countryCode,
            distanceKm: distanceKm,
            aliases: aliases
        )
    }

    nonisolated private static func convertFeatures(
        _ hits: [HistoricalGazetteer.Hit],
        excluding excludedID: String?,
        year: Int?
    ) -> [FeatureItem] {
        var seen = Set<String>()
        var result: [FeatureItem] = []
        result.reserveCapacity(hits.count)
        for hit in hits {
            let place = hit.place
            if let excludedID, place.id == excludedID { continue }
            guard seen.insert(place.id).inserted else { continue }
            result.append(FeatureItem(
                id: place.id,
                kind: place.kind,
                eraName: resolvedName(for: place, year: year),
                modernName: place.name,
                category: place.category,
                distanceKm: hit.distanceKm
            ))
        }
        return result
    }

    nonisolated static func resolvedName(for place: HistoricalGazetteer.Place, year: Int?) -> String {
        if let year {
            let named = place.name(in: year).trimmingCharacters(in: .whitespacesAndNewlines)
            if !named.isEmpty { return named }
        }
        return place.name
    }

    nonisolated static func deduplicatedAliases(
        for place: HistoricalGazetteer.Place,
        excluding primaryName: String
    ) -> [String] {
        var seen = Set<String>([primaryName])
        var out: [String] = []
        let candidates = [place.name] + place.aliases
        for raw in candidates {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, seen.insert(clean).inserted else { continue }
            out.append(clean)
        }
        return out
    }

    nonisolated static func haversineKm(lon1: Double, lat1: Double, lon2: Double, lat2: Double) -> Double {
        let rad = Double.pi / 180.0
        let dLat = (lat2 - lat1) * rad
        let dLon = (lon2 - lon1) * rad
        let a = sin(dLat * 0.5) * sin(dLat * 0.5)
            + cos(lat1 * rad) * cos(lat2 * rad) * sin(dLon * 0.5) * sin(dLon * 0.5)
        let c = 2.0 * atan2(sqrt(min(1.0, max(0.0, a))), sqrt(max(0.0, 1.0 - a)))
        return 6371.0 * c
    }

    // MARK: - 文案与语义图标辅助

    static func yearText(_ year: Int) -> String {
        year < 0 ? "公元前\(-year)年" : "公元\(year)年"
    }

    static func formattedCoordinates(lon: Double, lat: Double) -> String {
        let ew = lon >= 0 ? "东经" : "西经"
        let ns = lat >= 0 ? "北纬" : "南纬"
        return String(format: "%@%.2f° · %@%.2f°", ew, abs(lon), ns, abs(lat))
    }

    static func distanceText(_ km: Double) -> String {
        if !km.isFinite || km < 1.0 { return "< 1 公里" }
        return "约 \(Int(km.rounded())) 公里"
    }

    private static func primaryModernSummary(_ primary: PrimaryMatch) -> String {
        var parts: [String] = []
        if !primary.modernName.isEmpty {
            parts.append("今\(primary.modernName)")
        }
        if !primary.modernRegion.isEmpty && primary.modernRegion != primary.modernName {
            parts.append(primary.modernRegion)
        }
        if !primary.countryCode.isEmpty {
            parts.append(primary.countryCode)
        }
        var summary = parts.joined(separator: " · ")
        if !summary.isEmpty, primary.distanceKm >= 5 {
            summary += "（距此\(distanceText(primary.distanceKm))）"
        }
        return summary
    }

    private static func featureDisplayName(_ item: FeatureItem) -> String {
        if !item.eraName.isEmpty, !item.modernName.isEmpty, item.eraName != item.modernName {
            return "\(item.eraName)（今\(item.modernName)）"
        }
        return item.eraName.isEmpty ? item.modernName : item.eraName
    }

    private static func featureCategoryLabel(_ item: FeatureItem) -> String? {
        let cat = item.category.trimmingCharacters(in: .whitespacesAndNewlines)
        let kindTitle = Self.kindLabel(item.kind)
        if !cat.isEmpty && cat != kindTitle { return cat }
        return kindTitle
    }

    static func kindLabel(_ kind: HistoricalGazetteer.Kind) -> String {
        switch kind {
        case .city: return "城邑"
        case .administration: return "政区"
        case .landform: return "地貌"
        case .lake: return "湖泊"
        case .sea: return "海域"
        case .strait: return "海峡"
        case .river: return "江河"
        case .pass: return "关隘"
        case .port: return "港湾"
        }
    }

    static func glyph(for kind: HistoricalGazetteer.Kind) -> InkGlyph {
        switch kind {
        case .city: return .nation
        case .administration: return .region
        case .landform: return .mountain
        case .lake: return .lake
        case .sea: return .sea
        case .strait: return .strait
        case .river: return .river
        case .pass: return .fortress
        case .port: return .anchor
        }
    }

    static func tint(for kind: HistoricalGazetteer.Kind) -> Color {
        switch kind {
        case .city, .pass: return Theme.seal
        case .administration, .landform: return Theme.goldDeep
        case .lake, .sea, .strait, .river, .port: return Theme.tealInk
        }
    }
}

/// 古今异名互查轻页：严格在后台线程检索随包 `HistoricalGazetteer`，支持以古名或今名双向互查。
private struct GazetteerLookupSheet: View {
    let year: Int?
    let initialSuggestions: [String]
    @Environment(\.dismiss) private var dismiss

    private struct SearchRow: Identifiable, Equatable, Sendable {
        let id: String
        let kind: HistoricalGazetteer.Kind
        let eraName: String
        let modernName: String
        let category: String
        let modernRegion: String
        let countryCode: String
        let lon: Double
        let lat: Double
        let aliases: [String]
    }

    private enum SearchState: Equatable, Sendable {
        case idle
        case searching
        case unavailable
        case results([SearchRow])
    }

    @State private var queryText: String = ""
    @State private var searchState: SearchState = .idle

    private var trimmedQuery: String {
        queryText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                SheetHeader(
                    title: "古今地名互查",
                    subtitle: year.map { "按 \(ProvinceGazetteerView.yearText($0)) 显示当时称谓与古今异名" } ?? "按随包地名志检索古今异名与现代方位",
                    seal: "志"
                )
                Spacer(minLength: 0)
                Button {
                    GameFeel.shared.tap()
                    dismiss()
                } label: {
                    InkIcon(glyph: .close, size: 14, weight: 1.8)
                        .foregroundStyle(Theme.ink2)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("关闭古今地名互查")
                .padding(.trailing, 10)
            }
            .padding(.top, 10)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    TextField("输入古名或今名（如长安、江户、琵琶湖）", text: $queryText)
                        .paperField()
                    if !queryText.isEmpty {
                        Button {
                            GameFeel.shared.tap()
                            queryText = ""
                        } label: {
                            InkIcon(glyph: .close, size: 13, weight: 1.8)
                                .foregroundStyle(Theme.ink2)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel("清空搜索词")
                    }
                }

                if !initialSuggestions.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(initialSuggestions, id: \.self) { term in
                                Button {
                                    GameFeel.shared.tap()
                                    queryText = term
                                } label: {
                                    Text(term)
                                        .font(Theme.caption)
                                        .foregroundStyle(trimmedQuery == term ? Theme.tealInk : Theme.ink)
                                        .padding(.horizontal, 10)
                                        .frame(minWidth: 44, minHeight: 34)
                                        .background(
                                            trimmedQuery == term ? Theme.mark : Theme.wash,
                                            in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                                                .stroke(trimmedQuery == term ? Theme.goldRim : Theme.hairline, lineWidth: 0.7)
                                        )
                                        .frame(minHeight: GiltTokens.Space.minTouch)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
            .padding(.bottom, 8)

            EditorialDivider(inset: 0)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    switch searchState {
                    case .idle:
                        Text("输入城名、古名、山川、湖泊、关隘或港湾名称即可检索。")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .padding(.top, 14)
                    case .searching:
                        Text("正在检索地名志……")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .padding(.top, 14)
                    case .unavailable:
                        Text("随包地名志暂不可用，无法执行古今异名检索。")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .padding(.top, 14)
                    case .results(let rows):
                        if rows.isEmpty {
                            Text("未查到与「\(trimmedQuery)」相符的随包地名记录。")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink2)
                                .padding(.top, 14)
                        } else {
                            Group2 {
                                VStack(alignment: .leading, spacing: 0) {
                                    ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
                                        searchRowView(row)
                                        if idx < rows.count - 1 { Divider2() }
                                    }
                                }
                            }
                            .padding(.top, 10)
                        }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
                .padding(.bottom, 24)
            }
        }
        .onAppear {
            if queryText.isEmpty, let first = initialSuggestions.first {
                queryText = first
            }
        }
        .task(id: trimmedQuery) {
            let needle = trimmedQuery
            guard !needle.isEmpty else {
                searchState = .idle
                return
            }
            searchState = .searching
            do {
                try await Task.sleep(nanoseconds: 160_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            let lookupYear = year
            let worker = Task.detached(priority: .utility) { () -> SearchState in
                guard let gazetteer = HistoricalGazetteer.shared else {
                    return .unavailable
                }
                let places = gazetteer.search(needle, limit: 24).filter { $0.isRelevant(in: lookupYear) }.prefix(12)
                if Task.isCancelled { return .searching }
                let rows = places.map { place -> SearchRow in
                    let era = ProvinceGazetteerView.resolvedName(for: place, year: lookupYear)
                    let aliases = ProvinceGazetteerView.deduplicatedAliases(for: place, excluding: era)
                    return SearchRow(
                        id: place.id,
                        kind: place.kind,
                        eraName: era,
                        modernName: place.name,
                        category: place.category,
                        modernRegion: place.modernRegion,
                        countryCode: place.countryCode,
                        lon: place.lon,
                        lat: place.lat,
                        aliases: aliases
                    )
                }
                return .results(rows)
            }
            let outcome = await withTaskCancellationHandler(
                operation: { await worker.value },
                onCancel: { worker.cancel() }
            )
            guard !Task.isCancelled else { return }
            searchState = outcome
        }
    }

    @ViewBuilder
    private func searchRowView(_ row: SearchRow) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                InkIcon(glyph: ProvinceGazetteerView.glyph(for: row.kind), size: 13.5, weight: 1.7)
                    .foregroundStyle(ProvinceGazetteerView.tint(for: row.kind))
                Text(row.eraName)
                    .font(Theme.serif(15.5))
                    .foregroundStyle(Theme.ink)
                if !row.modernName.isEmpty && row.modernName != row.eraName {
                    Text("今\(row.modernName)")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.tealInk)
                }
                Spacer(minLength: 4)
                let tagText = !row.category.isEmpty ? row.category : ProvinceGazetteerView.kindLabel(row.kind)
                PaperTag(text: tagText, color: ProvinceGazetteerView.tint(for: row.kind), size: 10.5)
            }

            if !row.aliases.isEmpty {
                Text("异名　\(row.aliases.joined(separator: " · "))")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            let regionParts = [row.modernRegion, row.countryCode].filter { !$0.isEmpty }
            let locationLine = (regionParts.isEmpty ? [] : ["现代方位　" + regionParts.joined(separator: " · ")])
                + [ProvinceGazetteerView.formattedCoordinates(lon: row.lon, lat: row.lat)]
            Text(locationLine.joined(separator: " · "))
                .font(Theme.label)
                .monospacedDigit()
                .foregroundStyle(Theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}
