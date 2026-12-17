import Foundation

/// 43.4.9 (Build 748) 断点续传、改选资源留存、校验值核对与稳定防换线回归探针。
@main
enum TransferResume748Probe {
    typealias Retention = IPAHTTP.ResumeRetention

    static func main() {
        var assertions = 0
        testHTTPStatusClassification(assertions: &assertions)
        testSelectionChangeRetention(assertions: &assertions)
        testRouteStabilityUnderConcurrentBlips(assertions: &assertions)
        testPauseReconnectAndChecksumFallback(assertions: &assertions)
        print("TransferResume748Probe PASSED: \(assertions) assertions verified across HTTP status, selection diff, concurrent route stability & checksum fallback.")
    }

    private static func expect(
        _ condition: @autoclosure () -> Bool,
        _ message: @autoclosure () -> String,
        assertions: inout Int,
        line: UInt = #line
    ) {
        assertions += 1
        if !condition() {
            fatalError("TransferResume748Probe FAILED (line \(line)): \(message())")
        }
    }

    /// 核对瞬时限流/网关错误（408/429/5xx）不误杀健康线路，坏响应/无 Range 立即识别。
    private static func testHTTPStatusClassification(assertions: inout Int) {
        expect(IPAHTTP.classify(status: 206, probe: false, binary: true) == .ok, "206 binary piece is ok", assertions: &assertions)
        expect(IPAHTTP.classify(status: 200, probe: true, binary: true) == .ok, "200 binary probe is ok", assertions: &assertions)
        expect(IPAHTTP.classify(status: 200, probe: false, binary: true) == .rangeUnsupported, "200 on ranged piece means range unsupported", assertions: &assertions)

        for status in [408, 429, 500, 502, 503, 504] {
            expect(
                IPAHTTP.classify(status: status, probe: false, binary: false) == .retryableTransient,
                "status \(status) must classify as retryableTransient even with HTML error body",
                assertions: &assertions
            )
            expect(
                IPAHTTP.classify(status: status, probe: true, binary: true) == .retryableTransient,
                "probe status \(status) must classify as retryableTransient",
                assertions: &assertions
            )
        }

        for status in [400, 403, 404, 410, 416] {
            expect(
                IPAHTTP.classify(status: status, probe: false, binary: true) == .permanentInvalid,
                "status \(status) must classify as permanentInvalid",
                assertions: &assertions
            )
        }
        expect(IPAHTTP.classify(status: 206, probe: false, binary: false) == .permanentInvalid, "non-binary 206 (captive portal/gzip) rejected", assertions: &assertions)
    }

    /// 核对改选资源集合时：保留交集续传与稳定线路，只停掉取消勾选的旧任务，新选文件正常加入。
    private static func testSelectionChangeRetention(assertions: inout Int) {
        let initial: Set<String> = ["maps/a.bin", "maps/b.bin", "audio/c.ogg", "art/d.png"]

        // 1. 取消勾选 audio/art，保留 maps -> kept 2, retired 2, preserveRoute = true
        let trimmed = Retention.planSelectionChange(previous: initial, next: ["maps/a.bin", "maps/b.bin"])
        expect(trimmed.kept == ["maps/a.bin", "maps/b.bin"], "kept files mismatch", assertions: &assertions)
        expect(trimmed.retired == ["audio/c.ogg", "art/d.png"], "only unchecked files should retire", assertions: &assertions)
        expect(trimmed.added.isEmpty, "no new files added when trimming", assertions: &assertions)
        expect(trimmed.preserveRoute, "overlapping selection must preserve proven route", assertions: &assertions)

        // 2. 增选一个新模块同时去掉一个旧模块
        let mixed = Retention.planSelectionChange(previous: initial, next: ["maps/a.bin", "maps/b.bin", "hd/60k.bin"])
        expect(mixed.kept == ["maps/a.bin", "maps/b.bin"], "mixed kept mismatch", assertions: &assertions)
        expect(mixed.retired == ["audio/c.ogg", "art/d.png"], "mixed retired mismatch", assertions: &assertions)
        expect(mixed.added == ["hd/60k.bin"], "mixed added mismatch", assertions: &assertions)
        expect(mixed.preserveRoute, "mixed overlap must keep route", assertions: &assertions)

        // 3. 完全切换到互不相交的另一批资源 -> 全退旧、可重测线
        let disjoint = Retention.planSelectionChange(previous: initial, next: ["video/intro.mp4"])
        expect(disjoint.kept.isEmpty, "disjoint has no kept", assertions: &assertions)
        expect(disjoint.retired == initial, "disjoint retires all previous", assertions: &assertions)
        expect(disjoint.added == ["video/intro.mp4"], "disjoint adds new", assertions: &assertions)
        expect(!disjoint.preserveRoute, "disjoint selection does not force stale route", assertions: &assertions)

        // 4. 原样续传
        let same = Retention.planSelectionChange(previous: initial, next: initial)
        expect(same.kept == initial && same.retired.isEmpty && same.added.isEmpty && same.preserveRoute, "identical resume keeps everything", assertions: &assertions)
    }

