import Foundation

@main
struct PeaceSummary762Probe {
    private static var checks = 0

    private static func expect(_ cond: Bool, _ msg: String) {
        checks += 1
        precondition(cond, "FAIL [\(checks)]: \(msg)")
    }

    static func main() {
        // 1. Full annexation.
        let annex = PeaceSummaryFormatter.format(.init(
            victorName: "大秦", loserName: "大楚",
            primaryAttackerName: "大秦", primaryDefenderName: "大楚",
            annexation: true, cededProvinceCount: 6, truceDays: 0
        ))
        expect(!annex.isWhitePeace, "annexation is not white peace")
        expect(annex.compactTags == "全境并吞（6 州）", "annex compact tags: \(annex.compactTags)")
        expect(annex.chronicleLine.contains("大秦彻底并吞大楚") && annex.chronicleLine.contains("收编 6 州"), "annex line: \(annex.chronicleLine)")

        // 2. Combined cession + reparations + vassalization.
        let combo = PeaceSummaryFormatter.format(.init(
            victorName: "大齐", loserName: "大燕",
            primaryAttackerName: "大齐", primaryDefenderName: "大燕",
            annexation: false, cededProvinceCount: 3,
            cededProvinceNames: ["蓟城", "渔阳", "涿郡"],
            reparationsGold: 420,
            vassalizedNames: ["大燕"],
            truceDays: 180
        ))
        expect(!combo.isWhitePeace, "combo is not white peace")
        expect(combo.compactTags == "割地 3 州 · 赔款 420 两 · 称臣附庸", "combo tags: \(combo.compactTags)")
        expect(combo.chronicleLine.contains("割让蓟城、渔阳等 3 州"), "sample names shown: \(combo.chronicleLine)")
        expect(combo.chronicleLine.contains("赔款 420 两") && combo.chronicleLine.contains("大燕称臣附庸"), "reparations + vassal shown")
        expect(combo.chronicleLine.contains("停战 180 天"), "truce duration shown")

        // 3. White peace / stalemate.
        let white = PeaceSummaryFormatter.format(.init(
            victorName: nil, loserName: nil,
            primaryAttackerName: "北魏", primaryDefenderName: "南宋",
            annexation: false, cededProvinceCount: 0, truceDays: 180
        ))
        expect(white.isWhitePeace && white.compactTags == "白和休兵", "white peace detected")
        expect(white.chronicleLine.contains("北魏与南宋缔结停战和约") && white.chronicleLine.contains("按旧界休兵"), "white peace text: \(white.chronicleLine)")

        // 4. Reparations-only victory + religious conversion.
        let rep = PeaceSummaryFormatter.format(.init(
            victorName: "法兰西", loserName: "勃艮第",
            primaryAttackerName: "法兰西", primaryDefenderName: "勃艮第",
            annexation: false, cededProvinceCount: 0,
            reparationsGold: 850, convertedNames: ["勃艮第"], truceDays: 365
        ))
        expect(!rep.isWhitePeace && rep.compactTags == "赔款 850 两 · 改奉国教", "rep+convert tags: \(rep.compactTags)")
        expect(rep.chronicleLine.contains("赔款 850 两") && rep.chronicleLine.contains("勃艮第改奉胜方信仰"), "rep+convert line")

        // 5. Zero internal jargon check.
        for s in [annex, combo, white, rep] {
            for banned in ["Settlement", "PeaceBridge", "winnerSide", "goalId", "transfer", "JSON", "nil"] {
                expect(!s.chronicleLine.contains(banned) && !s.compactTags.contains(banned), "no jargon \(banned)")
            }
        }

        // 6. Clause badge extraction for ChronicleSheets & DiplomacyBoard pills.
        let bAnnex = PeaceSummaryFormatter.extractClauseBadges(text: annex.chronicleLine, reason: "")
        expect(bAnnex == ["全境并吞"], "annex badge extraction: \(bAnnex)")
        let bCombo = PeaceSummaryFormatter.extractClauseBadges(text: "大齐战胜大燕", reason: combo.chronicleLine)
        expect(bCombo == ["割地 3 州", "赔款 420 两", "称臣附庸", "停战 180 天"], "combo badge extraction: \(bCombo)")
        let bWhite = PeaceSummaryFormatter.extractClauseBadges(text: white.chronicleLine, reason: "")
        expect(bWhite == ["停战 180 天"], "white peace truce badge: \(bWhite)")
        let bNoPeace = PeaceSummaryFormatter.extractClauseBadges(text: "丰收之年", reason: "全国粮仓满盈")
        expect(bNoPeace.isEmpty, "non-peace chronicle must yield 0 badges")

        print("PASS PeaceSummary762Probe (\(checks) assertions: annexation, cession+reparations+vassal, white peace, badge extraction)")
    }
}
