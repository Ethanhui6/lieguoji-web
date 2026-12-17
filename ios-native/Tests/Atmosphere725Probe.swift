@main
enum Atmosphere725Probe {
    static func main() {
        verifyBudget()
        verifySlices()
        print("Atmosphere725Probe: OK")
    }

    private static func verifyBudget() {
        // 常温 (thermal == 0): 保留 1/2/4 季节；5 仅在有本地天气时保留；0 不画
        for season: Float in [1, 2, 4] {
            expectEqual(
                MapAtmosphereBudget.mode(season: season, thermal: 0, hasLocalWeather: false, enabled: true),
                season,
                "thermal=0 keeps season \(season) without local weather"
            )
            expectEqual(
                MapAtmosphereBudget.mode(season: season, thermal: 0, hasLocalWeather: true, enabled: true),
                season,
                "thermal=0 keeps season \(season) with local weather"
            )
        }
        expectEqual(
            MapAtmosphereBudget.mode(season: 5, thermal: 0, hasLocalWeather: true, enabled: true),
            5,
            "thermal=0 keeps mode 5 with local weather"
        )
        expectEqual(
            MapAtmosphereBudget.mode(season: 5, thermal: 0, hasLocalWeather: false, enabled: true),
            0,
            "thermal=0 drops mode 5 without local weather"
        )
        expectEqual(
            MapAtmosphereBudget.mode(season: 0, thermal: 0, hasLocalWeather: false, enabled: true),
            0,
            "season=0 never draws"
        )
        expectEqual(
            MapAtmosphereBudget.mode(season: 0, thermal: 0, hasLocalWeather: true, enabled: true),
            0,
            "season=0 does not promote with local weather"
        )

        // 温热 (thermal == 1): 无天气一律 0，有天气统一降级为 5，禁止全图花瓣等空转
        for season: Float in [1, 2, 4, 5] {
            expectEqual(
                MapAtmosphereBudget.mode(season: season, thermal: 1, hasLocalWeather: false, enabled: true),
                0,
                "thermal=1 without local weather disables season \(season)"
            )
            expectEqual(
                MapAtmosphereBudget.mode(season: season, thermal: 1, hasLocalWeather: true, enabled: true),
                5,
                "thermal=1 with local weather degrades season \(season) to 5"
            )
        }
        expectEqual(
            MapAtmosphereBudget.mode(season: 0, thermal: 1, hasLocalWeather: true, enabled: true),
            0,
            "thermal=1 season=0 stays 0"
        )

        // 严重/危急 (thermal >= 2): 一律 0
        for thermal in [2, 3, 99] {
            for season: Float in [0, 1, 2, 4, 5] {
                expectEqual(
                    MapAtmosphereBudget.mode(season: season, thermal: thermal, hasLocalWeather: true, enabled: true),
                    0,
                    "thermal=\(thermal) forces 0 for season \(season)"
                )
            }
        }

        // 关闭 (enabled == false): 一律 0
        for season: Float in [0, 1, 2, 4, 5] {
            expectEqual(
                MapAtmosphereBudget.mode(season: season, thermal: 0, hasLocalWeather: true, enabled: false),
                0,
                "disabled forces 0 at thermal=0 for season \(season)"
            )
            expectEqual(
                MapAtmosphereBudget.mode(season: season, thermal: 1, hasLocalWeather: true, enabled: false),
                0,
                "disabled forces 0 at thermal=1 for season \(season)"
            )
        }

        // 异常值: 非法 season (含 3、负数、小数、超界、NaN、Inf) 与负数 thermal 一律 0
        let invalidSeasons: [Float] = [-1, -0.0, 0.5, 1.5, 3, 6, .nan, .infinity, -.infinity]
        for season in invalidSeasons {
            for thermal in [0, 1] {
                expectEqual(
                    MapAtmosphereBudget.mode(season: season, thermal: thermal, hasLocalWeather: true, enabled: true),
                    0,
                    "invalid season \(season) at thermal=\(thermal) must be 0"
                )
                expectEqual(
                    MapAtmosphereBudget.mode(season: season, thermal: thermal, hasLocalWeather: false, enabled: true),
                    0,
                    "invalid season \(season) without weather at thermal=\(thermal) must be 0"
                )
            }
        }
        for season: Float in [1, 2, 4, 5] {
            expectEqual(
                MapAtmosphereBudget.mode(season: season, thermal: -1, hasLocalWeather: true, enabled: true),
                0,
                "negative thermal forces 0 for season \(season)"
            )
        }
    }

