import Foundation

@main
enum HistoryNoticeTextProbe {
    static func main() {
        var checked = 0
        func expect(_ actual: String, _ expected: String, _ label: String) {
            guard actual == expected else {
                fatalError("FAIL \(label): got '\(actual)' expected '\(expected)'")
            }
            checked += 1
        }

        let headingCases: [(Bool, Bool, Bool, Bool, String)] = [
            (true, true, false, false, "局势推演"), (true, true, false, true, "局势推演"),
            (true, true, true, false, "局势推演"), (true, true, true, true, "局势推演"),
            (true, false, false, false, "推演抉择"), (true, false, false, true, "推演抉择"),
            (true, false, true, false, "推演抉择"), (true, false, true, true, "推演抉择"),
            (false, false, false, false, "历史抉择"), (false, false, false, true, "历史抉择"),
            (false, false, true, false, "沙盘抉择"), (false, false, true, true, "沙盘抉择"),
            (false, true, false, false, "历史记载"), (false, true, false, true, "本局改写"),
            (false, true, true, false, "本局改写"), (false, true, true, true, "本局改写"),
        ]
        for (p, r, s, c, expected) in headingCases {
            expect(HistoryNoticeText.heading(projection: p, resolved: r, sandbox: s, changed: c),
                   expected, "heading(\(p),\(r),\(s),\(c))")
        }

        let badgeCases: [(Bool, Bool, String)] = [
            (true, true, "预设走向"), (true, false, "另一走向"),
            (false, true, "史实路线"), (false, false, "架空分支"),
        ]
        for (p, primary, expected) in badgeCases {
            expect(HistoryNoticeText.badge(projection: p, primary: primary),
                   expected, "badge(\(p),\(primary))")
        }

        let dateCases: [(String, Bool, String)] = [
            ("", false, ""), ("", true, ""),
            ("  \t\n\u{3000}", false, ""), ("  \t\n\u{3000}", true, ""),
            ("公元前221年", false, "史料时间：公元前221年"),
            ("公元前221年", true, "推演时间：公元前221年"),
            (" 184年春 ", false, "史料时间：184年春"),
            ("史料时间：公元前221年", false, "史料时间：公元前221年"),
            ("史料时间: 184年", false, "史料时间：184年"),
            ("推演时间：第12年", true, "推演时间：第12年"),
            ("史料时间 公元前221年", true, "推演时间：公元前221年"),
            ("推演时间·-221年", false, "史料时间：-221年"),
            ("推演时间：推演时间：第3年", true, "推演时间：第3年"),
            ("史料时间：  ", false, ""), ("推演时间", true, ""),
        ]
        for (raw, p, expected) in dateCases {
            let formatted = HistoryNoticeText.date(raw, projection: p)
            expect(formatted, expected, "date(\(raw),\(p))")
            expect(HistoryNoticeText.date(formatted, projection: p), expected, "date-idem(\(raw),\(p))")
        }
        print("HistoryNoticeTextProbe OK (\(checked) checks)")
    }
}
