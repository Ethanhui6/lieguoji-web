// Link with RegionalFeatureLabels.swift and LieguojiCore. Place the app's
// HistoricalAtlas/Gazetteer/places.lgp next to the executable in its original tree.
import Foundation
import LieguojiCore

@main enum RegionalFeatureLabelsProbe {
    typealias Labels = RegionalFeatureLabels
    typealias Key = Labels.RequestKey
    typealias Prepared = Labels.PreparedSet

    private static func prepare(_ key: Key, cancellation: CancellationFlag? = nil) async -> Prepared? {
        await withCheckedContinuation { continuation in
            Labels.prepareAsync(key: key, cancellation: cancellation) { result in
                dispatchPrecondition(condition: .onQueue(.main))
                continuation.resume(returning: result)
            }
        }
    }

    // Measure against the original projected stream, without connecting separate
    // paths or interpolating across an off-sheet segment or a date-line seam.
    private static func riverDistance(_ p: SIMD2<Double>, paths: [[SIMD2<Double>]],
                                      projection: RegionalProjection, key: Key) -> Double {
        let w = Double(key.width), h = Double(key.height)
        var best = Double.infinity
        for path in paths {
            var previous: SIMD2<Double>?
            for coordinate in path {
                guard let point = projection.point(lon: coordinate.x, lat: coordinate.y, width: w, height: h) else {
                    previous = nil
                    continue
                }
                let b = SIMD2(point.x, point.y)
                defer { previous = b }
                guard let a = previous else { continue }
                let v = b - a, d = p - a
                let lengthSquared = v.x * v.x + v.y * v.y
                guard lengthSquared > 0, abs(v.x) < w * 0.5 else { continue }
                let fraction = min(1, max(0, (d.x * v.x + d.y * v.y) / lengthSquared))
                let delta = d - fraction * v
                best = min(best, hypot(delta.x, delta.y))
            }
        }
        return best
    }

    private static func verify(_ result: Prepared, db: HistoricalGazetteer,
                               places: [String: HistoricalGazetteer.Place]) {
        let key = result.key
        let projection = RegionalProjection(region: key.region)!
        let all = result.macro + result.detail
        precondition(!result.macro.isEmpty && !result.detail.isEmpty)
        precondition(Set(all.map(\.text)).count == all.count)
        precondition(result.macro.allSatisfy { $0.isMacro && $0.minScale < 1 })
        precondition(result.detail.allSatisfy { !$0.isMacro && $0.minScale > 1 })
        let macro = Set(result.macro.map(\.text))
        let detail = Set(result.detail.map(\.text))
        let rivers = Set(result.detail.filter(\.hasPath).map(\.text))
        switch key.region {
        case .huaxia:
            precondition(macro.contains("秦岭") && !macro.contains("青藏高原"))
            precondition(rivers.isSuperset(of: ["长江", "黄河"]))
        case .china:
            precondition(macro.isSuperset(of: ["青藏高原", "秦岭"]))
            precondition(detail.isSuperset(of: ["鄱阳湖", "贝加尔湖", "台湾海峡"]))
            precondition(rivers.isSuperset(of: ["长江", "黄河"]))
        case .europe:
            precondition(macro.isSuperset(of: ["阿尔卑斯山", "北海"]))
            precondition(rivers.isSuperset(of: ["莱茵河", "多瑙河"]))
        case .eastAsiaJapan:
            precondition(detail.contains("马六甲海峡"))
            let hawaii = result.macro.first { $0.text == "夏威夷群島" }!
            let source = places[hawaii.id]!
            precondition(source.lon < 0)
            let unwrapped = projection.point(lon: source.lon + 360, lat: source.lat,
                                             width: Double(key.width), height: Double(key.height))!
            precondition(hypot(unwrapped.x - Double(hawaii.x), unwrapped.y - Double(hawaii.y)) < 0.002)
        case .japanDetail:
            precondition(macro.isSuperset(of: ["本州", "日本海"]))
            precondition(detail.isSuperset(of: ["琵琶湖", "濑户内海", "津轻海峡"]))
            precondition(rivers.isSuperset(of: ["石狩川", "利根川"]))
        case .mediterranean:
            precondition(macro.contains("阿尔卑斯山") && rivers.contains("尼罗河"))
        case .world:
            precondition(rivers.isSuperset(of: ["亚马孙河", "密西西比河", "尼罗河"]))
        case .custom: preconditionFailure("A custom map must not use historical labels")
        }

        var maxDistance = 0.0
        for entry in all {
            let source = places[entry.id]!
            precondition(entry.kind == source.kind && entry.rank == source.rank && entry.text == source.name)
            precondition(entry.x.isFinite && entry.y.isFinite && entry.spine.span > 0)
            if entry.hasPath {
                precondition(entry.kind == .river && entry.spine.x0 <= entry.spine.x2)
                let paths = db.paths(for: source)
                for (x, y) in [(entry.spine.x0, entry.spine.y0), (entry.x, entry.y), (entry.spine.x2, entry.spine.y2)] {
                    let distance = riverDistance(SIMD2(Double(x), Double(y)), paths: paths, projection: projection, key: key)
                    // Adjacent river vertices less than 0.4 map units apart may be coalesced.
                    precondition(distance < 0.401, "\(entry.text) drifted \(distance) units from the river")
                    maxDistance = max(maxDistance, distance)
                }
            } else {
                let point = projection.point(lon: source.lon, lat: source.lat,
                                             width: Double(key.width), height: Double(key.height))!
                precondition(hypot(point.x - Double(entry.x), point.y - Double(entry.y)) < 0.002, entry.text)
            }
        }
        print(key.region.rawValue, "macro", macro.count, "detail", detail.count,
              "rivers", rivers.count, "maxRiverDistance", maxDistance)
    }

