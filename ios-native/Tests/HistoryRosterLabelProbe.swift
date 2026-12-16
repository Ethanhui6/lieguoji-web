import Foundation

#if HISTORY_ROSTER_LABEL_PROBE
@main
struct HistoryRosterLabelProbe {
    private static func check(_ ok: Bool, _ label: String) {
        if !ok { fatalError("HistoryRosterLabelProbe failed: \(label)") }
    }

    static func main() {
        let cases: [(Double, String?, String)] = [
            (44, "simulation", "局内44岁"), (42, "unknown", "生年待考"), (37.8, "estimated", "约37岁"), (51.2, "year", "约51岁"),
            (40, "collective", "集体执政"), (28.9, "recorded", "28岁"), (64, nil, "64岁"),
            (0, nil, "0岁"), (0, "recorded", "0岁"), (0.7, "recorded", "0岁"),
            (0, "estimated", "约0岁"), (0, "year", "约0岁"), (-0.0, nil, "0岁"),
            (130, "recorded", "130岁"), (25, " RECORDED ", "25岁"), (25, "", "25岁"),
            (25, "bogus", "生年待考"), (-0.1, "recorded", "生年待考"), (-1, nil, "生年待考")
        ]
        for (value, ev, want) in cases {
            let got = HistoryRosterLabel.age(value, evidence: ev)
            check(got == want, "age(\(value), \(ev ?? "nil"))=\(got) != \(want)")
        }
        let bad: [Double] = [-5, .nan, .infinity, -Double.infinity, 130.5, 131, .greatestFiniteMagnitude]
        let kinds: [String?] = [nil, "recorded", "estimated", "year", "unknown", "simulation"]
        for v in bad {
            check(HistoryRosterLabel.age(v, evidence: "collective") == "集体执政", "col(\(v))")
            for ev in kinds {
                check(HistoryRosterLabel.age(v, evidence: ev) == "生年待考", "bad(\(v),\(ev ?? "nil"))")
            }
        }
        for ev in [nil, "recorded", " RECORDED ", ""] as [String?] {
            check(HistoryRosterLabel.caption(ev) == nil, "nil-cap(\(ev ?? "nil"))")
        }
        for ev in ["estimated", "year", "unknown", "collective", "bogus", "simulation"] {
            check(HistoryRosterLabel.caption(ev)?.isEmpty == false, "cap(\(ev))")
        }
        print("HistoryRosterLabelProbe OK")
    }
}
#endif
