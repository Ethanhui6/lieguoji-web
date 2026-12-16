import Foundation
import LieguojiCore

/// v42.1.8 真实地理山川水系分级标注准备器：
/// - 首次访问 `HistoricalGazetteer.shared`、筛选地名志与拟合河流折线均在后台队列执行，不在主线程或每帧扫描全表；
/// - 严格使用 `RegionalProjection(region:)` 与地图实际画幅投影，旧档与自绘/架空图不误套新投影；
/// - 远景层（`macro`）优先大山系、高原、平原与大洋大海，近景层（`detail`）按倍率渐现江河、湖海、海峡、自然山口与当年可考的关址。
enum RegionalFeatureLabels {

    struct Spine: Equatable, Sendable {
        let x0: Float, y0: Float
        let x1: Float, y1: Float
        let x2: Float, y2: Float

        var midX: Float { 0.25 * x0 + 0.5 * x1 + 0.25 * x2 }
        var midY: Float { 0.25 * y0 + 0.5 * y1 + 0.25 * y2 }
        var span: Float { hypot(x2 - x0, y2 - y0) }
        var angle: Float { atan2(y2 - y0, x2 - x0) }
    }

    struct Entry: Equatable, Sendable {
        let id: String
        let text: String
        let kind: HistoricalGazetteer.Kind
        let rank: Int
        let x: Float
        let y: Float
        let spine: Spine
        let hasPath: Bool
        let worldEm: Float
        let minPx: Float
        let minScale: Float
        let isMacro: Bool
    }

    struct PreparedSet: Equatable, Sendable {
        let key: RequestKey
        let macro: [Entry]
        let detail: [Entry]

        var isEmpty: Bool { macro.isEmpty && detail.isEmpty }
    }

    struct RequestKey: Hashable, Sendable {
        let region: HistoricalRegion
        let width: Int
        let height: Int
        let year: Int?
    }

    /// 仅供此层的两条渲染路径复用。按 places.lgp 中本层所有类别的起年、止年 + 1 划分。
    /// 历代异名仅关联 .city，不在此层。RegionalPass655Probe 复算全部分界，主线程不打开地名志。
    private static let labelYearStarts = [234, 701, 790, 1345, 1372, 1381, 1505, 1619, 1870]

    static func labelYear(_ year: Int?) -> Int? {
        guard let year else { return nil }
        return labelYearStarts.last { $0 <= year } ?? (labelYearStarts[0] - 1)
    }

    private final class CacheStore: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [RequestKey: PreparedSet] = [:]
        private var order: [RequestKey] = []
        private let maxEntries = 4

        func get(_ key: RequestKey) -> PreparedSet? {
            lock.lock()
            defer { lock.unlock() }
            return entries[key]
        }

