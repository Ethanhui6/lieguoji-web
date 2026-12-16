import Foundation

/// 活跃交战与同盟从当前局读取。开局时的争端、后援不隐式触发共同参战。
public enum HistoricalDiplomacy {
    public struct Link: Sendable, Equatable {
        public let partnerId: String
        public let partnerName: String
        public let kind: String
        public let note: String
    }

    private struct Background: Sendable {
        let a: String
        let b: String
        let kind: String
        let note: String

        init(_ a: String, _ b: String, _ kind: String, _ note: String) {
            self.a = a
            self.b = b
            self.kind = kind
            self.note = note
        }

        func partner(of id: String) -> String? {
            id == a ? b : (id == b ? a : nil)
        }
    }

    // 防务协定进入双边条约表。军援与对峙为开局背景说明，不写成军事同盟。
    private static let backgrounds: [String: [Background]] = [
        "chunqiu_632bce": [
            Background("jin_632", "song_632", "求援", "宋人向晋侯告急，晋尚未与楚直接交战"),
            Background("jin_632", "chu_632", "争端对峙", "晋已入曹，楚以恢复曹、卫为解宋之围的条件"),
            Background("jin_632", "qi_632", "敛盂之盟", "二月晋齐订盟，齐军尚未参加城濮之战"),
            Background("song_632", "qin_632", "外交接触", "宋争取秦出面交涉，是否会师另议"),
            Background("chu_632", "zheng_632", "军援协助", "郑伯三月赴楚送兵，未与晋齐秦宋分别宣战")
        ],
        "zhanguo_260bce": [
            Background("zhao", "han", "上党归属", "韩地上党转归赵国，秦赵交兵，韩军未随赵自动出战"),
            Background("zhao", "wei", "救援未定", "平原君与信陵君有姻亲，魏王尚未决定遣军")
        ],
        "hanwu_133bce": [
            Background("han_133", "xiongnu_133", "边市争端", "马邑已设伏，和亲关系面临破裂"),
            Background("han_133", "xiyu_133", "使团在途", "张骞首次出使尚未归汉，诸国各有立场")
        ],
        "chu_han_206bce": [
            Background("han_liu", "yong_qin", "争端对峙", "章邯受封雍王，阻隔汉军出关"),
            Background("han_liu", "sai_qin", "争端对峙", "司马欣受封塞王，驻守栎阳"),
            Background("han_liu", "di_qin", "争端对峙", "董翳受封翟王，驻守高奴"),
            Background("xichu", "qi_tian", "分封争议", "田荣拒绝项羽对齐地的安排，正与田都争夺临淄"),
            Background("xichu", "jiujiang", "分封关系", "英布受封九江王，自掌兵众，是否出兵另议"),
            Background("xichu", "hengshan", "分封关系", "吴芮受封衡山王，临江王另为共敖"),
            Background("xichu", "yong_qin", "分封关系", "项羽分封章邯镇守关中西部")
        ],
        "napoleon_1812": [
            Background("france", "prussia", "辅助军协约", "普鲁士依二月协约提供辅助军，编在大军团北翼"),
            Background("france", "austria", "辅助军协约", "奥地利依三月协约提供辅助军，部署在大军团南翼"),
            Background("sweden", "russia", "俄瑞协约", "四月签订圣彼得堡协约，瑞典尚未出兵德意志"),
            Background("britain", "russia", "外交接触", "两国尚待签约恢复和平，海上已无持续交战"),
            Background("ottoman", "russia", "和约", "五月已签订布加勒斯特和约，结束俄土战争")
        ],
        "sengoku_1560": [
            Background("hojo", "uesugi", "争端对峙", "北条氏与长尾景虎争夺关东的主导权")
        ],
        "thirty_years_1618": [
            Background("spain", "netherlands", "停战协议", "西荷十二年停战期尚未届满"),
            Background("habsburg", "bavaria", "外交接触", "皇帝正在争取巴伐利亚的支持")
        ],
        "seven_years_1756": [
            Background("prussia", "poland_saxony", "局部冲突", "普军进入萨克森，波兰立陶宛联邦保持中立"),
            Background("britain", "portugal_1756", "防务协定", "英葡长期同盟"),
            Background("austria", "prussia", "争端对峙", "普奥争夺西里西亚")
        ],
        "barbarossa_1941": [
            Background("germany", "finland", "军事协作", "芬兰与德国有军事合作，未签署三国同盟条约"),
            Background("uk", "ussr", "外交接触", "英苏开始协商共同抗德，尚未签署协定"),
            Background("bulgaria", "ussr", "外交接触", "保加利亚加入轴心集团后仍与苏联维持外交关系")
        ],
        "europe_1944": [
            Background("germany", "finland_1944", "军事协作", "双方在对苏战争中合作，芬兰未加入三国同盟"),
            Background("bulgaria_1944", "ussr", "外交接触", "保加利亚与苏联仍有外交关系")
        ],
        "ww2_asia_1941": [
            Background("japan", "usa_pacific", "争端对峙", "日美谈判僵持，太平洋局势紧张"),
            Background("japan", "thailand", "外交接触", "日泰尚未签订同盟条约")
        ],
        "pacific_1941": [
            Background("japan", "usa", "争端对峙", "日美谈判僵持，太平洋局势紧张"),
            Background("japan", "thailand_1941", "外交接触", "日泰尚未签订同盟条约"),
            Background("roc", "usa", "军援协助", "美国已开始向中国提供租借援助")
        ],
        "ww1_1914": [
            Background("britain", "belgium", "防务协定", "英国与列强共同保证比利时中立"),
            Background("germany", "belgium", "争端对峙", "比利时中立与德军过境问题"),
            Background("austria_hungary", "russia", "争端对峙", "七月危机与俄国动员"),
            Background("germany", "france", "争端对峙", "德法动员，西线局势紧张")
        ],
        "ww2_europe_1939": [
            Background("uk", "poland", "防务协定", "英波互助协定"),
            Background("france", "poland", "防务协定", "法波同盟与安全保证"),
            Background("uk", "germany", "争端对峙", "英国要求德国从波兰撤军"),
            Background("france", "germany", "争端对峙", "法国要求德国从波兰撤军")
        ],
        "coldwar_1950": [
            Background("korea_north", "korea_south", "争端对峙", "三八线两侧的半岛对峙"),
            Background("ussr", "korea_north", "军援协助", "苏方提供装备和顾问援助"),
            Background("usa", "korea_south", "军援协助", "美方驻韩军事顾问团")
        ],
        "korean_1950": [
            Background("prc", "dprk", "军援协助", "志愿军入朝，尚未与南方部队交战"),
            Background("ussr", "dprk", "军援协助", "苏方提供装备和顾问援助"),
            Background("japan_sc", "usa_un", "军援协助", "日本境内的联合国军后勤基地")
        ],
        "cuban_1962": [
            Background("usa_1962", "japan_1962", "防务协定", "日美安保条约"),
            Background("usa_1962", "australia_1962", "防务协定", "澳新美安全条约"),
            Background("ussr_1962", "cuba_1962", "军援协助", "苏联向古巴提供军事援助"),
            Background("usa_1962", "cuba_1962", "争端对峙", "加勒比海危机"),
            Background("usa_1962", "ussr_1962", "争端对峙", "古巴问题上的美苏对峙"),
            Background("prc_1962", "india_1962", "争端对峙", "中印边界争端")
        ],
        "modern_2025": [
            Background("usa", "japan", "防务协定", "日美安保条约"),
            Background("usa", "south_korea", "防务协定", "美韩共同防御条约"),
            Background("usa", "australia", "防务协定", "澳新美安全条约"),
            Background("usa", "ukraine", "军援协助", "美国向乌克兰提供军事援助"),
            Background("uk", "ukraine", "军援协助", "英国向乌克兰提供军事援助"),
            Background("india", "pakistan", "争端对峙", "克什米尔争端")
        ]
    ]

