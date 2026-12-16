#if MARCH_ROUTE_PROBE
import Foundation
@main
enum MarchRouteProbe {
    private typealias S = MarchRouteReading.Summary
    private static func expect(_ ok: Bool, _ label: String) {
        if !ok { fatalError("MarchRouteProbe failed: \(label)") }
    }
    private static func run(_ segs: [(Double, Double, Bool, Bool, Bool)], ticksPerDay: Int) -> S? {
        var acc = MarchRouteReading.Accumulator()
        for s in segs {
            expect(acc.add(distance: s.0, speedPerTick: s.1, sea: s.2, mountain: s.3, rough: s.4), "add")
        }
        return acc.finish(ticksPerDay: ticksPerDay)
    }
    static func main() {
        let s1 = run([(6, 2, false, false, false), (10, 2, true, false, false), (2, 1, false, true, false), (0, 0, true, false, true)], ticksPerDay: 4)
        expect(s1 == S(days: 3, sea: true, mountain: true, rough: false, landing: true), "crossSea")
        expect(s1?.text(retreating: false) == "渡海行军，途经山地，约 3 日抵达", "crossTxt")
        expect(s1?.text(retreating: true) == "渡海撤回，途经山地，约 3 日抵达", "crossRet")
        let s2 = run([(4, 2, false, false, false), (4, 2, true, false, false), (2, 2, false, false, false), (6, 2, true, false, false), (0, 1, false, true, true)], ticksPerDay: 4)
        expect(s2 == S(days: 2, sea: true, mountain: false, rough: false, landing: false), "endSea")
        expect(s2?.text(retreating: false) == "渡海行军，约 2 日抵达", "endSeaTxt")
        expect(s2?.text(retreating: true) == "渡海撤回，约 2 日抵达", "endSeaRet")
        let s3 = run([(3, 0.25, false, true, false), (2, 0.5, false, false, true)], ticksPerDay: 5)
        expect(s3 == S(days: 4, sea: false, mountain: true, rough: true, landing: false), "slow")
        expect(s3?.text(retreating: false) == "陆路行军，途经山地、高原或崎岖地带，约 4 日抵达", "slowTxt")
        expect(s3?.text(retreating: true) == "陆路撤退，途经山地、高原或崎岖地带，约 4 日抵达", "slowRet")
        var short = MarchRouteReading.Accumulator()
        for _ in 0..<10 { expect(short.add(distance: 0.1, speedPerTick: 1, sea: false, mountain: false, rough: false), "sh10") }
        let s4 = short.finish(ticksPerDay: 1)
        expect(s4 == S(days: 1, sea: false, mountain: false, rough: false, landing: false), "short1")
        expect(s4?.text(retreating: false) == "陆路行军，约 1 日抵达", "shortTxt")
        expect(s4?.text(retreating: true) == "陆路撤退，约 1 日抵达", "shortRet")
        expect(short.add(distance: 0.2, speedPerTick: 1, sea: false, mountain: false, rough: false), "shAdd")
        expect(short.finish(ticksPerDay: 0) == nil && short.finish(ticksPerDay: -1) == nil, "badTpd")
        expect(short.finish(ticksPerDay: 1)?.days == 2, "short2")
        expect(run([(.leastNonzeroMagnitude, 1e100, false, false, false)], ticksPerDay: 24)?.days == 1, "tiny")
        expect(MarchRouteReading.Accumulator().finish(ticksPerDay: 1) == nil, "empty")
        expect(run([(0, 0, true, true, true), (0, 1, false, false, false)], ticksPerDay: 1) == nil, "zeroOnly")
        let bad: [(Double, Double)] = [(-1, 1), (.nan, 1), (.infinity, 1), (0, -1), (0, .nan), (0, .infinity), (1, 0), (1, -2), (.greatestFiniteMagnitude, 0.5)]
        for (i, p) in bad.enumerated() {
            var a = MarchRouteReading.Accumulator()
            expect(a.add(distance: 1, speedPerTick: 1, sea: false, mountain: false, rough: false), "pre\(i)")
            expect(!a.add(distance: p.0, speedPerTick: p.1, sea: false, mountain: false, rough: false), "bad\(i)")
            expect(!a.add(distance: 1, speedPerTick: 1, sea: false, mountain: false, rough: false), "stick\(i)")
            expect(a.finish(ticksPerDay: 1) == nil, "nil\(i)")
        }
        var sumOv = MarchRouteReading.Accumulator()
        expect(sumOv.add(distance: .greatestFiniteMagnitude, speedPerTick: 1, sea: false, mountain: false, rough: false), "ov1")
        expect(!sumOv.add(distance: .greatestFiniteMagnitude, speedPerTick: 1, sea: false, mountain: false, rough: false), "ov2")
        expect(sumOv.finish(ticksPerDay: 1) == nil, "ovNil")
        let overIntMax = Double(sign: .plus, exponent: Int.bitWidth - 1, significand: 1)
        expect(run([(overIntMax, 1, false, false, false)], ticksPerDay: 1) == nil, "intMaxOv")
        expect(run([(overIntMax, 1, false, false, false)], ticksPerDay: 2)?.days == (1 << (Int.bitWidth - 2)), "intMaxDiv")
        print("MarchRouteProbe OK")
    }
}
#endif
