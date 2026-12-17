"""Loopback-only tests for the updater's real download delegate and route selection.
The desktop session uses Foundation's ephemeral configuration. Only iOS can
exercise OS suspension, relaunch and system resume data.
"""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import os
import subprocess
import tempfile
import threading
import time

app = Path(__file__).resolve().parents[1] / "App"
counts = {}
payload = bytes(range(256)) * 256
piece = 2097152
package = b"PK\x03\x04" + b"Z" * (piece * 2 + 173 - 4)
requested = []


class Host(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        print("GET", self.path, self.headers.get("Range"), flush=True)
        counts[self.path] = counts.get(self.path, 0) + 1
        if self.path == "/slow":
            time.sleep(1)
        if self.path == "/package":
            start, end = map(int, self.headers["Range"][6:].split("-"))
            requested.append((start, end))
            self.send_response(206)
            self.send_header("Content-Range", f"bytes {start}-{end}/{len(package)}")
            body = package[start:end+1]
        elif self.path == "/range" or self.path == "/slow":
            assert self.headers.get("Range") == "bytes=512-4607"
            self.send_response(206)
            self.send_header("Content-Range", "bytes 512-4607/65536")
            body = payload[512:4608]
        else:
            self.send_response(200)
            body = payload
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Content-Type", "application/octet-stream")
        self.end_headers()
        try:
            self.wfile.write(body)
        except OSError:
            pass


# Replace only the platform-specific digest bridge. Content verification in
# the app continues to use CryptoKit. Here we check every returned byte.
test = r"""
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
enum OnlinePlatform {
    static func ipaDigest(_ data: Data) -> String {
        let n = data.reduce(UInt64(0)) { ($0 &* 1099511628211) ^ UInt64($1) }
        return String(repeating: String(format: "%016llx", n), count: 4)
    }
    static func sha256OfFile(at url: URL) -> String? { (try? Data(contentsOf: url)).map(ipaDigest) }
}
@main enum Probe {
    static func main() async throws {
        var pool = UpdateRoutePolicy(ordered: ["a","a","b","c"])
        for _ in 0..<100 { pool.succeeded("a"); precondition(pool.current == "a") }
        pool.failed("a", invalidResponse: false)
        precondition(pool.current == "a")
        pool.succeeded("a")
        for _ in 0..<2 { pool.failed("a", invalidResponse: false) }
        precondition(pool.current == "b")
        pool.succeeded("a")
        pool.failed("a", invalidResponse: true)
        precondition(pool.current == "b")
        pool.failed("b", invalidResponse: true)
        precondition(pool.current == "c")
        pool.failed("c", invalidResponse: true)
        precondition(pool.current == nil)
        let base = CommandLine.arguments[1]
        let identifier = UUID().uuidString
        let bg = BackgroundTransfer.shared
        func request(_ path: String) -> URLRequest {
            var req = URLRequest(url: URL(string: base + path)!)
            req.setValue("bytes=512-4607", forHTTPHeaderField: "Range")
            return req
        }
        let req = request("/range")
        let (path, response) = try await bg.download(req, id: identifier, maximumBytes: 4096)
        let bytes = try Data(contentsOf: path)
        precondition(bytes == Data((0..<4096).map { UInt8($0 % 256) }))
        precondition(response.value(forHTTPHeaderField: "Content-Range") == "bytes 512-4607/65536")
        let (again, _) = try await bg.download(req, id: identifier, maximumBytes: 4096)
        precondition(again == path)
        try FileManager.default.removeItem(at: again)
        do {
            _ = try await bg.download(request("/ignored"), id: identifier + "-ignored", maximumBytes: 4096)
            fatalError("Ignored Range was accepted")
        } catch IPATransferError.incorrectRange {}
        let slow = request("/slow")
        let downloading = Task { try await bg.download(slow, id: identifier + "-cancel", maximumBytes: 4096) }
        try await Task.sleep(nanoseconds: 140_000_000)
        downloading.cancel()
        do { _ = try await downloading.value; fatalError("Pause not applied") }
        catch is CancellationError {}
        let whole = URLRequest(url: URL(string: base + "/whole")!)
        let (full, _) = try await bg.download(whole, id: identifier + "-whole", maximumBytes: 65536)
        precondition(IPADownloadJournal.regularSize(full) == 65536)
        try FileManager.default.removeItem(at: full)
        print("PASS stable routes, byte ranges, cold receipt, bad server, pause, whole file")
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(identifier, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let destination = dir.appendingPathComponent("lieguoji-43.2.3-b722.ipa")
        let n = Int(IPAIdentity.pieceSize)
        var package = Data(repeating: 90, count: 2 * n + 173)
        package.replaceSubrange(0..<4, with: [80, 75, 3, 4])
        let slices = [package.prefix(n), package[n..<(2 * n)], package.suffix(173)]
        let hashes = slices.map { OnlinePlatform.ipaDigest(Data($0)) }
        let total = Int64(package.count)
        let plan = IPATransfer.Plan(channel: "fixture", version: "43.2.3", build: 722, size: total,
            sha256: OnlinePlatform.ipaDigest(package), hashes: hashes, destination: destination, cellular: false)
        let identity = try plan.identify(size: total)
        let partial = destination.appendingPathExtension("part")
        var journal = try IPADownloadJournal.create(partial, target: identity, source: base + "/package",
                                                    strongETag: nil, single: false)
        try journal.commit(Data(slices[0]), piece: identity.piece(0)!, trusted: hashes, digest: OnlinePlatform.ipaDigest)
        try journal.markPaused()
        let result = try await IPATransfer.run(plan, probe: { saved in
            precondition(saved?.paused == true && saved?.completed == IPAIdentity.pieceSize)
            return ["unused", "package"].map { node in
                MirrorProbeResult(id: node, name: node, url: base + "/" + node, latencyMs: 3,
                                  speedMBs: 1, ok: true, supportsRange: true, contentLength: total)
            }
        }, notify: { _ in })
        let finalized = try Data(contentsOf: result)
        precondition(finalized == package && !fm.fileExists(atPath: partial.path))
        print("PASS paused IPA resumed on original host, only two missing pieces, complete bytes verified")
    }
}
"""
with tempfile.TemporaryDirectory() as temp, ThreadingHTTPServer(("127.0.0.1", 0), Host) as server:
    root = Path(temp)
    platform = (app / "OnlinePlatform.swift").read_text("utf-8-sig")
    mirror = platform[platform.index("struct MirrorProbeResult:"):platform.index("struct CloudChangelogEntry:")]
    probe = root / "Probe.swift"
    probe.write_text(test + "\n" + mirror, encoding="utf-8")
    exe = root / ("probe.exe" if os.name == "nt" else "probe")
    sources = [app / (s + ".swift") for s in ("IPADownloadJournal", "IPAStore", "UpdateRoutePolicy", "BackgroundTransfer")]
    # Typecheck the request construction and journal handoff used on iOS
    # against the desktop implementation of URLSession.
    for name in ("IPAHTTP.swift", "IPATransfer.swift"):
        code = (app / name).read_text("utf-8-sig")
        offset = code.index("    static func restore") if name == "IPATransfer.swift" else 0
        (root / name).write_text(code[:offset] + code[offset:].replace("#if os(iOS)", "#if UPDATE_PROBE"), encoding="utf-8")
        sources.append(root / name)
    subprocess.run(["swiftc", "-parse-as-library", "-swift-version", "5", "-D", "UPDATE_PROBE",
                    *sources, probe, "-o", exe], check=True, timeout=100)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        subprocess.run([exe, "http://127.0.0.1:" + str(server.server_port)], check=True, timeout=25)
        assert sorted(requested) == [(piece, piece*2-1), (piece*2, len(package)-1)], requested
        assert "/unused" not in counts, counts
        assert counts.get("/range") == 1 and counts.get("/whole") == 1 and counts.get("/ignored") == 1, counts
    finally:
        server.shutdown()