    static func main() async {
        let keys = HistoricalRegion.allCases.filter { $0 != .custom }.map {
            Key(region: $0, width: 1600, height: 900, year: 1914)
        }
        let first = keys[0]
        let cancelled = CancellationFlag()
        cancelled.cancel()
        let skipped = await prepare(first, cancellation: cancelled)
        precondition(skipped == nil && Labels.cached(for: first) == nil)
        let custom = await prepare(Key(region: .custom, width: 1600, height: 900, year: nil))
        precondition(custom == nil)

        guard let initial = await prepare(first), let db = HistoricalGazetteer.shared else {
            fatalError("Missing or unreadable HistoricalAtlas/Gazetteer/places.lgp")
        }
        let places = Dictionary(uniqueKeysWithValues: db.places.map { ($0.id, $0) })
        print("Gazetteer", places.count)
        for key in keys {
            guard let result = await prepare(key) else { fatalError(key.region.rawValue) }
            precondition(result.key == key && Labels.cached(for: key) == result)
            verify(result, db: db, places: places)
        }
        precondition(Labels.cached(for: first) == nil, "Old entries should be evicted")
        let rebuilt = await prepare(first)
        precondition(rebuilt == initial)
        let lastMinute: Prepared? = await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                let flag = CancellationFlag()
                Labels.prepareAsync(key: first, cancellation: flag) { continuation.resume(returning: $0) }
                flag.cancel() // Cache hit already queued, delivery must still honour cancellation.
            }
        }
        precondition(lastMinute == nil && Labels.cached(for: first) == initial)
        let resized = Key(region: first.region, width: 1024, height: 768, year: first.year)
        let otherYear = Key(region: first.region, width: first.width, height: first.height, year: 1560)
        precondition(Labels.cached(for: resized) == nil && Labels.cached(for: otherYear) == nil)
        let resizedResult = await prepare(resized)
        let datedResult = await prepare(otherYear)
        precondition(resizedResult?.key == resized && datedResult?.key == otherYear)
        precondition(Labels.cached(for: first) == initial)
        print("PASS", keys.count, "sheets, cancellation, date line, cache eviction, rebuild, dimensions and year")
    }
}
