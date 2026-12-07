import Foundation

/// v38.6.2（第四战役 M8）：「史官导演镜（Director Camera）」自动焦点追踪引擎。
/// - 支持三种模式：关闭（`.off`）、单国锁定跟踪（`.followNation`）、全局战局热点导演镜（`.warSpotlight`）；
/// - 综合评分活跃激战（交锋兵力规模）、都城围攻危机、近期领土易主与重大外交宣战；
/// - 内置滞回冷却（默认 `minDwellDays = 14`）与显著度门槛（新热点须领先旧焦点 ≥ 28%），确保高倍速看海/录屏时镜头丝滑推进、绝不左右横跳。
public enum DirectorCameraEngine {

    public enum Mode: String, Codable, CaseIterable, Sendable, Identifiable {
        case off           = "off"
        case followNation  = "follow_nation"
        case warSpotlight  = "war_spotlight"

        public var id: String { rawValue }
        public var label: String {
            switch self {
            case .off:          return "自由镜头"
            case .followNation: return "单国跟随"
            case .warSpotlight: return "史官导演镜"
            }
        }
    }

    public struct SpotlightTarget: Sendable, Equatable {
        public let x: Double               // 归一化模拟坐标
        public let y: Double
        public let suggestedZoom: Double   // 推荐缩放倍数（1.0 = 全图适配，2.4 = 战区特写）
        public let score: Double
        public let provinceId: String?
        public let nationId: String?
        public let headline: String
        public let selectedDay: Int

        public init(
            x: Double,
            y: Double,
            suggestedZoom: Double,
            score: Double,
            provinceId: String?,
            nationId: String?,
            headline: String,
            selectedDay: Int
        ) {
            self.x = x
            self.y = y
            self.suggestedZoom = suggestedZoom
            self.score = score
            self.provinceId = provinceId
            self.nationId = nationId
            self.headline = headline
            self.selectedDay = selectedDay
        }
    }