    private static func verifySlices() {
        var slices = PresentationSlices()

        // 起点前的异常时间一律忽略，不建立起点
        slices.record(time: .nan, moving: true, segment: 9)
        slices.record(time: .infinity, moving: true, segment: 9)
        slices.record(time: -.infinity, moving: true, segment: 9)
        slices.record(time: -1.0, moving: true, segment: 9)
        slices.record(time: 0.0, moving: true, segment: 9)
        expectAllEmpty(slices, "invalid timestamps before anchor must be ignored")

        // 首个有效时间只记起点
        slices.record(time: 10.0, moving: false, segment: 1)
        expectAllEmpty(slices, "first valid timestamp only sets anchor")

        // 非法或非递增（重复/乱序/溢出）时间忽略且不影响起点 (10.0, still, seg=1)
        slices.record(time: 10.0, moving: true, segment: 2)
        slices.record(time: 9.5, moving: true, segment: 2)
        slices.record(time: .nan, moving: true, segment: 2)
        slices.record(time: .infinity, moving: true, segment: 2)
        slices.record(time: -.infinity, moving: true, segment: 2)
        slices.record(time: -0.25, moving: true, segment: 2)
        slices.record(time: 0.0, moving: true, segment: 2)
        slices.record(time: .greatestFiniteMagnitude, moving: true, segment: 2)
        expectAllEmpty(slices, "non-increasing or invalid timestamps must not emit or shift anchor")

        // 同段连续静止: 正常帧 + 真长帧（严禁按长短丢样本）
        slices.record(time: 10.016, moving: false, segment: 1)
        slices.record(time: 10.616, moving: false, segment: 1)

        // 同段状态切换: still -> moving 归 transition
        slices.record(time: 10.636, moving: true, segment: 1)

        // 同段连续移动: 正常帧 + 连续同状态真长帧（420ms、2500ms 均必须保留）
        slices.record(time: 10.652, moving: true, segment: 1)
        slices.record(time: 11.072, moving: true, segment: 1)
        slices.record(time: 13.572, moving: true, segment: 1)

        // 中途乱序与重复时间忽略且不破坏当前状态 (13.572, moving, seg=1)
        slices.record(time: 12.0, moving: false, segment: 99)
        slices.record(time: 13.572, moving: false, segment: 99)

        // 同段状态切换: moving -> still 归 transition
        slices.record(time: 13.602, moving: false, segment: 1)

        // 跨段: 同状态跨段归 interrupted
        slices.record(time: 13.622, moving: false, segment: 2)
        // 跨段且同时变状态: 跨 segment 优先归 interrupted，不归 transition
        slices.record(time: 13.972, moving: true, segment: 3)
        // 新段内恢复连续移动
        slices.record(time: 13.988, moving: true, segment: 3)

        expectClose(slices.stillMs, [16.0, 600.0], "stillMs")
        expectClose(slices.movingMs, [16.0, 420.0, 2500.0, 16.0], "movingMs")
        expectClose(slices.transitionMs, [20.0, 30.0], "transitionMs")
        expectClose(slices.interruptedMs, [20.0, 350.0], "interruptedMs")
    }

    private static func expectAllEmpty(_ slices: PresentationSlices, _ message: String, line: UInt = #line) {
        if !slices.movingMs.isEmpty || !slices.stillMs.isEmpty || !slices.transitionMs.isEmpty || !slices.interruptedMs.isEmpty {
            fatalError("Atmosphere725Probe line \(line): \(message)")
        }
    }

    private static func expectEqual(_ actual: Float, _ expected: Float, _ message: String, line: UInt = #line) {
        if actual != expected {
            fatalError("Atmosphere725Probe line \(line): \(message) (actual=\(actual), expected=\(expected))")
        }
    }

    private static func expectClose(
        _ actual: [Double],
        _ expected: [Double],
        _ label: String,
        tolerance: Double = 1e-6,
        line: UInt = #line
    ) {
        if actual.count != expected.count {
            fatalError("Atmosphere725Probe line \(line): \(label) count mismatch (actual=\(actual), expected=\(expected))")
        }
        for (index, pair) in zip(actual, expected).enumerated() {
            if !(abs(pair.0 - pair.1) <= tolerance) {
                fatalError("Atmosphere725Probe line \(line): \(label)[\(index)] mismatch (actual=\(pair.0), expected=\(pair.1))")
            }
        }
    }
}