    /// 核对稳定下载防抖：同 2 秒内的 4 路并发瞬时失败合并为 1 次事件不换线；稳态线路容忍 2 次独立抖动，第 3 次才换线；永久错误立即换线。
    private static func testRouteStabilityUnderConcurrentBlips(assertions: inout Int) {
        var stability = Retention.RouteStability()
        let primary = "cdn-primary"

        // 先连续稳定下载 6 片，进入稳态
        for _ in 0..<6 { stability.recordSuccess(route: primary) }

        // t=10.0..11.2：4 路并发同时遇到瞬时 503，合并为第 1 次波动 -> 不换线
        for dt in [0.0, 0.2, 0.6, 1.2] {
            let sw = stability.shouldSwitchRoute(route: primary, permanentInvalid: false, at: 10.0 + dt)
            expect(!sw, "concurrent burst at +\(dt)s must not switch steady route", assertions: &assertions)
        }

        // t=13.5：第 2 次独立波动 -> 稳态线路仍保持不换线
        expect(!stability.shouldSwitchRoute(route: primary, permanentInvalid: false, at: 13.5), "2nd independent blip on steady route should retry", assertions: &assertions)

        // 中途重连恢复成功 1 片 -> 重置失败计数，后续 2 次波动仍不换线
        stability.recordSuccess(route: primary)
        expect(!stability.shouldSwitchRoute(route: primary, permanentInvalid: false, at: 20.0), "reset after success: 1st blip stays", assertions: &assertions)
        expect(!stability.shouldSwitchRoute(route: primary, permanentInvalid: false, at: 23.0), "reset after success: 2nd blip stays", assertions: &assertions)

        // 第 3 次连续独立失败 -> 触发换线
        expect(stability.shouldSwitchRoute(route: primary, permanentInvalid: false, at: 26.5), "3rd independent failure must switch away", assertions: &assertions)

        // 未达稳态的新备线：第 1 次失败留一次重连，第 2 次独立失败即切线
        let backup = "cdn-backup"
        expect(!stability.shouldSwitchRoute(route: backup, permanentInvalid: false, at: 30.0), "unproven route retries once", assertions: &assertions)
        expect(stability.shouldSwitchRoute(route: backup, permanentInvalid: false, at: 33.0), "unproven route switches on 2nd independent failure", assertions: &assertions)

        // 永久性错误（404 / 坏校验 / Range 被忽略）：哪怕已稳态也立即切线！
        for _ in 0..<10 { stability.recordSuccess(route: primary) }
        expect(stability.shouldSwitchRoute(route: primary, permanentInvalid: true, at: 40.0), "permanent invalid must switch immediately even when steady", assertions: &assertions)
    }

    /// 端到端断点样本：暂停保留已校验分片 + 坏校验回退 + 改选资源后仅续传缺失分片。
    private static func testPauseReconnectAndChecksumFallback(assertions: inout Int) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("probe748-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let targetURL = dir.appendingPathComponent("map-60k.bin")
        let total: Int64 = 2_621_440 // 2.5 MiB -> 5 chunks of 512 KiB
        let goodSha = "abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789"
        let chunkBytes = HotPackParts.chunkSize(total)
        let urls = HotPackParts.urls(targetURL)

        // 模拟已下载前 3 片后暂停
        try! Data(count: Int(total)).write(to: urls.part)
        let savedParts = HotPackParts(sha256: goodSha, size: total, chunkBytes: chunkBytes, done: [0, 1, 2])
        try! JSONEncoder().encode(savedParts).write(to: urls.meta)

        // 1. 改选资源但仍保留此文件 + 校验值一致 -> 精准接回前 3 片，仅需续传后 2 片
        let loaded = HotPackParts.load(targetURL, size: total, sha256: goodSha)
        expect(loaded != nil, "matching checksum part file must reload cleanly", assertions: &assertions)
        if let loaded {
            expect(loaded.done == [0, 1, 2], "reloaded done chunks should be [0,1,2]", assertions: &assertions)
            expect(loaded.bytes == 3 * chunkBytes, "reloaded byte count exact", assertions: &assertions)
            let remaining = (0..<loaded.count).filter { !loaded.done.contains($0) }
            expect(remaining == [3, 4], "only missing tail chunks [3,4] should be requested", assertions: &assertions)
        }

        // 2. 清单更新导致校验值变化 -> 旧分片自动失效，绝不混拼新旧版本字节！
        let wrongSha = "1111111111111111111111111111111111111111111111111111111111111111"
        expect(HotPackParts.load(targetURL, size: total, sha256: wrongSha) == nil, "mismatched sha256 must reject stale parts", assertions: &assertions)

        // 3. 联动 UpdateRoutePolicy：验证稳态重试与最终回退路径
        var policy = UpdateRoutePolicy(ordered: ["https://cdn1.example/a", "https://cdn2.example/a", "https://origin.example/a"])
        var stab = Retention.RouteStability()
        for _ in 0..<5 { stab.recordSuccess(route: policy.current!); policy.succeeded(policy.current!) }
        // 瞬时抖动合并后不切走 cdn1
        if stab.shouldSwitchRoute(route: policy.current!, permanentInvalid: false, at: 1.0) { policy.failed(policy.current!, invalidResponse: false) }
        if stab.shouldSwitchRoute(route: policy.current!, permanentInvalid: false, at: 1.4) { policy.failed(policy.current!, invalidResponse: false) }
        expect(policy.current == "https://cdn1.example/a", "cdn1 stays pinned across concurrent blip", assertions: &assertions)
        // 永久 404 立即切到 cdn2，不回退坏线
        policy.failed("https://cdn1.example/a", invalidResponse: true)
        expect(policy.current == "https://cdn2.example/a", "404 switches immediately to cdn2", assertions: &assertions)
    }
}