    static func explicitOpeningPairs(_ r: JS, scenario: HistoricalScenario) -> Bool {
        guard scenario.isOfficial, (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624 else { return false }
        switch scenario.id {
        case "zhanguo_260bce", "hanwu_133bce", "chunqiu_632bce", "chu_han_206bce", "napoleon_1812", "ww1_1914", "ww2_europe_1939", "korean_1950", "modern_2025",
             "sengoku_1560", "thirty_years_1618", "seven_years_1756", "china_1937", "barbarossa_1941",
             "ww2_asia_1941", "pacific_1941", "europe_1944": return true
        default: return false
        }
    }

    static func applyOpeningLinks(_ r: JS, scenario: HistoricalScenario) {
        guard scenario.isOfficial, (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624 else { return }
        if scenario.id == "thirty_years_1618",
           let a = HistoricalEvents.nationId(r, specId: "spain"),
           let b = HistoricalEvents.nationId(r, specId: "netherlands"),
           let rel = Wars.relation(r, a, b), rel.status.optionalString != "war" {
            let start = DiplomacyCalendar.dayNumber((scenario.year, scenario.startMonth ?? 1, scenario.startDay ?? 1))
            rel.truceUntilDay = JS(DiplomacyCalendar.dayNumber((1621, 4, 9)) - start)
        }
        for bg in backgrounds[scenario.id] ?? [] where bg.kind == "防务协定" {
            // 列强保证比利时中立不等同于英国与比利时缔结双边军事同盟。
            guard scenario.id != "ww1_1914",
                  let a = HistoricalEvents.nationId(r, specId: bg.a),
                  let b = HistoricalEvents.nationId(r, specId: bg.b) else { continue }
            DiplomacyDeep.upsertTreaty(r, a: a, b: b, kind: "defense", years: 10)
        }
    }

    /// 同一个对手只显示当前最直接的关系，交战与停战优先于开局资料。
    public static func links(_ r: JS, nationId: String) -> [Link] {
        guard !r.regimes.isNull, (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624,
              let scene = r.regimes.historicalScenarioId.optionalString,
              let me = r.regimes.historicalSpecIds[nationId].optionalString else { return [] }
        let alive = Vassals.livingNations(r)
        guard alive.contains(nationId) else { return [] }
        let alliance = Vassals.allianceOf(r, nationId)
        let members = Set(alliance?.members.asArray.map(\.asString) ?? [])
        let defense = Set(DiplomacyDeep.defensePartners(r, of: nationId))
        let spring = scene == "chunqiu_632bce"
        let showOpening = !spring || ((r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 643 &&
            HistoricalEra.displayYear(r) == -632 && (r.life.currentDate.month.safeOptionalInt ?? 4) <= 4 &&
            r.regimes["historyChoices"]["cq632_retreat_three_she"].isNull)
        let isWei = scene == "zhanguo_260bce", isHan = scene == "hanwu_133bce"
        let ancientOpening = !(isWei || isHan) || ((r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 643 &&
            HistoricalEra.displayYear(r) == (isWei ? -260 : -133) &&
            r.regimes["historyChoices"][isWei ? "changping_260bce" : "v652_hw_mayi"].isNull)
        let background = showOpening && ancientOpening ? (backgrounds[scene] ?? []) : []
        var result = [Link]()
        for n in r.world.nations.asArray {
            let other = n.id.asString
            guard other != nationId, alive.contains(other) else { continue }
            let spec = r.regimes.historicalSpecIds[other].optionalString
            let rel = Wars.relation(r, nationId, other)
            let bg = spec.flatMap { peer in background.first { $0.partner(of: me) == peer } }
            let kind: String
            let note: String
            if rel?.status.optionalString == "war" {
                kind = "交战"
                note = "双方现处于交战状态"
            } else if members.contains(other) {
                kind = "同盟"
                note = alliance?.name.optionalString ?? "已结盟"
            } else if defense.contains(other) {
                kind = "防务协定"
                note = bg?.kind == kind ? "开局资料 · \(bg?.note ?? "")" : "共同防御条约仍然有效"
            } else if bg?.kind == "停战协议", (rel?.truceUntilDay.safeOptionalInt ?? 0) > r.world.day.asInt {
                kind = "停战协议"
                note = (rel?.sinceDay.safeOptionalInt ?? 0) == 0 ? "开局资料 · 西荷十二年停战期尚未届满" : "双方当前处于停战期"
            } else if HistoricalEvents.isPermanentNeutral(r, nationId: other) {
                kind = "武装中立"
                note = "当前保持中立"
            } else if spring || scene == "napoleon_1812", DiplomacyDeep.hasTreaty(r, nationId, other, kind: "pact") {
                kind = "互不侵犯"
                note = "双方已签订互不侵犯条约"
            } else if let bg, bg.kind != "防务协定" || scene == "ww1_1914" {
                if scene == "napoleon_1812", let spec {
                    let pair = Set([me, spec])
                    if pair == ["france", "prussia"], r.regimes["historyChoices"]["v39_np_tauroggen_prussia"]["historical"].isTruthy { continue }
                    if pair == ["france", "austria"], !r.regimes["historyChoices"]["armistice_plaswitz_1813"].isNull { continue }
                }
                // 停战后不能再把原有对峙显示为正在发生。
                guard (rel?.truceUntilDay.safeOptionalInt ?? 0) == 0,
                      (rel?.sinceDay.safeOptionalInt ?? 0) == 0 else { continue }
                kind = bg.kind
                note = "开局资料 · \(bg.note)"
            } else {
                continue
            }
            result.append(Link(partnerId: other, partnerName: n.name.asString, kind: kind, note: note))
        }
        return result
    }

    /// 史实转向也尊重玩家达成的停战、互不侵犯及已存在的同盟。
    static func turnBlocked(_ r: JS, event: String) -> String? {
        // 城濮、围郑各有两支应邀的军队，不能只检查事件牌上的主角。
        // 任一方已和解或结盟，就不再以原班人马发动这场战事。
        if (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 643,
           ["chunqiu_632bce", "zhanguo_260bce", "hanwu_133bce"].contains(r.regimes.historicalScenarioId.optionalString ?? "") {
            let participants: [String]
            let opponent: String
            switch event {
            case "xinlingjun_qiefu_257bce": participants = ["wei"]; opponent = "qin"
            case "handan_siege_relief_257bce": participants = ["chu"]; opponent = "qin"
            case "five_states_hezhong_247bce": participants = ["wei", "han", "zhao", "chu", "yan"]; opponent = "qin"
            case "v652_hw_mayi": participants = ["han_133"]; opponent = "xiongnu_133"
            case "hw133_nanyue_campaign": participants = ["han_133"]; opponent = "nanyue_133"
            case "v3885_hw_wiman_joseon": participants = ["han_133"]; opponent = "wiman_133"
            case "cq632_retreat_three_she", "v3885_cq_battle_of_bi": participants = ["jin_632"]; opponent = "chu_632"
            case "v652_cq_chengpu": participants = ["qi_632", "qin_632"]; opponent = "chu_632"
            case "v652_cq_xinzheng": participants = ["jin_632", "qin_632"]; opponent = "zheng_632"
            case "cq632_qin_xiao_ambush": participants = ["jin_632"]; opponent = "qin_632"
            case "v652_cq_chu_zheng": participants = ["chu_632"]; opponent = "zheng_632"
            case "cq632_wu_yue_rivalry": participants = ["wu_632"]; opponent = "yue_632"
            default: return nil
            }
            guard let b = HistoricalEvents.nationId(r, specId: opponent) else { return "对方已不在场。" }
            for spec in participants {
                guard let a = HistoricalEvents.nationId(r, specId: spec) else { return "参战方已不在场。" }
                if (Wars.relation(r, a, b)?.truceUntilDay.safeOptionalInt ?? 0) > r.world.day.asInt ||
                    DiplomacyDeep.hasTreaty(r, a, b, kind: "pact") ||
                    DiplomacyDeep.defensePartners(r, of: a).contains(b) || Alliances.areAllies(r, a, b) {
                    return "参战方之间仍有停战、互不侵犯或同盟约定。"
                }
            }
            return nil
        }
        let pair: (String, String)
        switch event {
        case "v39_ch_02_chencang": pair = ("han_liu", "yong_qin")
        case "v642_ch_qi_campaign": pair = ("xichu", "qi_tian")
        case "v642_ch_luoyang": pair = ("han_liu", "xichu")
        case "v39_ch_10_suihe_yingbu": pair = ("jiujiang", "xichu")
        case "prussia_liberation_1813": pair = ("prussia", "france")
        case "austria_coalition_1813": pair = ("austria", "france")
        case "sweden_coalition_1813": pair = ("sweden", "france")
        case "v642_np_holstein_1813": pair = ("sweden", "denmark")
        default: return nil
        }
        guard let a = HistoricalEvents.nationId(r, specId: pair.0),
              let b = HistoricalEvents.nationId(r, specId: pair.1) else { return nil }
        if (Wars.relation(r, a, b)?.truceUntilDay.safeOptionalInt ?? 0) > r.world.day.asInt ||
            DiplomacyDeep.hasTreaty(r, a, b, kind: "pact") {
            return "双方已约定休战或互不侵犯。"
        }
        if event != "v39_ch_10_suihe_yingbu" && Alliances.areAllies(r, a, b) { return "双方仍在同一同盟。" }
        if event == "prussia_liberation_1813", let rus = HistoricalEvents.nationId(r, specId: "russia"),
           !Alliances.areAllies(r, a, rus) { return "普俄同盟已解除。" }
        if event == "sweden_coalition_1813", let uk = HistoricalEvents.nationId(r, specId: "britain"),
           !Alliances.areAllies(r, a, uk) { return "英瑞同盟已解除。" }
        if event == "v642_np_holstein_1813", let france = HistoricalEvents.nationId(r, specId: "france"),
           !Alliances.areAllies(r, b, france) { return "丹麦已退出法丹同盟。" }
        return nil
    }

    /// 未升级的存档没有逐日外交时钟。未发生事件沿用原来的即时响应，已经存入待办的旧指令保持原样。
    static func compatibleEffect(_ r: JS, event: String, code: String) -> String {
        // 1936 与 1939 共用波兰事件，只有后者的开局有参与对波作战的斯洛伐克。
        if event == "fall_weiss_1939", code.contains("peace:germany:poland"), !code.contains("peace:slovakia:poland"),
           r.regimes.historicalScenarioId.optionalString == "ww2_europe_1939",
           let s = HistoricalEvents.nationId(r, specId: "slovakia"),
           let p = HistoricalEvents.nationId(r, specId: "poland"),
           Wars.relation(r, s, p)?.status.asString == "war" {
            return code + "|peace:slovakia:poland"
        }
        guard (r.regimes["historyRevision"].safeOptionalInt ?? 0) < 624 else { return code }
        switch event {
        case "pearl_harbor_1941" where code.contains("war:japan:usa_pacific:0") && !code.contains("war:japan:philippines:"):
            return code + "|war:japan:philippines:0|war:japan:uk_burma:0|war:japan:uk_malaya:0|war:japan:dutch_ei:0"
        case "v39_pf_01_pearl_harbor" where code.contains("war:japan:usa:0") && !code.contains("war:japan:malaya_uk:"):
            return code + "|war:japan:malaya_uk:0|war:japan:dutch_ei:0"
        case "v39_bb_01_operation_barbarossa" where code.contains("巴巴罗萨奇袭") && !code.contains("war:"):
            return "war:germany:ussr:0|war:romania:ussr:0|war:finland:ussr:0|" + code
        case "v39_bb_19_romania_finland_exit" where code.contains("peace:romania:ussr") && !code.contains("war:"):
            return code + "|war:romania:germany:0|peace:finland:ussr"
        case "v39_e44_07_romania_bulgaria_flip" where code.contains("peace:romania_1944:ussr") && !code.contains("war:"):
            return code + "|war:romania_1944:germany:0|peace:bulgaria_1944:ussr|war:bulgaria_1944:germany:0"
        case "v39_e44_08_finland_moscow_armistice" where code == "gold_months:finland_1944:2.5":
            return "peace:finland_1944:ussr|peace:finland_1944:uk|" + code
        case "august_storm_1945" where code.contains("war:ussr_fe:japan:0") && !code.contains("war:mongolia:"):
            return code + "|war:mongolia:manchukuo:0"
        case "v39_sy_08_bourbon_pact" where code.contains("ally:france:spain_1756") && !code.contains("war:"):
            return code + "|war:spain_1756:britain:0|war:spain_1756:portugal_1756:0"
        case "v39_sy_09_miracle_brandenburg" where code.contains("peace:russia:prussia") && !code.contains("peace:sweden:prussia"):
            return code + "|peace:sweden:prussia"
        case "v39_sy_18_hubertusburg" where code.contains("peace:prussia:austria") && !code.contains("peace:prussia:poland_saxony"):
            return code + "|peace:prussia:poland_saxony"
        default: return code
        }
    }

    /// 从每日事件时钟调用。只处理当天仍满足因果条件的外交响应，避免对旧局或改写历史的路线补宣战。
    public static func advance(_ r: JS, year: Int, month: Int, day: Int) {
        guard !r.regimes.isNull, (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624,
              HistoricalEvents.isHistoricalRoute(r),
              let scene = r.regimes.historicalScenarioId.optionalString else { return }

        func choice(_ event: String) -> Bool {
            r.regimes["historyChoices"][event]["historical"].isTruthy
        }
        func ids(_ left: String, _ right: String) -> (String, String)? {
            guard let a = HistoricalEvents.nationId(r, specId: left),
                  let b = HistoricalEvents.nationId(r, specId: right),
                  a != b, Vassals.alive(r, a), Vassals.alive(r, b) else { return nil }
            return (a, b)
        }
        func fighting(_ left: String, _ right: String) -> Bool {
            guard let (a, b) = ids(left, right) else { return false }
            return Wars.relation(r, a, b)?.status.optionalString == "war"
        }
        func enter(_ left: String, _ right: String, _ reason: String) {
            guard let (a, b) = ids(left, right) else { return }
            let rel = Wars.relation(r, a, b)
            guard rel?.status.optionalString != "war",
                  (rel?.truceUntilDay.safeOptionalInt ?? 0) <= r.world.day.asInt,
                  !DiplomacyDeep.hasTreaty(r, a, b, kind: "pact"),
                  !(Vassals.allianceOf(r, a)?.members.asArray.contains { $0.asString == b } ?? false) else { return }
            HistoricalEvents.forceHistoricalWar(r, attacker: a, defender: b, callAllies: false, reason: reason)
        }

        func sign(_ left: String, _ right: String) {
            guard let (a, b) = ids(left, right), !fighting(left, right),
                  !DiplomacyDeep.hasTreaty(r, a, b, kind: "defense") else { return }
            DiplomacyDeep.upsertTreaty(r, a: a, b: b, kind: "defense", years: 10)
        }
        func cease(_ left: String, _ right: String) {
            guard let (a, b) = ids(left, right), fighting(left, right) else { return }
            HistoricalEvents.forceHistoricalPeace(r, a: a, b: b)
        }
        func leaveAxis(_ country: String) {
            guard let (a, b) = ids(country, "germany"),
                  Vassals.allianceOf(r, a)?.members.asArray.contains(where: { $0.asString == b }) == true else { return }
            Vassals.leaveAlliance(r, a, force: true)
        }
        let east = scene == "barbarossa_1941"
        let pacific = scene == "pacific_1941"
        let pearl = pacific ? "v39_pf_01_pearl_harbor" : "pearl_harbor_1941"
        let thai = pacific ? "thailand_1941" : "thailand"
        let romania = east ? "romania" : "romania_1944"
        let bulgaria = east ? "bulgaria" : "bulgaria_1944"
        let finland = east ? "finland" : "finland_1944"
        let turn = east ? "v39_bb_19_romania_finland_exit" : "v39_e44_07_romania_bulgaria_flip"
        let helsinki = east ? "v39_bb_01_operation_barbarossa" : "v39_e44_08_finland_moscow_armistice"

        switch (scene, year, month, day) {
        case ("cuban_1962", 1962, 11, 22):
            HistoricalBorder661.cease(r)
        case ("ww1_1914", 1914, 8, 3):
            if fighting("germany", "russia") {
                enter("germany", "france", "8月3日 · 德国向法国宣战")
            }
        case ("ww1_1914", 1914, 8, 6):
            if fighting("germany", "russia") && fighting("austria_hungary", "serbia") {
                enter("austria_hungary", "russia", "8月6日 · 奥匈向俄国宣战")
                enter("serbia", "germany", "8月6日 · 塞尔维亚与德国进入战争状态")
            }
        case ("ww1_1914", 1914, 8, 12):
            if fighting("austria_hungary", "russia") {
                if fighting("france", "germany") { enter("france", "austria_hungary", "8月12日 · 法国向奥匈递交照会") }
                if fighting("britain", "germany") { enter("britain", "austria_hungary", "8月12日 · 英国向奥匈宣战") }
            }
        case ("ww1_1914", 1914, 11, 2):
            if choice("ottoman_entry_1914") {
                enter("russia", "ottoman", "黑海事件后俄国向奥斯曼宣战")
            }
        case ("ww1_1914", 1914, 11, 5):
            if choice("ottoman_entry_1914") && fighting("russia", "ottoman") {
                enter("britain", "ottoman", "英国向奥斯曼宣战")
                enter("france", "ottoman", "法国向奥斯曼宣战")
            }
        case ("ww2_eve_1936", 1939, 9, 3), ("ww2_europe_1939", 1939, 9, 3):
            guard choice("fall_weiss_1939"), fighting("germany", "poland") else { return }
            enter("uk", "germany", "9月3日 · 撤军通牒到期，英国向德国宣战")
            enter("france", "germany", "9月3日 · 法国向德国宣战")
        case ("thirty_years_1618", 1618, 12, 11):
            if fighting("poland_1618", "russia_1618") {
                cease("poland_1618", "russia_1618")
                if let (a, b) = ids("poland_1618", "russia_1618") {
                    _ = People.announce(r, kind: "diplomacy", text: "德乌利诺停战",
                                        reason: "波兰立陶宛联邦与俄国结束本轮战争。", nations: [a, b], province: nil)
                }
            }
        case ("thirty_years_1618", 1619, 10, 8):
            if fighting("habsburg", "bohemia") { sign("habsburg", "bavaria") }
        case ("seven_years_1756", 1756, 10, 1):
            if choice("v39_sy_01_pirna_saxony") { enter("prussia", "austria", "洛博西茨战役 · 普奥军队交战") }
        case ("seven_years_1756", 1757, 5, 1):
            if choice("v39_sy_01_pirna_saxony") && fighting("prussia", "austria") {
                enter("france", "prussia", "第二次凡尔赛条约 · 法奥联合对普作战")
            }
        case ("seven_years_1756", 1757, 6, 29):
            if choice("v39_sy_01_pirna_saxony") && fighting("prussia", "austria") {
                enter("russia", "prussia", "梅梅尔围城 · 俄军进入东普鲁士")
            }
        case ("seven_years_1756", 1757, 9, 13):
            if choice("v39_sy_01_pirna_saxony") && fighting("prussia", "austria") {
                enter("sweden", "prussia", "瑞典在波美拉尼亚对普作战")
            }
        case ("seven_years_1756", 1762, 1, 4):
            if choice("v39_sy_08_bourbon_pact") && fighting("britain", "france") {
                enter("britain", "spain_1756", "英西交战 · 英国向西班牙宣战")
            }
        case ("seven_years_1756", 1762, 5, 22):
            if choice("v39_sy_09_miracle_brandenburg") { cease("sweden", "prussia") }
        case ("barbarossa_1941", 1941, 6, 23), ("barbarossa_1941", 1941, 6, 25), ("barbarossa_1941", 1941, 6, 27):
            guard choice("v39_bb_01_operation_barbarossa"), fighting("germany", "ussr") else { return }
            switch day {
            case 23: enter("slovakia", "ussr", "6月23日 · 斯洛伐克对苏宣战")
            case 25: enter("finland", "ussr", "6月25日 · 苏芬继续战争爆发")
            default: enter("hungary", "ussr", "6月27日 · 匈牙利宣布与苏联处于战争状态")
            }
        case ("barbarossa_1941", 1941, 7, 12):
            if fighting("germany", "ussr") && fighting("germany", "uk") { sign("uk", "ussr") }
        case ("barbarossa_1941", 1941, 12, 7):
            guard fighting("uk", "germany"), fighting("ussr", "germany") else { return }
            for other in ["finland", "hungary", "romania"] where fighting(other, "ussr") {
                enter("uk", other, "12月7日 · 英国对芬兰、匈牙利、罗马尼亚的宣战生效")
            }
        case ("barbarossa_1941", 1941, 12, 13):
            if fighting("uk", "germany") { enter("bulgaria", "uk", "保加利亚对英国宣战") }
        case ("ww2_asia_1941", 1941, 12, 8), ("pacific_1941", 1941, 12, 8):
            guard choice(pearl), fighting("japan", pacific ? "usa" : "usa_pacific") else { return }
            let territories = pacific ? ["malaya_uk", "dutch_ei", "india_uk", "burma_uk", "australia_ng"]
                                      : ["philippines", "uk_burma", "uk_malaya", "dutch_ei"]
            for other in territories { enter("japan", other, "12月8日 · 太平洋战争扩大") }
        case ("ww2_asia_1941", 1941, 12, 21), ("pacific_1941", 1941, 12, 21):
            if choice(pearl) && fighting("japan", pacific ? "malaya_uk" : "uk_malaya") { sign("japan", thai) }
        case ("ww2_asia_1941", 1942, 1, 25), ("pacific_1941", 1942, 1, 25):
            guard choice(pearl), let (a, b) = ids("japan", thai),
                  DiplomacyDeep.hasTreaty(r, a, b, kind: "defense") else { return }
            let britain = pacific ? ["malaya_uk", "india_uk", "burma_uk"] : ["uk_burma", "uk_malaya"]
            for territory in britain where fighting("japan", territory) {
                enter(thai, territory, "泰国对英国宣战")
            }
        case ("ww2_asia_1941", 1945, 8, 10):
            if choice("august_storm_1945") && fighting("ussr_fe", "japan") {
                enter("mongolia", "japan", "8月10日 · 蒙古对日本宣战")
                enter("mongolia", "manchukuo", "蒙古部队参加东北战事")
            }
        case ("ww2_asia_1941", 1945, 8, 16), ("pacific_1941", 1945, 8, 16):
            guard choice(pearl), pacific || choice("thailand_free_thai_1944") else { return }
            if let (a, b) = ids("japan", thai) {
                for treaty in DiplomacyDeep.activeTreaties(r, a, b) where treaty.kind.optionalString == "defense" {
                    treaty.until = r.regimes.month.clone()
                }
            }
            for territory in pacific ? ["malaya_uk", "india_uk", "burma_uk"] : ["uk_burma", "uk_malaya"] {
                cease(thai, territory)
            }
        case ("barbarossa_1941", 1943, 9, 9):
            if choice("v39_bb_16_italy_armistice_1943") { leaveAxis("italy") }
        case ("barbarossa_1941", 1943, 10, 13):
            if choice("v39_bb_16_italy_armistice_1943") && !fighting("italy", "uk") {
                enter("italy", "germany", "意大利王国对德国宣战")
            }
        case ("barbarossa_1941", 1944, 8, 24), ("europe_1944", 1944, 8, 24):
            guard choice(turn), !fighting(romania, "ussr"), fighting("germany", "ussr") else { return }
            leaveAxis(romania)
            enter(romania, "germany", "布加勒斯特政变后罗马尼亚与德军交战")
        case ("barbarossa_1941", 1944, 9, 5), ("europe_1944", 1944, 9, 5):
            if choice(helsinki) { cease(finland, "ussr") }
            if choice(turn) && fighting("ussr", "germany") && fighting(romania, "germany") {
                enter("ussr", bulgaria, "9月5日 · 苏联向保加利亚宣战")
            }
        case ("barbarossa_1941", 1944, 9, 8), ("europe_1944", 1944, 9, 8):
            guard choice(turn), fighting("ussr", bulgaria) else { return }
            leaveAxis(bulgaria)
            enter(bulgaria, "germany", "9月8日 · 保加利亚转而对德宣战")
        case ("barbarossa_1941", 1944, 9, 9), ("europe_1944", 1944, 9, 9):
            if choice(turn) && fighting(bulgaria, "germany") {
                for country in ["ussr", "uk", "usa"] { cease(bulgaria, country) }
            }
        case ("barbarossa_1941", 1944, 9, 19), ("europe_1944", 1944, 9, 19):
            if choice(helsinki) && !fighting(finland, "ussr") { cease(finland, "uk") }
        case ("coldwar_1950", 1950, 10, 25):
            if choice("inchon_yalu_1950") && fighting("korea_north", "korea_south") {
                enter("prc", "korea_south", "志愿军入朝后首次交战")
            }
        case ("coldwar_1950", 1950, 11, 1):
            if choice("inchon_yalu_1950") && fighting("usa", "korea_north") && fighting("prc", "korea_south") {
                enter("prc", "usa", "云山战事 · 志愿军与美军交战")
            }
        case ("korean_1950", 1950, 10, 25):
            if choice("v39_kr_05_pva_cross_yalu") && fighting("dprk", "rok") {
                enter("prc", "rok", "志愿军入朝后首次交战")
            }
        case ("korean_1950", 1950, 11, 1):
            if choice("v39_kr_05_pva_cross_yalu") && fighting("usa_un", "dprk") && fighting("prc", "rok") {
                enter("prc", "usa_un", "云山战事 · 志愿军与美军交战")
            }
        case ("coldwar_1950", 1952, 4, 28):
            if choice("japan_boom_1951"), let (a, b) = ids("usa", "japan"), !fighting("usa", "japan") {
                DiplomacyDeep.upsertTreaty(r, a: a, b: b, kind: "defense", years: 10)
            }
        case ("coldwar_1950", 1953, 7, 27):
            guard choice("v3879_cw_peninsula_flashpoint_1950") else { return }
            var participants = [String]()
            for north in ["korea_north", "prc"] {
                for south in ["korea_south", "usa"] {
                    guard let (a, b) = ids(north, south), fighting(north, south) else { continue }
                    HistoricalEvents.forceHistoricalPeace(r, a: a, b: b)
                    for id in [a, b] where !participants.contains(id) { participants.append(id) }
                }
            }
            if !participants.isEmpty {
                _ = People.announce(r, kind: "diplomacy", text: "朝鲜半岛停战协定生效",
                                    reason: "7月27日，板门店停战，半岛交战各方停止战斗。",
                                    nations: participants, province: nil)
            }
        default: break
        }
    }
}