        func put(_ set: PreparedSet) {
            lock.lock()
            defer { lock.unlock() }
            entries[set.key] = set
            order.removeAll { $0 == set.key }
            order.append(set.key)
            while order.count > maxEntries {
                let evicted = order.removeFirst()
                entries.removeValue(forKey: evicted)
            }
        }
    }

    private static let cache = CacheStore()
    private static let buildQueue = DispatchQueue(label: "lieguoji.regional-feature-labels", qos: .utility)

    static func cached(for key: RequestKey) -> PreparedSet? {
        cache.get(key)
    }

    /// 主线程只接收最终结果。取消单次请求时同样回调一次，返回 nil，不影响同一画幅的其他请求。
    static func prepareAsync(
        key: RequestKey,
        cancellation: CancellationFlag? = nil,
        completion: @escaping (PreparedSet?) -> Void
    ) {
        let finish: (PreparedSet?) -> Void = { result in
            DispatchQueue.main.async { completion(cancellation?.isCancelled == true ? nil : result) }
        }
        if let hit = cache.get(key) {
            finish(hit)
            return
        }
        buildQueue.async {
            guard cancellation?.isCancelled != true else { finish(nil); return }
            if let hit = cache.get(key) {
                finish(hit)
                return
            }
            let built = build(for: key, cancellation: cancellation)
            guard cancellation?.isCancelled != true else { finish(nil); return }
            if let built, !built.isEmpty {
                cache.put(built)
            }
            finish(built)
        }
    }

    /// 仅在后台队列调用：一次性从 `HistoricalGazetteer.shared` 筛选并投影少量候选，严控数量与间距。
    private static func build(for key: RequestKey, cancellation: CancellationFlag?) -> PreparedSet? {
        guard key.region != .custom,
              key.width > 10, key.height > 10,
              let projection = RegionalProjection(region: key.region),
              let gazetteer = HistoricalGazetteer.shared else {
            return nil
        }

        let w = Double(key.width)
        let h = Double(key.height)
        let wf = Float(w)
        let hf = Float(h)
        let padX = wf * 0.035
        let padY = hf * 0.045

        struct RawCandidate {
            let place: HistoricalGazetteer.Place
            let text: String
            let x: Float
            let y: Float
            let hasValidPoint: Bool
            let displayRank: Int
            let kindOrder: Int
        }

        var macroRaw: [RawCandidate] = []
        var detailRaw: [RawCandidate] = []
        var passRaw: [RawCandidate] = []
        macroRaw.reserveCapacity(64)
        detailRaw.reserveCapacity(256)

        for (index, place) in gazetteer.places.enumerated() {
            if index.isMultiple(of: 512), cancellation?.isCancelled == true { return nil }
            let kindOrder: Int
            switch place.kind {
            case .landform: kindOrder = 0
            case .sea:      kindOrder = 1
            case .river:    kindOrder = 2
            case .strait:   kindOrder = 3
            case .lake:     kindOrder = 4
            case .pass:     kindOrder = 5
            case .city, .administration, .port:
                continue
            }
            guard place.isRelevant(in: key.year) else { continue }

            let px: Float
            let py: Float
            let hasValidPoint: Bool
            if let pt = projection.point(lon: place.lon, lat: place.lat, width: w, height: h),
               pt.x.isFinite, pt.y.isFinite {
                let fx = Float(pt.x)
                let fy = Float(pt.y)
                let inBounds = fx >= padX && fx <= wf - padX && fy >= padY && fy <= hf - padY
                if inBounds {
                    px = fx; py = fy; hasValidPoint = true
                } else if place.kind == .river {
                    // 跨战区大河原锚点可能落在裁切框外，放行至折线拟合阶段按战区内可见河段取中点
                    px = fx; py = fy; hasValidPoint = false
                } else {
                    continue
                }
            } else if place.kind == .river {
                px = wf * 0.5; py = hf * 0.5; hasValidPoint = false
            } else {
                continue
            }

            let text = resolvedText(for: place, year: key.year)
            guard !text.isEmpty else { continue }

            let displayRank = regionalRank(for: place, in: key.region)
            let cand = RawCandidate(
                place: place,
                text: text,
                x: px,
                y: py,
                hasValidPoint: hasValidPoint,
                displayRank: displayRank,
                kindOrder: kindOrder
            )
            if place.kind == .pass {
                passRaw.append(cand)
            } else if classifyMacro(place: place, rank: displayRank, region: key.region) {
                macroRaw.append(cand)
            } else {
                detailRaw.append(cand)
            }
        }

        // rank 小者优先展示
        func compare(_ a: RawCandidate, _ b: RawCandidate) -> Bool {
            if a.displayRank != b.displayRank { return a.displayRank < b.displayRank }
            if a.kindOrder != b.kindOrder { return a.kindOrder < b.kindOrder }
            return a.place.id < b.place.id
        }
        macroRaw.sort(by: compare)
        detailRaw.sort(by: compare)
        // 同地相邻的关址和自然山口在屏幕上发生碰撞时，优先当年有依据的关址。
        passRaw.sort { a, b in
            let datedA = a.place.fromYear != nil || a.place.throughYear != nil
            let datedB = b.place.fromYear != nil || b.place.throughYear != nil
            return datedA != datedB ? datedA : compare(a, b)
        }
        detailRaw.append(contentsOf: passRaw)

        let maxMacro = 34
        let maxDetail = 96
        let macroMinDist: Float = key.region == .world ? 68.0 : 54.0
        let detailSameKindDist: Float = key.region == .world ? 24.0 : 20.0
        let detailCrossKindDist: Float = key.region == .world ? 15.0 : 12.0

        var seenNames = Set<String>()
        var macroOut: [Entry] = []
        macroOut.reserveCapacity(min(maxMacro, macroRaw.count))

        for cand in macroRaw {
            if cancellation?.isCancelled == true { return nil }
            guard macroOut.count < maxMacro else { break }
            guard !seenNames.contains(cand.text) else { continue }

            let fitted = fitSpine(
                for: cand.place,
                text: cand.text,
                anchorX: cand.x,
                anchorY: cand.y,
                gazetteer: gazetteer,
                projection: projection,
                width: w,
                height: h,
                isMacro: true
            )
            let cx = fitted.spine.midX
            let cy = fitted.spine.midY
            guard cx >= padX, cx <= wf - padX, cy >= padY, cy <= hf - padY else { continue }

            let spaced = macroOut.allSatisfy { other in
                let minSep = (other.kind == cand.place.kind) ? macroMinDist : (macroMinDist * 0.72)
                return hypot(cx - other.x, cy - other.y) >= minSep
            }
            guard spaced else { continue }

            let params = macroTypography(place: cand.place, rank: cand.displayRank, text: cand.text, span: fitted.spine.span)
            seenNames.insert(cand.text)
            macroOut.append(Entry(
                id: cand.place.id,
                text: cand.text,
                kind: cand.place.kind,
                rank: cand.place.rank,
                x: cx,
                y: cy,
                spine: fitted.spine,
                hasPath: fitted.hasPath,
                worldEm: params.worldEm,
                minPx: params.minPx,
                minScale: params.minScale,
                isMacro: true
            ))
        }

        var detailOut: [Entry] = []
        detailOut.reserveCapacity(min(maxDetail + passRaw.count, detailRaw.count))

        for cand in detailRaw {
            if cancellation?.isCancelled == true { return nil }
            // 山口是稀疏的实测点，留给渲染器按屏幕间距取舍，避免局部放大后仍丢失。
            // 排在原 96 个地貌水系名额之后，不挤掉旧标注，也不提高每帧绘制上限。
            let isPass = cand.place.kind == .pass
            guard isPass || detailOut.count < maxDetail else { continue }
            guard !seenNames.contains(cand.text) else { continue }

            let fitted = fitSpine(
                for: cand.place,
                text: cand.text,
                anchorX: cand.x,
                anchorY: cand.y,
                gazetteer: gazetteer,
                projection: projection,
                width: w,
                height: h,
                isMacro: false
            )
            guard cand.hasValidPoint || fitted.hasPath else { continue }
            let cx = fitted.spine.midX
            let cy = fitted.spine.midY
            guard cx >= padX * 0.7, cx <= wf - padX * 0.7,
                  cy >= padY * 0.7, cy <= hf - padY * 0.7 else { continue }

            let spaced = isPass || detailOut.allSatisfy { other in
                let minSep = (other.kind == cand.place.kind) ? detailSameKindDist : detailCrossKindDist
                return hypot(cx - other.x, cy - other.y) >= minSep
            }
            guard spaced else { continue }

            let params = detailTypography(place: cand.place, text: cand.text, span: fitted.spine.span,
                                          hasPath: fitted.hasPath, region: key.region)
            seenNames.insert(cand.text)
            detailOut.append(Entry(
                id: cand.place.id,
                text: cand.text,
                kind: cand.place.kind,
                rank: cand.place.rank,
                x: cx,
                y: cy,
                spine: fitted.spine,
                hasPath: fitted.hasPath,
                worldEm: params.worldEm,
                minPx: params.minPx,
                minScale: params.minScale,
                isMacro: false
            ))
        }

        return PreparedSet(key: key, macro: macroOut, detail: detailOut)
    }

    private static func resolvedText(for place: HistoricalGazetteer.Place, year: Int?) -> String {
        if let year {
            let named = place.name(in: year).trimmingCharacters(in: .whitespacesAndNewlines)
            if !named.isEmpty { return named }
        }
        return place.name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 仅调整图面的候选顺序和字号，保留原始数据等级。
    private static func regionalRank(for place: HistoricalGazetteer.Place, in region: HistoricalRegion) -> Int {
        guard place.kind == .landform else { return place.rank }
        switch region {
        case .china, .huaxia:
            // Natural Earth 将秦岭标为全球 4 级，中国区域图上视作主要山系。
            if place.id == "ne:1159103573" { return 1 }
        case .japanDetail:
            // 本州与日本群岛的代表点几乎重合，详图优先标具体大岛。
            if place.category == "岛屿", place.rank <= 3 { return 0 }
        default: break
        }
        return place.rank
    }

    private static func classifyMacro(place: HistoricalGazetteer.Place, rank: Int, region: HistoricalRegion) -> Bool {
        switch place.kind {
        case .landform:
            return rank <= (region == .world ? 2 : 3)
        case .sea:
            if place.category.contains("洋") { return true }
            return rank <= (region == .world ? 1 : 2)
        case .river, .lake, .strait, .city, .administration, .pass, .port:
            return false
        }
    }

    private static func macroTypography(
        place: HistoricalGazetteer.Place,
        rank: Int,
        text: String,
        span: Float
    ) -> (worldEm: Float, minPx: Float, minScale: Float) {
        let chars = Float(max(2, text.count))
        let isOcean = place.kind == .sea && (place.category.contains("洋") || text.hasSuffix("洋"))
        let maxEm: Float
        let minPx: Float
        let minScale: Float
        if isOcean {
            maxEm = 17.5
            minPx = 7.2
            minScale = 0.35
        } else if place.kind == .sea {
            maxEm = 12.2
            minPx = 7.2
            minScale = 0.55
        } else {
            // 核心大山系、高原、平原：远看先见，克制字号不盖国名
            maxEm = rank <= 1 ? 11.2 : 9.4
            minPx = rank <= 1 ? 7.6 : 8.6
            minScale = rank <= 1 ? 0.50 : 0.78
        }
        let worldEm = min(maxEm, max(4.2, span / chars * 0.48))
        return (worldEm, minPx, minScale)
    }

    private static func detailTypography(
        place: HistoricalGazetteer.Place,
        text: String,
        span: Float,
        hasPath: Bool,
        region: HistoricalRegion
    ) -> (worldEm: Float, minPx: Float, minScale: Float) {
        let rankBump = Float(max(0, min(6, place.rank - 1))) * 0.24
        switch place.kind {
        case .river:
            let base: Float = hasPath ? 1.30 : 1.55
            return (min(8.2, max(4.0, span / Float(max(2, text.count)) * 0.45)), 8.0, base + rankBump)
        case .strait:
            return (6.8, 8.0, 1.38 + rankBump)
        case .lake:
            return (6.6, 8.0, 1.50 + rankBump)
        case .sea:
            return (7.8, 7.8, 1.40 + rankBump)
        case .landform:
            return (7.4, 8.2, 1.85 + rankBump)
        case .pass:
            return (6.5, 8.5, region == .world ? 6.0 : 3.4)
        case .city, .administration, .port:
            return (6.5, 8.5, 2.5)
        }
    }

    /// 只沿河流中心线排字。湖海、海峡和山地的 paths 是轮廓或内环，名称应留在制图时选取的面内代表点。
    private static func fitSpine(
        for place: HistoricalGazetteer.Place,
        text: String,
        anchorX: Float,
        anchorY: Float,
        gazetteer: HistoricalGazetteer,
        projection: RegionalProjection,
        width: Double,
        height: Double,
        isMacro: Bool
    ) -> (spine: Spine, hasPath: Bool) {
        let wf = Float(width)
        let hf = Float(height)
        let maxJump = wf * 0.28
        let marginX = wf * 0.025
        let marginY = hf * 0.03
        let paths = place.kind == .river ? gazetteer.paths(for: place) : []

        var bestSegment: [SIMD2<Float>] = []
        var bestLen: Float = 0

        for raw in paths where raw.count >= 2 {
            var current: [SIMD2<Float>] = []
            current.reserveCapacity(raw.count)
            var currentLen: Float = 0

            func flush() {
                if current.count >= 2 && currentLen > bestLen {
                    bestLen = currentLen
                    bestSegment = current
                }
                current.removeAll(keepingCapacity: true)
                currentLen = 0
            }

            for coord in raw {
                guard let pt = projection.point(lon: coord.x, lat: coord.y, width: width, height: height) else {
                    flush()
                    continue
                }
                let p = SIMD2<Float>(Float(pt.x), Float(pt.y))
                guard p.x.isFinite, p.y.isFinite,
                      p.x >= marginX, p.x <= wf - marginX,
                      p.y >= marginY, p.y <= hf - marginY else {
                    flush()
                    continue
                }
                if let prev = current.last {
                    let step = hypot(p.x - prev.x, p.y - prev.y)
                    if step > maxJump {
                        flush()
                        current.append(p)
                    } else if step >= 0.4 {
                        currentLen += step
                        current.append(p)
                    }
                } else {
                    current.append(p)
                }
            }
            flush()
        }

        if bestSegment.count >= 2 && bestLen >= 14.0 {
            var cum = [Float](repeating: 0, count: bestSegment.count)
            for i in 1..<bestSegment.count {
                let d = bestSegment[i] - bestSegment[i - 1]
                cum[i] = cum[i - 1] + hypot(d.x, d.y)
            }
            let totalLen = max(1e-4, cum[bestSegment.count - 1])

            // 优先靠近地名志原锚点所在的局部河段，且留出头尾余量避免贴在端点急折处
            let anchor = SIMD2<Float>(anchorX, anchorY)
            var nearestS = totalLen * 0.5
            var nearestDistSq: Float = .greatestFiniteMagnitude
            for i in bestSegment.indices {
                let d = bestSegment[i] - anchor
                let dSq = d.x * d.x + d.y * d.y
                if dSq < nearestDistSq {
                    nearestDistSq = dSq
                    nearestS = cum[i]
                }
            }
            let centerS: Float = nearestDistSq <= 900.0
                ? min(totalLen * 0.78, max(totalLen * 0.22, nearestS))
                : totalLen * 0.5

            let charCount = Float(max(2, text.count))
            let targetSpan: Float = isMacro
                ? min(totalLen * 0.72, max(44.0, charCount * 16.0))
                : min(totalLen * 0.65, max(26.0, charCount * 9.5))
            let halfSpan = min(totalLen * 0.44, targetSpan * 0.5)
            let s0 = max(0, centerS - halfSpan)
            let s2 = min(totalLen, centerS + halfSpan)
            let s1 = (s0 + s2) * 0.5

            func sample(at targetS: Float) -> SIMD2<Float> {
                let s = min(totalLen, max(0, targetS))
                var lo = 0
                while lo + 1 < cum.count && cum[lo + 1] < s { lo += 1 }
                if lo + 1 >= bestSegment.count { return bestSegment[bestSegment.count - 1] }
                let segLen = max(1e-5, cum[lo + 1] - cum[lo])
                let frac = min(1, max(0, (s - cum[lo]) / segLen))
                return bestSegment[lo] + (bestSegment[lo + 1] - bestSegment[lo]) * frac
            }

            let p0 = sample(at: s0)
            let middle = sample(at: s1)
            let p2 = sample(at: s2)
            let chord = hypot(p2.x - p0.x, p2.y - p0.y)
            if chord >= 10.0 {
                // 让二次曲线的中点实际经过河道采样点，而非把采样点当作控制点。
                let p1 = middle * 2 - (p0 + p2) * 0.5
                // 保持左→右正向阅读
                let spine = (p0.x <= p2.x)
                    ? Spine(x0: p0.x, y0: p0.y, x1: p1.x, y1: p1.y, x2: p2.x, y2: p2.y)
                    : Spine(x0: p2.x, y0: p2.y, x1: p1.x, y1: p1.y, x2: p0.x, y2: p0.y)
                return (spine, true)
            }
        }

        // 无折线时构造适度舒展的水平短脊线
        let charCount = Float(max(2, text.count))
        let halfW: Float = isMacro
            ? min(wf * 0.14, max(22.0, charCount * (place.kind == .sea ? 11.5 : 8.8)))
            : min(wf * 0.08, max(12.0, charCount * 4.8))
        let radius = max(0, min(halfW, anchorX - marginX, wf - marginX - anchorX))
        return (Spine(x0: anchorX - radius, y0: anchorY, x1: anchorX, y1: anchorY,
                      x2: anchorX + radius, y2: anchorY), false)
    }
}