    /// 评估当前帧最值得镜头聚焦的坐标与解说短标题（100% 确定性，纯读零副作用）。
    public static func evaluateSpotlight(
        _ r: JS,
        mode: Mode,
        followedNationId: String? = nil,
        previous: SpotlightTarget? = nil,
        minDwellDays: Int = 14
    ) -> SpotlightTarget? {
        guard mode != .off, !r.world.isNull else { return nil }
        let day = r.world.day.safeOptionalInt ?? 0
        let provs = r.world.provinces.asArray
        guard !provs.isEmpty else { return nil }

        var provById = [String: JS](minimumCapacity: provs.count)
        for p in provs { provById[p.fieldString("id")] = p }

        var nationNameById = [String: String]()
        for n in r.world.nations.asArray {
            nationNameById[n.fieldString("id")] = n.name.optionalString ?? n.fieldString("id")
        }

        // 模式 1：单国锁定跟随（优先追踪该国正在激战的前线中心，否则平滑锁定其版图重心）
        if mode == .followNation, let nid = followedNationId, !nid.isEmpty {
            let nName = nationNameById[nid] ?? nid
            let myFighting = r.world.armies.asArray.filter {
                $0.fieldString("nationId") == nid && $0.fieldNumber("troops") > 0 && $0.fieldString("status") == "fighting"
            }
            if let hot = myFighting.max(by: {
                let lt = $0.fieldNumber("troops"), rt = $1.fieldNumber("troops")
                return lt != rt ? lt < rt : $0.fieldString("id") > $1.fieldString("id")
            }), let p = provById[hot.fieldString("provinceId")] {
                let pName = p.name.optionalString ?? p.fieldString("id")
                return SpotlightTarget(
                    x: p.center.x.asNumber,
                    y: p.center.y.asNumber,
                    suggestedZoom: 2.25,
                    score: hot.fieldNumber("troops"),
                    provinceId: p.fieldString("id"),
                    nationId: nid,
                    headline: "\(nName) · \(pName)激战",
                    selectedDay: day
                )
            }
            let owned = provs.filter { $0.fieldString("controller") == nid }
            guard !owned.isEmpty else { return nil }
            let cx = owned.reduce(0.0) { $0 + $1.center.x.asNumber } / Double(owned.count)
            let cy = owned.reduce(0.0) { $0 + $1.center.y.asNumber } / Double(owned.count)
            let zoom = owned.count > 80 ? 1.25 : (owned.count > 25 ? 1.65 : 2.15)
            return SpotlightTarget(
                x: cx,
                y: cy,
                suggestedZoom: zoom,
                score: 100.0,
                provinceId: nil,
                nationId: nid,
                headline: "跟随 · \(nName)（\(owned.count) 州）",
                selectedDay: day
            )
        }

        // 模式 2：史官导演镜 — 全局扫描最激烈会战、首都围城与兵力对峙
        var capitalSet = Set<String>()
        if !r.world.cities.isNull {
            for c in r.world.cities.asArray where c.isCapital.isTruthy {
                capitalSet.insert(c.fieldString("provinceId"))
            }
        }

        var scoreByProv = [String: (score: Double, reason: String, nation: String?)]()

        // 1) 活跃围城（首都围城权重最高！）
        if !r.occupation.isNull && !r.occupation.sieges.isNull {
            for sg in r.occupation.sieges.asArray {
                let pid = sg.fieldString("provinceId")
                guard provById[pid] != nil else { continue }
                let maxR = max(1.0, sg.fieldNumber("maximum"))
                let prog = max(0.0, min(1.0, 1.0 - sg.fieldNumber("resistance") / maxR))
                let isCap = capitalSet.contains(pid)
                let base = isCap ? 260.0 : 110.0
                let sc = base + prog * (isCap ? 140.0 : 75.0)
                let ctrl = sg.fieldString("controller")
                let label = isCap ? "首都危城围攻" : "前线围城战"
                let prev = scoreByProv[pid]?.score ?? 0
                if sc > prev {
                    scoreByProv[pid] = (sc, label, ctrl.isEmpty ? nil : ctrl)
                }
            }
        }

        // 2) 活跃野战交锋兵力规模
        var fightingTroopsByProv = [String: Double]()
        var fightingNationByProv = [String: String]()
        for a in r.world.armies.asArray where a.fieldNumber("troops") > 0 && a.fieldString("status") == "fighting" {
            let pid = a.fieldString("provinceId")
            guard provById[pid] != nil else { continue }
            fightingTroopsByProv[pid, default: 0] += a.fieldNumber("troops")
            if fightingNationByProv[pid] == nil { fightingNationByProv[pid] = a.fieldString("nationId") }
        }
        for pid in fightingTroopsByProv.keys.sorted() {
            let tr = fightingTroopsByProv[pid] ?? 0
            let isCap = capitalSet.contains(pid)
            let sc = 130.0 + min(220.0, tr / 300.0) + (isCap ? 120.0 : 0.0)
            let cur = scoreByProv[pid]
            scoreByProv[pid] = ((cur?.score ?? 0) + sc, isCap ? "都城决战" : "主力会战", cur?.nation ?? fightingNationByProv[pid])
        }

        // 3) 近期重大史实/战局事件（5 日内）
        if !r.world.events.isNull && r.world.events.isArray {
            for ev in r.world.events.asArray.suffix(12) {
                let evDay = ev.day.safeOptionalInt ?? -999
                guard day - evDay <= 5 else { continue }
                let pid = ev.province.optionalString ?? ev.provinceId.optionalString ?? ""
                guard !pid.isEmpty, provById[pid] != nil else { continue }
                let kind = ev.kind.optionalString ?? ""
                let bonus: Double = (kind == "war" || kind == "event") ? 190.0 : 75.0
                let cur = scoreByProv[pid]
                scoreByProv[pid] = ((cur?.score ?? 0) + bonus, kind == "war" ? "新战端爆发" : "重大风云", cur?.nation)
            }
        }

        guard let best = scoreByProv.sorted(by: {
            if abs($0.value.score - $1.value.score) > 1e-6 { return $0.value.score > $1.value.score }
            return $0.key < $1.key
        }).first, let bp = provById[best.key] else {
            return previous
        }

        // 滞回防抖：在驻留冷却期内，只有新热点分值 ≥ 旧焦点 1.28× 才切镜
        if let prev = previous, prev.provinceId != best.key, day - prev.selectedDay < max(1, minDwellDays) {
            let prevLiveScore = prev.provinceId.flatMap { scoreByProv[$0]?.score } ?? (prev.score * 0.65)
            if best.value.score < max(prevLiveScore, 80.0) * 1.28 {
                return prev
            }
        }

        let pName = bp.name.optionalString ?? best.key
        let zoom = best.value.score >= 300 ? 2.45 : (best.value.score >= 180 ? 2.10 : 1.75)
        return SpotlightTarget(
            x: bp.center.x.asNumber,
            y: bp.center.y.asNumber,
            suggestedZoom: zoom,
            score: (best.value.score * 10.0).rounded() / 10.0,
            provinceId: best.key,
            nationId: best.value.nation,
            headline: "\(pName) · \(best.value.reason)",
            selectedDay: day
        )
    }
}
