import Foundation

@main
struct HistoryBranch751Probe {
    private static var checks = 0

    private static func expect(_ condition: Bool, _ message: String) {
        checks += 1
        precondition(condition, "FAIL [\(checks)]: \(message)")
    }

    private static func nation(_ spec: String, _ id: String, _ name: String, alive: Bool = true, neutral: Bool = false) -> ThirdPartyEventPolicy.NationState {
        .init(specId: spec, nationId: id, name: name, alive: alive, permanentNeutral: neutral)
    }

    private static func pair(_ a: String, _ b: String) -> String {
        a <= b ? "\(a)|\(b)" : "\(b)|\(a)"
    }

    static func main() {
        let baseNations: [String: ThirdPartyEventPolicy.NationState] = [
            "germany": nation("germany", "n-de", "德国"),
            "ussr": nation("ussr", "n-su", "苏联"),
            "italy": nation("italy", "n-it", "意大利"),
            "romania": nation("romania", "n-ro", "罗马尼亚"),
            "finland": nation("finland", "n-fi", "芬兰"),
            "austria": nation("austria", "n-at", "奥地利"),
            "france": nation("france", "n-fr", "法国"),
            "russia": nation("russia", "n-ru", "俄国"),
            "spain": nation("spain", "n-es", "西班牙", neutral: true),
            "sweden": nation("sweden", "n-se", "瑞典", neutral: true),
            "uk": nation("uk", "n-uk", "英国"),
            "roc": nation("roc", "n-roc", "国民政府"),
            "japan": nation("japan", "n-jp", "日本"),
            "cpc": nation("cpc", "n-cpc", "陕甘宁"),
            "shanxi": nation("shanxi", "n-sx", "晋绥"),
            "guangxi": nation("guangxi", "n-gx", "桂系"),
            "usa_1962": nation("usa_1962", "n-us", "美国"),
            "ussr_1962": nation("ussr_1962", "n-su62", "苏联"),
            "india_1962": nation("india_1962", "n-in", "印度")
        ]

        // 1. Neutrality: single third party neutral blocks alliance and steers historical branch.
        do {
            var map = baseNations
            map["russia"] = nation("russia", "n-ru", "俄国", neutral: true)
            let ev = ThirdPartyEventPolicy.evaluateChoice(
                effectCode: "ally:russia:austria|war:austria:france:0|buff:austria:波希米亚大军团:24:20:1.12:0:180",
                actorSpec: "austria",
                targetSpec: "france",
                nations: map,
                relation: { _, _ in .init() }
            )
            expect(ev.blockKind == .neutral, "neutral ally should block with .neutral")
            expect(ev.isThirdPartyBlock, "neutral third party should mark isThirdPartyBlock")
            expect(ev.canRedirectHistorical, "neutral third party should allow historical redirection")
            expect(ev.blockedReason?.contains("俄国") == true && ev.blockedReason?.contains("中立") == true, "reason names neutral nation")

            // Explicit neutral:spain:0 lifts neutrality cleanly (Hendaye pattern).
            let hendaye = ThirdPartyEventPolicy.evaluateChoice(
                effectCode: "neutral:spain:0|ally:germany:spain|war:spain:uk:0",
                actorSpec: "spain",
                targetSpec: "uk",
                nations: baseNations,
                relation: { _, _ in .init() }
            )
            expect(hendaye.blockedReason == nil, "explicit neutral:0 must allow Spain entry")
            expect(hendaye.participants == ["西班牙", "英国", "德国"], "hendaye participants include all three live powers")

            // Permanent neutral nation signing non-aggression pact is allowed (1944 Spain/Sweden pattern).
            let postwar = ThirdPartyEventPolicy.evaluateChoice(
                effectCode: "pact:spain:uk:6|pact:sweden:uk:6|gold_months:spain:3",
                actorSpec: "spain",
                targetSpec: "uk",
                nations: baseNations,
                relation: { _, _ in .init() }
            )
            expect(postwar.blockedReason == nil, "neutral nation may still sign pact")
            expect(postwar.participants == ["西班牙", "英国", "瑞典"], "pact participants include third signatory")
        }

        // 2. Parallel coalition war: neutral / dead / truce / allied third parties excluded cleanly, buffs pruned.
        do {
            var map = baseNations
            map["finland"] = nation("finland", "n-fi", "芬兰", neutral: true)
            map["romania"] = nation("romania", "n-ro", "罗马尼亚", alive: false)
            let rels: [String: ThirdPartyEventPolicy.PairRelation] = [
                pair("germany", "ussr"): .init(hasPact: true), // Molotov-Ribbentrop: primary pair allowed to break!
                pair("italy", "ussr"): .init(allied: true)     // Player rewrote Italy-USSR alliance!
            ]
            let code = "buff:germany:巴巴罗萨:32:0:1.3:0:150|buff:finland:继续战争:15:10:1.0:0:90|war:germany:ussr:1|war:italy:ussr:1|war:romania:ussr:1|war:finland:ussr:1"
            let ev = ThirdPartyEventPolicy.evaluateChoice(
                effectCode: code,
                actorSpec: "germany",
                targetSpec: "ussr",
                nations: map,
                relation: { rels[pair($0, $1)] ?? .init() }
            )
            expect(ev.blockedReason == nil, "primary Barbarossa must proceed despite third-party exits and primary pact")
            expect(ev.exclusions.count == 3, "three third parties excluded (italy allied, romania dead, finland neutral)")
            expect(ev.participants == ["德国", "苏联"], "only active combatants recorded as participants")
            expect(ev.participantNationIds == ["n-de", "n-su"], "nation IDs match active participants")
            expect(!ev.filteredEffectCode.contains("war:finland:ussr"), "excluded Finland war stripped")
            expect(!ev.filteredEffectCode.contains("buff:finland"), "excluded Finland buff pruned")
            expect(!ev.filteredEffectCode.contains("war:italy:ussr"), "allied Italy war stripped")
            expect(!ev.filteredEffectCode.contains("war:romania:ussr"), "eliminated Romania war stripped")
            expect(ev.filteredEffectCode.contains("war:germany:ussr:1"), "primary Germany-USSR war kept")
            expect(ev.filteredEffectCode.contains("buff:germany"), "primary Germany buff kept")
        }

        // 3. Eliminated third party on sole clause preserves 732 contract ("双方" + no historical redirect).
        do {
            var map = baseNations
            map["india_1962"] = nation("india_1962", "n-in", "印度", alive: false)
            let ev = ThirdPartyEventPolicy.evaluateChoice(
                effectCode: "gold:usa_1962:400|vassal:usa_1962:india_1962",
                actorSpec: "usa_1962",
                targetSpec: "ussr_1962",
                nations: map,
                relation: { _, _ in .init() }
            )
            expect(ev.blockKind == .eliminated, "dead vassal target is .eliminated")
            expect(ev.isThirdPartyBlock, "india_1962 is third party")
            expect(!ev.canRedirectHistorical, "eliminated signatory preserves historical block semantics (test732)")
            expect(ev.blockedReason?.contains("双方") == true && ev.blockedReason?.contains("印度") == true && ev.blockedReason?.contains("已退场") == true,
                   "eliminated reason contains 双方 + nation name + 已退场")
        }

        // 4. Active truce: primary truce stays non-redirectable (test722), third-party truce steers or excludes.
        do {
            let primaryTruce = ThirdPartyEventPolicy.evaluateChoice(
                effectCode: "war:usa_1962:ussr_1962:0",
                actorSpec: "usa_1962",
                targetSpec: "ussr_1962",
                nations: baseNations,
                relation: { a, b in pair(a, b) == pair("usa_1962", "ussr_1962") ? .init(truceDaysLeft: 12) : .init() }
            )
            expect(primaryTruce.blockKind == .truce, "primary truce detected")
            expect(!primaryTruce.isThirdPartyBlock, "primary truce is not third party")
            expect(!primaryTruce.canRedirectHistorical, "primary truce waits in historical mode (test722)")
            expect(primaryTruce.blockedReason?.contains("还剩12日") == true, "truce days preserved")

            let thirdTruce = ThirdPartyEventPolicy.evaluateChoice(
                effectCode: "war:india_1962:ussr_1962:0",
                actorSpec: "usa_1962",
                targetSpec: "ussr_1962",
                nations: baseNations,
                relation: { a, b in pair(a, b) == pair("india_1962", "ussr_1962") ? .init(truceDaysLeft: 8) : .init() }
            )
            expect(thirdTruce.blockKind == .truce && thirdTruce.isThirdPartyBlock && thirdTruce.canRedirectHistorical,
                   "third-party truce allows historical steering")
        }

        // 5. Player-rewritten diplomacy: at-war blocks ally/lend_lease (unless peace clause present); opposing allies block ally; pact blocks third-party war.
        do {
            let warBlocksAlly = ThirdPartyEventPolicy.evaluateChoice(
                effectCode: "ally:russia:austria|war:austria:france:0",
                actorSpec: "austria",
                targetSpec: "france",
                nations: baseNations,
                relation: { a, b in pair(a, b) == pair("russia", "austria") ? .init(atWar: true) : .init() }
            )
            expect(warBlocksAlly.blockKind == .diplomacyChanged && warBlocksAlly.canRedirectHistorical,
                   "war between prospective allies steers event")

            let peaceThenAlly = ThirdPartyEventPolicy.evaluateChoice(
                effectCode: "peace:russia:austria|ally:russia:austria",
                actorSpec: "austria",
                targetSpec: "france",
                nations: baseNations,
                relation: { a, b in pair(a, b) == pair("russia", "austria") ? .init(atWar: true) : .init() }
            )
            expect(peaceThenAlly.blockedReason == nil, "explicit peace before ally succeeds")

            let opposingCamp = ThirdPartyEventPolicy.evaluateChoice(
                effectCode: "ally:germany:romania",
                actorSpec: "germany",
                targetSpec: "ussr",
                nations: baseNations,
                relation: { a, b in pair(a, b) == pair("germany", "romania") ? .init(opposingAllies: true) : .init() }
            )
            expect(opposingCamp.blockKind == .diplomacyChanged && opposingCamp.canRedirectHistorical,
                   "opposing war camp blocks third-party alliance and redirects")

            let pactBlocksThirdWar = ThirdPartyEventPolicy.evaluateChoice(
                effectCode: "war:finland:ussr:0",
                actorSpec: "germany",
                targetSpec: "ussr",
                nations: baseNations,
                relation: { a, b in pair(a, b) == pair("finland", "ussr") ? .init(hasPact: true) : .init() }
            )
            expect(pactBlocksThirdWar.blockKind == .diplomacyChanged && pactBlocksThirdWar.canRedirectHistorical,
                   "non-aggression pact blocks third-party war and redirects")
        }

        // 6. United Front partial filtering & complete block.
        do {
            var map = baseNations
            map["shanxi"] = nation("shanxi", "n-sx", "晋绥", alive: false)
            let rels: [String: ThirdPartyEventPolicy.PairRelation] = [
                pair("guangxi", "japan"): .init(truceDaysLeft: 20)
            ]
            let partial = ThirdPartyEventPolicy.evaluateChoice(
                effectCode: "united_front:uf_china_1931:抗日民族统一战线:roc:japan:cpc,shanxi,guangxi:coordinate",
                actorSpec: "roc",
                targetSpec: "japan",
                nations: map,
                relation: { rels[pair($0, $1)] ?? .init() }
            )
            expect(partial.blockedReason == nil, "united_front proceeds while cpc remains eligible")
            expect(partial.filteredEffectCode == "united_front:uf_china_1931:抗日民族统一战线:roc:japan:cpc:coordinate",
                   "united_front rewrites member list and preserves trailing coordinate flag")
            expect(partial.participants == ["国民政府", "日本", "陕甘宁"], "only live active front members listed")
            expect(partial.exclusions.count == 2, "two excluded front members reported")

            // When ALL third-party members are unavailable, block united_front cleanly.
            var allOutRels = rels
            allOutRels[pair("cpc", "roc")] = .init(atWar: true)
            let blockedUF = ThirdPartyEventPolicy.evaluateChoice(
                effectCode: "united_front:uf_china_1931:抗日民族统一战线:roc:japan:cpc,shanxi,guangxi:coordinate",
                actorSpec: "roc",
                targetSpec: "japan",
                nations: map,
                relation: { allOutRels[pair($0, $1)] ?? .init() }
            )
            expect(blockedUF.blockedReason != nil && blockedUF.isThirdPartyBlock, "empty united_front blocks cleanly")

            // When paired with a primary war (e.g. marco_polo_1937 after refusing Xi'an),
            // drop only the empty united_front clause while letting the primary war proceed.
            let marcoPolo = ThirdPartyEventPolicy.evaluateChoice(
                effectCode: "war:japan:roc:0|lock_war:japan:roc:1945|united_front:uf_china_1931:本局抗日协作:roc:japan:roc,cpc:coordinate",
                actorSpec: "japan",
                targetSpec: "roc",
                nations: map,
                relation: { allOutRels[pair($0, $1)] ?? .init() }
            )
            expect(marcoPolo.blockedReason == nil, "primary war must proceed even when optional united_front loses all third-party members")
            expect(!marcoPolo.filteredEffectCode.contains("united_front:"), "empty united_front clause stripped alongside primary war")
            expect(marcoPolo.filteredEffectCode.contains("war:japan:roc:0"), "primary war clause preserved")
            expect(marcoPolo.participants == ["日本", "国民政府"], "excluded cpc omitted from participants")
            expect(marcoPolo.exclusions.contains { $0.specId == "cpc" }, "cpc exclusion reason retained")
        }

        // 7. HistoryDecisionText chronicle formatting: participants, diversion note, deduplication, old-save compatibility.
        do {
            let note = ThirdPartyEventPolicy.redirectionNote(originalTitle: "联俄抗法", reason: "俄国保持中立，不加入此项协约。")
            expect(note == "原定「联俄抗法」因俄国保持中立，不加入此项协约，已按当前局势改向。", "redirectionNote wording clean")

            let lines = HistoryDecisionText.lines(
                title: "暂避锋芒",
                historical: false,
                manual: false,
                day: 42,
                awaiting: false,
                changes: ["芬兰保持中立，未参与此次行动", note],
                reason: nil,
                delayedDay: nil,
                participants: [" 奥地利 ", "法国", "奥地利", ""],
                diversionNote: note
            )
            expect(lines.count == 4, "summary + participants + deduplicated diversion + exclusion change")
            expect(lines[0] == "开局第42日自动选定「暂避锋芒」，改写史实", "summary preserved")
            expect(lines[1] == "参与方：奥地利、法国", "participants formatted and deduplicated")
            expect(lines[2] == note, "diversion note placed before changes")
            expect(lines[3] == "芬兰保持中立，未参与此次行动", "exclusion change kept without duplicate diversion")

            // Old save compatibility: default arguments unchanged.
            let oldSave = HistoryDecisionText.lines(
                title: nil, historical: nil, manual: nil, day: nil,
                awaiting: false, changes: [], reason: nil, delayedDay: nil
            )
            expect(oldSave.isEmpty, "old save with empty fields remains empty")
            let legacy = HistoryDecisionText.lines(
                title: "受命", historical: true, manual: false, day: 16,
                awaiting: false, changes: ["甲离任"], reason: "条件未满足", delayedDay: 10
            )
            expect(legacy.count == 3 && !legacy.contains(where: { $0.hasPrefix("参与方：") }),
                   "legacy call omits participants line when empty")
        }

        // 8. Determinism check: repeated evaluation is byte-identical.
        do {
            let code = "war:germany:ussr:1|war:italy:ussr:1|war:finland:ussr:1"
            let rel: (String, String) -> ThirdPartyEventPolicy.PairRelation = { a, b in
                pair(a, b) == pair("finland", "ussr") ? .init(truceDaysLeft: 15) : .init()
            }
            let first = ThirdPartyEventPolicy.evaluateChoice(effectCode: code, actorSpec: "germany", targetSpec: "ussr", nations: baseNations, relation: rel)
            for _ in 0..<20 {
                let next = ThirdPartyEventPolicy.evaluateChoice(effectCode: code, actorSpec: "germany", targetSpec: "ussr", nations: baseNations, relation: rel)
                expect(next == first, "deterministic choice evaluation")
            }
        }

        print("PASS HistoryBranch751Probe (\(checks) assertions: neutral, eliminated, truce, player-rewrite, united_front, participants, old-save)")
    }
}
